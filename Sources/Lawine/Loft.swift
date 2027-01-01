import simd
import Foundation

/// Vertex der Figuren: Position+u, Normale+v, Farbe+Stoffcode, Zweitfarbe+Umgebungsverdeckung
struct FV { var p: V4; var n: V4; var c: V4; var c2: V4 }
struct FigMesh { var v: [FV] = []; var i: [UInt32] = [] }

/// Stoffcodes für den Figuren-Shader
enum Cloth: Float { case plain = 1, torso = 5, sleeve = 6, pants = 7, knit = 8, skin = 9, plastic = 10, lens = 11, board = 12, hair = 13, base = 14, face = 15 }

/// Baut glatte Flächen aus Ringen und hängt sie an das Figuren-Netz an.
struct Loft {
    var root: V3, rot: Quat, detail: Float
    var emblem: Emblem = .peaks
    func n(_ k: Int) -> Int { max(4, Int(Float(k) * detail)) }

    func surface(_ m: inout FigMesh, _ nr: Int, _ ns: Int, closed: Bool = true, _ mat: Cloth, _ c: V3, _ c2: V3,
                 v0: Float = 0, v1: Float = 1, ao: (Float) -> Float = { _ in 1 }, _ P: (Float, Float) -> V3) {
        // Untere vier Bits für Cloth, darüber das Motiv für figF.
        let material = mat.rawValue + Float(emblem.rawValue * 16)
        let base = UInt32(m.v.count), w = ns + 1
        var g = [V3](repeating: V3(), count: (nr + 1) * w)
        for j in 0...nr { for i in 0...ns { g[j * w + i] = P(Float(j) / Float(nr), Float(i) / Float(ns)) } }
        func nor(_ j: Int, _ i: Int) -> V3 {
            let a = max(j - 1, 0), b = min(j + 1, nr)
            let l = closed ? (i + ns - 1) % ns : max(i - 1, 0), r = closed ? (i + 1) % ns : min(i + 1, ns)
            let x = simd_cross(g[j * w + r] - g[j * w + l], g[b * w + i] - g[a * w + i]), len = simd_length(x)
            return len > 1e-11 ? x / len : V3()
        }
        // Außenseite einmal je Fläche bestimmen
        let mid = nr / 2; var cen = V3(); for i in 0..<ns { cen += g[mid * w + i] / Float(ns) }
        var s: Float = 0; for i in 0..<ns { s += simd_dot(nor(mid, i), g[mid * w + i] - cen) }
        let sg: Float = (closed ? s : simd_dot(nor(mid, ns / 2), g[mid * w + ns / 2] - cen)) < 0 ? -1 : 1
        for j in 0...nr { let t = Float(j) / Float(nr), o = ao(t); for i in 0...ns {
            let p = root + rot.act(g[j * w + i]), n = rot.act(nor(j, i) * sg)
            m.v.append(FV(p: V4(p, Float(i) / Float(ns)), n: V4(n, lerp(v0, v1, t)), c: V4(c, material), c2: V4(c2, o)))
        } }
        for j in 0..<nr { for i in 0..<ns {
            let a = base + UInt32(j * w + i), b = a + UInt32(w); m.i += [a, a + 1, b, a + 1, b + 1, b]
        } }
    }

    /// Weicher Schlauch entlang a-b-c mit abgerundetem Gelenk; r(t, Winkel) = Halbachsen
    func limb(_ m: inout FigMesh, _ a: V3, _ b: V3, _ c: V3, hint: V3, rings: Int, segs: Int, _ mat: Cloth, _ col: V3, _ col2: V3,
              ao: (Float) -> Float = { _ in 1 }, _ r: (Float, Float) -> V2) {
        tube(m: &m, { t in
            let k: Float = 0.17
            if t < 0.5 - k { return a + (b - a) * (t * 2) }
            if t > 0.5 + k { return b + (c - b) * (t * 2 - 1) }
            let p = a + (b - a) * (1 - 2 * k), q = b + (c - b) * (2 * k), u = (t - 0.5 + k) / (2 * k)
            return p * ((1 - u) * (1 - u)) + b * (2 * u * (1 - u)) + q * (u * u)
        }, hint: hint, rings: rings, segs: segs, mat, col, col2, ao: ao, r)
    }
    func tube(m: inout FigMesh, _ path: (Float) -> V3, hint: V3, rings: Int, segs: Int, _ mat: Cloth, _ col: V3, _ col2: V3,
              ao: (Float) -> Float = { _ in 1 }, _ r: (Float, Float) -> V2) {
        let nr = n(rings), ns = n(segs)
        var C: [V3] = [], X: [V3] = [], Z: [V3] = [], x = hint
        for j in 0...nr {
            let t = Float(j) / Float(nr), e: Float = 0.02
            let T = safeNorm(path(min(1, t + e)) - path(max(0, t - e)), UP)
            x = safeNorm(x - T * simd_dot(x, T), V3(1, 0, 0)); C.append(path(t)); X.append(x); Z.append(simd_cross(T, x))
        }
        surface(&m, nr, ns, mat, col, col2, ao: ao) { t, u in
            let j = Int(t * Float(nr) + 0.5), a = u * 2 * .pi, q = r(t, a)
            return C[j] + X[j] * cos(a) * q.x + Z[j] * sin(a) * q.y
        }
    }
    func ball(_ m: inout FigMesh, _ c: V3, _ r: V3, _ q: Quat = Quat(ix: 0, iy: 0, iz: 0, r: 1), _ mat: Cloth, _ col: V3, _ col2: V3 = V3(), segs: Int = 14, bump: Float = 0) {
        surface(&m, n(segs * 2 / 3), n(segs), mat, col, col2) { t, u in
            let a = t * .pi, b = u * 2 * .pi, k = bump > 0 ? 1 + bump * sin(a * 9) * sin(b * 8) : 1
            return c + q.act(V3(sin(a) * cos(b), -cos(a), sin(a) * sin(b)) * r * k)
        }
    }
    /// Kasten mit weichen Kanten
    func block(_ m: inout FigMesh, _ c: V3, _ r: V3, _ q: Quat, _ mat: Cloth, _ col: V3, _ col2: V3 = V3()) {
        surface(&m, n(8), n(16), mat, col, col2) { t, u in
            let a = t * .pi, b = u * 2 * .pi
            func s(_ x: Float) -> Float { x < 0 ? -pow(-x, 0.45) : pow(x, 0.45) }
            return c + q.act(V3(s(sin(a)) * s(cos(b)), -s(cos(a)), s(sin(a)) * s(sin(b))) * r)
        }
    }
}
/// Stückweise lineare Tabelle mit weichen Übergängen
func table(_ v: [(Float, Float)], _ t: Float) -> Float {
    for i in 1..<v.count where t <= v[i].0 { return lerp(v[i - 1].1, v[i].1, smooth(v[i - 1].0, v[i].0, t)) }
    return v.last!.1
}
/// Catmull-Rom-Kurve durch alle Punkte, t = 0...1
func spline(_ p: [V3], _ t: Float) -> V3 {
    let m = p.count - 1
    let k = min(max(t, 0) * Float(m), Float(m) - 0.001)
    let i = Int(k), u = k - Float(i)
    let a = p[max(i - 1, 0)], b = p[i], c = p[i + 1], d = p[min(i + 2, m)]
    var q3: V3 = b * 3; q3 -= a; q3 -= c * 3; q3 += d
    var q2: V3 = a * 2; q2 -= b * 5; q2 += c * 4; q2 -= d
    var r: V3 = b * 2; r += (c - a) * u; r += q2 * (u * u); r += q3 * (u * u * u)
    return r * 0.5
}
