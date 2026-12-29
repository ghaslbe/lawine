import AppKit
import Metal

func fmtTime(_ t: Float) -> String { String(format: Language.english ? "%d:%02d.%02d" : "%d:%02d,%02d", Int(t) / 60, Int(t) % 60, Int(t * 100) % 100) }
func fmtNum(_ n: Int) -> String { let f = NumberFormatter(); f.numberStyle = .decimal; f.locale = Locale(identifier: tr("de_DE", "en_US")); return f.string(from: n as NSNumber)! }

/// HUD per CoreGraphics in eine Textur; virtuelle Höhe 900 Punkte
final class HUD {
    private var ctx: CGContext!, texs: [MTLTexture] = [], n = 0, w = 0, h = 0
    private let cyan = NSColor(srgbRed: 0.25, green: 0.88, blue: 1, alpha: 1), orange = NSColor(srgbRed: 1, green: 0.48, blue: 0.08, alpha: 1)
    private let panel = NSColor(srgbRed: 0.03, green: 0.07, blue: 0.14, alpha: 0.78)
    private var shownScore: Float = 0
    var W: CGFloat = 1600
    let H: CGFloat = 900
    /// Link zur Projektseite unten rechts im Startmenü
    static let site = URL(string: "https://github.com/ghaslbe/lawine")!
    private var siteBox: NSRect { NSRect(x: W - 452, y: 28, width: 420, height: 46) }
    /// Mausklick in Fensterpunkten; der Bildschirm ist immer 900 Einheiten hoch
    func hitsSite(_ p: NSPoint, height: CGFloat) -> Bool { let k = H / max(height, 1); return siteBox.contains(NSPoint(x: p.x * k, y: p.y * k)) }

    private var fonts: [CGFloat: NSFont] = [:]
    func font(_ s0: CGFloat, italic: Bool = true) -> NSFont {
        let s = (s0 * 4).rounded() / 4, key = italic ? s : -s
        if let f = fonts[key] { return f }
        let f = makeFont(s, italic); fonts[key] = f; return f
    }
    private func makeFont(_ s: CGFloat, _ italic: Bool) -> NSFont {
        let f = NSFont.systemFont(ofSize: s, weight: .black)
        return italic ? NSFont(descriptor: f.fontDescriptor, textTransform: AffineTransform(m11: 1, m12: 0, m21: 0.2, m22: 1, tX: 0, tY: 0)) ?? f : f
    }
    private func text(_ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ c: NSColor = .white, align: CGFloat = 0, italic: Bool = true, alpha: CGFloat = 1) {
        guard alpha > 0.01 else { return }
        // versetzte Kopie statt weichem Schatten: deutlich billiger
        let f = font(size, italic: italic), al = alpha * c.alphaComponent, o = max(1.5, size * 0.045)
        let a = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: c.withAlphaComponent(al)])
        let px = x - (align == 0 ? 0 : a.size().width * align)
        NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: NSColor.black.withAlphaComponent(0.5 * al)]).draw(at: NSPoint(x: px + o * 0.6, y: y - o))
        a.draw(at: NSPoint(x: px, y: y))
    }
    private func slab(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: NSColor) {
        let k = h * 0.2, p = NSBezierPath(); p.move(to: NSPoint(x: x, y: y)); p.line(to: NSPoint(x: x + w, y: y)); p.line(to: NSPoint(x: x + w + k, y: y + h)); p.line(to: NSPoint(x: x + k, y: y + h)); p.close()
        c.setFill(); p.fill()
    }

    func render(_ g: Game, dev: MTLDevice, width: Int, height: Int) -> MTLTexture {
        let nh = min(height, 1100), nw = width * nh / max(height, 1)
        if nw != w || nh != h {
            w = nw; h = nh
            ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: w, height: h, mipmapped: false); d.usage = .shaderRead
            texs = (0..<4).map { _ in dev.makeTexture(descriptor: d)! }
        }
        ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.saveGState(); let s = CGFloat(h) / H; ctx.scaleBy(x: s, y: s); W = CGFloat(w) / s
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        paint(g)
        NSGraphicsContext.restoreGraphicsState(); ctx.restoreGState()
        n = (n + 1) % texs.count
        texs[n].replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: ctx.data!, bytesPerRow: w * 4)
        return texs[n]
    }

    // MARK: Textanimation
    /// schießt über das Ziel hinaus und federt zurück
    private func back(_ t: Float) -> CGFloat { let x = clamp(t, 0, 1) - 1; return CGFloat(1 + 2.7 * x * x * x + 1.7 * x * x) }
    private func out(_ t: Float) -> CGFloat { let x = 1 - clamp(t, 0, 1); return CGFloat(1 - x * x * x) }
    /// knallt aus der Vergrößerung herein
    private func slam(_ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ c: NSColor = .white, t: Float, align: CGFloat = 0.5, from: CGFloat = 1.9, alpha: CGFloat = 1) {
        guard t > 0 else { return }
        let z = 1 + (from - 1) * (1 - back(t / 0.28))
        text(s, x, y - size * (z - 1) * 0.5, size * z, c, align: align, alpha: alpha * out(t / 0.12))
    }
    /// Buchstaben kommen nacheinander herein
    private func letters(_ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ c: NSColor = .white, t: Float, align: CGFloat = 0, step: Float = 0.022, rise: CGFloat = 0.7, alpha: CGFloat = 1) {
        let a = NSAttributedString(string: s, attributes: [.font: font(size)])
        if t > step * Float(s.count) + 0.3 { text(s, x, y, size, c, align: align, alpha: alpha); return }
        let x0 = x - a.size().width * align
        for (i, ch) in s.enumerated() {
            let u = t - Float(i) * step; guard u > 0, ch != " " else { continue }
            let dx = i == 0 ? 0 : a.attributedSubstring(from: NSRange(location: 0, length: String(s.prefix(i)).utf16.count)).size().width
            text(String(ch), x0 + dx + (1 - out(u / 0.2)) * size * 0.8, y - (1 - back(u / 0.26)) * size * rise, size, c, alpha: alpha * out(u / 0.12))
        }
    }
    /// Balken mit weichen Enden, wischt von der Mitte auf
    private func strip(_ y: CGFloat, _ h: CGFloat, _ w: CGFloat, _ k: CGFloat, _ c: NSColor) {
        guard k > 0.01 else { return }
        let r = NSRect(x: W / 2 - w * k / 2, y: y, width: w * k, height: h)
        NSGradient(colorsAndLocations: (c.withAlphaComponent(0), 0), (c, 0.22), (c, 0.78), (c.withAlphaComponent(0), 1))!.draw(in: r, angle: 0)
    }
    /// Bauchbinde links unten: Strich wächst, Zeilen fahren versetzt ein
    private func lowerThird(_ a: String, _ b: String, t: Float, until: Float) {
        guard t > 0, t < until else { return }
        let o = 1 - out((t - until + 0.3) / 0.3) * (t > until - 0.3 ? 1 : 0), dx = -(1 - o) * 80
        NSGradient(starting: NSColor.black.withAlphaComponent(0.55 * o), ending: .clear)!.draw(in: NSRect(x: 0, y: 180, width: W * 0.5, height: 190), angle: 0)
        cyan.withAlphaComponent(o).setFill(); let h = 130 * out(t / 0.3); NSRect(x: 70 + dx, y: 340 - h, width: 6, height: h).fill()
        letters(a, 94 + dx, 270, 58, t: t - 0.12, alpha: o); letters(b, 90 + dx, 216, 34, cyan, t: t - 0.32, step: 0.012, alpha: o)
    }

    /// Vorführmodus: Hinweis und die Tasten, die der Autopilot gerade drückt
    private func demo(_ g: Game) {
        let c = g.demoKeys, r = g.player
        text(tr("DEMO  –  TASTE DRÜCKEN", "DEMO  –  PRESS ANY KEY"), W / 2, 6, 22, align: 0.5, alpha: CGFloat(0.6 + 0.4 * sin(g.time * 4)))
        func cap(_ s: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ on: Bool) {
            let b = NSBezierPath(roundedRect: NSRect(x: x, y: y - (on ? 2 : 0), width: w, height: 38), xRadius: 7, yRadius: 7)
            (on ? orange : panel).setFill(); b.fill(); NSColor.white.withAlphaComponent(on ? 0.9 : 0.25).setStroke(); b.lineWidth = 1.5; b.stroke()
            text(s, x + w / 2, y + 7, 18, on ? .white : NSColor.white.withAlphaComponent(0.55), align: 0.5, italic: false)
        }
        let x = W - 470, y: CGFloat = 40
        cap("↑", x + 44, y + 44, 40, c.pitch > 0.3); cap("←", x, y, 40, c.steer < -0.35); cap("↓", x + 44, y, 40, c.pitch < -0.3); cap("→", x + 88, y, 40, c.steer > 0.35)
        cap(tr("LEERTASTE", "SPACE"), x - 150, y, 136, c.jump); cap("SHIFT", x - 150, y + 44, 80, c.boost || c.uber)
        for (i, k) in ["J", "K", "L", "I"].enumerated() { cap(k, x - 334 + CGFloat(i) * 44, y, 40, r.mode == .air && grabKeys[c.grab] & (1 << i) != 0) }
    }

    private func paint(_ g: Game) {
        defer { if g.demoMode { demo(g) }; if g.splash > 0 { splash(g) } }
        switch g.phase {
        case .title: title(g)
        case _ where g.veil > 0.01 && g.phase == .race: NSColor(srgbRed: 0.94, green: 0.97, blue: 1, alpha: CGFloat(g.veil)).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill(); racing(g)
        case .finished: race(g); results(g)
        case .paused:
            race(g); text(tr("PAUSE", "PAUSED"), W / 2, 500, 110, align: 0.5)
            for (i, n) in [tr("WEITERFAHREN", "RESUME"), tr("NEU STARTEN", "RESTART"), tr("HAUPTMENÜ", "MAIN MENU")].enumerated() {
                let on = i == g.pauseItem; text(on ? "›  \(n)  ‹" : n, W / 2, 420 - CGFloat(i) * 58, on ? 46 : 36, on ? orange : NSColor.white, align: 0.5)
            }
            text(tr("↑ ↓: wählen    Enter: bestätigen    Esc: weiter    M: Musik    N: nächstes Lied    Cmd+Q: beenden", "↑ ↓: choose    Enter: confirm    Esc: resume    M: music    N: next song    Cmd+Q: quit"), W / 2, 240, 22, cyan, align: 0.5, italic: false)
        case .countdown:
            race(g); lowerThird((g.tour?.name ?? g.course.track.name).uppercased(), g.tour != nil ? tr("ETAPPE", "STAGE") + " 1/\(g.tour!.legs.count)  ·  \(g.course.track.name.uppercased())" : "\(km(g.course.track)) KM  ·  \(g.mood.name.uppercased())  ·  \(tr("4 FAHRER", "4 RIDERS"))", t: g.phaseT, until: 9)
            let c = Int(ceil(g.count)); if c <= 3 && c > 0 { let u = Float(c) - g.count; slam("\(c)", W / 2, 440, 230, orange, t: u + 0.001, from: 2.6, alpha: 1 - out((u - 0.75) / 0.25) * (u > 0.75 ? 1 : 0)) }
        case .race: racing(g)
        }
    }
    private func racing(_ g: Game) {
        race(g)
        let legs = g.tour?.legs.count ?? 0, info = "\(km(g.course.track)) KM  ·  \(g.mood.name.uppercased())  ·  \(tr("4 FAHRER", "4 RIDERS"))"
        if g.stage > 0 { lowerThird(g.course.track.name.uppercased(), tr("ETAPPE", "STAGE") + " \(g.stage + 1)/\(legs)  ·  " + info, t: g.stageT, until: 4.4) }
        else { lowerThird((g.tour?.name ?? g.course.track.name).uppercased(), legs > 0 ? tr("ETAPPE", "STAGE") + " 1/\(legs)  ·  \(g.course.track.name.uppercased())" : info, t: g.phaseT + 3.2, until: 4.4) }
        if g.clock < 1 { slam(tr("LOS!", "GO!"), W / 2, 450, 190, cyan, t: g.clock + 0.01, from: 2.4, alpha: CGFloat(clamp((1 - g.clock) * 3, 0, 1))) }
        if legs > 0 {      // Fortschritt über alle Etappen
            for i in 0..<legs { slab(W / 2 - CGFloat(legs) * 38 + CGFloat(i) * 76, 886, 70, 9, i < g.stage ? orange : panel)
                if i == g.stage { slab(W / 2 - CGFloat(legs) * 38 + CGFloat(i) * 76, 886, 70 * CGFloat(clamp(g.player.d / g.course.length, 0, 1)), 9, orange) } }
        }
    }
    private lazy var cover: CGImage? = {
        let dirs = [Bundle.main.resourceURL, URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("art")]
        for u in dirs.compactMap({ $0?.appendingPathComponent("titel.jpg") }) { if let s = CGImageSourceCreateWithURL(u as CFURL, nil) { return CGImageSourceCreateImageAtIndex(s, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) } }
        return nil
    }()
    /// Titelbild: langsame Kamerafahrt, Schriftzug schlägt ein, dann Überblendung ins Menü
    private func splash(_ g: Game) {
        guard let img = cover else { g.splash = 0; return }
        let t = Game.splashTime - g.splash, a = CGFloat(clamp(g.splash / Game.splashFade, 0, 1))
        ctx.saveGState(); ctx.setAlpha(a); ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
        let iw = CGFloat(img.width), ih = CGFloat(img.height), k = max(W / iw, H / ih) * (1.09 - 0.018 * CGFloat(t)), w = iw * k, h = ih * k
        ctx.interpolationQuality = .low; ctx.draw(img, in: CGRect(x: (W - w) / 2, y: (H - h) * 0.6, width: w, height: h))
        NSGradient(starting: NSColor.black.withAlphaComponent(0.55), ending: .clear)!.draw(in: NSRect(x: 0, y: H - 380, width: W, height: 380), angle: -90)
        slam("LAWINE", W / 2, H - 235, 190, t: t - 0.7, from: 2.2)
        let r = out((t - 1.15) / 0.4); orange.setFill(); NSRect(x: W / 2 - 340 * r, y: H - 246, width: 680 * r, height: 7).fill()
        text(tr("15 STRECKEN. EIN BERG, DER NICHT SCHLÄFT.", "15 TRACKS. ONE MOUNTAIN THAT NEVER SLEEPS."), W / 2, H - 298, 28, align: 0.5, alpha: out((t - 1.5) / 0.4))
        NSColor.black.withAlphaComponent(1 - out(t / 0.5)).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
        ctx.endTransparencyLayer(); ctx.restoreGState()
    }
    private func title(_ g: Game) {
        let t = g.phaseT, la = out((t - 1.8) / 0.3), b = siteBox
        slab(b.minX, b.minY, b.width, b.height, panel.withAlphaComponent(0.75 * la)); slab(b.minX - 6, b.minY, 6, b.height, orange.withAlphaComponent(la))
        text("H", b.minX + 20, b.minY + 13, 20, orange, italic: false, alpha: la); text("github.com/ghaslbe/lawine  ↗", b.minX + 50, b.minY + 13, 20, italic: false, alpha: la)
        NSGradient(starting: NSColor.black.withAlphaComponent(0.66 * out(t / 0.5)), ending: .clear)!.draw(in: NSRect(x: 0, y: 0, width: W * 0.64, height: H), angle: 0)
        slam("LAWINE", 78, 670, 170, t: t - 0.25, align: 0, from: 1.5)
        cyan.setFill(); NSRect(x: 90, y: 666, width: 610 * out((t - 0.6) / 0.45), height: 5).fill()
        text(tr("Snowboarden. Nativ für den Mac.", "Snowboarding. Native on the Mac."), 90 - (1 - out((t - 0.85) / 0.35)) * 40, 620, 30, italic: false, alpha: out((t - 0.85) / 0.35))
        // Streckenwahl
        var y: CGFloat = 560; let row: CGFloat = 30
        let shown = 8, first = max(0, min(g.trackIndex - 4, Game.entries - shown))      // Liste rollt mit der Auswahl mit
        if first > 0 { text("▲", 366, y + 3, 15, cyan, align: 0.5, italic: false) }
        let menu = Track.all.map { (name: $0.name, info: $0.info, level: $0.level, length: $0.length, legs: 1) } + Tour.all.map { (name: $0.name, info: $0.info, level: $0.level, length: $0.length, legs: $0.legs.count) }
        for (n, trk) in menu.enumerated().dropFirst(first).prefix(shown) {
            let i = n, sel = i == g.trackIndex, u = out((t - 1.0 - Float(i - first) * 0.08) / 0.3), grow = sel ? out(g.trackT / 0.22) : 0, h: CGFloat = sel ? row + 50 * grow : row, dx = -(1 - u) * 90 + 16 * grow
            y -= h
            slab(84 + dx, y, 560, h - 6, (sel ? NSColor(srgbRed: 0.05, green: 0.16, blue: 0.27, alpha: 0.9) : panel).withAlphaComponent((sel ? 0.92 : 0.6) * u))
            if sel { slab(78 + dx, y, 7, h - 6, orange) }
            if trk.legs > 1 { slab(84 + dx, y, 5, h - 6, cyan.withAlphaComponent(u)) }
            text((trk.legs > 1 ? "\(trk.legs)× " : "") + trk.name.uppercased(), 108 + dx + (h - row) * 0.15, y + h - 29 - 7 * grow, 19 + 9 * grow, sel ? orange : .white, alpha: u)
            text(String(repeating: "◆", count: trk.level) + String(repeating: "◇", count: 3 - trk.level), 640 + dx, y + h - 28, 16, cyan, align: 1, italic: false, alpha: u)
            if sel {
                text("\(dec(trk.length / 1000)) km  ·  \(trk.info)", 112 + dx, y + 27, 19, italic: false, alpha: grow * u)
                text(g.loading ? tr("Strecke wird gebaut …", "Building track …") : tr("Bestzeit  ", "Best time  ") + (g.best.map(fmtTime) ?? "–"), 110 + dx, y + 5, 18, cyan, italic: false, alpha: grow * u)
            }
        }
        if first + shown < Game.entries { text("▼  \(Game.entries - first - shown)", 366, y - 19, 15, cyan, align: 0.5, italic: false) }
        let a = out((t - 1.4) / 0.3)
        text(tr("LICHT", "LIGHT"), 90, y - 42, 19, cyan, alpha: a); text("‹", 166 - CGFloat(sin(g.time * 5)) * 3, y - 47, 30, cyan, alpha: a)
        letters(g.mood.name.uppercased(), 188, y - 46, 28, t: min(t - 1.4, g.moodT)); text("›", 206 + size(g.mood.name.uppercased(), 28) + CGFloat(sin(g.time * 5)) * 3, y - 47, 30, cyan, alpha: a)
        text(tr("MUSIK", "MUSIC"), 90, y - 78, 19, cyan, alpha: a)
        let nm = g.musicName.count > 30 ? g.musicName.prefix(29) + "…" : Substring(g.musicName)
        letters(String(nm), 188, y - 81, 24, t: min(t - 1.4, g.musicT), step: 0.012); text(tr("T: wechseln    X: Zufall an/aus", "T: change    X: shuffle on/off"), 206 + size(String(nm), 24), y - 77, 17, cyan, italic: false, alpha: a)
        text(tr("ENTER – STARTEN", "ENTER – START"), 90, y - 122, 34, orange, alpha: out((t - 1.6) / 0.3) * CGFloat(0.7 + 0.3 * sin(g.time * 4)))
        text(g.pad == .nintendo ? tr("X – VORFÜHRUNG", "X – DEMO") : g.pad == .single ? tr("KNOPF OBEN – VORFÜHRUNG", "TOP BUTTON – DEMO") : g.pad != nil ? tr("DREIECK – VORFÜHRUNG", "TRIANGLE – DEMO") : tr("F – VORFÜHRUNG", "F – DEMO"), 470, y - 118, 24, cyan, alpha: out((t - 1.7) / 0.3))
        let sw = g.pad == .nintendo, one = g.pad == .single
        let kJump = sw ? "B" : one ? tr("Knopf unten", "Bottom button") : tr("Kreuz", "Cross"), kPause = sw || one ? "+ / −" : "Options"
        let pad = [("Stick", tr("Lenken, Hocke, Bremsen; in der Luft Spins und Flips. \(kJump): Sprung", "Steer, tuck, brake; spins and flips in the air. \(kJump): jump")),
                   (sw ? "L R ZL ZR" : one ? "SL SR" : "L1 R1 L2 R2", tr("     Grabs, je zwei zusammen: weitere Griffe", "     Grabs, two together: more grabs")),
                   (sw ? "Y" : one ? tr("Links", "Left") : tr("Quadrat", "Square"), tr("Boost   ·   mit Grab: Über-Trick bei voller Leiste", "Boost   ·   with a grab: uber trick when the bar is full")),
                   (sw ? "X" : one ? tr("Oben", "Top") : tr("Dreieck", "Triangle"), tr("Zurück auf die Piste   ·   \(kPause): Pause", "Back on track   ·   \(kPause): pause"))]
        let k = g.pad != nil ? pad : [("↑ ↓  ← →", tr("Strecke und Licht wählen; auf der Piste lenken, Hocke, Bremsen, Spins, Flips", "Choose track and light; on the slope: steer, tuck, brake, spins, flips")), (tr("Leertaste", "Space"), tr("Halten und loslassen: Sprung. Dabei lenken: Drehung vorspannen", "Hold and release to jump. Steer while holding to pre-wind a spin")),
                 ("Shift", tr("Boost   ·   J K L I: Grabs, je zwei zusammen: weitere Griffe   ·   Shift + Grab: Über-Trick", "Boost   ·   J K L I: grabs, two together: more grabs   ·   Shift + grab: uber trick")), ("R P M N V G C", tr("      Zurücksetzen, Pause, Musik, nächstes Lied, Ansager an/aus, Sprache: English, Blick zurück", "      Reset, pause, music, next song, announcer on/off, language: Deutsch, look back"))]
        for (i, r) in k.enumerated() {
            let yy = 118 - CGFloat(i) * 28, u = out((t - 1.8 - Float(i) * 0.06) / 0.3), dx = -(1 - u) * 60
            text(r.0, 90 + dx, yy, 17, cyan, italic: false, alpha: u); text(r.1, 205 + dx, yy, 17, italic: false, alpha: u)
        }
    }
    private func km(_ t: Track) -> String { dec(t.length / 1000) }
    private func size(_ s: String, _ z: CGFloat) -> CGFloat { NSAttributedString(string: s, attributes: [.font: font(z)]).size().width }
    private func race(_ g: Game) {
        let r = g.player
        slab(30, 780, 170, 90, panel); slab(24, 780, 7, 90, orange)
        let green = NSColor(srgbRed: 0.35, green: 1, blue: 0.45, alpha: 1), pl = g.phase == .finished ? g.finalPlace : g.place
        slam("\(pl)", 60, 775, 82, pl == 1 ? green : pl == 4 ? orange : .white, t: g.placeT + 0.02, align: 0, from: 1.7)
        text("/4", 122, 790, 42)
        shownScore += (Float(r.score) - shownScore) * 0.2
        slab(30, 722, 250, 46, panel); text(tr("PUNKTE", "SCORE"), 46, 734, 17, cyan); text(fmtNum(Int(shownScore.rounded())), 278, 727, 30, align: 1)
        slab(W - 270, 812, 230, 58, panel); text(fmtTime(g.clock), W - 50, 818, 40, align: 1)
        // Fortschritt
        if g.slide.on && !g.slide.over {      // Abstand zur Lawine
            let k = CGFloat(clamp(g.slide.gap / 100, 0, 1)), hot = k < 0.3, x = W / 2 - 210, col = hot ? NSColor(srgbRed: 1, green: 0.16, blue: 0.1, alpha: 1) : cyan, pulse = hot ? CGFloat(0.65 + 0.35 * sin(g.time * 14)) : 1
            slab(x, 786, 420, 34, panel); slab(x + 6, 791, max(8, 408 * (1 - k)), 24, col.withAlphaComponent(0.75 * pulse))
            text(tr("LAWINE", "AVALANCHE"), x + 20, 792, 20); text("\(Int(max(g.slide.gap, 0))) m", x + 400, 792, 20, align: 1)
        }
        if g.guide.show > 0.02 {      // neben der Piste: Pfeil zurück zur Strecke
            let a = CGFloat(g.guide.show), p = NSBezierPath(), pulse = 1 + 0.07 * CGFloat(sin(g.time * 7))
            for (i, q) in [(0, 58), (50, 2), (20, 2), (20, -48), (-20, -48), (-20, 2), (-50, 2)].enumerated() { let v = NSPoint(x: CGFloat(q.0) * pulse, y: CGFloat(q.1) * pulse); if i == 0 { p.move(to: v) } else { p.line(to: v) } }
            p.close(); p.lineJoinStyle = .round
            var m = AffineTransform(translationByX: W / 2, byY: 690); m.rotate(byRadians: -CGFloat(g.guide.angle)); p.transform(using: m)
            NSColor.black.withAlphaComponent(0.55 * a).setStroke(); p.lineWidth = 12; p.stroke(); orange.withAlphaComponent(a).setFill(); p.fill()
            NSColor.white.withAlphaComponent(a).setStroke(); p.lineWidth = 3; p.stroke()
            slab(W / 2 - 130, 590, 254, 36, NSColor.black.withAlphaComponent(0.45 * a)); text(tr("ZUR PISTE", "BACK TO THE RUN"), W / 2, 596, 26, align: 0.5, alpha: a)
        }
        let gust = g.course.wind(g.course.time)
        if abs(gust) > 2 { let n = 1 + Int(abs(gust) / 3.4), s = String(repeating: gust > 0 ? "▶" : "◀", count: n); text(gust > 0 ? tr("BÖE  ", "GUST  ") + s : s + tr("  BÖE", "  GUST"), W / 2, 792, 26, r.mode == .air ? orange : cyan, align: 0.5, alpha: CGFloat(0.7 + 0.3 * sin(g.time * 11))) }
        // Streckenkarte: Start unten, Fahrtrichtung nach oben, damit rechts auch rechts ist
        let pts = g.course.mapLine, xs = pts.map(\.x), ys = pts.map(\.y), x0 = xs.min()!, x1 = xs.max()!, z0 = ys.min()!, z1 = ys.max()!
        let boxW: CGFloat = 190, boxH: CGFloat = 330, k = min(boxW / CGFloat(max(x1 - x0, 1)), boxH / CGFloat(max(z1 - z0, 1))), mw = CGFloat(x1 - x0) * k
        func map(_ q: V2) -> NSPoint { NSPoint(x: W - 46 - mw + CGFloat(q.x - x0) * k, y: 740 - CGFloat(q.y - z0) * k) }
        let line = NSBezierPath(); line.lineJoinStyle = .round; line.lineCapStyle = .round
        for (i, q) in pts.enumerated() { if i == 0 { line.move(to: map(q)) } else { line.line(to: map(q)) } }
        NSColor.black.withAlphaComponent(0.5).setStroke(); line.lineWidth = 11; line.stroke(); NSColor.white.withAlphaComponent(0.8).setStroke(); line.lineWidth = 3.5; line.stroke()
        let end = map(pts.last!); orange.setFill(); NSRect(x: end.x - 6, y: end.y - 6, width: 12, height: 12).fill()
        for (i, q) in g.riders.enumerated().reversed() where q.course === g.course {
            let c = outfits[i].coat, w = g.course.path.bend(V3(q.pos.x, 0, -clamp(q.d, 0, g.course.length))), m = map(V2(w.x, w.z)), s: CGFloat = i == 0 ? 9 : 6
            NSColor.white.setFill(); NSBezierPath(ovalIn: NSRect(x: m.x - s - 2, y: m.y - s - 2, width: 2 * s + 4, height: 2 * s + 4)).fill()
            NSColor(srgbRed: CGFloat(sqrt(c.x)), green: CGFloat(sqrt(c.y)), blue: CGFloat(sqrt(c.z)), alpha: 1).setFill(); NSBezierPath(ovalIn: NSRect(x: m.x - s, y: m.y - s, width: 2 * s, height: 2 * s)).fill()
        }
        // Tacho
        let cx = W - 130, cy: CGFloat = 130
        panel.setFill(); NSBezierPath(ovalIn: NSRect(x: cx - 95, y: cy - 95, width: 190, height: 190)).fill()
        let kmh = r.speed * 3.6
        for i in 0..<36 {
            let f = CGFloat(i) / 35, a = (225 - 270 * f) * .pi / 180, on = Float(f) * 200 < kmh
            (on ? (f > 0.75 ? orange : f > 0.5 ? NSColor.systemYellow : cyan) : NSColor.white.withAlphaComponent(0.14)).setStroke()
            let p = NSBezierPath(); p.lineWidth = 7; p.move(to: NSPoint(x: cx + cos(a) * 72, y: cy + sin(a) * 72)); p.line(to: NSPoint(x: cx + cos(a) * 89, y: cy + sin(a) * 89)); p.stroke()
        }
        text("\(Int(kmh))", cx, cy - 26, 60, align: 0.5); text("KM/H", cx, cy - 48, 17, cyan, align: 0.5)
        // Boost und LAWINE
        let bw: CGFloat = 330
        slab(34, 40, bw, 34, panel)
        if r.meter > 0.01 { slab(38, 45, (bw - 8) * CGFloat(r.meter), 24, r.uberReady ? orange : cyan) }
        text(r.avalanche ? tr("BOOST OHNE ENDE", "ENDLESS BOOST") : r.freeBoost > 0 ? tr("FREIER BOOST", "FREE BOOST") : r.uberReady ? tr("ÜBER-TRICKS BEREIT", "UBER TRICKS READY") : "BOOST", 52, 77, 17, r.uberReady ? orange : cyan)
        for (i, c) in uberWord.enumerated() {
            let x = 38 + CGFloat(i) * 54; let hop = i == r.letters - 1 ? CGFloat(max(0, 0.5 - g.letterT)) * 44 : 0
            let wave = r.avalanche ? CGFloat(max(0, sin(g.time * 9 - Float(i) * 0.8))) * 10 : 0; let dy = hop + wave; slab(x, 110 + dy, 46, 50, i < r.letters ? orange : panel)
            text(String(c), x + 28, 112 + dy, 36, i < r.letters ? .white : NSColor.white.withAlphaComponent(0.3), align: 0.5)
        }
        // Sprungkraft beim Aufladen; Zeiger zeigt die vorgespannte Drehung
        if r.charge > 0.02 && (r.mode == .ground || r.mode == .rail) {
            let x = W / 2 - 130; slab(x, 92, 260, 26, panel)
            for i in 0..<20 where Float(i) / 20 < r.charge { slab(x + 5 + CGFloat(i) * 12.6, 96, 9.5, 18, i > 15 ? orange : i > 9 ? .systemYellow : cyan) }
            text(tr("SPRUNG", "JUMP"), W / 2, 120, 17, cyan, align: 0.5)
            if abs(r.prewind) > 0.2 { let l = r.prewind < 0, n = 1 + Int(abs(r.prewind) * 2.4); text(String(repeating: l ? "‹" : "›", count: n), W / 2 + (l ? -165 : 172), 82, 40, orange, align: 0.5) }
        }
        // Tricks: Balken wischt auf, Name läuft ein, Punkte zählen hoch
        if g.phase == .finished { return }
        if g.popupT < 2.2 {
            let t = g.popupT, a = CGFloat(clamp((2.2 - t) * 4, 0, 1)), w = max(520, CGFloat(g.popup.count) * 30 + 200)
            strip(140, 108, w, out(t / 0.22), panel.withAlphaComponent(0.78 * a))
            cyan.withAlphaComponent(a).setFill(); let lw = w * 0.5 * out((t - 0.05) / 0.35); NSRect(x: W / 2 - lw / 2, y: 248, width: lw, height: 3).fill()
            letters(g.popup.uppercased(), W / 2, 198, 36, t: t - 0.05, align: 0.5, step: 0.016, alpha: a)
            let n = Int(Float(g.popupPts) * Float(out((t - 0.12) / 0.5))) / 10 * 10, num = fmtNum(n), many = r.comboCount > 1
            text(num, W / 2 - (many ? 20 : 0), 143, 48, .systemYellow, align: many ? 1 : 0.5, alpha: a * out((t - 0.1) / 0.1))
            if many { slam("×\(r.multiplier)", W / 2 + 10, 143, 52, orange, t: t - 0.45, align: 0, from: 2.4, alpha: a) }
        }
        if g.bannerT < 1.7 {
            let t = g.bannerT, x = t > 1.45 ? out((t - 1.45) / 0.25) : 0
            strip(568, 86, CGFloat(g.banner.count) * 44 + 360, out(t / 0.18) * (1 - x), panel)
            letters(g.banner, W / 2 + x * 300, 578, 60, (g.banner.hasPrefix("PERFEKT") || g.banner.hasPrefix("PERFECT")) ? green : orange, t: t, align: 0.5, step: 0.012, alpha: 1 - x)
        }
        // Combo-Uhr
        if r.comboCount > 0 {
            let c = NSPoint(x: W / 2 - 92, y: 846), f = CGFloat(clamp(r.comboTimer / Rider.comboTime, 0, 1))
            panel.setFill(); NSBezierPath(ovalIn: NSRect(x: c.x - 24, y: c.y - 24, width: 48, height: 48)).fill()
            let p = NSBezierPath(); p.move(to: c); p.appendArc(withCenter: c, radius: 19, startAngle: 90, endAngle: 90 + 359.9 * f); p.close(); (f < 0.35 ? orange : cyan).setFill(); p.fill()
            text("×\(r.multiplier)", W / 2 - 58, 820, 46, orange); text(fmtNum(r.comboPts), W / 2 + 22, 828, 32)
        }
        // Laufender Flug: Punkte zählen live, Sterne kommen dazu
        if r.mode == .air && r.airTime > 0.5 && r.airPoints > 150 {
            let n = r.airPoints, stars = min(5, n / 2200), hot = stars >= 4 ? orange : stars >= 2 ? NSColor.systemYellow : .white
            text(fmtNum(n), W / 2, 742, 54, hot, align: 0.5)
            for i in 0..<stars { text("★", W / 2 + (CGFloat(i) - CGFloat(stars - 1) / 2) * 46, 706, 34, hot, align: 0.5, italic: false) }
            if r.style > 60 { text(tr("SPÄTE DREHUNG", "LATE SPIN") + "  +\(Int(r.style) / 10 * 10)", W / 2, 672, 25, green, align: 0.5) }
            if r.grab > 0 && r.uber == 0 && r.grabTimes[r.grab] > 0.25 {
                let n = r.heldGrabs.count, new = !r.grabSeen.contains(r.grab)
                text(grabNames[r.grab].uppercased() + (n > 1 ? "   \(n) " + tr("GRIFFE", "GRABS") + " ×" + dec(Float(n + 1) / 2) : ""), W / 2, 638, 28, cyan, align: 0.5)
                if new { text(tr("NEUER GRIFF", "NEW GRAB") + "  +\(Rider.newGrab)", W / 2, 610, 20, orange, align: 0.5) }
            }
        }
    }
    private func results(_ g: Game) {
        let t = g.phaseT, k = out(t / 0.35)
        slab(W / 2 - 380 * k, 230, 700 * k, 450, NSColor(srgbRed: 0.02, green: 0.05, blue: 0.11, alpha: 0.9))
        slam(g.finalPlace == 1 ? tr("SIEG!", "VICTORY!") : tr("PLATZ", "PLACE") + " \(g.finalPlace)", W / 2, 555, 100, orange, t: t - 0.3)
        cyan.setFill(); let lw = 520 * out((t - 0.55) / 0.4); NSRect(x: W / 2 + 20 - lw / 2, y: 545, width: lw, height: 4).fill()
        let rows = [(tr("Zeit", "Time"), fmtTime(g.clock) + (g.newRecord ? tr("  Rekord!", "  Record!") : "")), (tr("Punkte", "Score"), fmtNum(Int(Float(g.player.score) * Float(out((t - 0.9) / 1.0))))), ("Tricks", "\(g.player.tricksLanded)"),
                    (tr("Perfekte Landungen", "Perfect landings"), "\(g.player.perfects)"), (tr("Längster Flug", "Longest air"), dec(g.player.bestAir) + " s"), (tr("Stürze", "Crashes"), "\(g.player.crashes)")]
        if g.splits.count > 1 { text(g.splits.enumerated().map { tr("Etappe", "Stage") + " \($0.offset + 1): " + fmtTime($0.element) }.joined(separator: "     "), W / 2, 206, 24, cyan, align: 0.5, alpha: out((t - 1.3) / 0.3)) }
        for (i, r) in rows.enumerated() {
            let y = 494 - CGFloat(i) * 40, u = out((t - 0.7 - Float(i) * 0.1) / 0.3)
            text(r.0, W / 2 - 230 - (1 - u) * 80, y, 27, cyan, alpha: u); text(r.1, W / 2 + 270 + (1 - u) * 80, y, 27, align: 1, alpha: u)
        }
        text(g.demoMode ? tr("GLEICH GEHT ES WEITER", "NEXT TRACK COMING UP") : tr("ENTER – WEITER", "ENTER – CONTINUE"), W / 2, 244, 25, align: 0.5, alpha: out((t - 1.6) / 0.3) * CGFloat(0.7 + 0.3 * sin(g.time * 4)))
    }
}
