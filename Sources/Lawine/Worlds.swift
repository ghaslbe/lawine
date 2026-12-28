import simd
import Foundation

/// Zugefrorene Bucht: ebene Strecke aus Eisschollen, dazwischen offenes Wasser
struct Strait { var a: Float; var b: Float }
/// Lore, die auf Gleisen quer über die Piste pendelt
struct Cart { var d: Float; var period: Float; var amp: Float }
/// Wackelpudding: federt den Fahrer hoch
struct Jelly { var d: Float; var u: Float; var r: Float; var tone: Int }
/// Schmelzwasserbach quer über die Piste
struct Brook { var d: Float; var skew: Float }

extension Course {
    // MARK: Eisschollen
    func strait(_ d: Float, _ m: Float = 0) -> Strait? {
        for s in track.straits where d > s.a - m && d < s.b + m { return s }
        return nil
    }
    func seaY(_ s: Strait) -> Float { base((s.a + s.b) / 2) - 1.3 }
    static func floeGaps(_ t: Track) -> [Float] {
        var out: [Float] = []
        for s in t.straits { var g = s.a + 26; while g < s.b - 20 { out.append(g); g += 29 + 6 * sin(g) } }
        return out
    }
    func gapLine(_ g: Float, _ x: Float) -> Float { g + 2 * sin(x / 9 + g) }
    /// Höhe in der Bucht: Scholle, Wasser oder Ufer; h = Gelände ohne Meer
    func sea(_ s: Strait, _ x: Float, _ d: Float, _ h: Float) -> Float {
        let along = smooth(s.a - 8, s.a + 8, d) * (1 - smooth(s.b - 8, s.b + 8, d)); guard along > 0 else { return h }
        let y0 = base(d), o = abs(x - center(d)), fw = halfW(d) + 6 + 5 * noise(d / 9, x > 0 ? 3 : 8)
        var top = y0 + (noise(x / 14, d / 14) - 0.5) * 0.15, hole = smooth(fw - 1.2, fw + 1, o)
        for g in gaps where abs(d - g) < 15 {
            let u = gapLine(g, x) - d
            if u > 0 { top += 0.75 * smooth(12, 2.6, u) }          // Kante schiebt sich hoch: kleiner Absprung
            hole = max(hole, 1 - smooth(1.8, 2.8, abs(u)))
        }
        let water = seaY(s) - 2, L = path.lim(d, x), near = L < Path.far
        let bank = max(near ? min(112, L - 62) : 112, fw + 8)
        var v = lerp(top, water, hole)
        v = lerp(v, y0 + 4 + 5 * noise(x / 17, d / 17), smooth(bank, bank + 20, o))
        v = lerp(v, h, near ? smooth(L - 32, L - 12, abs(x)) : smooth(150, 175, o))
        return lerp(h, v, along)
    }
    /// Ins Wasser gefallen? Liefert die Stelle, an der es weitergeht
    func splash(_ p: V3) -> Float? {
        let d = -p.z; guard let s = strait(d), p.y < seaY(s) + 0.35, abs(p.x - center(d)) < 100 else { return nil }
        var t = d + 3; for g in gaps where abs(t - g) < 9 { t = g + 9 }
        return t
    }
    // MARK: Loren
    func cartX(_ c: Cart, _ t: Float) -> Float { center(c.d) + c.amp * cos(t * 2 * .pi / c.period) }
    func cartHit(_ p: V3) -> Cart? {
        for c in carts where abs(-p.z - c.d) < 1.3 {
            let x = cartX(c, time); if abs(p.x - x) < 1.7 && p.y < terrain(x, c.d) + 1.9 { return c }
        }
        return nil
    }
    // MARK: Pudding, Bäche, Wind
    func jellyAt(_ x: Float, _ d: Float) -> Int? {
        for (i, j) in jellies.enumerated() where abs(d - j.d) < j.r { let u = x - center(j.d) - j.u; if u * u + (d - j.d) * (d - j.d) < j.r * j.r { return i } }
        return nil
    }
    func wetAt(_ x: Float, _ d: Float) -> Float {
        var v: Float = 0
        for b in brooks where abs(d - b.d) < 45 { v = max(v, 1 - smooth(1.9, 3.3, abs(d - b.d - b.skew * (x - center(b.d)) - 1.8 * sin(x / 7)))) }
        return v
    }
    /// Seitenböen auf dem Sturmgrat in m/s²; kommen und gehen
    func wind(_ t: Float) -> Float {
        guard track.theme == .storm else { return 0 }
        let g = sin(t * 0.62) + 0.8 * sin(t * 0.27 + 2); return (g > 0 ? 1 : -1) * smooth(0.45, 1.3, abs(g)) * 10
    }
    /// Schnee schmilzt talwärts: 0 = verschneit, 1 = Wiese
    func melt(_ x: Float, _ d: Float) -> Float {
        guard track.theme == .blossom else { return 0 }
        return smooth(0.22, 0.85, d / length) * lerp(0.30, 1, smooth(-1, 4, offTrack(x, d)))
    }
}

extension World {
    var theme: Theme { course.track.theme }
    static let sweets: [V3] = [V3(0.95, 0.22, 0.42), V3(0.25, 0.78, 0.62), V3(0.98, 0.72, 0.16), V3(0.55, 0.32, 0.85), V3(0.25, 0.58, 0.95)]
    static let still = Quat(ix: 0, iy: 0, iz: 0, r: 1)

    // MARK: Bäume und Felsen je Welt
    /// true, wenn der Baum hier schon gebaut wurde
    func themedTree(_ t: Tree) -> Bool {
        let q = Quat(angle: dice.range(0, 6.28), axis: UP), p = t.pos, h = t.h
        switch theme {
        case .blossom:
            if dice.next() < 0.25 {        // Bambus
                for _ in 0..<5 {
                    let o = p + V3(dice.range(-0.9, 0.9), 0, dice.range(-0.9, 0.9)), l = h * dice.range(0.8, 1.2), tip = o + V3(dice.range(-0.9, 0.9), l, dice.range(-0.9, 0.9)), g = V3(0.20, 0.42, 0.09) * dice.range(0.7, 1.3)
                    statics.limb(o, tip, 0.075, g, 1, caps: false)
                    for k in 0..<3 { statics.add(.leaf, trs(simd_mix(o, tip, V3(repeating: 0.62 + Float(k) * 0.17)), q, V3(0.85, 0.42, 0.85)), g * 0.9, 9) }
                }
                return true
            }
            let bark = V3(0.13, 0.075, 0.06), fork = p + V3(dice.range(-0.4, 0.4), h * 0.36, dice.range(-0.4, 0.4)), pink = simd_mix(V3(1.0, 0.42, 0.58), V3(1.0, 0.74, 0.82), V3(repeating: dice.next()))
            statics.limb(p - UP * 0.5, fork, 0.12 + h * 0.022, bark, 1, caps: false)
            for k in 0..<4 {
                let a = Float(k) * 1.57 + dice.range(-0.4, 0.4), r = h * dice.range(0.20, 0.30), e = fork + V3(cos(a) * r, h * dice.range(0.14, 0.34), sin(a) * r)
                statics.limb(fork, e, 0.07 + h * 0.007, bark, 1, caps: false)
                let s = h * dice.range(0.19, 0.27); statics.add(.leaf, trs(e + UP * s * 0.3, q, V3(s, s * 0.72, s) * 1.15), pink * dice.range(0.82, 1.08), 9)
            }
            statics.add(.leaf, trs(fork + UP * h * 0.38, q, V3(h * 0.31, h * 0.23, h * 0.31)), pink, 9); return true
        case .candy:
            if dice.next() < 0.5 {        // Tannen aus Zuckerguss
                statics.add(.fir, trs(p, q, V3(h * 0.88, h, h * 0.88)), [V3(0.30, 0.72, 0.52), V3(0.92, 0.42, 0.60), V3(0.55, 0.45, 0.88)][Int(dice.next() * 2.99)], 9); return true
            }
            let top = p + UP * h * 0.72, r = h * 0.2, c = Self.sweets[Int(dice.next() * 4.99)], f = Quat(angle: dice.range(-0.5, 0.5), axis: UP)
            statics.limb(p - UP * 0.5, top, 0.13, V3(0.95, 0.93, 0.9), 1, caps: false)
            statics.add(.sphere, trs(top + UP * r, f, V3(r, r, 0.26)), c)
            for k in 0..<9 { let a = Float(k) * 0.9, s = r * (0.12 + Float(k) * 0.09); for z in [Float(-0.24), 0.24] { statics.add(.sphere, trs(top + UP * r + f.act(V3(cos(a) * s, sin(a) * s, z * (1 - s / r * 0.4))), f, V3(0.17, 0.17, 0.07)), V3(0.98, 0.95, 0.95)) } }
            return true
        case .mine:        // kahl und krumm
            let bark = V3(0.085, 0.08, 0.085), bend = p + V3(dice.range(-0.7, 0.7), h * 0.5, dice.range(-0.7, 0.7)), top = bend + V3(dice.range(-1, 1), h * 0.4, dice.range(-1, 1))
            statics.limb(p - UP * 0.4, bend, 0.16 + h * 0.012, bark, 2, caps: false); statics.limb(bend, top, 0.12, bark, 2)
            for k in 0..<5 { let o = simd_mix(p, k < 2 ? bend : top, V3(repeating: 0.55 + 0.1 * Float(k))), a = dice.range(0, 6.28), l = h * dice.range(0.14, 0.28), e = o + V3(cos(a) * l, l * 0.6, sin(a) * l); statics.limb(o, e, 0.06, bark, 1, caps: false); statics.limb(e, e + V3(cos(a + 0.9) * l * 0.5, l * 0.3, sin(a + 0.9) * l * 0.5), 0.035, bark, 1, caps: false) }
            return true
        case .flow: if h > 24 { giant(t); return true }; return false
        default: return false
        }
    }
    func themedRock(_ k: Tree) -> Bool {
        let q = Quat(angle: dice.range(0, 6.28), axis: UP)
        switch theme {
        case .candy:        // Geleefrucht mit Zuckerkristallen
            let c = Self.sweets[Int(dice.next() * 4.99)]
            statics.add(.sphere, trs(k.pos + UP * k.h * 0.1, q, V3(k.r * 1.05, k.h * 0.95, k.r * 1.05)), c * 0.9, 8)
            for _ in 0..<Int(10 + k.r * 5) { let a = dice.range(0, 6.28), b = dice.range(0.1, 1.45), s = dice.range(0.10, 0.2); statics.add(.box, trs(k.pos + V3(cos(a) * cos(b) * k.r * 1.05, k.h * (0.1 + 0.95 * sin(b)), sin(a) * cos(b) * k.r * 1.05), Quat(angle: a, axis: UP), V3(repeating: s)), V3(1, 0.97, 0.98)) }
            return true
        case .sea:
            statics.add(.rock, trs(k.pos + UP * k.h * 0.3, q, V3(k.r * 1.12, k.h, k.r * 1.12)), V3(0.22, 0.52, 0.72), 4)
            statics.add(.rock, trs(k.pos + UP * k.h * 1.02, q, V3(k.r * 1.1, min(k.h * 0.26, 2.4), k.r * 1.1)), V3(0.92, 0.95, 1), 6); return true
        default: return false
        }
    }
    /// Farben für Schienen und Rohre: nil = Standard
    func railTone(_ i: Int, _ pipe: Bool) -> V3? {
        switch theme {
        case .candy: return i % 2 == 0 ? V3(0.92, 0.05, 0.10) : V3(0.97, 0.95, 0.94)
        case .mine: return pipe ? V3(0.30, 0.15, 0.08) : i % 6 < 3 ? V3(0.36, 0.17, 0.08) : V3(0.22, 0.21, 0.22)
        case .blossom: return pipe ? V3(0.30, 0.45, 0.12) : V3(0.72, 0.09, 0.05)
        case .sea: return i % 6 < 3 ? V3(0.75, 0.10, 0.06) : V3(0.90, 0.90, 0.92)
        case .storm: return i % 4 < 2 ? V3(0.92, 0.70, 0.05) : V3(0.08, 0.08, 0.09)
        default: return nil
        }
    }

    // MARK: Tore
    func themedGate(_ d: Float) -> Bool {
        let c = V3(course.center(d), course.terrain(course.center(d), d), -d), w = course.halfW(d) + 1.5, q = Quat(angle: -course.heading(d), axis: UP)
        func box(_ o: V3, _ s: V3, _ col: V3, _ m: Float = 1, _ r: Quat = World.still) { statics.add(.box, trs(c + q.act(o), q * r, s), col, m) }
        func bar(_ a: V3, _ b: V3, _ r: Float, _ col: V3, _ m: Float = 1) { statics.limb(c + q.act(a), c + q.act(b), r, col, m) }
        switch theme {
        case .blossom:        // rotes Torii
            let red = V3(0.78, 0.09, 0.04), dark = V3(0.05, 0.045, 0.05)
            for s in [Float(-1), 1] { bar(V3(s * w, -3, 0), V3(s * (w - 0.8), 11.5, 0), 0.75, red); bar(V3(s * w, -3, 0), V3(s * w * 0.995, 0.9, 0), 0.95, dark) }
            box(V3(0, 9.2, 0), V3(w * 2 + 1.4, 0.9, 0.8), red); box(V3(0, 10.4, 0), V3(1.6, 1.8, 0.5), dark); box(V3(0, 10.4, 0.28), V3(1.1, 1.3, 0.05), V3(1.2, 0.8, 0.25), 3)
            for i in -6...6 { let f = Float(i) / 6; box(V3(f * (w + 2.4), 11.9 + f * f * 1.5, 0), V3((w + 2.4) / 6 + 0.25, 1.0, 1.3), red, 1, Quat(angle: f * 0.16, axis: V3(0, 0, 1))); box(V3(f * (w + 2.6), 12.6 + f * f * 1.6, 0), V3((w + 2.6) / 6 + 0.3, 0.45, 1.9), dark, 2, Quat(angle: f * 0.17, axis: V3(0, 0, 1))) }
            for s in [Float(-1), 1] { lamps.append(c + q.act(V3(s * (w - 3), 6.5, 0))); bar(V3(s * (w - 3), 8.8, 0), V3(s * (w - 3), 7.4, 0), 0.04, dark); statics.add(.sphere, trs(c + q.act(V3(s * (w - 3), 6.7, 0)), q, V3(0.65, 0.8, 0.65)), V3(1.6, 0.42, 0.16), 3) }
            return true
        case .candy:          // riesiger Donut
            let R = w * 0.92, n = 40
            for i in 0..<n { let a = Float(i) / Float(n) * 2 * .pi, p = V3(cos(a) * R, sin(a) * R * 0.78 + 2.5, 0)
                statics.add(.sphere, trs(c + q.act(p), q, V3(2.0, 2.0, 1.9)), V3(0.72, 0.40, 0.17)); statics.add(.sphere, trs(c + q.act(p + V3(0, 0, 0.45)), q, V3(1.9, 1.9, 1.75)), V3(0.95, 0.35, 0.55))
                for k in 0..<4 { let t = dice.range(-1.2, 1.2), b = dice.range(0, 3.1); statics.add(.box, trs(c + q.act(p + V3(cos(a) * t, sin(a) * t, 2.1 - abs(t) * 0.35)), q * Quat(angle: b, axis: V3(0, 0, 1)), V3(0.5, 0.14, 0.14)), Self.sweets[(i + k) % 5] * 1.1) } }
            return true
        case .mine:           // Grubenholz mit Laternen
            let wood = V3(0.21, 0.13, 0.08)
            for s in [Float(-1), 1] { box(V3(s * w, 3.5, 0), V3(1.0, 13, 1.0), wood, 2); bar(V3(s * w, 6, 0), V3(s * (w - 4.5), 9.6, 0), 0.32, wood * 0.8)
                bar(V3(s * (w - 5), 9.4, 0), V3(s * (w - 5), 7.8, 0), 0.04, V3(repeating: 0.05)); box(V3(s * (w - 5), 7.3, 0), V3(0.7, 0.95, 0.7), V3(0.25, 1.3, 0.75), 3); lamps.append(c + q.act(V3(s * (w - 5), 7, 0))) }
            box(V3(0, 10.2, 0), V3(w * 2 + 3, 1.1, 1.1), wood, 2); box(V3(0, 8.6, 0.2), V3(6.5, 1.7, 0.2), wood * 1.4, 1, Quat(angle: 0.06, axis: V3(0, 0, 1)))
            statics.add(.sphere, trs(c + q.act(V3(0, 8.8, 0.4)), q, V3(0.55, 0.6, 0.3)), V3(0.9, 0.88, 0.8)); for s in [Float(-1), 1] { statics.add(.sphere, trs(c + q.act(V3(s * 0.2, 8.85, 0.66)), q, V3(0.13, 0.15, 0.08)), V3(repeating: 0.02)); bar(V3(-s * 1.1, 7.95, 0.4), V3(s * 1.1, 8.5, 0.4), 0.11, V3(0.9, 0.88, 0.8)) }
            return true
        default: return false
        }
    }

    // MARK: Höhlen innen
    /// Leuchtfarben der Kristalle
    var crystal: [V3]? {
        switch theme {
        case .mine: return [V3(0.15, 1.5, 0.75), V3(0.95, 0.25, 1.6), V3(0.2, 0.9, 1.5)]
        case .sea: return [V3(1.5, 0.75, 0.25), V3(0.1, 0.7, 1.2), V3(0.1, 0.7, 1.2)]
        case .blossom: return [V3(1.5, 0.35, 0.65), V3(1.3, 0.55, 0.25), V3(1.2, 0.5, 0.9)]
        case .candy: return [V3(1.6, 0.3, 0.6), V3(0.3, 1.3, 0.9), V3(1.5, 1.0, 0.2)]
        default: return nil
        }
    }
    func themedCave(_ k: Cave) {
        let c = course, wood = V3(0.24, 0.145, 0.085)
        func P(_ d: Float, _ a: Float, _ grow: Float) -> V3 { let R = c.caveR(d) * grow; return V3(c.center(d) - cos(a) * R, c.base(d) - 0.5 + 13 * grow * sin(a), -d) }
        func arc(_ d: Float, _ grow: Float, _ r: Float, _ n: Int, _ col: (Int) -> V3, _ m: Float = 1) { for i in 0..<n { statics.limb(P(d, .pi * Float(i) / Float(n), grow), P(d, .pi * Float(i + 1) / Float(n), grow), r, col(i), m) } }
        switch theme {
        case .mine:        // Stempel und Kappen, Gleise am Rand
            var d = k.a + 5, i = 0
            while d < k.b - 3 {
                let R = c.caveR(d) - 1.3, x = c.center(d), y = c.base(d)
                for s in [Float(-1), 1] { statics.limb(V3(x + s * R, y - 1, -d), V3(x + s * (R - 2.4), y + 9.2, -d), 0.38, wood, 1); statics.limb(V3(x + s * (R - 2), y + 6.6, -d), V3(x + s * (R - 6), y + 9.4, -d), 0.24, wood * 0.8, 1) }
                statics.limb(V3(x - R + 1.6, y + 9.4, -d), V3(x + R - 1.6, y + 9.4, -d), 0.42, wood, 1)
                if i % 2 == 0 { let s: Float = i % 4 == 0 ? 1 : -1, p = V3(x + s * (R - 4.5), y + 7.6, -d); statics.limb(p + UP * 1.7, p, 0.03, V3(repeating: 0.05)); statics.add(.box, trs(p - UP * 0.35, World.still, V3(0.55, 0.75, 0.55)), V3(0.3, 1.4, 0.8), 3); lamps.append(p - UP) }
                d += 9; i += 1
            }
        case .sea:         // Spanten des Wracks, außen Masten und Bugspriet
            var d = k.a + 3
            while d < k.b - 2 { arc(d, 0.97, 0.34, 14, { _ in wood * 0.75 }); d += 5.5 }
            for f in [Float(0.2), 0.5, 0.8] {
                let d = lerp(k.a, k.b, f), x = c.center(d) + 7, y = c.roofY(x, d), top = V3(x + 1.5, y + 23, -d + 2)
                statics.limb(V3(x, y - 3, -d), top, 0.5, wood)
                for (h, w) in [(Float(9), Float(8)), (15, 6), (20, 4)] {
                    let m = simd_mix(V3(x, y, -d), top, V3(repeating: h / 23)); statics.limb(m - V3(w, 0.5, 0), m + V3(w, 0.5, 0), 0.2, wood * 0.9)
                    if h < 18 { for i in 0..<7 { let u = Float(i) / 6 * 2 - 1, l = dice.range(1.5, 5); statics.add(.box, trs(m + V3(u * w * 0.85, -l / 2 - 0.2, 0.25 * cos(u * 2)), World.still, V3(w * 0.26, l, 0.07)), V3(0.62, 0.60, 0.54), 2) } }
                }
                for s in [Float(-1), 1] { statics.limb(top, V3(x + s * 9, c.roofY(x + s * 9, d), -d + 4), 0.05, V3(0.12, 0.1, 0.08), 1, caps: false) }
            }
            for (d, z) in [(k.a, Float(1)), (k.b, Float(-1))] {
                for j in 0..<4 { arc(d - z * 0.6, 1.03 + Float(j) * 0.09, 0.62, 16, { ($0 + j) % 5 == 0 ? V3(0.55, 0.62, 0.68) : wood * (0.7 + 0.12 * Float(j)) }, 2) }
                let q = V3(c.center(d), c.base(d) + 15, -d); statics.limb(q, q + V3(0, 6, z * 15), 0.45, wood)
                for s in [Float(-1), 1] { let p = V3(c.center(d) + s * (c.caveR(d) * 0.45), c.base(d) + 13.6, -d + z); lamps.append(p); statics.add(.box, trs(p, World.still, V3(0.7, 0.9, 0.7)), V3(1.5, 0.85, 0.3), 3) }
            }
        case .blossom:     // Allee aus roten Torii
            var d = k.a + 4
            while d < k.b - 3 {
                let R = c.caveR(d) - 1.6, x = c.center(d), y = c.base(d), red = V3(0.78, 0.10, 0.04)
                for s in [Float(-1), 1] { statics.limb(V3(x + s * R, y - 1, -d), V3(x + s * (R - 0.6), y + 7.6, -d), 0.36, red, 1) }
                statics.limb(V3(x - R - 0.2, y + 6.5, -d), V3(x + R + 0.2, y + 6.5, -d), 0.26, red, 1); statics.limb(V3(x - R, y + 7.7, -d), V3(x + R, y + 7.7, -d), 0.4, V3(0.06, 0.05, 0.05), 1)
                d += 5
            }
        case .candy:
            var d = k.a + 4
            while d < k.b - 3 { arc(d, 0.965, 0.42, 18, { $0 % 2 == 0 ? V3(0.92, 0.05, 0.10) : V3(0.97, 0.95, 0.94) }); d += 8 }
        default: break
        }
    }

    // MARK: Was es nur in einer Welt gibt
    func wonders() {
        let c = course
        for q in c.carts {        // Gleise quer über die Piste
            let cx = c.center(q.d); var x = cx - q.amp - 3, prev: V3?
            while x <= cx + q.amp + 3 {
                let p = V3(x, c.terrain(x, q.d) + 0.03, -q.d)
                statics.add(.box, trs(p, World.still, V3(0.34, 0.12, 2.3)), V3(0.20, 0.12, 0.07))
                if let o = prev { for s in [Float(-0.75), 0.75] { statics.limb(o + V3(0, 0.1, s), p + V3(0, 0.1, s), 0.07, V3(0.42, 0.30, 0.24), 1, caps: false) } }
                prev = p; x += 1.1
            }
            for s in [Float(-1), 1] {        // Warnkreuz mit Lampe
                let x = cx + s * (c.halfW(q.d) + 2), p = V3(x, c.terrain(x, q.d + 0) , -q.d + 9); statics.limb(p - UP, p + UP * 4, 0.12, V3(0.2, 0.2, 0.22))
                for a in [Float(-0.7), 0.7] { statics.add(.box, trs(p + UP * 3.4, Quat(angle: a, axis: V3(0, 0, 1)), V3(2.2, 0.34, 0.1)), V3(0.9, 0.78, 0.1)) }
                statics.add(.sphere, trs(p + UP * 4.3, World.still, V3(repeating: 0.3)), V3(2.0, 0.25, 0.05), 3)
            }
        }
        for j in c.jellies {        // Teller unter dem Pudding; der Pudding selbst wackelt und wird je Bild gebaut
            let x = c.center(j.d) + j.u; statics.add(.sphere, trs(V3(x, c.terrain(x, j.d) - 0.05, -j.d), World.still, V3(j.r * 1.25, 0.3, j.r * 1.25)), V3(0.95, 0.93, 0.96))
        }
        for s in c.track.straits { bay(s) }
        if theme == .avalanche { slabs() }
    }
    /// Meer, Treibeis, Eisberge und Pinguine
    private func bay(_ s: Strait) {
        let c = course, y = c.seaY(s), start = ti.count, cols = 36, rows = Int((s.b - s.a) / 6)
        let o = UInt32(tv.count), w = UInt32(cols + 1)
        for j in 0...rows { for i in 0...cols {
            let d = lerp(s.a - 4, s.b + 4, Float(j) / Float(rows)), u = Float(i) / Float(cols) * 2 - 1, x = clamp(c.center(d) + u * 150, -c.path.lim(d, -1) + 13, c.path.lim(d, 1) - 13)
            tv.append(TV(p: V4(x, y, -d, 0.10), n: V4(0, 1, 0, 0), e: V4(0, 0, 0, 1)))
        } }
        for j in 0..<UInt32(rows) { for i in 0..<UInt32(cols) { let p = o + j * w + i, q = p + w; ti += [p, p + 1, q, p + 1, q + 1, q] } }
        chunks.append((s.a - 4, s.b + 4, start, ti.count - start))
        for _ in 0..<170 {
            let d = dice.range(s.a + 10, s.b - 10), sd: Float = dice.next() < 0.5 ? -1 : 1, t = 15 + 80 * dice.next(), x = c.center(d) + sd * (c.halfW(d) + t), r = dice.range(0.8, 4.5), q = Quat(angle: dice.range(0, 6), axis: UP)
            guard c.path.inside(x, d, 34) else { continue }
            statics.add(.puff, trs(V3(x, y, -d), q, V3(r, 0.5, r)), V3(0.90, 0.95, 1), 6)
            if t > 40 && dice.next() < 0.2 { let h = dice.range(5, 13), b = h * dice.range(0.6, 0.9); statics.add(.rock, trs(V3(x, y + h * 0.2, -d), q, V3(b, h, b)), V3(0.24, 0.56, 0.78), 4); statics.add(.rock, trs(V3(x + b * 0.2, y + h * 0.75, -d), q, V3(b * 0.66, h * 0.5, b * 0.66)), V3(0.92, 0.96, 1), 6) }
        }
        for _ in 0..<46 {         // Pinguine am Rand der Schollen
            let d = dice.range(s.a + 12, s.b - 12), sd: Float = dice.next() < 0.5 ? -1 : 1, x = c.center(d) + sd * (c.halfW(d) + dice.range(1.5, 4.5))
            guard !c.gaps.contains(where: { abs(c.gapLine($0, x) - d) < 4.5 }) else { continue }
            let p = V3(x, c.terrain(x, d), -d), k = dice.range(0.8, 1.15), q = Quat(angle: sd * -1.5 + dice.range(-0.6, 0.6), axis: UP), ink = V3(0.03, 0.035, 0.05)
            func b(_ o: V3, _ z: V3, _ col: V3) { statics.add(.sphere, trs(p + q.act(o * k), q, z * k), col) }
            b(V3(0, 0.5, 0), V3(0.27, 0.46, 0.25), ink); b(V3(0, 0.46, -0.07), V3(0.21, 0.38, 0.21), V3(0.95, 0.95, 0.93)); b(V3(0, 1.0, 0), V3(0.17, 0.17, 0.17), ink)
            b(V3(0, 0.98, -0.2), V3(0.05, 0.04, 0.13), V3(0.95, 0.5, 0.05)); for e in [Float(-1), 1] { b(V3(e * 0.28, 0.55, 0), V3(0.05, 0.3, 0.12), ink); b(V3(e * 0.12, 0.04, -0.1), V3(0.1, 0.04, 0.16), V3(0.95, 0.5, 0.05)) }
        }
    }
    /// Abbruchkanten und Schneebrocken früherer Lawinen
    private func slabs() {
        var d: Float = 200
        while d < course.length - 120 {
            let s: Float = dice.next() < 0.5 ? -1 : 1
            if !course.nearCave(d, 20) { for _ in 0..<9 {
                let e = d + dice.range(-12, 12), t = dice.range(9, 26), x = course.center(e) + s * (course.halfW(e) + t); guard course.path.inside(x, e, 8), course.offTrack(x, e) > 5 else { continue }
                let r = dice.range(0.5, 1.9); statics.add(.box, trs(V3(x, course.terrain(x, e) + r * 0.25, -e), Quat(angle: dice.range(-0.6, 0.6), axis: safeNorm(dice.dir(), UP)) * Quat(angle: dice.range(0, 3), axis: UP), V3(r * 1.5, r, r * 1.3)), V3(0.90, 0.94, 1), 6)
            } }
            d += dice.range(45, 95)
        }
    }
}

extension Theme {
    /// Kennzahl für den Shader
    var code: Float { switch self { case .avalanche: return 1; case .mine: return 2; case .sea: return 3; case .storm: return 4; case .blossom: return 5; case .candy: return 6; case .flow: return 7; default: return 0 } }
}
