import simd
import Foundation

struct Kicker { var d: Float; var u: Float; var halfW: Float; var len: Float; var h: Float; var alt = false }
struct Rail { var pts: [V3]; var d0: Float; var d1: Float }
struct Ice { var d0: Float; var d1: Float; var u: Float; var w: Float; var edge: Float }
struct Cave { var a: Float; var b: Float }
struct Tree { var pos: V3; var h: Float; var r: Float }

/// Beschreibung einer wählbaren Strecke
struct Track {
    var de: (name: String, info: String), en: (name: String, info: String)
    var name: String { Language.english ? en.name : de.name }
    var info: String { Language.english ? en.info : de.info }
    var level: Int, mood: Int, seed: UInt64, length: Float
    var slope: Float, wave: Float, ampA: Float, lenA: Float, ampB: Float, lenB: Float, halfWidth: Float
    var shortcuts: [(a: Float, b: Float, side: Float)], drops: [Float]
    var gap: ClosedRange<Float> = 90...130, big: Float = 0.3, rails: Float = 0.4, forest: Float = 1, paint: Float = 0.55
    static let all: [Track] = [
        Track(de: ("Tannenrausch", "Der Klassiker: von allem etwas"), en: ("Pine Rush", "The classic: a bit of everything"), level: 1, mood: 0, seed: 1, length: 3400, slope: 0.29, wave: 0.05, ampA: 36, lenA: 175, ampB: 17, lenB: 74, halfWidth: 15,
              shortcuts: [(720, 1070, 1), (1760, 2120, -1), (2640, 2960, 1)], drops: [430, 1240, 1620, 2300, 3080]),
        Track(de: ("Neonpark", "Schanze an Schanze, Rails ohne Ende"), en: ("Neon Park", "Kicker after kicker, endless rails"), level: 2, mood: 1, seed: 22, length: 2700, slope: 0.27, wave: 0.03, ampA: 22, lenA: 210, ampB: 8, lenB: 90, halfWidth: 19,
              shortcuts: [(1150, 1480, -1)], drops: [820, 1900], gap: 98...128, big: 0.35, rails: 0.8, forest: 0.6, paint: 1),
        Track(de: ("Gletschersturz", "Steil, eisig, riesige Klippen"), en: ("Glacier Drop", "Steep, icy, gigantic cliffs"), level: 3, mood: 2, seed: 35, length: 3000, slope: 0.33, wave: 0.06, ampA: 30, lenA: 230, ampB: 12, lenB: 95, halfWidth: 17,
              shortcuts: [(1010, 1340, 1), (2150, 2460, -1)], drops: [330, 640, 960, 1420, 1720, 2060, 2540, 2790], gap: 100...150, big: 0.65, rails: 0.2, forest: 0.3, paint: 0.4),
        Track(de: ("Schlangengrat", "Lang, eng und voller Abkürzungen"), en: ("Serpent Ridge", "Long, narrow, full of shortcuts"), level: 3, mood: 3, seed: 48, length: 4200, slope: 0.29, wave: 0.05, ampA: 44, lenA: 165, ampB: 21, lenB: 70, halfWidth: 12,
              shortcuts: [(520, 860, -1), (1220, 1560, 1), (1960, 2300, -1), (2720, 3060, 1), (3440, 3780, -1)], drops: [430, 1130, 1880, 2600, 3320], gap: 95...140, big: 0.25, rails: 0.45, forest: 1.2),
    ]
}

/// Prozedurale Abfahrt. d = Meter talwärts, Welt-z = -d.
final class Course {
    let track: Track, index: Int
    var length: Float { track.length }
    let maxD: Float
    private var baseY: [Float] = []
    private var baseS: [Float] = []
    private(set) var kickers: [Kicker] = []
    private(set) var rails: [Rail] = []
    private(set) var trees: [Tree] = []
    private(set) var ice: [Ice] = []
    private(set) var rocks: [Tree] = []
    private(set) var caves: [Cave] = []
    private(set) var gates: [Float] = [], rockGates: [Float] = []
    private var buckets: [Int: [Tree]] = [:]

    init(_ index: Int = 0) {
        self.index = index; track = Track.all[index]; maxD = track.length + 360
        var y: Float = 0
        for i in 0...Int(maxD) + 60 {
            let s = slope(Float(i))
            baseY.append(y); baseS.append(-s)
            y -= 0.5 * (s + slope(Float(i + 1)))
        }
        buildFeatures(); placeCaves()
        placeIce(); placeRocks(); plantTrees()
    }

    func slope(_ d: Float) -> Float {
        var s: Float = track.slope + track.wave * sin(d / 110) + 0.03 * sin(d / 47 + 2)
        s = lerp(0.42, s, smooth(20, 110, d))
        for p in track.drops {
            s = lerp(s, 0.02, smooth(p - 14, p - 4, d) * (1 - smooth(p + 9, p + 13, d)))
            s = lerp(s, 0.78, smooth(p + 9, p + 13, d) * (1 - smooth(p + 44, p + 78, d)))
        }
        return lerp(s, -0.06, smooth(length + 10, length + 130, d))
    }
    func base(_ d: Float) -> Float {
        let c = clamp(d, 0, maxD + 50), i = Int(c), t = c - Float(i)
        let t2 = t * t, t3 = t2 * t
        let y = (2 * t3 - 3 * t2 + 1) * baseY[i] + (t3 - 2 * t2 + t) * baseS[i]
            + (3 * t2 - 2 * t3) * baseY[i + 1] + (t3 - t2) * baseS[i + 1]
        return d < 0 ? y - d * 0.42 : y
    }
    private func spine(_ d: Float) -> Float {
        smooth(30, 240, d) * (1 - smooth(length - 200, length, d) * 0.8) * (track.ampA * sin(d / track.lenA) + track.ampB * sin(d / track.lenB + 1))
    }
    func center(_ d: Float) -> Float {
        var c = spine(d)
        for s in track.shortcuts where d > s.a && d < s.b {
            let k = sin(.pi * (d - s.a) / (s.b - s.a)); c += s.side * 36 * k * k
        }
        return c
    }
    /// Mittellinie der Abkürzung, falls hier eine existiert
    func altCenter(_ d: Float) -> Float? {
        for s in track.shortcuts where d > s.a && d < s.b {
            let k = sin(.pi * (d - s.a) / (s.b - s.a)); return spine(d) - s.side * 13 * k * k
        }
        return nil
    }
    func halfW(_ d: Float) -> Float { track.halfWidth + 3 * sin(d / 90) + 14 * smooth(length - 30, length + 80, d) }

    /// Meter außerhalb der nächsten Piste (negativ = auf der Piste)
    func offTrack(_ x: Float, _ d: Float) -> Float {
        var o = abs(x - center(d)) - halfW(d)
        if let c = altCenter(d) { o = min(o, abs(x - c) - 6.5) }
        return o
    }
    /// 0 = offen, 1 = hohe Wand; links und rechts wechseln unabhängig
    func flank(_ d: Float, _ side: Float) -> Float {
        let v = noise(d / 125 + side * 40 + Float(track.seed) * 3.7, 5.5 + side)
        var w: Float = 0
        for s in track.shortcuts { w = max(w, smooth(s.a - 90, s.a, d) * (1 - smooth(s.b, s.b + 90, d))) }
        let open = smooth(0.30, 0.72, v)
        return lerp(open, max(0.55, open), w)
    }
    /// Seite der Kurvenbande (-1, +1) oder 0
    func fenceSide(_ d: Float) -> Float {
        guard d > 120, d < length - 80 else { return 0 }
        if nearCave(d, 6) { return 0 }
        for s in track.shortcuts where d > s.a - 25 && d < s.b + 25 { return 0 }
        let k = center(d + 14) + center(d - 14) - 2 * center(d)
        return abs(k) < 0.52 ? 0 : (k > 0 ? -1 : 1)
    }
    static let fenceT: Float = 1.3
    func terrain(_ x: Float, _ d: Float) -> Float {
        let t = offTrack(x, d)
        var h = base(d) + (noise(x / 14, d / 14) - 0.5) * 0.3
        if t > 0 {
            // Flanke: mal steile Wand, mal offener Hang mit Fernblick
            let side: Float = x > center(d) ? 1 : -1, wall = flank(d, side), lip = min(wall * 1.5, 1)
            h += t < 13 ? 0.043 * t * t * lerp(0.42, 1, lip) : (7.27 + (t < 26 ? 1.118 * (t - 13) : 14.53 + 0.4 * (t - 26)) * wall * 1.15) * lerp(0.42, 1, lip) - smooth(24, 95, t) * 30 * (1 - lip)
            // geschwungene Schneewellen
            h += (0.5 + 0.5 * sin(d / 17 + side * 2 + t * 0.10)) * 2.6 * smooth(4, 15, t) * (1 - smooth(45, 80, t))
            h -= smooth(88, 175, t) * 170
            h += noise(x / 38 + 9, d / 38) * 17 * smooth(12, 55, t) + noise(x / 9, d / 9) * 1.6 * smooth(6, 25, t)
        }
        return h
    }
    func kickerX(_ k: Kicker, _ d: Float) -> Float { (k.alt ? (altCenter(d) ?? center(d)) : center(d)) + k.u }
    func kickerY(_ k: Kicker, _ x: Float, _ d: Float) -> Float {
        let p = clamp((d - k.d + k.len) / k.len, 0, 1.1)
        return terrain(x, d) + k.h * pow(p, 1.7)
    }
    /// Boden unter dem Punkt; Schanzen zählen nur, wenn man nicht unter ihnen ist.
    func ground(_ x: Float, _ d: Float, _ y: Float) -> (h: Float, kicker: Int) {
        if onRoof(x, d, y) { return (roofY(x, d), -2) }
        for (i, k) in kickers.enumerated() where d <= k.d && d >= k.d - k.len && abs(x - kickerX(k, d)) < k.halfW {
            let h = kickerY(k, x, d)
            if h < y + 0.5 { return (h, i) }
        }
        return (terrain(x, d), -1)
    }
    /// Steckt der Punkt seitlich in einer Schanze? Liefert die x-Position an der nächsten Seitenwand.
    func kickerWall(_ p: V3) -> (x: Float, side: Float)? {
        let d = -p.z
        for k in kickers where d < k.d && d > k.d - k.len {
            let kx = kickerX(k, d), o = p.x - kx
            if abs(o) < k.halfW + 0.15 && kickerY(k, clamp(p.x, kx - k.halfW, kx + k.halfW), d) >= p.y + 0.5 { let s: Float = o < 0 ? -1 : 1; return (kx + s * (k.halfW + 0.2), s) }
        }
        return nil
    }
    func normal(_ x: Float, _ d: Float, kicker: Int) -> V3 {
        let e: Float = 0.35
        let f: (Float, Float) -> Float = kicker >= 0 ? { self.kickerY(self.kickers[kicker], $0, $1) } : kicker == -2 ? { self.roofY($0, $1) } : { self.terrain($0, $1) }
        let dx = (f(x + e, d) - f(x - e, d)) / (2 * e), dd = (f(x, d + e) - f(x, d - e)) / (2 * e)
        return simd_normalize(V3(-dx, 1, dd))   // z = -d
    }
    func heading(_ d: Float) -> Float { atan2(center(d + 4) - center(d - 4), 8) }

    // MARK: Eishöhlen: Tunnel über der Piste, das Dach ist ebenfalls befahrbar
    func nearCave(_ d: Float, _ m: Float) -> Bool { caves.contains { d > $0.a - m && d < $0.b + m } }
    func caveR(_ d: Float) -> Float { halfW(d) + 4.5 }
    static let caveWall: Float = 10
    func ceiling(_ x: Float, _ d: Float) -> Float { let u = (x - center(d)) / caveR(d); return base(d) - 0.5 + 13 * sqrt(max(0, 1 - u * u)) }
    func roofY(_ x: Float, _ d: Float) -> Float {
        let u = min(abs(x - center(d)) / (caveR(d) + Self.caveWall), 1)
        return max(terrain(x, d), base(d) + 17.5 * (1 - pow(u, 2.6)) + (noise(x / 9 + 3, d / 9) - 0.5) * 1.4)
    }
    /// Über der Mitte der Eisdecke gilt das Dach als Boden, darunter die Höhle
    func onRoof(_ x: Float, _ d: Float, _ y: Float) -> Bool {
        nearCave(d, 0) && abs(x - center(d)) < caveR(d) + Self.caveWall && y > (ceiling(x, d) + roofY(x, d)) / 2
    }
    func inCave(_ p: V3) -> Bool { nearCave(-p.z, 0) && abs(p.x - center(-p.z)) < caveR(-p.z) && !onRoof(p.x, -p.z, p.y) }
    private func placeCaves() {
        for _ in 0..<(index == 2 ? 2 : 1) {
            var best: (cost: Float, a: Float)?; let len: Float = index == 2 ? 165 : 140
            var a = length * 0.2
            while a < length * 0.85 {
                let b = a + len
                let free = !track.shortcuts.contains { $0.a < b + 60 && $0.b > a - 60 } && !track.drops.contains { $0 > a - 95 && $0 < b + 30 } && !nearCave(a, 700)
                if free {
                    let cost = kickers.reduce(Float(0)) { $0 + ($1.d > a - 100 && $1.d - $1.len < b + 16 ? 1 : 0) }
                    if best == nil || cost < best!.cost { best = (cost, a) }
                }
                a += 10
            }
            guard let q = best else { continue }
            let c = Cave(a: q.a, b: q.a + len); caves.append(c)
            kickers.removeAll { $0.d > c.a - 100 && $0.d - $0.len < c.b + 16 }      // in der Höhle springt niemand gegen die Decke
            if !rails.contains(where: { $0.d1 > c.a && $0.d0 < c.b }) {
                var p: [V3] = [], d = c.a + 40
                while d <= c.b - 30 { let x = center(d) + 4.5; p.append(V3(x, terrain(x, d) + lerp(0.3, 1, smooth(c.a + 40, c.a + 49, d)), -d)); d += 3 }
                rails.append(Rail(pts: p, d0: c.a + 40, d1: d - 3))
            }
        }
    }

    private func buildFeatures() {
        func r(_ a: Float, _ b: Float, _ u: Float, _ alt: Bool = false, _ high: Float = 1.0) {
            // Schienen enden rechtzeitig vor einer Schanze oder beginnen erst dahinter
            var a = a, b = b
            func rx(_ d: Float) -> Float { (alt ? (altCenter(d) ?? center(d)) : center(d)) + u }
            for k in kickers {
                let lo = k.d - k.len - 9, hi = k.d + 9
                guard b > lo, a < hi, stride(from: max(a, lo), through: min(b, hi), by: 1).contains(where: { abs(rx($0) - kickerX(k, $0)) < k.halfW + 1.5 }) else { continue }
                if lo - a > b - hi { b = lo } else { a = hi }
            }
            guard b - a >= 18 else { return }
            var p: [V3] = []; var d = a
            while d <= b {
                let x = (alt ? (altCenter(d) ?? center(d)) : center(d)) + u
                let lift = lerp(0.3, high, smooth(a, a + 9, d))
                p.append(V3(x, terrain(x, d) + lift, -d)); d += 3
            }
            rails.append(Rail(pts: p, d0: a, d1: d - 3))
        }
        func k(_ d: Float, _ u: Float, _ w: Float, _ l: Float, _ h: Float, _ alt: Bool = false) {
            kickers.append(Kicker(d: d, u: u, halfW: w, len: l, h: h, alt: alt))
        }
        if index > 0 { generate(k, r); kickers.sort { $0.d < $1.d }; return }
        k(190, 0, 4, 11, 2.8); k(320, -7, 3.2, 11, 3.2); k(325, 7, 3.2, 11, 3.2)
        k(600, 0, 5, 15, 5); k(690, 8, 3, 10, 2.8)
        k(880, 0, 4, 13, 4.2); k(905, 0, 4.5, 14, 4.6, true); k(1010, 0, 4, 11, 3, true)
        k(1150, -6, 3.5, 12, 3.6); k(1248, 0, 6, 15, 3.6); k(1400, 0, 6, 17, 6); k(1530, 7, 3.2, 11, 3.2)
        k(1880, 0, 4, 12, 3.8); k(1930, 0, 4.5, 15, 5, true); k(2060, -4, 4, 12, 3.4)
        k(2200, 6, 3.5, 12, 3.6); k(2308, 0, 7, 16, 4.6); k(2480, 0, 6, 18, 6.6); k(2600, -7, 3.2, 11, 3.2)
        k(2790, 0, 4.5, 15, 5, true); k(2800, 0, 4, 13, 4); k(2990, 0, 5, 14, 4.4)
        k(3260, 0, 7, 19, 7.2)

        r(240, 292, -6); r(370, 414, 6); r(515, 562, 7); r(780, 850, -8); r(945, 990, 0, true)
        r(1180, 1226, 5); r(1320, 1370, -7); r(1455, 1510, 6); r(1560, 1604, 0)
        r(1800, 1880, 0, true, 1.6); r(1965, 2040, 8); r(2230, 2284, -6); r(2390, 2450, 7)
        r(2525, 2580, 0); r(2690, 2760, 0, true, 1.6); r(2860, 2940, -7); r(3020, 3066, 6); r(3180, 3232, -7)
    }

    /// Schanzen und Schienen im gleichmäßigen Rhythmus: Anlauf, Flug, Landung, nächstes Element
    private func generate(_ kick: (Float, Float, Float, Float, Float, Bool) -> Void, _ build: (Float, Float, Float, Bool, Float) -> Void) {
        var g = RNG(track.seed &* 7919)
        // erst alle Schanzen, dann die Schienen drumherum
        var queue: [(Float, Float, Float, Bool, Float)] = []
        defer { for q in queue { build(q.0, q.1, q.2, q.3, q.4) } }
        func rail(_ a: Float, _ b: Float, _ u: Float, _ alt: Bool, _ h: Float) { queue.append((a, b, u, alt, h)) }
        let w = track.halfWidth
        for p in track.drops { kick(p + 8, 0, min(w - 6, 7), 15, g.range(3.2, 4.8), false) }           // Absprung direkt an der Klippe
        for s in track.shortcuts {                                                                       // Abkürzung: Schiene und großer Kicker
            let m = (s.a + s.b) / 2
            rail(m - 62, m - 8, 0, true, 1.4); kick(m + 45, 0, 4.4, 14, 4.8, true)
        }
        var d: Float = 175, side: Float = 1
        while d < length - 190 {
            if track.drops.contains(where: { d > $0 - 60 && d < $0 + 105 }) { d += 12; continue }
            let x = g.next()
            if x < track.big { kick(d, 0, min(w - 7, 6), 17, g.range(5, 6.8), false); d += 45 }
            else if x < track.big + 0.3 { kick(d, -w * 0.45, 3.2, 11, 3.3, false); kick(d + 4, w * 0.45, 3.2, 11, 3.3, false) }
            else { kick(d, side * g.range(0, w * 0.35), 4.2, 12, g.range(3.2, 4.4), false) }
            if g.next() < track.rails { let a = d + 74, l = g.range(38, 60); rail(a, a + l, side * w * g.range(0.3, 0.5), false, 1.0); if track.rails > 0.7 { rail(a + 8, a + l, -side * w * 0.4, false, 1.0) } }
            side = -side; d += g.range(track.gap.lowerBound, track.gap.upperBound)
        }
        kick(length - 130, 0, min(w - 5, 7), 19, 7.2, false)
    }
    /// Farbe im Schnee an Absprung und Landung; a = Deckkraft
    func paint(_ x: Float, _ d: Float) -> V4 {
        var c = V4()
        for (i, k) in kickers.enumerated() where d > k.d - k.len - 34 && d < k.d + 66 {
            let u = abs(x - kickerX(k, d)) / (k.halfW + 2.5)
            let run = smooth(k.d - k.len - 34, k.d - k.len - 6, d) * (1 - smooth(k.d - 1, k.d + 2, d)), out = smooth(k.d + 14, k.d + 26, d) * (1 - smooth(k.d + 38, k.d + 66, d))
            let a = max(run, out * 0.8) * (1 - smooth(0.55, 1.15, u)) * track.paint
            if a > c.w { let p = [V3(0.02, 0.55, 0.85), V3(1, 0.32, 0.03), V3(0.75, 0.08, 0.6)]; c = V4(p[(i + (run > out ? 0 : 1)) % 3], a) }
        }
        return c
    }

    /// Eis: Bänder mitten auf der Piste und Streifen am hochgezogenen Rand
    private func placeIce() {
        var g = RNG(track.seed &* 577 &+ 3), d: Float = 110, i = 0
        while d < length - 120 {
            let l = g.range(45, 95) * (index == 2 ? 1.3 : 1), side: Float = g.next() < 0.5 ? -1 : 1
            if i % 2 == 0 { ice.append(Ice(d0: d, d1: d + l, u: side * g.range(0.2, 0.5) * track.halfWidth, w: g.range(2, 3.2), edge: 0)) }
            else { ice.append(Ice(d0: d, d1: d + l, u: 0, w: g.range(2.4, 3.4), edge: side)) }
            i += 1; d += l * 0.6 + g.range(35, 85) * (index == 2 ? 0.6 : 1)
        }
        ice.removeAll { p in caves.contains { p.d1 > $0.a - 5 && p.d0 < $0.b + 5 } }
        for c in caves { ice.append(Ice(d0: c.a + 4, d1: c.b + 10, u: -2.5, w: 4.2, edge: 0)) }      // Höhlenboden
        ice.sort { $0.d0 < $1.d0 }
        // kein Eis unter Schanzen: davor enden oder dahinter beginnen
        ice = ice.compactMap { p in
            var p = p
            for k in kickers {
                let lo = k.d - k.len - 1, hi = k.d + 14
                guard p.d1 > lo, p.d0 < hi, abs(kickerX(k, k.d) - iceX(p, k.d)) < k.halfW + p.w + 0.5 else { continue }
                if lo - p.d0 > p.d1 - hi { p.d1 = lo } else { p.d0 = hi }
            }
            return p.d1 - p.d0 >= 24 ? p : nil
        }
    }
    func iceX(_ p: Ice, _ d: Float) -> Float {
        p.edge != 0 ? center(d) + p.edge * (halfW(d) - 0.6) : center(d) + p.u + 1.6 * sin(d / 19 + p.d0)
    }
    /// 0 = Schnee, 1 = blankes Eis
    func iceAt(_ x: Float, _ d: Float) -> Float {
        var v: Float = 0
        for p in ice where d > p.d0 && d < p.d1 {
            let ends = smooth(p.d0, p.d0 + 9, d) * (1 - smooth(p.d1 - 12, p.d1, d))
            v = max(v, (1 - smooth(0.55, 1.15, abs(x - iceX(p, d)) / p.w)) * ends)
        }
        return v
    }
    private func placeRocks() {
        var g = RNG(track.seed &* 991 &+ 5)
        func rock(_ d: Float, _ s: Float, _ t: Float, _ rad: Float, _ h: Float) {
            let x = center(d) + s * (halfW(d) + t); if offTrack(x, d) < rad + 1.2 || (nearCave(d, rad + 3) && offTrack(x, d) < rad + 17) { return }
            let k = Tree(pos: V3(x, terrain(x, d), -d), h: h, r: rad)
            rocks.append(k); for b in Int(floor((d - rad) / 8))...Int(floor((d + rad) / 8)) { buckets[b, default: []].append(k) }
        }
        var d: Float = 135
        while d < length - 90 {
            let s: Float = g.next() < 0.5 ? -1 : 1, big = g.next() < 0.4, rad = big ? g.range(5, 9.5) : g.range(1.6, 3.6)
            rock(d, s, rad + g.range(2.5, 14), rad, rad * g.range(1.0, 1.7))
            if g.next() < 0.5 { let q = g.range(1.2, 2.6); rock(d + rad + g.range(1, 5), s, q + g.range(3, 12), q, q * 1.2) }
            d += g.range(14, 42)
        }
        // Tore dort, wo niemand hindurchfliegt oder -springt
        func calm(_ d: Float) -> Bool { !nearCave(d, 25) && altCenter(d) == nil && altCenter(d + 20) == nil && altCenter(d - 20) == nil && !kickers.contains { d > $0.d - 22 && d < $0.d + 24 } }
        d = 150; var i = 0
        while d < length - 160 { if calm(d) { if i % 3 == 2 { rockGates.append(d) } else { gates.append(d) }; i += 1; d += 270 } else { d += 6 } }
        for q in rockGates { for s in [Float(-1), 1] { rock(q, s, 9, 7, 17) } }
    }

    private func plantTrees() {
        var g = RNG(4711 &+ track.seed &* 31)
        var d: Float = -40
        while d < maxD - 20 {
            d += g.range(0.4, 1.7) / track.forest
            let side: Float = g.next() < 0.5 ? -1 : 1
            let t = 8 + 78 * pow(g.next(), 1.3)
            let x = center(d) + side * (halfW(d) + t)
            if offTrack(x, d) < 7 || (nearCave(d, 4) && offTrack(x, d) < 17) { continue }
            if noise(x / 30 + 50, d / 30) < 0.33 { continue }
            let h = g.range(5, 12)
            if rocks.contains(where: { abs($0.pos.z + d) < $0.r + 1 && abs($0.pos.x - x) < $0.r + 1 }) { continue }
            let t0 = Tree(pos: V3(x, terrain(x, d) - 0.3, -d), h: h, r: 0.35 + h * 0.03)
            trees.append(t0); buckets[Int(floor(d / 8)), default: []].append(t0)
        }
    }
    func treeHit(_ p: V3) -> Tree? {
        let b = Int(floor(-p.z / 8))
        for k in b - 1...b + 1 {
            for t in buckets[k] ?? [] {
                if p.y < t.pos.y + t.h * 0.8 && simd_length(V2(p.x - t.pos.x, p.z - t.pos.z)) < t.r + 0.35 { return t }
            }
        }
        return nil
    }
}
