import Metal
import MetalKit
import MetalPerformanceShaders
import simd

struct Uniforms {
    var viewProj = M4(), lightVP = M4(), invViewProj = M4()
    var cam = V4(), sunDir = V4(), sunCol = V4(), ambSky = V4(), ambGround = V4(), skyTop = V4(), skyHor = V4(), params = V4(), camRight = V4(), camUp = V4()
    var l0 = V4(), l1 = V4(), l2 = V4(), l3 = V4(), l4 = V4(), l5 = V4(), l6 = V4(), l7 = V4()
}
struct Camera { var eye = V3(0, 5, 10), target = V3(), up = UP, fov: Float = 1.1 }

struct Frame {
    var cam = Camera(), focus = V3(), mood = Mood.all[0], time: Float = 0
    var blur: Float = 0, dim: Float = 0
    var list = DrawList(), parts: [Part] = [], trails: [Part] = []
}

final class Renderer {
    let dev: MTLDevice, queue: MTLCommandQueue
    private(set) var world: World
    private let lib: MTLLibrary
    private var pso: [String: MTLRenderPipelineState] = [:]
    private let dsOn, dsOff, dsSky: MTLDepthStencilState
    private var tvb, tib, mvb, mib: MTLBuffer
    private let prim: MTLBuffer
    private let ranges: [(Int, Int)]
    private var statics: [MTLBuffer?] = []
    private var staticZ: [[Float]]
    private var dyn: [MTLBuffer] = []
    private var slot = 0
    private let sem = DispatchSemaphore(value: 3)
    private let shadowTex: MTLTexture
    private var msaa, depth, hdr, half, bloom: MTLTexture!
    private let blur: MPSImageGaussianBlur
    var hudTex: MTLTexture?
    /// Szenenauflösung relativ zum Fenster; passt sich der GPU-Last an
    var scale: Float = 1, gpuMS: Double = 8
    private var scaleHold = 0
    static let dynSize = 6 << 20

    init(world: World) throws {
        self.world = world
        dev = MTLCreateSystemDefaultDevice()!
        queue = dev.makeCommandQueue()!
        lib = try dev.makeLibrary(source: shaderSource, options: nil)
        func ds(_ f: MTLCompareFunction, _ w: Bool, _ d: MTLDevice) -> MTLDepthStencilState {
            let x = MTLDepthStencilDescriptor(); x.depthCompareFunction = f; x.isDepthWriteEnabled = w; return d.makeDepthStencilState(descriptor: x)!
        }
        dsOn = ds(.less, true, dev); dsOff = ds(.less, false, dev); dsSky = ds(.lessEqual, false, dev)
        func buf<T>(_ a: [T], _ d: MTLDevice) -> MTLBuffer { a.withUnsafeBytes { d.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)! } }
        tvb = buf(world.tv, dev); tib = buf(world.ti, dev); mvb = buf(world.mv, dev); mib = buf(world.mi, dev)
        let pd = buildPrims(); prim = buf(pd.v, dev); ranges = pd.ranges
        let d0 = dev
        statics = world.statics.l.map { $0.isEmpty ? nil : buf($0, d0) }
        staticZ = world.statics.l.map { $0.map { -$0.m.columns.3.z } }
        for _ in 0..<3 { dyn.append(dev.makeBuffer(length: Self.dynSize, options: .storageModeShared)!) }
        let sd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: 3072, height: 3072, mipmapped: false)
        sd.usage = [.renderTarget, .shaderRead]; sd.storageMode = .private
        shadowTex = dev.makeTexture(descriptor: sd)!
        blur = MPSImageGaussianBlur(device: dev, sigma: 7); blur.edgeMode = .clamp

        func make(_ name: String, _ v: String, _ f: String?, blend: Bool = false, kind: Int = 0) throws {
            let p = MTLRenderPipelineDescriptor(); p.vertexFunction = lib.makeFunction(name: v); p.fragmentFunction = f.flatMap { lib.makeFunction(name: $0) }
            switch kind {
            case 0: p.colorAttachments[0].pixelFormat = .rgba16Float; p.depthAttachmentPixelFormat = .depth32Float; p.rasterSampleCount = 4
            case 1: p.depthAttachmentPixelFormat = .depth32Float
            case 2: p.colorAttachments[0].pixelFormat = .rgba16Float
            default: p.colorAttachments[0].pixelFormat = .bgra8Unorm_srgb
            }
            if blend {
                let a = p.colorAttachments[0]!; a.isBlendingEnabled = true
                a.sourceRGBBlendFactor = .one; a.sourceAlphaBlendFactor = .one
                a.destinationRGBBlendFactor = .oneMinusSourceAlpha; a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            pso[name] = try dev.makeRenderPipelineState(descriptor: p)
        }
        try make("terrain", "terrainV", "terrainF"); try make("mesh", "meshV", "meshF"); try make("mount", "mountV", "mountF"); try make("sky", "fullV", "skyF")
        try make("fig", "figV", "figF"); try make("part", "partV", "partF", blend: true); try make("trail", "trailV", "trailF", blend: true)
        try make("terrainS", "terrainS", nil, kind: 1); try make("meshS", "meshS", nil, kind: 1); try make("figS", "figS", nil, kind: 1)
        try make("bright", "fullV", "brightF", kind: 2); try make("post", "fullV", "postF", kind: 3)
    }

    func setWorld(_ w: World) {
        func buf<T>(_ a: [T]) -> MTLBuffer { a.withUnsafeBytes { dev.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)! } }
        world = w; tvb = buf(w.tv); tib = buf(w.ti); mvb = buf(w.mv); mib = buf(w.mi)
        statics = w.statics.l.map { $0.isEmpty ? nil : buf($0) }; staticZ = w.statics.l.map { $0.map { -$0.m.columns.3.z } }
    }
    private func resize(_ w: Int, _ h: Int) {
        if hdr != nil && hdr.width == w && hdr.height == h { return }
        func t(_ f: MTLPixelFormat, _ w: Int, _ h: Int, ms: Bool = false, write: Bool = false) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: max(w, 1), height: max(h, 1), mipmapped: false)
            d.usage = ms ? .renderTarget : (write ? [.renderTarget, .shaderRead, .shaderWrite] : [.renderTarget, .shaderRead])
            d.storageMode = ms ? .memoryless : .private
            if ms { d.textureType = .type2DMultisample; d.sampleCount = 4 }
            return dev.makeTexture(descriptor: d)!
        }
        msaa = t(.rgba16Float, w, h, ms: true); depth = t(.depth32Float, w, h, ms: true); hdr = t(.rgba16Float, w, h)
        half = t(.rgba16Float, w / 4, h / 4); bloom = t(.rgba16Float, w / 4, h / 4, write: true)
    }

    func draw(_ f: Frame, to target: MTLTexture, present: MTLDrawable? = nil, wait: Bool = false, done: ((Double) -> Void)? = nil) {
        sem.wait()
        if present != nil {
            scaleHold += 1
            if scaleHold > 30 && gpuMS > 12.5 && scale > 0.6 { scale -= 0.08; scaleHold = 0 } else if scaleHold > 240 && gpuMS < 8 && scale < 1 { scale = min(1, scale + 0.04); scaleHold = 0 }
        }
        resize(Int(Float(target.width) * scale), Int(Float(target.height) * scale))
        slot = (slot + 1) % 3
        let db = dyn[slot]; var off = 0
        func push<T>(_ a: [T]) -> Int? {
            let n = MemoryLayout<T>.stride * a.count
            guard n > 0, off + n <= Self.dynSize else { return nil }
            a.withUnsafeBytes { db.contents().advanced(by: off).copyMemory(from: $0.baseAddress!, byteCount: n) }
            let o = off; off = (off + n + 255) & ~255; return o
        }
        let aspect = Float(target.width) / Float(target.height), c = f.cam
        let view = lookAt(eye: c.eye, target: c.target, up: c.up)
        var u = Uniforms()
        u.viewProj = perspective(fovY: c.fov, aspect: aspect, near: 0.25, far: 4200) * view
        u.invViewProj = u.viewProj.inverse
        let sun = simd_normalize(f.mood.sun), R: Float = 78
        // Schattenkarte am Texelraster ausrichten, damit nichts flimmert
        let fw = safeNorm(V3(c.target.x - c.eye.x, 0, c.target.z - c.eye.z), V3(0, 0, -1))
        let lv = lookAt(eye: sun, target: V3(), up: UP), foc = f.focus + fw * 48
        var lc = lv * V4(foc, 1); let tx = 2 * R / 3072
        lc.x = floor(lc.x / tx) * tx; lc.y = floor(lc.y / tx) * tx
        u.lightVP = ortho(R, near: -260, far: 260) * translation(-V3(lc.x, lc.y, lc.z)) * lv
        let m = f.mood
        u.cam = V4(c.eye, 1); u.sunDir = V4(sun, 0); u.sunCol = V4(m.sunCol, 0); u.ambSky = V4(m.sky, 0); u.ambGround = V4(m.ground, 0)
        u.skyTop = V4(m.top, 0); u.skyHor = V4(m.hor, 0); u.params = V4(f.time, m.night, m.fog, m.aurora)
        u.camRight = V4(view.columns.0.x, view.columns.1.x, view.columns.2.x, 0); u.camUp = V4(view.columns.0.y, view.columns.1.y, view.columns.2.y, 0)
        if m.night > 0 {
            let near = world.lamps.sorted { simd_distance_squared($0, foc) < simd_distance_squared($1, foc) }.prefix(8).map { V4($0, 1.5) }
            withUnsafeMutablePointer(to: &u.l0) { p in for (i, l) in near.enumerated() { p[i] = l } }
        }
        let lists = f.list.l.map { push($0) }, po = push(f.parts), to = push(f.trails), fv = push(f.list.fig.v), fi = push(f.list.fig.i)
        func figDraw(_ e: MTLRenderCommandEncoder, _ p: String) {
            guard let fv, let fi else { return }
            e.setRenderPipelineState(pso[p]!); e.setVertexBuffer(db, offset: fv, index: 0)
            e.drawIndexedPrimitives(type: .triangle, indexCount: f.list.fig.i.count, indexType: .uint32, indexBuffer: db, indexBufferOffset: fi)
        }
        let dc = -c.eye.z, back = fw.z > 0.3
        let cb = queue.makeCommandBuffer()!

        func statDraw(_ e: MTLRenderCommandEncoder, _ a: Float, _ b: Float) {
            for (i, z) in staticZ.enumerated() where !z.isEmpty {
                func lb(_ v: Float) -> Int { var l = 0, h = z.count; while l < h { let m = (l + h) / 2; if z[m] < v { l = m + 1 } else { h = m } }; return l }
                let s = lb(a), n = lb(b) - s; guard n > 0 else { continue }
                e.setVertexBuffer(statics[i], offset: s * MemoryLayout<Inst>.stride, index: 2)
                e.drawPrimitives(type: .triangle, vertexStart: ranges[i].0, vertexCount: ranges[i].1, instanceCount: n)
            }
        }
        func dynDraw(_ e: MTLRenderCommandEncoder) {
            for (i, o) in lists.enumerated() { if let o { e.setVertexBuffer(db, offset: o, index: 2)
                e.drawPrimitives(type: .triangle, vertexStart: ranges[i].0, vertexCount: ranges[i].1, instanceCount: f.list.l[i].count) } }
        }
        func terr(_ e: MTLRenderCommandEncoder, _ a: Float, _ b: Float) {
            e.setVertexBuffer(tvb, offset: 0, index: 0)
            for c in world.chunks where c.d1 > a && c.d0 < b { e.drawIndexedPrimitives(type: .triangle, indexCount: c.count, indexType: .uint32, indexBuffer: tib, indexBufferOffset: c.start * 4) }
        }
        let us = MemoryLayout<Uniforms>.stride
        do {
            let p = MTLRenderPassDescriptor(); p.depthAttachment.texture = shadowTex; p.depthAttachment.loadAction = .clear; p.depthAttachment.storeAction = .store; p.depthAttachment.clearDepth = 1
            let e = cb.makeRenderCommandEncoder(descriptor: p)!; e.setDepthStencilState(dsOn); e.setDepthClipMode(.clamp); e.setDepthBias(1, slopeScale: 1.5, clamp: 0.01)
            e.setVertexBytes(&u, length: us, index: 1)
            let fd = -foc.z
            e.setRenderPipelineState(pso["terrainS"]!); terr(e, fd - 130, fd + 130)
            e.setRenderPipelineState(pso["meshS"]!); e.setVertexBuffer(prim, offset: 0, index: 0); statDraw(e, fd - 130, fd + 130); dynDraw(e); figDraw(e, "figS")
            e.endEncoding()
        }
        do {
            let p = MTLRenderPassDescriptor(); let a = p.colorAttachments[0]!; a.texture = msaa; a.resolveTexture = hdr; a.loadAction = .dontCare; a.storeAction = .multisampleResolve
            p.depthAttachment.texture = depth; p.depthAttachment.loadAction = .clear; p.depthAttachment.storeAction = .dontCare; p.depthAttachment.clearDepth = 1
            let e = cb.makeRenderCommandEncoder(descriptor: p)!
            e.setVertexBytes(&u, length: us, index: 1); e.setFragmentBytes(&u, length: us, index: 1); e.setFragmentTexture(shadowTex, index: 0)
            e.setDepthStencilState(dsOn)
            let a0 = back ? dc - 700 : dc - 60, b0 = back ? dc + 60 : dc + 1100
            e.setRenderPipelineState(pso["mesh"]!); e.setVertexBuffer(prim, offset: 0, index: 0); dynDraw(e); statDraw(e, a0, b0); figDraw(e, "fig")
            e.setRenderPipelineState(pso["terrain"]!); terr(e, a0, back ? b0 : dc + 1500)
            e.setRenderPipelineState(pso["mount"]!); e.setVertexBuffer(mvb, offset: 0, index: 0)
            e.drawIndexedPrimitives(type: .triangle, indexCount: world.mi.count, indexType: .uint32, indexBuffer: mib, indexBufferOffset: 0)
            e.setDepthStencilState(dsSky); e.setRenderPipelineState(pso["sky"]!); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.setDepthStencilState(dsOff)
            if let to { e.setRenderPipelineState(pso["trail"]!); e.setVertexBuffer(db, offset: to, index: 0); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: f.trails.count) }
            if let po { e.setRenderPipelineState(pso["part"]!); e.setVertexBuffer(db, offset: po, index: 0); e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: f.parts.count) }
            e.endEncoding()
        }
        func full(_ t: MTLTexture, _ name: String, _ set: (MTLRenderCommandEncoder) -> Void) {
            let p = MTLRenderPassDescriptor(); p.colorAttachments[0].texture = t; p.colorAttachments[0].loadAction = .dontCare; p.colorAttachments[0].storeAction = .store
            let e = cb.makeRenderCommandEncoder(descriptor: p)!; e.setRenderPipelineState(pso[name]!); set(e); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding()
        }
        full(half, "bright") { $0.setFragmentTexture(hdr, index: 0) }
        blur.encode(commandBuffer: cb, sourceTexture: half, destinationTexture: bloom)
        var post = V4(f.blur, aspect, f.dim, hudTex == nil ? 0 : 1)
        full(target, "post") { e in
            e.setFragmentBytes(&post, length: 16, index: 0); e.setFragmentTexture(hdr, index: 0); e.setFragmentTexture(bloom, index: 1); e.setFragmentTexture(hudTex ?? bloom, index: 2)
        }
        if let present { cb.present(present) }
        let s = sem
        cb.addCompletedHandler { [weak self] b in s.signal(); let ms = (b.gpuEndTime - b.gpuStartTime) * 1000; DispatchQueue.main.async { if let self { self.gpuMS += (ms - self.gpuMS) * 0.1 } }; if let e = b.error { print("GPU-Fehler:", e) }; done?(b.gpuEndTime - b.gpuStartTime) }
        cb.commit()
        if wait { cb.waitUntilCompleted() }
    }
}
