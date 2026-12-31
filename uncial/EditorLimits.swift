import Foundation
import Observation

/// How long a text may be for what the editor does with it, in the units the text view counts in
/// (an `NSString`'s length). What the editor works out for a look is in proportion to the whole text
/// at every change of it: the pass, away from the main thread, is the look's delay, and on the main
/// thread stand a copy of the text at every keystroke and the difference when a pass lands. Measured
/// in the app's own document view: at two million characters Live Preview's look is 0.8 s behind the
/// typing and a window's first look takes a second; at five million the source look's colors are two
/// seconds behind and a keystroke is 12 ms. Past these lengths the text gets less: the source look in
/// place of Live Preview, then no colors, which costs a keystroke nothing more.
nonisolated struct EditorLimits: Equatable, Sendable {
    /// Live Preview renders a text of this length at most; a longer one gets the source look.
    var livePreview = 2_000_000
    /// The source look is colored up to this length; a longer text is plain.
    var coloring = 5_000_000

    static let standard = EditorLimits()

    /// The longest text that is styled in `presentation`.
    func styled(in presentation: EditorPresentation) -> Int {
        presentation == .inline ? min(livePreview, coloring) : coloring
    }

    /// The look a text of `length` is shown in when `asked` is asked for.
    func presentation(for asked: EditorPresentation, length: Int) -> EditorPresentation {
        asked == .inline && length > livePreview ? .source : asked
    }

    /// What a text of `length` gets of the look `asked`.
    func treatment(of asked: EditorPresentation, length: Int) -> EditorTreatment {
        if length > coloring { return .plain }
        return presentation(for: asked, length: length) == asked ? .full : .source
    }
}

/// What a text gets of the look its mode asks for (`EditorLimits`).
nonisolated enum EditorTreatment: Equatable, Sendable {
    /// The look that was asked for.
    case full
    /// Live Preview was asked for and the text is too long for it: the source look, colored.
    case source
    /// Too long to style: the plain text.
    case plain

    /// What the status bar says of it; nil when there is nothing to say.
    var notice: String? {
        switch self {
        case .full: nil
        case .source: String(localized: "Too long for Live Preview: shown as source")
        case .plain: String(localized: "Too long to color: shown as plain text")
        }
    }

    /// The same at more length, for the notice's tooltip.
    var explanation: String? {
        switch self {
        case .full: nil
        case .source: String(localized: "Live Preview renders documents of up to two million characters. A longer one is shown as in Raw Editor.")
        case .plain: String(localized: "Markdown is colored in documents of up to five million characters. A longer one is shown as plain text.")
        }
    }
}

/// What the editor makes of the document in a window, for the status bar: an object of its own, so
/// that only the status bar is drawn again when it changes.
@Observable
final class EditorNotice {
    var treatment = EditorTreatment.full
}
