import simd
import Foundation

/// Eine Kurve der Streckenachse; k = Krümmung (positiv = rechts), sanft ein- und ausgeleitet
struct Turn {
    var a: Float, b: Float, k: Float
    static let ramp: Float = 28
    init(at a: Float, deg: Float, r: Float) { self.a = a; b = a + abs(deg) * .pi / 180 * r + Self.ramp; k = (deg < 0 ? -1 : 1) / r }
    func kappa(_ d: Float) -> Float { k * clamp((d - a) / Self.ramp, 0, 1) * clamp((b - d) / Self.ramp, 0, 1) }
}

/// Biegt die gerade gerechnete Welt (x quer, d längs) entlang einer Linie mit echten 90°- und 180°-Kurven.
/// Fahrphysik und Gelände rechnen in (x, d); gezeichnet wird die gebogene Welt.
final class Path {
    static let off: Float = 240, far: Float = 185
    let turns: [Turn]
    private(set) var table: [V4] = []                 // je Meter: Ort x, z, Richtung, Krümmung
    private var lims: [[Float]] = [[], []], mids: [[Float]] = [[], []], mates: [[Float]] = [[], []]
    private static let step = 4

    init(_ turns: [Turn], _ maxD: Float) {
        self.turns = turns
        var x = 0.0, z = Double(Self.off), th = 0.0
        for i in 0...Int(maxD + 2 * Self.off) {
            let d = Float(i) - Self.off, k = turns.reduce(Float(0)) { d > $1.a && d < $1.b ? $1.kappa(d) : $0 }
            table.append(V4(Float(x), Float(z), Float(th), k))
            let t2 = th + Double(k) * 0.5; x += sin(t2); z -= cos(t2); th += Double(k)
        }
        limits()
    }
    /// Wie weit reicht das Gelände zur Seite, bis ein anderer Streckenteil näher liegt?
    private func limits() {
        let n = (table.count - 1) / Self.step
        for s in 0..<2 { lims[s] = [Float](repeating: 190, count: n + 1); mids[s] = [Float](repeating: 0, count: n + 1); mates[s] = mids[s] }
        for s in 0..<2 { for i in 0...n { mids[s][i] = Float(i * Self.step) - Self.off; mates[s][i] = mids[s][i] } }
        guard !turns.isEmpty else { return }
        let P = (0...n).map { table[$0 * Self.step] }
        for i in 0...n {
            let c = V2(P[i].x, P[i].y), N = V2(cos(P[i].z), sin(P[i].z))
            for s in 0..<2 {
                let sg: Float = s == 0 ? -1 : 1; var m: Float = 190, best = i
                func reach(_ j: Int) -> Float { let v = c - V2(P[j].x, P[j].y), q = simd_dot(N, v) * sg; return q < -1e-3 ? -simd_length_squared(v) / (2 * q) : 1e9 }
                for j in 0...n where abs(j - i) > 2 { let r = reach(j); if r < m { m = r; best = j } }
                lims[s][i] = m; guard m < 190 else { continue }
                var lo = i, hi = i
                for j in 0...n where abs(j - i) > 2 && reach(j) < m + 0.6 { lo = min(lo, j); hi = max(hi, j) }
                mids[s][i] = Float((lo + hi) * Self.step) / 2 - Self.off; mates[s][i] = Float(best * Self.step) - Self.off
            }
        }
    }
    private func look(_ a: [Float], _ d: Float) -> Float { let f = clamp((d + Self.off) / Float(Self.step), 0, Float(a.count) - 1.001), i = Int(f); return lerp(a[i], a[i + 1], f - Float(i)) }
    private func at(_ d: Float) -> V4 { let f = clamp(d + Self.off, 0, Float(table.count) - 1.001), i = Int(f); return table[i] + (table[i + 1] - table[i]) * (f - Float(i)) }
    func lim(_ d: Float, _ side: Float) -> Float { turns.isEmpty ? 190 : look(lims[side < 0 ? 0 : 1], d) }
    func mid(_ d: Float, _ side: Float) -> Float { look(mids[side < 0 ? 0 : 1], d) }
    func mate(_ d: Float, _ side: Float) -> Float { mates[side < 0 ? 0 : 1][Int(clamp((d + Self.off) / Float(Self.step), 0, Float(mates[0].count) - 1))] }
    /// Größter Sprung nach vorn, wenn man hier quer zum Nachbarhang fährt
    func leap(_ d: Float) -> Float { max(lim(d, -1) < Self.far ? mate(d, -1) - d : 0, lim(d, 1) < Self.far ? mate(d, 1) - d : 0) }
    func kappa(_ d: Float) -> Float { turns.isEmpty ? 0 : at(d).w }
    func theta(_ d: Float) -> Float { turns.isEmpty ? 0 : at(d).z }
    /// Kurve in der Nähe? m = Vorlauf und Nachlauf
    func turning(_ d: Float, _ before: Float = 0, _ after: Float = 0) -> Bool { turns.contains { d > $0.a - before && d < $0.b + after } }
    func mask(_ d: Float) -> Float { turns.reduce(0) { max($0, smooth($1.a - 70, $1.a, d) * (1 - smooth($1.b, $1.b + 70, d))) } }
    func inside(_ x: Float, _ d: Float, _ m: Float) -> Bool { abs(x) < lim(d, x) - m }
    func bend(_ p: V3) -> V3 { let c = at(-p.z); return V3(c.x + cos(c.z) * p.x, p.y, c.y + sin(c.z) * p.x) }
    func turn(_ v: V3, _ d: Float) -> V3 { let t = theta(d), c = cos(t), s = sin(t); return V3(v.x * c - v.z * s, v.y, v.x * s + v.z * c) }
    /// Wie eng die Welt hier zusammenläuft: 1 = auf der Linie, 0 = Mittelpunkt der Kurve
    func squeeze(_ x: Float, _ d: Float) -> Float { 1 - kappa(d) * x }
    /// Punkt q starr an p befestigt statt mitgebogen (sonst wird nahe am Mittelpunkt einer Kehre alles schmal), wieder in gerade Koordinaten
    func rigid(_ q: V3, about p: V3, _ k: Float = 1) -> V3 {
        let a = bend(p) + turn(q - p, -p.z), w = a + (bend(q) - a) * (1 - k)
        var u = unbend(w, near: -p.z)
        if abs(u.x) > lim(u.d, u.x) + 0.5 { let v = unbend(w, near: mate(u.d, u.x)); if abs(v.x) < abs(u.x) { u = v } }
        return V3(u.x, q.y, -u.d)
    }
    /// Umkehrung von bend, gesucht in der Nähe von d
    func unbend(_ w: V3, near d0: Float) -> (x: Float, d: Float) {
        var d = d0, best = Float.greatestFiniteMagnitude
        for i in -40...40 { let q = d0 + Float(i) * 3, c = at(q), l = simd_length_squared(V2(w.x - c.x, w.z - c.y)); if l < best { best = l; d = q } }
        for _ in 0..<6 { let c = at(d), v = V2(w.x - c.x, w.z - c.y), f = simd_dot(v, V2(sin(c.z), -cos(c.z))), x = simd_dot(v, V2(cos(c.z), sin(c.z))); d += f / max(0.3, 1 - c.w * x) }
        let c = at(d); return (simd_dot(V2(w.x - c.x, w.z - c.y), V2(cos(c.z), sin(c.z))), d)
    }
}
