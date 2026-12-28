import GameController
import CoreHaptics

/// Vibration des Controllers: kurze Stöße für Ereignisse, fortlaufendes Rattern auf Schiene, Eis und beim Boost
final class Rumble {
    private weak var pad: GCController?
    private var engine: CHHapticEngine?, nextPulse = 0.0
    private(set) var status = "kein Controller"

    func attach(_ c: GCController?) {
        guard c !== pad else { return }
        pad = c; engine?.stop(); engine = nil
        guard let c else { status = "kein Controller"; return }
        guard let e = c.haptics?.createEngine(withLocality: .default) else { status = "Controller ohne Vibration"; return }
        e.resetHandler = { [weak e] in try? e?.start() }
        do { try e.start(); engine = e; status = "bereit" } catch { status = "Fehler: \(error)" }
    }
    @discardableResult
    func pulse(_ strength: Float, _ sharp: Float, _ dur: Double) -> Bool {
        guard let engine, strength > 0.02 else { return false }
        do {
            let ev = CHHapticEvent(eventType: .hapticContinuous, parameters: [CHHapticEventParameter(parameterID: .hapticIntensity, value: min(strength, 1)), CHHapticEventParameter(parameterID: .hapticSharpness, value: sharp)], relativeTime: 0, duration: dur)
            try engine.makePlayer(with: CHHapticPattern(events: [ev], parameters: [])).start(atTime: CHHapticTimeImmediate); return true
        } catch { status = "Fehler: \(error)"; try? engine.start(); return false }
    }
    func event(_ e: GameEvent, _ g: Game) {
        guard !g.demoMode, g.phase == .race else { return }
        switch e {
        case .land(let i): pulse(0.25 + i * 0.07, 0.3, 0.14)
        case .sketchy: pulse(0.8, 0.5, 0.3)
        case .splash: pulse(0.9, 0.2, 0.4)
        case .shortcut: pulse(0.5, 0.5, 0.2)
        case .slideStart: pulse(1, 0.2, 1.5)
        case .buried: pulse(1, 0.3, 0.8)
        case .boing: pulse(0.6, 0.2, 0.2)
        case .thunder(let m): pulse(0.9 * smooth(220, 20, m), 0.4, 0.35)
        case .burn: pulse(0.9, 0.8, 0.35)
        case .crash: pulse(1, 0.4, 0.6)
        case .scrape(let v): pulse(0.2 + v * 0.07, 0.8, 0.12)
        case .railOn: pulse(0.7, 1, 0.1)
        case .perfect: pulse(0.6, 0.8, 0.22)
        case .uberReady, .letter: pulse(0.5, 0.9, 0.25)
        case .avalanche: pulse(1, 0.2, 1.2)
        default: break
        }
    }
    func update(_ g: Game, now: Double) {
        guard engine != nil, !g.demoMode, g.phase == .race, now >= nextPulse else { return }
        let r = g.player; var l: Float = 0, s: Float = 0.3
        if r.mode == .rail { l = 0.42; s = 1 }
        else if r.mode == .ground { l = max(r.boosting ? 0.24 : 0, r.ice * 0.16, abs(r.steerS) * smooth(12, 40, r.speed) * 0.14) }
        if g.slide.on && !g.slide.over { let k = 0.75 * smooth(75, 5, g.slide.gap); if k > l { l = k; s = 0.1 } }
        if l > 0.04 { pulse(l, s, 0.13) }
        nextPulse = now + 0.1
    }
}
