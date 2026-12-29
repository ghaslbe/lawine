import simd
import Foundation

struct Kicker { var d: Float; var u: Float; var halfW: Float; var len: Float; var h: Float; var alt = false
    /// soft: Buckel im Gelände statt gebauter Schanze
    var soft = false
    /// hohe, steile Rampe: es geht weit nach oben, nicht weit nach vorn
    var big: Bool { soft && h > 5 } }
/// r = Rohrdicke; pts liegt auf der Oberkante
/// wall: Pfeilwand am Pistenrand, auf deren Oberkante man genauso slidet; bend = 1 in engen Kehren
struct Rail { var pts: [V3]; var d0: Float; var d1: Float; var r: Float = 0.1; var wall = false; var bend: Float = 0; var log = false; var guide = false }
enum Theme { case alpine, city, glacier, ridge, lava, valley, powder, avalanche, mine, sea, storm, blossom, candy, flow }
/// Fluss in einer Schlucht quer zur Piste; auf der Seite side stürzt der Wasserfall herab
struct River { var d: Float; var side: Float }
/// Doppel-S: die Piste schwingt weit aus, eine gerade Linie schneidet mitten hindurch
struct Ess { var a: Float; var b: Float; var amp: Float; var period: Float = 320 }
enum SiteKind { case tower, temple, igloo, station, keep, chapel, hut, turbine, headframe, shed, lighthouse, pagoda, ginger, cake, barrier }
struct Site { var d: Float; var side: Float; var t: Float; var r: Float; var kind: SiteKind }
struct Viaduct { var d: Float; var x0: Float; var x1: Float; var y: Float; var piers: [V3] }
struct Ice { var d0: Float; var d1: Float; var u: Float; var w: Float; var edge: Float }
struct Cave { var a: Float; var b: Float }
struct Tree { var pos: V3; var h: Float; var r: Float }

/// Beschreibung einer wählbaren Strecke
struct Track {
    var de: (name: String, info: String), en: (name: String, info: String)
    var name: String { Language.english ? en.name : de.name }
    var info: String { Language.english ? en.info : de.info }
    var level: Int, mood: Int, seed: UInt64, length: Float
    var slope: Float, wave: Float, ampA: Float, lenA: Float, ampB: Float, lenB: Float, halfWidth: Float
    var shortcuts: [(a: Float, b: Float, side: Float)], drops: [Float]
    var gap: ClosedRange<Float> = 90...130, big: Float = 0.3, rails: Float = 0.4, forest: Float = 1, paint: Float = 0.55
    var theme = Theme.alpine, esses: [Ess] = [], caveN = 1, caveLen: Float = 140, viaducts: [Float] = [], rivers: [River] = []
    /// open: 0 = Rinne, 1 = freier Hang; hairpins: Anteil der 180°-Kehren; gapT: Gerade zwischen den Kurven
    var open: Float = 0.45, hairpins: Float = 0.35, gapT: ClosedRange<Float> = 110...210
    var straits: [Strait] = [], song: String? = nil, twins: [Span] = [], canyons: [Span] = []
    static let all: [Track] = [
        Track(de: ("Tannenrausch", "Der Klassiker: von allem etwas"), en: ("Pine Rush", "The classic: a bit of everything"), level: 1, mood: 0, seed: 1, length: 3400, slope: 0.29, wave: 0.05, ampA: 36, lenA: 175, ampB: 17, lenB: 74, halfWidth: 15,
              shortcuts: [(720, 1070, 1), (1760, 2120, -1), (2640, 2960, 1)], drops: [430, 1240, 1620, 2300, 3080]),
        Track(de: ("Neonpark", "Schanze an Schanze, Rails ohne Ende"), en: ("Neon Park", "Kicker after kicker, endless rails"), level: 2, mood: 1, seed: 22, length: 2700, slope: 0.27, wave: 0.03, ampA: 22, lenA: 210, ampB: 8, lenB: 90, halfWidth: 19,
              shortcuts: [(1150, 1480, -1)], drops: [820, 1900], gap: 98...128, big: 0.35, rails: 0.8, forest: 0.6, paint: 1, theme: .city, open: 0.35, hairpins: 0.25),
        Track(de: ("Gletschersturz", "Steil, eisig, riesige Klippen"), en: ("Glacier Drop", "Steep, icy, gigantic cliffs"), level: 3, mood: 2, seed: 35, length: 3000, slope: 0.33, wave: 0.06, ampA: 30, lenA: 230, ampB: 12, lenB: 95, halfWidth: 17,
              shortcuts: [(1010, 1340, 1), (2150, 2460, -1)], drops: [330, 640, 1420, 2060, 2790], gap: 100...150, big: 0.65, rails: 0.2, forest: 0.3, paint: 0.4, theme: .glacier, caveN: 2, caveLen: 165, open: 0.6),
        Track(de: ("Schlangengrat", "Lang, eng und voller Abkürzungen"), en: ("Serpent Ridge", "Long, narrow, full of shortcuts"), level: 3, mood: 3, seed: 48, length: 4200, slope: 0.29, wave: 0.05, ampA: 44, lenA: 165, ampB: 21, lenB: 70, halfWidth: 12,
              shortcuts: [(520, 860, -1), (1960, 2300, -1), (3440, 3780, -1)], drops: [430, 1880, 3320], gap: 95...140, big: 0.25, rails: 0.45, forest: 1.2, theme: .ridge, open: 0.3, hairpins: 0.5),
        Track(de: ("Feuerschlund", "Vulkan, Lavaströme und glühende Höhlen"), en: ("Fire Gorge", "Volcano, lava streams, glowing caves"), level: 3, mood: 4, seed: 61, length: 3600, slope: 0.31, wave: 0.05, ampA: 34, lenA: 190, ampB: 14, lenB: 82, halfWidth: 15,
              shortcuts: [(1500, 1830, 1)], drops: [420, 2050, 3250], gap: 95...135, big: 0.4, rails: 0.5, forest: 0.35, paint: 0.5, theme: .lava, esses: [], caveN: 2, caveLen: 200, open: 0.45, hairpins: 0.4),
        Track(de: ("Doppelschlange", "Riesige S-Kurven: ausfahren oder quer durch"), en: ("Twin Serpent", "Huge S-bends: ride them out or cut across"), level: 2, mood: 5, seed: 77, length: 3900, slope: 0.30, wave: 0.04, ampA: 14, lenA: 260, ampB: 6, lenB: 110, halfWidth: 15,
              shortcuts: [], drops: [300, 2960], gap: 95...130, big: 0.35, rails: 0.7, forest: 0.9, paint: 0.7, theme: .valley,
              esses: [Ess(a: 420, b: 1060, amp: 44), Ess(a: 2160, b: 2480, amp: 44)], viaducts: [660, 2400], rivers: [River(d: 1370, side: 1)], open: 0.6, hairpins: 0.5),
        Track(de: ("Pulvertraum", "Tiefschnee, eigene Spuren, wilder Fluss"), en: ("Powder Dream", "Deep powder, your own lines, a wild river"), level: 1, mood: 0, seed: 93, length: 3300, slope: 0.32, wave: 0.06, ampA: 40, lenA: 235, ampB: 12, lenB: 105, halfWidth: 22,
              shortcuts: [], drops: [560, 1500, 2350], gap: 120...175, big: 0.45, rails: 0.12, forest: 1.5, paint: 0, theme: .powder, rivers: [River(d: 1080, side: -1), River(d: 2620, side: 1)], open: 1, hairpins: 0.4),
        Track(de: ("Grenzenlos", "Freeride: weite Hänge, Kehre um Kehre ins Tal"), en: ("Boundless", "Freeride: wide slopes, hairpin after hairpin"), level: 2, mood: 0, seed: 104, length: 5200, slope: 0.31, wave: 0.05, ampA: 16, lenA: 240, ampB: 6, lenB: 100, halfWidth: 26,
              shortcuts: [], drops: [1750, 3650], gap: 110...160, big: 0.45, rails: 0.3, forest: 1.1, paint: 0.3, theme: .alpine, rivers: [River(d: 2760, side: -1)], open: 1, hairpins: 0.7, gapT: 80...170),
        Track(de: ("Lawinenhang", "Hinter dir bricht der Berg: fahr um dein Leben"), en: ("Avalanche Run", "The mountain breaks behind you: ride for your life"), level: 3, mood: 6, seed: 117, length: 4000, slope: 0.33, wave: 0.05, ampA: 26, lenA: 220, ampB: 9, lenB: 95, halfWidth: 20,
              shortcuts: [], drops: [560, 2260, 3300], gap: 110...160, big: 0.4, rails: 0.25, forest: 1.1, paint: 0.3, theme: .avalanche, open: 0.85, hairpins: 0.5, gapT: 100...190, song: "musik8"),
        Track(de: ("Geisterwerk", "Verlassene Mine, fahrende Loren, es spukt"), en: ("Ghost Works", "Abandoned mine, rolling carts, haunted"), level: 3, mood: 7, seed: 131, length: 3500, slope: 0.29, wave: 0.05, ampA: 28, lenA: 180, ampB: 13, lenB: 80, halfWidth: 15,
              shortcuts: [(2020, 2340, 1)], drops: [420, 2900], gap: 95...135, big: 0.25, rails: 0.8, forest: 0.45, paint: 0, theme: .mine, caveN: 2, caveLen: 230, open: 0.4, hairpins: 0.35, song: "musik9"),
        Track(de: ("Eismeer", "Schollen, ein Wrack und ein Wal"), en: ("Frozen Sea", "Floe to floe, through a wreck, past a whale"), level: 2, mood: 8, seed: 149, length: 3700, slope: 0.31, wave: 0.05, ampA: 24, lenA: 230, ampB: 9, lenB: 100, halfWidth: 18,
              shortcuts: [], drops: [480], gap: 105...150, big: 0.4, rails: 0.35, forest: 0.25, paint: 0.3, theme: .sea, caveLen: 170, open: 0.75, hairpins: 0.45, straits: [Strait(a: 880, b: 1090), Strait(a: 2740, b: 2980)]),
        Track(de: ("Sturmgrat", "Blitze, Böen und riesige Windräder"), en: ("Storm Ridge", "Lightning, gusts and giant wind turbines"), level: 3, mood: 9, seed: 163, length: 3800, slope: 0.32, wave: 0.06, ampA: 34, lenA: 190, ampB: 12, lenB: 85, halfWidth: 16,
              shortcuts: [], drops: [620, 1900, 3150], gap: 105...150, big: 0.5, rails: 0.35, forest: 0.4, paint: 0.4, theme: .storm, open: 0.6, hairpins: 0.45),
        Track(de: ("Kirschblütental", "Frühling: Torii, Pagoden und Schmelzwasser"), en: ("Blossom Valley", "Spring: torii gates, pagodas and meltwater"), level: 1, mood: 10, seed: 178, length: 3400, slope: 0.28, wave: 0.05, ampA: 34, lenA: 230, ampB: 10, lenB: 105, halfWidth: 20,
              shortcuts: [], drops: [1500], gap: 115...165, big: 0.3, rails: 0.35, forest: 0.7, paint: 0, theme: .blossom, rivers: [River(d: 2480, side: 1)], open: 0.7, hairpins: 0.45, song: "musik10"),
        Track(de: ("Zuckerberg", "Wackelpudding, Zuckerstangen, Schokofluss"), en: ("Sugar Mountain", "Bouncy jelly, candy canes, a chocolate river"), level: 2, mood: 11, seed: 190, length: 3500, slope: 0.29, wave: 0.05, ampA: 32, lenA: 210, ampB: 12, lenB: 90, halfWidth: 19,
              shortcuts: [], drops: [900], gap: 110...150, big: 0.3, rails: 0.7, forest: 0.7, paint: 0.8, theme: .candy, rivers: [River(d: 1650, side: -1)], open: 0.65, hairpins: 0.45, song: "musik11"),
        Track(de: ("Riesenwald", "Verschlungen den Berg hinab: Kehren und S-Kurven zum Abkürzen"), en: ("Giant Grove", "Winding down the mountain: hairpins and S-bends to cut across"), level: 2, mood: 12, seed: 6040, length: 5600, slope: 0.24, wave: 0.05, ampA: 66, lenA: 58, ampB: 5, lenB: 97, halfWidth: 30,
              shortcuts: [], drops: [2734], gap: 84...118, rails: 0.3, forest: 0.45, paint: 1, theme: .flow,
              esses: [Ess(a: 2264, b: 2644, amp: 56, period: 380)], caveN: 0, open: 0.6, hairpins: 0.6783274, gapT: 28.825401...93.62474),
    ]
}

/// Prozedurale Abfahrt. d = Meter talwärts, Welt-z = -d.
final class Course {
    let track: Track, index: Int
    var length: Float { track.length }
    let maxD: Float
    private(set) var path = Path([], 10)
    private var caveSpots: [Float] = []
    private var baseY: [Float] = []
    private var baseS: [Float] = []
    private(set) var field = Field()
    private(set) var kickers: [Kicker] = []
    private(set) var flowWalls: [V3] = [V3(), V3()],  hills: [Hill] = [], hillBins: [[Int]] = [], moundBins: [[Int]] = []
    private(set) var rails: [Rail] = []
    private(set) var trees: [Tree] = []
    private(set) var ice: [Ice] = []
    private(set) var rocks: [Tree] = []
    private(set) var caves: [Cave] = []
    /// Lavaströme neben der Piste; u = Abstand vom Rand
    private(set) var lava: [Ice] = []
    private(set) var sites: [Site] = [], viaducts: [Viaduct] = []
    private(set) var gaps: [Float] = [], carts: [Cart] = [], jellies: [Jelly] = [], brooks: [Brook] = []
    /// Laufende Zeit für bewegliche Hindernisse und Wind; jellyHit = letzter Aufprall je Pudding
    var time: Float = 0, jellyHit: [Float] = []
    private(set) var gates: [Float] = [], rockGates: [Float] = []
    private var buckets: [Int: [Tree]] = [:]

    /// So weit darf man querfeldein höchstens abkürzen
    static var leapMax: Float = 1150
    /// leg: Etappe eines langen Rennens; exit: vor dem Ziel geht es auf die nächste Strecke
    let icy: Float; private(set) var exitSide: Float = 0
    init(_ index: Int = 0, leg: Leg? = nil, exit: Bool = false) {
        var t = Track.all[index]; if let leg { t.forest *= leg.forest }; icy = leg?.ice ?? 0
        self.index = index; track = t; maxD = track.length + 360
        gaps = Self.floeGaps(track)
        var y: Float = 0
        for i in 0...Int(maxD) + 60 {
            let s = slope(Float(i))
            baseY.append(y); baseS.append(-s)
            y -= 0.5 * (s + slope(Float(i + 1)))
        }
        layout()
        if exit { func room(_ s: Float) -> Float { stride(from: length - 170, through: length + 160, by: 10).map { path.lim($0, s) }.min()! }; exitSide = room(1) >= room(-1) ? 1 : -1 }
        if flow { shapeHills() }; buildFeatures(); placeCaves(); morePipes(); placeToys()
        if exit {      // an der Ausfahrt steht nichts im Weg
            let e = length - 185; kickers.removeAll { $0.d > e }; rails.removeAll { $0.d1 > e }; brooks.removeAll { $0.d > e }; jellies.removeAll { $0.d > e }; carts.removeAll { $0.d > e }
        }
        placeIce(); placeLava(); if exit { lava.removeAll { $0.d1 > length - 190 } }; placeSites(); placeRocks(); plantTrees(); placeWalls()
        if flow { rails = rails.filter { q in Rider.reaches(q, self) && !q.pts.contains { lane($0.x, -$0.z, 0) || offTrack($0.x, -$0.z) > -14 && cutZone($0.x, -$0.z) } } }      // Innenkante der Kehren bleibt offen zum Abkürzen
        if exit {
            rails.removeAll { $0.d1 > length - 185 }; let w = exitWalls(); rails += w
            func away(_ t: Tree) -> Bool { w.contains { $0.pts.contains { abs($0.z - t.pos.z) < 3 && abs($0.x - t.pos.x) < t.r + 1.8 } } }
            trees.removeAll(where: away); for k in buckets.keys { buckets[k]!.removeAll(where: away) }
        }
    }

    /// Verteilt 90°- und 180°-Kurven auf alle freien Abschnitte; kein Streckenteil darf einem anderen zu nahe kommen
    private func layout() {
        var g = RNG(track.seed &* 653 &+ 11), ends: [(Float, Float)] = [(-300, 200), (length - 260, length + 900)]
        for s in track.shortcuts { ends.append((s.a - 30, s.b + 30)) }
        for e in track.esses { ends.append((e.a - 30, e.b + 40)) }
        for d in track.drops { ends.append((d - 25, d + 90)) }
        for s in track.twins + track.canyons { ends.append((s.a - 20, s.b + 20)) }
        for r in track.rivers { ends.append((r.d - 80, r.d + 70)) }
        for s in track.straits { ends.append((s.a - 75, s.b + 40)) }
        for i in 0..<track.caveN {        // Platz für Höhlen freihalten
            let share: Float = track.caveN == 1 ? 0.5 : (i == 0 ? 0.25 : 0.72), want = length * share, need = track.caveLen + 40
            var free: [Float] = []
            for a in stride(from: length * 0.15, to: length * 0.86, by: 10) where !ends.contains(where: { (e: (Float, Float)) -> Bool in a - 45 < e.1 && a + need > e.0 }) { free.append(a) }
            if let a = free.min(by: { abs($0 - want) < abs($1 - want) }) { caveSpots.append(a); ends.append((a - 45, a + track.caveLen + 25)) }
        }
        var turns: [Turn] = [], d: Float = 200, sum: Float = 0, last: Float = g.next() < 0.5 ? 1 : -1, skipped = 0, hair = g.next() < track.hairpins
        path = Path([], maxD)
        while d < length - 280 {
            if skipped == 0 { hair = g.next() < track.hairpins }
            let wide = max(0, track.halfWidth - 14)
            var deg = hair ? g.range(150, 185) : g.range(65, 105), rad = (hair ? g.range(66, 92) : g.range(75, 125)) + wide, placed = false
            for tryN in 0..<(hair && skipped < 5 ? 2 : 6) where !placed {
                let sg = tryN % 2 == 0 ? -last : last
                if tryN == 2 { deg = min(deg, 95) } else if tryN == 4 { deg = 55; rad = 70 + wide }
                let t = Turn(at: d, deg: deg * sg, r: rad)
                guard abs(sum + deg * sg) < 192, !ends.contains(where: { t.a < $0.1 && t.b > $0.0 }) else { continue }
                let old = path; path = Path(turns + [t], maxD)
                var ok = true, q: Float = 0
                while ok && q < maxD { let c = center(q), w = halfW(q) + 9; ok = path.lim(q, 1) > c + w && path.lim(q, -1) > w - c; if ok && track.theme.code > 0 && q < length { ok = path.leap(q) < Self.leapMax }; q += 8 }
                if ok { turns.append(t); sum += deg * sg; last = sg; placed = true; d = t.b + g.range(track.gapT.lowerBound, track.gapT.upperBound) } else { path = old }
            }
            if placed { skipped = 0 } else { d += 14; skipped += 1 }
        }
    }
    func slope(_ d: Float) -> Float {
        var s: Float = track.slope + track.wave * sin(d / 110) + 0.03 * sin(d / 47 + 2)
        if flow { s += 0.10 * sin(d / 23 + 1) * alive(d) }
        s = lerp(0.42, s, smooth(20, 110, d))
        for p in track.drops {
            s = lerp(s, 0.02, smooth(p - 14, p - 4, d) * (1 - smooth(p + 9, p + 13, d)))
            s = lerp(s, 0.78, smooth(p + 9, p + 13, d) * (1 - smooth(p + 44, p + 78, d)))
        }
        for q in track.straits { s = lerp(s, 0, smooth(q.a - 14, q.a + 2, d) * (1 - smooth(q.b - 2, q.b + 16, d))) }
        return lerp(s, -0.06, smooth(length + 10, length + 130, d))
    }
    func base(_ d: Float) -> Float {
        let c = clamp(d, 0, maxD + 50), i = Int(c), t = c - Float(i)
        let t2 = t * t, t3 = t2 * t
        let y = (2 * t3 - 3 * t2 + 1) * baseY[i] + (t3 - 2 * t2 + t) * baseS[i]
            + (3 * t2 - 2 * t3) * baseY[i + 1] + (t3 - t2) * baseS[i + 1]
        return d < 0 ? y - d * 0.42 : y
    }
    private func spine(_ d: Float) -> Float {
        // Riesenwald: im Doppel-S läuft die Direktlinie fast gerade
        (flow ? 1 - 0.85 * track.esses.reduce(0) { max($0, smooth($1.a - 70, $1.a + 30, d) * (1 - smooth($1.b - 30, $1.b + 70, d))) } : 1) *
        smooth(30, 240, d) * (1 - smooth(length - 200, length, d) * 0.8) * (1 - 0.8 * path.mask(d)) * (0.62 * track.ampA * sin(d / track.lenA) + track.ampB * sin(d / track.lenB + 1))
    }
    func center(_ d: Float) -> Float {
        var c = spine(d) + exitShift(d)
        for s in track.shortcuts where d > s.a && d < s.b {
            let k = sin(.pi * (d - s.a) / (s.b - s.a)); c += s.side * 36 * k * k
        }
        if let e = ess(d) { c += e.amp * window(e, d) * sin(2 * .pi * (d - e.a) / e.period) }
        return c
    }
    func ess(_ d: Float) -> Ess? { track.esses.first { d > $0.a && d < $0.b } }
    private func window(_ e: Ess, _ d: Float) -> Float { smooth(e.a, e.a + 40, d) * (1 - smooth(e.b - 40, e.b, d)) }
    /// Mittellinie der Abkürzung, falls hier eine existiert
    func altCenter(_ d: Float) -> Float? {
        for s in track.shortcuts where d > s.a && d < s.b {
            let k = sin(.pi * (d - s.a) / (s.b - s.a)); return spine(d) - s.side * 13 * k * k
        }
        return ess(d) == nil ? nil : spine(d)
    }
    func halfW(_ d: Float) -> Float {
        let w = track.halfWidth + 3 * sin(d / 90) + (exitSide == 0 ? 14 * smooth(length - 30, length + 80, d) : 0)
        guard let e = ess(d) else { return flow ? w - 16 * canyon(d) : w }
        let k = e.amp * window(e, d) * 2 * .pi / e.period * cos(2 * .pi * (d - e.a) / e.period)
        return w * sqrt(1 + k * k)      // schräg zur Falllinie: quer gemessen breiter
    }

    /// Meter außerhalb der nächsten Piste (negativ = auf der Piste)
    func offTrack(_ x: Float, _ d: Float) -> Float {
        var o = abs(x - center(d)) - halfW(d)
        if let c = altCenter(d) { o = min(o, abs(x - c) - (flow ? 13 : 6.5)) }
        if let c = finishLine(d) { o = min(o, abs(x - c) - 8) }
        return o
    }
    /// 0 = offen, 1 = hohe Wand; links und rechts wechseln unabhängig
    func flank(_ d: Float, _ side: Float) -> Float {
        let v = noise(d / 125 + side * 40 + Float(track.seed) * 3.7, 5.5 + side)
        var w: Float = 0
        for s in track.shortcuts { w = max(w, smooth(s.a - 90, s.a, d) * (1 - smooth(s.b, s.b + 90, d))) }
        for r in track.rivers where side == r.side { let k = smooth(75, 25, abs(d - r.d)); if k > 0 { return lerp(smooth(0.30, 0.72, v), 1, k) } }
        for e in track.esses { w = max(w, smooth(e.a - 90, e.a, d) * (1 - smooth(e.b, e.b + 90, d))) }
        let open = smooth(0.30, 0.72, v)
        return lerp(open, max(0.55, open), w)
    }
    /// Seite der Kurvenbande (-1, +1) oder 0
    func fenceSide(_ d: Float) -> Float {
        guard d > 120, d < length - 80 else { return 0 }
        if nearCave(d, 6) || nearRiver(d, 16) || strait(d, 14) != nil { return 0 }
        for s in track.shortcuts where d > s.a - 25 && d < s.b + 25 { return 0 }
        if !flow, ess(d) != nil, let a = altCenter(d), abs(center(d) - a) < halfW(d) + 9 { return 0 }     // Durchfahrt der Direktlinie bleibt offen
        let k = center(d + 14) + center(d - 14) - 2 * center(d) + path.kappa(d) * 196
        return abs(k) < 0.8 ? 0 : (k > 0 ? -1 : 1)
    }
    /// So stark darf die Fahrt innen in einer Kehre höchstens umgerechnet werden
    var pinch: Float { flow ? 0.12 : 0.35 }
    var fenceT: Float { flow ? 6 : 1.3 }
    /// Einzelne Pfeilwände zeigen, wo es weitergeht: in Kurven dicht hintereinander an der Außenseite,
    /// auf Geraden ab und zu eine. Dazwischen bleibt offen, man kann neben die Piste und wieder zurück.
    private func placeWalls() {
        var d: Float = 130, side: Float = 1, lastStraight: Float = 0
        while d < length - 110 {
            let s = fenceSide(d + 9), sharp = abs(path.kappa(d + 9)) > 0.009
            if s == 0 && (flow || d - lastStraight < 85) { d += 6; continue }
            let e = s == 0 ? side : s, len: Float = s == 0 ? (flow ? 24 : 15) : (flow ? 39 : 21)
            if addWall(d, len, e, sharp ? 1 : 0) { d += len + (sharp ? 15 : 21); lastStraight = d; side = -e } else { d += 5 }
        }
    }
    private func addWall(_ a: Float, _ len: Float, _ s: Float, _ bend: Float) -> Bool {
        let b = a + len
        if nearCave(a, 14) || nearCave(b, 14) || nearRiver(a, 30) || nearRiver(b, 30) || strait(a, 25) != nil || strait(b, 25) != nil { return false }
        if track.drops.contains(where: { b > $0 - 12 && a < $0 + 30 }) || carts.contains(where: { b > $0.d - 9 && a < $0.d + 9 }) { return false }
        for q in track.shortcuts where b > q.a - 10 && a < q.b + 10 { return false }
        if flow {        // Anfang der Wand muss anfahrbar sein, Felsen dürfen nicht hineinragen
            func top(_ e: Float) -> Float { terrain(center(e) + s * (halfW(e) + fenceT), e) }
            if top(a - 3) - top(a + 3) > 4.5 || top(a - 5) + top(a + 5) - 2 * top(a) < -0.15 || top(a) + top(a + 8) - 2 * top(a + 4) < -0.35 { return false }
            for k in rocks where -k.pos.z > a - 10 && -k.pos.z < b + 10 { let e = -k.pos.z; if abs(k.pos.x - center(e) - s * (halfW(e) + fenceT)) < k.r + 1.8 { return false } }
        }
        var p: [V3] = [], d = a
        while d <= b {
            let x = center(d) + s * (halfW(d) + fenceT)
            if flow && path.kappa(d) * x > 0.35 { return false }      // innen in der Kehre läuft alles zusammen: die Wand bekäme einen Knick
            if let c = altCenter(d), abs(x - c) < 10 { return false }
            if lavaAt(x, d) > 0.1 || !path.inside(x, d, 6) { return false }
            if kickers.contains(where: { d > $0.d - $0.len - 9 && d < $0.d + 9 && abs(x - kickerX($0, d)) < $0.halfW + 2.5 }) { return false }
            let q = V3(x, terrain(x, d) + lerp(0.3, 1.15, smooth(a, a + 7, d)), -d)
            if rails.contains(where: { r in d > r.d0 - 6 && d < r.d1 + 6 && r.pts.contains { abs($0.z - q.z) < 3 && abs($0.x - x) < 3 } }) { return false }
            if trees.contains(where: { abs($0.pos.z - q.z) < 4 && abs($0.pos.x - x) < $0.r + 1.6 }) || sites.contains(where: { abs($0.d - d) < $0.r + 3 && abs(center($0.d) + $0.side * (halfW($0.d) + $0.t) - x) < $0.r + 2 }) { return false }
            p.append(q); d += 3
        }
        if flow && p.count > 2 {      // knickt der Pistenrand scharf ab, bleibt er ohne Wand
            let w = p.map { q -> V2 in let v = path.bend(q); return V2(v.x, v.z) }
            for i in 1..<w.count - 1 { let u = simd_normalize(w[i] - w[i - 1]), v = simd_normalize(w[i + 1] - w[i]); if simd_dot(u, v) < 0.966 { return false } }
        }
        rails.append(Rail(pts: p, d0: a, d1: d - 3, r: 0.1, wall: true, bend: bend)); return true
    }
    // MARK: Fluss, Wasserfall, Brücke
    static let deckLen: Float = 11, fallT: Float = 19
    func nearRiver(_ d: Float, _ m: Float) -> Bool { track.rivers.contains { abs(d - $0.d) < m } }
    func deckHalf(_ d: Float) -> Float { min(halfW(d) - 3, 9) }
    /// Oberkante der Brücke, falls der Punkt über ihr liegt
    func deck(_ x: Float, _ d: Float) -> Float? {
        guard nearRiver(d, Self.deckLen), abs(x - center(d)) < deckHalf(d) else { return nil }
        return meadow(center(d), d)
    }
    func waterY(_ r: River, _ x: Float) -> Float { base(r.d) - 11.6 + 25 * smooth(0, 1.5, (x - center(r.d)) * r.side - halfW(r.d) - Self.fallT) }
    func riverD(_ r: River, _ x: Float) -> Float { let o = abs(x - center(r.d)); return r.d + 7 * sin(x / 21) * smooth(22, 60, o) }
    /// 1 = Grund der Schlucht
    func gorge(_ x: Float, _ d: Float) -> Float {
        var g: Float = 0
        for r in track.rivers where abs(d - r.d) < 20 { g = max(g, 1 - smooth(5.5, 9.5, abs(d - riverD(r, x)) + (noise(x / 4, d / 4) - 0.5) * 1.2)) }
        if g > 0 { let L = path.lim(d, x); if L < Path.far { g *= 1 - smooth(L - 45, L - 12, abs(x)) } }      // läuft vor dem Nachbarhang aus
        return g
    }
    func terrain(_ x: Float, _ d: Float) -> Float {
        var h = meadow(x, d)
        if let s = strait(d, 8) { h = sea(s, x, d, h) }
        if !brooks.isEmpty { h -= 0.22 * wetAt(x, d) }
        guard let r = track.rivers.first(where: { abs(d - $0.d) < 20 }) else { return h }
        return lerp(h, min(h, waterY(r, x) - 1.4), gorge(x, d))
    }
    /// Gelände ohne Schluchten
    private func meadow(_ x: Float, _ d: Float) -> Float {
        let out: Float = x < 0 ? -1 : 1, L = path.lim(d, out), x = abs(x) > L ? out * L : x
        if flow { return flowMeadow(x, d, L) }
        let t = offTrack(x, d)
        var h = base(d) + (noise(x / 14, d / 14) - 0.5) * 0.3
        let kap = path.kappa(d)       // überhöhte Kurven: innen tief, außen hoch
        if kap != 0 { let w = halfW(d) + 7; h -= 0.19 * clamp(kap * 80, -1, 1) * clamp(x - center(d), -w, w) }
        let h0 = h
        if t > 0 {
            // Flanke: mal steile Wand, mal offener Hang mit Fernblick
            let side: Float = x > center(d) ? 1 : -1, wall = flank(d, side), lip = min(wall * 1.5, 1)
            h += t < 13 ? 0.043 * t * t * lerp(0.42, 1, lip) : (7.27 + (t < 26 ? 1.118 * (t - 13) : 14.53 + 0.4 * (t - 26)) * wall * 1.15) * lerp(0.42, 1, lip) - smooth(24, 95, t) * 30 * (1 - lip)
            // geschwungene Schneewellen
            h += (0.5 + 0.5 * sin(d / 17 + side * 2 + t * 0.10)) * 2.6 * smooth(4, 15, t) * (1 - smooth(45, 80, t))
            if track.open > 0 { h = lerp(h, h0 + 0.0045 * min(t, 40) * min(t, 40) + (noise(x / 48 + 3, d / 60) - 0.45) * 15 * smooth(4, 46, t), track.open) }      // freier Hang
            h -= smooth(88, 175, t) * 170
            h += noise(x / 38 + 9, d / 38) * 17 * smooth(12, 55, t) + noise(x / 9, d / 9) * 1.6 * smooth(6, 25, t)
            // Innenfeld im Doppel-S: nur ein flacher Buckel, überall querbar
            if ess(d) != nil, let a = altCenter(d) { let c = center(d); if x > min(a, c) && x < max(a, c) { let b0 = base(d); h = b0 + (h - b0) * 0.45 } }
            // zwischen zwei Kehren läuft der Hang auf halber Höhe zusammen: oben hinaus, unten wieder hinein
            if L < Path.far { let e = side * center(d) + halfW(d); h = lerp(h, base(path.mid(d, side)), smooth(0, 1, (side * x - e) / max(L - e, 1)) * (1 - smooth(150, Path.far, L))) }
        }
        return h
    }
    func kickerX(_ k: Kicker, _ d: Float) -> Float { (k.alt ? (altCenter(d) ?? center(d)) : center(d)) + k.u }
    func kickerY(_ k: Kicker, _ x: Float, _ d: Float) -> Float {
        let p = clamp((d - k.d + k.len) / k.len, 0, 1.1)
        return terrain(x, d) + (k.soft ? 0 : k.h * pow(p, 1.7))
    }
    /// Boden unter dem Punkt; Schanzen zählen nur, wenn man nicht unter ihnen ist.
    func ground(_ x: Float, _ d: Float, _ y: Float) -> (h: Float, kicker: Int) {
        if onRoof(x, d, y) { return (roofY(x, d), -2) }
        if let h = deck(x, d), y > h - 1.2 { return (h, -3) }
        for (i, k) in kickers.enumerated() where !k.soft && d <= k.d && d >= k.d - k.len && abs(x - kickerX(k, d)) < k.halfW {
            let h = kickerY(k, x, d)
            if h < y + 0.5 { return (h, i) }
        }
        return (terrain(x, d), -1)
    }
    /// Steckt der Punkt seitlich in einer Schanze? Liefert die x-Position an der nächsten Seitenwand.
    func kickerWall(_ p: V3) -> (x: Float, side: Float)? {
        let d = -p.z
        for k in kickers where !k.soft && d < k.d && d > k.d - k.len {
            let kx = kickerX(k, d), o = p.x - kx
            if abs(o) < k.halfW + 0.15 && kickerY(k, clamp(p.x, kx - k.halfW, kx + k.halfW), d) >= p.y + 0.5 { let s: Float = o < 0 ? -1 : 1; return (kx + s * (k.halfW + 0.2), s) }
        }
        return nil
    }
    func normal(_ x: Float, _ d: Float, kicker: Int) -> V3 {
        let e: Float = 0.35
        let f: (Float, Float) -> Float = kicker >= 0 ? { self.kickerY(self.kickers[kicker], $0, $1) } : kicker == -2 ? { self.roofY($0, $1) } : kicker == -3 ? { self.meadow(self.center($1), $1) + $0 * 0 } : { self.terrain($0, $1) }
        let dx = (f(x + e, d) - f(x - e, d)) / (2 * e), dd = (f(x, d + e) - f(x, d - e)) / (2 * e)
        return simd_normalize(V3(-dx, 1, flow ? dd / max(pinch, path.squeeze(x, d)) : dd))   // z = -d; innen in der Kehre liegen die Meter dichter
    }
    private(set) lazy var mapLine: [V2] = stride(from: Float(0), through: length, by: 12).map { let w = path.bend(V3(center($0), 0, -$0)); return V2(w.x, w.z) }
    func heading(_ d: Float) -> Float { atan2(center(d + 4) - center(d - 4), 8) }

    // MARK: Eishöhlen: Tunnel über der Piste, das Dach ist ebenfalls befahrbar
    func nearCave(_ d: Float, _ m: Float) -> Bool { caves.contains { d > $0.a - m && d < $0.b + m } }
    func caveR(_ d: Float) -> Float { halfW(d) + 4.5 }
    static let caveWall: Float = 10
    func ceiling(_ x: Float, _ d: Float) -> Float { let u = (x - center(d)) / caveR(d); return base(d) - 0.5 + 13 * sqrt(max(0, 1 - u * u)) }
    func roofY(_ x: Float, _ d: Float) -> Float {
        let u = min(abs(x - center(d)) / (caveR(d) + Self.caveWall), 1)
        return max(terrain(x, d), base(d) + 17.5 * (1 - pow(u, 2.6)) + (noise(x / 9 + 3, d / 9) - 0.5) * 1.4)
    }
    /// Über der Mitte der Eisdecke gilt das Dach als Boden, darunter die Höhle
    func onRoof(_ x: Float, _ d: Float, _ y: Float) -> Bool {
        nearCave(d, 0) && abs(x - center(d)) < caveR(d) + Self.caveWall && y > (ceiling(x, d) + roofY(x, d)) / 2
    }
    func inCave(_ p: V3) -> Bool { nearCave(-p.z, 0) && abs(p.x - center(-p.z)) < caveR(-p.z) && !onRoof(p.x, -p.z, p.y) }
    private func placeCaves() {
        for _ in 0..<track.caveN {
            let len = track.caveLen; guard caves.count < caveSpots.count else { break }
            let c = Cave(a: caveSpots[caves.count], b: caveSpots[caves.count] + len); caves.append(c)
            kickers.removeAll { $0.d > c.a - 100 && $0.d - $0.len < c.b + 16 }      // in der Höhle springt niemand gegen die Decke
            if !rails.contains(where: { $0.d1 > c.a && $0.d0 < c.b }) {
                var p: [V3] = [], d = c.a + 40
                while d <= c.b - 30 { let x = center(d) + 4.5; p.append(V3(x, terrain(x, d) + lerp(0.3, 1, smooth(c.a + 40, c.a + 49, d)), -d)); d += 3 }
                rails.append(Rail(pts: p, d0: c.a + 40, d1: d - 3))
            }
        }
    }

    private func shapeHills() {
        flowWalls = flowTable(); field = openField(); hills = flowHills(); hillBins = [[Int]](repeating: [], count: Int(maxD) / 16 + 6)
        for (i, q) in hills.enumerated() { for b in Int(max(q.d - q.r, 0) / 16)...Int((q.d + q.r) / 16) where b < hillBins.count { hillBins[b].append(i) } }
    }
    private func buildFeatures() {
        func r(_ a: Float, _ b: Float, _ u: Float, _ alt: Bool = false, _ high: Float = 1.0) { addRail(a, b, u, alt, high) }
        func k(_ d: Float, _ u: Float, _ w: Float, _ l: Float, _ h: Float, _ alt: Bool = false) {
            kickers.append(Kicker(d: d, u: u, halfW: w, len: l, h: h, alt: alt))
        }
        if flow {
            kickers = flowKickers(); moundBins = [[Int]](repeating: [], count: Int(maxD) / 16 + 6)
            for (i, k) in kickers.enumerated() { for b in Int((k.d - k.len) / 16)...Int((k.d + 11) / 16) { moundBins[b].append(i) } }
            var g = RNG(track.seed &* 91), d: Float = 260, s: Float = 1
            while d < length - 200 { if !path.turning(d, 5, 60) { addRail(d, d + g.range(36, 56), s * halfW(d) * g.range(0.35, 0.6), false, 1); s = -s }; d += g.range(190, 280) }
            rails += flowLogs(rails); return
        }
        defer { kickers.removeAll { path.turning($0.d, 48, 4) || strait($0.d, 55) != nil } }
        if index > 0 { generate(k, r); kickers.sort { $0.d < $1.d }; return }
        k(190, 0, 4, 11, 2.8); k(320, -7, 3.2, 11, 3.2); k(325, 7, 3.2, 11, 3.2)
        k(600, 0, 5, 15, 5); k(690, 8, 3, 10, 2.8)
        k(880, 0, 4, 13, 4.2); k(905, 0, 4.5, 14, 4.6, true); k(1010, 0, 4, 11, 3, true)
        k(1150, -6, 3.5, 12, 3.6); k(1248, 0, 6, 15, 3.6); k(1400, 0, 6, 17, 6); k(1530, 7, 3.2, 11, 3.2)
        k(1880, 0, 4, 12, 3.8); k(1930, 0, 4.5, 15, 5, true); k(2060, -4, 4, 12, 3.4)
        k(2200, 6, 3.5, 12, 3.6); k(2308, 0, 7, 16, 4.6); k(2480, 0, 6, 18, 6.6); k(2600, -7, 3.2, 11, 3.2)
        k(2790, 0, 4.5, 15, 5, true); k(2800, 0, 4, 13, 4); k(2990, 0, 5, 14, 4.4)
        k(3260, 0, 7, 19, 7.2)

        r(240, 292, -6); r(370, 414, 6); r(515, 562, 7); r(780, 850, -8); r(945, 990, 0, true)
        r(1180, 1226, 5); r(1320, 1370, -7); r(1455, 1510, 6); r(1560, 1604, 0)
        r(1800, 1880, 0, true, 1.6); r(1965, 2040, 8); r(2230, 2284, -6); r(2390, 2450, 7)
        r(2525, 2580, 0); r(2690, 2760, 0, true, 1.6); r(2860, 2940, -7); r(3020, 3066, 6); r(3180, 3232, -7)
    }

    @discardableResult private func addRail(_ a: Float, _ b: Float, _ u: Float, _ alt: Bool, _ high: Float, _ rad: Float = 0.1) -> Bool {
        // Schienen enden rechtzeitig vor einer Schanze oder beginnen erst dahinter
        var a = a, b = b
        func rx(_ d: Float) -> Float { (alt ? (altCenter(d) ?? center(d)) : center(d)) + u }
        for k in kickers {
            let lo = k.d - k.len - 9, hi = k.d + 9
            guard b > lo, a < hi, stride(from: max(a, lo), through: min(b, hi), by: 1).contains(where: { abs(rx($0) - kickerX(k, $0)) < k.halfW + 1.5 + rad }) else { continue }
            if lo - a > b - hi { b = lo } else { a = hi }
        }
        for q in track.rivers where b > q.d - 26 && a < q.d + 16 { if q.d - 26 - a > b - q.d - 16 { b = q.d - 26 } else { a = q.d + 16 } }
        for q in track.straits where b > q.a - 16 && a < q.b + 14 { if q.a - 16 - a > b - q.b - 14 { b = q.a - 16 } else { a = q.b + 14 } }
        guard b - a >= 18 else { return false }
        var p: [V3] = []; var d = a
        while d <= b { let x = rx(d); p.append(V3(x, terrain(x, d) + lerp(max(0.3, rad * 1.5), high, smooth(a, a + 9, d)), -d)); d += 3 }
        rails.append(Rail(pts: p, d0: a, d1: d - 3, r: rad)); return true
    }
    /// Zusätzliche dicke Rohre und lange Geländer überall dort, wo noch Platz ist
    private func morePipes() {
        var g = RNG(track.seed &* 1327 &+ 9), d: Float = 150, side: Float = 1
        while d < length - 150 && track.theme != .powder && !flow {
            let l = g.range(34, 96), b = d + l, u = side * track.halfWidth * g.range(0.42, 0.66), pipe = g.next() < 0.65, rad: Float = pipe ? g.range(0.26, 0.46) : 0.13
            let taken = rails.contains { q in q.d1 > d - 8 && q.d0 < b + 8 && q.pts.contains { -$0.z > d - 8 && -$0.z < b + 8 && abs($0.x - center(-$0.z) - u) < 3.4 } }
            let blocked = track.shortcuts.contains { d < $0.b + 10 && b > $0.a - 10 } || track.drops.contains { d < $0 + 60 && b > $0 - 8 } || caves.contains { d < $0.b + 6 && b > $0.a - 6 }
            if !taken && !blocked { addRail(d, b, u, false, pipe ? g.range(0.9, 1.5) : 1, rad) }
            side = -side; d += g.range(38, 74)
        }
    }

    /// Schanzen und Schienen im gleichmäßigen Rhythmus: Anlauf, Flug, Landung, nächstes Element
    private func generate(_ kick: (Float, Float, Float, Float, Float, Bool) -> Void, _ build: (Float, Float, Float, Bool, Float) -> Void) {
        var g = RNG(track.seed &* 7919)
        // erst alle Schanzen, dann die Schienen drumherum
        var queue: [(Float, Float, Float, Bool, Float)] = []
        defer { for q in queue { build(q.0, q.1, q.2, q.3, q.4) } }
        func rail(_ a: Float, _ b: Float, _ u: Float, _ alt: Bool, _ h: Float) { queue.append((a, b, u, alt, h)) }
        let w = track.halfWidth
        for p in track.drops { kick(p + 8, 0, min(w - 6, 7), 15, g.range(3.2, 4.8), false) }           // Absprung direkt an der Klippe
        for s in track.shortcuts {                                                                       // Abkürzung: Schiene und großer Kicker
            let m = (s.a + s.b) / 2
            rail(m - 62, m - 8, 0, true, 1.4); kick(m + 45, 0, 4.4, 14, 4.8, true)
        }
        for q in track.rivers { for s in [Float(-1), 1] { kick(q.d - 17, s * (w * 0.5 + 5), 3.4, 14, 5, false) } }     // neben der Brücke: Sprung über den Fluss
        for e in track.esses {                                                                           // Direktlinie: Sprung über das Innenfeld, außen Rohre durch die Kurve
            var h = e.a, i: Float = e.amp > 0 ? 1 : -1
            while h < e.b - 100 {
                kick(h + 52, 0, 4.6, 14, 4.6, true)
                rail(h + 44, h + 118, i * w * 0.35, false, 1.1); rail(h + 6, h + 34, -i * w * 0.4, false, 1)
                h += e.period / 2; i = -i
            }
        }
        var d: Float = 175, side: Float = 1
        while d < length - 190 {
            if track.rivers.contains(where: { d > $0.d - 110 && d < $0.d + 55 }) { d += 12; continue }
            if track.esses.contains(where: { d > $0.a - 45 && d < $0.b + 25 }) { d += 12; continue }
            if track.drops.contains(where: { d > $0 - 60 && d < $0 + 105 }) { d += 12; continue }
            if path.turning(d, 48, 14) || strait(d, 55) != nil { d += 10; continue }
            let x = g.next()
            if x < track.big { kick(d, 0, min(w - 7, 6), 17, g.range(5, 6.8), false); d += 45 }
            else if x < track.big + 0.3 { kick(d, -w * 0.45, 3.2, 11, 3.3, false); kick(d + 4, w * 0.45, 3.2, 11, 3.3, false) }
            else { kick(d, side * g.range(0, w * 0.35), 4.2, 12, g.range(3.2, 4.4), false) }
            if g.next() < track.rails { let a = d + 74, l = g.range(38, 60); rail(a, a + l, side * w * g.range(0.3, 0.5), false, 1.0); if track.rails > 0.7 { rail(a + 8, a + l, -side * w * 0.4, false, 1.0) } }
            side = -side; d += g.range(track.gap.lowerBound, track.gap.upperBound)
        }
        kick(length - 130, 0, min(w - 5, 7), 19, 7.2, false)
    }
    /// Loren, Pudding und Bäche dort, wo weder Schanze noch Schiene stört
    private func placeToys() {
        var g = RNG(track.seed &* 2713 &+ 7)
        func free(_ d: Float, _ before: Float, _ after: Float) -> Bool {
            if nearCave(d, 30) || nearRiver(d, 60) || strait(d, 40) != nil || altCenter(d) != nil { return false }
            if track.drops.contains(where: { d > $0 - 30 && d < $0 + 110 }) { return false }
            return !kickers.contains { d > $0.d - $0.len - before && d < $0.d + after }
        }
        if track.theme == .mine {
            var d: Float = 230
            while d < length - 200 { if free(d, 16, 12) && !path.turning(d, 10, 10) { carts.append(Cart(d: d, period: g.range(8.5, 12), amp: halfW(d) + 9)); d += g.range(190, 280) } else { d += 7 } }
            rails.removeAll { r in carts.contains { r.d1 > $0.d - 10 && r.d0 < $0.d + 5 } }
        }
        if track.theme == .candy {
            var d: Float = 210, i = 0
            while d < length - 200 {
                let u = [Float(0), -0.45, 0.45][i % 3] * track.halfWidth, r = g.range(3.2, 4.4)
                let clash = rails.contains { q in q.pts.contains { abs(-$0.z - d) < r + 24 && abs($0.x - center(-$0.z) - u) < r + 1.5 } }
                if free(d, 40, 34) && !clash { jellies.append(Jelly(d: d, u: u, r: r, tone: i)); i += 1; d += g.range(120, 190) } else { d += 6 }
            }
            jellyHit = [Float](repeating: -99, count: jellies.count)
        }
        if track.theme == .blossom {
            var d = length * 0.3
            while d < length - 160 { if free(d, 14, 6) { brooks.append(Brook(d: d, skew: g.range(-0.3, 0.3))); d += g.range(120, 210) } else { d += 8 } }
        }
    }
    /// Farbe im Schnee an Absprung und Landung; a = Deckkraft
    func paint(_ x: Float, _ d: Float) -> V4 {
        var c = V4()
        for (i, k) in kickers.enumerated() where d > k.d - k.len - 34 && d < k.d + 66 {
            let u = abs(x - kickerX(k, d)) / (k.halfW + 2.5)
            let run = smooth(k.d - k.len - 34, k.d - k.len - 6, d) * (1 - smooth(k.d - 1, k.d + 2, d)), out = smooth(k.d + 14, k.d + 26, d) * (1 - smooth(k.d + 38, k.d + 66, d))
            let a = max(run, out * 0.8) * (1 - smooth(0.55, 1.15, u)) * track.paint
            if a > c.w { let p = [V3(0.02, 0.55, 0.85), V3(1, 0.32, 0.03), V3(0.75, 0.08, 0.6)]; c = V4(p[(i + (run > out ? 0 : 1)) % 3], a) }
        }
        return c
    }

    /// Eis: Bänder mitten auf der Piste und Streifen am hochgezogenen Rand
    private func placeIce() {
        var g = RNG(track.seed &* 577 &+ 3), d: Float = 110, i = 0
        while d < length - 120 {
            let l = g.range(45, 95) * (track.theme == .glacier ? 1.3 : 1), side: Float = g.next() < 0.5 ? -1 : 1
            if i % 2 == 0 { ice.append(Ice(d0: d, d1: d + l, u: side * g.range(0.2, 0.5) * track.halfWidth, w: g.range(2, 3.2), edge: 0)) }
            else { ice.append(Ice(d0: d, d1: d + l, u: 0, w: g.range(2.4, 3.4), edge: side)) }
            i += 1; d += l * 0.6 + g.range(35, 85) * (track.theme == .glacier ? 0.6 : 1) * (1 - 0.7 * icy)
        }
        if icy > 0 { for i in ice.indices { ice[i].w *= 1 + 0.6 * icy } }
        ice.removeAll { p in caves.contains { p.d1 > $0.a - 5 && p.d0 < $0.b + 5 } }
        for c in caves where ![.lava, .mine, .blossom, .candy].contains(track.theme) { ice.append(Ice(d0: c.a + 4, d1: c.b + 10, u: -2.5, w: 4.2, edge: 0)) }      // Höhlenboden
        ice.removeAll { p in track.rivers.contains { p.d1 > $0.d - 14 && p.d0 < $0.d + 14 } || (track.theme == .powder && p.edge == 0) }
        ice.removeAll { p in track.straits.contains { p.d1 > $0.a - 10 && p.d0 < $0.b + 10 } || carts.contains { p.d1 > $0.d - 4 && p.d0 < $0.d + 4 } || brooks.contains { p.d1 > $0.d - 10 && p.d0 < $0.d + 10 } }
        if flow { ice.removeAll { $0.edge != 0 }; for i in ice.indices { ice[i].w *= 0.75 } }      // an den Wänden ist Farbe statt Eis
        ice.sort { $0.d0 < $1.d0 }
        // kein Eis unter Schanzen: davor enden oder dahinter beginnen
        ice = ice.compactMap { p in
            var p = p
            for k in kickers {
                let lo = k.d - k.len - 1, hi = k.d + 14
                guard p.d1 > lo, p.d0 < hi, abs(kickerX(k, k.d) - iceX(p, k.d)) < k.halfW + p.w + 0.5 else { continue }
                if lo - p.d0 > p.d1 - hi { p.d1 = lo } else { p.d0 = hi }
            }
            return p.d1 - p.d0 >= 24 ? p : nil
        }
    }
    func iceX(_ p: Ice, _ d: Float) -> Float {
        p.edge != 0 ? center(d) + p.edge * (halfW(d) - 0.6) : center(d) + p.u + 1.6 * sin(d / 19 + p.d0)
    }
    /// 0 = Schnee, 1 = blankes Eis
    func iceAt(_ x: Float, _ d: Float) -> Float {
        var v: Float = 0
        for p in ice where d > p.d0 && d < p.d1 {
            let ends = smooth(p.d0, p.d0 + 9, d) * (1 - smooth(p.d1 - 12, p.d1, d))
            v = max(v, (1 - smooth(0.55, 1.15, abs(x - iceX(p, d)) / p.w)) * ends)
        }
        if let s = strait(d) { v = max(v, 0.46 * smooth(s.a, s.a + 14, d) * (1 - smooth(s.b - 14, s.b, d))) }
        return v
    }
    // MARK: Lava
    private func placeLava() {
        guard track.theme == .lava else { return }
        var g = RNG(track.seed &* 313 &+ 1), d: Float = 130
        while d < length - 60 {
            let l = g.range(70, 190), s: Float = g.next() < 0.5 ? -1 : 1
            if !nearCave(d, 12) && !nearCave(d + l, 12) && !caves.contains(where: { $0.a > d && $0.b < d + l }) && stride(from: d - 10, through: d + l + 10, by: 10).allSatisfy({ altCenter($0) == nil }) {
                lava.append(Ice(d0: d, d1: d + l, u: g.range(5.5, 9), w: g.range(1.6, 3), edge: s))
            }
            d += l * 0.45 + g.range(10, 40)
        }
        for c in caves { for s in [Float(-1), 1] { lava.append(Ice(d0: c.a + 2, d1: c.b - 2, u: 2.7, w: 1.5, edge: s)) } }
    }
    /// 1 = flüssige Lava
    func lavaAt(_ x: Float, _ d: Float) -> Float {
        var v: Float = 0
        for p in lava where d > p.d0 && d < p.d1 {
            let X = center(d) + p.edge * (halfW(d) + p.u + (p.u > 4 ? 1.5 * sin(d / 13 + p.d0) : 0.4 * sin(d / 7)))
            let w = p.w * (0.8 + 0.4 * noise(d / 5, p.d0))
            v = max(v, (1 - smooth(0.7, 1.15, abs(x - X) / w)) * smooth(p.d0, p.d0 + 8, d) * (1 - smooth(p.d1 - 8, p.d1, d)))
        }
        return v
    }

    // MARK: Gebäude: je Strecke andere, alle massiv
    private func solid(_ k: Tree) { for b in Int(floor((-k.pos.z - k.r) / 8))...Int(floor((-k.pos.z + k.r) / 8)) { buckets[b, default: []].append(k) } }
    private func placeSites() {
        var g = RNG(track.seed &* 443 &+ 17), d: Float = 150
        let kinds: [SiteKind]
        switch track.theme {
        case .alpine: kinds = [.hut, .chapel, .hut, .keep]
        case .city: kinds = [.tower]
        case .glacier: kinds = [.igloo, .station, .igloo]
        case .ridge: kinds = [.keep, .hut, .chapel, .keep]
        case .lava: kinds = [.temple]
        case .powder: kinds = [.hut, .chapel, .hut, .keep]
        case .valley: kinds = [.hut, .chapel, .hut]
        case .avalanche: kinds = [.hut, .barrier, .keep, .barrier]
        case .mine: kinds = [.headframe, .shed, .shed]
        case .sea: kinds = [.igloo, .lighthouse, .station, .igloo]
        case .storm: kinds = [.turbine, .turbine, .turbine, .station]
        case .blossom: kinds = [.pagoda, .shed, .pagoda]
        case .candy: kinds = [.ginger, .cake, .ginger]
        case .flow: kinds = [.hut]
        }
        for v in track.viaducts {
            var q = Viaduct(d: v, x0: -min(120, path.lim(v, -1) - 4), x1: min(120, path.lim(v, 1) - 4), y: base(v) + 27, piers: []), x = q.x0 + 8
            while x < q.x1 { if offTrack(x, v) > 3.2 { let p = V3(x, terrain(x, v), -v); q.piers.append(p); solid(Tree(pos: p, h: 60, r: 1.7)) }; x += 15 }
            viaducts.append(q)
        }
        while d < length - 110 {
            let kind = kinds[Int(g.next() * (Float(kinds.count) - 0.01))]
            for s in [Float(-1), 1] where g.next() < (track.theme == .city || track.theme == .storm ? 0.85 : flow ? 0.12 : 0.5) {
                var (r, t): (Float, Float)
                switch kind {
                case .tower: (r, t) = (8, g.range(13, 30)); case .temple: (r, t) = (9, g.range(14, 22)); case .igloo: (r, t) = (3.6, g.range(8, 14))
                case .station: (r, t) = (6, g.range(12, 18)); case .keep: (r, t) = (4.2, g.range(10, 18)); case .chapel: (r, t) = (5.5, g.range(11, 15)); case .hut: (r, t) = (6.5, g.range(11, 13))
                case .turbine: (r, t) = (2.2, g.range(7, 13)); case .headframe: (r, t) = (6, g.range(12, 18)); case .shed: (r, t) = (5.5, g.range(10, 15)); case .lighthouse: (r, t) = (3.4, g.range(9, 16))
                case .pagoda: (r, t) = (6.5, g.range(12, 19)); case .ginger: (r, t) = (5.5, g.range(10, 14)); case .cake: (r, t) = (6, g.range(11, 17)); case .barrier: (r, t) = (4, g.range(9, 18))
                }
                if flow { t += 9 }
                let x = center(d) + s * (halfW(d) + t)
                if ![-r, 0, r].allSatisfy({ path.inside(x, d + $0, r + 3) }) { continue }
                if [-r, 0, r].contains(where: { offTrack(x, d + $0) < r + 1.5 || lavaAt(x, d + $0) > 0.1 }) || nearCave(d, r + 14) || nearRiver(d, r + 18) || strait(d, r + 10) != nil || carts.contains(where: { abs(d - $0.d) < r + 5 }) || track.drops.contains(where: { abs(d - $0 - 25) < 45 }) || track.viaducts.contains(where: { abs(d - $0) < r + 5 }) { continue }
                if cutZone(x, d) { continue }
                sites.append(Site(d: d, side: s, t: t, r: r, kind: kind)); solid(Tree(pos: V3(x, terrain(x, d), -d), h: 30, r: r * 0.85))
            }
            d += track.theme == .city ? g.range(24, 44) : g.range(65, 130)
        }
    }
    /// Anlauf und Landung der großen Rampen am Hang bleiben frei
    func lane(_ x: Float, _ d: Float, _ m: Float) -> Bool { flow && kickers.contains { $0.big && d > $0.d - 60 && d < $0.d + 80 && abs(x - kickerX($0, d)) < $0.halfW + 2 + m } }
    /// Freier Platz für Bäume und Felsen?
    private func built(_ x: Float, _ d: Float, _ m: Float) -> Bool {
        if lane(x, d, m) { return true }
        if cutZone(x, d) { if m >= 2 { return true }; let v = sin(x * 12.9898 + d * 78.233) * 43758.547; if v - floor(v) > 0.2 { return true } }
        return         sites.contains { abs($0.d - d) < $0.r + m && abs(center($0.d) + $0.side * (halfW($0.d) + $0.t) - x) < $0.r + m } || viaducts.contains { abs($0.d - d) < 4 + m } || lavaAt(x, d) > 0.05 || nearRiver(d, 17 + m * 0.5) || strait(d, 8 + m) != nil || carts.contains { abs(d - $0.d) < 3 + m }
    }
    /// Tiefschnee: überall neben der Piste, auf der Pulverstrecke auch mittendrin
    func powderAt(_ x: Float, _ d: Float) -> Float {
        if nearCave(d, 2) || nearRiver(d, 12) || strait(d, 5) != nil || d < 110 || d > length - 60 { return 0 }
        return track.theme == .powder ? 1 : track.theme == .lava ? 0 : smooth(0.3, 2, offTrack(x, d))
    }
    private func placeRocks() {
        var g = RNG(track.seed &* 991 &+ 5)
        func rock(_ d: Float, _ s: Float, _ t: Float, _ rad: Float, _ h: Float) {
            let x = center(d) + s * (halfW(d) + t); if !path.inside(x, d, rad + 2) || offTrack(x, d) < rad + 1.2 || (nearCave(d, rad + 3) && offTrack(x, d) < rad + 17) || built(x, d, rad + 1) { return }
            let k = Tree(pos: V3(x, terrain(x, d), -d), h: h, r: rad)
            rocks.append(k); for b in Int(floor((d - rad) / 8))...Int(floor((d + rad) / 8)) { buckets[b, default: []].append(k) }
        }
        var d: Float = 135
        while d < length - 90 {
            let s: Float = g.next() < 0.5 ? -1 : 1, big = g.next() < 0.4, rad = big ? g.range(5, 9.5) : g.range(1.6, 3.6)
            rock(d, s, rad + g.range(2.5, 14) + (flow ? 9 : 0), rad, rad * g.range(1.0, 1.7))
            if g.next() < 0.5 { let q = g.range(1.2, 2.6); rock(d + rad + g.range(1, 5), s, q + g.range(3, 12) + (flow ? 9 : 0), q, q * 1.2) }
            d += g.range(14, 42) * (flow ? 2.6 : 1)
        }
        for c in track.canyons {        // Felsschlucht: hohe, runde Wände links und rechts
            var e = c.a + 14
            while e < c.b - 8 { for s in [Float(-1), 1] { let q = g.range(6.5, 9); rock(e + g.range(-2, 2), s, q + g.range(1.4, 3), q, g.range(17, 25)) }; e += g.range(10, 13) }
        }
        // Tore dort, wo niemand hindurchfliegt oder -springt
        func calm(_ d: Float) -> Bool { !path.turning(d, 25, 25) && !nearCave(d, 25) && !nearRiver(d, 40) && strait(d, 20) == nil && !carts.contains { abs($0.d - d) < 25 } && !jellies.contains { abs($0.d - d) < 25 } && altCenter(d) == nil && altCenter(d + 20) == nil && altCenter(d - 20) == nil && !kickers.contains { d > $0.d - 22 && d < $0.d + 24 } }
        d = 150; var i = 0
        if flow { rockGates = track.canyons.map { $0.a + 24 } }
        while d < length - 160 && !flow { if calm(d) { if i % 3 == 2 { rockGates.append(d) } else { gates.append(d) }; i += 1; d += 270 } else { d += 6 } }
        for q in rockGates where !flow { for s in [Float(-1), 1] { rock(q, s, 9, 7, 17) } }
    }

    private func plantTrees() {
        var g = RNG(4711 &+ track.seed &* 31)
        var d: Float = -40
        if flow {        // Riesenbäume dicht an der Rinne
            var e: Float = 135
            while e < length - 70 {
                let s: Float = g.next() < 0.5 ? -1 : 1, t = g.range(14, 40), x = center(e) + s * (halfW(e) + t), r = g.range(0.85, 1.35)
                let free = offTrack(x, e) > 9 && path.inside(x, e, 6) && !built(x, e, 4) && canyon(e) < 0.1 && !rocks.contains { simd_length(V2($0.pos.x - x, $0.pos.z + e)) < $0.r + r + 1 }
                    && !rails.contains { q in e > q.d0 - 6 && e < q.d1 + 6 && q.pts.contains { abs($0.z + e) < 6 && abs($0.x - x) < r + 3 } }
                if free { let k = Tree(pos: V3(x, terrain(x, e), -e), h: g.range(27, 42), r: r); trees.append(k); solid(k) }
                e += g.range(20, 46)
            }
        }
        while d < maxD - 20 {
            d += g.range(0.4, 1.7) / track.forest
            let side: Float = g.next() < 0.5 ? -1 : 1
            let t = (flow ? 15 : 8) + 78 * pow(g.next(), 1.3)
            let x = center(d) + side * (halfW(d) + t)
            if !path.inside(x, d, 3) || offTrack(x, d) < 7 || (nearCave(d, 4) && offTrack(x, d) < 17) { continue }
            if noise(x / 30 + 50, d / 30) < (flow ? 0.56 : 0.33) || built(x, d, 1.5) { continue }
            let h = g.range(5, 12) * (flow ? 1.35 : 1)
            if flow && trees.contains(where: { $0.h > 24 && abs($0.pos.z + d) < 4 && abs($0.pos.x - x) < 4 }) { continue }
            if rocks.contains(where: { abs($0.pos.z + d) < $0.r + 1 && abs($0.pos.x - x) < $0.r + 1 }) { continue }
            let t0 = Tree(pos: V3(x, terrain(x, d) - 0.3, -d), h: h, r: 0.35 + h * 0.03)
            trees.append(t0); buckets[Int(floor(d / 8)), default: []].append(t0)
        }
    }
    /// Platz für ein großes Bauwerk: Bäume weg, das Gebäude selbst ist fest
    func block(_ p: V3, clear: Float, solid: Float) {
        func away(_ t: Tree) -> Bool { simd_length(V2(t.pos.x - p.x, t.pos.z - p.z)) < clear }
        trees.removeAll(where: away); for k in buckets.keys { buckets[k]!.removeAll(where: away) }
        let b = Int(floor(-p.z / 8)); for k in b - 1...b + 1 { buckets[k, default: []].append(Tree(pos: p, h: 20, r: solid)) }
    }
    func treeHit(_ p: V3, _ room: Float = 0.35) -> Tree? {
        let b = Int(floor(-p.z / 8))
        for k in b - 1...b + 1 {
            for t in buckets[k] ?? [] {
                if p.y < t.pos.y + t.h * 0.8 && simd_length(V2(p.x - t.pos.x, p.z - t.pos.z)) < t.r + room { return t }
            }
        }
        return nil
    }
}
