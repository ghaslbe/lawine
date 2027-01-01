import simd
import Foundation

/// Gebäude je Strecke: Hochhäuser, Feuertempel, Iglus, Forschungsstation, Wehrturm, Kapelle, Viadukt
extension World {
    static let snow = V3(0.92, 0.95, 1), one = Quat(ix: 0, iy: 0, iz: 0, r: 1)
    /// Baukasten an einem Platz: lokales z zeigt zur Piste, y = 0 ist der Boden
    struct Kit {
        let w: World, p: V3, q: Quat
        func at(_ o: V3) -> V3 { p + q.act(o) }
        func box(_ o: V3, _ s: V3, _ c: V3, _ m: Float = 1, _ r: Quat = World.one) { w.statics.add(.box, trs(at(o), q * r, s), c, m) }
        func put(_ k: Prim, _ o: V3, _ s: V3, _ c: V3, _ m: Float = 1, _ r: Quat = World.one) { w.statics.add(k, trs(at(o), q * r, s), c, m) }
        func bar(_ a: V3, _ b: V3, _ r: Float, _ c: V3, _ m: Float = 1, caps: Bool = false) { w.statics.limb(at(a), at(b), r, c, m, caps: caps) }

        /// Halbkreis aus Keilsteinen mit größerem Schlussstein.
        func arch(_ center: V3, radius: Float, width: Float, stone: V3) {
            let step = Float.pi / 11
            for i in 0..<11 {
                let a = (Float(i) + 0.5) * step
                let size = V3(radius * step * 0.98, width * (i == 5 ? 1.4 : 1), 0.34)
                box(center + V3(cos(a), sin(a), 0) * radius, size,
                    stone * (i == 5 ? 1.25 : (i.isMultiple(of: 2) ? 1 : 0.9)), 1,
                    Quat(angle: a - .pi / 2, axis: V3(0, 0, 1)))
            }
        }

        func portal(z: Float, stone: V3) {
            let wood = V3(0.26, 0.12, 0.055), iron = V3(0.09, 0.08, 0.07)
            bar(V3(0, 1.7, z - 0.25), V3(0, 1.7, z), 0.74, wood)
            box(V3(0, 0.7, z - 0.14), V3(1.48, 2, 0.28), wood)
            arch(V3(0, 1.7, z), radius: 0.86, width: 0.32, stone: stone)
            box(V3(0, 1.1, z + 0.02), V3(0.045, 2.6, 0.06), iron)
            for side in [Float(-1), 1] {
                box(V3(side * 0.86, 0.7, z), V3(0.32, 2, 0.32), stone)
                for y in [Float(0.45), 1.55] {
                    box(V3(side * 0.48, y, z + 0.04), V3(0.54, 0.1, 0.08), iron)
                }
                put(.sphere, V3(side * 0.14, 1, z + 0.08), V3(repeating: 0.075), V3(0.85, 0.52, 0.12))
            }
        }
    }
    func buildings() {
        var g = RNG(course.track.seed &* 71 &+ 5)
        for s in course.sites {
            if s.kind == .hut { hut(s.d, s.side, s.t, g.next() < 0.5 ? V3(9, 6.2, 7) : V3(8, 3.9, 6)); continue }
            let k = Kit(w: self, p: at(s.d, s.side, s.t), q: Quat(angle: (s.side > 0 ? -.pi / 2 : .pi / 2) + g.range(-0.25, 0.25), axis: UP))
            switch s.kind {
            case .tower: tower(k, &g)
            case .temple: temple(k, &g)
            case .igloo: igloo(k)
            case .station: station(k, &g)
            case .keep: keep(k, &g)
            case .chapel: chapel(k)
            case .hut: break
            default: landmark(s, k)
            }
        }
        for v in course.viaducts { viaduct(v) }
    }

    /// Hochhaus mit erleuchteten Fenstern, Neonkanten und Leuchtreklame
    private func tower(_ k: Kit, _ g: inout RNG) {
        let w = g.range(7, 11), dp = g.range(7, 10), floors = Int(g.range(5, 17)), fh: Float = 3.1, h = Float(floors) * fh
        let neon = [V3(0.08, 0.85, 1.6), V3(1.7, 0.42, 0.04), V3(1.5, 0.12, 0.95), V3(0.35, 1.3, 0.3)][Int(g.next() * 3.99)]
        let wall = [V3(0.10, 0.12, 0.17), V3(0.20, 0.17, 0.19), V3(0.13, 0.17, 0.19), V3(0.26, 0.24, 0.24)][Int(g.next() * 3.99)]
        k.box(V3(0, h / 2 - 5, 0), V3(w, h + 10, dp), wall)
        let cols = Int(w / 1.7), side = Int(dp / 1.7)
        for f in 0..<floors {
            let y = Float(f) * fh + 1.7
            k.box(V3(0, y - 1.5, 0), V3(w + 0.24, 0.22, dp + 0.24), wall * 1.7)
            func pane(_ o: V3, _ s: V3) {
                let x = g.next(); let on = x < 0.62
                k.box(o, s, on ? (x < 0.45 ? V3(1.0, 0.68, 0.32) : V3(0.45, 0.75, 1.0)) * g.range(0.45, 0.95) : V3(0.03, 0.05, 0.09), on ? 3 : 4)
            }
            for c in 0..<cols { pane(V3((Float(c) + 0.5) / Float(cols) * w - w / 2, y, dp / 2 + 0.03), V3(w / Float(cols) - 0.45, 1.75, 0.08)) }
            for sd in [Float(-1), 1] { for c in 0..<side { pane(V3(sd * (w / 2 + 0.03), y, (Float(c) + 0.5) / Float(side) * dp - dp / 2), V3(0.08, 1.75, dp / Float(side) - 0.5)) } }
        }
        for sd in [Float(-1), 1] { k.box(V3(sd * (w / 2 + 0.08), h / 2, dp / 2 + 0.08), V3(0.18, h, 0.18), neon, 3); k.box(V3(sd * w * 0.5, h + 0.55, 0), V3(0.3, 1.1, dp + 0.3), wall * 1.5) }
        k.box(V3(0, h + 0.55, dp / 2), V3(w + 0.3, 1.1, 0.3), wall * 1.5); k.box(V3(0, h + 1.05, dp / 2 + 0.18), V3(w + 0.3, 0.14, 0.1), neon, 3)
        k.box(V3(0, h + 0.25, 0), V3(w - 0.2, 0.5, dp - 0.2), Self.snow, 6)
        // Wechselnde Seiten lassen die Reklame an der Front frei.
        for f in stride(from: 1, to: floors, by: 3) {
            let y = Float(f) * fh + 0.4
            let side: Float = (f + floors).isMultiple(of: 2) ? 1 : -1
            let x = side * (w / 2 + 1.2)
            k.box(V3(x - side * 0.6, y, 0), V3(1.55, 0.24, 4.4), wall * 1.6)
            k.box(V3(x - side * 0.6, y + 0.18, 0), V3(1.46, 0.14, 4.32), Self.snow, 6)
            k.box(V3(x, y + 0.68, 0), V3(0.12, 0.9, 4.3), V3(0.06, 0.14, 0.22), 4)
            k.box(V3(x, y + 1.16, 0), V3(0.18, 0.1, 4.4), neon, 3)
            for z in [Float(-2.1), 2.1] {
                k.box(V3(x - side * 0.6, y + 0.7, z), V3(1.3, 0.95, 0.12), wall * 1.4)
            }
        }
        // Dach: Klimakästen, Wassertank, Antenne
        k.box(V3(-w * 0.2, h + 1.2, -dp * 0.15), V3(2.2, 1.6, 1.8), V3(0.4, 0.41, 0.43), 2)
        k.put(.cyl, V3(w * 0.22, h + 1.5, -dp * 0.2), V3(1.2, 2.2, 1.2), V3(0.33, 0.20, 0.12)); k.put(.cone, V3(w * 0.22, h + 3.7, -dp * 0.2), V3(1.35, 0.9, 1.35), Self.snow, 6)
        k.bar(V3(0, h, 0), V3(0, h + 7, 0), 0.09, V3(0.5, 0.5, 0.52)); k.put(.sphere, V3(0, h + 7, 0), V3(repeating: 0.24), V3(2.2, 0.1, 0.05), 3)
        if floors > 7 && g.next() < 0.7 {      // Reklame mit wechselnden Balken
            let y = h * g.range(0.5, 0.75), bh: Float = 5.5
            k.box(V3(0, y, dp / 2 + 0.55), V3(w * 0.72, bh, 0.4), V3(0.02, 0.025, 0.05))
            for i in 0..<9 { let u = Float(i) / 8 - 0.5, l = 0.7 + 2.0 * abs(sin(Float(i) * 1.3 + h)); k.box(V3(u * w * 0.6, y - 1.7 + l / 2, dp / 2 + 0.8), V3(w * 0.05, l, 0.06), simd_mix(neon, V3(1.5, 0.9, 0.1), V3(repeating: Float(i) / 8)), 3) }
            k.box(V3(0, y + 1.9, dp / 2 + 0.8), V3(w * 0.6, 0.5, 0.06), neon, 3)
            for sd in [Float(-1), 1] { k.box(V3(sd * w * 0.36, y, dp / 2 + 0.78), V3(0.12, bh, 0.1), neon, 3) }
        }
        k.box(V3(0, 1.3, dp / 2 + 0.6), V3(3.2, 0.2, 1.4), wall * 1.6, 2); k.box(V3(0, 0.6, dp / 2 + 0.1), V3(2.0, 1.3, 0.12), V3(1.1, 0.85, 0.5), 3)
        lamps.append(k.at(V3(0, 2.5, dp / 2 + 2)))
    }

    /// Stufentempel aus Basalt mit Lavarinnen und Feuerschalen
    private func temple(_ k: Kit, _ g: inout RNG) {
        let rock = V3(0.105, 0.09, 0.088), hot = V3(2.6, 0.75, 0.08), steps = 4 + Int(g.next() * 1.99)
        for i in 0..<steps {
            let w = 15 - Float(i) * 2.7, y = Float(i) * 2.6, hh: Float = i == 0 ? 9 : 2.6
            k.box(V3(0, y + 2.6 - hh / 2, 0), V3(w, hh, w), rock * g.range(0.85, 1.25), 1)
            k.box(V3(0, y + 2.62, 0), V3(w + 0.5, 0.36, w + 0.5), rock * 1.9)
            for sd in [Float(-1), 1] { for z in [Float(-0.32), 0, 0.32] { k.box(V3(sd * (w / 2 + 0.02), y + 1.3, z * w), V3(0.08, 1.3, 0.5), hot, 7) } ; k.box(V3(sd * w * 0.33, y + 1.3, w / 2 + 0.02), V3(w * 0.12, 1.3, 0.08), hot, 7) }
        }
        let top = Float(steps) * 2.6
        for i in 0..<Int(top / 0.42) { let y = Float(i) * 0.42; k.box(V3(0, y - 0.3, 8.6 - y * 0.52), V3(2.7, 1.0, 0.9), rock * 1.5) }
        for sd in [Float(-1), 1] { k.box(V3(sd * 1.6, top * 0.5, 8.5 - top * 0.27), V3(0.4, 0.5, top * 1.14), hot, 7, Quat(angle: atan2(1, 0.52), axis: V3(1, 0, 0))) }
        for x in [Float(-1.9), 1.9] { for z in [Float(-1.9), 1.9] { k.box(V3(x, top + 1.6, z), V3(0.8, 3.2, 0.8), rock * 1.6) } }
        k.box(V3(0, top + 3.5, 0), V3(5.8, 0.7, 5.8), rock * 1.3, 2); k.put(.cone, V3(0, top + 3.8, 0), V3(3.6, 2.6, 3.6), rock * 1.1, 2, Quat(angle: .pi / 4, axis: UP))
        // Goldene Kapitelle und ein glühender Fries unter dem Tempeldach.
        let gold = V3(0.86, 0.43, 0.085)
        for side in [Float(-1), 1] {
            for z in [Float(-1.9), 1.9] {
                k.box(V3(side * 1.9, top + 2.9, z), V3(1.18, 0.38, 1.18), gold)
                k.box(V3(side * 1.9, top + 0.38, z), V3(1.12, 0.42, 1.12), rock * 2)
            }
            k.box(V3(side * 2.92, top + 3.5, 0), V3(0.08, 0.16, 5.8), hot, 7)
            k.box(V3(0, top + 3.5, side * 2.92), V3(5.8, 0.16, 0.08), hot, 7)
        }
        for i in -2...2 {
            k.box(V3(Float(i) * 1.12, top + 3.5, 3), V3(0.58, 0.58, 0.18), gold, 1,
                  Quat(angle: .pi / 4, axis: V3(0, 0, 1)))
        }
        k.put(.sphere, V3(0, top + 1.5, 0), V3(repeating: 1.15), hot, 7)
        for sd in [Float(-1), 1] {
            let o = V3(sd * 4.6, 0, 9.6)
            k.box(o + UP * 0.6, V3(1.3, 4, 1.3), rock * 1.5); k.put(.cone, o + UP * 3.9, V3(1.35, 1.4, 1.35), rock * 1.8, 1, Quat(angle: .pi, axis: V3(1, 0, 0)))
            k.put(.sphere, o + UP * 3.9, V3(1.1, 0.35, 1.1), hot, 7); fires.append(k.at(o + UP * 4.0)); lamps.append(k.at(o + UP * 4.6))
        }
    }

    private func igloo(_ k: Kit) {
        let R: Float = 2.9, ice = V3(0.80, 0.90, 1.0)
        k.put(.sphere, V3(0, -0.3, 0), V3(R, R * 0.95, R), ice, 6)
        for j in 0..<6 {      // Blockfugen
            let t = Float(j) / 6 * 1.35, y = R * 0.95 * sin(t) - 0.3, rr = R * cos(t) + 0.015, n = max(5, Int(rr * 5))
            for i in 0..<n { let a = (Float(i) + Float(j % 2) * 0.5) / Float(n) * 2 * .pi; k.box(V3(cos(a) * rr, y + 0.22, sin(a) * rr), V3(0.05, 0.42, 0.05), V3(0.35, 0.6, 0.85)); let b = a + .pi / Float(n)
                k.box(V3(cos(b) * rr, y, sin(b) * rr), V3(0.05, 0.05, rr * 2 * .pi / Float(n)), V3(0.35, 0.6, 0.85), 1, Quat(angle: -b, axis: UP)) }
        }
        k.bar(V3(0, 0.25, 1.8), V3(0, 0.25, 4.2), 1.15, ice, 6); k.bar(V3(0, 0.2, 4.15), V3(0, 0.2, 4.25), 0.85, V3(1.3, 0.75, 0.3), 3)
        k.arch(V3(0, 0.25, 4.25), radius: 1, width: 0.36, stone: ice)
        for i in -2...2 {
            let x = Float(i) * 0.29
            let length = 0.17 + Float((i + 2) % 3) * 0.12
            k.put(.cone, V3(x, 0.25 + sqrt(0.88 * 0.88 - x * x), 4.38),
                  V3(0.085, length, 0.085), ice, 4, Quat(angle: .pi, axis: V3(1, 0, 0)))
        }
        let bronze = V3(0.27, 0.15, 0.08)
        k.put(.cone, V3(2.6, 2.43, 3.2), V3(0.4, 0.28, 0.4), bronze)
        k.box(V3(2.6, 1.96, 3.2), V3(0.46, 0.1, 0.46), bronze)
        k.bar(V3(2.6, -0.5, 3.2), V3(2.6, 2.4, 3.2), 0.05, V3(0.35, 0.22, 0.12)); k.box(V3(2.6, 2.2, 3.2), V3(0.35, 0.45, 0.35), V3(1.2, 0.75, 0.3), 3); lamps.append(k.at(V3(1.5, 2.3, 4.5)))
        for (i, x) in [Float(-2.4), -2.9].enumerated() { k.box(V3(x, 0.7, 3.4), V3(0.28, 1.7, 0.04), World.coats[i * 2 + 1], 1, Quat(angle: 0.12, axis: V3(0, 0, 1))) }
    }

    /// Forschungsstation: Kuppel auf Stelzen, Fensterband, Schüssel, Blinklicht
    private func station(_ k: Kit, _ g: inout RNG) {
        let red = V3(0.75, 0.10, 0.05), grey = V3(0.62, 0.64, 0.68)
        for i in 0..<6 { let a = Float(i) / 6 * 2 * .pi; k.bar(V3(cos(a) * 3.6, -4, sin(a) * 3.6), V3(cos(a) * 2.9, 2.4, sin(a) * 2.9), 0.2, grey) }
        k.bar(V3(0, 2.2, 0), V3(0, 3.9, 0), 4.6, red); k.bar(V3(0, 3.2, 0), V3(0, 3.35, 0), 4.7, V3(0.95, 0.95, 0.97))
        for i in 0..<16 { let a = Float(i) / 16 * 2 * .pi; k.box(V3(cos(a) * 4.58, 3.0, sin(a) * 4.58), V3(0.1, 0.75, 1.2), g.next() < 0.8 ? V3(1.0, 0.75, 0.4) : V3(0.05, 0.1, 0.15), 3, Quat(angle: -a, axis: UP)) }
        k.put(.sphere, V3(0, 3.8, 0), V3(4.5, 2.6, 4.5), V3(0.75, 0.80, 0.88), 2)
        for i in 0..<8 { let a = Float(i) / 8 * .pi; var prev = V3(cos(a) * 4.55, 3.8, sin(a) * 4.55); for j in 1...8 { let t = Float(j) / 8 * .pi, p = V3(cos(a) * 4.55 * cos(t), 3.8 + 2.65 * sin(t), sin(a) * 4.55 * cos(t)); k.bar(prev, p, 0.05, grey * 0.7); prev = p } }
        // Außentreppe mit gelbem Handlauf bis zur Luftschleuse.
        let yellow = V3(1, 0.62, 0.035)
        k.box(V3(0, 2.95, 4.64), V3(1.52, 1.65, 0.26), yellow)
        k.box(V3(0, 3.12, 4.79), V3(1.12, 0.6, 0.06), V3(0.04, 0.11, 0.16), 4)
        for i in 0...8 {
            let step = V3(0, 2.1 - Float(i) * 0.27, 4.86 + Float(i) * 0.31)
            k.box(step, V3(1.72, 0.29, 0.34), grey * 0.65)
            if i.isMultiple(of: 4) {
                for side in [Float(-1), 1] {
                    let foot = step + V3(side * 0.81, 0, 0)
                    k.bar(foot, foot + UP, 0.055, yellow)
                }
            }
        }
        for side in [Float(-1), 1] {
            let start = V3(side * 0.81, 3.1, 4.86)
            k.bar(start, start + V3(0, -2.16, 2.48), 0.075, yellow)
            k.bar(start - UP, start + V3(0, -3.16, 2.48), 0.12, grey)
        }
        k.bar(V3(6.2, -3, -1), V3(6.2, 5.2, -1), 0.16, grey); k.put(.sphere, V3(6.2, 5.6, -0.7), V3(1.7, 1.7, 0.4), V3(0.88, 0.9, 0.93), 1, Quat(angle: -0.6, axis: V3(1, 0, 0)))
        k.bar(V3(0, 6, 0), V3(0, 10.5, 0), 0.07, grey); k.put(.sphere, V3(0, 10.5, 0), V3(repeating: 0.22), V3(2.2, 0.1, 0.05), 3); lamps.append(k.at(V3(0, 4.5, 6)))
    }

    /// Runder Wehrturm mit Zinnen, Spitzdach und Banner
    private func keep(_ k: Kit, _ g: inout RNG) {
        let h = g.range(10, 15), R: Float = 3, st = V3(0.33, 0.315, 0.30), roof = [V3(0.32, 0.07, 0.06), V3(0.07, 0.16, 0.30), V3(0.10, 0.22, 0.14)][Int(g.next() * 2.99)]
        k.bar(V3(0, -7, 0), V3(0, h, 0), R, st * 0.8)
        var y: Float = -0.8, row = 0
        while y < h - 0.4 { for i in 0..<18 { let a = (Float(i) + Float(row % 2) * 0.5) / 18 * 2 * .pi; k.box(V3(cos(a) * R, y, sin(a) * R), V3(g.range(0.12, 0.3), 0.62, 0.98), st * g.range(0.75, 1.3), 1, Quat(angle: -a, axis: UP)) }; y += 0.7; row += 1 }
        k.bar(V3(0, h - 0.1, 0), V3(0, h + 0.5, 0), R + 0.55, st * 1.1); k.bar(V3(0, h + 0.5, 0), V3(0, h + 0.62, 0), R + 0.4, Self.snow, 6)
        for i in 0..<12 { let a = Float(i) / 12 * 2 * .pi; k.box(V3(cos(a) * (R + 0.35), h + 1.0, sin(a) * (R + 0.35)), V3(0.4, 1.1, 0.95), st, 2, Quat(angle: -a, axis: UP)) }
        k.bar(V3(0, h + 0.5, 0), V3(0, h + 2.4, 0), R - 0.7, st * 0.8); k.put(.cone, V3(0, h + 2.3, 0), V3(R + 0.3, 4.6, R + 0.3), roof, 2)
        k.bar(V3(0, h + 6.6, 0), V3(0, h + 9, 0), 0.05, V3(0.3, 0.3, 0.32)); for i in 0..<4 { k.box(V3(0.35 + Float(i) * 0.5, h + 8.4, 0.12 * sin(Float(i) * 1.4)), V3(0.52, 0.9 - Float(i) * 0.16, 0.03), roof * 2.4) }
        for (a, yy) in [(Float(1.57), Float(3.2)), (1.1, 7), (2.1, 7), (1.57, h - 1.6), (0.2, 5), (2.95, 5)] { let r = Quat(angle: .pi / 2 - a, axis: UP); k.box(V3(cos(a) * (R + 0.14), yy, sin(a) * (R + 0.14)), V3(0.55, 1.2, 0.2), V3(1.0, 0.66, 0.28), 3, r); k.box(V3(cos(a) * (R + 0.2), yy - 0.75, sin(a) * (R + 0.2)), V3(0.95, 0.16, 0.4), Self.snow, 6, r) }
        k.portal(z: R + 0.2, stone: st * 1.55)
        for i in 0..<12 {
            let a = Float(i) * .pi / 6
            let radial = V3(cos(a), 0, sin(a))
            let rot = Quat(angle: -a, axis: UP)
            k.box(radial * 3.35 + UP * (h + 1.6), V3(0.54, 0.15, 1.04), Self.snow, 6, rot)
            k.box(radial * 3.14 + UP * (h - 0.45), V3(0.68, 0.85, 0.48), st * 1.2, 1, rot)
        }
        lamps.append(k.at(V3(0, 3, R + 1.5)))
    }

    private func chapel(_ k: Kit) {
        let wall = V3(0.80, 0.77, 0.70), roof = V3(0.16, 0.10, 0.08), a: Float = 0.92
        k.box(V3(0, 0, -1), V3(5, 7.6, 7), wall); k.box(V3(0, -1.4, -1), V3(5.3, 4, 7.3), V3(0.33, 0.32, 0.31))
        for i in 0..<8 { let f = Float(i) / 8; k.box(V3(0, 3.8 + f * 3.3 + 0.2, -1), V3(5 * (1 - f), 0.44, 6.96), wall) }
        for sd in [Float(-1), 1] { let r = Quat(angle: -sd * a, axis: V3(0, 0, 1)), c = V3(sd * 1.45, 5.5, -1); k.box(c, V3(4.7, 0.18, 7.9), roof, 1, r); k.box(c + r.act(UP) * 0.24, V3(4.6, 0.32, 7.7), Self.snow, 6, r)
            for z in [Float(-3), -1, 1] { k.box(V3(sd * 2.53, 1.9, z), V3(0.06, 1.9, 0.75), V3(1.0, 0.62, 0.28), 3); k.box(V3(sd * 2.58, 1.9, z), V3(0.05, 1.9, 0.07), roof); k.box(V3(sd * 2.6, 0.85, z), V3(0.3, 0.12, 1.0), Self.snow, 6) } }
        k.box(V3(0, 3.6, 3.4), V3(2.7, 15, 2.7), wall * 0.96); k.box(V3(0, 8.6, 3.4), V3(3.0, 0.25, 3.0), roof)
        for (x, z) in [(Float(0), Float(1.36)), (1.36, 0), (-1.36, 0)] { k.box(V3(x, 9.8, 3.4 + z), V3(x == 0 ? 1.1 : 0.06, 1.5, x == 0 ? 0.06 : 1.1), V3(0.05, 0.05, 0.07)) }
        k.put(.sphere, V3(0, 9.7, 4.78), V3(0.42, 0.5, 0.42), V3(0.75, 0.5, 0.12)); k.put(.cone, V3(0, 11.0, 3.4), V3(2.1, 6.2, 2.1), roof, 2)
        k.bar(V3(0, 17, 3.4), V3(0, 18.6, 3.4), 0.06, V3(0.9, 0.7, 0.2)); k.bar(V3(-0.45, 18.0, 3.4), V3(0.45, 18.0, 3.4), 0.06, V3(0.9, 0.7, 0.2))
        k.portal(z: 4.84, stone: wall * 0.64)
        // Drei Zifferblätter mit Messingrand, Zeiger auf zehn nach zehn.
        let brass = V3(0.88, 0.56, 0.13)
        for side in [Float(-1), 0, 1] {
            let normal = V3(side, 0, 1 - abs(side))
            let right = V3(normal.z, 0, -normal.x)
            let center = V3(0, 6.7, 3.4) + normal * 1.36
            k.bar(center - normal * 0.04, center + normal * 0.1, 1.08, roof)
            k.bar(center, center + normal * 0.14, 0.96, brass)
            let face = center + normal * 0.18
            k.bar(center, face, 0.86, V3(1, 0.84, 0.52), 3)
            for i in 0..<12 {
                let a = Float(i) * .pi / 6
                let dir = right * sin(a) + UP * cos(a)
                k.bar(face + dir * 0.67, face + dir * 0.81, 0.045, roof)
            }
            let pivot = face + normal * 0.045
            k.bar(pivot, pivot - right * 0.36 + UP * 0.29, 0.065, roof)
            k.bar(pivot, pivot + right * 0.53 + UP * 0.31, 0.05, roof)
        }
        lamps.append(k.at(V3(0, 3, 6)))
    }

    /// Steinviadukt quer über die Piste, oben steht ein Zug
    private func viaduct(_ v: Viaduct) {
        let st = V3(0.36, 0.33, 0.30), z = -v.d, no = World.one
        func b(_ x: Float, _ y: Float, _ dz: Float, _ s: V3, _ c: V3, _ m: Float = 1, _ r: Quat = World.one) { statics.add(.box, trs(V3(x, y, z + dz), r, s), c, m) }
        let mid = (v.x0 + v.x1) / 2, len = v.x1 - v.x0
        b(mid, v.y, 0, V3(len, 1.6, 4.4), st); b(mid, v.y + 0.85, 0, V3(len, 0.2, 4.9), st * 1.4, 2)
        for s in [Float(-1), 1] { b(mid, v.y + 1.4, s * 2.3, V3(len, 0.9, 0.35), st * 1.1); b(mid, v.y + 1.9, s * 2.3, V3(len, 0.16, 0.5), Self.snow, 6); b(mid, v.y + 1.05, s * 0.75, V3(len, 0.14, 0.1), V3(0.45, 0.42, 0.4)) }
        for (i, p) in v.piers.enumerated() {
            let h = v.y - p.y + 6
            b(p.x, p.y - 6 + h / 2, 0, V3(2.4, h, 3.6), st * 0.95); var y = p.y; while y < v.y - 1 { b(p.x, y, 0, V3(2.56, 0.12, 3.76), st * 0.6); y += 1.3 }
            b(p.x, v.y - 1.4, 0, V3(3.6, 0.6, 4.3), st * 1.3)
            // Laternen markieren die Pfeiler über der verschneiten Brüstung.
            for side in [Float(-1), 1] {
                let dz = side * 2.3
                b(p.x, v.y + 2.35, dz, V3(0.25, 1, 0.25), st * 0.5)
                b(p.x, v.y + 3.1, dz, V3(0.52, 0.65, 0.52), V3(1.3, 0.72, 0.22), 3)
                b(p.x, v.y + 3.5, dz, V3(0.8, 0.16, 0.8), st * 0.5)
                b(p.x, v.y + 3.63, dz, V3(0.74, 0.14, 0.74), Self.snow, 6)
            }
            if i + 1 < v.piers.count {      // Bogen zum nächsten Pfeiler
                let q = v.piers[i + 1], w = q.x - p.x, rise = min(w * 0.42, 9), n = 18; guard w < 90 else { continue }
                for j in 0..<n { let t = (Float(j) + 0.5) / Float(n) * 2 - 1, x = p.x + (t + 1) / 2 * w, low = v.y - 0.8 - rise * (1 - sqrt(max(0, 1 - t * t))); if v.y - low > 0.1 { b(x, (v.y + low) / 2, 0, V3(w / Float(n) + 0.05, v.y - low, 3.4), st * (j % 2 == 0 ? 0.9 : 1.05)) } }
                // Geschwungener Steinrand entlang des elliptischen Bogens.
                func edge(_ j: Int) -> V3 {
                    let a = Float(j) * .pi / Float(n)
                    return V3(p.x + w * 0.5 * (1 - cos(a)), v.y - 0.8 - rise * (1 - sin(a)), 0)
                }
                for j in 0..<n {
                    let a = edge(j), d = edge(j + 1) - a, center = a + d * 0.5
                    let rot = Quat(angle: atan2(d.y, d.x), axis: V3(0, 0, 1))
                    b(center.x, center.y, 0, V3(simd_length(d) + 0.03, 0.64, 3.85),
                      st * (j.isMultiple(of: 2) ? 1.35 : 1.55), 1, rot)
                }
            }
        }
        var x = mid - 34
        for c in 0..<5 {      // Zug
            let red = c == 0 ? V3(0.12, 0.12, 0.14) : V3(0.70, 0.07, 0.06)
            b(x + 6, v.y + 2.9, 0, V3(12, 2.5, 2.7), red); b(x + 6, v.y + 2.2, 0, V3(12.05, 0.3, 2.75), V3(0.9, 0.85, 0.7)); b(x + 6, v.y + 4.3, 0, V3(12.2, 0.4, 2.8), Self.snow, 6)
            for k in 0..<7 where c > 0 { for s in [Float(-1), 1] { b(x + 1.3 + Float(k) * 1.57, v.y + 3.25, s * 1.37, V3(1.05, 0.95, 0.06), V3(1.2, 0.85, 0.42), 3) } }
            for k in 0..<4 { for s in [Float(-1), 1] { statics.limb(V3(x + 1.6 + Float(k) * 2.9, v.y + 1.55, z + s * 1.2), V3(x + 1.6 + Float(k) * 2.9, v.y + 1.55, z + s * 1.35), 0.5, V3(0.06, 0.06, 0.07)) } }
            if c == 0 { statics.limb(V3(x + 2, v.y + 4.1, z), V3(x + 2, v.y + 5.8, z), 0.45, V3(0.07, 0.07, 0.08)); chimneys.append(V3(x + 2, v.y + 5.8, z)); statics.add(.sphere, trs(V3(x - 0.1, v.y + 2.9, z), no, V3(repeating: 0.4)), V3(2, 1.6, 0.9), 3) }
            let car = Kit(w: self, p: V3(x, v.y, z), q: no)
            let iron = V3(0.08, 0.09, 0.11)
            if c < 4 { car.box(V3(12.4, 1.96, 0), V3(1, 0.28, 0.48), iron) }
            for side in [Float(-1), 1] {
                if c == 0 {
                    car.box(V3(9.8, 3.58, side * 1.4), V3(3.2, 2.9, 0.2), red)
                    for x in [Float(9.1), 10.5] {
                        car.box(V3(x, 4.12, side * 1.52), V3(1.08, 1.15, 0.06), V3(1, 0.67, 0.3), 3)
                    }
                    car.bar(V3(1, 3.3, side * 1.42), V3(8.2, 3.3, side * 1.42), 0.09, V3(0.8, 0.48, 0.15))
                } else {
                    car.box(V3(11.45, 2.91, side * 1.38), V3(0.9, 2.25, 0.1), red * 0.55)
                    car.box(V3(11.45, 3.35, side * 1.45), V3(0.6, 0.75, 0.06), V3(1, 0.75, 0.4), 3)
                }
            }
            if c == 0 {
                car.box(V3(9.8, 4.58, 0), V3(3.16, 0.92, 2.78), iron)
                car.box(V3(9.8, 5.12, 0), V3(3.66, 0.22, 3.24), Self.snow, 6)
                car.bar(V3(2, 5.54, 0), V3(2, 5.84, 0), 0.62, iron)
                car.bar(V3(5, 4.3, 0), V3(5, 5.02, 0), 0.56, V3(0.75, 0.44, 0.13))
            }
            x += 12.8
        }
    }

    /// Wasserfläche, Wasserfall und Holzbrücke über die Schlucht
    func rivers() {
        let c = course, sweet = theme == .candy, wood = sweet ? V3(0.78, 0.50, 0.24) : theme == .blossom ? V3(0.62, 0.09, 0.05) : V3(0.30, 0.17, 0.085), st = sweet ? V3(0.92, 0.45, 0.60) : V3(0.33, 0.32, 0.31)
        for r in c.track.rivers {
            let cx = c.center(r.d), s = ti.count, lip = c.halfW(r.d) + Course.fallT
            func grid(_ rows: Int, _ cols: Int, _ v: (Int, Int) -> TV) {
                let o = UInt32(tv.count), w = UInt32(cols + 1)
                for j in 0...rows { for i in 0...cols { tv.append(v(i, j)) } }
                for j in 0..<UInt32(rows) { for i in 0..<UInt32(cols) { let p = o + j * w + i, q = p + w; ti += [p, p + 1, q, p + 1, q + 1, q] } }
            }
            grid(70, 8) { i, j in      // unterer Fluss, fließt vom Wasserfall weg
                let x = max(-c.path.lim(r.d, -1), min(c.path.lim(r.d, 1), cx + r.side * (lip - 0.5 - Float(j) * 2.2))), k = Float(i) / 4 - 1, d = c.riverD(r, x) + k * 8.2
                let y = min(c.waterY(r, cx), c.terrain(x, c.riverD(r, x)) + 1.4)
                return TV(p: V4(x, y, -d, r.side), n: V4(0, 1, 0, k), e: V4(0, 0, 0, 1))
            }
            let up = c.waterY(r, cx + r.side * (lip + 4)), low = c.waterY(r, cx)
            grid(22, 8) { i, j in      // oberer Zulauf
                let x = max(-c.path.lim(r.d, -1), min(c.path.lim(r.d, 1), cx + r.side * (lip + 0.8 + Float(j) * 2.2))), k = Float(i) / 4 - 1, d = c.riverD(r, x) + k * 6.4
                return TV(p: V4(x, up + 0.05, -d, r.side), n: V4(0, 1, 0, k), e: V4(0, 0, 0, 1))
            }
            grid(20, 12) { i, j in     // fallendes Wasser, wölbt sich vor
                let f = Float(j) / 20, k = Float(i) / 6 - 1, y = lerp(up + 0.05, low - 0.4, f * f * 0.4 + f * 0.6)
                let x = cx + r.side * (lip + 0.9 - 3.6 * sqrt(f) - 0.5 * noise(Float(i) * 0.8, f * 3))
                return TV(p: V4(x, y, -(c.riverD(r, x) + k * (6.0 + f)), r.side), n: V4(simd_normalize(V3(-r.side, 0.35, 0)), k), e: V4(0, 0, 0, 2))
            }
            chunks.append((r.d - 12, r.d + 12, s, ti.count - s))
            for _ in 0..<26 {          // Felsen im Wasser und am Fuß des Falls
                let near = g2(), x = cx + r.side * (near < 0.4 ? lip - 4 - g2() * 4 : lip - g2() * 80), d = c.riverD(r, x) + (g2() - 0.5) * 15, q = 0.5 + g2() * 1.3
                if abs(x - cx) < c.deckHalf(r.d) + 1 { continue }
                statics.add(.rock, trs(V3(x, low + 0.1, -d), Quat(angle: g2() * 6, axis: UP), V3(q, q * 0.8, q)), V3(0.19, 0.19, 0.20), 5)
            }
            for _ in 0..<(sweet || theme == .blossom ? 0 : 34) {          // Eisvorhang neben dem Fall
                let sd: Float = g2() < 0.5 ? -1 : 1, l = 2 + g2() * 6, x = cx + r.side * (lip - 0.6 - g2())
                statics.add(.cone, trs(V3(x, up - g2() * 9, -(c.riverD(r, x) + sd * (6.6 + g2() * 2.4))), Quat(angle: .pi, axis: V3(1, 0, 0)), V3(0.2 + l * 0.06, l, 0.2 + l * 0.06)), V3(0.5, 0.8, 0.95), 4)
            }
            // Brücke: Bohlen, Geländer, Bogenträger, Widerlager
            let W = c.deckHalf(r.d), n = Int(Course.deckLen * 2 / 0.55)
            func P(_ d: Float, _ u: Float, _ dy: Float) -> V3 { V3(c.center(d) + u, c.ground(c.center(d), d, 1e9).h + dy, -d) }
            for i in 0...n {
                let d = r.d - Course.deckLen + Float(i) * 0.55, a = P(d - 0.3, 0, 0), b = P(d + 0.3, 0, 0), q = basisQuat(forward: simd_normalize(b - a), up: UP)
                statics.add(.box, trs(P(d, 0, -0.13), q, V3(W * 2, 0.24, 0.50)), wood * (0.75 + 0.6 * g2()))
                if i % 5 == 2 { statics.add(.box, trs(P(d, (g2() - 0.5) * W, 0.0), q, V3(W * (0.5 + g2() * 0.6), 0.03, 0.5)), World.snowC, 6) }
            }
            for sd in [Float(-1), 1] {
                var prev: (V3, V3, V3)?
                for i in 0...8 {
                    let d = r.d - Course.deckLen + Float(i) / 8 * Course.deckLen * 2, f = Float(i) / 4 - 1, a = P(d, sd * (W + 0.1), 0), t = a + UP * 1.25, u = a - UP * (0.6 + 6.5 * f * f)
                    statics.limb(a - UP * 0.4, t + UP * 0.1, 0.12, wood); statics.add(.sphere, trs(t + UP * 0.16, Quat(angle: 0, axis: UP), V3(0.2, 0.13, 0.2)), World.snowC, 6)
                    if let p = prev { statics.limb(p.0, t, 0.09, wood * 1.2); statics.limb((p.0 + p.1) / 2, (t + a) / 2, 0.06, wood * 1.2); statics.limb(p.2, u, 0.24, wood * 0.7); statics.limb(p.1 - UP * 0.4, a - UP * 0.4, 0.2, wood * 0.7) }
                    statics.limb(a - UP * 0.4, u, 0.1, wood * 0.7, 1, caps: false); prev = (t, a, u)
                }
                for e in [Float(-1), 1] {
                    let p = P(r.d + e * (Course.deckLen - 0.4), sd * (W + 0.9), 0); statics.add(.box, trs(p - UP * 3, Quat(angle: 0, axis: UP), V3(1.5, 9.6, 1.5)), st); statics.add(.box, trs(p + UP * 1.9, Quat(angle: 0, axis: UP), V3(1.8, 0.3, 1.8)), World.snowC, 6)
                    statics.add(.box, trs(p + UP * 2.35, Quat(angle: 0, axis: UP), V3(0.36, 0.6, 0.36)), V3(1.1, 0.72, 0.3), 3); lamps.append(p + UP * 2.8)
                }
            }
        }
    }
    private func g2() -> Float { dice.next() }
    private static let snowC = V3(0.92, 0.95, 1)
}
