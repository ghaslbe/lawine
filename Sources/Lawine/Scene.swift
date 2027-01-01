import simd
import Foundation

struct Inst { var m: M4; var c: V4 }
struct TV { var p: V4; var n: V4; var c = V4(); var e = V4() }
struct Part { var ps: V4; var c: V4 }
enum Prim: Int, CaseIterable { case box, sphere, cyl, cone, tree, gem, rock, puff, fir, leaf, ball }

/// Materialcode in color.w: 1 matt, 2 verschneit, 3 leuchtend, 4 Eis, 5 Fels, 6 Schneehaube, 7 Lava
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
    part { // Büschel: grobe, beulige Kugel mit wenigen Dreiecken
        func p(_ i: Int, _ j: Int) -> V3 { let t = Float(j) / 5 * .pi, n = ring(i % 9, 9) * sin(t) + UP * -cos(t); return n * (j == 0 || j == 5 ? 0.85 : 0.82 + 0.34 * noise(Float(i % 9) * 1.7 + 3, Float(j) * 2.3)) }
        for j in 0..<5 { for i in 0..<9 { let a = p(i, j), b = p(i + 1, j), c = p(i + 1, j + 1), e = p(i, j + 1); let n = { (v: V3) -> V3 in safeNorm(v, UP) }; tri(a, b, c, n(a), n(b), n(c)); tri(a, c, e, n(a), n(c), n(e)) } }
    }
    // Länge der Normalen = Helligkeit: innen dunkel, an den Spitzen hell
    func leafy(_ a: V3, _ b: V3, _ c: V3, _ n: V3, _ l: V3) { tri(a, b, c, n * l.x, n * l.y, n * l.z) }
    part { // Fichte aus einzelnen hängenden Ästen
        let count = 150
        for i in 0..<count {        // Äste in einer Spirale, jeder mit eigener Höhe, Länge und Neigung
            let f = pow((Float(i) + 0.5) / Float(count), 1.25), s = noise(Float(i) * 3.7, 4.2), s2 = noise(Float(i) * 1.9 + 40, 8.1), y = 0.10 + 0.87 * f + (s - 0.5) * 0.035, ang = Float(i) * 2.39996 + (s2 - 0.5) * 0.7
            let dir = V3(cos(ang), 0, sin(ang)), sd = V3(-dir.z, 0, dir.x), r = (0.235 * pow(1 - f, 0.8) + 0.02) * (0.72 + 0.56 * s2), w = r * 0.27 + 0.007, drop = r * (0.72 - 0.55 * f + 0.3 * (s - 0.5)), roll = (s - 0.5) * 0.9
            func P(_ u: Float, _ v: Float) -> V3 { let side: V3 = sd * (w * v), rise: Float = y + r * 0.16 * u - drop * u * u - abs(v) * w * 0.55 + v * w * roll; return dir * (r * u) + side + UP * rise }
            let root = P(0.02, 0), mid = P(0.55, 0), tip = P(1, 0), shade = 0.75 + 0.25 * s
            for q in [Float(-1), 1] {
                let l1 = P(0.36, q), nt = P(0.47, q * 0.40), l2 = P(0.68, q * 0.80), n2 = P(0.76, q * 0.28), up = safeNorm(UP * 0.75 + dir * 0.55 + sd * (q * 0.45 + roll), UP)
                leafy(root, l1, nt, up, V3(0.28, 0.95, 0.62) * shade); leafy(root, nt, mid, up, V3(0.28, 0.62, 0.6) * shade); leafy(mid, nt, l2, up, V3(0.6, 0.62, 1) * shade); leafy(mid, l2, n2, up, V3(0.6, 1, 0.8) * shade); leafy(mid, n2, tip, up, V3(0.6, 0.8, 1) * shade)
                let dn = safeNorm(dir * 0.6 - UP * 0.7 + sd * q * 0.3, UP), lo = UP * -0.005
                leafy(root + lo, l1 + lo, tip + lo, dn, V3(0.18, 0.4, 0.45))
            }
        }
        for i in 0..<7 { let a = ring(i, 7) * 0.05 + UP * 0.12, b = ring(i + 1, 7) * 0.05 + UP * 0.12; leafy(a, b, UP * 0.96, safeNorm(a + b, UP), V3(0.15, 0.15, 0.3)) }      // dunkler Kern
        for i in 0..<5 { let a = ring(i, 5) * 0.014 + UP * 0.93, b = ring(i + 1, 5) * 0.014 + UP * 0.93; leafy(a, b, UP * 1.03, safeNorm(a - UP * 0.93, UP), V3(0.8, 0.8, 1)) }
    }
    part { // Laub: viele kleine Blätter um einen dunklen Kern
        for i in 0..<340 {
            let y = 1 - 2 * (Float(i) + 0.5) / 340, a = Float(i) * 2.39996, q = sqrt(max(0, 1 - y * y)), n = V3(cos(a) * q, y, sin(a) * q), h = noise(Float(i) * 1.37, 7.7), lump = 0.72 + 0.42 * noise(n.x * 2.2 + 5, n.z * 2.2 + n.y * 1.7 + 9)
            let c = n * lump, t = safeNorm(simd_cross(n, V3(0.3, 1, 0.2)), V3(1, 0, 0)), b = simd_cross(n, t), g = Float(i) * 1.9, u = t * cos(g) + b * sin(g), v = b * cos(g) - t * sin(g), s = 0.095 + 0.06 * h, l = 0.62 + 0.38 * h, o = n * 0.09 * (h - 0.5), nn = safeNorm(n + u * (h - 0.5) * 1.1, UP)
            leafy(c - u * s, c + v * s * 0.62 + o, c + u * s, safeNorm(nn + v * 0.35, UP), V3(l * 0.8, l, l)); leafy(c - u * s, c + u * s, c - v * s * 0.62 - o, safeNorm(nn - v * 0.35, UP), V3(l * 0.8, l, l))
        }
        func p(_ i: Int, _ j: Int) -> V3 { let t = Float(j) / 4 * .pi, n = ring(i % 8, 8) * sin(t) + UP * -cos(t); return n * 0.78 }
        for j in 0..<4 { for i in 0..<8 { let a = p(i, j), b = p(i + 1, j), c = p(i + 1, j + 1), e = p(i, j + 1); leafy(a, b, c, safeNorm(a + b + c, UP), V3(repeating: 0.42)); leafy(a, c, e, safeNorm(a + c + e, UP), V3(repeating: 0.42)) } }
    }
    part { // kleine Kugel für Lämpchen, Köpfe, Gelenke
        func p(_ i: Int, _ j: Int) -> V3 { let t = Float(j) / 5 * .pi; return ring(i, 8) * sin(t) + UP * -cos(t) }
        for j in 0..<5 { for i in 0..<8 { let a = p(i, j), b = p(i + 1, j), c = p(i + 1, j + 1), e = p(i, j + 1); if j > 0 { tri(a, b, c, a, b, c) }; if j < 4 { tri(a, c, e, a, c, e) } } }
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
        Mood(de: "Glutnacht", en: "Ember Night", sun: V3(-0.45, 0.42, -0.6), sunCol: V3(0.95, 0.42, 0.26), sky: V3(0.17, 0.085, 0.10), ground: V3(0.24, 0.075, 0.03),
             top: V3(0.035, 0.012, 0.03), hor: V3(0.42, 0.10, 0.035), night: 0.6, fog: 0.0013),
        Mood(de: "Blaue Stunde", en: "Blue Hour", sun: V3(0.7, 0.24, -0.55), sunCol: V3(1.25, 0.55, 0.62), sky: V3(0.15, 0.19, 0.42), ground: V3(0.12, 0.11, 0.24),
             top: V3(0.03, 0.05, 0.24), hor: V3(0.72, 0.36, 0.52), night: 0.35, fog: 0.0011),
        Mood(de: "Schneetreiben", en: "Whiteout", sun: V3(0.4, 0.5, -0.5), sunCol: V3(0.80, 0.78, 0.76), sky: V3(0.30, 0.35, 0.44), ground: V3(0.22, 0.24, 0.29),
             top: V3(0.24, 0.33, 0.48), hor: V3(0.70, 0.77, 0.86), fog: 0.0021),
        Mood(de: "Geisterstunde", en: "Witching Hour", sun: V3(-0.5, 0.5, -0.6), sunCol: V3(0.30, 0.52, 0.52), sky: V3(0.075, 0.14, 0.19), ground: V3(0.06, 0.10, 0.10),
             top: V3(0.012, 0.028, 0.05), hor: V3(0.07, 0.20, 0.19), night: 0.85, fog: 0.0017),
        Mood(de: "Polarlicht", en: "Northern Lights", sun: V3(0.6, 0.35, -0.6), sunCol: V3(0.72, 0.58, 0.72), sky: V3(0.12, 0.20, 0.36), ground: V3(0.08, 0.12, 0.22),
             top: V3(0.012, 0.04, 0.14), hor: V3(0.24, 0.32, 0.50), night: 0.6, fog: 0.0010, aurora: 1),
        Mood(de: "Gewitter", en: "Thunderstorm", sun: V3(-0.4, 0.55, -0.5), sunCol: V3(0.42, 0.46, 0.56), sky: V3(0.15, 0.18, 0.25), ground: V3(0.11, 0.12, 0.16),
             top: V3(0.05, 0.06, 0.10), hor: V3(0.22, 0.25, 0.32), night: 0.4, fog: 0.0019),
        Mood(de: "Kirschblüte", en: "Cherry Spring", sun: V3(0.6, 0.55, -0.4), sunCol: V3(1.30, 1.00, 0.76), sky: V3(0.24, 0.27, 0.42), ground: V3(0.24, 0.21, 0.20),
             top: V3(0.10, 0.27, 0.62), hor: V3(0.95, 0.70, 0.76), fog: 0.0012),
        Mood(de: "Zuckerwatte", en: "Cotton Candy", sun: V3(0.55, 0.5, -0.45), sunCol: V3(1.22, 0.96, 0.82), sky: V3(0.30, 0.25, 0.44), ground: V3(0.32, 0.20, 0.28),
             top: V3(0.30, 0.34, 0.82), hor: V3(1.0, 0.60, 0.80), fog: 0.0012),
        Mood(de: "Klarer Wintertag", en: "Crisp Winter Day", sun: V3(0.60, 0.40, -0.55), sunCol: V3(1.42, 1.14, 0.80), sky: V3(0.13, 0.20, 0.52), ground: V3(0.12, 0.14, 0.30),
             top: V3(0.020, 0.055, 0.46), hor: V3(0.42, 0.50, 0.96), fog: 0.0012),
    ]
}

/// Statische Welt: Gelände, Bäume, Dorf, Schanzen, Schienen
final class World {
    let course: Course
    var tv: [TV] = [], ti: [UInt32] = []
    var chunks: [(d0: Float, d1: Float, start: Int, count: Int)] = []
    var statics = DrawList()
    var torches: [V3] = [], floods: [(p: V3, foot: Float, a: Float)] = []      // nur nachts sichtbar
    var lamps: [V3] = [], chimneys: [V3] = [], fires: [V3] = []
    /// Rotoren der Windräder und Leuchtfeuer, werden je Bild bewegt
    var rotors: [(p: V3, r: Float, a: Float)] = [], beacons: [V3] = []
    /// Feuerwerk, Zuschauer und große Bauwerke
    var batteries: [Battery] = [], fans: [V3] = [], groups: [Float] = [], grand: [(d: Float, s: Float, t: Float)] = [], boards: [V3] = []
    private var hot: Bool { course.track.theme == .lava }
    var mv: [TV] = [], mi: [UInt32] = []
    private var g = RNG(77)
    var dice = RNG(4242)
    private var L: Float { course.length }

    init(_ c: Course) {
        course = c
        planGrand(); terrain(); kickers(); caves(); mountains(); props(); buildings(); rivers(); wonders(); buildGrand(); festival(); placeNight()
        func small(_ i: Inst) -> Bool { let a = simd_length_squared(i.m.columns.0), b = simd_length_squared(i.m.columns.1); return max(a, b) < 0.16 && i.c.w < 3.5 || i.c.w > 9.5 && a < 0.16 }
        statics.l[Prim.ball.rawValue] = statics.l[Prim.sphere.rawValue].filter(small); statics.l[Prim.sphere.rawValue].removeAll(where: small)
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
                    let x = clamp(cx + us[i], -c.path.lim(d, -1) - 0.8, c.path.lim(d, 1) + 0.8), over = abs(cx + us[i] - x) > 2.5, h = c.terrain(x, d) - (over ? 16 : 0)      // Schürze: schließt Nähte zum Nachbarhang
                    if c.flow {
                        let q = c.flowPaint(x, d)
                        b.v[r * nc + i] = TV(p: V4(x, h, -d, us[i]), n: V4(c.normal(x, d, kicker: -1), c.offTrack(x, d)), c: q.c, e: V4(c.iceAt(x, d), 0, q.coord, 0)); continue
                    }
                    b.v[r * nc + i] = TV(p: V4(x, h, -d, us[i]), n: V4(c.normal(x, d, kicker: -1), c.offTrack(x, d)), c: self.tint(c, x, d), e: V4(c.iceAt(x, d), self.caveDepth(x, d), c.brooks.isEmpty ? c.lavaAt(x, d) : c.wetAt(x, d), -c.gorge(x, d)))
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

    private func tint(_ c: Course, _ x: Float, _ d: Float) -> V4 { let m = c.melt(x, d); return m > 0 ? V4(0, m, 0, m) : premul(c.paint(x, d)) }

    private func kickers() {
        for k in course.kickers where !k.soft {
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

    /// 0 am Eingang, 1 tief in der Höhle
    private func caveDepth(_ x: Float, _ d: Float) -> Float {
        guard let k = course.caves.first(where: { d > $0.a && d < $0.b }), abs(x - course.center(d)) < course.caveR(d) + 2 else { return 0 }
        return smooth(k.a, k.a + 16, d) * (1 - smooth(k.b - 16, k.b, d))
    }
    private func caves() {
        let stone = hot || theme == .mine, tip: V3? = theme == .mine ? V3(0.13, 0.12, 0.12) : theme == .candy ? V3(0.95, 0.55, 0.70) : theme == .blossom ? V3(0.45, 0.70, 0.72) : nil
        let nu = 44, c = course
        for k in c.caves {
            let s = ti.count, nd = Int((k.b - k.a) / 2)
            func angle(_ i: Int) -> Float { .pi * Float(i) / Float(nu) }
            func inner(_ i: Int, _ d: Float) -> V3 {
                let a = angle(i), R = c.caveR(d), n = noise(Float(i) * 0.34 + 40, d / 6.5) * 0.12 + noise(Float(i) * 0.9, d / 2.6) * 0.045 + 0.01
                return V3(c.center(d) - cos(a) * R * (1 + n), c.base(d) - 0.5 + 13 * sin(a) * (1 + n), -d)
            }
            func outer(_ i: Int, _ d: Float) -> V3 { let x = c.center(d) - cos(angle(i)) * (c.caveR(d) + Course.caveWall); return V3(x, c.roofY(x, d), -d) }
            func grid(_ v: (Int, Int) -> TV, _ rows: Int) {
                let o = UInt32(tv.count), w = UInt32(nu + 1)
                for j in 0...rows { for i in 0...nu { tv.append(v(i, j)) } }
                for j in 0..<UInt32(rows) { for i in 0..<UInt32(nu) { let p = o + j * w + i, q = p + w; ti += [p, p + 1, q, p + 1, q + 1, q] } }
            }
            let L = k.b - k.a
            func at(_ j: Int) -> Float { k.a + L * Float(j) / Float(nd) }
            grid({ i, j in
                let d = at(j), p = inner(i, d), n = safeNorm(simd_cross(inner(min(i + 1, nu), d) - inner(max(i - 1, 0), d), inner(i, d + 1) - inner(i, d - 1)), UP)
                let mid = V3(c.center(d), c.base(d) + 4, -d), nn = simd_dot(n, mid - p) < 0 ? -n : n
                return TV(p: V4(p, angle(i) * 16), n: V4(nn, 20), e: V4(0, 2 + smooth(0, 20, d - k.a) * (1 - smooth(L - 20, L, d - k.a)), 0, 0))
            }, nd)
            grid({ i, j in let d = at(j), p = outer(i, d); return TV(p: V4(p, 0), n: V4(c.normal(p.x, d, kicker: -2), 20)) }, nd)
            for (d, z) in [(k.a, Float(1)), (k.b, Float(-1))] {          // Stirnseiten
                grid({ i, j in
                    let t = Float(j) / 5, p = simd_mix(inner(i, d), outer(i, d), V3(repeating: t)) + V3(0, 0, z * sin(t * .pi) * (0.8 + 1.6 * noise(Float(i) * 0.5, t * 4 + d)))
                    return TV(p: V4(p, 0), n: V4(safeNorm(V3((noise(Float(i) * 0.7, t * 5) - 0.5) * 0.8, 0.25 + t * 0.5, z), UP), 20))
                }, 5)
                for i in 3...nu - 3 { for _ in 0..<2 {                 // Eiszapfen am Rand
                    let p = inner(i, d), l = g.range(0.7, 3.4) * smooth(0.15, 0.6, sin(angle(i)))
                    statics.add(.cone, trs(p + V3(g.range(-0.5, 0.5), 0.35, z * g.range(-0.3, 0.9)), Quat(angle: .pi, axis: V3(1, 0, 0)), V3(0.16 + l * 0.05, l, 0.16 + l * 0.05)), tip ?? (hot ? V3(0.12, 0.095, 0.09) : V3(0.45, 0.78, 0.95)), stone || tip != nil ? 1 : 4)
                } }
            }
            chunks.append((k.a - 3, k.b + 3, s, ti.count - s))
            for _ in 0..<150 {
                let i = Int(g.range(7, Float(nu) - 7)), d = g.range(k.a + 4, k.b - 4), p = inner(i, d), l = min(g.range(0.5, 4.2), max(0.4, p.y - c.base(d) - 6.5))
                statics.add(.cone, trs(p + UP * 0.3, Quat(angle: .pi, axis: V3(1, 0, 0)), V3(0.12 + l * 0.07, l, 0.12 + l * 0.07) * (hot ? V3(2.2, 1, 2.2) : V3(1, 1, 1))), tip ?? (hot ? V3(0.10, 0.075, 0.07) : V3(0.16, 0.42, 0.66)), stone || tip != nil ? 1 : 4)
            }
            themedCave(k)
            if hot {      // Lavafälle an den Wänden, Licht entlang der Ströme
                var d = k.a + 16
                while d < k.b - 10 {
                    let sd: Float = g.next() < 0.5 ? -1 : 1, x = c.center(d) + sd * (c.caveR(d) - 1.0), y = c.base(d), w = g.range(1.4, 3.4)
                    for m in 0..<6 { let f = Float(m) / 6; statics.add(.box, trs(V3(x - sd * f * f * 1.6, y + 0.4 + f * 7.2, -d), Quat(angle: sd * f * 0.45, axis: V3(0, 0, 1)), V3(0.5, 1.5, w * (1 - f * 0.35))), V3(1, 1, 1), 7) }
                    lamps.append(V3(x - sd * 2.5, y + 2.2, -d)); d += g.range(17, 27)
                }
            }
            let shine = hot ? [V3(1.7, 0.42, 0.04), V3(1.9, 0.75, 0.08), V3(1.4, 0.18, 0.03)] : crystal ?? [V3(0.05, 0.75, 1.3), V3(0.55, 0.22, 1.5), V3(0.05, 1.1, 0.85)]
            var d = k.a + 7
            while d < k.b - 6 {
                for sd in [Float(-1), 1] where g.next() < 0.75 {
                    let x = c.center(d) + sd * (c.caveR(d) - g.range(0.2, 1.1)), q = V3(x, c.terrain(x, d) - 0.4, -d), col = shine[Int(g.next() * 2.99)]
                    for m in 0..<6 {
                        let w = g.range(0.18, 0.55), t = g.range(0.1, 0.75), a = g.range(0, 6.28)
                        statics.add(.gem, trs(q + V3(g.range(-0.6, 0.6), 0, g.range(-1.1, 1.1)), Quat(angle: t, axis: V3(cos(a), 0, sin(a))), V3(w, g.range(0.9, 3.4), w)), m < 2 ? col * 0.8 : hot ? V3(0.07, 0.055, 0.06) : V3(0.12, 0.42, 0.68), m < 2 ? 3 : hot ? 1 : 4)
                    }
                }
                d += g.range(4, 9)
            }
        }
    }

    private func mountains() {
        let na = hot ? 720 : 360, nr = hot ? 70 : theme == .blossom ? 60 : 26
        func h(_ x: Float, _ z: Float) -> Float {
            let r = sqrt(x * x + z * z)
            var a: Float = 1, s: Float = 0, f: Float = 0.0017
            for _ in 0..<6 { let n = 1 - abs(noise(x * f + 31, z * f + 7) * 2 - 1); s += a * n * n; a *= 0.48; f *= 2.1 }
            let valley = 0.55 + 0.45 * smooth(-0.9, 0.3, z / r)
            var y = -420 + smooth(850, 2100, r) * 690 * s * valley
            if theme == .blossom { let q = simd_length(V2(x + 300, z + 1900)); if q < 1300 { let c = 1 - q / 1300; y = max(y, -420 + 1220 * pow(c, 1.5) - 40 * smooth(90, 30, q)) } }
            if hot {      // Vulkan mit Krater talwärts
                let q = simd_length(V2(x - 420, z + 1750)); if q < 1150 { let c = 1 - q / 1150; y = max(y, -420 + 1130 * pow(c, 1.35) - 260 * smooth(150, 30, q)) }
            }
            return y
        }
        /// Glühende Rinnen am Vulkan
        func glow(_ x: Float, _ z: Float) -> Float {
            guard hot else { return 0 }
            let q = simd_length(V2(x - 420, z + 1750)), a = atan2(z + 1750, x - 420)
            return q < 1000 ? max(smooth(190, 60, q), smooth(0.74, 0.9, sin(a * 7 + noise(q / 90, 3) * 2.4)) * smooth(950, 500, q)) : 0
        }
        for j in 0..<nr { for i in 0...na {
            let a = Float(i) / Float(na) * 2 * .pi, r: Float = 850 + 2000 * Float(j) / Float(nr - 1)
            let x = cos(a) * r, z = sin(a) * r, e: Float = 12
            let n = simd_normalize(V3(-(h(x + e, z) - h(x - e, z)) / (2 * e), 1, -(h(x, z + e) - h(x, z - e)) / (2 * e)))
            mv.append(TV(p: V4(x, h(x, z), z, 0), n: V4(n, 0), e: V4(glow(x, z), 0, 0, 0)))
        } }
        for j in 0..<nr - 1 { for i in 0..<na {
            let p = UInt32(j * (na + 1) + i), q = p + UInt32(na + 1); mi += [p, p + 1, q, p + 1, q + 1, q]
        } }
    }

    func at(_ d: Float, _ side: Float, _ t: Float) -> V3 {
        let x = course.center(d) + side * (course.halfW(d) + t); return V3(x, course.terrain(x, d), -d)
    }
    static let coats: [V3] = [V3(0.8, 0.08, 0.1), V3(0.06, 0.3, 0.72), V3(0.95, 0.65, 0.05), V3(0.05, 0.55, 0.5), V3(0.75, 0.2, 0.5), V3(0.15, 0.5, 0.15), V3(0.9, 0.4, 0.08)]

    func person(_ p: V3, face: Float) {
        let coat = Self.coats[Int(g.next() * 6.99)], hat = Self.coats[Int(g.next() * 6.99)], h = g.range(0.9, 1.08)
        let r = V3(cos(face), 0, sin(face)) * 0.12, hop: Float = 1.05 + 0.4 * dice.next(); fans.append(p)        // Nachkommateil: Hüpfen im eigenen Takt
        let hip = p + UP * 0.82 * h, ch = p + UP * 1.32 * h
        for s in [Float(-1), 1] {
            statics.limb(p + r * s, hip + r * s, 0.095, V3(0.07, 0.08, 0.13), hop)
            let up = g.next() < 0.45
            statics.limb(ch + r * s * 1.9, ch + r * s * (up ? 3.4 : 2.6) + UP * (up ? 0.52 : -0.48), 0.07, coat, hop)
        }
        let look = V3(sin(face), 0, -cos(face)), scarf = Self.coats[Int(g.next() * 6.99)], no = Quat(angle: 0, axis: UP)
        for sd in [Float(-1), 1] { statics.add(.box, trs(p + r * sd + UP * 0.07 + look * 0.05, Quat(angle: -face, axis: UP), V3(0.16, 0.16, 0.32)), V3(0.05, 0.05, 0.06), hop) }
        statics.add(.sphere, trs(p + UP * 1.47 * h, no, V3(0.15, 0.075, 0.15)), scarf, hop)
        statics.add(.sphere, trs(p + UP * 1.90 * h, no, V3(repeating: 0.05)), V3(0.92, 0.92, 0.94), hop)
        statics.add(.box, trs(p + UP * 1.69 * h + look * 0.115, Quat(angle: -face, axis: UP), V3(0.2, 0.075, 0.06)), V3(0.03, 0.03, 0.05), hop + 3)
        if g.next() < 0.22 {      // Board oder Ski steckt im Schnee
            let q = p + r * 5.5, tilt = Quat(angle: g.range(-0.12, 0.12), axis: V3(0, 0, 1))
            statics.add(.box, trs(q + UP * 0.72, tilt * Quat(angle: -face, axis: UP), V3(0.27, 1.5, 0.03)), scarf); statics.add(.box, trs(q + UP * 0.85, tilt * Quat(angle: -face, axis: UP), V3(0.29, 0.22, 0.035)), hat)
        }
        statics.limb(hip, ch, 0.2, coat, hop)
        statics.add(.sphere, trs(p + UP * 1.66 * h, Quat(angle: 0, axis: UP), V3(repeating: 0.135)), V3(0.85, 0.6, 0.47), hop)
        statics.add(.sphere, trs(p + UP * 1.74 * h, Quat(angle: 0, axis: UP), V3(0.15, 0.12, 0.15)), hat, hop)
    }
    /// Berghütte mit Blockwänden, Schneedach, Fensterläden, Balkon und Kram vor der Tür
    func hut(_ d: Float, _ side: Float, _ t: Float, _ s: V3) {
        if course.nearCave(d, 14) { return }
        let p = at(d, side, t), q = Quat(angle: side > 0 ? -.pi / 2 : .pi / 2, axis: UP), base = p - UP * 0.6, no = Quat(ix: 0, iy: 0, iz: 0, r: 1)
        func W(_ o: V3) -> V3 { base + q.act(o) }
        func b(_ o: V3, _ sz: V3, _ c: V3, _ m: Float = 1, _ r: Quat = Quat(ix: 0, iy: 0, iz: 0, r: 1)) { statics.add(.box, trs(W(o), q * r, sz), c, m) }
        func bar(_ a: V3, _ e: V3, _ rad: Float, _ c: V3, _ m: Float = 1, caps: Bool = true) { statics.limb(W(a), W(e), rad, c, m, caps: caps) }
        let look = Int(g.next() * 2.99), tall = s.y > 5, snow = V3(0.92, 0.95, 1)
        let wood = [V3(0.27, 0.13, 0.06), V3(0.17, 0.105, 0.07), V3(0.40, 0.22, 0.095)][look], dark = wood * 0.55, pale = V3(0.55, 0.36, 0.19)
        let shut = [V3(0.6, 0.07, 0.07), V3(0.07, 0.26, 0.14), V3(0.08, 0.22, 0.48)][look], plaster = tall && look != 2
        let hx = s.x / 2, hz = s.z / 2
        // Steinsockel, tief genug für den Hang
        b(V3(0, -0.9, 0), V3(s.x + 0.3, 4.6, s.z + 0.3), V3(0.30, 0.29, 0.29))
        for row in 0..<4 { var x = -hx - 0.1; while x < hx - 0.1 { let w = min(g.range(0.45, 1.0), hx + 0.12 - x)
            b(V3(x + w / 2, 1.2 - Float(row) * 0.42, hz + 0.17), V3(w - 0.05, 0.37, g.range(0.07, 0.16)), V3(repeating: g.range(0.30, 0.52)) * V3(1, 0.97, 0.93)); x += w } }
        // Terrasse vor der Tür, vorn gemauert bis in den Schnee
        func ground(_ x: Float, _ z: Float) -> Float { let w = W(V3(x, 0, z)); return course.terrain(w.x, -w.z) - base.y }
        let zt = hz + 2.5
        b(V3(0, -1.6, hz + 1.25), V3(s.x + 0.3, 4.6, 2.5), V3(0.30, 0.29, 0.29)); b(V3(0, 0.71, hz + 1.25), V3(s.x + 0.4, 0.1, 2.6), V3(0.46, 0.44, 0.42), 2)
        for row in 0..<9 { var x = -hx - 0.1; while x < hx - 0.1 { let w = min(g.range(0.45, 1.0), hx + 0.12 - x)
            if 0.45 - Float(row) * 0.42 > ground(x + w / 2, zt) - 0.4 { b(V3(x + w / 2, 0.45 - Float(row) * 0.42, zt + 0.02), V3(w - 0.05, 0.37, g.range(0.07, 0.16)), V3(repeating: g.range(0.30, 0.52)) * V3(1, 0.97, 0.93)) }; x += w } }
        var sy: Float = 0.5, sz = zt + 0.25
        while sy > ground(0, sz) - 0.1 && sz < zt + 5 { b(V3(0, sy - 0.6, sz), V3(2.2, 1.2, 0.42), V3(0.42, 0.40, 0.39), 2); sy -= 0.24; sz += 0.38 }
        // Wände: runde Stämme mit überstehenden Enden, unten bei großen Häusern verputzt
        let y0: Float = 1.4, split: Float = plaster ? 3.75 : y0
        b(V3(0, (y0 + s.y) / 2, 0), V3(s.x - 0.12, s.y - y0 + 0.1, s.z - 0.12), wood * 0.6)
        if plaster { b(V3(0, (y0 + split) / 2, 0), V3(s.x + 0.06, split - y0, s.z + 0.06), V3(0.80, 0.76, 0.68)); b(V3(0, split, 0), V3(s.x + 0.2, 0.2, s.z + 0.2), dark) }
        var y = split + 0.16
        while y < s.y {
            let c = wood * g.range(0.82, 1.12)
            for sd in [Float(-1), 1] {
                bar(V3(-hx - 0.32, y, sd * (hz - 0.05)), V3(hx + 0.32, y, sd * (hz - 0.05)), 0.165, c)
                bar(V3(sd * (hx - 0.05), y + 0.15, -hz - 0.32), V3(sd * (hx - 0.05), y + 0.15, hz + 0.32), 0.165, c * 0.94)
            }
            y += 0.31
        }
        let rise = s.x * 0.27
        for k in 0..<9 { let f = Float(k) / 9; b(V3(0, y + rise * (f + 0.055), 0), V3((s.x - 0.1) * (1 - f), rise / 9 + 0.02, s.z * 0.985), wood * (k % 2 == 0 ? 0.95 : 0.8)) }
        // Dach: Pfetten, Bretter, Zierleiste, dicke runde Schneeschicht, Zapfen
        let ang = atan2(rise, hx), rl = (hx + 1.1) / cos(ang), zr = hz + 1.1
        for f in [Float(-1), -0.5, 0, 0.5, 1] { b(V3(f * hx, y + rise * (1 - abs(f)) - 0.16, 0), V3(0.2, 0.24, s.z + 2.0), dark) }
        for sd in [Float(-1), 1] {
            let r = Quat(angle: -sd * ang, axis: V3(0, 0, 1)), c = V3(sd * (hx + 1.1) / 2, y + rise - tan(ang) * (hx + 1.1) / 2 + 0.06, 0), dir = r.act(V3(sd, 0, 0)), n = r.act(UP)
            b(c, V3(rl, 0.14, s.z + 2.2), dark, 1, r); b(c + n * 0.30, V3(rl, 0.46, s.z + 2.05), snow, 6, r)
            for z in [Float(-1), 1] {
                b(c + V3(0, 0, z * (zr + 0.03)) - n * 0.05, V3(rl, 0.30, 0.07), pale, 1, r)
                bar(c + n * 0.30 - dir * rl / 2 + V3(0, 0, z * (zr - 0.1)), c + n * 0.30 + dir * rl / 2 + V3(0, 0, z * (zr - 0.1)), 0.24, snow, 6)
            }
            let e = c + dir * rl / 2
            bar(e + n * 0.28 - V3(0, 0, zr - 0.1), e + n * 0.28 + V3(0, 0, zr - 0.1), 0.26, snow, 6)
            var z = -zr + 0.2
            while z < zr { let l = g.range(0.15, 0.95); statics.add(.cone, trs(W(e + V3(0, -0.02, z)), Quat(angle: .pi, axis: V3(1, 0, 0)), V3(0.045 + l * 0.03, l, 0.045 + l * 0.03)), V3(0.55, 0.8, 0.95), 4); z += g.range(0.18, 0.5) }
        }
        bar(V3(0, y + rise + 0.42, -zr + 0.1), V3(0, y + rise + 0.42, zr - 0.1), 0.26, snow, 6)
        // Fenster mit Rahmen, Vorhängen, Läden, verschneitem Sims und Blumenkasten
        func window(_ o: V3, _ face: Quat, _ w: Float = 1.05, box: Bool = true) {
            func f(_ v: V3, _ sz: V3, _ c: V3, _ m: Float = 1, _ r: Quat = Quat(ix: 0, iy: 0, iz: 0, r: 1)) { b(o + face.act(v), sz, c, m, face * r) }
            let lit = g.next() < 0.8
            f(V3(0, 0, 0), V3(w, 1.1, 0.06), lit ? V3(1.0, 0.70, 0.32) * g.range(0.75, 1.05) : V3(0.05, 0.08, 0.13), lit ? 3 : 4)
            for sd in [Float(-1), 1] {
                f(V3(sd * w * 0.36, 0.05, 0.035), V3(w * 0.24, 1.0, 0.02), lit ? V3(0.75, 0.30, 0.16) : V3(0.4, 0.38, 0.36), 1)
                f(V3(sd * w / 2, 0, 0.06), V3(0.09, 1.24, 0.12), pale); f(V3(0, sd * 0.58, 0.06), V3(w + 0.1, 0.09, 0.12), pale)
                f(V3(sd * (w / 2 + 0.30), 0, 0.05), V3(0.46, 1.2, 0.06), shut)
                for v in [Float(-0.4), 0.4] { f(V3(sd * (w / 2 + 0.30), v, 0.09), V3(0.42, 0.08, 0.03), shut * 0.6) }
                f(V3(sd * (w / 2 + 0.30), 0, 0.09), V3(0.15, 0.15, 0.03), V3(0.85, 0.80, 0.7), 1, Quat(angle: .pi / 4, axis: V3(0, 0, 1)))
            }
            f(V3(0, 0, 0.06), V3(0.045, 1.1, 0.05), pale); f(V3(0, 0.12, 0.06), V3(w, 0.045, 0.05), pale)
            f(V3(0, -0.68, 0.16), V3(w + 0.3, 0.07, 0.28), dark)
            if box {
                f(V3(0, -0.56, 0.2), V3(w + 0.1, 0.2, 0.2), wood * 0.8)
                for k in 0..<5 { statics.add(.sphere, trs(W(o + face.act(V3((Float(k) / 4 - 0.5) * w, -0.42, 0.21))), no, V3(0.14, 0.11, 0.12)), k % 2 == 0 ? V3(0.05, 0.2, 0.07) : V3(0.65, 0.05, 0.08)) }
            } else { f(V3(0, -0.61, 0.17), V3(w + 0.26, 0.08, 0.26), snow, 6) }
        }
        let zf = hz + 0.14
        for lvl in 0..<(tall ? 2 : 1) { for i in 0..<3 where !(lvl == 0 && i == 1) { window(V3((Float(i) - 1) * s.x * 0.31, 2.55 + Float(lvl) * 2.35, zf), no, box: lvl == 0) } }
        window(V3(0, y + rise * 0.32, hz + 0.02), no, 0.6, box: false)
        for sd in [Float(-1), 1] { for z in [-hz * 0.45, hz * 0.45] { for lvl in 0..<(tall ? 2 : 1) { window(V3(sd * (hx + 0.12), 2.55 + Float(lvl) * 2.35, z), Quat(angle: sd * .pi / 2, axis: UP), 0.9, box: false) } } }
        // Tür mit Brettern, Scheibe, Kranz, Laternen und Stufen
        for k in 0..<5 { b(V3((Float(k) - 2) * 0.22, 2.42, zf), V3(0.205, 2.0, 0.09), shut * (k % 2 == 0 ? 0.8 : 0.65)) }
        for sd in [Float(-1), 1] { b(V3(sd * 0.62, 2.45, zf + 0.02), V3(0.14, 2.15, 0.16), pale) }
        b(V3(0, 3.5, zf + 0.02), V3(1.5, 0.14, 0.2), pale); b(V3(0, 2.95, zf + 0.05), V3(0.42, 0.42, 0.04), V3(1, 0.7, 0.32), 3); b(V3(0.4, 2.35, zf + 0.08), V3(0.05, 0.2, 0.06), V3(0.6, 0.5, 0.2))
        for k in 0..<10 { let a = Float(k) / 10 * 2 * .pi; statics.add(.sphere, trs(W(V3(cos(a) * 0.3, 2.95 + sin(a) * 0.3, zf + 0.1)), no, V3(repeating: 0.085)), k % 4 == 0 ? V3(0.7, 0.05, 0.06) : V3(0.04, 0.2, 0.07)) }
        for k in 0..<3 { b(V3(0, 1.28 - Float(k) * 0.24, zf + 0.35 + Float(k) * 0.32), V3(2.0, 0.24, 0.5), V3(0.42, 0.40, 0.39), 2) }
        for sd in [Float(-1), 1] {
            let o = V3(sd * 1.0, 3.05, zf + 0.22)
            b(o + V3(0, 0.24, -0.1), V3(0.05, 0.05, 0.3), V3(0.04, 0.04, 0.05)); b(o, V3(0.17, 0.26, 0.17), V3(1.0, 0.66, 0.26), 3); b(o + V3(0, 0.17, 0), V3(0.24, 0.07, 0.24), V3(0.04, 0.04, 0.05), 2)
        }
        lamps.append(W(V3(0, 3.1, zf + 1.2)))
        if tall {    // Balkon mit ausgesägten Brettern
            let yb: Float = 3.72, zb = zf + 1.35
            b(V3(0, yb, zf + 0.7), V3(s.x + 0.3, 0.14, 1.5), dark)
            for k in 0..<Int(s.x) { let x = (Float(k) + 0.5) / Float(Int(s.x)) * s.x - hx; bar(V3(x, yb - 0.55, zf), V3(x, yb - 0.08, zf + 0.9), 0.07, dark, caps: false) }
            b(V3(0, yb + 0.95, zb), V3(s.x + 0.3, 0.11, 0.16), pale); b(V3(0, yb + 1.05, zb), V3(s.x + 0.25, 0.12, 0.2), snow, 6); b(V3(0, yb + 0.2, zb), V3(s.x + 0.2, 0.08, 0.1), dark)
            var x = -hx; while x <= hx { b(V3(x, yb + 0.55, zb), V3(0.19, 0.66, 0.045), wood * 1.15); b(V3(x, yb + 0.62, zb + 0.03), V3(0.08, 0.08, 0.02), dark * 0.5, 1, Quat(angle: .pi / 4, axis: V3(0, 0, 1))); x += 0.27 }
            for k in 0..<Int(s.x * 2) { let x = (Float(k) + 0.5) / (s.x * 2) * s.x - hx; statics.add(.sphere, trs(W(V3(x, yb + 0.72, zb + 0.16)), no, V3(0.22, 0.13, 0.14)), k % 3 == 0 ? V3(0.68, 0.05, 0.08) : V3(0.045, 0.19, 0.07)) }
            for sd in [Float(-1), 1] { bar(V3(sd * hx, 0, zb - 0.05), V3(sd * hx, s.y, zb - 0.05), 0.11, dark) }
        }
        // Kamin mit Rauch
        let ch = V3(s.x * 0.25, y + rise * 0.5 + 0.7, -s.z * 0.2)
        b(ch, V3(0.85, 2.2, 0.85), V3(0.36, 0.31, 0.29)); for k in 0..<4 { b(ch + V3(0, Float(k) * 0.4 - 0.1, 0), V3(0.92, 0.17, 0.92), V3(repeating: 0.3 + 0.07 * Float(k % 2))) }
        b(ch + UP * 1.18, V3(1.1, 0.14, 1.1), V3(0.2, 0.19, 0.19)); b(ch + UP * 1.3, V3(1.0, 0.16, 1.0), snow, 6); b(ch + UP * 1.45, V3(0.5, 0.3, 0.5), V3(0.10, 0.09, 0.09))
        chimneys.append(W(ch + UP * 1.7))
        // Brennholz, Bank, Boards und Schneewehen
        let gy: Float = 0.75
        for r in 0..<5 { for k in 0..<(9 - r % 2) { let z = -hz * 0.5 + Float(k) * 0.23 + Float(r % 2) * 0.115; bar(V3(-hx - 1.05, gy + Float(r) * 0.2, z), V3(-hx - 0.3, gy + Float(r) * 0.2, z), 0.105, pale * g.range(0.7, 1.1)) } }
        b(V3(-hx - 0.65, gy + 1.12, -hz * 0.5 + 0.9), V3(1.0, 0.14, 2.3), snow, 6)
        let bx = s.x * 0.31; b(V3(-bx, gy + 0.45, zf + 0.75), V3(1.8, 0.08, 0.45), pale, 2); b(V3(-bx, gy + 0.85, zf + 0.5), V3(1.8, 0.35, 0.06), pale)
        for sd in [Float(-0.7), 0.7] { b(V3(-bx + sd, gy + 0.1, zf + 0.75), V3(0.1, 0.7, 0.4), dark) }
        for k in 0..<4 {
            let c = Self.coats[(k * 2 + look) % 7], r = Quat(angle: -0.2, axis: V3(1, 0, 0)) * Quat(angle: g.range(-0.08, 0.08), axis: V3(0, 0, 1)), o = V3(bx - 0.6 + Float(k) * 0.4, gy + 0.8, zf + 0.42)
            b(o, V3(0.27, 1.5, 0.03), c, 1, r); b(o + V3(0, 0.1, 0.02), V3(0.28, 0.3, 0.03), Self.coats[(k + look + 3) % 7], 1, r)
        }
        for (x, z, rr) in [(-hx, zt + 0.2, Float(1.7)), (hx, zt + 0.2, 1.9), (hx * 0.5, zt + 0.3, 1.5), (-hx * 0.55, zt + 0.3, 1.4)] { statics.add(.sphere, trs(W(V3(x, ground(x, z) + 0.05, z)), q, V3(rr, 0.7, rr * 0.8)), snow, 6) }
        for i in 0...18 { let f = Float(i) / 9 - 1; b(V3(f * (hx + 0.9), y + rise - tan(ang) * abs(f) * (hx + 0.9) - 0.32 - 0.08 * Float(i % 2), zr + 0.1), V3(repeating: 0.1), Self.coats[i % 3] * 1.5 + 0.2, 3) }
    }
    /// Pistenraupe mit Räumschild und Fräse
    private func groomer(_ d: Float, _ side: Float, _ t: Float) {
        let p = at(d, side, t), q = Quat(angle: side * 0.5, axis: UP)
        let kit = Kit(w: self, p: p, q: q)
        let red = V3(0.72, 0.06, 0.05), blk = V3(0.035, 0.035, 0.04)
        for s in [Float(-1), 1] {
            kit.box(V3(s * 1.45, 0.55, 0), V3(1.15, 0.9, 4.6), blk); for k in 0..<12 { kit.box(V3(s * 1.45, 1.03, Float(k) * 0.4 - 2.2), V3(1.2, 0.07, 0.12), V3(repeating: 0.45)) }
            for k in 0..<5 { let c = p + q.act(V3(s * 2.0, 0.55, Float(k) * 0.9 - 1.8)); statics.limb(c, c + q.act(V3(s * 0.08, 0, 0)), 0.36, V3(0.5, 0.5, 0.52), caps: false) }
            kit.box(V3(s * 0.75, 2.85, -1.75), V3(0.3, 0.2, 0.12), V3(1.6, 1.4, 1.0), 3)
        }
        kit.box(V3(0, 1.25, 0.2), V3(2.3, 0.8, 4.2), red, 2); kit.box(V3(0, 2.1, -0.7), V3(2.1, 1.2, 1.9), V3(0.05, 0.08, 0.11), 4); kit.box(V3(0, 2.75, -0.65), V3(2.3, 0.16, 2.2), red, 2)
        for x in [Float(-1.05), 1.05] { for z in [Float(-1.65), 0.25] { kit.box(V3(x, 2.1, z), V3(0.1, 1.2, 0.1), red) } }
        kit.box(V3(0, 0.75, -3.4), V3(4.6, 1.15, 0.16), V3(0.85, 0.6, 0.05), 1, Quat(angle: 0.2, axis: V3(1, 0, 0))); kit.box(V3(0, 0.45, 3.1), V3(4.4, 0.6, 0.8), blk, 2); kit.box(V3(0, 2.98, -0.2), V3(0.25, 0.22, 0.25), V3(1.7, 0.7, 0.05), 3)

        // Hydraulik, Rückleuchten und die gezahnte Fräse auf der Bergseite.
        let steel = V3(0.48, 0.52, 0.57), yellow = V3(0.96, 0.61, 0.04)
        for side in [Float(-1), 1] {
            kit.bar(V3(side * 0.66, 0.65, -1.7), V3(side * 1.48, 0.68, -3.35), 0.13, blk)
            kit.bar(V3(side * 0.62, 1.36, -1.86), V3(side * 1.48, 0.7, -3.35), 0.08, steel)
            kit.bar(V3(side * 0.65, 1.3, 1.7), V3(side * 1.3, 0.52, 3.1), 0.12, steel)
            kit.box(V3(side * 0.86, 1.38, 2.32), V3(0.42, 0.22, 0.1), V3(1.7, 0.04, 0.02), 3)
            kit.box(V3(side * 1.46, 2.37, -1.38), V3(0.16, 0.46, 0.28), blk)
            kit.bar(V3(side * 1.05, 2.61, -1.4), V3(side * 1.46, 2.56, -1.4), 0.05, blk)
            for i in 0..<5 {
                let hub = V3(side * 2.08, 0.55, Float(i) * 0.9 - 1.8)
                kit.bar(hub, hub + V3(side * 0.08, 0, 0), 0.16, red)
            }
        }
        kit.box(V3(0, 0.78, 3.1), V3(4.5, 0.13, 0.86), red)
        for i in -9...9 {
            kit.box(V3(Float(i) * 0.23, 0.23, 3.54), V3(0.105, 0.31, 0.18), steel)
        }
        kit.box(V3(0, 1.67, 1.27), V3(1.72, 0.09, 1.42), blk)
        for i in 0..<6 {
            kit.box(V3(0, 1.74, 0.7 + Float(i) * 0.22), V3(1.57, 0.06, 0.09), steel)
        }
        kit.box(V3(0, 2.86, -0.65), V3(2.2, 0.1, 2.08), Self.snow, 6)
        kit.box(V3(0, 1.31, -3.29), V3(4.68, 0.12, 0.23), yellow)
        kit.box(V3(0, 0.19, -3.52), V3(4.68, 0.18, 0.22), steel)
    }
    /// Marktstand mit gestreiftem Dach
    private func stall(_ d: Float, _ side: Float, _ t: Float, _ c: V3) {
        let p = at(d, side, t), q = Quat(angle: side > 0 ? -.pi / 2 : .pi / 2, axis: UP), white = V3(0.92, 0.92, 0.9)
        func b(_ o: V3, _ sz: V3, _ c: V3, _ m: Float = 1, _ r: Quat = Quat(ix: 0, iy: 0, iz: 0, r: 1)) { statics.add(.box, trs(p + q.act(o), q * r, sz), c, m) }
        for x in [Float(-1.6), 1.6] { for z in [Float(-0.9), 0.9] { b(V3(x, 1.1, z), V3(0.1, 2.8, 0.1), V3(0.5, 0.33, 0.18)) } }
        b(V3(0, 0.45, 0.85), V3(3.3, 1.2, 0.12), V3(0.36, 0.2, 0.1)); b(V3(0, 1.08, 0.75), V3(3.5, 0.08, 0.7), V3(0.55, 0.36, 0.19)); b(V3(0, 1.2, -0.95), V3(3.2, 2.3, 0.06), V3(0.25, 0.14, 0.07))
        for k in 0..<8 { let x = (Float(k) - 3.5) * 0.47, col = k % 2 == 0 ? c : white
            b(V3(x, 2.62, 0.15), V3(0.47, 0.06, 2.5), col, 1, Quat(angle: 0.22, axis: V3(1, 0, 0))); b(V3(x, 2.22, 1.38), V3(0.47, 0.3, 0.04), col)
            statics.add(.sphere, trs(p + q.act(V3(x, 1.2, 0.8)), q, V3(repeating: 0.11)), Self.coats[(k * 3) % 7]) }
        b(V3(0, 2.8, 0), V3(3.7, 0.16, 1.9), V3(0.92, 0.95, 1), 6, Quat(angle: 0.22, axis: V3(1, 0, 0))); b(V3(0, 2.1, 0), V3(0.2, 0.25, 0.2), V3(1.2, 0.8, 0.35), 3)
    }
    private func snowman(_ d: Float, _ side: Float, _ t: Float) {
        let p = at(d, side, t), no = Quat(angle: 0, axis: UP), w = V3(0.92, 0.95, 1), f = V3(-side, 0, 0.35)
        for (y, r) in [(Float(0.45), Float(0.62)), (1.25, 0.44), (1.86, 0.30)] { statics.add(.sphere, trs(p + UP * y, no, V3(repeating: r)), w, 6) }
        let n = safeNorm(f, UP), sd = simd_cross(n, UP)
        statics.limb(p + UP * 1.86 + n * 0.26, p + UP * 1.83 + n * 0.62, 0.045, V3(0.95, 0.38, 0.04))
        for s in [Float(-1), 1] { statics.add(.sphere, trs(p + UP * 1.96 + n * 0.26 + sd * s * 0.1, no, V3(repeating: 0.04)), V3(repeating: 0.02)); statics.limb(p + UP * 1.35 + sd * s * 0.38, p + UP * 1.75 + sd * s * 1.0, 0.03, V3(0.16, 0.09, 0.05)) }
        for y in [Float(1.1), 1.3, 1.48] { statics.add(.sphere, trs(p + UP * y + n * 0.42, no, V3(repeating: 0.045)), V3(repeating: 0.02)) }
        statics.limb(p + UP * 1.62, p + UP * 1.70, 0.27, V3(0.7, 0.08, 0.08)); statics.limb(p + UP * 2.08, p + UP * 2.12, 0.36, V3(repeating: 0.03)); statics.limb(p + UP * 2.1, p + UP * 2.5, 0.22, V3(repeating: 0.03))
    }
    /// Wehende Fahnen an Start und Ziel
    private func flags(_ a: Float, _ b: Float) {
        var d = a, i = 0
        while d < b { for s in [Float(-1), 1] {
            let p = at(d, s, 5.2), c = [V3(1, 0.36, 0.03), V3(0.04, 0.5, 0.75), V3(0.75, 0.08, 0.5)][i % 3]
            statics.limb(p - UP * 0.5, p + UP * 6, 0.06, V3(0.75, 0.76, 0.8))
            for k in 0..<9 { let y = 5.7 - Float(k) * 0.36, x: Float = 0.55, z = 0.13 * sin(Float(k) * 0.8 + d)
                statics.add(.box, trs(p + V3(x, y, z), Quat(angle: -0.28 * cos(Float(k) * 0.8 + d), axis: V3(1, 0, 0)), V3(1.0, 0.41, 0.03)), k == 2 || k == 6 ? V3(0.93, 0.93, 0.95) : c) }
        }; d += 13; i += 1 }
    }
    private func arch(_ d: Float) {
        let x = d == L ? course.finishLine(d) ?? course.center(d) : course.center(d), c = V3(x, course.terrain(x, d), -d), R = x == course.center(d) ? course.halfW(d) * 0.62 : 9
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
    /// Pfeilwände: laufende Leuchtpfeile in Fahrtrichtung, oben eine Leuchtkante zum Sliden
    private func fences() {
        for r in course.rails where r.wall {
            let tone = r.bend > 0 ? V3(1.5, 0.42, 0.06) : V3(0.10, 0.80, 1.5), edge = r.bend > 0 ? V3(1.4, 0.25, 0.10) : V3(0.05, 0.60, 1.2)
            for i in 0..<r.pts.count - 1 {
                let a = r.pts[i], b = r.pts[i + 1], f = simd_normalize(b - a), q = basisQuat(forward: f, up: simd_cross(simd_cross(f, UP), f)), m = (a + b) / 2, l = simd_length(b - a)
                statics.add(.box, trs(m - UP * 0.56, q, V3(0.09, 0.94, l + 0.02)), tone, 12)
                statics.add(.box, trs(m - UP * 0.05, q, V3(0.17, 0.10, l + 0.03)), edge, 3)
                if i % 2 == 0 && i > 0 { statics.limb(a - UP * 1.5, a - UP * 0.1, 0.06, V3(0.5, 0.52, 0.56), 1, caps: false) }
            }
            if let e = r.pts.last { statics.limb(e - UP * 1.5, e + UP * 0.1, 0.08, V3(0.5, 0.52, 0.56), 1, caps: true) }
        }
    }
    private func gondola(_ k: Kit, color: V3, index: Int) {
        let steel = V3(0.12, 0.14, 0.17), glass = V3(0.10, 0.19, 0.28)
        k.box(V3.zero, V3(0.36, 0.22, 0.54), steel)
        k.box(V3(0, -0.7, 0), V3(0.16, 1.4, 0.16), steel)
        for side in [Float(-1), 1] {
            k.bar(V3(0, -0.65, 0), V3(0, -1.65, side * 0.86), 0.08, steel)
        }
        k.box(V3(0, -1.75, 0), V3(2.08, 0.26, 2.68), color)
        k.put(.sphere, V3(0, -1.63, 0), V3(1.03, 0.22, 1.32), Self.snow, 6)
        k.box(V3(0, -2.46, 0), V3(1.88, 1.22, 2.46), glass, 4)
        k.box(V3(0, -3.37, 0), V3(1.96, 0.75, 2.54), color, 2)
        k.box(V3(0, -3.04, 0), V3(1.99, 0.12, 2.57), Self.snow)
        k.box(V3(0, -3.8, 0), V3(1.84, 0.16, 2.42), steel)
        for side in [Float(-1), 1] {
            for end in [Float(-1), 1] {
                k.box(V3(side * 0.92, -2.45, end * 1.21), V3(0.13, 1.18, 0.13), color)
            }
            k.box(V3(side * 0.95, -2.78, 0), V3(0.09, 1.84, 0.08), steel)
            k.box(V3(0, -1.92, side * 1.25), V3(1.42, 0.1, 0.08), V3(1, 0.81, 0.43), 3)
            k.box(V3(side * 1.07, -3.62, 0), V3(0.24, 0.26, 1.55), steel)
            for j in 0..<3 {
                let ski = Self.coats[(index + j * 2 + 3) % Self.coats.count]
                k.box(V3(side * 1.08, -2.92, Float(j - 1) * 0.5), V3(0.08, 1.5, 0.15), ski)
            }
        }
    }

    /// Seilbahn neben der Strecke
    private func lift() {
        let s: Float = course.index % 2 == 0 ? -1 : 1
        var prev: [V3] = [], d: Float = 10, i = 0
        while d < course.maxD - 40 {
            var x = course.center(d) * 0.55 + s * 52; while course.offTrack(x, d) < 9 { x += s * 4 }
            if course.strait(d, 6) != nil { x = course.center(d) + s * (course.halfW(d) + 24) }
            if !course.path.inside(x, d, 9) { prev = []; d += 30; continue }
            let y = course.terrain(x, d), t = V3(x, max(y + 15, course.base(d) + 26), -d)
            statics.limb(V3(x, y - 1, -d), t, 0.42, V3(0.20, 0.24, 0.30), 1, caps: false)
            statics.add(.box, trs(t, Quat(angle: 0, axis: UP), V3(7, 0.5, 0.7)), V3(0.20, 0.24, 0.30), 2)
            statics.limb(V3(x, y - 2, -d), V3(x, y + 1.2, -d), 0.85, V3(0.42, 0.41, 0.40), 2)
            for k in 0..<Int((t.y - y) / 0.6) { statics.add(.box, trs(V3(x, y + 1.4 + Float(k) * 0.6, -d + 0.52), Quat(angle: 0, axis: UP), V3(0.5, 0.05, 0.06)), V3(0.6, 0.5, 0.08)) }      // Leiter
            for sd in [Float(-1), 1] {
                let mast = Kit(w: self, p: t, q: Self.one)
                mast.box(V3(sd * 0.26, (y - t.y) / 2, 0.52), V3(0.07, t.y - y, 0.08), V3(0.72, 0.5, 0.08))
                mast.box(V3(sd * 3.3, -0.67, 0), V3(0.32, 0.19, 2.2), V3(0.28, 0.32, 0.36))
                mast.put(.sphere, V3(sd * 3.3, 0.36, 0), V3(repeating: 0.18), V3(1.8, 0.08, 0.03), 3)
                statics.limb(t - UP * 2.2, t + V3(sd * 2.6, -0.1, 0), 0.1, V3(0.20, 0.24, 0.30), 1, caps: false)
                for k in 0..<4 { let w = t + V3(sd * 3.3, -0.42, (Float(k) - 1.5) * 0.5); statics.limb(w - V3(0.07, 0, 0), w + V3(0.07, 0, 0), 0.2, V3(0.05, 0.05, 0.06)) }     // Rollen
            }
            let e = [t + V3(-3.3, -0.2, 0), t + V3(3.3, -0.2, 0)]
            for (k, a) in prev.enumerated() {
                let b = e[k]; func at(_ f: Float) -> V3 { let sag: Float = 8.8 * f * (1 - f), on: V3 = a + (b - a) * f; return on - UP * sag }
                for n in 0..<8 { statics.limb(at(Float(n) / 8), at(Float(n + 1) / 8), 0.05, V3(0.06, 0.06, 0.07), 1, caps: false) }
                let f: Float = k == 0 ? 0.35 : 0.7, h = at(f), col = Self.coats[(i * 2 + k) % 7]
                // Die Kabine bleibt lotrecht und folgt der Seilrichtung im Grundriss.
                let yaw = atan2(b.x - a.x, b.z - a.z)
                let cabin = Kit(w: self, p: h, q: Quat(angle: yaw, axis: UP))
                gondola(cabin, color: col, index: i)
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
            if themedTree(t) { continue }
            let tint = g.range(0.8, 1.3); _ = g.next(); tree(t, tint: tint, hot: hot)
        }
        logs(); drawBoards()
        for (n, r) in course.rails.enumerated() where !r.wall && !r.log {
            let pipe = r.r > 0.2, down = UP * (r.r * 0.9), steel = hot ? V3(0.16, 0.13, 0.125) : [V3(0.42, 0.46, 0.52), V3(0.62, 0.20, 0.05), V3(0.07, 0.28, 0.62)][n % 3]
            let ring = hot ? V3(1.8, 0.5, 0.05) : Self.neon[(n + course.index) % 3]
            for i in 0..<r.pts.count - 1 {
                let a = r.pts[i] - down, b = r.pts[i + 1] - down
                statics.limb(a, b, r.r, railTone(i, pipe) ?? (pipe ? steel : i % 6 < 3 ? V3(0.95, 0.45, 0.04) : V3(0.07, 0.25, 0.75)))
                if pipe && i % 4 == 1 { let m = (a + b) / 2, f = simd_normalize(b - a); statics.limb(m - f * 0.09, m + f * 0.09, r.r * 1.16, steel * 0.55, 1, caps: false); if i % 8 == 1 { statics.limb(m + f * 0.2, m + f * 0.34, r.r * 1.06, ring, 3, caps: false) } }
                if i % (pipe ? 3 : 2) == 0 { let p = a; statics.limb(p, V3(p.x, course.terrain(p.x, -p.z) - 0.3, p.z), pipe ? r.r * 0.42 : 0.06, V3(0.12, 0.13, 0.16), 1, caps: false) }
            }
            if pipe { for (p, q) in [(r.pts[0], r.pts[1]), (r.pts[r.pts.count - 1], r.pts[r.pts.count - 2])] { let f = simd_normalize(p - q), e = p - down; statics.limb(e - f * 0.05, e + f * 0.12, r.r * 1.2, ring, 3, caps: false) } }
        }
        for k in course.rocks {
            if themedRock(k) { continue }
            let q = Quat(angle: g.range(0, 6.28), axis: UP), tone = hot ? V3(0.10, 0.082, 0.08) : simd_mix(V3(0.30, 0.235, 0.17), V3(0.20, 0.20, 0.22), V3(repeating: g.next()))
            statics.add(.rock, trs(k.pos + UP * k.h * 0.28, q, V3(k.r * 1.12, k.h, k.r * 1.12)), tone, 5)
            // dicke Schneehaube mit Überhang
            statics.add(.rock, trs(k.pos + UP * k.h * 1.02, q, V3(k.r * 1.10, min(k.h * 0.26, 2.4), k.r * 1.10) * (hot ? V3(0.86, 0.8, 0.86) : V3(1, 1, 1))), hot ? V3(0.30, 0.27, 0.27) : V3(0.92, 0.95, 1), 6)
        }
        for d in course.rockGates {
            let x = course.center(d), w = course.halfW(d) + 9, y = course.terrain(x, d) + 21
            for i in 0..<5 { let f = Float(i) / 2 - 1
                let c = V3(x + f * w, y - f * f * 5, -d + g.range(-1, 1)), q = Quat(angle: g.range(-0.3, 0.3), axis: V3(0, 0, 1)) * Quat(angle: Float(i) * 1.3, axis: UP)
                statics.add(.rock, trs(c, q, V3(8.5, 4.6, 7)), hot ? V3(0.11, 0.09, 0.085) : V3(0.27, 0.215, 0.165), 5)
                statics.add(.rock, trs(c + UP * 3.1, Quat(angle: Float(i) * 1.3, axis: UP), V3(8.3, 1.7, 6.9)), V3(0.92, 0.95, 1), 6)
                if i > 0 && i < 4 { for k in 0..<3 { let il = g.range(1.2, 3.2); statics.add(.cone, trs(c + V3(Float(k - 1) * 2.3, -2.3, g.range(-2, 2)), Quat(angle: .pi, axis: V3(1, 0, 0)), V3(0.22, il, 0.22)), V3(0.5, 0.8, 0.95), 4) } }
            }
        }
        for (i, d) in course.gates.enumerated() where !themedGate(d) { neonGate(d, i) }
        fences(); lift()
        let exit = course.exitSide != 0; arch(24); arch(L); if exit { arch(course.exitD - 14) }
        // Start- und Zieldorf sowie einzelne Hütten
        for (d, s, t, z) in [(Float(44), Float(1), Float(9), V3(11, 6.2, 8)), (40, -1, 9, V3(8, 3.9, 6)), (66, -1, 10, V3(10, 6.2, 8)), (74, 1, 11, V3(8, 3.9, 7)), (102, -1, 11, V3(8, 3.9, 6)),
                             (660, 1, 11, V3(8, 3.9, 6)), (1290, -1, 12, V3(9, 6.2, 7)), (1700, 1, 11, V3(8, 3.9, 6)), (2170, -1, 11, V3(8, 3.9, 6)), (2560, 1, 12, V3(9, 6.2, 7)),
                             (L - 50, 1, 10, V3(11, 6.2, 8)), (L - 30, -1, 10, V3(9, 6.2, 8)), (L + 20, 1, 10, V3(8, 3.9, 6)), (L + 40, -1, 10, V3(11, 6.2, 8)), (L + 80, 1, 10, V3(9, 6.2, 8))] where course.index < 4 && !(exit && d > L - 190) || d < 150 || d > L - 60 && !exit { if course.sites.contains(where: { abs($0.d - d) < 16 && $0.side == s }) { continue }; hut(d, s, t, z) }
        func crowd(_ a: Float, _ b: Float, _ n: Int) {
            for _ in 0..<n { let s: Float = g.next() < 0.5 ? -1 : 1; person(at(g.range(a, b), s, g.range(0.8, 4)), face: g.range(-0.5, 0.5) + .pi / 2) }
        }
        groomer(118, -1, 9); if !exit { groomer(L + 60, -1, 24) }; snowman(52, -1, 6.5); snowman(88, 1, 6); if !exit { snowman(L - 12, 1, 6.5) }
        stall(30, -1, 7.5, V3(0.75, 0.08, 0.08)); stall(56, 1, 6.5, V3(0.05, 0.3, 0.65)); stall(82, -1, 7, V3(0.06, 0.42, 0.2)); if !exit { stall(L - 14, -1, 7, V3(0.75, 0.08, 0.08)); stall(L + 6, 1, 7, V3(0.95, 0.5, 0.05)) }
        flags(14, 100); flags(L - 70, L + 60)
        crowd(12, 95, 90); crowd(L - 60, L + 80, 130)
        for k in course.kickers where k.h > 4.5 && !k.alt && !k.soft { if !course.nearRiver(k.d, 40) { crowd(k.d - 8, k.d + 14, 20) } }
        var d: Float = 20, i = 0
        while d < course.maxD - 60 {
            if course.flow && course.alive(d) > 0 { d += 32; i += 1; continue }      // hier führen Wände und Farbe
            for s in [Float(-1), 1] where !course.nearRiver(d, 13) && course.strait(d, 10) == nil {
                let p = at(d, s, 0.4), c = s < 0 ? V3(0.85, 0.07, 0.08) : V3(0.05, 0.22, 0.8)
                statics.limb(p, p + UP * 1.9, 0.05, c)
                statics.add(.sphere, trs(p + UP * 2.1, Quat(angle: 0, axis: UP), V3(0.3, 0.3, 0.06)), c)
            }
            if i % 2 == 0 && !course.nearCave(d + 9, 6) && !course.nearRiver(d + 9, 14) && course.strait(d + 9, 10) == nil {
                let s: Float = i % 4 == 0 ? 1 : -1, p = at(d + 9, s, 2.2), top = p + UP * 5
                statics.limb(p, top, 0.08, V3(0.04, 0.045, 0.06))
                statics.add(.box, trs(top + UP * 0.3, Quat(angle: 0, axis: UP), V3(0.4, 0.55, 0.4)), V3(1.0, 0.74, 0.38), 3)
                statics.add(.cone, trs(top + UP * 0.58, Quat(angle: 0, axis: UP), V3(0.42, 0.35, 0.42)), V3(0.05, 0.05, 0.06), 2)
                lamps.append(top + UP * 0.3)
            }
            d += 32; i += 1
        }
        for p in course.track.drops where !course.flow { for s in [Float(-1), 1] { for _ in 0..<(course.index == 2 ? 4 : 2) {
            let q = at(p + g.range(-6, 12), s, g.range(2.5, 6))
            for _ in 0..<6 {
                let w = g.range(0.4, 0.95), a = g.range(0, 6.28), t = g.range(0.1, 0.65)
                statics.add(.gem, trs(q + V3(g.range(-1, 1), -0.5, g.range(-1, 1)), Quat(angle: t, axis: V3(cos(a), 0, sin(a))), V3(w, g.range(2, 4.8), w)), V3(0.3, 0.68, 0.85), 4)
            }
        } } }
        // Heißluftballons
        for (d, x, h) in [(Float(500), Float(-130), Float(20)), (1250, 150, 0), (2250, -150, 15), (L - 100, 130, 10)] {
            let c = V3(course.center(d) + x, course.base(d) + 95 + h, -d); if !course.path.inside(c.x, d, 14) { continue }
            for k in 0..<5 { let y = Float(k - 2) * 3.0, r = sqrt(max(0, 81 - y * y)); statics.add(.sphere, trs(c + UP * y, Quat(angle: 0, axis: UP), V3(r, 4.4, r)), k % 2 == 0 ? V3(0.9, 0.3, 0.08) : V3(0.06, 0.5, 0.55)) }
            statics.add(.box, trs(c - UP * 14, Quat(angle: 0, axis: UP), V3(2, 1.6, 2)), V3(0.3, 0.17, 0.08))
            for s in [V3(1, 0, 1), V3(-1, 0, 1), V3(1, 0, -1), V3(-1, 0, -1)] { statics.limb(c - UP * 13.2 + s, c - UP * 6 + s * 3, 0.04, V3(0.1, 0.1, 0.1), 1, caps: false) }
        }
    }
}
func premul(_ c: V4) -> V4 { V4(c.x * c.w, c.y * c.w, c.z * c.w, c.w) }
struct UncheckedBox<T>: @unchecked Sendable { let v: UnsafeMutableBufferPointer<T>; init(_ v: UnsafeMutableBufferPointer<T>) { self.v = v } }
