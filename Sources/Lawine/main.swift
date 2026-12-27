import AppKit
import MetalKit
import GameController
import simd
import ImageIO
import UniformTypeIdentifiers

setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments
if let l = args.firstIndex(of: "--lang"), l + 1 < args.count { Language.english = args[l + 1] == "en" }
func arg(_ n: String) -> String? { args.firstIndex(of: n).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }

func savePNG(_ t: MTLTexture, _ path: String) {
    var b = [UInt8](repeating: 0, count: t.width * t.height * 4)
    t.getBytes(&b, bytesPerRow: t.width * 4, from: MTLRegionMake2D(0, 0, t.width, t.height), mipmapLevel: 0)
    let c = CGContext(data: &b, width: t.width, height: t.height, bitsPerComponent: 8, bytesPerRow: t.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, c.makeImage()!, nil); CGImageDestinationFinalize(d)
}

// Durchfahrtstest: Schienen dürfen keine Schanze schneiden, Schanzen müssen von allen Seiten massiv sein
if args.contains("--solidtest") {
    var bad = 0
    for ti in Track.all.indices {
        let c = Course(ti); var cuts = 0, through = 0, runs = 0
        for r in c.rails { for k in c.kickers where r.pts.contains(where: { -$0.z > k.d - k.len && -$0.z < k.d && abs($0.x - c.kickerX(k, -$0.z)) < k.halfW + 0.3 }) { cuts += 1; print("  \(Track.all[ti].name): Schiene \(Int(r.d0))-\(Int(r.d1)) schneidet Schanze \(Int(k.d))") } }
        for k in c.kickers { for off in stride(from: Float(-9), through: 9, by: 1.5) { for ang in [Float(-0.5), -0.25, 0, 0.25, 0.5] {
            let r = Rider(course: c), d0 = k.d - k.len - 14; r.place(d: d0, speed: 28)
            r.pos.x = c.kickerX(k, k.d) + off - ang * 20; r.pos.y = c.ground(r.pos.x, d0, 1e9).h; r.prevPos = r.pos; r.heading += ang; r.vel = yawDir(r.heading) * 28 + UP * r.vel.y; runs += 1
            var hit = false
            for _ in 0..<240 {
                r.step(1 / 240, Controls())
                if r.d < k.d && r.d > k.d - k.len && abs(r.pos.x - c.kickerX(k, r.d)) < k.halfW - 0.1 && r.pos.y < c.kickerY(k, r.pos.x, r.d) - 0.55 { hit = true }
            }
            if hit { through += 1 }
        } } }
        print("\(Track.all[ti].name): \(c.rails.count) Schienen, \(cuts) Überschneidungen; \(runs) Anfahrten, \(through)-mal durch eine Schanze"); bad += cuts + through
    }
    exit(bad == 0 ? 0 : 1)
}
// Eistest: gleiche Abfahrt mit und ohne Eis
if args.contains("--icetest") {
    for ti in Track.all.indices {
        let c = Course(ti); var gain: [Float] = []
        for p in c.ice {
            var v: [Float] = []
            for on in [true, false] {
                let r = Rider(course: c); r.iceOn = on; r.place(d: p.d0, speed: 24); r.pos.x = c.iceX(p, p.d0); r.pos.y = c.terrain(r.pos.x, p.d0)
                while r.d < p.d1 && r.mode != .crash { var q = Controls(); q.steer = clamp(wrapAngle(atan2(c.iceX(p, r.d + 9) - r.pos.x, 9) - r.heading) * 3, -1, 1); r.step(1 / 240, q) }
                v.append(r.speed * 3.6)
            }
            gain.append(v[0] - v[1])
            if v[0] - v[1] < 3 { print("  schwach: \(Track.all[ti].name) d=\(Int(p.d0))-\(Int(p.d1)) Rand \(p.edge) mit \(Int(v[0])) ohne \(Int(v[1])), Schanze im Weg: \(c.kickers.contains { $0.d > p.d0 && $0.d - $0.len < p.d1 && abs(c.kickerX($0, $0.d) - c.iceX(p, $0.d)) < $0.halfW + 1 }), Bande: \(c.fenceSide((p.d0 + p.d1) / 2))") }
        }
        print("\(Track.all[ti].name): \(c.ice.count) Eisflächen, Tempogewinn \(Int(gain.min() ?? 0)) bis \(Int(gain.max() ?? 0)) km/h")
    }
    exit(0)
}
// Selbsttest: Autopilot fährt das Rennen, Ergebnis als Text
if args.contains("--selftest") {
    let g = Game(track: Int(arg("--track") ?? "0")!); g.autoplay = true; g.start()
    var tricks = 0, rails = 0, letters = 0, vmax: Float = 0, air: Float = 0, lastCrash = 0
    g.onEvent = { e in
        switch e { case .trick(let n, let p): tricks += 1; print(String(format: "%6.1fs  d=%4.0f  %@ (%d)", g.clock, g.player.d, n, p)); case .railOn: rails += 1; case .letter: letters += 1; case .crash: print("  STURZ d=\(Int(g.player.d)) quer=\(g.player.pos.x - g.course.center(g.player.d)) halbeBreite=\(g.course.halfW(g.player.d)) km/h=\(Int(g.player.speed * 3.6)) Abkürzung=\(g.course.altCenter(g.player.d) != nil) Eis=\(g.player.ice)"); default: break }
    }
    while g.phase != .finished && g.clock < 300 {
        g.update(1 / 60); vmax = max(vmax, g.player.speed); if g.player.mode == .air { air += 1 / 60 }
        if g.player.crashes != lastCrash { lastCrash = g.player.crashes; print(String(format: "%6.1fs  d=%4.0f  STURZ", g.clock, g.player.d)) }
        if g.player.pos.x.isNaN { print("NaN!"); exit(1) }
    }
    print("Fertig: \(g.phase == .finished) Zeit \(fmtTime(g.clock)) Platz \(g.finalPlace) Punkte \(g.player.score) Tricks \(tricks) Rails \(rails) Buchstaben \(letters) Stürze \(g.player.crashes) vmax \(Int(vmax * 3.6)) km/h Luft \(air)s längster \(g.player.bestAir)s")
    print("Gegner:", g.rivals.map { "d=\(Int($0.d)) Stürze=\($0.crashes)" })
    exit(g.phase == .finished ? 0 : 1)
}
// Bilder: --shots ordner --at 5,12,30 --track 0-3 --mood 0-3 [--title | --demo]
if let dir = arg("--shots") {
    let dir_ = dir
    let g = Game(track: Int(arg("--track") ?? "0")!), R = try Renderer(world: g.world), hud = HUD()
    if let m = arg("--mood") { g.moodIndex = Int(m)! }; g.autoplay = true
    if args.contains("--demo") { g.autoplay = false; g.startDemo() } else if !args.contains("--title") { g.start() }
    let w = 1600, h = 900, d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: w, height: h, mipmapped: false)
    d.usage = [.renderTarget, .shaderRead]; d.storageMode = .shared
    let t = R.dev.makeTexture(descriptor: d)!
    var now: Float = 0
    for s in (arg("--at") ?? "5").split(separator: ",").compactMap({ Float($0) }) {
        var f = Frame()
        while now < s { g.update(1 / 60); f = g.frame(1 / 60); now += 1 / 60 }
        if let c = arg("--closeup").flatMap({ Int($0) }) {     // Fahrer 0-3 von vorn, hinten und der Seite
            let r = g.riders[c]
            for (k, a) in [Float(0.6), 1.9, 3.5, 5.0].enumerated() {
                let dir = yawDir(r.heading + a); f.cam = Camera(eye: r.pos + dir * 2.7 + UP * 1.35, target: r.pos + UP * 0.82, up: UP, fov: 0.75); f.focus = r.pos; f.blur = 0
                R.draw(f, to: t, wait: true); savePNG(t, "\(dir_)/c\(c)_\(Int(s * 10))_\(k).png")
            }
            print("Dreiecke Figuren:", f.list.fig.i.count / 3); continue
        }
        R.hudTex = hud.render(g, dev: R.dev, width: w, height: h)
        R.draw(f, to: t, wait: true) { print(String(format: "t=%.1f GPU %.2f ms, d=%.0f, %@", s, $0 * 1000, g.player.d, "\(g.player.mode)")) }
        savePNG(t, "\(dir)/m\(g.moodIndex)_\(Int(s * 10)).png")
    }
    usleep(100_000); exit(0)
}

final class GameView: MTKView, MTKViewDelegate {
    let game = Game()
    var renderer: Renderer!, audio: Audio!
    let hud = HUD()
    var keys = Set<UInt16>(), shift = false, last = CACurrentMediaTime(), frames = 0
    var padPrev: (a: Bool, m: Bool, l: Bool, r: Bool, u: Bool, d: Bool) = (false, false, false, false, false, false)
    var fpsT = CACurrentMediaTime(), fpsN = 0, cpuMS = 0.0

    func setup() throws {
        renderer = try Renderer(world: game.world); device = renderer.dev
        colorPixelFormat = .bgra8Unorm_srgb; framebufferOnly = true; preferredFramesPerSecond = 60; delegate = self
        if let m = arg("--mood").flatMap({ Int($0) }) { game.moodIndex = m }
        game.onWorld = { [weak self] in self?.renderer.setWorld($0) }
        let app = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("mp3"), cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("mp3")
        let snd = [Bundle.main.resourceURL?.appendingPathComponent("audio"), cwd.deletingLastPathComponent().appendingPathComponent("audio")].compactMap { $0 }
        audio = Audio(audioDir: snd.first { FileManager.default.fileExists(atPath: $0.path) }, musicDir: [app, cwd].first { FileManager.default.fileExists(atPath: $0.path) })
        game.musicName = audio.musicName
        game.onEvent = { [weak self] in self?.audio.event($0) }; game.onBeep = { [weak self] in self?.audio.beep($0) }
    }
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with e: NSEvent) {
        if e.modifierFlags.contains(.command) { super.keyDown(with: e); return }
        if e.isARepeat { return }
        if game.wake() { return }
        keys.insert(e.keyCode)
        switch e.keyCode {
        case 36, 76: game.confirm()
        case 49 where game.phase == .title || game.phase == .finished: game.confirm(); keys.remove(49)
        case 53, 35: game.pause()
        case 15: game.respawn()
        case 46: audio.music.toggle()
        case 45: audio.nextTrack(); game.musicName = audio.musicName; game.musicT = 0
        case 17 where game.phase == .title: audio.chooseMusic(e.modifierFlags.contains(.shift) ? -1 : 1); game.musicName = audio.musicName; game.musicT = 0
        case 5 where game.phase == .title: Language.toggle(); game.musicName = audio.musicName; game.moodT = 0; game.trackT = 0; game.musicT = 0; NSApp.mainMenu = (NSApp.delegate as? AppDelegate)?.makeMenu()
        case 126, 13: game.select(-1)
        case 125, 1: game.select(1)
        case 123, 0: mood(-1)
        case 124, 2: mood(1)
        default: break
        }
    }
    func mood(_ s: Int) { if game.phase == .title { game.moodIndex = (game.moodIndex + s + Mood.all.count) % Mood.all.count; game.moodT = 0 } }
    override func keyUp(with e: NSEvent) { keys.remove(e.keyCode) }
    override func flagsChanged(with e: NSEvent) { shift = e.modifierFlags.contains(.shift) }
    func releaseAll() { keys.removeAll(); shift = false; if game.phase == .race && !game.demoMode { game.pause() } }

    private func controls() -> Controls {
        func k(_ c: UInt16...) -> Bool { c.contains { keys.contains($0) } }
        var c = Controls()
        c.steer = (k(124, 2) ? 1 : 0) - (k(123, 0) ? 1 : 0); c.pitch = (k(126, 13) ? 1 : 0) - (k(125, 1) ? 1 : 0)
        c.jump = k(49); c.boost = shift
        c.grab = k(38) ? 1 : k(40) ? 2 : k(37) ? 3 : k(34) ? 4 : 0
        c.uber = shift && c.grab > 0
        if let p = GCController.current?.extendedGamepad {
            let x = p.leftThumbstick.xAxis.value + p.dpad.xAxis.value, y = p.leftThumbstick.yAxis.value + p.dpad.yAxis.value
            if abs(x) > 0.15 { c.steer = clamp(x, -1, 1) }
            if abs(y) > 0.35 { c.pitch = clamp(y, -1, 1) }
            if p.buttonA.isPressed { c.jump = true }
            if p.rightTrigger.value > 0.3 { c.boost = true }
            let g = p.buttonX.isPressed ? 1 : p.buttonB.isPressed ? 2 : p.buttonY.isPressed ? 3 : p.leftShoulder.isPressed ? 4 : 0
            if g > 0 { c.grab = g; if p.rightTrigger.value > 0.3 { c.uber = true } }
            if p.allButtons.contains(where: { $0.isPressed }) || abs(p.leftThumbstick.xAxis.value) > 0.4 || abs(p.leftThumbstick.yAxis.value) > 0.4 {
                if game.wake() { padPrev = (true, true, true, true, true, true); return Controls() }
            }
            let now = (p.buttonA.isPressed, p.buttonMenu.isPressed, p.dpad.left.isPressed, p.dpad.right.isPressed, p.dpad.up.isPressed, p.dpad.down.isPressed)
            if now.0 && !padPrev.a && (game.phase == .title || game.phase == .finished || game.phase == .paused) { game.confirm() }
            if now.1 && !padPrev.m { game.pause() }
            if now.2 && !padPrev.l { mood(-1) }; if now.3 && !padPrev.r { mood(1) }; if now.4 && !padPrev.u { game.select(-1) }; if now.5 && !padPrev.d { game.select(1) }
            padPrev = now
        }
        return c
    }
    func mtkView(_ v: MTKView, drawableSizeWillChange s: CGSize) {}
    func draw(in v: MTKView) {
        let now = CACurrentMediaTime(), dt = Float(now - last); last = now
        game.input = controls(); game.update(dt); audio.update(game)
        let f = game.frame(dt)
        let w = Int(drawableSize.width), h = Int(drawableSize.height)
        guard w > 0, h > 0 else { return }
        if frames % 2 == 0 || renderer.hudTex == nil { renderer.hudTex = hud.render(game, dev: renderer.dev, width: w, height: h) }
        frames += 1; fpsN += 1
        if args.contains("--fps") && now - fpsT > 2 { print(String(format: "FPS %.1f bei %dx%d, GPU %.1f ms, Szene %.0f %%, CPU %.1f ms", Double(fpsN) / (now - fpsT), w, h, renderer.gpuMS, renderer.scale * 100, cpuMS)); fpsT = now; fpsN = 0 }
        cpuMS += ((CACurrentMediaTime() - now) * 1000 - cpuMS) * 0.05
        guard let d = currentDrawable else { return }
        renderer.draw(f, to: d.texture, present: d)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!, view: GameView!
    func makeMenu() -> NSMenu {
        let menu = NSMenu(), item = NSMenuItem(), sub = NSMenu(); menu.addItem(item); item.submenu = sub
        let full = sub.addItem(withTitle: tr("Vollbild", "Full Screen"), action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f"); full.keyEquivalentModifierMask = [.command, .control]
        sub.addItem(withTitle: tr("Lawine beenden", "Quit Lawine"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }
    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.mainMenu = makeMenu()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 720), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Lawine"; window.collectionBehavior = .fullScreenPrimary; window.delegate = self; window.isReleasedWhenClosed = false
        view = GameView(frame: window.contentLayoutRect)
        do { try view.setup() } catch { let a = NSAlert(); a.messageText = tr("Grafik konnte nicht gestartet werden", "Could not start graphics"); a.informativeText = "\(error)"; a.runModal(); NSApp.terminate(nil); return }
        window.contentView = view; window.center(); window.makeKeyAndOrderFront(nil); window.makeFirstResponder(view); NSApp.activate(ignoringOtherApps: true)
        if args.contains("--keytest") { keyTest() }
    }
    func windowDidResignKey(_ n: Notification) { view?.releaseAll() }
    /// Tastaturtest im echten Fenster: Enter, Leertaste halten, lenken, Grab, Pause
    func keyTest() {
        func key(_ t: Double, _ c: UInt16, _ down: Bool) {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { [self] in
                let e = NSEvent.keyEvent(with: down ? .keyDown : .keyUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: c)!
                window.sendEvent(e)
            }
        }
        func log(_ t: Double, _ s: String) { DispatchQueue.main.asyncAfter(deadline: .now() + t) { [self] in let g = view.game, r = g.player
            print(String(format: "%@: %@ %@ d=%.0f lenk=%.2f spin=%.2f grab=%d", s, "\(g.phase)", "\(r.mode)", r.d, r.steerS, r.spinAcc, r.grab)) } }
        let T0 = 0.0; if args.contains("--boosttest") {      // Shift lange halten: Boost muss an und wieder aus gehen
            func sh(_ t: Double, _ on: Bool) { DispatchQueue.main.asyncAfter(deadline: .now() + t) { [self] in
                window.sendEvent(NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: on ? .shift : [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 56)!) } }
            func say(_ t: Double, _ s: String) { DispatchQueue.main.asyncAfter(deadline: .now() + t) { [self] in let p = view.game.player; print(s, "Boost:", p.boosting, "Leiste:", p.meter, "km/h:", Int(p.speed * 3.6)) } }
            key(0.3, 36, true); key(0.4, 36, false); say(5, "vorher"); sh(6.5, true); say(8, "gehalten"); sh(9.5, false); say(11.5, "losgelassen")
            DispatchQueue.main.asyncAfter(deadline: .now() + 13) { exit(0) }; return
        }
        if args.contains("--musictest") {
            let old = UserDefaults.standard.string(forKey: "musik")
            for i in 0..<6 { key(0.5 + Double(i) * 0.4, 17, true); key(0.55 + Double(i) * 0.4, 17, false)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8 + Double(i) * 0.4) { [self] in print("  T:", view.audio.status) } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) { UserDefaults.standard.set(old, forKey: "musik"); exit(0) }; return
        }
        if args.contains("--langtest") {      // G schaltet um und wieder zurück, gespeicherte Wahl bleibt erhalten
            let old = UserDefaults.standard.string(forKey: "sprache")
            for i in 0..<3 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6 + Double(i) * 0.6) { [self] in print("  Sprache:", Language.english ? "en" : "de", view.game.course.track.name, "|", NSApp.mainMenu?.items.first?.submenu?.items.last?.title ?? "-") }
                if i < 2 { key(0.8 + Double(i) * 0.6, 5, true); key(0.85 + Double(i) * 0.6, 5, false) } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { UserDefaults.standard.set(old, forKey: "sprache"); exit(0) }; return
        }
        if args.contains("--demotest") {
            view.game.idle = Game.demoDelay - 1
            log(0.5, "Titel im Leerlauf"); log(3, "Demo?"); DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [self] in print("  Demo aktiv:", view.game.demoMode) }
            key(9, 49, true); key(9.1, 49, false); log(9.3, "nach Tastendruck"); DispatchQueue.main.asyncAfter(deadline: .now() + 9.5) { [self] in print("  Demo aktiv:", view.game.demoMode); exit(0) }; return
        }
        if args.contains("--menu") { key(0.3, 125, true); key(0.35, 125, false) }; _ = T0
        log(1, "Titel"); DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [self] in print("  Strecke:", view.game.course.track.name, "lädt:", view.game.loading) }; key(1.2, 36, true); key(1.3, 36, false); log(1.5, "nach Enter")
        log(5.5, "Rennen"); key(5.6, 49, true); log(6.1, "Leertaste gehalten"); key(6.3, 49, false); key(6.35, 124, true); key(6.4, 38, true); log(6.8, "Sprung+rechts+J")
        key(6.9, 38, false); key(7.0, 124, false); key(7.6, 123, true); log(8.0, "links"); key(8.1, 123, false); key(8.3, 35, true); log(8.5, "Pause"); key(8.6, 36, true); log(8.8, "weiter")
        func shiftKey(_ t: Double, _ on: Bool) { DispatchQueue.main.asyncAfter(deadline: .now() + t) { [self] in
            window.sendEvent(NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: on ? .shift : [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 56)!) } }
        shiftKey(8.9, true); log(9.2, "Shift"); DispatchQueue.main.asyncAfter(deadline: .now() + 9.2) { [self] in print("  Boost an:", view.game.player.boosting) }; shiftKey(9.3, false)
        key(9.4, 45, true); key(9.5, 49, true); key(9.5, 123, true); key(10.1, 49, false); key(10.12, 123, false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 10.0) { [self] in print("  Vorspannung:", view.game.player.prewind) }; log(10.3, "Sprung mit Vorspannung")
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { print("Audio läuft:", self.view.audio.status); exit(0) }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
}
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate; app.setActivationPolicy(.regular); app.run()
