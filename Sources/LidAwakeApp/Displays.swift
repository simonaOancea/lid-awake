import CoreGraphics

/// Whether an external display is in use. The app reports this in every
/// request, because the guard runs outside the desktop session. Spec 3.2.
enum Displays {
    static func externalInUse() -> Bool {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return false }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &displays, &count) == .success else { return false }
        return displays.prefix(Int(count)).contains { CGDisplayIsBuiltin($0) == 0 }
    }

    /// What macOS lists, for the log. Virtual displays (Sidecar, AirPlay, some
    /// remote-desktop tools) are listed as external too.
    static func describe() -> String {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success else { return "display list unreadable" }
        guard count > 0 else { return "no display online" }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &displays, &count) == .success else { return "display list unreadable" }
        return displays.prefix(Int(count)).map { display in
            "\(CGDisplayIsBuiltin(display) != 0 ? "built-in" : "external") id=\(display)"
                + " vendor=\(CGDisplayVendorNumber(display)) model=\(CGDisplayModelNumber(display))"
        }.joined(separator: "; ")
    }
}
