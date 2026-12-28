import simd
import Foundation

/// Wahrzeichen der neuen Welten: Windräder, Fördertürme, Leuchttürme, Pagoden, Lebkuchenhäuser, Torten
extension World {
    func landmark(_ s: Site, _ k: Kit) {
        let snow = V3(0.92, 0.95, 1)
        switch s.kind {
        case .turbine:
            let h: Float = 30, white = V3(0.80, 0.82, 0.85)
            k.bar(V3(0, -5, 0), V3(0, h * 0.5, 0), 1.25, white); k.bar(V3(0, h * 0.5, 0), V3(0, h, 0), 0.95, white)
            for y in [Float(9), 11] { k.bar(V3(0, y, 0), V3(0, y + 0.9, 0), 1.32, V3(0.75, 0.10, 0.06)) }
            k.box(V3(0, 1.1, 1.2), V3(1.0, 2.1, 0.2), V3(0.12, 0.2, 0.3)); k.bar(V3(0, -3, 0), V3(0, 0.3, 0), 2.1, V3(0.42, 0.42, 0.43), 2)
            let hub = k.p + UP * (h + 0.3)      // Rotor schaut der Abfahrt entgegen
            statics.add(.box, trs(hub + V3(0, 0, -1.6), Quat(angle: 0, axis: UP), V3(2.0, 2.0, 5.2)), white, 2); statics.add(.sphere, trs(hub + V3(0, 1.3, -3), Quat(angle: 0, axis: UP), V3(repeating: 0.3)), V3(2.4, 0.12, 0.05), 3)
            rotors.append((hub + V3(0, 0, 1.6), 13.5, dice.range(0, 6)))
        case .headframe:      // Förderturm mit Seilscheibe
            let iron = V3(0.23, 0.15, 0.115), h: Float = 17
            for x in [Float(-2.6), 2.6] { for z in [Float(-2.6), 2.6] { k.bar(V3(x * 1.2, -5, z * 1.2), V3(x * 0.6, h, z * 0.6), 0.24, iron) } }
            for i in 0..<5 { let y = Float(i) * 3.4 + 0.6, a = 3.05 - Float(i) * 0.33, b = a - 0.33
                for (p, q) in [(V3(-a, y, a), V3(b, y + 3.4, b)), (V3(a, y, a), V3(-b, y + 3.4, b)), (V3(-a, y, -a), V3(-b, y + 3.4, b)), (V3(a, y, -a), V3(b, y + 3.4, b)), (V3(-a, y, a), V3(a, y, a)), (V3(-a, y, -a), V3(-a, y, a)), (V3(a, y, -a), V3(a, y, a))] { k.bar(p, q, 0.1, iron * 1.2) } }
            k.box(V3(0, h, 0), V3(4.6, 0.3, 4.6), iron, 2)
            for i in 0..<20 { let a = Float(i) / 20 * 2 * .pi, b = a + 0.32, o = V3(0, h + 2.4, 0); k.bar(o + V3(cos(a) * 2, sin(a) * 2, 0), o + V3(cos(b) * 2, sin(b) * 2, 0), 0.15, iron * 1.5); if i % 3 == 0 { k.bar(o, o + V3(cos(a) * 2, sin(a) * 2, 0), 0.07, iron) } }
            k.bar(V3(2, h + 2.4, 0), V3(9, 0, 0), 0.05, V3(repeating: 0.06)); k.box(V3(0, 2, 0), V3(4.4, 4.4, 4.4), V3(0.16, 0.10, 0.07)); k.box(V3(0, 4.4, 0), V3(5, 0.4, 5), snow, 6)
            k.box(V3(0, 1.6, 2.25), V3(1.8, 2.8, 0.1), V3(0.12, 0.75, 0.42), 3); lamps.append(k.at(V3(0, 3, 4.5)))
        case .shed:
            let jp = theme == .blossom, wall = jp ? V3(0.82, 0.77, 0.66) : V3(0.17, 0.115, 0.08), beam = jp ? V3(0.25, 0.12, 0.07) : V3(0.10, 0.07, 0.055), glow = jp ? V3(1.3, 0.85, 0.42) : V3(0.15, 0.95, 0.55), tilt = jp ? World.one : Quat(angle: dice.range(-0.06, 0.06), axis: V3(0, 0, 1))
            k.box(V3(0, 0.6, 0), V3(8, 6.4, 6), wall, 1, tilt)
            for x in stride(from: Float(-4), through: 4, by: jp ? 2 : 0.8) { k.box(V3(x, 0.6, 3.03), V3(jp ? 0.2 : 0.07, 6.4, 0.1), beam, 1, tilt) }
            for sd in [Float(-1), 1] { let q = Quat(angle: -sd * 0.55, axis: V3(0, 0, 1)); k.box(V3(sd * 2.4, 4.7, 0), V3(5.9, 0.3, 7.4), jp ? V3(0.11, 0.13, 0.16) : beam, 1, q); if !jp { k.box(V3(sd * 2.4, 4.95, 0), V3(5.6, 0.3, 7.1), snow, 6, q) } }
            for x in [Float(-2.4), 2.4] { k.box(V3(x, 1.9, 3.08), V3(1.3, 1.3, 0.08), glow, 3); k.box(V3(x, 1.9, 3.13), V3(0.08, 1.3, 0.06), beam); k.box(V3(x, 1.9, 3.13), V3(1.3, 0.08, 0.06), beam) }
            k.box(V3(0, 1.0, 3.1), V3(1.6, 2.5, 0.1), jp ? V3(1.1, 0.8, 0.5) : beam, jp ? 3 : 1); lamps.append(k.at(V3(0, 2.6, 5)))
            if !jp { for i in 0..<4 { k.put(.puff, V3(5.4 + Float(i % 2), 0.4 + Float(i / 2) * 0.8, 1.6 - Float(i) * 0.4), V3(repeating: 0.8), V3(0.13, 0.12, 0.13)) } }
        case .lighthouse:
            let h: Float = 17
            for i in 0..<6 { let y = Float(i) * h / 6; k.bar(V3(0, i == 0 ? -4 : y, 0), V3(0, y + h / 6, 0), 2.5 - Float(i) * 0.2, i % 2 == 0 ? V3(0.88, 0.88, 0.90) : V3(0.76, 0.09, 0.06)) }
            k.bar(V3(0, h, 0), V3(0, h + 0.4, 0), 2.3, V3(0.1, 0.11, 0.13), 2); k.bar(V3(0, h + 0.4, 0), V3(0, h + 2.6, 0), 1.0, V3(3.0, 2.2, 1.0), 3); k.put(.cone, V3(0, h + 2.6, 0), V3(1.7, 1.7, 1.7), V3(0.6, 0.08, 0.05), 2)
            for i in 0..<10 { let a = Float(i) / 10 * 2 * .pi; k.bar(V3(cos(a) * 2.1, h + 0.4, sin(a) * 2.1), V3(cos(a) * 2.1, h + 1.4, sin(a) * 2.1), 0.05, V3(0.1, 0.1, 0.12)) }
            k.box(V3(0, 1.2, 2.5), V3(1.2, 2.3, 0.2), V3(0.12, 0.2, 0.35)); for y in [Float(5), 9.5, 13] { k.box(V3(0, y, 2.45 - y * 0.055), V3(0.6, 1.0, 0.2), V3(1.4, 0.9, 0.4), 3) }
            beacons.append(k.at(V3(0, h + 1.5, 0))); lamps.append(k.at(V3(0, 3, 4.5)))
        case .pagoda:
            let red = V3(0.70, 0.09, 0.05), tile = V3(0.075, 0.12, 0.13), cream = V3(0.86, 0.80, 0.68), n = 3 + Int(dice.next() * 2.99)
            k.box(V3(0, -2, 0), V3(10, 5.4, 10), V3(0.36, 0.35, 0.34)); for i in 0..<4 { k.box(V3(0, 0.6 - Float(i) * 0.35, 5.2 + Float(i) * 0.4), V3(3, 0.4, 0.5), V3(0.45, 0.44, 0.42)) }
            for i in 0..<n {
                let y = 0.7 + Float(i) * 4.1, w = 7.2 - Float(i) * 0.95
                k.box(V3(0, y + 1.5, 0), V3(w, 3.1, w), cream)
                for x in [Float(-0.5), -0.17, 0.17, 0.5] { for sd in [Float(-1), 1] { k.box(V3(x * w, y + 1.5, sd * w / 2), V3(0.28, 3.1, 0.2), red); k.box(V3(sd * w / 2, y + 1.5, x * w), V3(0.2, 3.1, 0.28), red) } }
                for sd in [Float(-1), 1] { k.box(V3(0, y + 1.4, sd * (w / 2 + 0.02)), V3(w * 0.28, 1.7, 0.08), V3(1.25, 0.82, 0.4), 3); k.box(V3(sd * (w / 2 + 0.02), y + 1.4, 0), V3(0.08, 1.7, w * 0.28), V3(1.25, 0.82, 0.4), 3) }
                for j in 0..<4 { let f = Float(j), g = w + 3.6 - f * 1.0; k.box(V3(0, y + 3.15 + f * 0.27, 0), V3(g, 0.3, g), j == 0 ? red : tile) }
                for x in [Float(-1), 1] { for z in [Float(-1), 1] { let e = (w + 3.6) / 2; k.bar(V3(x * (e - 1.4), y + 3.3, z * (e - 1.4)), V3(x * (e + 0.5), y + 3.85, z * (e + 0.5)), 0.16, tile); k.bar(V3(x * e, y + 3, z * e), V3(x * e, y + 2.6, z * e), 0.16, V3(1.6, 0.5, 0.15), 3) } }
            }
            let top = 0.7 + Float(n) * 4.1; k.bar(V3(0, top, 0), V3(0, top + 4.2, 0), 0.1, V3(0.75, 0.55, 0.15)); for i in 0..<5 { k.bar(V3(0, top + 0.8 + Float(i) * 0.55, 0), V3(0, top + 0.95 + Float(i) * 0.55, 0), 0.5 - Float(i) * 0.06, V3(0.75, 0.55, 0.15)) }
            for sd in [Float(-1), 1] { let o = V3(sd * 4, 0, 7); k.box(o + UP * 0.4, V3(0.5, 2, 0.5), V3(0.45, 0.45, 0.43)); k.box(o + UP * 1.7, V3(0.8, 0.6, 0.8), V3(1.4, 0.85, 0.35), 3); k.put(.cone, o + UP * 2.0, V3(0.95, 0.6, 0.95), V3(0.45, 0.45, 0.43)) }
            lamps.append(k.at(V3(0, 2.4, 7.5)))
        case .ginger:
            let cookie = V3(0.50, 0.26, 0.105), icing = V3(0.98, 0.94, 0.95)
            k.box(V3(0, 0.4, 0), V3(7.4, 7, 6), cookie)
            for i in 0..<7 { let f = Float(i) / 7; k.box(V3(0, 4.2 + f * 3.4, 0), V3(7.4 * (1 - f), 0.52, 5.95), cookie * 1.1) }
            for sd in [Float(-1), 1] { let q = Quat(angle: -sd * 0.74, axis: V3(0, 0, 1)), c = V3(sd * 2.1, 5.9, 0); k.box(c, V3(6.4, 0.35, 7.4), cookie * 0.7, 1, q); k.box(c + q.act(UP) * 0.3, V3(6.2, 0.4, 7.2), icing, 6, q)
                for x in 0..<4 { for z in 0..<4 { k.put(.sphere, c + q.act(V3((Float(x) - 1.5) * 1.45, 0.62, (Float(z) - 1.5) * 1.75)), V3(0.38, 0.26, 0.38), World.sweets[(x + z * 3) % 5], 1, q) } }
                k.bar(V3(sd * 3.75, -2, 3.05), V3(sd * 3.75, 3.9, 3.05), 0.3, icing); for i in 0..<9 { k.bar(V3(sd * 3.75, -1.6 + Float(i) * 0.62, 3.05), V3(sd * 3.75, -1.3 + Float(i) * 0.62, 3.05), 0.32, V3(0.92, 0.05, 0.10)) }
                k.box(V3(sd * 2.2, 1.8, 3.03), V3(1.5, 1.5, 0.1), V3(1.5, 0.9, 0.4), 3); for (o, z) in [(V3(0, 0.8, 0), V3(1.8, 0.18, 0.16)), (V3(0, -0.8, 0), V3(1.8, 0.18, 0.16)), (V3(0.8, 0, 0), V3(0.18, 1.8, 0.16)), (V3(-0.8, 0, 0), V3(0.18, 1.8, 0.16)), (V3(), V3(0.1, 1.6, 0.14))] { k.box(V3(sd * 2.2, 1.8, 3.08) + o, z, icing) } }
            k.box(V3(0, 1.0, 3.05), V3(1.5, 2.8, 0.15), V3(0.30, 0.13, 0.05)); k.put(.sphere, V3(0, 5.6, 3.05), V3(0.6, 0.6, 0.2), World.sweets[0]); k.box(V3(2, 8.2, -1), V3(1.1, 2.4, 1.1), World.sweets[1])
            for i in 0..<16 { let f = Float(i) / 15 * 2 - 1; k.put(.sphere, V3(f * 4.1, 7.75 - abs(f) * 3.8, 3.72), V3(repeating: 0.27), icing) }
            lamps.append(k.at(V3(0, 3, 5)))
        case .cake:
            let layers = [V3(0.95, 0.52, 0.66), V3(0.97, 0.91, 0.80), V3(0.42, 0.20, 0.09)]
            for i in 0..<3 {
                let r = 5.4 - Float(i) * 1.5, y = Float(i) * 3.3
                k.bar(V3(0, i == 0 ? -4 : y, 0), V3(0, y + 3.3, 0), r, layers[i]); k.bar(V3(0, y + 2.95, 0), V3(0, y + 3.45, 0), r + 0.18, V3(0.98, 0.95, 0.96), 6)
                let n = Int(r * 5); for j in 0..<n { let a = Float(j) / Float(n) * 2 * .pi, l = 0.5 + 0.9 * abs(sin(Float(j) * 1.9)); k.bar(V3(cos(a) * (r + 0.05), y + 3.1, sin(a) * (r + 0.05)), V3(cos(a) * (r + 0.05), y + 3.0 - l, sin(a) * (r + 0.05)), 0.26, V3(0.98, 0.95, 0.96), 1, caps: true); if j % 2 == 0 { k.put(.sphere, V3(cos(a) * (r - 0.35), y + 3.65, sin(a) * (r - 0.35)), V3(repeating: 0.34), World.sweets[(j / 2 + i) % 5]) } }
            }
            for j in 0..<5 { let a = Float(j) / 5 * 2 * .pi, o = V3(cos(a) * 1.2, 9.9, sin(a) * 1.2); k.bar(o, o + UP * 2, 0.16, World.sweets[j]); k.put(.sphere, o + UP * 2.4, V3(0.2, 0.4, 0.2), V3(3, 1.6, 0.4), 3) }
            k.put(.sphere, V3(0, 10.7, 0), V3(repeating: 0.95), V3(0.80, 0.03, 0.07), 4); lamps.append(k.at(V3(0, 6, 7)))
        case .barrier:        // Lawinenverbau
            for r in 0..<3 { let z = Float(r) * 2.6 - 2.6; for x in stride(from: Float(-3.6), through: 3.6, by: 1.2) { k.bar(V3(x, -1.5, z), V3(x, 3.4, z - 0.9), 0.12, V3(0.30, 0.18, 0.10)); if x < 3 { k.bar(V3(x, -0.5, z + 1.6), V3(x, 2.4, z - 0.6), 0.08, V3(0.4, 0.4, 0.42)) } }
                for y in 0..<5 { k.box(V3(0, 0.6 + Float(y) * 0.65, z - 0.22 - Float(y) * 0.13), V3(7.8, 0.24, 0.14), V3(0.36, 0.22, 0.12), 2) } }
        default: break
        }
    }
}
