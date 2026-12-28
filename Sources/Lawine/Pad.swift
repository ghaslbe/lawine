import GameController

/// Ein Controller, unabhängig von der Marke. Die vier Knöpfe zählen nach ihrer Lage, nicht nach der Aufschrift.
/// macOS meldet beim Switch Pro Controller und beim Joy-Con-Paar die Aufschrift (A sitzt rechts, B unten).
struct Pad {
    enum Kind { case standard, nintendo, single }
    var kind = Kind.standard
    var down = false, right = false, left = false, up = false
    var l1 = false, r1 = false, l2 = false, r2 = false, menu = false, back = false, any = false
    var stick = V2(), cross = V2()

    static func kind(_ category: String) -> Kind {
        if category.hasSuffix("Joy-Con (L)") || category.hasSuffix("Joy-Con (R)") { return .single }
        return category == "Switch Pro Controller" || category.hasSuffix("Joy-Con (L/R)") ? .nintendo : .standard
    }
    /// Gemeldete Knöpfe A, B, X, Y nach Lage sortieren
    mutating func face(a: Bool, b: Bool, x: Bool, y: Bool) {
        switch kind {
        case .standard: (down, right, left, up) = (a, b, x, y)
        case .nintendo: (down, right, left, up) = (b, a, y, x)
        case .single: (down, right, left, up) = (a, x, b, y)      // einzeln, quer gehalten
        }
    }
    init(kind: Kind) { self.kind = kind }
    init?(_ c: GCController) {
        kind = Self.kind(c.productCategory)
        if let p = c.extendedGamepad {
            face(a: p.buttonA.isPressed, b: p.buttonB.isPressed, x: p.buttonX.isPressed, y: p.buttonY.isPressed)
            l1 = p.leftShoulder.isPressed; r1 = p.rightShoulder.isPressed; l2 = p.leftTrigger.value > 0.3; r2 = p.rightTrigger.value > 0.3
            menu = p.buttonMenu.isPressed || kind == .nintendo && p.buttonOptions?.isPressed == true
            back = p.rightThumbstickButton?.isPressed == true || p.rightThumbstick.yAxis.value < -0.6
            stick = V2(p.leftThumbstick.xAxis.value, p.leftThumbstick.yAxis.value); cross = V2(p.dpad.xAxis.value, p.dpad.yAxis.value)
            any = p.allButtons.contains { $0.isPressed }
        } else if kind == .single {      // ein einzelner Joy-Con hat nur einen Stick und zwei Schultertasten
            let p = c.physicalInputProfile
            func on(_ n: String...) -> Bool { n.contains { p.buttons[$0]?.isPressed == true } }
            func dir(_ n: String) -> V2 { p.dpads[n].map { V2($0.xAxis.value, $0.yAxis.value) } ?? V2() }
            face(a: on(GCInputButtonA), b: on(GCInputButtonB), x: on(GCInputButtonX), y: on(GCInputButtonY))
            l1 = on(GCInputLeftShoulder); r1 = on(GCInputRightShoulder); l2 = on(GCInputLeftTrigger); r2 = on(GCInputRightTrigger)
            menu = on(GCInputButtonMenu, GCInputButtonOptions); back = on(GCInputLeftThumbstickButton)
            stick = dir(GCInputLeftThumbstick); cross = dir(GCInputDirectionPad)
            any = p.allButtons.contains { $0.isPressed }
        } else { return nil }
    }
}
