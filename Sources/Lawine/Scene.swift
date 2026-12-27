import simd
import Foundation

struct Inst { var m: M4; var c: V4 }
struct TV { var p: V4; var n: V4; var c = V4(); var e = V4() }
struct Part { var ps: V4; var c: V4 }
enum Prim: Int, CaseIterable { case box, sphere, cyl, cone, tree, gem, rock }

/// Materialcode in color.w: 1 matt, 2 verschneit, 3 leuchtend, 4 Eis, 5 Fels, 6 Schneehaube
struct DrawList {
    var fig = FigMesh()
    var l = [[Inst]](repeating: [], count: Prim.allCases.count)
    mutating func clear() { fig = FigMesh(); for i in l.indices { l[i].removeAll(keepingCapacity: true) } }
    mutating func add(_ p: Prim, _ m: M4, _ c: V3, _ mat: Float = 1) { l[p.rawValue].append(Inst(m: m, c: V4(c, mat))) }
    mutating func limb(_ a: V3, _ b: V3, _ r: Float, _ c: V3, _ mat: Float = 1, caps: Bool = true) {
        let v = b - a, len = simd_length(v); guard len > 1e-4 else { return }
        let q = v.y / len < -0.9999 ? Quat(angle: .pi, axis: V3(1, 0, 0)) : Quat(from: UP, to: v / len)
        add(.cyl, trs(a, q, V3(r, len, r)), c, mat)
        if caps { add(.sphere, trs(a, q, V3(repeating: r)), c, mat); add(.sphere, trs(b, q, V3(repeating: r)), c, mat) }
    }
}

struct MeshData { var v: [Float] = []; var ranges: [(Int, Int)] = [] }
func buildPrims() -> MeshData {
    var m = MeshData()
    func tri(_ a: V3, _ b: V3, _ c: V3, _ na: V3? = nil, _ nb: V3? = nil, _ nc: V3? = nil) {
        let f = safeNorm(simd_cross(b - a, c - a), UP)
        for (p, n) in [(a, na ?? f), (b, nb ?? f), (c, nc ?? f)] { m.v += [p.x, p.y, p.z, n.x, n.y, n.z] }
    }
    func part(_ f: () -> Void) { let s = m.v.count / 6; f(); m.ranges.append((s, m.v.count / 6 - s)) }
    func ring(_ i: Int, _ n: Int) -> V3 { let a = Float(i) / Float(n) * 2 * .pi; return V3(cos(a), 0, -sin(a)) }
    part { // Würfel -0.5...0.5
        for ax in 0..<3 { for s in [Float(-0.5), 0.5] {
            var n = V3(), a = V3(), b = V3(); n[ax] = s; a[(ax + 1) % 3] = 0.5; b[(ax + 2) % 3] = s > 0 ? 0.5 : -0.5
            tri(n - a - b, n + a - b, n + a + b); tri(n - a - b, n + a + b, n - a + b)
        } }
    }
    part { // Kugel
        let U = 16, W = 10
        func p(_ i: Int, _ j: Int) -> V3 { let t = Float(j) / Float(W) * .pi; return ring(i, U) * sin(t) + UP * -cos(t) }
        for j in 0..<W { for i in 0..<U {
            let a = p(i, j), b = p(i + 1, j), c = p(i + 1, j + 1), e = p(i, j + 1)
            tri(a, b, c, a, b, c); tri(a, c, e, a, c, e)
        } }
    }
    part { // Zylinder y 0...1
        for i in 0..<12 {
            let a = ring(i, 12), b = ring(i + 1, 12)
            tri(a, b, b + UP, a, b, b); tri(a, b + UP, a + UP, a, b, a); tri(UP, a + UP, b + UP); tri(V3(), b, a)
        }
    }
    part { for i in 0..<14 { let a = ring(i, 14), b = ring(i + 1, 14); tri(a, b, UP); tri(V3(), b, a) } }
    part { // Tanne: gezackte, hängende Astkränze
        let tiers = 6, n = 18
        for k in 0..<tiers {
            let f = Float(k) / Float(tiers), y0 = 0.10 + f * 0.80, r = 0.24 * (1 - f * 0.86), top = UP * min(1, y0 + 0.27 - f * 0.08)
            func p(_ i: Int) -> V3 {
                let w: Float = i % 2 == 0 ? 1 : 0.62
                return ring(i, n) * r * w * (0.9 + 0.2 * noise(Float(i % n) * 1.7, Float(k) * 3)) + UP * (y0 - (i % 2 == 0 ? 0.035 : 0))
            }
            for i in 0..<n { tri(p(i), p(i + 1), top); tri(p(i + 1), p(i), UP * (y0 + 0.05)) }
        }
        for i in 0..<6 { let a = ring(i, 6) * 0.028, b = ring(i + 1, 6) * 0.028; tri(a, b, b + UP * 0.2); tri(a, b + UP * 0.2, a + UP * 0.2) }
    }
    part { // Kristall
        for i in 0..<6 {
            let a = ring(i, 6), b = ring(i + 1, 6), u = UP * 0.68
            tri(a * 0.75, b * 0.75, b + u); tri(a * 0.75, b + u, a + u); tri(a + u, b + u, UP + V3(0.15, 0, 0))
        }
    }
    part { // Felsblock: verbeulte Kugel mit abgeflachten Kanten
        let U = 30, W = 20
        func p(_ i: Int, _ j: Int) -> V3 {
            let t = Float(j) / Float(W) * .pi, n = ring(i % U, U) * sin(t) + UP * -cos(t)
            let c = simd_max(simd_abs(n), V3(repeating: 0.001)), box = 1 / pow(pow(c.x, 5) + pow(c.y, 5) + pow(c.z, 5), 0.2)
            let q = n * 1.7 + 9, w = noise(q.x + q.y * 0.7, q.z - q.y * 0.4) * 0.6 + noise(q.x * 2.3 - q.y * 1.9, q.z * 2.3 + q.y) * 0.28
            return n * (lerp(1, box, 0.5) * (0.60 + w * 0.5))
        }
        func nn(_ i: Int, _ j: Int) -> V3 {
            if j == 0 { return -UP }; if j == W { return UP }
            return safeNorm(simd_cross(p(i + 1, j) - p(i + U - 1, j), p(i, j + 1) - p(i, j - 1)), UP)
        }
        for j in 0..<W { for i in 0..<U {
            let a = p(i, j), b = p(i + 1, j), c = p(i + 1, j + 1), e = p(i, j + 1), na = nn(i, j), nb = nn(i + 1, j), nc = nn(i + 1, j + 1), ne = nn(i, j + 1)
            tri(a, b, c, na, nb, nc); tri(a, c, e, na, nc, ne)
        } }
    }
    return m
}

struct Mood {
    var de: String, en: String
    var name: String { Language.english ? en : de }
    var sun: V3, sunCol: V3, sky: V3, ground: V3, top: V3, hor: V3
    var night: Float = 0, fog: Float = 0.0011, aurora: Float = 0
    static let all: [Mood] = [
        Mood(de: "Bergmorgen", en: "Alpine Morning", sun: V3(0.62, 0.55, -0.35), sunCol: V3(1.12, 0.93, 0.70), sky: V3(0.15, 0.24, 0.44), ground: V3(0.13, 0.16, 0.23),
             top: V3(0.022, 0.13, 0.52), hor: V3(0.38, 0.62, 0.93)),
        Mood(de: "Abendrot", en: "Sunset", sun: V3(-0.62, 0.27, -0.7), sunCol: V3(2.1, 0.95, 0.42), sky: V3(0.34, 0.24, 0.48), ground: V3(0.28, 0.16, 0.24),
             top: V3(0.22, 0.13, 0.36), hor: V3(1.0, 0.45, 0.30), fog: 0.0013),
        Mood(de: "Polarnacht", en: "Polar Night", sun: V3(0.5, 0.62, -0.4), sunCol: V3(0.24, 0.34, 0.58), sky: V3(0.055, 0.09, 0.21), ground: V3(0.04, 0.055, 0.12),
             top: V3(0.008, 0.016, 0.06), hor: V3(0.045, 0.085, 0.19), night: 1, fog: 0.0009, aurora: 1),
        Mood(de: "Goldstunde", en: "Golden Hour", sun: V3(0.62, 0.46, -0.45), sunCol: V3(1.45, 0.95, 0.47), sky: V3(0.21, 0.23, 0.34), ground: V3(0.27, 0.23, 0.22),
             top: V3(0.36, 0.42, 0.56), hor: V3(0.96, 0.80, 0.56), fog: 0.0015),
    ]
}

/// Statische Welt: Gelände, Bäume, Dorf, Schanzen, Schienen
final class World {
    let course: Course
    var tv: [TV] = [], ti: [UInt32] = []
    var chunks: [(d0: Float, d1: Float, start: Int, count: Int)] = []
    var statics = DrawList()
    var lamps: [V3] = []
    var mv: [TV] = [], mi: [UInt32] = []
    private var g = RNG(77)
    private var L: Float { course.length }

    init(_ c: Course) {
        course = c
        terrain(); kickers(); mountains(); props()
        for i in statics.l.indices { statics.l[i].sort { $0.m.columns.3.z > $1.m.columns.3.z } }
    }

    private func terrain() {
        var us: [Float] = []; var x: Float = -190
        while x < 190.5 { us.append(x); x += abs(x) < 78 ? 1.2 : (abs(x) < 110 ? 3 : 8) }
        let nc = us.count, d0: Float = -90, step: Float = 2
        let rows = Int((course.maxD - d0) / step), c = course
        tv = [TV](repeating: TV(p: V4(), n: V4()), count: rows * nc)
        tv.withUnsafeMutableBufferPointer { buf in
            let b = UncheckedBox(buf)
            DispatchQueue.concurrentPerform(iterations: rows) { r in
                let d = d0 + Float(r) * step, cx = c.center(d)
                for i in 0..<nc {
                    let x = cx + us[i], h = c.terrain(x, d)
                    b.v[r * nc + i] = TV(p: V4(x, h, -d, us[i]), n: V4(c.normal(x, d, kicker: -1), c.offTrack(x, d)), c: premul(c.paint(x, d)), e: V4(c.iceAt(x, d), 0, 0, 0))
                }
            }
        }
        var r = 0
        while r < rows - 1 {
            let e = min(r + 32, rows - 1), s = ti.count
            for a in r..<e { for i in 0..<nc - 1 {
                let p = UInt32(a * nc + i), q = p + UInt32(nc)
                ti += [p, p + 1, q, p + 1, q + 1, q]
            } }
            chunks.append((d0 + Float(r) * step, d0 + Float(e) * step, s, ti.count - s)); r = e
        }
    }

    private func kickers() {
        for k in course.kickers {
            let s = ti.count, nu = 14, nd = 18
            func vert(_ x: Float, _ y: Float, _ d: Float, _ n: V3, _ u: Float) -> UInt32 {
                tv.append(TV(p: V4(x, y, -d, u), n: V4(n, abs(u) - k.halfW + 0.45), c: premul(course.paint(x, min(d, k.d - 1.2))))); return UInt32(tv.count - 1)
            }
            let idx = course.kickers.firstIndex { $0.d == k.d && $0.u == k.u }!
            var grid: [[UInt32]] = []
            for j in 0...nd {
                let d = k.d - k.len + k.len * Float(j) / Float(nd)
                grid.append((0...nu).map { i in
                    let u = (Float(i) / Float(nu) * 2 - 1) * k.halfW, x = course.kickerX(k, d) + u
                    return vert(x, course.kickerY(k, x, d) + 0.02, d, course.normal(x, d, kicker: idx), u)
                })
            }
            for j in 0..<nd { for i in 0..<nu {
                let a = grid[j][i], b = grid[j][i + 1], c = grid[j + 1][i], e = grid[j + 1][i + 1]
                ti += [a, b, c, b, e, c]
            } }
            // Seiten- und Stirnflächen
            func wall(_ pts: [UInt32], _ n: V3) {
                var prev: (UInt32, UInt32)?
                for p in pts {
                    let v = tv[Int(p)].p, y = course.terrain(v.x, -v.z) - 0.3
                    let a = vert(v.x, v.y, -v.z, n, 0), b = vert(v.x, y, -v.z, n, 0)
                    if let q = prev { ti += [q.0, a, q.1, a, b, q.1] }
                    prev = (a, b)
                }
            }
            wall(grid.map { $0[0] }, V3(-1, 0, 0)); wall(grid.map { $0[nu] }, V3(1, 0, 0)); wall(grid[nd], V3(0, 0, -1))
            chunks.append((k.d - k.len, k.d, s, ti.count - s))
            for sd in [Float(-1), 1] {
                let x = course.kickerX(k, k.d) + sd * (k.halfW + 0.3), y = course.terrain(x, k.d)
                statics.limb(V3(x, y, -k.d), V3(x, y + k.h + 2, -k.d), 0.05, V3(0.9, 0.3, 0.05))
                statics.add(.box, trs(V3(x + sd * 0.45, y + k.h + 1.7, -k.d), Quat(angle: 0, axis: UP), V3(0.9, 0.55, 0.03)), V3(1, 0.42, 0.05))
            }
        }
    }

    private func mountains() {
        let na = 360, nr = 26
        func h(_ x: Float, _ z: Float) -> Float {
            let r = sqrt(x * x + z * z)
            var a: Float = 1, s: Float = 0, f: Float = 0.0017
            for _ in 0..<6 { let n = 1 - abs(noise(x * f + 31, z * f + 7) * 2 - 1); s += a * n * n; a *= 0.48; f *= 2.1 }
            let valley = 0.55 + 0.45 * smooth(-0.9, 0.3, z / r)
            return -420 + smooth(850, 2100, r) * 690 * s * valley
        }
        for j in 0..<nr { for i in 0...na {
            let a = Float(i) / Float(na) * 2 * .pi, r: Float = 850 + 2000 * Float(j) / Float(nr - 1)
            let x = cos(a) * r, z = sin(a) * r, e: Float = 12
            let n = simd_normalize(V3(-(h(x + e, z) - h(x - e, z)) / (2 * e), 1, -(h(x, z + e) - h(x, z - e)) / (2 * e)))
            mv.append(TV(p: V4(x, h(x, z), z, 0), n: V4(n, 0)))
        } }
        for j in 0..<nr - 1 { for i in 0..<na {
            let p = UInt32(j * (na + 1) + i), q = p + UInt32(na + 1); mi += [p, p + 1, q, p + 1, q + 1, q]
        } }
    }

    private func at(_ d: Float, _ side: Float, _ t: Float) -> V3 {
        let x = course.center(d) + side * (course.halfW(d) + t); return V3(x, course.terrain(x, d), -d)
    }
    static let coats: [V3] = [V3(0.8, 0.08, 0.1), V3(0.06, 0.3, 0.72), V3(0.95, 0.65, 0.05), V3(0.05, 0.55, 0.5), V3(0.75, 0.2, 0.5), V3(0.15, 0.5, 0.15), V3(0.9, 0.4, 0.08)]

    private func person(_ p: V3, face: Float) {
        let coat = Self.coats[Int(g.next() * 6.99)], hat = Self.coats[Int(g.next() * 6.99)], h = g.range(0.9, 1.08)
        let r = V3(cos(face), 0, sin(face)) * 0.12
        let hip = p + UP * 0.82 * h, ch = p + UP * 1.32 * h
        for s in [Float(-1), 1] {
            statics.limb(p + r * s, hip + r * s, 0.095, V3(0.07, 0.08, 0.13))
            let up = g.next() < 0.45
            statics.limb(ch + r * s * 1.9, ch + r * s * (up ? 3.4 : 2.6) + UP * (up ? 0.52 : -0.48), 0.07, coat)
        }
        statics.limb(hip, ch, 0.2, coat)
        statics.add(.sphere, trs(p + UP * 1.66 * h, Quat(angle: 0, axis: UP), V3(repeating: 0.135)), V3(0.85, 0.6, 0.47))
        statics.add(.sphere, trs(p + UP * 1.74 * h, Quat(angle: 0, axis: UP), V3(0.15, 0.12, 0.15)), hat)
    }
    private func hut(_ d: Float, _ side: Float, _ t: Float, _ s: V3) {
        let p = at(d, side, t), q = Quat(angle: side > 0 ? -.pi / 2 : .pi / 2, axis: UP), base = p - UP * 0.6
        func b(_ o: V3, _ sz: V3, _ c: V3, _ m: Float = 1, _ r: Quat = Quat(ix: 0, iy: 0, iz: 0, r: 1)) { statics.add(.box, trs(base + q.act(o), q * r, sz), c, m) }
        let wood = V3(0.27, 0.13, 0.06), dark = V3(0.16, 0.075, 0.035)
        b(V3(0, 0.6, 0), V3(s.x + 0.3, 1.6, s.z + 0.3), V3(0.42, 0.41, 0.4))
        var y: Float = 1.4
        while y < s.y { b(V3(0, y + 0.17, 0), V3(s.x, 0.31, s.z), y.truncatingRemainder(dividingBy: 0.8) < 0.4 ? wood : wood * 0.82); y += 0.35 }
        let rise = s.x * 0.24
        for k in 0..<6 { let f = Float(k) / 6; b(V3(0, y + rise * (f + 0.08), 0), V3(s.x * (1 - f), rise / 6 + 0.03, s.z * 0.98), wood * 0.9) }
        let ang = atan2(rise, s.x / 2), rl = (s.x / 2 + 1.1) / cos(ang)
        for sd in [Float(-1), 1] {
            let r = Quat(angle: -sd * ang, axis: V3(0, 0, 1)), c = V3(sd * (s.x / 4 + 0.5), y + rise * 0.5 - 0.13, 0)
            b(c, V3(rl, 0.16, s.z + 2.2), dark, 1, r); b(c + UP * 0.3, V3(rl, 0.45, s.z + 2.1), V3(0.92, 0.95, 1), 2, r)
        }
        let zf = s.z / 2 + 0.03
        for lvl in 0..<(s.y > 5 ? 2 : 1) {
            let wy = 2.35 + Float(lvl) * 2.4
            for i in 0..<3 {
                let x = (Float(i) - 1) * s.x * 0.31
                if lvl == 0 && i == 1 { b(V3(x, 1.95, zf), V3(1.1, 2.0, 0.1), dark); continue }
                b(V3(x, wy, zf), V3(1.05, 1.05, 0.08), V3(1.0, 0.72, 0.34), 3)
                b(V3(x, wy, zf + 0.05), V3(0.06, 1.1, 0.05), dark); b(V3(x, wy, zf + 0.05), V3(1.1, 0.06, 0.05), dark)
                for sd in [Float(-1), 1] { b(V3(x + sd * 0.8, wy, zf + 0.03), V3(0.45, 1.15, 0.08), V3(0.6, 0.07, 0.07)) }
            }
            if lvl == 1 { b(V3(0, 3.5, zf + 0.6), V3(s.x, 0.12, 1.3), dark); b(V3(0, 4.35, zf + 1.2), V3(s.x, 0.1, 0.1), wood)
                for i in 0...10 { b(V3((Float(i) / 10 - 0.5) * s.x, 3.95, zf + 1.2), V3(0.12, 0.8, 0.06), wood) } }
        }
        b(V3(s.x * 0.25, y + rise + 0.4, -s.z * 0.2), V3(0.8, 1.8, 0.8), V3(0.35, 0.3, 0.28), 2)
        for i in 0...14 { b(V3((Float(i) / 14 - 0.5) * (s.x + 1.6), y + rise * (1 - abs(Float(i) / 7 - 1)) - 0.35, zf + 1.05), V3(repeating: 0.09), Self.coats[i % 3] * 1.5 + 0.2, 3) }
    }
    private func arch(_ d: Float) {
        let c = V3(course.center(d), course.terrain(course.center(d), d), -d), R = course.halfW(d) * 0.62
        var prev: V3?
        for i in 0...24 {
            let a = Float(i) / 24 * .pi, p = c + V3(cos(a) * R, sin(a) * 7.8 - 0.4, 0)
            if let q = prev { statics.limb(q - (p - q) * 0.06, p + (p - q) * 0.06, 0.85, (i - 1) / 3 % 2 == 0 ? V3(1, 0.36, 0.03) : V3(0.93, 0.93, 0.95), 1, caps: false) }
            prev = p
        }
        statics.add(.box, trs(c + UP * 5.5, Quat(angle: 0, axis: UP), V3(R * 1.3, 1.5, 0.25)), V3(0.02, 0.04, 0.09))
        letters("LAWINE", c + V3(0, 5.5, 0.2), 1.0)
    }
    private static let neon: [V3] = [V3(0.08, 0.85, 1.6), V3(1.7, 0.42, 0.04), V3(1.5, 0.12, 0.95)]
    /// Kantiges Tor mit doppelten Leuchtbändern
    private func neonGate(_ d: Float, _ i: Int) {
        let c = V3(course.center(d), course.terrain(course.center(d), d), -d), w = course.halfW(d) + 1.5, q = Quat(angle: -course.heading(d), axis: UP), col = Self.neon[(i + course.index) % 3]
        let pts = [V3(-w - 2, -2, 0), V3(-w + 1, 7.5, 0), V3(-w * 0.62, 12.5, 0), V3(w * 0.62, 12.5, 0), V3(w - 1, 7.5, 0), V3(w + 2, -2, 0)]
        for k in 0..<5 {
            let a = pts[k], b = pts[k + 1], m = (a + b) / 2, l = simd_length(b - a), r = q * Quat(angle: atan2(b.y - a.y, b.x - a.x), axis: V3(0, 0, 1))
            statics.add(.box, trs(c + q.act(m), r, V3(l + 1.2, 2.3, 2.6)), V3(0.035, 0.05, 0.12), 2)
            for o in [Float(-0.45), 0.45] { for z in [Float(1.34), -1.34] { statics.add(.box, trs(c + q.act(m + V3(0, 0, z)) + r.act(V3(0, o, 0)), r, V3(l - 0.3, 0.26, 0.08)), col, 3) } }
        }
    }
    /// Kurvenbande mit leuchtenden Pfeilen in Fahrtrichtung
    private func fences() {
        var d: Float = 120, run = 0
        while d < L - 80 {
            let s = course.fenceSide(d), e = course.fenceSide(d + 3)
            guard s != 0, s == e else { d += 3; run = 0; continue }
            func p(_ d: Float) -> V3 { let x = course.center(d) + s * (course.halfW(d) + Course.fenceT); return V3(x, course.terrain(x, d) + 0.62, -d) }
            let a = p(d), b = p(d + 3), f = simd_normalize(b - a), q = basisQuat(forward: f, up: simd_cross(simd_cross(f, UP), f)), m = (a + b) / 2, l = simd_length(b - a)
            statics.add(.box, trs(m, q, V3(0.09, 1.15, l + 0.03)), run % 8 < 4 ? V3(0.03, 0.13, 0.42) : V3(0.02, 0.05, 0.16))
            statics.add(.box, trs(m + UP * 0.62, q, V3(0.16, 0.10, l + 0.03)), V3(0.05, 0.55, 1.1), 3)
            for k in 0..<2 { for v in [Float(-1), 1] {
                let o = q.act(V3(-s * 0.055, v * 0.19, (Float(k) - 0.5) * 1.45)), tilt = Quat(angle: v * -0.72, axis: V3(1, 0, 0))
                statics.add(.box, trs(m + o, q * tilt, V3(0.03, 0.15, 0.62)), V3(0.10, 0.75, 1.4), 3)
            } }
            if run % 2 == 0 { statics.limb(a - UP * 0.9, a + UP * 0.7, 0.06, V3(0.5, 0.52, 0.56), 1, caps: false) }
            d += 3; run += 1
        }
    }
    /// Seilbahn neben der Strecke
    private func lift() {
        let s: Float = course.index % 2 == 0 ? -1 : 1
        var prev: [V3] = [], d: Float = 10, i = 0
        while d < course.maxD - 40 {
            let x = course.center(d) * 0.55 + s * 52, y = course.terrain(x, d), t = V3(x, max(y + 15, course.base(d) + 26), -d)
            statics.limb(V3(x, y - 1, -d), t, 0.42, V3(0.20, 0.24, 0.30), 1, caps: false)
            statics.add(.box, trs(t, Quat(angle: 0, axis: UP), V3(7, 0.5, 0.7)), V3(0.20, 0.24, 0.30), 2)
            let e = [t + V3(-3.3, -0.2, 0), t + V3(3.3, -0.2, 0)]
            for (k, a) in prev.enumerated() {
                let b = e[k]; func at(_ f: Float) -> V3 { a + (b - a) * f - UP * 4 * f * (1 - f) * 2.2 }
                for n in 0..<8 { statics.limb(at(Float(n) / 8), at(Float(n + 1) / 8), 0.05, V3(0.06, 0.06, 0.07), 1, caps: false) }
                let f: Float = k == 0 ? 0.35 : 0.7, h = at(f), col = Self.coats[(i * 2 + k) % 7]
                statics.limb(h, h - UP * 1.6, 0.05, V3(0.1, 0.1, 0.1), 1, caps: false)
                statics.add(.box, trs(h - UP * 2.8, Quat(angle: 0, axis: UP), V3(1.9, 2.1, 2.5)), col, 2)
                statics.add(.box, trs(h - UP * 2.5, Quat(angle: 0, axis: UP), V3(1.96, 0.9, 2.2)), V3(0.75, 0.62, 0.38), 3)
            }
            prev = e; d += 88; i += 1
        }
    }
    /// 5x5-Pixelschrift aus Würfeln
    private func letters(_ s: String, _ c: V3, _ h: Float) {
        let font: [Character: [String]] = ["L": ["1", "1", "1", "1", "111"], "A": ["010", "101", "111", "101", "101"], "W": ["10001", "10001", "10101", "11011", "10001"],
                                           "I": ["1", "1", "1", "1", "1"], "N": ["1001", "1101", "1011", "1001", "1001"], "E": ["111", "1", "110", "1", "111"]]
        let w: [Character: Int] = ["L": 3, "A": 3, "W": 5, "I": 1, "N": 4, "E": 3]
        let px = h / 5, total = s.reduce(0) { $0 + w[$1]! + 1 } - 1
        var x = -Float(total) * px / 2
        for ch in s {
            for (r, row) in font[ch]!.enumerated() { for (k, b) in row.enumerated() where b == "1" {
                statics.add(.box, trs(c + V3(x + (Float(k) + 0.5) * px, (2 - Float(r)) * px, 0), Quat(angle: 0, axis: UP), V3(px, px, 0.1)), V3(0.75, 0.95, 1), 3)
            } }
            x += Float(w[ch]! + 1) * px
        }
    }

    private func props() {
        for t in course.trees {
            let green = V3(0.035, 0.085, 0.06) * g.range(0.8, 1.3)
            statics.add(.tree, trs(t.pos, Quat(angle: g.range(0, 6.28), axis: UP), V3(t.h * 0.88, t.h, t.h * 0.88)), green, 2)
        }
        for r in course.rails {
            for i in 0..<r.pts.count - 1 {
                statics.limb(r.pts[i] - UP * 0.09, r.pts[i + 1] - UP * 0.09, 0.1, i % 6 < 3 ? V3(0.95, 0.45, 0.04) : V3(0.07, 0.25, 0.75))
                if i % 2 == 0 { let p = r.pts[i]; statics.limb(p - UP * 0.1, V3(p.x, course.terrain(p.x, -p.z) - 0.2, p.z), 0.06, V3(0.12, 0.13, 0.16), 1, caps: false) }
            }
        }
        for k in course.rocks {
            let q = Quat(angle: g.range(0, 6.28), axis: UP), tone = simd_mix(V3(0.30, 0.235, 0.17), V3(0.20, 0.20, 0.22), V3(repeating: g.next()))
            statics.add(.rock, trs(k.pos + UP * k.h * 0.28, q, V3(k.r * 1.12, k.h, k.r * 1.12)), tone, 5)
            // dicke Schneehaube mit Überhang
            statics.add(.rock, trs(k.pos + UP * k.h * 1.02, q, V3(k.r * 1.10, min(k.h * 0.26, 2.4), k.r * 1.10)), V3(0.92, 0.95, 1), 6)
        }
        for d in course.rockGates {
            let x = course.center(d), w = course.halfW(d) + 9, y = course.terrain(x, d) + 21
            for i in 0..<5 { let f = Float(i) / 2 - 1
                let c = V3(x + f * w, y - f * f * 5, -d + g.range(-1, 1)), q = Quat(angle: g.range(-0.3, 0.3), axis: V3(0, 0, 1)) * Quat(angle: Float(i) * 1.3, axis: UP)
                statics.add(.rock, trs(c, q, V3(8.5, 4.6, 7)), V3(0.27, 0.215, 0.165), 5)
                statics.add(.rock, trs(c + UP * 3.1, Quat(angle: Float(i) * 1.3, axis: UP), V3(8.3, 1.7, 6.9)), V3(0.92, 0.95, 1), 6)
                if i > 0 && i < 4 { for k in 0..<3 { let il = g.range(1.2, 3.2); statics.add(.cone, trs(c + V3(Float(k - 1) * 2.3, -2.3, g.range(-2, 2)), Quat(angle: .pi, axis: V3(1, 0, 0)), V3(0.22, il, 0.22)), V3(0.5, 0.8, 0.95), 4) } }
            }
        }
        for (i, d) in course.gates.enumerated() { neonGate(d, i) }
        fences(); lift()
        arch(24); arch(L)
        // Start- und Zieldorf sowie einzelne Hütten
        for (d, s, t, z) in [(Float(44), Float(1), Float(9), V3(11, 6.2, 8)), (40, -1, 9, V3(8, 3.9, 6)), (66, -1, 10, V3(10, 6.2, 8)), (74, 1, 11, V3(8, 3.9, 7)), (102, -1, 11, V3(8, 3.9, 6)),
                             (660, 1, 11, V3(8, 3.9, 6)), (1290, -1, 12, V3(9, 6.2, 7)), (1700, 1, 11, V3(8, 3.9, 6)), (2170, -1, 11, V3(8, 3.9, 6)), (2560, 1, 12, V3(9, 6.2, 7)),
                             (L - 50, 1, 10, V3(11, 6.2, 8)), (L - 30, -1, 10, V3(9, 6.2, 8)), (L + 20, 1, 10, V3(8, 3.9, 6)), (L + 40, -1, 10, V3(11, 6.2, 8)), (L + 80, 1, 10, V3(9, 6.2, 8))] { hut(d, s, t, z) }
        func crowd(_ a: Float, _ b: Float, _ n: Int) {
            for _ in 0..<n { let s: Float = g.next() < 0.5 ? -1 : 1; person(at(g.range(a, b), s, g.range(0.8, 4)), face: g.range(-0.5, 0.5) + .pi / 2) }
        }
        crowd(12, 95, 90); crowd(L - 60, L + 80, 130)
        for k in course.kickers where k.h > 4.5 && !k.alt { crowd(k.d - 8, k.d + 14, 20) }
        var d: Float = 20, i = 0
        while d < course.maxD - 60 {
            for s in [Float(-1), 1] {
                let p = at(d, s, 0.4), c = s < 0 ? V3(0.85, 0.07, 0.08) : V3(0.05, 0.22, 0.8)
                statics.limb(p, p + UP * 1.9, 0.05, c)
                statics.add(.sphere, trs(p + UP * 2.1, Quat(angle: 0, axis: UP), V3(0.3, 0.3, 0.06)), c)
            }
            if i % 2 == 0 {
                let s: Float = i % 4 == 0 ? 1 : -1, p = at(d + 9, s, 2.2), top = p + UP * 5
                statics.limb(p, top, 0.08, V3(0.04, 0.045, 0.06))
                statics.add(.box, trs(top + UP * 0.3, Quat(angle: 0, axis: UP), V3(0.4, 0.55, 0.4)), V3(1.0, 0.74, 0.38), 3)
                statics.add(.cone, trs(top + UP * 0.58, Quat(angle: 0, axis: UP), V3(0.42, 0.35, 0.42)), V3(0.05, 0.05, 0.06), 2)
                lamps.append(top + UP * 0.3)
            }
            d += 32; i += 1
        }
        for p in course.track.drops { for s in [Float(-1), 1] { for _ in 0..<(course.index == 2 ? 4 : 2) {
            let q = at(p + g.range(-6, 12), s, g.range(2.5, 6))
            for _ in 0..<6 {
                let w = g.range(0.4, 0.95), a = g.range(0, 6.28), t = g.range(0.1, 0.65)
                statics.add(.gem, trs(q + V3(g.range(-1, 1), -0.5, g.range(-1, 1)), Quat(angle: t, axis: V3(cos(a), 0, sin(a))), V3(w, g.range(2, 4.8), w)), V3(0.3, 0.68, 0.85), 4)
            }
        } } }
        // Heißluftballons
        for (d, x, h) in [(Float(500), Float(-130), Float(20)), (1250, 150, 0), (2250, -150, 15), (L - 100, 130, 10)] {
            let c = V3(course.center(d) + x, course.base(d) + 95 + h, -d)
            for k in 0..<5 { let y = Float(k - 2) * 3.0, r = sqrt(max(0, 81 - y * y)); statics.add(.sphere, trs(c + UP * y, Quat(angle: 0, axis: UP), V3(r, 4.4, r)), k % 2 == 0 ? V3(0.9, 0.3, 0.08) : V3(0.06, 0.5, 0.55)) }
            statics.add(.box, trs(c - UP * 14, Quat(angle: 0, axis: UP), V3(2, 1.6, 2)), V3(0.3, 0.17, 0.08))
            for s in [V3(1, 0, 1), V3(-1, 0, 1), V3(1, 0, -1), V3(-1, 0, -1)] { statics.limb(c - UP * 13.2 + s, c - UP * 6 + s * 3, 0.04, V3(0.1, 0.1, 0.1), 1, caps: false) }
        }
    }
}
func premul(_ c: V4) -> V4 { V4(c.x * c.w, c.y * c.w, c.z * c.w, c.w) }
struct UncheckedBox<T>: @unchecked Sendable { let v: UnsafeMutableBufferPointer<T>; init(_ v: UnsafeMutableBufferPointer<T>) { self.v = v } }
