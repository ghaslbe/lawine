import simd
import Foundation

enum Headgear { case beanie, helmet }
enum Emblem: Int { case peaks, bolt, star, fir }
struct Outfit {
    let emblem: Emblem
    var name: String; var coat: V3; var accent: V3; var pants: V3; var hat: V3; var board: V3; var lens: V3
    var skin: V3; var hair: V3; var puffer: Bool; var head: Headgear; var longHair = false, beard = false, scarf = false
}
let outfits = [
    Outfit(emblem: .peaks, name: "DU", coat: V3(0.95, 0.26, 0.03), accent: V3(0.93, 0.93, 0.90), pants: V3(0.035, 0.05, 0.11), hat: V3(0.02, 0.38, 0.44), board: V3(0.05, 0.62, 0.70),
           lens: V3(1.0, 0.45, 0.08), skin: V3(0.78, 0.50, 0.36), hair: V3(0.16, 0.08, 0.04), puffer: true, head: .beanie, scarf: true),
    Outfit(emblem: .bolt, name: "FLINT", coat: V3(0.05, 0.17, 0.62), accent: V3(0.95, 0.70, 0.04), pants: V3(0.24, 0.22, 0.19), hat: V3(0.045, 0.05, 0.065), board: V3(0.92, 0.62, 0.03),
           lens: V3(0.15, 0.55, 1.0), skin: V3(0.36, 0.20, 0.12), hair: V3(0.02, 0.02, 0.02), puffer: false, head: .helmet),
    Outfit(emblem: .star, name: "RONJA", coat: V3(0.36, 0.07, 0.50), accent: V3(0.16, 0.80, 0.52), pants: V3(0.62, 0.55, 0.43), hat: V3(0.16, 0.74, 0.48), board: V3(0.80, 0.06, 0.38),
           lens: V3(0.9, 0.2, 0.8), skin: V3(0.86, 0.60, 0.48), hair: V3(0.50, 0.14, 0.03), puffer: true, head: .beanie, longHair: true),
    Outfit(emblem: .fir, name: "BRUNO", coat: V3(0.06, 0.30, 0.11), accent: V3(0.85, 0.78, 0.62), pants: V3(0.30, 0.18, 0.08), hat: V3(0.68, 0.05, 0.05), board: V3(0.85, 0.85, 0.88),
           lens: V3(0.2, 0.9, 0.55), skin: V3(0.82, 0.54, 0.42), hair: V3(0.30, 0.15, 0.05), puffer: false, head: .beanie, beard: true),
]

/// Prozedural animierte Fahrerfigur
final class Figure {
    let o: Outfit
    private(set) var handPos = V3(), tailPos = V3()
    private var scarf: [V3] = [], scarfPrev: [V3] = []
    private var gw = [Float](repeating: 0, count: 11)      // weiche Übergänge zwischen Griffen
    /// Griffpunkt der vorderen/hinteren Hand am Board, Neigung (x: Nase hoch, z: Zehenkante hoch)
    private static let holds: [(front: V3?, back: V3?, tx: Float, tz: Float)] = [
        (nil, nil, 0, 0),
        (nil, V3(0.15, 0.02, 0.05), 0.05, -0.15), (V3(-0.15, 0.02, -0.08), nil, 0.12, 0.30),
        (V3(0.05, 0.08, -0.72), nil, 0.38, 0), (nil, V3(0.05, 0.08, 0.72), -0.38, 0),
        (V3(0.15, 0.02, -0.06), nil, 0.20, -0.28), (nil, V3(-0.15, 0.02, 0.06), -0.22, 0.24),
        (nil, V3(0.10, 0.08, -0.68), 0.46, -0.10), (V3(0.10, 0.08, 0.68), nil, -0.46, -0.10),
        (V3(-0.15, 0.02, -0.10), V3(0.15, 0.02, 0.10), 0, 0), (V3(-0.07, 0.08, -0.73), V3(0.08, 0.08, -0.71), 0.58, 0)]
    private var crouch: Float = 0.3, lean: Float = 0
    init(_ o: Outfit) { self.o = o }

    private func ik(_ a: V3, _ b: V3, _ l1: Float, _ l2: Float, _ pole: V3) -> V3 {
        let v = b - a, len = max(simd_length(v), 0.01), n = v / len, L = min(len, (l1 + l2) * 0.999)
        let x = (L * L + l1 * l1 - l2 * l2) / (2 * L), h = sqrt(max(0, l1 * l1 - x * x))
        return a + n * (x * len / L) + safeNorm(pole - n * simd_dot(pole, n), UP) * h
    }

    private var armW: [Float] = [0, 0, 0], armS: [Float] = [0, 0, 0]      // Luft, Stange, Sturz
    private var lookQ: Quat?, settle: Float = 1, turned: Float = 0, trick = 0, spinEnd: Float?
    func build(_ r: Rider, pos: V3, q real: Quat, time: Float, dt: Float, detail: Float, into L: inout DrawList) {
        // Trick merken, bis er ganz ausgeblendet ist; sonst blitzt am Ende eine fremde Haltung auf
        if r.uber > 0 { trick = r.uber }
        let e = r.uberBlend, k = trick, t = r.uberT
        // Nach Landung oder Stange dreht sich die Figur weich in Fahrtrichtung, statt herumzuschnappen
        settle = r.mode == .air || r.mode == .crash ? 0 : settle + dt
        if let l = lookQ, turned != r.warp.turn { lookQ = simd_normalize(Quat(angle: turned - r.warp.turn, axis: UP) * l) }
        turned = r.warp.turn
        let quick: Float = r.mode == .air || r.mode == .crash ? 90 : lerp(13, 90, smooth(0.1, 0.7, settle))
        let q = simd_slerp(lookQ ?? real, real, damp(quick, dt)); lookQ = q
        for i in 1...10 { gw[i] += ((r.mode == .air && r.uber == 0 && r.grab == i ? 1 : 0) - gw[i]) * damp(13, dt) }
        let gsum = gw.reduce(0, +), gb = min(1, gsum) * (1 - e)
        var want: Float = 0.28 + 0.4 * r.tuck * (r.mode == .ground ? 1 : 0) + 0.6 * r.charge
        if r.mode == .air { want = 0.45 + 0.35 * gb + (abs(r.flipRate) > 1.5 ? 0.35 : 0) }
        if r.mode == .rail { want = 0.5 + 0.3 * r.charge }
        want -= 0.2 * e
        crouch += (clamp(want, 0, 1) - crouch) * damp(12, dt)
        let ltarget: Float = r.mode == .ground ? r.steerS * 0.62 * smooth(4, 24, r.speed) * (r.switchStance ? -1 : 1) : 0
        lean += (ltarget - lean) * damp(9, dt)
        let roll = Quat(angle: -lean, axis: V3(0, 0, 1))
        let com = UP * 0.85 * r.airBlend
        let root = pos + com - q.act(com)
        func W(_ p: V3) -> V3 { root + q.act(roll.act(p)) }
        let rq = q * roll
        let c = crouch, bob = sin(time * 17) * 0.012 * smooth(8, 35, r.speed) * max(0, 1 - armS[0] - armS[1] - armS[2])
        let lift = 0.32 * gb

        // Board (löst sich bei Über-Tricks)
        var bp = V3(0, 0.06 + lift, 0), bq = Quat(ix: 0, iy: 0, iz: 0, r: 1)
        if gb > 0.01 {      // Board kippt je Griff, beim Halten immer stärker
            var tx: Float = 0, tz: Float = 0
            for i in 1...10 { let w = gw[i] * (0.55 + 0.45 * smooth(0.2, 1.0, r.grabTimes[i])); tx += Self.holds[i].tx * w; tz += Self.holds[i].tz * w }
            bq = Quat(angle: tx * (1 - e), axis: V3(1, 0, 0)) * Quat(angle: tz * (1 - e), axis: V3(0, 0, 1))
        }
        let gq = bq
        if e > 0.01 {
            var tp = V3(), tq = Quat(ix: 0, iy: 0, iz: 0, r: 1), whirl: Float = 0
            /// Kreiseln: beim Zurückholen läuft das Board bis zur nächsten vollen Runde aus
            func round(_ a: Float) -> Float {
                guard r.uberReleasing || r.uber == 0 else { spinEnd = nil; return a }
                let z = spinEnd ?? 2 * .pi * (a / (2 * .pi)).rounded(); spinEnd = z; return z + (a - z) * e
            }
            switch k {
            case 1: tp = V3(0.05, 2.05, 0); whirl = round(t * 17)
            case 2: tp = V3(-0.45, 1.15, 0.1); tq = Quat(angle: 1.35, axis: V3(0, 0, 1))
            case 3: tp = V3(cos(t * 9) * 0.85, 0.95, sin(t * 9) * 0.85); whirl = round(-t * 9)
            default: tp = V3(0.05, 1.05, 0.5); tq = Quat(angle: 1.4, axis: V3(1, 0, 0)) * Quat(angle: 1.5, axis: V3(0, 0, 1))
            }
            bp = simd_mix(bp, tp, V3(repeating: e)); bq = simd_slerp(bq, tq, e) * Quat(angle: whirl, axis: UP)
        }
        func B(_ p: V3) -> V3 { bp + bq.act(p) }
        let F = Loft(root: root, rot: rq, detail: detail, emblem: o.emblem)
        // Umriss mit Taillierung, runden Enden und Aufbiegung
        func deck(_ z: Float, _ x: Float, _ y: Float) -> V3 {
            let az = abs(z), end = smooth(0.60, 0.80, az)
            let hw = (0.123 + 0.022 * smooth(0, 0.6, az)) * sqrt(max(0.0004, 1 - pow(max(0, az - 0.58) / 0.22, 2.4)))
            return B(V3(x * hw, y + 0.095 * end * end + 0.02 * end, z))
        }
        for top in [true, false] {
            F.surface(&L.fig, F.n(40), 6, closed: false, top ? .board : .base, top ? o.board : o.accent * 0.8, top ? o.accent : o.board) { t, u in deck((t * 2 - 1) * 0.799, u * 2 - 1, top ? 0.012 : -0.012) }
        }
        F.surface(&L.fig, F.n(80), 3, closed: false, .plastic, V3(0.45, 0.47, 0.5), V3()) { t, u in
            let k = t * 4; let y = u * 0.026 - 0.013      // Stahlkante einmal rundherum
            return k < 2 ? deck((k - 1) * 0.799, 1.004, y) : deck((3 - k) * 0.799, -1.004, y)
        }
        // Körper
        let hipY = 0.93 - 0.40 * c + bob + lift * 0.4
        var hip = V3(-0.10 * c - 0.02, hipY, 0.02), chest = hip + V3(0.08 + 0.30 * c, 0.47 - 0.13 * c, -0.06)
        let fb = V3(0, 0.06 + lift, 0); var foot = [fb + gq.act(V3(0.02, 0.07, -0.27)), fb + gq.act(V3(0.02, 0.07, 0.27))]
        let sway = r.steerS * 0.2
        var hand = [chest + V3(0.28, -0.12 + sway, -0.52), chest + V3(0.02, -0.02 - sway, 0.60)]
        // Arme gehen weich in jede Haltung über, sonst zucken sie bei jeder kleinen Welle
        for (i, m) in [Mode.air, .rail, .crash].enumerated() { let to: Float = r.mode == m ? 1 : 0; armW[i] += (to - armW[i]) * damp(11, dt); armS[i] += (armW[i] - armS[i]) * damp(18, dt) }
        hand[0] += V3(0, 0.16, 0) * armS[0]; hand[1] += V3(-0.1, 0.26, 0) * armS[0]
        hand[0] += V3(-0.1, 0.22, -0.08) * armS[1]; hand[1] += V3(0, 0.22, 0.08) * armS[1]
        if armS[2] > 0.001 { let a = r.crashT * 11; hand[0] += V3(0, sin(a) * 0.4, 0) * armS[2]; hand[1] += V3(0, cos(a) * 0.4, 0) * armS[2] }
        if gb > 0.01 {
            var acc = [V3(), V3()], grip: [Float] = [0, 0]
            for i in 1...10 where gw[i] > 0.001 {
                for (h, p) in [Self.holds[i].front, Self.holds[i].back].enumerated() {
                    if p != nil { grip[h] += gw[i] }
                    acc[h] += (p.map(B) ?? chest + V3(-0.25, 0.48, h == 0 ? -0.42 : 0.42)) * gw[i]
                }
            }
            let goal = acc.map { $0 / gsum }, torso = simd_length(chest - hip)
            // Oberkörper folgt der greifenden Hand, damit der Arm nicht länger wird
            for _ in 0..<4 { for h in 0..<2 where grip[h] > 0.01 {
                let sh = chest + V3(0, 0.055, h == 0 ? -0.165 : 0.165), v = goal[h] - sh, over = max(0, simd_length(v) - 0.55)
                let mv = safeNorm(v, -UP) * over * gb * min(1, grip[h])
                chest = hip + safeNorm(chest + mv - hip, UP) * torso
                hip += mv * 0.35; chest += mv * 0.35
            } }
            for h in 0..<2 { hand[h] = simd_mix(hand[h], goal[h], V3(repeating: gb)) }
        }
        if e > 0.01 {
            var h2 = hip, c2 = chest, f2 = foot, a2 = hand
            switch k {
            case 1: h2 = V3(0, 0.95, 0); c2 = V3(0.03, 1.45, 0); a2 = [B(V3(0, -0.03, -0.12)), B(V3(0, -0.03, 0.12))]; f2 = [V3(0.15, 0.22, -0.42), V3(-0.1, 0.25, 0.42)]
            case 2: h2 = V3(-0.05, 0.85, 0); c2 = V3(0.45, 0.92, 0); f2 = [V3(-0.85, 0.82, -0.16), V3(-0.85, 0.72, 0.16)]; a2 = [V3(1.02, 1.0, -0.25), B(V3(0, 0, 0.2))]
            case 3: h2 = V3(0, 0.85, 0); c2 = V3(0.02, 1.34, 0); f2 = [V3(0.28, 0.3, -0.14), V3(0.28, 0.3, 0.14)]; let v = V3(cos(t * 9), 0, sin(t * 9)); a2 = [bp - v * 0.12, c2 - v * 0.55 + UP * 0.3]
            default: let s = sin(t * 11); h2 = V3(0, 0.95, 0); c2 = V3(0.12, 1.43, 0); f2 = [V3(s * 0.45, 0.2 + max(0, -cos(t * 11)) * 0.3, -0.1), V3(-s * 0.45, 0.2 + max(0, cos(t * 11)) * 0.3, 0.1)]; a2 = [c2 + V3(-s * 0.4, -0.3, -0.3), B(V3(0, 0, 0))]
            }
            let m = V3(repeating: e)
            hip = simd_mix(hip, h2, m); chest = simd_mix(chest, c2, m)
            for i in 0..<2 { foot[i] = simd_mix(foot[i], f2[i], m); hand[i] = simd_mix(hand[i], a2[i], m) }
        }
        let spine = safeNorm(chest - hip, UP)
        handPos = W(hand[1]); tailPos = W(B(V3(0, 0.05, 0.75)))
        let black = V3(0.022, 0.023, 0.028), grey = V3(0.16, 0.17, 0.19)
        let id = Quat(ix: 0, iy: 0, iz: 0, r: 1)
        let uberFeet = e

        // Hüfte und Beine: weite Hose mit Seitenstreifen, Falten über dem Boot
        F.ball(&L.fig, hip + V3(0.015, -0.015, 0), V3(0.135, 0.135, 0.172), id, .plain, o.pants)
        for (i, s) in [Float(-1), 1].enumerated() {
            let hp = hip + V3(0.03, -0.02, s * 0.086)
            let ankle = foot[i] + gq.act(V3(-0.02, 0.10, 0)), knee = ik(hp, ankle, 0.43, 0.42, V3(1, 0.1, s * 0.45))
            let cuff = ankle + safeNorm(ankle - knee, -UP) * 0.03
            F.limb(&L.fig, hp, knee, cuff, hint: V3(0, 0, s), rings: 30, segs: 18, .pants, o.pants, o.accent, ao: { 0.62 + 0.38 * smooth(0, 0.35, $0) }) { t, a in
                var r = table([(0, 0.122), (0.25, 0.121), (0.5, 0.100), (0.72, 0.100), (0.93, 0.112), (1, 0.104)], t)
                r += 0.007 * sin(t * 74 + 2.2 * sin(a + Float(i))) * smooth(0.68, 0.9, t)              // Stauchfalten
                r += 0.006 * sin(t * 60 + 3 * cos(a)) * exp(-pow((t - 0.5) * 11, 2)) + 0.004 * sin(a * 3 + t * 9)
                return V2(r, r * 1.06)
            }
            // Boot: Schaft, Fuß, Sohle, Schnürung
            let f = foot[i], turn = gq * Quat(angle: (1 - uberFeet) * s * 0.16, axis: UP)
            func J(_ p: V3) -> V3 { f + turn.act(p) }
            F.limb(&L.fig, J(V3(-0.035, -0.03, 0)), J(V3(-0.03, 0.05, 0)), ankle + (knee - ankle) * 0.16, hint: V3(1, 0, 0), rings: 9, segs: 14, .plastic, black, grey) { t, _ in V2(0.074 - 0.006 * t, 0.062) }
            F.block(&L.fig, J(V3(0.035, -0.026, 0)), V3(0.135, 0.042, 0.056), turn, .plastic, black)
            F.ball(&L.fig, J(V3(0.115, -0.022, 0)), V3(0.066, 0.046, 0.058), turn, .plastic, o.accent * 0.55)
            F.block(&L.fig, J(V3(0.032, -0.064, 0)), V3(0.152, 0.014, 0.062), turn, .plastic, o.accent * 0.75)
            if detail > 0.6 { for k in 0..<4 { let y = Float(k) * 0.03
                F.block(&L.fig, J(V3(0.060 - y * 0.35, 0.012 + y, 0)), V3(0.010, 0.0045, 0.036), turn, .plain, o.accent) } }
            // Bindung bleibt am Board
            let bz = s * 0.27, bt = bq * Quat(angle: s * 0.16, axis: UP)
            func K(_ p: V3) -> V3 { B(Quat(angle: s * 0.16, axis: UP).act(p) + V3(0.02, 0, bz)) }
            F.block(&L.fig, K(V3(0.01, 0.024, 0)), V3(0.135, 0.012, 0.068), bt, .plastic, grey, o.accent)
            F.surface(&L.fig, F.n(8), F.n(10), closed: false, .plastic, o.board * 0.7, o.accent) { (t: Float, u: Float) -> V3 in      // Highback
                let a = (u - 0.5) * 2.3, w = 0.080 - 0.012 * t
                let hx: Float = -0.035 - cos(a) * w - 0.035 * t; let hy: Float = 0.03 + t * 0.20 * (1 - 0.12 * abs(a)); let hz: Float = sin(a) * w
                return K(V3(hx, hy, hz))
            }
            for (x, h, r) in [(Float(0.085), Float(0.078), Float(0.013)), (-0.005, 0.135, 0.017)] {
                F.tube(m: &L.fig, { t in let a = t * .pi; return K(V3(x - 0.02 * sin(a), 0.03 + sin(a) * h, cos(a) * 0.071)) }, hint: V3(1, 0, 0), rings: 12, segs: 6, .plastic, black, o.accent) { _, _ in V2(r, 0.006) }
                F.block(&L.fig, K(V3(x - 0.01, 0.03 + h * 0.62, s * 0.066)), V3(0.018, 0.012, 0.008), bt, .plastic, V3(0.55, 0.57, 0.6))
            }
        }

        // Jacke: durchgehend vom Saum bis zum Kragen
        let neck = chest + spine * 0.165, hem = hip + safeNorm(-spine * 0.55 - UP * 0.45, -UP) * 0.135
        let belly = hip + (chest - hip) * 0.42 + V3(-0.025, 0, 0), puff = o.puffer, wind = min(r.speed / 40, 1)
        let len = simd_length(chest - hip) + 0.30
        let trunk: [V3] = [hem, hip, belly, chest, neck]
        F.tube(m: &L.fig, { spline(trunk, $0) }, hint: V3(1, 0, 0), rings: 60, segs: 28, .torso, o.coat, o.accent, ao: { 0.7 + 0.3 * smooth(0, 0.2, $0) }) { t, a in
            let dx = table([(0, 0.200), (0.07, 0.196), (0.3, 0.176), (0.68, 0.168), (0.84, 0.140), (0.94, 0.085), (1, 0.066)], t)
            let dz = table([(0, 0.228), (0.07, 0.222), (0.3, 0.203), (0.66, 0.226), (0.80, 0.222), (0.93, 0.105), (1, 0.074)], t)
            var k: Float = 1
            if puff { k += 0.085 * (pow(abs(sin(.pi * t * len / 0.105)), 0.55) - 0.75) * (1 - smooth(0.86, 0.95, t)) }
            else { k += 0.020 * sin(t * 40 + 2.5 * sin(a * 2)) * exp(-pow((t - 0.36) * 4.5, 2)) + 0.012 * sin(a * 5 + t * 8) * (1 - t) }
            k += (0.045 * wind * sin(time * 23 + a * 2) + 0.03) * smooth(0.14, 0, t)                    // flatternder Saum
            return V2(dx, dz) * k
        }
        // Kragen und Kapuze
        F.surface(&L.fig, F.n(18), F.n(8), .plain, o.coat * 0.9, o.accent) { t, u in
            let a = t * 2 * .pi, b = u * 2 * .pi, q = Quat(from: UP, to: spine)
            return neck + spine * 0.012 + q.act(V3(cos(a) * (0.080 + 0.026 * cos(b)), 0.036 * sin(b) + 0.010 * cos(a), sin(a) * (0.088 + 0.026 * cos(b))))
        }
        let bodyLocal = Quat(from: UP, to: spine)
        F.surface(&L.fig, F.n(12), F.n(16), .plain, o.coat * 0.86, o.accent) { t, u in
            let a = t * .pi, b = u * 2 * .pi, p = V3(sin(a) * cos(b) * 0.070, -cos(a) * 0.105, sin(a) * sin(b) * 0.128)
            return neck + bodyLocal.act(V3(-0.118, -0.045, 0) + Quat(angle: 0.35, axis: V3(0, 0, 1)).act(p) * (1 + 0.05 * sin(b * 4)))
        }

        // Arme und Handschuhe
        for (i, s) in [Float(-1), 1].enumerated() {
            let sh = chest + spine * 0.055 + V3(-0.005, 0, s * 0.165)
            let elbow = ik(sh, hand[i], 0.31, 0.27, V3(-0.6, -0.7, s * 0.4))
            let fd = safeNorm(hand[i] - elbow, V3(0, 0, s)), wrist = hand[i] - fd * 0.045
            let hint = safeNorm(elbow - (sh + hand[i]) * 0.5, V3(-0.6, -0.7, 0)), al = simd_length(elbow - sh) + simd_length(wrist - elbow)
            F.limb(&L.fig, sh, elbow, wrist, hint: hint, rings: 34, segs: 16, .sleeve, o.coat, o.accent, ao: { 0.7 + 0.3 * smooth(0, 0.15, $0) }) { t, a in
                var r = table([(0, 0.086), (0.12, 0.098), (0.5, 0.080), (0.85, 0.070), (0.94, 0.060), (1, 0.052)], t)
                if puff { r *= 1 + 0.10 * (pow(abs(sin(.pi * t * al / 0.074)), 0.55) - 0.75) }
                else { r += 0.0055 * sin(t * 52 + 2.6 * cos(a)) * (0.35 + exp(-pow((t - 0.5) * 8, 2))) }
                return V2(r, r)
            }
            if detail > 0.45 {
                // Hand: Stulpe, Handfläche, vier Finger, Daumen
                let gc = i == 0 ? black : black, side = safeNorm(simd_cross(fd, V3(0.2, 1, 0)), V3(1, 0, 0)), pn = simd_cross(side, fd)
                let gripping = (gb > 0.5 && (1...10).contains { gw[$0] > 0.4 && (i == 0 ? Self.holds[$0].front : Self.holds[$0].back) != nil }) || (uberFeet > 0.5 && (k == 1 || i == 1)); let curl: Float = gripping ? 1.25 : 0.32
                F.tube(m: &L.fig, { hand[i] + fd * (-0.075 + 0.075 * $0) }, hint: side, rings: 4, segs: 12, .plastic, o.accent * 0.7, gc) { t, _ in V2(0.057 - 0.012 * t, 0.050 - 0.014 * t) }
                let pq = Quat(simd_float3x3(columns: (side, pn, simd_cross(side, pn))))
                F.block(&L.fig, hand[i] + fd * 0.025, V3(0.046, 0.024, 0.048), pq, .plain, gc)
                func finger(_ b: V3, _ d0: V3, _ l: Float, _ r: Float, _ c: Float) {
                    let d1 = safeNorm(d0 * cos(c) - pn * sin(c), d0), d2 = safeNorm(d0 * cos(c * 1.9) - pn * sin(c * 1.9), d0)
                    let m1 = b + d1 * l * 0.5, tip = m1 + d2 * l * 0.5
                    F.limb(&L.fig, b, m1, tip, hint: pn, rings: 6, segs: 7, .plain, gc, o.accent) { t, _ in let q = r * sqrt(max(0.03, 1 - pow(max(0, t - 0.8) / 0.2, 2))); return V2(q, q) }
                }
                for q in 0..<4 { let x = (Float(q) - 1.5) * 0.0225; finger(hand[i] + fd * 0.060 + side * x, safeNorm(fd + side * x * 3.2, fd), q == 0 || q == 3 ? 0.062 : 0.074, 0.0125, curl) }
                finger(hand[i] + fd * 0.010 + side * (s * -0.040), safeNorm(fd * 0.7 + side * (s * -0.8), fd), 0.066, 0.0145, curl * 0.5)
            } else { F.ball(&L.fig, hand[i] + fd * 0.03, V3(0.05, 0.05, 0.06), id, .plain, black) }
        }

        // Kopf blickt in Fahrtrichtung
        let head = chest + spine * 0.305 + V3(0.028, 0.02, -0.02)
        let look: Float = r.switchStance ? .pi - 0.5 : 0.5
        // Kopf bleibt aufgerichtet, auch wenn der Oberkörper tief geht
        let hq = Quat(angle: -look, axis: UP) * Quat(angle: 0.20, axis: V3(1, 0, 0))
        func H(_ p: V3) -> V3 { head + hq.act(p) }
        F.tube(m: &L.fig, { neck + (head + V3(0, -0.05, 0) - neck) * $0 }, hint: V3(1, 0, 0), rings: 3, segs: 12, .knit, o.accent * 0.8, o.hat) { _, _ in V2(0.062, 0.062) }
        // Gesicht: Blickrichtung ist lokal -z
        F.surface(&L.fig, F.n(20), F.n(20), .face, o.skin, o.hair) { t, u in
            let y = -0.135 + 0.27 * t, a = u * 2 * .pi, front = max(0, -cos(a))
            var w = table([(0, 0.012), (0.06, 0.046), (0.25, 0.078), (0.5, 0.093), (0.75, 0.094), (0.93, 0.055), (1, 0.008)], t)
            var dz = w * 1.13 + 0.010 * front * smooth(0.02, 0.10, t) * (1 - smooth(0.2, 0.4, t))          // Kinn
            dz += front * front * front * front * 0.010 * exp(-pow((t - 0.31) * 16, 2))                       // Lippen
            w *= 1 + 0.03 * exp(-pow((t - 0.42) * 8, 2)) * abs(sin(a))                                         // Wangen
            return H(V3(sin(a) * w, y, cos(a) * dz + 0.004))
        }
        F.ball(&L.fig, H(V3(0, -0.028, -0.110)), V3(0.015, 0.024, 0.021), hq, .skin, o.skin * 0.97, segs: 10)
        // Geschwungene Mundlinie folgt der Wölbung der Wangen.
        let lip = o.skin * V3(0.42, 0.21, 0.23)
        F.tube(m: &L.fig, { t in
            let x = t * 2 - 1
            return H(V3(x * 0.029, -0.064 + 0.008 * x * x, -0.103 + 0.005 * x * x))
        }, hint: hq.act(UP), rings: 10, segs: 6, .skin, lip, lip) { _, _ in V2(0.0026, 0.003) }
        for s in [Float(-1), 1] { F.ball(&L.fig, H(V3(s * 0.093, -0.02, 0.012)), V3(0.012, 0.030, 0.020), hq, .skin, o.skin * 0.92, segs: 8) }
        if o.beard {
            F.surface(&L.fig, F.n(9), F.n(20), closed: false, .hair, o.hair, o.hair) { t, u in
                let a = (u - 0.5) * 3.7, y = -0.150 + 0.115 * t - 0.012 * cos(a * 2) * t, w: Float = 0.052 + 0.050 * sqrt(t)
                return H(V3(sin(a) * w * 0.98, y, -cos(a) * w * 1.22 - 0.004 + 0.004 * sin(a * 14)))
            }
        } else {
            F.surface(&L.fig, F.n(8), F.n(12), closed: false, .hair, o.hair, o.hair) { t, u in    // Haaransatz im Nacken
                let a = (u - 0.5) * 3.3; return H(V3(sin(a) * 0.101, -0.085 + 0.10 * t, cos(a) * 0.112 + 0.002))
            }
        }
        // Brille: Rahmen, gewölbtes Glas, Band
        let gy: Float = 0.012
        func band(_ y0: Float, _ y1: Float, _ span: Float, _ rx: Float, _ rz: Float, _ mat: Cloth, _ c: V3, _ bulge: Float = 0) {
            F.surface(&L.fig, F.n(8), F.n(22), closed: false, mat, c, o.accent) { t, u in
                let a: Float = (u - 0.5) * span
                let taper: Float = bulge > 0 ? 0.55 : 0
                let q: Float = 1 - pow(abs(u * 2 - 1), 5) * taper
                let nose: Float = (bulge > 0 && t < 0.5) ? 0.0096 * exp(-pow(a * 7, 2)) : 0
                let m: Float = (y0 + y1) / 2 + nose
                let b = 1 + bulge * sin(t * .pi)
                let yy: Float = m + (t - 0.5) * (y1 - y0) * q
                return H(V3(sin(a) * rx * b, yy, -cos(a) * rz * b))
            }
        }
        band(gy - 0.041, gy + 0.039, 2.35, 0.108, 0.124, .plastic, black, 0.06)
        band(gy - 0.032, gy + 0.030, 2.12, 0.111, 0.130, .lens, o.lens, 0.06)
        // Mütze oder Helm
        let hatTop: Float = 0.175
        if o.head == .beanie {
            band(gy - 0.012, gy + 0.018, 2 * .pi, 0.121, 0.138, .plastic, o.accent * 0.5)
            F.surface(&L.fig, F.n(20), F.n(28), .knit, o.hat, o.accent) { t, u in
                let a = u * 2 * .pi, y = lerp(0.050, hatTop, t), back = max(0, cos(a))
                var w = 0.118 * sqrt(max(0.002, 1 - pow(t, 2.6)))
                w += t < 0.30 ? 0.010 * sqrt(max(0, 1 - pow((t - 0.15) / 0.15, 4))) : 0                        // umgeschlagener Rand
                w *= 1 + 0.012 * sin(a * 14) * detail
                return H(V3(sin(a) * w, y - back * 0.022 * (1 - t) + 0.010 * t * sin(a * 2), cos(a) * w * 1.13 + 0.014 * t))
            }
            F.ball(&L.fig, H(V3(0, hatTop + 0.028, 0.018)), V3(repeating: 0.046), hq, .hair, o.accent, o.accent, segs: 18, bump: 0.10)
        } else {
            F.surface(&L.fig, F.n(18), F.n(26), .plastic, o.hat, o.accent) { t, u in
                let a = u * 2 * .pi, front = max(0, -cos(a)), side = 1 - abs(cos(a))
                let y0: Float = 0.052 * front - 0.055 * (1 - front) - 0.02 * side, w = 0.128 * sqrt(max(0.001, 1 - pow(t, 2.4)))
                return H(V3(sin(a) * w, lerp(y0, 0.176, t), cos(a) * w * 1.15 + 0.004))
            }
            band(gy - 0.012, gy + 0.018, 2 * .pi, 0.129, 0.149, .plastic, o.accent)
            for x in [Float(-0.045), 0, 0.045] { F.block(&L.fig, H(V3(x, 0.157 - abs(x) * 0.35, -0.025)), V3(0.009, 0.007, 0.045), hq, .plastic, V3(0.005, 0.005, 0.006)) }
            F.tube(m: &L.fig, { t in let a = (t - 0.5) * .pi; return H(V3(sin(a) * 0.102, -0.045 - cos(a) * 0.095, -0.028)) }, hint: V3(0, 0, 1), rings: 12, segs: 5, .plastic, black, black) { _, _ in V2(0.008, 0.003) }
        }

        // Zweifarbige Schnallen am Brillenband.
        if detail > 0.45 {
            let width: Float = o.head == .helmet ? 0.13 : 0.122
            for side in [Float(-1), 1] {
                let buckle = H(V3(side * width, gy, 0.012))
                F.block(&L.fig, buckle, V3(0.006, 0.021, 0.024), hq, .plastic, black)
                F.block(&L.fig, buckle + hq.act(V3(side * 0.006, 0, 0)),
                        V3(0.002, 0.013, 0.014), hq, .plastic, o.accent)
            }
        }

        // Schal bzw. Zopf (Verlet)
        guard o.scarf || o.longHair else { return }
        let seg: Float = o.scarf ? 0.13 : 0.075, count = 7
        let anchor = o.scarf ? W(neck + V3(-0.085, 0.03, 0.05)) : W(H(V3(0, -0.055, 0.115)))
        if o.scarf {
            F.surface(&L.fig, F.n(22), F.n(9), .knit, o.hat, o.accent) { t, u in
                let a = t * 2 * .pi, b = u * 2 * .pi
                return neck + bodyLocal.act(V3(cos(a) * (0.098 + 0.024 * cos(b)), 0.045 + 0.038 * sin(b) + 0.012 * sin(a * 2), sin(a) * (0.104 + 0.024 * cos(b))))
            }
        }
        if scarf.isEmpty || simd_length(scarf[0] - anchor) > 6 { scarf = (0..<count).map { anchor + V3(0, 0, Float($0) * seg) }; scarfPrev = scarf }
        let h = min(dt, 0.033)
        // im mitbewegten System des Fahrers simulieren; Fahrtwind drückt nach hinten
        let shift = anchor - scarf[0]
        for i in scarf.indices { scarf[i] += shift; scarfPrev[i] += shift }
        let blow = V3(r.vel.x, r.vel.y * 0.5, r.vel.z) * -0.42
        for i in 1..<count {
            let fi = Float(i), fl = V3(sin(time * 12 - fi * 1.1), cos(time * 9 - fi * 0.9) * 0.9 - 0.5, 0) * r.speed * 0.6
            let v = (scarf[i] - scarfPrev[i]) * 0.90
            scarfPrev[i] = scarf[i]; scarf[i] += v + (V3(0, -8, 0) + blow + fl) * h * h
        }
        for _ in 0..<3 { for i in 1..<count { scarf[i] = scarf[i - 1] + safeNorm(scarf[i] - scarf[i - 1], V3(0, 0, 1)) * seg } }
        let pts = scarf, wF = Loft(root: V3(), rot: id, detail: detail)
        func along(_ t: Float) -> V3 { spline(pts, t) }
        if o.scarf {
            wF.tube(m: &L.fig, along, hint: UP, rings: 30, segs: 8, .knit, o.hat, o.accent) { t, _ in V2(0.055 * (1 - 0.15 * t), 0.011) }
        } else {
            wF.tube(m: &L.fig, along, hint: UP, rings: 34, segs: 10, .hair, o.hair, o.accent) { t, a in
                let r = (0.030 + 0.007 * abs(sin(t * 21)) + 0.003 * cos(a * 3)) * (1 - 0.55 * smooth(0.55, 1, t)) * (t > 0.86 && t < 0.90 ? 0.6 : 1); return V2(r, r) }
        }
    }
}
