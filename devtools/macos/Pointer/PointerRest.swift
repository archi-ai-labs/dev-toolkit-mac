/// Why the Mac keeps its own arrow although the companion was asked for. The dot is only ever shown together with the companion:
/// a dot alone looks like something broken, and nobody knows where it comes from.
enum PointerRest: Equatable {
    /// Reduce Motion is on in macOS.
    case still
    /// The Mac was in trouble for so long that the companion went away.
    case heavy
    /// Another Mac's window is in front (Tools/StepBack.swift): that Mac draws its own.
    case watching
    /// This Mac cannot draw the companion.
    case cannotDraw

    /// nil: nothing keeps it away, the dot and the companion may show. `draws` is asked last: finding out costs something.
    static func now(still: Bool, away: Bool, watching: Bool = false, draws: () -> Bool) -> PointerRest? {
        if still { return .still }
        if away { return .heavy }
        if watching { return .watching }
        return draws() ? nil : .cannotDraw
    }
}
