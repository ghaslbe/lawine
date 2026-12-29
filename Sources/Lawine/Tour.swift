import Foundation
import simd

/// Wetter auf einem Stück der Etappe; from/to als Anteil der Länge
struct Weather { var fog: Float = 0, snow: Float = 0, from: Float = 0, to: Float = 1 }

/// Eine Etappe: welche Strecke, in welchem Licht, wie eisig, wie bewaldet und mit welchem Wetter
struct Leg {
    var track: Int, mood: Int, ice: Float = 0, forest: Float = 1, weather: [Weather] = []
    func weather(_ u: Float) -> V2 {
        weather.reduce(V2()) { let k = ($1.from <= 0 ? 1 : smooth($1.from - 0.04, $1.from + 0.04, u)) * ($1.to >= 1 ? 1 : 1 - smooth($1.to - 0.04, $1.to + 0.04, u)); return simd_max($0, V2($1.fog, $1.snow) * k) }
    }
}

/// Langes Rennen über mehrere Strecken mit einer einzigen Uhr. Neue Rennen: einfach hier eintragen.
struct Tour {
    var key: String, de: (name: String, info: String), en: (name: String, info: String), level: Int, legs: [Leg]
    var name: String { Language.english ? en.name : de.name }
    var info: String { Language.english ? en.info : de.info }
    var length: Float { legs.reduce(0) { $0 + Track.all[$1.track].length } + Float(legs.count - 1) * Course.exitRun }
    static let all: [Tour] = [
        Tour(key: "gipfel", de: ("Gipfelabfahrt", "Vom blanken Eis durch Nebel in den tiefen Wald"), en: ("Summit Descent", "From sheer ice through fog into the deep forest"), level: 2, legs: [
            Leg(track: 2, mood: 5, ice: 1),
            Leg(track: 14, mood: 12, weather: [Weather(fog: 1, from: 0.38, to: 0.62)]),
            Leg(track: 6, mood: 0, forest: 1.6, weather: [Weather(fog: 0.25, snow: 1, from: 0.3, to: 0.8)])]),
        Tour(key: "hoelle", de: ("Höllenritt", "Über den Grat, durch die Geistermine in den Vulkan"), en: ("Hell Ride", "Over the ridge, through the ghost mine, into the volcano"), level: 3, legs: [
            Leg(track: 3, mood: 1, ice: 0.6, weather: [Weather(fog: 0.2, snow: 1, from: 0, to: 0.45)]),
            Leg(track: 9, mood: 7, weather: [Weather(fog: 0.8, from: 0.45, to: 0.8)]),
            Leg(track: 4, mood: 4)]),
        Tour(key: "fruehling", de: ("Vom Eis in den Frühling", "Eismeer, weite Hänge, Kirschblüten"), en: ("Ice to Spring", "Frozen sea, wide slopes, cherry blossom"), level: 2, legs: [
            Leg(track: 10, mood: 8, ice: 0.5, weather: [Weather(fog: 0.3, snow: 1, from: 0.4, to: 1)]),
            Leg(track: 7, mood: 0, forest: 1.3, weather: [Weather(fog: 1, from: 0.25, to: 0.5)]),
            Leg(track: 12, mood: 10)])]
}

extension Course {
    /// So weit hinter dem Zieltor liegt der Übergang auf die nächste Etappe
    static let exitRun: Float = 120
    var exitD: Float { length + Self.exitRun }
    /// Seitlicher Versatz der Ausfahrt vor dem Ziel
    func exitShift(_ d: Float) -> Float { exitSide == 0 ? 0 : exitSide * (track.halfWidth + 21) * smooth(length - 175, length + 25, d) }
    /// Mitte der Zielgeraden, wenn die Strecke vorher ausgeleitet wird
    func finishLine(_ d: Float) -> Float? { exitSide != 0 && d > length - 175 && d < length + 90 ? center(d) - exitShift(d) : nil }
    /// Pfeilwände leiten vor dem Ziel auf die Ausfahrt
    func exitWalls() -> [Rail] {
        guard exitSide != 0 else { return [] }
        return [(-exitSide, length - 172), (exitSide, length - 172)].map { s, a in
            let p = stride(from: a, through: length + 72, by: 3).map { d -> V3 in let x = center(d) + s * (halfW(d) + 1.6); return V3(x, terrain(x, d) + lerp(0.3, 1.15, smooth(a, a + 7, d)), -d) }
            return Rail(pts: p, d0: a, d1: a + Float(p.count - 1) * 3, r: 0.1, wall: true, bend: 1, guide: true)
        }
    }
}

extension Mood {
    /// Nebel und Schneefall: Ferne und Himmel verschwinden im Grau, die Sonne wird matt
    func with(_ w: V2) -> Mood {
        let k = min(1, w.x + w.y * 0.35); guard k > 0.001 else { return self }
        var m = self; let l = simd_dot(hor, V3(0.3, 0.55, 0.15)), grey = V3(0.92, 0.98, 1.06) * l
        m.fog += 0.0105 * w.x + 0.0022 * w.y; m.sunCol *= 1 - 0.6 * k; m.sky += grey * 0.12 * k
        m.hor = simd_mix(hor, grey, V3(repeating: 0.85 * k)); m.top = simd_mix(top, grey, V3(repeating: 0.8 * k)); m.aurora *= 1 - k
        return m
    }
}
