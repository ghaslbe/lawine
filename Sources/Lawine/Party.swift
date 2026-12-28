import simd
import Foundation

/// Feuerwerksbatterie am Pistenrand, zündet beim Vorbeifahren
struct Battery { var d: Float, side: Float, p: V3 }
struct Rocket { var p: V3, v: V3, fuse: Float, kind: Int, a: V3, b: V3, power: Float }
struct Star { var p: V3, v: V3, life: Float, max: Float, c: V3, size: Float, drag: Float, grav: Float, crackle: Bool }
struct Party {
    var rng = RNG(99), shots: [Int: Int] = [:], next: [Int: Float] = [:], rockets: [Rocket] = [], stars: [Star] = []
    var glow = V3(), cheered = Set<Int>(), shaken = Set<Int>(), t: Float = 0
}

extension Game {
    static let tones: [V3] = [V3(1, 0.07, 0.02), V3(0.02, 0.32, 1), V3(1, 0.03, 0.36), V3(0.05, 0.9, 0.12), V3(1, 0.45, 0.02), V3(0.42, 0.06, 1), V3(0.05, 0.85, 0.9)]

    func celebrate(_ dt: Float) {
        guard phase != .paused, dt > 0 else { return }
        party.t += dt; party.glow *= exp(-dt * 4.5)
        let d = player.d, racing = phase == .race || phase == .finished
        // Fünf Raketen je Batterie, über die Anfahrt verteilt
        for (i, b) in world.batteries.enumerated() where racing && d > b.d - 150 && d < b.d {
            let want = min(5, 1 + Int((d - b.d + 150) / 28)), n = party.shots[i, default: 0]
            if n < want && party.t > party.next[i, default: 0] { party.shots[i] = max(n + 1, want - 2); party.next[i] = party.t + party.rng.range(0.10, 0.22); launch(b) }
        }
        for i in party.rockets.indices {
            party.rockets[i].fuse -= dt; party.rockets[i].v.y -= 9 * dt; party.rockets[i].p += party.rockets[i].v * dt
            let r = party.rockets[i]
            for _ in 0..<2 { emit(r.p - r.v * (party.rng.next() * dt), party.rng.dir() * 0.8 - r.v * 0.04, party.rng.range(0.25, 0.6), party.rng.range(0.08, 0.16), V4(1, 0.55, 0.15, -0.8), 2) }
        }
        for r in party.rockets where r.fuse <= 0 { explode(r) }
        party.rockets.removeAll { $0.fuse <= 0 }
        var pops: [Star] = []
        for i in party.stars.indices {
            var s = party.stars[i]; s.life -= dt; s.v.y -= s.grav * dt; s.v *= exp(-s.drag * dt); s.p += s.v * dt; party.stars[i] = s
            if s.crackle && s.life <= 0 { for _ in 0..<3 { let l = party.rng.range(0.1, 0.28); pops.append(Star(p: s.p, v: party.rng.dir() * 5, life: l, max: l, c: V3(1, 0.9, 0.7), size: 0.16, drag: 2, grav: 2, crackle: false)) } }
        }
        party.stars.removeAll { $0.life <= 0 }
        if party.stars.count < 2600 { party.stars += pops }
        // Publikum: Jubel beim Vorbeifahren, Blitzlichter
        for (i, g) in world.groups.enumerated() where phase == .race && !party.cheered.contains(i) && d > g - 32 && d < g + 6 { party.cheered.insert(i); notify(.fans(player.mode == .air ? 1 : 0.7)) }
        if !world.fans.isEmpty { for _ in 0..<3 where party.rng.next() < dt * 9 {
            let p = world.fans[Int(party.rng.next() * (Float(world.fans.count) - 0.01))]; let l = -p.z - d
            if l > 3 && l < 85 { emit(p + UP * 1.65, V3(), 0.09, 0.55, V4(1, 1, 1, -1), 0) }
        } }
        // Schnee rieselt von Bäumen, an denen man knapp vorbeifährt
        if player.speed > 9 && player.mode != .crash { for (i, t) in course.treesNear(player.pos, 3.4) where !party.shaken.contains(i) {
            party.shaken.insert(i); let th = course.track.theme, pet = th == .blossom, ash = th == .lava, c = pet ? V4(1.1, 0.6, 0.75, 0.8) : ash ? V4(0.25, 0.22, 0.22, 0.5) : V4(1, 1, 1, 0.45)
            for _ in 0..<46 { let y = party.rng.range(0.25, 0.95), a = party.rng.range(0, 6.28), r = t.h * 0.2 * (1.1 - y); emit(t.pos + V3(cos(a) * r, t.h * y, sin(a) * r), V3(cos(a), party.rng.range(-0.5, 0.4), sin(a)) * 0.9, party.rng.range(0.8, 2.0), pet ? 0.06 : party.rng.range(0.1, 0.42), c, pet ? 1.2 : 2.6) }
        } }
    }
    private func launch(_ b: Battery) {
        let o = b.p + V3(party.rng.range(-0.7, 0.7), 0.9, party.rng.range(-0.5, 0.5)), fuse = party.rng.range(0.6, 0.95), up = party.rng.range(18, 25)
        let th = course.track.theme, kinds = th == .candy ? [0, 1, 5, 5, 4] : th == .blossom ? [0, 6, 6, 2, 1] : [0, 1, 2, 3, 4, 0]
        let k = kinds[Int(party.rng.next() * (Float(kinds.count) - 0.01))], i = Int(party.rng.next() * 6.99), j = (i + 1 + Int(party.rng.next() * 4.99)) % 7
        party.rockets.append(Rocket(p: o, v: V3(b.side * party.rng.range(0, 5) + party.rng.range(-2, 2), up, -party.rng.range(2, 9) - player.speed * 0.75 * smooth(110, 30, simd_length(o - player.pos))), fuse: fuse, kind: k, a: Self.tones[i], b: Self.tones[j], power: party.rng.range(0.85, 1.25)))
        notify(.rocket(simd_length(o - player.pos)))
        for _ in 0..<16 { emit(o, party.rng.dir() * 1.5 + UP * party.rng.range(1, 5), party.rng.range(0.4, 1.1), party.rng.range(0.25, 0.6), V4(0.8, 0.8, 0.85, 0.22), 0.5) }
    }
    private func star(_ p: V3, _ v: V3, _ l: Float, _ c: V3, _ s: Float = 0.46, drag: Float = 1.7, grav: Float = 3.5, crackle: Bool = false) {
        guard party.stars.count < 2600 else { return }
        let q = l * party.rng.range(0.8, 1.15); party.stars.append(Star(p: p, v: v, life: q, max: q, c: c, size: s, drag: drag, grav: grav, crackle: crackle))
    }
    private func explode(_ r: Rocket) {
        let S = 31 * r.power, base = r.v * 0.25
        func ball(_ n: Int, _ f: (Int, V3) -> Void) { for i in 0..<n { let y = 1 - 2 * (Float(i) + 0.5) / Float(n), a = Float(i) * 2.39996, q = sqrt(max(0, 1 - y * y)); f(i, V3(cos(a) * q, y, sin(a) * q)) } }
        switch r.kind {
        case 1: ball(120) { i, n in star(r.p, base + n * S, 1.5, r.a) }; ball(60) { i, n in star(r.p, base + n * S * 0.5, 1.3, r.b) }          // zweifarbig
        case 2: ball(110) { i, n in star(r.p, base + n * S * 0.72, 2.7, V3(1, 0.58, 0.16), 0.30, drag: 1.15, grav: 5.5) }                        // Goldweide
        case 3: for i in 0..<70 { let a = Float(i) / 70 * 2 * .pi, n = V3(cos(a), 0.35 * sin(a), sin(a) * 0.9); star(r.p, base + n * S * 1.1, 1.5, r.a) }; ball(70) { i, n in star(r.p, base + n * S * 0.55, 1.4, r.b) }      // Ring
        case 4: ball(130) { i, n in star(r.p, base + n * S * self.party.rng.range(0.6, 1), 1.2, r.a, 0.30, crackle: i % 2 == 0) }                    // Knistern
        case 5: for i in 0..<100 { let t = Float(i) / 100 * 2 * .pi, x = 16 * pow(sin(t), 3), a = 13 * cos(t), b = 5 * cos(2 * t) + 2 * cos(3 * t) + cos(4 * t); star(r.p, base + V3(x, a - b, 0) / 16 * S, 1.7, V3(1, 0.10, 0.36), 0.42, grav: 2) }      // Herz
        case 6: for i in 0..<120 { let a = Float(i) / 120 * 2 * .pi, q = 0.55 + 0.45 * abs(cos(a * 2.5)); star(r.p, base + V3(cos(a) * q, sin(a) * q, 0) * S, 1.8, i % 3 == 0 ? V3(1, 0.85, 0.9) : V3(1, 0.32, 0.55), 0.40, grav: 2) }      // Blüte
        default: ball(150) { i, n in star(r.p, base + n * S, 1.6, r.a) }
        }
        let l = simd_length(r.p - player.pos)
        party.glow += simd_mix(r.a, r.b, V3(repeating: 0.3)) * 0.8 * smooth(120, 25, l)
        for _ in 0..<12 { emit(r.p + party.rng.dir() * 2.5, party.rng.dir() * 1.2 + base * 0.3, party.rng.range(1.4, 2.6), party.rng.range(1.6, 3.2), V4(0.8, 0.8, 0.85, 0.12), -0.2) }
        notify(.boom(l, r.kind == 4))
    }
    func drawParty(_ f: inout Frame) {
        f.glow = party.glow
        for s in party.stars {
            let u = s.life / s.max, k = min(1, u * 2.2), tw: Float = u < 0.4 ? 0.65 + 0.35 * sin(party.t * 40 + s.p.x * 9) : 1, c = simd_mix(s.c, V3(1, 0.95, 0.85), V3(repeating: smooth(0.88, 1, u) * 0.6))
            f.parts.append(Part(ps: V4(s.p, s.size * (1.2 + 0.8 * u)), c: V4(c * 0.42, -k * tw)))
            let v = s.v * 0.13, w = safeNorm(simd_cross(v, s.p - cam.eye), UP) * s.size * 0.55, e = s.p - v, col = V4(c, -2 - 0.95 * k), no = V4(c, -2.001)
            let q = [Part(ps: V4(s.p - w, -1), c: col), Part(ps: V4(s.p + w, 1), c: col), Part(ps: V4(e - w * 0.3, -1), c: no), Part(ps: V4(e + w * 0.3, 1), c: no)]
            f.trails += [q[0], q[1], q[2], q[1], q[3], q[2]]
        }
        for r in party.rockets { f.parts.append(Part(ps: V4(r.p, 0.42), c: V4(1, 0.75, 0.35, -1))) }
    }
}

extension Course {
    func treesNear(_ p: V3, _ r: Float) -> [(Int, Tree)] {
        var lo = 0, hi = trees.count; let a = -p.z - r      // nach d sortiert
        while lo < hi { let m = (lo + hi) / 2; if -trees[m].pos.z < a { lo = m + 1 } else { hi = m } }
        var out: [(Int, Tree)] = []
        while lo < trees.count, -trees[lo].pos.z < a + 2 * r { let t = trees[lo]; if abs(t.pos.x - p.x) < r && p.y < t.pos.y + t.h { out.append((lo, t)) }; lo += 1 }
        return out
    }
}
