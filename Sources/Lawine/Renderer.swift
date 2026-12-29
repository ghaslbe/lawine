import Metal
import MetalKit
import MetalPerformanceShaders
import simd

struct Uniforms {
    var viewProj = M4(), lightVP = M4(), invViewProj = M4()
    var cam = V4(), sunDir = V4(), sunCol = V4(), ambSky = V4(), ambGround = V4(), skyTop = V4(), skyHor = V4(), params = V4(), camRight = V4(), camUp = V4(), theme = V4()
    var l0 = V4(), l1 = V4(), l2 = V4(), l3 = V4(), l4 = V4(), l5 = V4(), l6 = V4(), l7 = V4()
    var m0 = V4(), m1 = V4(), m2 = V4(), m3 = V4(), m4 = V4(), m5 = V4(), m6 = V4(), m7 = V4(), n0 = V4(), n1 = V4(), n2 = V4(), n3 = V4()
}
struct Camera { var eye = V3(0, 5, 10), target = V3(), up = UP, fov: Float = 1.1
    /// genaue Lage in der gebogenen Welt, falls schon bekannt
    var world: (eye: V3, target: V3)? }

struct Frame {
    var cam = Camera(), focus = V3(), mood = Mood.all[0], time: Float = 0
    var blur: Float = 0, dim: Float = 0, flash: Float = 0, glow = V3()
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
    private var bendBuf: MTLBuffer!, chunkBall: [V4] = [], blockBall: [Int: V4] = [:]
    private static let block: Float = 60
    /// Biegetabelle für die Shader und Hüllkugeln, damit nur Sichtbares gezeichnet wird
    private func prepare() {
        let p = world.course.path, t = [V4(0, 0, 0, Float(p.table.count))] + p.table + [p.table.last!]
        bendBuf = t.withUnsafeBytes { dev.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)! }
        func ball(_ q: [V3], _ pad: Float) -> V4 {
            guard var lo = q.first else { return V4() }; var hi = lo
            for v in q { lo = simd_min(lo, v); hi = simd_max(hi, v) }
            return V4((lo + hi) / 2, simd_length(hi - lo) / 2 + pad)
        }
        chunkBall = world.chunks.map { c in ball(stride(from: c.start, to: c.start + c.count, by: 31).map { let v = world.tv[Int(world.ti[$0])].p; return p.bend(V3(v.x, v.y, v.z)) }, 8) }
        var g: [Int: [V3]] = [:]
        for l in world.statics.l { for i in l { let q = i.m.columns.3; g[Int(floor(-q.z / Self.block)), default: []].append(p.bend(V3(q.x, q.y, q.z))) } }
        blockBall = g.mapValues { ball($0, 34) }
        // w über 100: weißes Flutlicht, sonst warmes Licht
        nightLamps = !world.course.flow ? [] : world.lamps.map { V4(p.bend($0), 1.3) } + world.torches.map { V4(p.bend($0 + UP * 0.4), 1.7) } + world.floods.map { V4(p.bend($0.p), 100.95) }
    }
    private var nightLamps: [V4] = []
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
        prepare()
        try make("terrain", "terrainV", "terrainF"); try make("mesh", "meshV", "meshF"); try make("mount", "mountV", "mountF"); try make("sky", "fullV", "skyF")
        try make("fig", "figV", "figF"); try make("part", "partV", "partF", blend: true); try make("trail", "trailV", "trailF", blend: true)
        try make("terrainS", "terrainS", nil, kind: 1); try make("meshS", "meshS", nil, kind: 1); try make("figS", "figS", nil, kind: 1)
        try make("bright", "fullV", "brightF", kind: 2); try make("post", "fullV", "postF", kind: 3)
    }

    /// Etappen eines langen Rennens liegen fertig bereit, damit der Übergang ohne Ruckeln klappt
    private typealias Pack = (MTLBuffer, MTLBuffer, MTLBuffer, MTLBuffer, [MTLBuffer?], [[Float]], MTLBuffer, [V4], [Int: V4], [V4])
    private var packs: [ObjectIdentifier: Pack] = [:]
    func preload(_ ws: [World]) {
        packs = [:]; let now = world
        for w in ws { setWorld(w); packs[ObjectIdentifier(w)] = (tvb, tib, mvb, mib, statics, staticZ, bendBuf, chunkBall, blockBall, nightLamps) }
        if !ws.isEmpty { setWorld(now) }
    }
    func setWorld(_ w: World) {
        if let p = packs[ObjectIdentifier(w)] { world = w; (tvb, tib, mvb, mib, statics, staticZ, bendBuf, chunkBall, blockBall, nightLamps) = (p.0, p.1, p.2, p.3, p.4, p.5, p.6, p.7, p.8, p.9); return }
        func buf<T>(_ a: [T]) -> MTLBuffer { a.withUnsafeBytes { dev.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)! } }
        world = w; tvb = buf(w.tv); tib = buf(w.ti); mvb = buf(w.mv); mib = buf(w.mi)
        statics = w.statics.l.map { $0.isEmpty ? nil : buf($0) }; staticZ = w.statics.l.map { $0.map { -$0.m.columns.3.z } }; prepare()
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
        let aspect = Float(target.width) / Float(target.height), flat = f.cam, path = world.course.path
        var c = flat; c.eye = flat.world?.eye ?? path.bend(flat.eye); c.target = flat.world?.target ?? path.bend(flat.target); c.up = path.turn(flat.up, -flat.eye.z)
        let view = lookAt(eye: c.eye, target: c.target, up: c.up)
        var u = Uniforms()
        u.viewProj = perspective(fovY: c.fov, aspect: aspect, near: 0.25, far: 4200) * view
        u.invViewProj = u.viewProj.inverse
        let sun = simd_normalize(f.mood.sun), R: Float = 78
        // Schattenkarte am Texelraster ausrichten, damit nichts flimmert
        let fw = safeNorm(V3(c.target.x - c.eye.x, 0, c.target.z - c.eye.z), V3(0, 0, -1))
        let lv = lookAt(eye: sun, target: V3(), up: UP), foc = path.bend(f.focus) + fw * 48
        var lc = lv * V4(foc, 1); let tx = 2 * R / 3072
        lc.x = floor(lc.x / tx) * tx; lc.y = floor(lc.y / tx) * tx
        u.lightVP = ortho(R, near: -260, far: 260) * translation(-V3(lc.x, lc.y, lc.z)) * lv
        let m = f.mood
        u.cam = V4(c.eye, 1); u.sunDir = V4(sun, 0); u.sunCol = V4(m.sunCol, 0); u.ambSky = V4(m.sky, 0); u.ambGround = V4(m.ground, 0)
        u.skyTop = V4(m.top, 0); u.skyHor = V4(m.hor, 0); u.params = V4(f.time, m.night, m.fog, m.aurora)
        if f.flash > 0 { let k = f.flash * 0.6, c = V4(0.75, 0.85, 1.15, 0); u.ambSky += c * (0.9 * k); u.ambGround += c * (0.5 * k); u.skyHor += c * (0.7 * k); u.skyTop += c * (0.45 * k) }      // Blitz
        let gl = V4(f.glow, 0); u.ambSky += gl * 0.30; u.ambGround += gl * 0.15; u.skyHor += gl * 0.05        // Widerschein des Feuerwerks
        u.camRight = V4(view.columns.0.x, view.columns.1.x, view.columns.2.x, 0); u.camUp = V4(view.columns.0.y, view.columns.1.y, view.columns.2.y, 0)
        u.theme = V4(world.course.track.theme == .lava ? 1 : 0, world.course.track.theme == .powder ? 1 : 0, world.course.track.theme.code, 0)
        u.theme.w = 8
        if m.night > 0 && !nightLamps.isEmpty {       // offener Berg: 20 Lichter rund um einen Punkt vor dem Fahrer, zum Rand hin ausgeblendet
            let dark = 1 - 0.48 * m.night; u.sunCol *= dark; u.ambSky *= dark; u.ambGround *= dark      // die Lampen sollen den Schnee beleuchten, nicht der Mond
            let at = path.bend(f.focus) + fw * 38
            let near = nightLamps.map { (q: V4) -> (l: V4, r: Float) in (q, simd_distance(V3(q.x, q.y, q.z), at)) }.filter { $0.r < 130 }.sorted { $0.r < $1.r }.prefix(20)
            let end = near.count == 20 ? near.last!.r : 130
            withUnsafeMutablePointer(to: &u.l0) { p in p.withMemoryRebound(to: V4.self, capacity: 20) { p in for (i, q) in near.enumerated() { var l = q.l; let k = smooth(end, end * 0.75, q.r) * smooth(0, 0.4, m.night); l.w = l.w > 100 ? 100 + (l.w - 100) * k : l.w * k; p[i] = l } } }
            u.theme.w = 20
        } else if m.night > 0 || u.theme.x > 0 {
            let near = world.lamps.sorted { simd_distance_squared($0, f.focus) < simd_distance_squared($1, f.focus) }.prefix(8).map { V4(path.bend($0), u.theme.x > 0 ? 0.6 : 1.5) }
            withUnsafeMutablePointer(to: &u.l0) { p in for (i, l) in near.enumerated() { p[i] = l } }
        }
        let lists = f.list.l.map { push($0) }, po = push(f.parts), to = push(f.trails), fv = push(f.list.fig.v), fi = push(f.list.fig.i)
        func figDraw(_ e: MTLRenderCommandEncoder, _ p: String) {
            guard let fv, let fi else { return }
            e.setRenderPipelineState(pso[p]!); e.setVertexBuffer(db, offset: fv, index: 0)
            e.drawIndexedPrimitives(type: .triangle, indexCount: f.list.fig.i.count, indexType: .uint32, indexBuffer: db, indexBufferOffset: fi)
        }
        let dc = -flat.eye.z, back = flat.target.z - flat.eye.z > 0.3 * simd_length(flat.target - flat.eye), curvy = !path.turns.isEmpty
        let vp = u.viewProj.transpose, r0: V4 = vp.columns.0, r1: V4 = vp.columns.1, r3: V4 = vp.columns.3
        let raw: [V4] = [r3 + r0, r3 - r0, r3 + r1, r3 - r1]
        let planes: [V4] = raw.map { (p: V4) -> V4 in p / simd_length(V3(p.x, p.y, p.z)) }
        func seen(_ b: V4) -> Bool { planes.allSatisfy { simd_dot($0, V4(b.x, b.y, b.z, 1)) > -b.w } }
        let cb = queue.makeCommandBuffer()!

        /// Zusammenhängende sichtbare Abschnitte entlang der Strecke
        func visible(_ a: Float, _ b: Float) -> [(Float, Float)] {
            var out: [(Float, Float)] = [], i = Int(floor(a / Self.block))
            while Float(i) * Self.block < b { if let s = blockBall[i], seen(s) { let x = Float(i) * Self.block; if let l = out.last, l.1 >= x { out[out.count - 1].1 = x + Self.block } else { out.append((x, x + Self.block)) } }; i += 1 }
            return out
        }
        func statDraw(_ e: MTLRenderCommandEncoder, _ a: Float, _ b: Float, simple: Bool = false) {
            for (i, z) in staticZ.enumerated() where !z.isEmpty {
                func lb(_ v: Float) -> Int { var l = 0, h = z.count; while l < h { let m = (l + h) / 2; if z[m] < v { l = m + 1 } else { h = m } }; return l }
                func run(_ a: Float, _ b: Float, _ k: Int) {
                    guard a < b else { return }; let s = lb(a), n = lb(b) - s; guard n > 0 else { return }
                    e.setVertexBuffer(statics[i], offset: s * MemoryLayout<Inst>.stride, index: 2)
                    e.drawPrimitives(type: .triangle, vertexStart: ranges[k].0, vertexCount: ranges[k].1, instanceCount: n)
                }
                // Bäume: nah mit einzelnen Ästen und Blättern, fern (und im Schatten) die einfache Form
                let far = i == Prim.fir.rawValue ? Prim.tree.rawValue : i == Prim.leaf.rawValue ? Prim.puff.rawValue : i
                if far == i { run(a, b, i) } else if simple { run(a, b, far) } else { let R: Float = i == Prim.leaf.rawValue ? 55 : 72, n0 = back ? dc - R : dc - 6, n1 = back ? dc + 6 : dc + R; run(a, min(b, n0), far); run(max(a, n0), min(b, n1), i); run(max(a, n1), b, far) }
            }
        }
        func dynDraw(_ e: MTLRenderCommandEncoder) {
            for (i, o) in lists.enumerated() { if let o { e.setVertexBuffer(db, offset: o, index: 2)
                e.drawPrimitives(type: .triangle, vertexStart: ranges[i].0, vertexCount: ranges[i].1, instanceCount: f.list.l[i].count) } }
        }
        func terr(_ e: MTLRenderCommandEncoder, _ a: Float, _ b: Float, cull: Bool = false) {
            e.setVertexBuffer(tvb, offset: 0, index: 0)
            for (i, c) in world.chunks.enumerated() where c.d1 > a && c.d0 < b && (!cull || seen(chunkBall[i])) { e.drawIndexedPrimitives(type: .triangle, indexCount: c.count, indexType: .uint32, indexBuffer: tib, indexBufferOffset: c.start * 4) }
        }
        let us = MemoryLayout<Uniforms>.stride
        do {
            let p = MTLRenderPassDescriptor(); p.depthAttachment.texture = shadowTex; p.depthAttachment.loadAction = .clear; p.depthAttachment.storeAction = .store; p.depthAttachment.clearDepth = 1
            let e = cb.makeRenderCommandEncoder(descriptor: p)!; e.setDepthStencilState(dsOn); e.setDepthClipMode(.clamp); e.setDepthBias(1, slopeScale: 1.5, clamp: 0.01)
            e.setVertexBytes(&u, length: us, index: 1)
            let fd = -f.focus.z + (back ? -48 : 48); e.setVertexBuffer(bendBuf, offset: 0, index: 3)
            e.setRenderPipelineState(pso["terrainS"]!); terr(e, fd - 130, fd + 130)
            e.setRenderPipelineState(pso["meshS"]!); e.setVertexBuffer(prim, offset: 0, index: 0); statDraw(e, fd - 130, fd + 130, simple: true); dynDraw(e); figDraw(e, "figS")
            e.endEncoding()
        }
        do {
            let p = MTLRenderPassDescriptor(); let a = p.colorAttachments[0]!; a.texture = msaa; a.resolveTexture = hdr; a.loadAction = .dontCare; a.storeAction = .multisampleResolve
            p.depthAttachment.texture = depth; p.depthAttachment.loadAction = .clear; p.depthAttachment.storeAction = .dontCare; p.depthAttachment.clearDepth = 1
            let e = cb.makeRenderCommandEncoder(descriptor: p)!
            e.setVertexBytes(&u, length: us, index: 1); e.setFragmentBytes(&u, length: us, index: 1); e.setFragmentTexture(shadowTex, index: 0)
            e.setDepthStencilState(dsOn)
            let a0 = back ? dc - 700 : curvy ? dc - 480 : dc - 60, b0 = back ? dc + (curvy ? 480 : 60) : dc + 1100; e.setVertexBuffer(bendBuf, offset: 0, index: 3)
            e.setRenderPipelineState(pso["mesh"]!); e.setVertexBuffer(prim, offset: 0, index: 0); dynDraw(e); for s in visible(a0, b0) { statDraw(e, s.0, s.1) }; figDraw(e, "fig")
            e.setRenderPipelineState(pso["terrain"]!); terr(e, a0, back ? b0 : dc + 1500, cull: true)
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
        let sp = u.viewProj * V4(c.eye + sun * 1000, 1), vis: Float = sp.w > 0 ? 1 - m.night : 0
        var post = [V4(f.blur, aspect, f.dim, hudTex == nil ? 0 : 1), V4(sp.x / max(sp.w, 0.001) * 0.5 + 0.5, 0.5 - sp.y / max(sp.w, 0.001) * 0.5, vis, 0)]
        full(target, "post") { e in
            e.setFragmentBytes(&post, length: 32, index: 0); e.setFragmentTexture(hdr, index: 0); e.setFragmentTexture(bloom, index: 1); e.setFragmentTexture(hudTex ?? bloom, index: 2)
        }
        if let present { cb.present(present) }
        let s = sem
        cb.addCompletedHandler { [weak self] b in s.signal(); let ms = (b.gpuEndTime - b.gpuStartTime) * 1000; DispatchQueue.main.async { if let self { self.gpuMS += (ms - self.gpuMS) * 0.1 } }; if let e = b.error { print("GPU-Fehler:", e) }; done?(b.gpuEndTime - b.gpuStartTime) }
        cb.commit()
        if wait { cb.waitUntilCompleted() }
    }
}
