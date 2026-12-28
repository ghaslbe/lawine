import simd
import Foundation

/// Große Bauwerke abseits der Piste, schönere Bäume, Festplätze mit Publikum
extension World {
    // MARK: Bäume
    /// Nadelbaum, Kiefer, Birke oder verkohlter Baum
    func tree(_ t: Tree, tint: Float, hot: Bool) {
        let p = t.pos, h = t.h, q = Quat(angle: dice.range(0, 6.28), axis: UP), k = dice.next()
        if hot {        // verkohlt, Glut in den Rissen
            let bark = V3(0.05, 0.04, 0.038), bend = p + V3(dice.range(-0.5, 0.5), h * 0.55, dice.range(-0.5, 0.5)), top = bend + V3(dice.range(-0.8, 0.8), h * 0.4, dice.range(-0.8, 0.8))
            statics.limb(p - UP * 0.4, bend, 0.15 + h * 0.014, bark, 1, caps: false); statics.limb(bend, top, 0.12, bark)
            for i in 0..<6 { let f = 0.35 + Float(i) * 0.11, o = f < 0.6 ? simd_mix(p, bend, V3(repeating: f / 0.6)) : simd_mix(bend, top, V3(repeating: (f - 0.6) / 0.4)), a = Float(i) * 2.4 + dice.next(), l = h * dice.range(0.13, 0.25) * (1.3 - f), e = o + V3(cos(a) * l, l * 0.55, sin(a) * l)
                statics.limb(o, e, 0.055, bark, 1, caps: false); statics.limb(e, e + V3(cos(a + 0.8) * l * 0.5, l * 0.4, sin(a + 0.8) * l * 0.5), 0.03, bark, 1, caps: false); if i % 2 == 0 { statics.add(.sphere, trs(e, q, V3(repeating: 0.07)), V3(2.6, 0.6, 0.05), 10) } }
            return
        }
        let off = course.offTrack(p.x, -p.z)
        if k < 0.13 {        // Kiefer: rötlicher Stamm, Schirme aus Nadeln
            let bark = V3(0.30, 0.15, 0.08), lean = V3(dice.range(-0.08, 0.08), 1, dice.range(-0.08, 0.08)) * h
            statics.limb(p - UP * 0.4, p + lean * 0.96, 0.10 + h * 0.013, bark, 1, caps: false)
            for i in 0..<6 { let f = 0.48 + Float(i) * 0.1, a = Float(i) * 2.4 + dice.next(), l = h * (0.27 - 0.034 * Float(i)), o = p + lean * f, e = o + V3(cos(a) * l, l * 0.3, sin(a) * l), s = h * (0.19 - 0.012 * Float(i))
                statics.limb(o - UP * 0.2, e, 0.06, bark, 1, caps: false); statics.add(.leaf, trs(e, q, V3(s, s * 0.55, s)), V3(0.05, 0.12, 0.06) * tint, 9) }
            return
        }
        if k < 0.21 {        // Birke: weißer Stamm, kahle feine Zweige
            let w = V3(0.78, 0.77, 0.74), top = p + V3(dice.range(-0.7, 0.7), h * 0.92, dice.range(-0.7, 0.7))
            statics.limb(p - UP * 0.4, top, 0.07 + h * 0.007, w, 1, caps: false)
            for i in 0..<5 { statics.limb(simd_mix(p, top, V3(repeating: 0.1 + Float(i) * 0.14)), simd_mix(p, top, V3(repeating: 0.115 + Float(i) * 0.14)), 0.08 + h * 0.0075, V3(0.09, 0.085, 0.08), 1, caps: false) }
            for i in 0..<9 { let f = 0.34 + Float(i) * 0.07, o = simd_mix(p, top, V3(repeating: f)), a = Float(i) * 2.4 + dice.next(), l = h * 0.26 * (1.25 - f), e = o + V3(cos(a) * l, l * 0.9, sin(a) * l)
                statics.limb(o, e, 0.028, V3(0.22, 0.17, 0.15), 2, caps: false); for s in [Float(-0.7), 0.7] { let m = simd_mix(o, e, V3(repeating: 0.6)); statics.limb(m, m + V3(cos(a + s) * l * 0.55, l * 0.35, sin(a + s) * l * 0.55), 0.016, V3(0.24, 0.17, 0.15), 2, caps: false) } }
            return
        }
        let slim: Float = k < 0.45 ? 0.66 : 1, w = h * 0.92 * slim * dice.range(0.92, 1.1), col = simd_mix(V3(0.030, 0.085, 0.055), V3(0.055, 0.105, 0.045), V3(repeating: dice.next())) * tint * 1.15
        statics.add(.fir, trs(p, q, V3(w, h, w)), col, 9)
        statics.limb(p - UP * 0.5, p + UP * h * 0.3, 0.05 + h * 0.018, V3(0.14, 0.085, 0.055), 1, caps: false)
        if off < 30 && dice.next() < 0.35 { let a = dice.range(0, 6.28), s = dice.range(0.9, 2.1); let x = p.x + cos(a) * 1.8, z = p.z + sin(a) * 1.8; if course.offTrack(x, -z) > 5 { statics.add(.fir, trs(V3(x, course.terrain(x, -z) - 0.15, z), q, V3(s, s, s)), col * 1.2, 9) } }      // Jungbaum
        let party = theme == .city ? Float(0.30) : -p.z < 130 || -p.z > course.length - 90 ? 0.4 : 0.03
        if off < 26 && dice.next() < party { fairy(p, h, w) }
    }
    /// Lichterkette spiralig um eine Tanne, Stern auf der Spitze
    func fairy(_ p: V3, _ h: Float, _ w: Float) {
        let n = Int(18 + h * 3), cols = [V3(1.6, 0.7, 0.2), V3(1.6, 0.12, 0.08), V3(0.15, 0.6, 1.6), V3(0.2, 1.3, 0.3)]
        for i in 0..<n { let f = Float(i) / Float(n), y = 0.12 + f * 0.8, r = w * 0.245 * (1.02 - y) + 0.06, a = f * 6 * 2 * .pi; statics.add(.sphere, trs(p + V3(cos(a) * r, y * h, sin(a) * r), Self.one, V3(repeating: 0.075)), cols[i % 4], 10) }
        for k in 0..<3 { statics.add(.box, trs(p + UP * (h + 0.15), Quat(angle: Float(k) * .pi / 3, axis: V3(0, 0, 1)), V3(0.12, 0.75, 0.12)), V3(2.2, 1.5, 0.4), 3) }
    }

    // MARK: Festplätze
    func festival() {
        let c = course, on: Set<Theme> = [.alpine, .city, .valley, .candy, .blossom, .ridge, .sea, .flow]
        func free(_ d: Float) -> Bool { !c.nearCave(d, 45) && !c.nearRiver(d, 30) && c.strait(d, 25) == nil && c.carts.allSatisfy { abs($0.d - d) > 14 } }
        var spots: [Float] = [], d: Float = 175
        while d < L0 - 60 && theme != .flow { if free(d) && !c.path.turning(d, 4, 4) { spots.append(d); d += dice.range(210, 330) } else { d += 12 } }
        // Feuerwerk an der Strecke nur auf den Festtagsstrecken und mit großem Abstand; im Ziel überall, wo gefeiert wird
        let along: Set<Theme> = [.city, .candy, .blossom, .sea]; var lastShow: Float = -500
        for (n, d) in spots.enumerated() {
            let s: Float = n % 2 == 0 ? 1 : -1, sides: [Float] = n % 3 == 0 || theme == .city ? [s, -s] : [s]
            for s in sides where c.path.inside(c.center(d) + s * (c.halfW(d) + 12), d, 4) {
                fans(d - 4, s, theme == .mine ? 5 : 13)
                guard along.contains(theme), d - lastShow > 800 else { continue }
                lastShow = d; let p = at(d + 7, s, 6.5); batteries.append(Battery(d: d + 7, side: s, p: p)); mortars(p)
            }
        }
        for s in [Float(-1), 1] where on.contains(theme) { let p = at(L0 - 8, s, 8); batteries.append(Battery(d: L0 - 8, side: s, p: p)); mortars(p) }
        fans.sort { $0.z > $1.z }
        // Gruppen fürs Jubeln: Zuschauer, die nah beieinander stehen
        var last: Float = -99, n = 0
        for f in fans { let x = -f.z; if x - last > 40 { last = x; n = 0 }; n += 1; if n == 6 { groups.append(x) } }
    }
    private var L0: Float { course.length }
    /// Zuschauer hinter einem Zaun mit Fahnen und Transparent
    private func fans(_ d: Float, _ s: Float, _ n: Int) {
        let c = course, tone = Self.coats[Int(dice.next() * 6.99)]
        for _ in 0..<n { let e = d + dice.range(-5, 5), t = dice.range(2.2, 5.5); person(at(e, s, t), face: s > 0 ? -.pi / 2 : .pi / 2) }
        var prev: V3?
        for i in 0...6 { let p = at(d - 6 + Float(i) * 2, s, 1.5); statics.limb(p - UP * 0.3, p + UP * 1.05, 0.05, V3(0.30, 0.18, 0.09), 2, caps: false)
            if let q = prev { for y in [Float(0.45), 0.9] { statics.limb(q + UP * y, p + UP * y, 0.04, V3(0.36, 0.22, 0.11), 2, caps: false) }; let m = (p + q) / 2 + UP * 0.66; if i % 2 == 0 { statics.add(.box, trs(m, Quat(angle: atan2(p.x - q.x, p.z - q.z), axis: UP), V3(0.04, 0.5, 1.8)), tone) } }
            prev = p }
        for (i, e) in [d - 6.5, d + 6.5].enumerated() { let p = at(e, s, 2.4); statics.limb(p, p + UP * 4.6, 0.05, V3(repeating: 0.7), 1, caps: false); for k in 0..<4 { statics.add(.box, trs(p + V3(0.33 + Float(k) * 0.42, 4.1 + 0.07 * sin(Float(k) * 1.6), 0.1 * sin(Float(k) * 1.4)), Self.one, V3(0.43, 0.9, 0.03)), (k + i) % 2 == 0 ? tone : V3(0.92, 0.92, 0.94)) } }
        _ = c
    }
    /// Abschussrohre in einer Holzkiste
    private func mortars(_ p: V3) {
        statics.add(.box, trs(p + UP * 0.15, Self.one, V3(1.9, 0.6, 1.3)), V3(0.32, 0.19, 0.09), 2)
        for x in 0..<4 { for z in 0..<2 { let o = p + V3(Float(x) * 0.42 - 0.63, 0.3, Float(z) * 0.5 - 0.25); statics.limb(o, o + UP * 0.75, 0.13, Self.coats[(x + z * 3) % 7], 1, caps: false) } }
        for s in [Float(-1), 1] { statics.limb(p + V3(s * 1.5, -0.2, 1), p + V3(s * 1.5, 1.2, 1), 0.04, V3(0.7, 0.05, 0.05), 1, caps: false) }
    }

    // MARK: Große Bauwerke
    /// Plätze abseits der Piste; Bäume lassen sie frei
    func planGrand() {
        if theme == .flow { planBoards(); return }
        let c = course; guard ![Theme.mine, .lava, .sea].contains(theme) else { return }
        for (want, side) in [(Float(125), Float(-1)), (c.length * 0.3, 1), (c.length * 0.52, -1), (c.length * 0.76, 1), (c.length + 35, -1)] {
            search: for e in stride(from: Float(0), through: 90, by: 15) { for s in [side, -side] { for t in [Float(34), 42] {
                let d = want + e, x = c.center(d) + s * (c.halfW(d) + t), y = c.terrain(x, d)
                let steep = max(abs(c.terrain(x + s * 7, d) - y), abs(c.terrain(x - s * 7, d) - y)); let deep = abs(c.terrain(x, d + 12) - c.terrain(x, d - 12))
                let clear = [Float(-26), -13, 0, 13, 26].allSatisfy { c.offTrack(x, d + $0) > 24 }
                if !clear || !c.path.inside(x, d, 20) || c.nearCave(d, 40) || c.nearRiver(d, 45) || c.strait(d, 40) != nil || steep > 7 || deep > 14 || c.sites.contains(where: { abs($0.d - d) < 24 && $0.side == s }) || c.viaducts.contains(where: { abs($0.d - d) < 25 }) || c.rocks.contains(where: { simd_length(V2($0.pos.x - x, $0.pos.z + d)) < $0.r + 17 }) { continue }
                grand.append((d, s, t)); c.block(V3(x, y, -d), clear: 20, solid: 11); break search
            } } }
        }
    }
    func buildGrand() {
        for (i, g) in grand.enumerated() {
            let k = Kit(w: self, p: at(g.d, g.s, g.t), q: Quat(angle: (g.s > 0 ? -Float.pi / 2 : .pi / 2) + g.s * 0.35, axis: UP))
            switch theme {
            case .city: skyline(k)
            case .candy: castle(k, V3(0.95, 0.62, 0.74), V3(0.42, 0.78, 0.72), sweet: true)
            case .blossom: palace(k)
            case .ridge, .avalanche, .storm, .glacier: if i % 2 == 0 { castle(k, V3(0.34, 0.33, 0.33), V3(0.12, 0.15, 0.20), sweet: false) } else { hotel(k) }
            default: if i == 2 { castle(k, V3(0.62, 0.58, 0.52), V3(0.24, 0.09, 0.07), sweet: false) } else { hotel(k) }
            }
        }
    }
    private func lit(_ k: Kit, _ o: V3, _ s: V3, _ r: Quat = World.one) {
        let on = dice.next() < 0.72; k.box(o, s, on ? V3(1.0, 0.68, 0.32) * dice.range(0.6, 1.05) : V3(0.05, 0.08, 0.13), on ? 3 : 4, r)
    }
    /// Lichterkette zwischen zwei Punkten
    func garland(_ k: Kit, _ a: V3, _ b: V3, _ n: Int, sag: Float = 0.5) {
        let cols = [V3(1.6, 0.85, 0.3), V3(1.6, 0.15, 0.08), V3(0.15, 0.7, 1.6), V3(0.25, 1.3, 0.3)]
        for i in 0...n { let f = Float(i) / Float(n); k.put(.sphere, simd_mix(a, b, V3(repeating: f)) - UP * (sag * 4 * f * (1 - f)), V3(repeating: 0.1), cols[i % 4], 10) }
    }
    /// Berghotel: vier Etagen, Balkone, Türmchen, Gauben, Lichterketten
    private func hotel(_ k: Kit) {
        let W: Float = 24, D: Float = 11, fh: Float = 3.1, n = 4, H = Float(n) * fh, wood = V3(0.30, 0.155, 0.075), cream = V3(0.86, 0.80, 0.69), stone = V3(0.36, 0.34, 0.33), dark = wood * 0.5, trim = [V3(0.55, 0.07, 0.06), V3(0.07, 0.24, 0.14), V3(0.07, 0.19, 0.42)][Int(dice.next() * 2.99)]
        k.box(V3(0, -5, 0), V3(W + 1, 11.6, D + 1), stone)
        k.box(V3(0, H / 2 + 0.4, 0), V3(W, H, D), cream); k.box(V3(0, H - fh * 0.9, 0), V3(W + 0.2, fh * 2, D + 0.2), wood)
        for f in 0..<n {
            let y = 0.6 + Float(f) * fh + 1.6
            k.box(V3(0, y - 1.55, 0), V3(W + 0.5, 0.22, D + 0.5), dark)
            for i in 0..<9 { let x = (Float(i) - 4) * 2.55; if f == 0 && i == 4 { continue }
                lit(k, V3(x, y, D / 2 + 0.12), V3(1.15, 1.5, 0.08)); k.box(V3(x, y, D / 2 + 0.17), V3(0.07, 1.5, 0.05), cream * 1.1); k.box(V3(x, y + 0.25, D / 2 + 0.17), V3(1.15, 0.06, 0.05), cream * 1.1)
                for s in [Float(-1), 1] { k.box(V3(x + s * 0.8, y, D / 2 + 0.15), V3(0.38, 1.55, 0.07), trim) }; k.box(V3(x, y - 0.84, D / 2 + 0.25), V3(1.5, 0.12, 0.35), Self.snow, 6) }
            for s in [Float(-1), 1] { for i in 0..<3 { lit(k, V3(s * (W / 2 + 0.12), y, (Float(i) - 1) * 3.2), V3(0.08, 1.5, 1.1)) } }
            if f > 0 {      // Balkon über die ganze Front
                k.box(V3(0, y - 1.45, D / 2 + 0.95), V3(W * 0.92, 0.14, 1.7), dark, 2); k.box(V3(0, y - 0.45, D / 2 + 1.75), V3(W * 0.92, 0.12, 0.14), wood, 2)
                for i in 0..<34 { k.box(V3((Float(i) / 33 - 0.5) * W * 0.91, y - 0.95, D / 2 + 1.75), V3(0.22, 0.9, 0.05), i % 2 == 0 ? wood : wood * 0.75) }
                for i in 0..<9 { k.put(.puff, V3((Float(i) - 4) * 2.55, y - 0.3, D / 2 + 1.85), V3(0.7, 0.22, 0.24), i % 2 == 0 ? V3(0.62, 0.05, 0.08) : V3(0.05, 0.18, 0.06)) }
            }
        }
        // Dach mit Überstand, Gauben, Schneepolster
        let y0 = H + 0.4, rise: Float = 6.2, a = atan2(rise, D / 2 + 1.6), l = simd_length(V2(rise, D / 2 + 1.6))
        for i in 0..<10 { let f = Float(i) / 10; k.box(V3(0, y0 + (f + 0.05) * rise * 0.9, 0), V3(W, rise * 0.1, D * (1 - f)), wood * (i % 2 == 0 ? 1 : 0.8)) }
        for s in [Float(-1), 1] {
            let r = Quat(angle: s * a, axis: V3(1, 0, 0)), c = V3(0, y0 + rise / 2, s * (D / 2 + 1.6) / 2)
            k.box(c, V3(W + 2.6, 0.25, l), dark, 1, r); k.box(c + r.act(UP) * 0.38, V3(W + 2.4, 0.55, l), Self.snow, 6, r)
            k.bar(V3(-W / 2 - 1.1, y0 + 0.25, s * (D / 2 + 1.55)), V3(W / 2 + 1.1, y0 + 0.25, s * (D / 2 + 1.55)), 0.32, Self.snow, 6)
        }
        for i in 0..<40 { let g = dice.range(0.3, 1.2); k.put(.cone, V3((Float(i) / 39 - 0.5) * (W + 2), y0 + 0.05, D / 2 + 1.6), V3(0.07, g, 0.07), V3(0.55, 0.8, 0.95), 4, Quat(angle: .pi, axis: V3(1, 0, 0))) }
        for x in [Float(-7.4), 0, 7.4] { k.box(V3(x, y0 + 2.5, D / 2 - 1.2), V3(2.6, 3, 3.4), cream); lit(k, V3(x, y0 + 2.6, D / 2 + 0.55), V3(1.2, 1.5, 0.08)); for s in [Float(-1), 1] { k.box(V3(x + s * 0.9, y0 + 4.5, D / 2 - 0.9), V3(2.5, 0.42, 4.2), Self.snow, 6, Quat(angle: -s * 0.72, axis: V3(0, 0, 1))) } }
        // Ecktürme
        for s in [Float(-1), 1] { let o = V3(s * W / 2, 0, D / 2)
            k.bar(o + UP * -6, o + UP * (H + 3.4), 2.1, cream); for f in 0...n { k.bar(o + UP * (Float(f) * fh + 0.5), o + UP * (Float(f) * fh + 0.75), 2.22, dark) }
            for f in 0..<n + 1 { for j in 0..<5 { let t = Float(j) * 0.7 - 1.4 + .pi / 2; lit(k, o + V3(cos(t) * 2.08, Float(f) * fh + 2.2, sin(t) * 2.08), V3(0.7, 1.4, 0.12), Quat(angle: .pi / 2 - t, axis: UP)) } }
            k.put(.cone, o + UP * (H + 3.3), V3(2.9, 6.2, 2.9), trim * 0.7, 2); k.bar(o + UP * (H + 9.3), o + UP * (H + 11), 0.06, V3(0.8, 0.6, 0.2)); k.put(.sphere, o + UP * (H + 11), V3(repeating: 0.2), V3(0.9, 0.65, 0.2)) }
        // Eingang, Schornsteine, Lichter
        k.box(V3(0, 1.4, D / 2 + 0.15), V3(2.4, 2.8, 0.2), V3(1.3, 0.85, 0.42), 3); k.box(V3(0, 3.1, D / 2 + 1.7), V3(5, 0.25, 3.4), trim, 2); for s in [Float(-1), 1] { k.bar(V3(s * 2.2, -3, D / 2 + 3.1), V3(s * 2.2, 3, D / 2 + 3.1), 0.13, cream) }
        for x in [Float(-4), 5] { k.box(V3(x, y0 + rise + 0.2, -0.6), V3(1.2, 3, 1.2), stone); k.box(V3(x, y0 + rise + 1.8, -0.6), V3(1.5, 0.3, 1.5), Self.snow, 6); chimneys.append(k.at(V3(x, y0 + rise + 2, -0.6))) }
        garland(k, V3(-W / 2 - 1, y0 - 0.1, D / 2 + 1.7), V3(W / 2 + 1, y0 - 0.1, D / 2 + 1.7), 46, sag: 0); garland(k, V3(-W / 2, 3.4, D / 2 + 2), V3(-2.4, 3.1, D / 2 + 3.3), 14); garland(k, V3(W / 2, 3.4, D / 2 + 2), V3(2.4, 3.1, D / 2 + 3.3), 14)
        lamps.append(k.at(V3(0, 3, D / 2 + 5))); for x in [Float(-6), 6] { let o = V3(x, 0, D / 2 + 6), w = k.at(o), y = course.terrain(w.x, -w.z) - k.p.y; statics.add(.fir, trs(w + UP * (y - 0.2), Self.one, V3(5, 6, 5)), V3(0.035, 0.1, 0.06), 9); fairy(w + UP * (y - 0.2), 6, 5) }
    }
    /// Burg mit Mauern, Ecktürmen und Bergfried; für den Zuckerberg in Bonbonfarben
    private func castle(_ k: Kit, _ st: V3, _ roof: V3, sweet: Bool) {
        let R: Float = 11
        func tower(_ o: V3, _ r: Float, _ h: Float) {
            k.bar(o - UP * 9, o + UP * h, r, st); k.bar(o + UP * (h - 0.6), o + UP * (h + 0.5), r + 0.45, st * 1.15)
            for j in 0..<Int(h / 2.4) { k.bar(o + UP * (Float(j) * 2.4 + 0.4), o + UP * (Float(j) * 2.4 + (sweet ? 1.3 : 0.52)), r + 0.05, sweet ? V3(0.98, 0.95, 0.96) : st * 0.72) }
            for j in 0..<10 { let a = Float(j) / 10 * 2 * .pi; k.box(o + V3(cos(a) * (r + 0.3), h + 0.95, sin(a) * (r + 0.3)), V3(0.4, 0.95, 0.85), st * 1.1, sweet ? 1 : 2, Quat(angle: -a, axis: UP)) }
            k.bar(o + UP * h, o + UP * (h + 2.2), r * 0.78, st * 0.95); k.put(.cone, o + UP * (h + 2.1), V3(r * 1.12, r * 2.5, r * 1.12), roof, 2); if sweet { k.put(.sphere, o + UP * (h + 2.1 + r * 2.5), V3(repeating: 0.5), V3(0.85, 0.05, 0.1), 4) }
            let tip = o + UP * (h + 2 + r * 2.5); k.bar(tip, tip + UP * 1.9, 0.05, V3(0.3, 0.3, 0.32)); for j in 0..<3 { k.box(tip + V3(0.3 + Float(j) * 0.42, 1.55, 0.1 * sin(Float(j) * 1.5)), V3(0.44, 0.75 - Float(j) * 0.18, 0.03), roof * (sweet ? 1.1 : 3)) }
            for (j, y) in stride(from: Float(3), to: h - 1, by: 3.4).enumerated() { for t in [Float(1.57), 0.7, 2.45] { let a = t + Float(j % 2) * 0.3; lit(k, o + V3(cos(a) * (r + 0.02), y, sin(a) * (r + 0.02)), V3(0.5, 1.25, 0.2), Quat(angle: .pi / 2 - a, axis: UP)) } }
        }
        let cs = [V3(-R, 0, R * 0.7), V3(R, 0, R * 0.7), V3(R, 0, -R * 0.7), V3(-R, 0, -R * 0.7)]
        for (i, c) in cs.enumerated() {
            tower(c, 2.1, 9 + Float(i % 2) * 2.5); let e = cs[(i + 1) % 4], m = (c + e) / 2, v = e - c, l = simd_length(v), r = Quat(angle: atan2(-v.z, v.x), axis: UP)
            k.box(m + UP * -1.8, V3(l, 14, 1.5), st * 0.93, 1, r); k.box(m + UP * 5.3, V3(l, 0.35, 2.1), st * 1.2, 2, r)
            for j in 0..<Int(l / 1.7) { k.box(c + v * ((Float(j) + 0.5) / Float(Int(l / 1.7))) + r.act(V3(0, 5.95, 0.8)), V3(0.85, 1, 0.35), st * 1.05, sweet ? 1 : 2, r) }
            if !sweet { for j in 0..<26 { k.box(c + v * dice.range(0.12, 0.88) + r.act(V3(0, dice.range(-1, 4.6), 0.76)), V3(dice.range(0.6, 1.2), 0.45, 0.08), st * dice.range(0.7, 1.35), 1, r); _ = j } }
        }
        tower(V3(-2.5, 0, -1.5), 3.3, 17); tower(V3(4.2, 0, 1), 2.2, 12.5)
        k.box(V3(2, 2.5, -2.5), V3(9, 12, 7), st * 1.08); for s in [Float(-1), 1] { k.box(V3(2, 10, -2.5 + s * 1.9), V3(9.6, 0.5, 5.4), sweet ? roof : Self.snow, sweet ? 1 : 6, Quat(angle: s * 0.8, axis: V3(1, 0, 0))) }
        for x in 0..<3 { lit(k, V3(-0.6 + Float(x) * 2.6, 5.6, 1.05), V3(1, 2.2, 0.1)) }
        // Tor mit Fallgitter und Fackeln
        let z = R * 0.7 + 0.8; k.box(V3(0, 2.4, z), V3(5.4, 9, 1.4), st * 1.1); k.box(V3(0, 1.3, z + 0.72), V3(2.9, 4, 0.1), V3(0.05, 0.035, 0.03)); for x in 0..<5 { k.box(V3((Float(x) - 2) * 0.62, 1.9, z + 0.8), V3(0.1, 3, 0.08), V3(0.2, 0.18, 0.17)) }
        for s in [Float(-1), 1] { let o = V3(s * 2.1, 3.2, z + 1); k.bar(o - UP * 0.7, o, 0.09, V3(0.2, 0.12, 0.07)); k.put(.sphere, o + UP * 0.15, V3(repeating: 0.2), V3(2.4, 0.9, 0.15), 10); fires.append(k.at(o + UP * 0.2)); k.box(V3(s * 3.9, 2.6, z), V3(1.2, 3.4, 0.08), roof * (sweet ? 1.1 : 3.2)) }
        lamps.append(k.at(V3(0, 3.5, z + 3))); if sweet { garland(k, V3(-R, 7.5, R * 0.7 + 2.3), V3(R, 7.5, R * 0.7 + 2.3), 40, sag: 1.4) }
    }
    /// Tempelanlage: geschwungene Dächer in zwei Stufen, rote Säulen, Laternen
    private func palace(_ k: Kit) {
        let red = V3(0.68, 0.085, 0.05), tile = V3(0.07, 0.115, 0.13), cream = V3(0.88, 0.82, 0.70), gold = V3(0.80, 0.56, 0.14)
        k.box(V3(0, -4.4, 0), V3(25, 11, 17), V3(0.42, 0.41, 0.39)); k.box(V3(0, 1.2, 0), V3(25.6, 0.3, 17.6), V3(0.52, 0.50, 0.47))
        for i in 0..<9 { k.box(V3(0, 0.9 - Float(i) * 0.36, 8.9 + Float(i) * 0.42), V3(6, 0.4, 0.6), V3(0.48, 0.47, 0.44)) }
        func storey(_ y: Float, _ w: Float, _ d: Float, _ h: Float) {
            k.box(V3(0, y + h / 2, 0), V3(w - 2, h, d - 2), cream); let n = Int(w / 2.6)
            for i in 0...n { for s in [Float(-1), 1] { k.bar(V3((Float(i) / Float(n) - 0.5) * w, y, s * d / 2), V3((Float(i) / Float(n) - 0.5) * w, y + h, s * d / 2), 0.24, red) } }
            for i in 0..<n { let x = ((Float(i) + 0.5) / Float(n) - 0.5) * w; lit(k, V3(x, y + h * 0.45, d / 2 - 0.95), V3(1.7, h * 0.62, 0.08)); for j in 0..<3 { k.box(V3(x + Float(j - 1) * 0.5, y + h * 0.45, d / 2 - 0.88), V3(0.07, h * 0.62, 0.05), V3(0.25, 0.1, 0.05)) } }
            k.box(V3(0, y + h, 0), V3(w + 1, 0.4, d + 1), red)
            // geschwungenes Dach aus Stufen
            for j in 0..<9 { let f = Float(j) / 8, g = pow(1 - f, 1.55); k.box(V3(0, y + h + 0.35 + f * 3.2, 0), V3(w * 0.42 + (w * 0.58 + 4.6) * g, 0.42, d * 0.12 + (d * 0.88 + 4.6) * g), j % 2 == 0 ? tile : tile * 1.35) }
            for x in [Float(-1), 1] { for z in [Float(-1), 1] { let a = V3(x * (w / 2 + 0.9), y + h + 0.7, z * (d / 2 + 0.9)), b = V3(x * (w / 2 + 2.9), y + h + 1.5, z * (d / 2 + 2.9)); k.bar(a, b, 0.22, tile * 1.3, 1, caps: true); k.put(.sphere, b, V3(repeating: 0.24), gold); k.bar(b - UP * 0.3, b - UP * 1.0, 0.03, gold); k.put(.sphere, b - UP * 1.3, V3(0.32, 0.4, 0.32), V3(1.7, 0.35, 0.12), 10) } }
        }
        storey(1.3, 20, 12.5, 4.4); storey(8.6, 12.5, 7.6, 3.4)
        k.bar(V3(-3, 15.7, 0), V3(3, 15.7, 0), 0.3, gold); for s in [Float(-1), 1] { k.put(.cone, V3(s * 3, 15.6, 0), V3(0.4, 1.6, 0.4), gold) }
        for s in [Float(-1), 1] { for z in [Float(10), 13.5] { let o = V3(s * 4.2, 0, z), w = k.at(o), y = course.terrain(w.x, -w.z) - k.p.y; k.box(o + UP * (y + 0.6), V3(0.6, 1.8, 0.6), V3(0.46, 0.45, 0.43)); k.box(o + UP * (y + 1.8), V3(0.9, 0.7, 0.9), V3(1.4, 0.85, 0.35), 3); k.put(.cone, o + UP * (y + 2.1), V3(1.0, 0.7, 1.0), V3(0.44, 0.43, 0.41)) } }
        garland(k, V3(-10, 5.4, 8), V3(10, 5.4, 8), 26, sag: 0.8); lamps.append(k.at(V3(0, 3, 11)))
    }
    /// Hochhausgruppe mit Kronen, laufenden Bildschirmen und Himmelsbrücke
    private func skyline(_ k: Kit) {
        let neon = [V3(0.08, 0.85, 1.6), V3(1.7, 0.42, 0.04), V3(1.5, 0.12, 0.95), V3(0.5, 0.3, 1.8)]
        for (i, x) in [Float(-10.5), 0, 10.5].enumerated() {
            let floors = 12 + Int(dice.next() * 9), fh: Float = 3, wall = [V3(0.09, 0.11, 0.17), V3(0.15, 0.13, 0.18), V3(0.08, 0.14, 0.17)][i], c = neon[(i + Int(dice.next() * 3.99)) % 4]; var w = dice.range(7, 8.6), dp = dice.range(7, 9), y: Float = 0; let z = Float(i % 2) * -4
            k.box(V3(x, -5, z), V3(w + 0.6, 10.4, dp + 0.6), wall * 1.4)
            for f in 0..<floors {
                if f > 0 && f % 6 == 0 { w *= 0.8; dp *= 0.8; k.box(V3(x, y + 0.15, z), V3(w / 0.8 + 0.2, 0.3, dp / 0.8 + 0.2), Self.snow, 6); k.box(V3(x, y + 0.1, z + dp / 1.6 + 0.12), V3(w / 0.8, 0.14, 0.1), c, 3) }
                k.box(V3(x, y + fh / 2, z), V3(w, fh, dp), wall); k.box(V3(x, y, z), V3(w + 0.2, 0.18, dp + 0.2), wall * 1.9)
                for j in 0..<4 { let u = (Float(j) - 1.5) * w * 0.235; lit(k, V3(x + u, y + 1.6, z + dp / 2 + 0.03), V3(w * 0.19, 1.8, 0.06)); for s in [Float(-1), 1] { lit(k, V3(x + s * (w / 2 + 0.03), y + 1.6, z + (Float(j) - 1.5) * dp * 0.235), V3(0.06, 1.8, dp * 0.19)) } }
                y += fh
            }
            for s in [Float(-1), 1] { k.box(V3(x + s * w / 2, y * 0.5 + 0.5, z + dp / 2 + 0.1), V3(0.14, y * 0.99, 0.14), c, 3) }
            switch i {
            case 0: for j in 0..<5 { let q = 1 - Float(j) * 0.2; k.box(V3(x, y + Float(j) * 1.1 + 0.5, z), V3(w * q, 1.1, dp * q), wall * 1.3); k.box(V3(x, y + Float(j) * 1.1 + 1.0, z), V3(w * q + 0.1, 0.12, dp * q + 0.1), c, 3) }; k.bar(V3(x, y + 5, z), V3(x, y + 14, z), 0.12, V3(0.5, 0.5, 0.55)); k.put(.sphere, V3(x, y + 14, z), V3(repeating: 0.32), V3(2.6, 0.12, 0.05), 10)
            case 1: k.bar(V3(x, y, z), V3(x, y + 1.2, z), w * 0.42, wall * 1.6); k.put(.sphere, V3(x, y + 1.2, z), V3(w * 0.4, w * 0.36, w * 0.4), V3(0.25, 0.55, 0.75), 4); for j in 0..<12 { let a = Float(j) / 12 * 2 * .pi; k.put(.sphere, V3(x + cos(a) * w * 0.43, y + 1.2, z + sin(a) * w * 0.43), V3(repeating: 0.18), c, 10) }
            default: k.box(V3(x, y + 1.2, z), V3(w, 5, dp), V3(0.22, 0.45, 0.65), 4, Quat(angle: 0.35, axis: V3(1, 0, 0))); k.bar(V3(x - w * 0.3, y + 2, z), V3(x - w * 0.3, y + 9, z), 0.08, V3(0.5, 0.5, 0.55)); k.put(.sphere, V3(x - w * 0.3, y + 9, z), V3(repeating: 0.26), V3(2.6, 0.12, 0.05), 10)
            }
            // Bildschirm mit laufendem Muster
            k.box(V3(x, 11, z + 4.9), V3(5.4, 7.4, 0.4), V3(0.03, 0.03, 0.05)); k.box(V3(x, 11, z + 5.15), V3(5.0, 7.0, 0.06), c, 11)
            k.box(V3(x, 1.3, z + 4.7), V3(5, 2.2, 0.2), V3(1.1, 0.85, 0.55), 3); k.box(V3(x, 2.8, z + 5.3), V3(5.8, 0.2, 1.8), c * 0.5, 2)
        }
        k.box(V3(-5.2, 17, -2), V3(7, 2.4, 2.4), V3(0.3, 0.5, 0.65), 4); k.box(V3(-5.2, 18.3, -2), V3(7, 0.25, 2.7), Self.snow, 6); k.box(V3(-5.2, 15.7, -2), V3(7, 0.2, 2.6), neon[0], 3); lamps.append(k.at(V3(0, 4, 9)))
    }
}
