import AppKit
import SwiftUI
import UncialCore

/// Plain-text Markdown editor: SF Mono, soft wrap, no smart substitutions, native find bar and undo,
/// Markdown-aware coloring, optional line numbers, and scroll reporting for Split View sync.
struct MarkdownTextView: NSViewRepresentable {
    let text: String
    /// Colors, fonts and the cache key of the diagrams drawn in Live Preview.
    let theme: Theme
    /// Body size in points (headings scale from it).
    let fontSize: CGFloat
    let showsLineNumbers: Bool
    let autoPairing: Bool
    let continueLists: Bool
    let presentation: EditorPresentation
    /// How long a text may be for that look and for any (`EditorLimits`).
    var limits = EditorLimits.standard
    /// Center a readable column in the inline presentation.
    let readableWidth: Bool
    /// Let a table too wide for that column take the window's width (`AppSettings.wideTables`).
    var widensTables = false
    /// The document's directory, for relative link and image destinations.
    let baseURL: URL?
    /// Whether http(s) images are fetched for Live Preview (`AppSettings.loadRemoteContent`).
    let loadsRemoteImages: Bool
    /// Where a local image or linked file is looked for when it is not where the document says.
    let attachmentSearch: AttachmentSearch
    /// Where a pasted or dropped file is put (`AppSettings.attachmentDestination`).
    let attachmentDestination: AttachmentImporter.Destination
    /// 1-based fractional document line to scroll to; a new token performs the scroll.
    var scrollTarget: ScrollTarget?
    /// Receives the text view so menu commands (Edit ▸ Find) can address it.
    let handle: EditorHandle
    let onChange: (String) -> Void
    /// Called with the 1-based fractional line at the top of the visible area when the user scrolls.
    var onScroll: ((Double) -> Void)?
    /// Called with where the rendered link under the pointer leads (Live Preview), nil when it is over none.
    var onHoverLink: ((String?) -> Void)?
    /// Called with what the text gets of the look that was asked for, at first and whenever it changes.
    var onTreatment: ((EditorTreatment) -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(onChange: onChange, onScroll: onScroll) }

    /// Whether two strings are one: the same storage, which a string handed on and handed back is.
    /// Asked of two values that are kept as Swift strings, and never inlined: asked of the text view's
    /// own string where it is read, an optimized build takes the view's backing store for the object,
    /// and no copy of it is ever that.
    @inline(never)
    static func isSameObject(_ one: String, _ other: String?) -> Bool {
        guard let other else { return false }
        return (one as NSString) === (other as NSString)
    }

    /// The editor's views as the app builds them: a `ThemedTextView` (TextKit 1: `NSLayoutManager` gives
    /// the glyph ↔ point ↔ line math the sync needs and the glyph properties the inline presentation
    /// needs) as the document of a scroll view, with the line-number ruler; text and settings come after.
    static func makeScrollView() -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true

        let textView = ThemedTextView.standalone()
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: scrollView.contentSize.width, height: CGFloat.greatestFiniteMagnitude)
        textView.isRichText = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = true
        textView.isGrammarCheckingEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.usesFontPanel = false
        textView.importsGraphics = false
        textView.textContainerInset = NSSize(width: 16, height: 16)
        scrollView.documentView = textView
        scrollView.hasVerticalRuler = true
        scrollView.verticalRulerView = LineNumberRulerView(textView: textView, scrollView: scrollView)
        return scrollView
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = Self.makeScrollView()
        guard let textView = scrollView.documentView as? ThemedTextView else { return scrollView }
        textView.delegate = context.coordinator
        textView.autoPairingEnabled = autoPairing
        textView.continuesLists = continueLists
        textView.limits = limits
        // A text too long for Live Preview has the source look from the start.
        let shown = limits.presentation(for: presentation, length: (text as NSString).length)
        textView.presentation = shown
        textView.readableWidth = readableWidth
        textView.widensTables = widensTables
        textView.baseURL = baseURL
        textView.loadsRemoteImages = loadsRemoteImages
        textView.attachmentSearch = attachmentSearch
        textView.attachmentDestination = attachmentDestination
        textView.theme = theme
        textView.string = text
        textView.fontSize = fontSize
        textView.showsLineNumbers = showsLineNumbers
        textView.onHoverLink = onHoverLink
        context.coordinator.textView = textView
        context.coordinator.observeScrolling(of: scrollView)
        handle.textView = textView
        // Live Preview's tables, diagrams and formulas are drawn on the stage: it starts with the view.
        if shown == .inline, !TestHost.isRunning { DiagramWebRenderer.shared.warmUp(theme: theme) }
        context.coordinator.report(limits.treatment(of: presentation, length: textView.textStorage?.length ?? 0), to: onTreatment)
        // The editor has the keys when it comes into its window: new, and when a mode brings it back.
        textView.onEnterWindow = { [weak textView] in
            DispatchQueue.main.async {
                guard let textView else { return }
                textView.window?.makeFirstResponder(textView)
            }
        }
        DispatchQueue.main.async {
            textView.window?.makeFirstResponder(textView)
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? ThemedTextView else { return }
        context.coordinator.onChange = onChange
        context.coordinator.onScroll = onScroll
        textView.onHoverLink = onHoverLink
        textView.fontSize = fontSize
        textView.showsLineNumbers = showsLineNumbers
        textView.autoPairingEnabled = autoPairing
        textView.continuesLists = continueLists
        textView.baseURL = baseURL
        textView.loadsRemoteImages = loadsRemoteImages
        textView.attachmentSearch = attachmentSearch
        textView.attachmentDestination = attachmentDestination
        textView.theme = theme
        textView.readableWidth = readableWidth
        textView.widensTables = widensTables
        textView.limits = limits
        // The text the editor itself just handed over comes back here at every keystroke, and the one
        // it was last found to hold at every other update (a scroll of the other pane): it is known by
        // the object it is, without reading both texts through to find them alike.
        if !Self.isSameObject(text, context.coordinator.lastText) {
            if textView.plainText != text { textView.replaceText(with: text) }
            context.coordinator.holds(text)
        }
        // The look the mode asks for, or the one this text can have: it may have grown past Live
        // Preview's length, or come back under it, by what was just typed.
        let length = textView.textStorage?.length ?? 0
        let shown = limits.presentation(for: presentation, length: length)
        if textView.presentation != shown {
            textView.presentation = shown
            if shown == .inline, !TestHost.isRunning { DiagramWebRenderer.shared.warmUp(theme: theme) }
        }
        context.coordinator.report(limits.treatment(of: presentation, length: length), to: onTreatment)
        if let scrollTarget, scrollTarget.token != context.coordinator.appliedToken {
            context.coordinator.appliedToken = scrollTarget.token
            textView.scroll(toLine: scrollTarget.line - 1)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var onChange: (String) -> Void
        var onScroll: ((Double) -> Void)?
        var appliedToken = 0
        /// The text the view is known to hold: the one last handed to `onChange`, or the model's as it
        /// was last compared with the view's.
        private(set) var lastText: String?
        weak var textView: ThemedTextView?
        private var boundsObserver: NSObjectProtocol?

        init(onChange: @escaping (String) -> Void, onScroll: ((Double) -> Void)?) {
            self.onChange = onChange
            self.onScroll = onScroll
        }

        deinit {
            if let boundsObserver {
                NotificationCenter.default.removeObserver(boundsObserver)
            }
        }

        func observeScrolling(of scrollView: NSScrollView) {
            let clipView = scrollView.contentView
            clipView.postsBoundsChangedNotifications = true
            boundsObserver = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification, object: clipView, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, let textView = self.textView, !textView.isProgrammaticScroll else { return }
                    self.onScroll?(textView.visibleTopLine() + 1)
                }
            }
        }

        /// The view's text was found to be `text`.
        func holds(_ text: String) {
            lastText = text
        }

        /// What the text was last said to get of its look.
        private var reported: EditorTreatment?

        /// Says what the text gets of its look, when that is news: in the main thread's next turn,
        /// out of the view's update this comes from.
        func report(_ treatment: EditorTreatment, to receiver: ((EditorTreatment) -> Void)?) {
            guard treatment != reported, let receiver else { return }
            reported = treatment
            DispatchQueue.main.async { receiver(treatment) }
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? ThemedTextView else { return }
            let text = textView.plainText
            lastText = text
            onChange(text)
            textView.textChanged()
        }
    }
}

/// NSTextView that colors Markdown from the theme's palette (or renders it in place, see
/// `presentation`), follows light/dark switches, closes pairs as you type, and converts between
/// scroll positions and document lines.
final class ThemedTextView: NSTextView {
    /// How long a text may be to be styled, in each look (`EditorLimits`): a longer one keeps the
    /// plain look (`keepPlain()`). Reading it, styling it and laying it out, even aside and a stretch
    /// at a time, is seconds.
    var limits = EditorLimits.standard
    private var highlightingLimit: Int { limits.styled(in: presentation) }
    /// A text longer than this gets no pass on the main thread at all: every one is worked out aside
    /// (`styleAside()`) and its layout is completed a stretch at a time. Reading, styling and laying
    /// out 100,000 characters whole is a tenth of a second, which a window that opens or changes its
    /// look can take; 185,000 were 160 to 210 ms, and a million more than a second.
    var wholePassLimit = 100_000

    /// The TextKit 1 stack the app uses: storage → `InlineLayoutManager` → container → view, with
    /// the view as the layout manager's delegate (glyph hiding) and non-contiguous layout on.
    static func standalone() -> ThemedTextView {
        let storage = NSTextStorage()
        let layoutManager = InlineLayoutManager()
        layoutManager.allowsNonContiguousLayout = true
        storage.addLayoutManager(layoutManager)
        let container = PageTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = InlineStyle.lineFragmentPadding
        layoutManager.addTextContainer(container)
        let textView = ThemedTextView(frame: .zero, textContainer: container)
        layoutManager.delegate = textView
        layoutManager.willDrawPicture = { [weak textView] in textView?.pictures.willDraw($0) }
        layoutManager.charactersChanged = { [weak textView] in textView?.charactersChanged(whole: $0) }
        textView.pictures.onLoad = { [weak textView] in
            guard let textView else { return }
            textView.setNeedsDisplay(textView.visibleRect)
        }
        textView.registerForDraggedTypes(textView.readablePasteboardTypes)
        return textView
    }

    /// Body size in points; 13 is the system size.
    var fontSize: CGFloat = 13 {
        didSet { if fontSize != oldValue { applyStyle() } }
    }

    /// Line numbers (Show Line Numbers). The source look has them in the scroll view's ruler, a gutter
    /// of its own. Live Preview has them where the page has them: in the text's own left margin, drawn
    /// by `InlineLayoutManager` for the blocks the page numbers, and the ruler goes.
    var showsLineNumbers = false {
        didSet {
            guard showsLineNumbers != oldValue else { return }
            updateLineNumberRuler()
            updateInsets()
            if presentation == .inline { rehighlight() }
        }
    }

    private func updateLineNumberRuler() {
        guard let scrollView = enclosingScrollView else { return }
        let visible = showsLineNumbers && presentation != .inline
        if scrollView.rulersVisible != visible {
            scrollView.rulersVisible = visible
            // A ruler out of sight is not kept up to date.
            if visible { lineNumberView?.invalidate() }
        }
    }

    /// The inline presentation's styling for the current look.
    private var inlineStyle: InlineStyle {
        InlineStyle(style: style, numbersLines: showsLineNumbers)
    }

    /// Set while `scroll(toLine:)` moves the view so the bounds change is not reported as user scrolling.
    private(set) var isProgrammaticScroll = false
    private(set) var style = EditorStyle(theme: .default, isDark: false)
    /// Set while `rehighlight()` runs: a selection change it causes must not start another pass.
    private var isRehighlighting = false
    /// Set while `replaceText(with:)` swaps the string; its own pass settles the reveal.
    private var isReplacingText = false
    /// Where the text's lines start. A pass brings it; from a change of the text until then it is
    /// read from the text when first asked for. (It used to be the last pass's until the next one: a
    /// text replaced by a shorter one resizes and scrolls the view before that pass, the scroll asks
    /// for the line at the top, and a line of the longer text is out of the shorter one's range, which
    /// the text system answers with an exception.)
    private(set) var lineIndex: LineIndex {
        get {
            if lineIndexIsStale {
                lineIndexStore = LineIndex(text: plainText)
                lineIndexIsStale = false
            }
            return lineIndexStore
        }
        set {
            lineIndexStore = newValue
            lineIndexIsStale = false
        }
    }
    private var lineIndexStore = LineIndex(text: "")
    private var lineIndexIsStale = false
    /// Counts the changes of the text's characters; `styledEdits` is the count the text had when it
    /// was last styled: what the view knows of the text (`reading`, `markers`) is of the text as it
    /// is while the two agree. (The texts themselves were compared for that, at every caret move.)
    private var characterEdits = 0
    private var styledEdits = -1

    private func charactersChanged(whole: Bool) {
        characterEdits += 1
        lineIndexIsStale = true
        if whole { isUnstyled = true }
    }

    /// Set when another text was put in place of the whole text, until a pass has styled it. Its
    /// characters have the attributes of the first character of the text before (a heading's marker:
    /// all of it hidden), and what the view knows of the text counts in the one that is gone. A short
    /// text is styled before anything of that shows; a long one waits for its pass (`forgetLook()`).
    private var isUnstyled = false

    /// Gives a text that was put in whole the plain look, and forgets what was known of the text
    /// before, until the pass that is on its way aside is in.
    private func forgetLook() {
        // (The same text in another look is read as it was.)
        if currentReading == nil { reading = nil }
        makePlain()
        if presentation == .inline { hideUntilStyled() }
    }

    /// The plain look for all of the text, and nothing known of it but its characters.
    private func makePlain() {
        guard let textStorage else { return }
        markers = .empty
        revealed = NSRange(location: 0, length: 0)
        resolvedImages = []
        resolvedDiagrams = []
        resolvedTables = []
        resolvedMath = [:]
        resolvedHidden = []
        literalBlocks = []
        styledLength = textStorage.length
        typedEdit = nil
        if textStorage.length > 0 {
            textStorage.beginEditing()
            textStorage.setAttributes(style.baseAttributes, range: NSRange(location: 0, length: textStorage.length))
            textStorage.endEditing()
        }
        typingAttributes = style.baseAttributes
    }

    /// Set while a text too long to style has the plain look and nothing else: `keepPlain()` then
    /// has nothing to do.
    private var isPlain = false

    /// A text too long to style (`limits`) is plain, and nothing is worked out for it. It is given
    /// the plain look once (when it is put in, when it grows past the limit, when the style or the
    /// look asked for changes) and then stays as it is, but for what was just typed, which is given
    /// that look's own attributes. Such a text used to get a whole pass on the main thread at every
    /// keystroke, to find nothing to change: a copy of the text, the starts of its lines and a second
    /// text storage to compare with, 62 ms a keystroke at five million characters, when a text short
    /// enough to be styled took 12.
    private func keepPlain() {
        guard let textStorage else { return }
        // A pass on its way is of a text that was short enough.
        endAside()
        // What was typed gets the very attributes of the rest: the first character typed on a new
        // line comes with the default paragraph style, which the text view adds and the storage then
        // spreads over the paragraph, the same look in another dictionary. (Not what an input method
        // is still composing, which is marked by its attributes.)
        if isPlain, !isUnstyled, !hasMarkedText(), textStorage.editedMask.isEmpty, let edit = typedEdit, edit.isOne, edit.inserted > 0,
           edit.location + edit.inserted <= textStorage.length {
            textStorage.beginEditing()
            textStorage.setAttributes(style.baseAttributes, range: NSRange(location: edit.location, length: edit.inserted))
            textStorage.endEditing()
        }
        typedEdit = nil
        styledLength = textStorage.length
        _ = (layoutManager as? InlineLayoutManager)?.takeEditedRange()
        if isUnstyled || !isPlain {
            reading = nil
            readAside = nil
            makePlain()
            isUnstyled = false
            isPlain = true
            awaitsWidth = false
            showText()
        }
        lineNumberView?.invalidate()
    }

    /// How long a long text may stay out of sight while its look is worked out: after that it shows
    /// as it is, plain.
    static let longestBlank: TimeInterval = 0.7

    /// In Live Preview a long text is not drawn until its look is in: the plain text first, and then
    /// the same text as a page a fraction of a second later, is every line moving at once. (In the
    /// source look only the colors come later, and the text shows at once.)
    private func hideUntilStyled() {
        guard let layoutManager = layoutManager as? InlineLayoutManager, !layoutManager.hidesText else { return }
        layoutManager.hidesText = true
        setNeedsDisplay(visibleRect)
        perform(#selector(showText), with: nil, afterDelay: Self.longestBlank)
    }

    @objc private func showText() {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(showText), object: nil)
        guard let layoutManager = layoutManager as? InlineLayoutManager, layoutManager.hidesText else { return }
        layoutManager.hidesText = false
        setNeedsDisplay(visibleRect)
    }

    /// Whether the text is kept out of sight until its look is in, for tests.
    var hidesText: Bool { (layoutManager as? InlineLayoutManager)?.hidesText ?? false }

    /// What the text was read as, when it is this text's still.
    private var currentReading: Reading? { styledEdits == characterEdits ? reading : nil }

    /// The text as a string of Swift's own, copied out of the text storage in one piece. `string` is
    /// the storage behind a bridge: it costs nothing to take and much to read, and two of them are
    /// told apart character by character through that bridge (35 ms for a million characters, which
    /// the model, the observation of it and SwiftUI each did at every keystroke). This one takes a
    /// millisecond for a million characters, and two of them compare as memory does.
    var plainText: String {
        if let copy = plainTextCopy, copy.edits == characterEdits { return copy.text }
        guard let storage = textStorage?.mutableString, storage.length > 0 else { return "" }
        var units = [unichar](repeating: 0, count: storage.length)
        storage.getCharacters(&units, range: NSRange(location: 0, length: storage.length))
        let text = String(decoding: units, as: UTF16.self)
        plainTextCopy = (characterEdits, text)
        return text
    }
    /// The copy last made, for as long as the text is the same: after a keystroke the model asks for
    /// it and then the pass does.
    private var plainTextCopy: (edits: Int, text: String)?
    private var lineNumberView: LineNumberRulerView? { enclosingScrollView?.verticalRulerView as? LineNumberRulerView }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyStyle()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // NSTextView registers its own drag types on the way into a window; ours must be there too.
        registerForDraggedTypes(readablePasteboardTypes)
        applyStyle()
        if window != nil { onEnterWindow?() }
    }

    /// Called when the view has come into a window: the first time, and again when a pane that was
    /// kept out of sight shows (`SplitPanes`).
    var onEnterWindow: (() -> Void)?

    private func applyStyle() {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        // A style is its theme, its appearance and its size.
        let isSameStyle = style.theme == theme && style.isDark == isDark && style.size == fontSize
        style = EditorStyle(theme: theme, isDark: isDark, size: fontSize)
        backgroundColor = style.background
        insertionPointColor = style.foreground
        enclosingScrollView?.backgroundColor = style.background
        // A rendered link is followed by a click, as on the page (the caret's line shows no links).
        linkTextAttributes = [.foregroundColor: style.page.accent, .cursor: NSCursor.pointingHand]
        updateInsets()
        if let layoutManager = layoutManager as? InlineLayoutManager {
            layoutManager.smoothsFonts = !(presentation == .inline && style.typography.isAntialiased)
            layoutManager.style = style
            layoutManager.revealBackground = inlineStyle.revealBackground
            layoutManager.revealPadding = InlineStyle.revealPadding * style.scale
            layoutManager.calloutColors = Dictionary(uniqueKeysWithValues: Callouts.Role.allCases.map { ($0, style.calloutColor(for: $0)) })
        }
        // The view moving into its window and the system reporting its appearance come here with the
        // style the text has already: a pass would find nothing to change, and takes its time to find
        // that (two of them, 30 to 50 ms each, while a window of 85,000 characters opened).
        if isSameStyle, currentReading != nil { return }
        // Nor one more for a look that is on its way aside already.
        if isSameStyle, isStyledAside { return }
        // A long text in another theme, appearance or size has nothing of the old one while its look
        // is worked out aside: dark letters stood on the dark page for that moment.
        if !isSameStyle { isUnstyled = true }
        rehighlight()
    }

    /// Replaces the whole text after an external change (reload, another editor): caret kept in
    /// range, undo history and tracked pairs dropped. The old markers describe the old text, so
    /// they go first, and the reveal waits for the pass at the end.
    func replaceText(with text: String) {
        let selection = selectedRange()
        markers = .empty
        isReplacingText = true
        string = text
        let length = (text as NSString).length
        let location = min(selection.location, length)
        setSelectedRange(NSRange(location: location, length: min(selection.length, length - location)))
        isReplacingText = false
        undoManager?.removeAllActions()
        pairing.reset()
        rehighlight()
    }

    /// Styles the text again: the Markdown coloring or, in the inline presentation, the rendered look
    /// outside the revealed lines and the source look inside them, then the code inside fenced blocks
    /// (`CodeSyntaxStyle`). Attribute-only, so undo is untouched.
    ///
    /// The look is worked out on a copy and only the lines where it differs change in the text
    /// (`AttributeDifference`): the layout manager lays out again what the storage reports as edited,
    /// and it estimates the positions of text it has not laid out. A pass that rewrote every attribute
    /// (every keystroke, every caret move to another paragraph) left the whole document on such
    /// estimates: the arrow keys picked their line from them and went back up or skipped lines, the
    /// view scrolled thousands of points, and the document's height was a fraction of the real one.
    func rehighlight() {
        guard let textStorage, !isRehighlighting else { return }
        guard textStorage.length <= highlightingLimit else {
            keepPlain()
            return
        }
        if textStorage.length > wholePassLimit {
            if isUnstyled { forgetLook() }
            styleAside()
            return
        }
        passes += 1
        isRehighlighting = true
        defer { isRehighlighting = false }
        awaitsWidth = false
        // What is being worked out aside is of a text or a look that this pass replaces.
        endAside()
        if let styled = Self.styled(passInput(), pictures: livePictures) { adopt(styled) }
    }

    /// What a pass reads besides its pictures: the text, and the look it is to have.
    nonisolated struct PassInput: @unchecked Sendable {
        let text: String
        let length: Int
        /// What the text was read as before, taken again when the text is the same.
        let previous: Reading?
        let presentation: EditorPresentation
        let style: EditorStyle
        let numbersLines: Bool
        let codeForeground: NSColor
        let selection: NSRange
        let textWidth: CGFloat
        /// A text longer than this is not read: it stays plain.
        var limit = Int.max
        /// The room a table that has the column to itself may take; nil keeps it to its line.
        var tableRoom: InlineLayout.WideRoom?

        /// The same pass, of a text that was read as `reading` already.
        func read(as reading: Reading) -> PassInput {
            PassInput(text: text, length: length, previous: reading, presentation: presentation, style: style, numbersLines: numbersLines,
                      codeForeground: codeForeground, selection: selection, textWidth: textWidth, limit: limit, tableRoom: tableRoom)
        }
    }

    /// Where a pass gets the pictures it sets into the text (`InlineStyle.apply`).
    nonisolated struct PictureSource {
        var images: (String) -> NSImage?
        var loadedImages: (String) -> NSImage?
        var diagrams: (String) -> NSImage?
        var tables: (String, CGFloat) -> NSImage?
        var scrollsSideways: (NSImage) -> Bool
        var math: (String, Bool) -> MathPicture?
    }

    /// What a pass makes of a text, before any of it is in the text view: the look on a copy, what
    /// the text was read as, what got a picture, what hides and what is revealed.
    nonisolated struct Styled: @unchecked Sendable {
        let target: NSTextStorage
        let reading: Reading?
        let lineIndex: LineIndex
        let found: InlineStyle.Resolved
        let markers: MarkerIndex
        let reveal: NSRange
    }

    private func passInput() -> PassInput {
        // What this very text was read as: by the pass that styled it, or by one that was given up
        // after reading it (the pass a window opens with, before the text has its width).
        let previous = currentReading ?? (readAside?.edits == characterEdits ? readAside?.reading : nil)
        return PassInput(text: plainText, length: textStorage?.length ?? 0, previous: previous, presentation: presentation, style: style, numbersLines: showsLineNumbers,
                         codeForeground: codeForeground, selection: selectedRange(), textWidth: textWidth, limit: highlightingLimit, tableRoom: tableRoom)
    }

    /// What a pass worked out aside read the text as before it was given up, and the count of the
    /// text's changes it was read at: the next pass of the same text does not read it again.
    private var readAside: (edits: Int, reading: Reading)?

    /// The view's own pictures: what is here, and what is not is asked for and comes later.
    private var livePictures: PictureSource {
        PictureSource(images: { self.image(for: $0) }, loadedImages: { self.loadedImage(for: $0) }, diagrams: { self.image(forDiagram: $0) },
                      tables: { self.image(forTable: $0, width: $1) }, scrollsSideways: { self.wideTables.contains($0) },
                      math: { self.picture(forMath: $0, display: $1) })
    }

    /// The pass itself, on a copy of the text and with nothing of the view's in hand: the same on the
    /// main thread and away from it.
    ///
    /// `isCurrent` is asked once the text is read, the first half of the work: a pass that is no
    /// longer wanted (the text changed again) ends there, with nil.
    nonisolated static func styled(_ input: PassInput, pictures: PictureSource, isCurrent: () -> Bool = { true }, onRead: (Reading) -> Void = { _ in }) -> Styled? {
        let (reading, lineIndex) = read(input.text, length: input.length, previous: input.previous, limit: input.limit)
        if let reading { onRead(reading) }
        guard isCurrent() else { return nil }
        let target = NSTextStorage(string: input.text, attributes: input.style.baseAttributes)
        var found = InlineStyle.Resolved()
        var markers = MarkerIndex.empty
        var reveal = NSRange(location: 0, length: 0)
        if let reading {
            target.beginEditing()
            switch input.presentation {
            case .source:
                for span in MarkdownHighlighter.spans(from: reading.tokens) where NSMaxRange(span.range) <= input.length {
                    target.addAttributes(input.style.attributes(for: span.kind), range: span.range)
                }
            case .inline:
                // A diagram or formula the caret is in stays source, so the reveal is settled first, from the new tokens.
                reveal = reading.blocks.revealedRange(for: input.selection, in: reading.text)
                found = InlineStyle(style: input.style, numbersLines: input.numbersLines)
                    .apply(reading.tokens, facts: reading.facts, to: target, images: pictures.images, loadedImages: pictures.loadedImages,
                           diagrams: pictures.diagrams, tables: pictures.tables, scrollsSideways: pictures.scrollsSideways, math: pictures.math,
                           revealed: reveal, textWidth: input.textWidth, tableRoom: input.tableRoom)
                markers = MarkerIndex(tokens: reading.tokens, resolvedImages: found.images, resolvedDiagrams: found.diagrams,
                                      resolvedMath: found.math, calloutBlocks: reading.wholes, alsoHidden: found.hidden)
            }
            CodeSyntaxStyle.apply(reading.tokens, to: target, style: input.style, foreground: input.codeForeground)
            markGlyphs(of: markers, revealed: reveal, in: target)
            target.endEditing()
        }
        return Styled(target: target, reading: reading, lineIndex: lineIndex, found: found, markers: markers, reveal: reveal)
    }

    /// Gives the text the look a pass worked out, where it differs from the look it has.
    private func adopt(_ styled: Styled) {
        guard let textStorage else { return }
        let changed = AttributeDifference.lines(of: textStorage, differingFrom: styled.target, lines: styled.lineIndex)
        // What an edit changed TextKit has laid out again already, from the edit on.
        let edited = (layoutManager as? InlineLayoutManager)?.takeEditedRange()
        // Before the text changes: the glyphs made for it read these.
        reading = styled.reading
        lineIndex = styled.lineIndex
        markers = styled.markers
        revealed = styled.reveal
        resolvedImages = styled.found.images
        resolvedDiagrams = styled.found.diagrams
        resolvedTables = styled.found.tables
        resolvedMath = styled.found.math
        resolvedHidden = styled.found.hidden
        literalBlocks = styled.reading?.literalBlocks ?? []
        styledEdits = characterEdits
        styledLength = textStorage.length
        typedEdit = nil
        isUnstyled = false
        isPlain = false
        readAside = nil
        breakoutsLinger = false
        showText()
        adopt(styled.target, in: changed)
        typingAttributes = style.baseAttributes
        invalidate(Self.joined(changed + [edited ?? NSRange(location: 0, length: 0)]))
        completeLayout()
        lineNumberView?.invalidate()
    }

    // MARK: Styling aside

    /// A text longer than this is styled away from the main thread after an edit: reading it and
    /// working its look out, whole, is the cost of a pass, and at every keystroke it was the cost of
    /// the keystroke (47 ms for 185,000 characters of prose, 110 with a formula on most lines). A
    /// shorter text is styled at once, as it takes a few milliseconds.
    var asideMinimum = 30_000
    /// How many passes worked out aside were taken into the text, for tests.
    private(set) var asidePasses = 0
    /// Set from an edit whose look is on its way until it is in the text, or a whole pass ran. What
    /// the view knows of the text meanwhile (`reading`, `markers`, the pictures' places) counts in the
    /// text before the edit: whoever needs them first has the pass run at once (`rehighlight()`).
    private(set) var isStyledAside = false
    /// Counts the edits styled aside and the whole passes: a pass worked out aside is the text's
    /// look only if neither came after it was started.
    private var passGeneration = 0
    /// The text's length when it was last styled or an edit was last taken in.
    private var styledLength = 0
    /// What the user changed since the text was last styled, as `shouldChangeText` heard it: where,
    /// how many characters went and how many came. Nil for none, and for what cannot be told as one
    /// stretch (several ranges at once), which gets a whole pass.
    private var typedEdit: (location: Int, removed: Int, inserted: Int, isOne: Bool)?

    /// A pass to work out aside, and what it is of.
    nonisolated private struct AsideWork: @unchecked Sendable {
        let input: PassInput
        let pictures: PictureSnapshot
        let generation: Int
        /// The count of the text's changes the pass was started at.
        let edits: Int
    }

    /// Says to a pass under way that it is no longer wanted.
    nonisolated private final class AsideToken: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false

        var isCancelled: Bool { lock.withLock { cancelled } }

        func cancel() {
            lock.withLock { cancelled = true }
        }
    }

    /// The newest pass not started yet (one runs at a time, and a newer one takes an older one's
    /// place here), and the one that runs.
    private var asideWaiting: AsideWork?
    private var asideRunning: AsideToken?

    /// Set while a character is put in another's place with that one's look (a task's box that is
    /// clicked: its `x` is as hidden as the blank was): what is typed takes its line's look instead.
    private var keepsReplacedLook = false

    /// Notes one change of the text for `textChanged()`.
    private func noteEdit(in range: NSRange, replacementLength: Int) {
        if let edit = typedEdit {
            // A second change before the text was styled: one stretch still, if they touch.
            let end = edit.location + edit.inserted
            guard edit.isOne, range.location >= edit.location, NSMaxRange(range) <= end else {
                typedEdit = (0, 0, 0, false)
                return
            }
            typedEdit = (edit.location, edit.removed, edit.inserted - range.length + replacementLength, true)
        } else {
            typedEdit = (range.location, range.length, replacementLength, true)
        }
    }

    /// The text changed under the user's hands (the editor's `textDidChange`). A short text is styled
    /// at once. In a long one what was typed takes the look of the text around it, and the pass is
    /// worked out aside and taken in when it is done (`adoptAside`), unless the text changed again:
    /// the keystroke costs what TextKit needs for it, whatever the text's length.
    func textChanged() {
        // (A text put in whole, pasted over all of the one before, is styled as a new one.)
        guard let textStorage, let layoutManager = layoutManager as? InlineLayoutManager,
              textStorage.length > asideMinimum, textStorage.length <= highlightingLimit,
              !isRehighlighting, !isReplacingText, !isUnstyled, textStorage.editedMask.isEmpty else {
            rehighlight()
            return
        }
        // A text too long for a pass on the main thread is styled aside whatever was done to it.
        let isLong = textStorage.length > wholePassLimit
        guard reading != nil || isLong, let edit = typedEdit, edit.isOne, styledLength + edit.inserted - edit.removed == textStorage.length,
              edit.location + edit.inserted <= textStorage.length else {
            rehighlight()
            return
        }
        if presentation == .inline {
            // In Live Preview only what is typed into the revealed lines: their look is the source's,
            // whatever is typed, and the rest of the text keeps the look it has. An edit elsewhere (a
            // checkbox clicked, a line joined to the one above) changes what is rendered: at once.
            // (The lines end with their line break: what is typed after it is the next line's, but
            // for the text's last line, which may have none.)
            let end = edit.location + edit.removed
            let isInside = revealed.length > 0 && edit.location >= revealed.location
                && (end < NSMaxRange(revealed) || (end == NSMaxRange(revealed) && end == styledLength))
            guard isInside || isLong else {
                rehighlight()
                return
            }
            revealed = Self.moved(revealed, byEditAt: edit.location, removing: edit.removed, inserting: edit.inserted)
        }
        let typed = NSRange(location: edit.location, length: edit.inserted)
        let relaid = layoutManager.takeEditedRange()
        typedEdit = nil
        styledLength = textStorage.length
        literalBlocks = literalBlocks.map { Self.moved($0, byEditAt: edit.location, removing: edit.removed, inserting: edit.inserted) }
        if !keepsReplacedLook { inherit(typed) }
        typingAttributes = style.baseAttributes
        invalidate(Self.joined([typed, relaid ?? NSRange(location: 0, length: 0)]))
        completeLayout()
        lineNumberView?.invalidate()
        styleAside()
    }

    /// Has a pass worked out aside for the text and the look as they are, in place of any that is
    /// on its way.
    private func styleAside() {
        isStyledAside = true
        passGeneration += 1
        asideRunning?.cancel()
        asideWaiting = AsideWork(input: passInput(), pictures: PictureSnapshot(of: self), generation: passGeneration, edits: characterEdits)
        runAside()
    }

    /// `range` of the text before an edit, in the text after it: moved when the edit is before it,
    /// grown or shrunk when it is inside.
    nonisolated private static func moved(_ range: NSRange, byEditAt location: Int, removing removed: Int, inserting inserted: Int) -> NSRange {
        let delta = inserted - removed
        if location + removed <= range.location { return NSRange(location: range.location + delta, length: range.length) }
        if location >= NSMaxRange(range) { return range }
        let start = min(range.location, location)
        let end = max(NSMaxRange(range), location + removed) + delta
        return NSRange(location: start, length: max(0, end - start))
    }

    /// What a character typed into a line takes from the character beside it until a pass says what
    /// it is: the line's own (its box, its paragraph's style, its number) and the font and color, so
    /// that the line neither jumps nor changes its hand for the moment.
    private static let inheritedLook: [NSAttributedString.Key] = [.font, .foregroundColor, .paragraphStyle, .pageLine, .lineNumber, .strikethroughStyle]

    /// Gives what was just typed the look of the text it was typed into.
    private func inherit(_ typed: NSRange) {
        guard let textStorage, typed.length > 0, NSMaxRange(typed) <= textStorage.length else { return }
        let text = textStorage.mutableString
        // The character before, in the same line, or else the one after.
        var neighbor: Int?
        if typed.location > 0, !Self.isLineBreak(text.character(at: typed.location - 1)) {
            neighbor = typed.location - 1
        } else if NSMaxRange(typed) < textStorage.length {
            neighbor = NSMaxRange(typed)
        }
        var look = style.baseAttributes
        if let neighbor {
            let beside = textStorage.attributes(at: neighbor, effectiveRange: nil)
            for key in Self.inheritedLook {
                if let value = beside[key] { look[key] = value }
            }
        }
        textStorage.beginEditing()
        textStorage.setAttributes(look, range: typed)
        textStorage.endEditing()
    }

    /// Starts the newest pass that waits, when none runs.
    private func runAside() {
        guard asideRunning == nil, let work = asideWaiting else { return }
        asideWaiting = nil
        let token = AsideToken()
        asideRunning = token
        Task.detached(priority: .userInitiated) { [weak self] in
            var read: Reading?
            let styled = Self.styled(work.input, pictures: work.pictures.source, isCurrent: { !token.isCancelled }, onRead: { read = $0 })
            let reading = styled == nil ? read : nil
            await self?.finishAside(styled, read: reading, of: work, token: token)
        }
    }

    /// A pass worked out aside is done, or was given up: it is taken in if it is still the text's,
    /// and the next one that waits starts, with what a pass given up had read of the same text.
    private func finishAside(_ styled: Styled?, read: Reading?, of work: AsideWork, token: AsideToken) {
        if asideRunning === token { asideRunning = nil }
        if let read, work.edits == characterEdits, currentReading == nil {
            readAside = (characterEdits, read)
            if let waiting = asideWaiting, waiting.edits == characterEdits, waiting.input.previous == nil {
                asideWaiting = AsideWork(input: waiting.input.read(as: read), pictures: waiting.pictures, generation: waiting.generation, edits: waiting.edits)
            }
        }
        if let styled, work.generation == passGeneration {
            if work.edits == characterEdits {
                adoptAside(styled, pictures: work.pictures)
            } else {
                // The characters changed and nobody said so (no `textDidChange` came): the pass is of
                // another text, whatever its length, and this one gets its own.
                styleAside()
                return
            }
        }
        runAside()
    }

    /// Takes in a pass worked out aside: the look where it differs, what the text was read as, and
    /// then what the pass could not have: the pictures that came since it started, and the caret's
    /// lines, if the caret moved on.
    private func adoptAside(_ styled: Styled, pictures: PictureSnapshot) {
        guard let textStorage, isStyledAside, !isRehighlighting, textStorage.editedMask.isEmpty else { return }
        guard styled.target.length == textStorage.length else {
            // Not this text's after all, whatever the count says: the text is styled again.
            rehighlight()
            return
        }
        isStyledAside = false
        asidePasses += 1
        isRehighlighting = true
        adopt(styled)
        isRehighlighting = false
        // What the pass found no picture for is asked for now; a picture that is here after all
        // (it landed meanwhile) has its block styled again, as one that lands does. The rooms the
        // pass made are the view's from here on, for the tables that still have nothing.
        for (request, room) in pictures.madeRooms where rooms[request] == nil && diagramCache[request] == nil && latestDiagrams[DiagramLook(request)] == nil {
            keep(room, for: request)
        }
        for asked in pictures.askedDiagrams where blockImage(asked.request).map(ObjectIdentifier.init) != asked.given {
            landedDiagrams.insert(asked.request)
        }
        // A room no picture was asked for after all (the table is drawn already) is not kept.
        for request in pictures.madeRooms.keys where !pendingDiagrams.contains(request) {
            forgetRoom(for: request)
        }
        for request in pictures.askedMath where mathPicture(for: request) != nil {
            landedMath.insert(request)
        }
        for destination in pictures.askedImages where image(for: destination) != nil {
            landedImages.insert(destination)
        }
        for destination in pictures.askedLoadedImages where loadedImage(for: destination) != nil {
            landedImages.insert(destination)
        }
        if !(landedDiagrams.isEmpty && landedMath.isEmpty && landedImages.isEmpty) { scheduleRestyle() }
        updateReveal()
    }

    /// Ends what is styled aside: a whole pass is about to say what the text looks like.
    private func endAside() {
        passGeneration += 1
        isStyledAside = false
        asideWaiting = nil
        asideRunning?.cancel()
    }

    /// The color of fenced code no token colors: the page's in Live Preview, the editor's own otherwise.
    private var codeForeground: NSColor {
        presentation == .inline ? style.page.codeForeground ?? style.page.foreground : style.foreground
    }

    /// What a pass reads from the text; kept while the text stays the same, so that a pass after a
    /// picture landed, the width changed or the caret moved does not read it again (tokenizing is
    /// more than half of a pass).
    nonisolated struct Reading: @unchecked Sendable {
        let text: NSString
        /// Where the text's lines start.
        let lineIndex: LineIndex
        let tokens: [MarkdownHighlighter.Token]
        /// What the styling knows of the whole text: its lines as the page lays them out, its callouts.
        let facts: InlineStyle.Facts
        /// What reveals as a whole besides fenced blocks: callouts, tables (a table's picture stands
        /// for all of it), the front matter and the lines the page sets as one text.
        let wholes: [NSRange]
        let literalBlocks: [NSRange]
        /// The blocks that reveal as a whole, whatever pictures are drawn.
        let blocks: MarkerIndex
        /// Fenced code as `CodeSyntaxStyle` pairs it, a fence with the next fence, in order.
        let codeBlocks: [NSRange]
        /// What a table's picture stands for, as `InlineStyle` asks for it: every table, and the front matter.
        let tables: [NSRange]
    }

    private var reading: Reading?

    /// What `text` is read as, nil above `limit`, and where its lines start. `previous` is taken
    /// again when it is this text's.
    nonisolated private static func read(_ text: String, length: Int, previous: Reading?, limit: Int) -> (Reading?, LineIndex) {
        guard length <= limit else { return (nil, LineIndex(text: text)) }
        if let previous, previous.text.isEqual(to: text) { return (previous, previous.lineIndex) }
        let lineIndex = LineIndex(text: text)
        let (tokens, lines) = MarkdownHighlighter.read(text)
        let source = text as NSString
        let facts = InlineStyle.Facts(tokens: tokens, lines: lines, text: source)
        // The front matter too: the page's folded block stands for all of it.
        let tables = tables(in: lines)
        let wholes = facts.callouts.map(\.range) + tables + facts.joined + [facts.frontMatter].compactMap { $0 }
        // The front matter's picture is asked for by its lines, the first to the last.
        let frontMatter = lines.prefix { $0.isFrontMatter }
        let drawn = frontMatter.first.map { [NSRange(location: $0.range.location, length: NSMaxRange(frontMatter.last?.range ?? $0.range) - $0.range.location)] } ?? []
        let fresh = Reading(text: source, lineIndex: lineIndex, tokens: tokens, facts: facts, wholes: wholes, literalBlocks: MarkdownHighlighter.literalBlocks(in: tokens),
                            blocks: MarkerIndex(tokens: tokens, calloutBlocks: wholes), codeBlocks: codeBlocks(in: tokens), tables: drawn + tables)
        return (fresh, lineIndex)
    }

    /// Every table of the lines, from its first line's start to its last line's end: a table reveals
    /// as a whole, since its picture stands for all of it.
    nonisolated private static func tables(in lines: [MarkdownHighlighter.SourceLine]) -> [NSRange] {
        var tables: [NSRange] = []
        var start: Int?
        var end = 0
        var block = -1
        var count = 0
        func close() {
            if let start, count >= 2 { tables.append(NSRange(location: start, length: end - start)) }
        }
        for line in lines {
            let isTable = [.tableHeader, .tableDelimiter, .tableRow].contains(line.layout.leaf)
            if isTable, line.layout.block == block, start != nil {
                end = NSMaxRange(line.range)
                count += 1
            } else {
                close()
                start = isTable ? line.range.location : nil
                end = NSMaxRange(line.range)
                block = isTable ? line.layout.block : -1
                count = isTable ? 1 : 0
            }
        }
        close()
        return tables
    }

    /// Every fenced code block from its opening fence to its closing one, or to its last line of code
    /// when it is not closed.
    nonisolated private static func codeBlocks(in tokens: [MarkdownHighlighter.Token]) -> [NSRange] {
        var blocks: [NSRange] = []
        var start: Int?
        var end = 0
        for token in tokens {
            switch token.kind {
            case .fence:
                if let opening = start {
                    blocks.append(NSRange(location: opening, length: NSMaxRange(token.range) - opening))
                    start = nil
                } else {
                    start = token.range.location
                    end = NSMaxRange(token.range)
                }
            case .code where start != nil:
                end = NSMaxRange(token.range)
            default:
                break
            }
        }
        if let opening = start {
            blocks.append(NSRange(location: opening, length: end - opening))
        }
        return blocks
    }

    /// The room for text in a line, which bounds the pictures.
    private var textWidth: CGFloat {
        let page = textContainer as? PageTextContainer
        return (textContainer?.size.width ?? 0) - 2 * (textContainer?.lineFragmentPadding ?? 0) - (page?.leading ?? 0) - (page?.trailing ?? 0)
    }

    /// Writes into the text's look what the glyphs do with it: the markers hidden outside `revealed`
    /// (`.hiddenMarker`). With the rest of the look (`.pageLine`, `.blockGap`, `.spaceAbove`, `.spacer`,
    /// `.mathPicture`) it is all the delegate methods at the end of this file read, so they are right
    /// for a text that was edited and not styled yet: TextKit makes glyphs and lines again as soon as a
    /// character changes, before `textDidChange`, and `markers` and `revealed` then still count in the
    /// text before the edit.
    nonisolated private static func markGlyphs(of markers: MarkerIndex, revealed: NSRange, in storage: NSTextStorage) {
        let length = storage.length
        let text = storage.string as NSString
        for hidden in markers.hidden where NSMaxRange(hidden) <= length {
            for part in InlineStyle.complement(of: revealed, in: hidden) where part.length > 0 {
                storage.addAttribute(.hiddenMarker, value: true, range: part)
                guard part.length >= longHiddenRun else { continue }
                // The lines of a long hidden stretch are lines of their own, without height.
                var rest = part
                while rest.length > 0 {
                    let lineBreak = text.rangeOfCharacter(from: .newlines, options: [], range: rest)
                    guard lineBreak.location != NSNotFound else { break }
                    storage.addAttribute(.hiddenBreak, value: true, range: lineBreak)
                    rest = NSRange(location: NSMaxRange(lineBreak), length: NSMaxRange(part) - NSMaxRange(lineBreak))
                }
            }
        }
    }

    /// A hidden stretch of this many characters or more keeps its line breaks (`.hiddenBreak`): a table
    /// of 56,000 characters under its picture was 53,000 glyphs of no width at the end of the line
    /// before it, TextKit stopped at 24,576 of them, and neither the table nor anything after it was
    /// drawn. Shorter stretches, nearly all there are, stay in the line before them as they were.
    nonisolated static let longHiddenRun = 4096

    /// More changed stretches than this are taken as one: each is an edit of its own to the storage.
    private static let separateEdits = 64

    /// Gives the text `target`'s attributes over `ranges`, each stretch as an edit of its own, so that
    /// the layout manager lays those out again and nothing between them.
    ///
    /// A run's attributes go from one text to the other as the dictionary they are in the first.
    /// Enumerated in Swift, each was made a dictionary of Swift's and then one of the text's again:
    /// a hundred milliseconds for the first look of a million characters, on the main thread.
    private func adopt(_ target: NSAttributedString, in ranges: [NSRange]) {
        guard let textStorage, let first = ranges.first, let last = ranges.last else { return }
        let edits = ranges.count > Self.separateEdits ? [NSUnionRange(first, last)] : ranges
        let source = target as CFAttributedString
        let text = textStorage as CFMutableAttributedString
        for range in edits {
            textStorage.beginEditing()
            var index = range.location
            let end = NSMaxRange(range)
            while index < end {
                var run = CFRange()
                guard let attributes = CFAttributedStringGetAttributes(source, index, &run) else { break }
                let stop = min(end, run.location + run.length)
                CFAttributedStringSetAttributes(text, CFRange(location: index, length: stop - index), attributes, true)
                index = stop
            }
            textStorage.endEditing()
        }
    }

    /// Has the glyphs and the layout of `ranges` made again, each between two places where a layout
    /// of the whole text starts a line too. The hidden markers a paragraph starts with belong to the
    /// last line of the paragraph before, which for that keeps no room under it (a heading's divider)
    /// and whose line they would otherwise start; and TextKit lays out again from the first glyph it
    /// is told of. Begun at a paragraph that starts hidden, the layout gave it a line of its own start
    /// (with the room a callout's title keeps above it); begun at one that just stopped starting
    /// hidden, it left the paragraph before as it was with those markers. So a stretch starts a
    /// paragraph early, further back while that one begins with a hidden marker, and ends after the
    /// hidden markers that follow it.
    ///
    /// More stretches than `separateEdits` are one, as they were one edit (`adopt(_:in:)`): told of
    /// each by itself, the layout manager took a second over the ten thousand colored lines of a
    /// million characters that changed from one look to the other.
    private func invalidate(_ ranges: [NSRange]) {
        guard let layoutManager, let textStorage else { return }
        var ranges = ranges
        if ranges.count > Self.separateEdits, let first = ranges.first, let last = ranges.last {
            ranges = [NSUnionRange(first, last)]
        }
        let text = textStorage.mutableString
        func isHidden(_ index: Int, _ run: NSRangePointer? = nil) -> Bool {
            textStorage.attribute(.hiddenMarker, at: index, effectiveRange: run) != nil
        }
        func paragraphStart(before location: Int) -> Int {
            location > 0 ? text.paragraphRange(for: NSRange(location: location - 1, length: 0)).location : 0
        }
        // A line break the page reads as a space (`.spacer`) breaks no line: the lines it joins are
        // laid out as one, from the first of them.
        func joinsNext(_ lineBreak: Int) -> Bool {
            lineBreak >= 0 && lineBreak < text.length && textStorage.attribute(.spacer, at: lineBreak, effectiveRange: nil) != nil
                && [0x0A, 0x0D, 0x2028, 0x2029, 0x0085].contains(text.character(at: lineBreak))
        }
        for range in ranges where range.length > 0 && NSMaxRange(range) <= text.length {
            var start = paragraphStart(before: text.paragraphRange(for: NSRange(location: range.location, length: 0)).location)
            while start > 0, isHidden(start) || joinsNext(start - 1) {
                start = paragraphStart(before: start)
            }
            // At the text's start hidden lines have no line before them to be laid out with: they
            // lead the first line that shows (front matter under its picture, a table that opens the
            // text), which then starts with them and not where its own text starts.
            if start > 0 {
                var leading = NSRange()
                if textStorage.attribute(.hiddenMarker, at: 0, longestEffectiveRange: &leading, in: NSRange(location: 0, length: start)) != nil, NSMaxRange(leading) >= start {
                    start = 0
                }
            }
            var end = NSMaxRange(text.paragraphRange(for: NSRange(location: NSMaxRange(range) - 1, length: 0)))
            while end < text.length, joinsNext(end - 1) {
                end = NSMaxRange(text.paragraphRange(for: NSRange(location: end, length: 0)))
            }
            var run = NSRange()
            while end < text.length, isHidden(end, &run) {
                end = NSMaxRange(run)
            }
            let extended = NSRange(location: start, length: end - start)
            layoutManager.invalidateGlyphs(forCharacterRange: extended, changeInLength: 0, actualCharacterRange: nil)
            layoutManager.invalidateLayout(forCharacterRange: extended, actualCharacterRange: nil)
        }
    }

    /// A text narrower than this is not laid out whole: the view has no width yet when the text goes
    /// in, and a line per character is a long layout.
    private static let narrowestLayout: CGFloat = 100

    /// Lays out whatever is not laid out, so that every position and the document's height are exact:
    /// TextKit estimates the positions of text it has not laid out, far off for Markdown (a quarter
    /// of the real height for a note of 4,800 lines), and corrects them as the view scrolls there.
    /// With every pass keeping the layout it does not change, this is a fraction of a millisecond
    /// but for a new text, a new look or a new width. Not while the width is still changing, and not
    /// above the highlighting limit, where the text is plain and may be very long.
    private func completeLayout() {
        guard let layoutManager, let textContainer, let textStorage, !inLiveResize, !isSettingWidth else { return }
        awaitsLayout = false
        defer {
            if let line = lineToScrollTo { scroll(toLine: line) }
        }
        guard textStorage.length <= highlightingLimit, textContainer.size.width >= Self.narrowestLayout else { return }
        guard textStorage.length <= wholePassLimit else {
            layOutNextStretch()
            return
        }
        layoutManager.ensureLayout(for: textContainer)
    }

    /// How many characters of a long text are laid out in one turn of the main thread.
    var layoutStretch = 40_000

    /// Lays out the next stretch of a long text that has none, and comes back for the one after it:
    /// all of a million characters at once is half a second in which the window takes nothing. Until
    /// the last stretch is done the text's height and the places below are TextKit's guesses, as they
    /// are for good in a view that never asks. (The text view keeps the lines it shows in their place
    /// as the text above them gets its real height: `aLineScrolledToIsKeptWhileALongTextIsLaidOut`.)
    @objc private func layOutNextStretch() {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(layOutNextStretch), object: nil)
        guard let layoutManager, let textStorage, !inLiveResize else { return }
        let length = textStorage.length
        let start = layoutManager.firstUnlaidCharacterIndex()
        guard start < length else { return }
        layoutManager.ensureLayout(forCharacterRange: NSRange(location: start, length: min(layoutStretch, length - start)))
        // No further: a stretch TextKit will not lay out is not asked for again and again.
        if layoutManager.firstUnlaidCharacterIndex() > start {
            perform(#selector(layOutNextStretch), with: nil, afterDelay: 0)
        }
    }

    /// How long the width has to stay the same before the text is laid out whole again.
    static let layoutSettleDelay: TimeInterval = 0.05

    /// A new width leaves all of the text to lay out again: once the width has settled, not at every
    /// step of an animated resize.
    private func scheduleLayoutCompletion() {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(completeLayoutOnceSettled), object: nil)
        perform(#selector(completeLayoutOnceSettled), with: nil, afterDelay: Self.layoutSettleDelay)
    }

    @objc private func completeLayoutOnceSettled() {
        completeLayout()
    }

    // MARK: Inline presentation

    /// `.inline` renders Markdown in place and hides the markers of every line but the caret's.
    var presentation: EditorPresentation = .source {
        didSet {
            guard presentation != oldValue else { return }
            (layoutManager as? InlineLayoutManager)?.smoothsFonts = !(presentation == .inline && style.typography.isAntialiased)
            updateLineNumberRuler()
            updateInsets()
            // A long text is styled aside, and meanwhile wears nothing of the other look: its markers
            // hidden or not as that look had them, in the glyphs of this one.
            isUnstyled = true
            rehighlight()
        }
    }
    /// In the inline presentation, center a column of at most `InlineLayout.readableWidth`.
    var readableWidth = true {
        didSet {
            guard readableWidth != oldValue else { return }
            updateInsets()
            // The text width changed: pictures are fitted again, as after a resize (BUG-22).
            refitPictures()
        }
    }
    /// In the inline presentation, with the readable column: a table too wide for the column takes
    /// the window's width, as the page's does with `html.wide-tables` (Settings ▸ Editor ▸ *Let wide
    /// tables use the window’s width*).
    var widensTables = false {
        didSet {
            guard widensTables != oldValue else { return }
            // Turned off, the pictures that stand past their lines are in the text until the pass
            // that takes them back is: a long text is styled aside.
            if !widensTables { breakoutsLinger = true }
            // The tables' room changed: their pictures are asked for and set again, as after a resize.
            refitPictures()
            needsDisplay = true
        }
    }

    private var breakoutsLinger = false

    /// Whether the text may hold pictures that stand past their lines (`MathPicture.Breakout`), which
    /// the view draws itself and for which it draws its whole width again.
    private var drawsBreakouts: Bool { presentation == .inline && (widensTables || breakoutsLinger) }

    /// The room a table that has the column to itself may take, where that is more than the column:
    /// nil keeps every table to its line (the switch off, no readable column, the source look, a
    /// window no wider than the page's article).
    private var tableRoom: InlineLayout.WideRoom? {
        guard widensTables, presentation == .inline, readableWidth else { return nil }
        let room = InlineLayout.wideRoom(viewWidth: bounds.width, typography: style.typography, scale: style.scale, lineNumbers: showsLineNumbers)
        return room.width > textWidth + 0.5 ? room : nil
    }

    /// The document's directory; relative link and image destinations resolve against it.
    var baseURL: URL? {
        didSet {
            guard baseURL != oldValue else { return }
            forgetImages()
            if presentation == .inline { rehighlight() }
        }
    }
    /// Whether http(s) image destinations are fetched (`AppSettings.loadRemoteContent`); off, they
    /// stay source in Live Preview, like a file that is missing.
    var loadsRemoteImages = false {
        didSet {
            guard loadsRemoteImages != oldValue else { return }
            forgetImages()
            if presentation == .inline { rehighlight() }
        }
    }
    /// Where a local image or link destination is looked for when nothing is at the place it names
    /// (`AppSettings.attachmentSearch`): the attachments folder next to the document, its parents.
    var attachmentSearch: AttachmentSearch = .direct {
        didSet {
            guard attachmentSearch != oldValue else { return }
            forgetImages()
            if presentation == .inline { rehighlight() }
        }
    }
    /// Where a pasted or dropped file is put (`AppSettings.attachmentDestination`), together with
    /// `attachmentSearch`'s folder name and walk.
    var attachmentDestination: AttachmentImporter.Destination = .attachmentsFolder
    private(set) var markers = MarkerIndex.empty
    /// Locations of the image tokens that loaded and are drawn under their paragraph.
    private(set) var resolvedImages: Set<Int> = []
    private var imageCache: [String: NSImage?] = [:]
    private var pendingImages: Set<String> = []
    /// The pictures of local image files: sized at once, their bitmaps decoded in the background.
    private let pictures = LocalPictures()

    /// Another folder, another search or another policy: every destination is looked up again.
    private func forgetImages() {
        imageCache.removeAll()
        pictures.removeAll()
    }
    /// Fetches a remote image, within `RemoteImageLoader`'s bounds, and calls back on the main thread;
    /// tests inject their own.
    var remoteImageLoader: (URL, @escaping (NSImage?) -> Void) -> Void = { url, completion in
        RemoteImageLoader.shared.load(url, completion: completion)
    }
    /// The document theme: the colors of highlighted code and of the diagrams mermaid.js draws (part
    /// of their cache key).
    var theme: Theme = .default {
        didSet { if theme != oldValue { applyStyle() } }
    }
    /// Opening fence locations of the mermaid blocks drawn as pictures.
    private(set) var resolvedDiagrams: Set<Int> = []
    /// First-line locations of the tables drawn as pictures.
    private(set) var resolvedTables: Set<Int> = []
    /// What the styling hides beyond the tokens' markers (`InlineStyle.Resolved.hidden`).
    private var resolvedHidden: [NSRange] = []
    private var diagramCache: [DiagramRequest: NSImage?] = [:]
    private var pendingDiagrams: Set<DiagramRequest> = []
    /// The request last made for each diagram and table: an earlier one, for a width the text no longer
    /// has, is given up when its turn on the stage comes.
    private var wantedDiagrams: [DiagramLook: DiagramRequest] = [:]
    /// Draws one diagram to a bitmap and calls back on the main thread: tests set their own, and nil
    /// is the app's stage (`DiagramWebRenderer`), which also answers at once with what it has drawn before.
    var diagramRenderer: ((DiagramRequest, @escaping (NSImage?) -> Void) -> Void)?
    /// The formulas drawn as pictures: token or block start → the character that stands for the picture.
    private(set) var resolvedMath: [Int: Int] = [:]
    private var mathCache: [MathRequest: MathPicture?] = [:]
    private var pendingMath: Set<MathRequest> = []
    private var rehighlightScheduled = false
    /// Draws one formula to a bitmap and calls back on the main thread; tests inject their own.
    var mathRenderer: (MathRequest, @escaping (MathPicture?) -> Void) -> Void = { request, completion in
        Task { @MainActor in
            completion(await DiagramWebRenderer.shared.picture(for: request))
        }
    }
    private var layoutWidth: CGFloat = 0
    /// A pass asked for no diagram or table because the text had no width yet: the pass at the first
    /// width asks.
    private var awaitsWidth = false
    /// Whether the text has a width to draw pictures for. SwiftUI builds the view at none and sizes it
    /// after: asked for then, every table was drawn for 40 points first, the least there is, and those
    /// pictures stood in the text, a few words wide, until the ones for the real width had their turn.
    private var hasWidth: Bool { (textContainer?.size.width ?? 0) >= Self.narrowestLayout }
    /// Set while a new width is taken in: the pass that re-fits the pictures leaves the layout to
    /// `scheduleLayoutCompletion()`.
    private var isSettingWidth = false
    /// Set from a change of width until the text is laid out whole at it (`completeLayout()`).
    private var awaitsLayout = false
    /// The paragraphs (or fenced block) whose markers are shown because the selection touches them.
    private(set) var revealed = NSRange(location: 0, length: 0) {
        didSet {
            (layoutManager as? InlineLayoutManager)?.revealed = revealed
            // The band behind the revealed lines moves with them; repaint rather than rely on the layout pass.
            if revealed != oldValue { setNeedsDisplay(visibleRect) }
        }
    }
    /// The raw look follows the caret: when it enters another paragraph, the paragraph it left goes
    /// back to the rendered look and the new one to the source look. Not while a drag is still
    /// selecting, and not while the storage is still processing an edit: the layout manager moves
    /// the selection from inside that, when `markers` still describe the text before it, and
    /// `textDidChange`'s pass follows anyway.
    private func updateReveal(stillSelecting: Bool = false) {
        guard presentation == .inline, !stillSelecting, !isRehighlighting, !isReplacingText, let textStorage,
              textStorage.editedMask.isEmpty, textStorage.length <= highlightingLimit else { return }
        if isStyledAside {
            // The look of an edit is on its way, and `markers` count in the text before it. Within
            // the lines that are revealed (the caret after a typed character) nothing moves; a caret
            // that left them has its lines revealed now, by the pass at once.
            let selection = selectedRange()
            if selection.location >= revealed.location, NSMaxRange(selection) <= NSMaxRange(revealed) { return }
            // (In a text too long for that, when the pass on its way is in: `adoptAside`.)
            if textStorage.length <= wholePassLimit { rehighlight() }
            return
        }
        let next = markers.revealedRange(for: selectedRange(), in: currentText)
        guard next != revealed else { return }
        // The reading describes the text before an edit that has not reached `textDidChange` yet.
        guard let reading = currentReading else {
            rehighlight()
            return
        }
        moveReveal(to: next, reading: reading)
    }

    /// Moves the reveal by styling again the lines it leaves and the lines it enters, and nothing
    /// else: the rest of the text keeps its look and its layout, so the caret's next line is where
    /// the layout says and the view stays where it is. The look is the one a whole pass gives
    /// (`ThemedTextViewLayoutTests.movingTheCaretStylesLikeAWholePass`).
    private func moveReveal(to next: NSRange, reading: Reading) {
        let ranges = Self.joined([styledLines(around: revealed, reading: reading), styledLines(around: next, reading: reading)])
        revealed = next
        restyle(ranges, reading: reading)
    }

    /// Styles `ranges` again and nothing else: whole lines with every block they hold a line of
    /// (`styledLines(around:)`), each reset to the base look and given the look a whole pass gives
    /// it, from the tokens that start in it. For a caret that moved, and for pictures that landed.
    private func restyle(_ ranges: [NSRange], reading: Reading) {
        guard let textStorage, !ranges.isEmpty else { return }
        isRehighlighting = true
        defer { isRehighlighting = false }
        let next = revealed
        var found = InlineStyle.Resolved(images: resolvedImages, diagrams: resolvedDiagrams, tables: resolvedTables, math: resolvedMath, hidden: resolvedHidden)
        let inline = inlineStyle
        for range in ranges {
            let tokens = Array(reading.tokens[Self.tokens(of: reading.tokens, startingIn: range)])
            textStorage.beginEditing()
            textStorage.setAttributes(style.baseAttributes, range: range)
            let part = inline.apply(tokens, facts: reading.facts, to: textStorage, images: { self.image(for: $0) }, loadedImages: { self.loadedImage(for: $0) },
                                    diagrams: { self.image(forDiagram: $0) }, tables: { self.image(forTable: $0, width: $1) },
                                    scrollsSideways: { self.wideTables.contains($0) },
                                    math: { self.picture(forMath: $0, display: $1) }, revealed: next, textWidth: textWidth, tableRoom: tableRoom, range: range)
            CodeSyntaxStyle.apply(tokens, to: textStorage, style: style, foreground: codeForeground)
            Self.markGlyphs(of: MarkerIndex(tokens: tokens, resolvedImages: part.images, resolvedDiagrams: part.diagrams, resolvedMath: part.math, alsoHidden: part.hidden),
                            revealed: next, in: textStorage)
            textStorage.endEditing()
            found.images = found.images.filter { !NSLocationInRange($0, range) }.union(part.images)
            found.diagrams = found.diagrams.filter { !NSLocationInRange($0, range) }.union(part.diagrams)
            found.tables = found.tables.filter { !NSLocationInRange($0, range) }.union(part.tables)
            found.math = found.math.filter { !NSLocationInRange($0.key, range) }.merging(part.math) { $1 }
            found.hidden = found.hidden.filter { !NSLocationInRange($0.location, range) } + part.hidden
        }
        resolvedImages = found.images
        resolvedDiagrams = found.diagrams
        resolvedTables = found.tables
        resolvedMath = found.math
        resolvedHidden = found.hidden
        markers = MarkerIndex(tokens: reading.tokens, resolvedImages: found.images, resolvedDiagrams: found.diagrams,
                              resolvedMath: found.math, calloutBlocks: reading.wholes, alsoHidden: found.hidden)
        typingAttributes = style.baseAttributes
        invalidate(ranges)
        completeLayout()
        lineNumberView?.invalidate()
    }

    /// The lines to style again when the reveal covers or uncovers `range`: its paragraphs, the line
    /// before them when they start blank, and the whole of every block these reach into. The blocks
    /// that reveal as one are whole in `range` already (`MarkerIndex.revealedRange`), but they pair a
    /// fence with a `$$` line as well as with a fence, so under a `$$` that is not closed they are not
    /// the code blocks.
    private func styledLines(around range: NSRange, reading: Reading) -> NSRange {
        let text = reading.text
        let clipped = NSIntersectionRange(range, NSRange(location: 0, length: text.length))
        guard clipped.length > 0 else { return NSRange(location: min(range.location, text.length), length: 0) }
        var lines = text.paragraphRange(for: clipped)
        // The line before a blank one carries the margin the blank lines stand in, and gives it to a
        // blank line that is revealed. A definition the page does not show stands in that margin too.
        func isBlank(_ line: NSRange) -> Bool {
            let facts = reading.facts
            guard !facts.lines.isEmpty else { return true }
            let source = facts.lines[facts.line(at: line.location)]
            return !source.isFrontMatter && [.blank, .other].contains(source.layout.leaf)
        }
        if isBlank(text.lineRange(for: NSRange(location: lines.location, length: 0))) {
            var start = lines.location
            while start > 0 {
                let previous = text.lineRange(for: NSRange(location: start - 1, length: 0))
                start = previous.location
                if !isBlank(previous) { break }
            }
            lines = NSUnionRange(NSRange(location: start, length: 0), lines)
        }
        // Every block the lines reach into is styled whole: a fenced block's colors come from its fence
        // and its picture stands for all of it, a table's too, a callout's box runs from its first line
        // to its last, and the lines the page sets as one text are laid out as one. One block may lead
        // into another (the line before a blank one is a block's last).
        var grown = true
        while grown {
            grown = false
            for block in reading.codeBlocks + reading.blocks.blocks where block.location < NSMaxRange(lines) && NSMaxRange(block) > lines.location {
                let whole = NSUnionRange(lines, text.lineRange(for: NSIntersectionRange(block, NSRange(location: 0, length: text.length))))
                if whole != lines {
                    lines = whole
                    grown = true
                }
            }
        }
        return lines
    }

    /// The indexes of the tokens that start in `lines`, whole lines of the text: the tokens come line
    /// by line in the text's order (within a line in no order), so they are one run.
    private static func tokens(of tokens: [MarkdownHighlighter.Token], startingIn lines: NSRange) -> Range<Int> {
        func firstIndex(at location: Int) -> Int {
            var low = 0
            var high = tokens.count
            while low < high {
                let mid = (low + high) / 2
                if tokens[mid].range.location < location {
                    low = mid + 1
                } else {
                    high = mid
                }
            }
            return low
        }
        let lower = firstIndex(at: lines.location)
        return lower..<max(lower, firstIndex(at: NSMaxRange(lines)))
    }

    /// `ranges` in order, without the empty ones, those that overlap or touch as one.
    private static func joined(_ ranges: [NSRange]) -> [NSRange] {
        var result: [NSRange] = []
        for range in ranges.filter({ $0.length > 0 }).sorted(by: { $0.location < $1.location }) {
            if let last = result.last, range.location <= NSMaxRange(last) {
                result[result.count - 1] = NSUnionRange(last, range)
            } else {
                result.append(range)
            }
        }
        return result
    }

    /// Local images are here right away, as far as the layout goes (found through `attachmentSearch`
    /// when they are not where the destination says): their size is, and `LocalPictures` brings the
    /// bitmap. http(s) ones are fetched once through `remoteImageLoader` (only with `loadsRemoteImages`)
    /// and, once here, re-render the text. Every outcome is cached per destination, misses too.
    func image(for destination: String) -> NSImage? {
        if let cached = imageCache[destination] { return cached }
        let url = URL(string: destination, relativeTo: baseURL)?.absoluteURL ?? baseURL?.appendingPathComponent(destination)
        guard let url else {
            imageCache[destination] = .some(nil)
            return nil
        }
        if url.isFileURL {
            let located = baseURL.flatMap { attachmentSearch.locate(url, from: $0) } ?? url
            let loaded = pictures.picture(at: located)
            imageCache[destination] = .some(loaded)
            return loaded
        }
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? ""), loadsRemoteImages, !pendingImages.contains(destination) else {
            if !url.isFileURL, !pendingImages.contains(destination) { imageCache[destination] = .some(nil) }
            return nil
        }
        pendingImages.insert(destination)
        remoteImageLoader(url) { [weak self] image in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pendingImages.remove(destination)
                self.imageCache[destination] = .some(image)
                // Pictures that land together share one pass (each ran a whole one, PERF-2).
                if image != nil, self.presentation == .inline {
                    self.scheduleRehighlight()
                }
            }
        }
        // A loader that answered before it returned has its picture used at once.
        if let loaded = imageCache[destination] { return loaded }
        return nil
    }

    /// The picture for `destination` that asks nothing of the web: the one already here, or a file's.
    /// It is what the caret's own paragraph shows, where a destination may be half typed.
    private func loadedImage(for destination: String) -> NSImage? {
        if let cached = imageCache[destination] { return cached }
        let url = URL(string: destination, relativeTo: baseURL)?.absoluteURL ?? baseURL?.appendingPathComponent(destination)
        return url?.isFileURL == true ? image(for: destination) : nil
    }

    /// Diagram pictures are drawn for text widths in steps of this many points, so a resize asks
    /// for few of them; `InlineStyle.reserveDiagrams` scales a picture down to the text width.
    nonisolated static let diagramWidthStep: CGFloat = 32

    /// A diagram in one look, whatever the width.
    nonisolated struct DiagramLook: Hashable, Sendable {
        let kind: DiagramRequest.Kind
        let source: String
        let theme: Theme
        let dark: Bool
        let scale: CGFloat

        init(_ request: DiagramRequest) {
            kind = request.kind
            source = request.source
            theme = request.theme
            dark = request.dark
            scale = request.scale
        }
    }

    /// The last picture drawn of each diagram, shown while one for a new width is on its way, and the
    /// width it was asked for.
    private var latestDiagrams: [DiagramLook: NSImage] = [:]
    private var latestWidths: [DiagramLook: CGFloat] = [:]

    /// The tables' pictures that came wider than the room they were drawn for: a table too wide for
    /// it, drawn whole (`DiagramWebRenderer.tableImage`), which scrolls sideways in that room.
    private let wideTables = NSHashTable<NSImage>.weakObjects()

    /// A diagram's picture in the current look, once `diagramRenderer` has drawn it; the first call
    /// starts the drawing, and the diagram is styled again when it lands. Meanwhile, and during a live
    /// resize, the picture drawn for another width stands in. Every outcome is cached, misses too, one
    /// width per diagram.
    func image(forDiagram source: String) -> NSImage? {
        blockImage(pictureLook.diagramRequest(source))
    }

    /// What the stage's pictures are asked in: the theme, the appearance, the text's scale and width,
    /// the pixels a point has. A pass worked out aside asks with the same words (`PictureSnapshot`).
    nonisolated struct PictureLook: Sendable {
        let theme: Theme
        let dark: Bool
        let scale: CGFloat
        let pixels: CGFloat
        /// The body's size in points, a formula's font size.
        let fontSize: CGFloat
        let textWidth: CGFloat

        func diagramRequest(_ source: String) -> DiagramRequest {
            let step = ThemedTextView.diagramWidthStep
            return DiagramRequest(source: source, theme: theme, dark: dark, scale: scale, width: max(step, (textWidth / step).rounded(.down) * step), pixels: pixels)
        }

        func tableRequest(_ source: String, width: CGFloat) -> DiagramRequest {
            // The source is cut from the text view's UTF-16 and is the key the picture is kept under: as a
            // string of Swift's own it is hashed and compared at a fraction of the cost, at every pass.
            var source = source
            source.makeContiguousUTF8()
            return DiagramRequest(kind: .table, source: source, theme: theme, dark: dark, scale: scale, width: max(40, width.rounded(.down)), pixels: pixels)
        }

        func mathRequest(_ tex: String, display: Bool) -> MathRequest {
            MathRequest(tex: tex, display: display, theme: theme, dark: dark, fontSize: fontSize)
        }
    }

    private var pictureLook: PictureLook {
        PictureLook(theme: theme, dark: style.isDark, scale: style.scale, pixels: pictureDensity, fontSize: style.body.pointSize, textWidth: textWidth)
    }

    /// A table's picture, the page's own table drawn at `width`, the room its paragraph has: a table
    /// wraps its cells to the width it gets, so the picture is drawn for that very width, and while a
    /// new one is on its way the last one stands in.
    func image(forTable source: String, width: CGFloat) -> NSImage? {
        blockImage(pictureLook.tableRequest(source, width: width))
    }

    /// The pixels a point has on the sharpest screen there is: what the stage's pictures are drawn
    /// with, as `LocalPictures` decodes for it.
    private var pictureDensity: CGFloat {
        max(1, NSScreen.screens.map(\.backingScaleFactor).max() ?? 2)
    }

    private func blockImage(_ request: DiagramRequest) -> NSImage? {
        if let cached = diagramCache[request] { return cached }
        let look = DiagramLook(request)
        let latest = latestDiagrams[look]
        guard hasWidth else {
            awaitsWidth = true
            return latest
        }
        if inLiveResize, latest != nil { return latest }
        // A table drawn narrower than the room it was asked for wraps nothing: it is as wide as it
        // gets, and its picture is the one for any room it fits. (With tables that take the window's
        // width, every table of the text would be drawn again each time the window's width changed.)
        if request.kind == .table, let latest, let asked = latestWidths[look], latest.size.width + 1 <= min(asked, request.width) {
            take(latest, for: request)
            return latest
        }
        guard !pendingDiagrams.contains(request) else { return latest ?? rooms[request] }
        // Drawn before, for an editor that is gone (another mode's, another window's): here at once.
        if diagramRenderer == nil, let drawn = DiagramWebRenderer.shared.cachedImage(for: request) {
            take(drawn, for: request)
            return drawn
        }
        pendingDiagrams.insert(request)
        wantedDiagrams[look] = request
        queuedDiagrams.append(request)
        waitingDiagrams.insert(request)
        // A renderer that answers before it returns has its picture used by the pass that asks.
        let outer = asking
        asking = request
        drawQueued()
        asking = outer
        if let drawn = diagramCache[request] { return drawn }
        // Nothing stands in for a table that was never drawn: its room does.
        return latest ?? (pendingDiagrams.contains(request) ? room(for: request) : nil)
    }

    /// The diagrams and tables asked for and not handed to the renderer yet, in the order they were
    /// asked in, the text's; `waitingDiagrams` says which of them still wait (one drawn out of its
    /// turn stays in the list and is passed over).
    private var queuedDiagrams: [DiagramRequest] = []
    private var waitingDiagrams: Set<DiagramRequest> = []
    /// Those the renderer is drawing.
    private var drawingDiagrams: Set<DiagramRequest> = []
    /// The request whose renderer is being called by the pass that asks for it.
    private var asking: DiagramRequest?
    /// How many pictures the renderer is given at a time: nil is three for the app's stage and all of
    /// them for a renderer of the tests'. The stage draws one after another in the order it is asked,
    /// so what it has not been handed yet can still go first: the tables that show.
    var picturesAtATime: Int?

    /// Hands the renderer the next requests that wait, as many as it takes at a time: first those
    /// whose room shows in the view now, from the top, then the others in the text's order. A text
    /// of hundreds of tables has its pictures drawn for seconds, and one scrolled to the middle of
    /// it waited for every table above.
    private func drawQueued() {
        let limit = picturesAtATime ?? (diagramRenderer == nil ? 3 : Int.max)
        while drawingDiagrams.count < limit, let request = nextQueued() {
            draw(request)
        }
    }

    private func nextQueued() -> DiagramRequest? {
        if let shown = shownRoom(), waitingDiagrams.remove(shown) != nil { return shown }
        while let request = queuedDiagrams.first {
            queuedDiagrams.removeFirst()
            guard waitingDiagrams.remove(request) != nil else { continue }
            // Given up for a newer request (another width) before its turn came.
            guard wantedDiagrams[DiagramLook(request)] == request else {
                pendingDiagrams.remove(request)
                forgetRoom(for: request)
                continue
            }
            return request
        }
        return nil
    }

    /// The topmost request that waits and whose room is in the part of the text that shows.
    private func shownRoom() -> DiagramRequest? {
        guard !rooms.isEmpty, presentation == .inline, let layoutManager, let textContainer, let textStorage,
              textStorage.editedMask.isEmpty, textStorage.length > 0 else { return nil }
        let origin = textContainerOrigin
        let glyphs = layoutManager.glyphRange(forBoundingRectWithoutAdditionalLayout: visibleRect.offsetBy(dx: -origin.x, dy: -origin.y), in: textContainer)
        let characters = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        guard characters.length > 0, NSMaxRange(characters) <= textStorage.length else { return nil }
        var found: DiagramRequest?
        textStorage.enumerateAttribute(.mathPicture, in: characters, options: []) { value, _, stop in
            guard let picture = value as? MathPicture, let request = roomRequests[ObjectIdentifier(picture.image)], waitingDiagrams.contains(request) else { return }
            found = request
            stop.pointee = true
        }
        return found
    }

    private func draw(_ request: DiagramRequest) {
        let look = DiagramLook(request)
        drawingDiagrams.insert(request)
        let landed: (NSImage?) -> Void = { [weak self] image in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.drawingDiagrams.remove(request)
                self.pendingDiagrams.remove(request)
                let hadRoom = self.forgetRoom(for: request)
                defer { self.drawQueued() }
                // Given up for a newer request: nothing was drawn, and nothing is known of this one.
                guard image != nil || self.wantedDiagrams[look] == request else { return }
                self.take(image, for: request)
                // A table that cannot be drawn gives its room up for its source.
                if image != nil || hadRoom, self.presentation == .inline, self.asking != request {
                    self.landedDiagrams.insert(request)
                    self.scheduleRestyle()
                }
            }
        }
        if let diagramRenderer {
            diagramRenderer(request, landed)
        } else {
            Task { @MainActor [weak self] in
                landed(await DiagramWebRenderer.shared.image(for: request) { self?.wantedDiagrams[look] == request })
            }
        }
    }

    /// The room kept for each table whose picture is on its way and that has none to stand in: a
    /// picture of nothing, as large as the table is reckoned to be (`TableRoom`). The table's source
    /// used to show until its picture landed, and the text below moved by the difference; now the
    /// room is there from the pass that asks, and the picture takes its place.
    private var rooms: [DiagramRequest: NSImage] = [:]
    private var roomRequests: [ObjectIdentifier: DiagramRequest] = [:]

    /// Whether `image` is the room of a table whose picture is on its way, for tests.
    func isRoom(_ image: NSImage) -> Bool {
        roomRequests[ObjectIdentifier(image)] != nil
    }

    private func room(for request: DiagramRequest) -> NSImage? {
        if let room = rooms[request] { return room }
        guard let room = Self.room(for: request) else { return nil }
        keep(room, for: request)
        return room
    }

    private func keep(_ room: NSImage, for request: DiagramRequest) {
        rooms[request] = room
        roomRequests[ObjectIdentifier(room)] = request
    }

    /// Gives up the room kept for `request`; whether there was one.
    @discardableResult
    private func forgetRoom(for request: DiagramRequest) -> Bool {
        guard let room = rooms.removeValue(forKey: request) else { return false }
        roomRequests.removeValue(forKey: ObjectIdentifier(room))
        return true
    }

    /// A picture of nothing in the size the table of `request` is reckoned to take; nil for a diagram
    /// and for the front matter, whose lines are hidden while its picture is on its way.
    nonisolated static func room(for request: DiagramRequest) -> NSImage? {
        guard request.kind == .table,
              let height = TableRoom.height(of: request.source, width: request.width, typography: request.theme.typography, scale: request.scale) else { return nil }
        return NSImage(size: NSSize(width: request.width, height: height.rounded(.up)))
    }

    /// Keeps what was drawn for `request`, a miss too, in place of the picture for any other width.
    private func take(_ image: NSImage?, for request: DiagramRequest) {
        let look = DiagramLook(request)
        diagramCache = diagramCache.filter { DiagramLook($0.key) != look }
        diagramCache[request] = .some(image)
        guard let image else { return }
        if request.kind == .table, image.size.width > request.width + 0.5 { wideTables.add(image) }
        // A table drawn anew, for another width, stays where the last picture of it was scrolled to.
        if let last = latestDiagrams[look] { (layoutManager as? InlineLayoutManager)?.keepOffset(of: last, for: image) }
        // The same picture taken for another room keeps the width it was drawn for.
        if latestDiagrams[look] !== image { latestWidths[look] = request.width }
        latestDiagrams[look] = image
    }

    /// The pictures the view has at one moment, for a pass worked out away from it. What is here is
    /// used as the view would use it; what is not is noted, and asked for when the pass is in the
    /// text (`adoptAside`): the view's own asking starts drawings and loads, on the main thread.
    nonisolated final class PictureSnapshot: @unchecked Sendable {
        private let look: PictureLook
        private let images: [String: NSImage?]
        private let diagrams: [DiagramRequest: NSImage?]
        private let latest: [DiagramLook: NSImage]
        private let wide: Set<ObjectIdentifier>
        private let math: [MathRequest: MathPicture?]
        private let inLiveResize: Bool
        private let hasWidth: Bool
        private let lock = NSLock()
        private var asked: (diagrams: [(request: DiagramRequest, given: ObjectIdentifier?)], math: [MathRequest], images: [String], loaded: [String]) = ([], [], [], [])
        /// The rooms the view keeps for tables on their way, and those made here for the tables this
        /// pass is the first to ask for.
        private var rooms: [DiagramRequest: NSImage]
        private var made: [DiagramRequest: NSImage] = [:]

        @MainActor init(of view: ThemedTextView) {
            look = view.pictureLook
            images = view.imageCache
            diagrams = view.diagramCache
            latest = view.latestDiagrams
            wide = Set(view.wideTables.allObjects.map(ObjectIdentifier.init))
            math = view.mathCache
            inLiveResize = view.inLiveResize
            hasWidth = view.hasWidth
            rooms = view.rooms
        }

        /// The rooms made for this pass: the view keeps them for the pictures it then asks for.
        var madeRooms: [DiagramRequest: NSImage] { lock.withLock { made } }

        /// The diagrams and tables asked for that were not here, each with the picture that stood in for it.
        var askedDiagrams: [(request: DiagramRequest, given: ObjectIdentifier?)] { lock.withLock { asked.diagrams } }
        var askedMath: [MathRequest] { lock.withLock { asked.math } }
        var askedImages: [String] { lock.withLock { asked.images } }
        var askedLoadedImages: [String] { lock.withLock { asked.loaded } }

        var source: PictureSource {
            PictureSource(images: { self.image($0, loaded: false) }, loadedImages: { self.image($0, loaded: true) },
                          diagrams: { self.block(self.look.diagramRequest($0)) }, tables: { self.block(self.look.tableRequest($0, width: $1)) },
                          scrollsSideways: { self.wide.contains(ObjectIdentifier($0)) },
                          math: { self.formula(self.look.mathRequest($0, display: $1)) })
        }

        private func image(_ destination: String, loaded: Bool) -> NSImage? {
            if let cached = images[destination] { return cached }
            lock.withLock {
                if loaded { asked.loaded.append(destination) } else { asked.images.append(destination) }
            }
            return nil
        }

        /// As `ThemedTextView.blockImage`: the picture for this very request, a miss that is known, or
        /// the last picture of the diagram, which stands in.
        private func block(_ request: DiagramRequest) -> NSImage? {
            if let cached = diagrams[request] { return cached }
            var standIn = latest[DiagramLook(request)]
            if inLiveResize, standIn != nil { return standIn }
            return lock.withLock {
                // A table never drawn has its room, as in the view.
                if standIn == nil, hasWidth {
                    if let room = rooms[request] {
                        standIn = room
                    } else if let room = ThemedTextView.room(for: request) {
                        rooms[request] = room
                        made[request] = room
                        standIn = room
                    }
                }
                asked.diagrams.append((request, standIn.map(ObjectIdentifier.init)))
                return standIn
            }
        }

        private func formula(_ request: MathRequest) -> MathPicture? {
            if let cached = math[request] { return cached }
            lock.withLock { asked.math.append(request) }
            return nil
        }
    }

    /// Pictures stood in at the old width while the window was resized; the new width's are drawn now,
    /// and the text, laid out only where it showed during the resize, is laid out whole.
    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        if presentation == .inline, !resolvedDiagrams.isEmpty || !resolvedTables.isEmpty {
            rehighlight()
        }
        completeLayout()
    }

    /// A formula's picture in the current look, once `mathRenderer` has drawn it; the first call
    /// starts the drawing and re-renders the text when it lands (one pass however many land
    /// together). Every outcome is cached, misses too.
    func picture(forMath tex: String, display: Bool) -> MathPicture? {
        mathPicture(for: pictureLook.mathRequest(tex, display: display))
    }

    private func mathPicture(for request: MathRequest) -> MathPicture? {
        if let cached = mathCache[request] { return cached }
        guard !pendingMath.contains(request) else { return nil }
        pendingMath.insert(request)
        var isAsking = true
        mathRenderer(request) { [weak self] picture in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pendingMath.remove(request)
                self.mathCache[request] = .some(picture)
                if picture != nil, self.presentation == .inline, !isAsking {
                    self.landedMath.insert(request)
                    self.scheduleRestyle()
                }
            }
        }
        isAsking = false
        if let drawn = mathCache[request] { return drawn }
        return nil
    }

    private func scheduleRehighlight() {
        guard !rehighlightScheduled else { return }
        rehighlightScheduled = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.rehighlightScheduled = false
            if self.presentation == .inline { self.rehighlight() }
        }
    }

    /// The diagrams, tables and formulas whose pictures landed since their blocks were last styled.
    private var landedDiagrams: Set<DiagramRequest> = []
    private var landedMath: Set<MathRequest> = []
    /// The destinations of the images that a pass worked out aside found no picture for and that have one.
    private var landedImages: Set<String> = []
    private var restyleScheduled = false

    /// Has the blocks of the pictures that landed styled again, in the main actor's next turn: those
    /// that land together share it.
    private func scheduleRestyle() {
        guard !restyleScheduled else { return }
        restyleScheduled = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.restyleScheduled = false
            self.restyleLanded()
        }
    }

    /// Styles again the blocks whose pictures landed, and only those: every picture used to run a
    /// pass over the whole text when it landed (30 ms for a text of 85,000 characters, 124 ms for one
    /// of 185,000, whose 48 tables kept the window busy for eight seconds after it opened). A text
    /// that changed since it was read gets its whole pass.
    private func restyleLanded() {
        // A pass under way (none is, between two turns of the main actor) would have them wait.
        guard !isRehighlighting else {
            scheduleRestyle()
            return
        }
        // The pass that is on its way aside takes them in, or asks again when it is in (`adoptAside`).
        guard !isStyledAside else { return }
        let diagrams = landedDiagrams
        let math = landedMath
        let images = landedImages
        landedDiagrams = []
        landedMath = []
        landedImages = []
        guard presentation == .inline, !(diagrams.isEmpty && math.isEmpty && images.isEmpty) else { return }
        guard let reading = currentReading, let textStorage, textStorage.editedMask.isEmpty else {
            rehighlight()
            return
        }
        let blocks = Self.blocks(drawnAs: diagrams, math, images, in: reading)
        restyle(Self.joined(blocks.map { styledLines(around: $0, reading: reading) }), reading: reading)
    }

    /// The tables, diagrams and formulas of `reading` that the pictures of `diagrams` and `math` are
    /// of, found by the sources they were asked with (`InlineStyle` asks by source, not by place).
    private static func blocks(drawnAs diagrams: Set<DiagramRequest>, _ math: Set<MathRequest>, _ images: Set<String> = [], in reading: Reading) -> [NSRange] {
        let text = reading.text
        var blocks: [NSRange] = []
        if !images.isEmpty {
            for token in reading.tokens {
                if case .image(let destination) = token.kind, images.contains(destination), NSMaxRange(token.range) <= text.length { blocks.append(token.range) }
            }
        }
        let tables = Set(diagrams.filter { $0.kind == .table }.map(\.source))
        if !tables.isEmpty {
            blocks += reading.tables.filter { NSMaxRange($0) <= text.length && tables.contains(text.substring(with: $0)) }
        }
        let sources = Set(diagrams.filter { $0.kind == .diagram }.map(\.source))
        let formulas = Set(math.map(\.tex))
        guard !sources.isEmpty || !formulas.isEmpty else { return blocks }
        for block in InlineStyle.fencedBlocks(in: reading.tokens, text: text) where NSMaxRange(block.range) <= text.length {
            let source = block.lines.joined(separator: "\n")
            if block.isDiagram ? sources.contains(MermaidRenderer.key(for: source)) : block.isMath && formulas.contains(source.trimmingCharacters(in: .whitespacesAndNewlines)) {
                blocks.append(block.range)
            }
        }
        guard !formulas.isEmpty else { return blocks }
        for token in reading.tokens {
            guard case .math = token.kind, token.markers.count == 2, NSMaxRange(token.range) <= text.length else { continue }
            let open = NSMaxRange(token.markers[0])
            let tex = text.substring(with: NSRange(location: open, length: max(0, token.markers[1].location - open))).trimmingCharacters(in: .whitespacesAndNewlines)
            if formulas.contains(tex) { blocks.append(token.range) }
        }
        return blocks
    }

    /// The column follows the width, and pictures are fitted to the text width, so a width change
    /// re-fits both; the text is laid out whole again once the width has settled.
    ///
    /// Until then the text's height is a guess, and the view does not get shorter on a guess: one
    /// below the visible part's height hides a scroll bar that takes room (System Settings ▸ Appearance
    /// ▸ Show scroll bars: Always, or a mouse), which widens the text, which drops the layout again,
    /// and the bar and the layout went round after each other.
    override func setFrameSize(_ newSize: NSSize) {
        let isNewWidth = newSize.width != layoutWidth
        if isNewWidth { awaitsLayout = true }
        super.setFrameSize(awaitsLayout ? NSSize(width: newSize.width, height: max(newSize.height, frame.height)) : newSize)
        guard isNewWidth else { return }
        layoutWidth = newSize.width
        isSettingWidth = true
        updateInsets()
        refitPictures()
        isSettingWidth = false
        scheduleLayoutCompletion()
    }

    /// Fits Live Preview's pictures (images, diagrams, formulas) to the text width again.
    private func refitPictures() {
        if presentation == .inline, awaitsWidth || !resolvedImages.isEmpty || !resolvedDiagrams.isEmpty || !resolvedTables.isEmpty || !resolvedMath.isEmpty {
            rehighlight()
        }
    }

    /// With the readable column, Live Preview's text sits where the theme's page has it
    /// (`InlineLayout.column`): the same left edge, width and room above, so a paragraph wraps at the
    /// same words in both and stays where it is when the mode changes. Otherwise 16 points all around.
    ///
    /// The view's inset is the same on both sides of the container, and nothing is drawn outside the
    /// container. Without line numbers the column is as far from one edge as from the other, and the
    /// inset is that. With them the page has its gutter on the left, 4.5 em where the numbers stand:
    /// the container starts where the gutter does, and its lines are laid out the rest of the way in
    /// (`PageTextContainer`).
    private func updateInsets() {
        var inset = NSSize(width: 16, height: 16)
        var leading: CGFloat = 0
        var trailing: CGFloat = 0
        let padding = textContainer?.lineFragmentPadding ?? 0
        let gutter = CGFloat(PageTypography.lineNumberGutter) * style.body.pointSize
        if presentation == .inline {
            if readableWidth {
                let column = InlineLayout.column(viewWidth: bounds.width, typography: style.typography, scale: style.scale, lineNumbers: showsLineNumbers)
                let right = max(0, bounds.width - column.x - column.width)
                let edge = showsLineNumbers ? max(0, column.x - gutter) : column.x
                inset = NSSize(width: max(0, min(edge, right) - padding), height: column.top)
                leading = max(0, column.x - inset.width - padding)
                trailing = max(0, right - inset.width - padding)
            } else if showsLineNumbers {
                inset.width = 4
                leading = max(0, gutter - inset.width - padding)
                trailing = 16 - inset.width
            }
        }
        if let page = textContainer as? PageTextContainer {
            page.leading = leading
            page.trailing = trailing
        }
        if textContainerInset != inset {
            textContainerInset = inset
        }
    }

    /// Live Preview draws the page's line numbers left of the text's lines, where no line is laid
    /// out: what the text system asks to draw again for its lines reaches over there too, or a number
    /// would stay where its line was.
    ///
    /// A table that takes the window's width stands past its line on both sides: where there may be
    /// such, what is drawn again for a line is the view's whole width at its height.
    override func setNeedsDisplay(_ rect: NSRect, avoidAdditionalLayout flag: Bool) {
        var rect = rect
        if presentation == .inline, showsLineNumbers, rect.minX > 0 {
            rect.size.width += rect.minX
            rect.origin.x = 0
        }
        if drawsBreakouts {
            rect.size.width = max(rect.maxX, bounds.maxX) - min(rect.minX, bounds.minX)
            rect.origin.x = min(rect.minX, bounds.minX)
        }
        super.setNeedsDisplay(rect, avoidAdditionalLayout: flag)
    }

    /// The text view has its layout manager draw within the text container and no further: it clips
    /// to the container, and leaves that clip behind (probed 2026-12-31: what is drawn after
    /// `super.draw` is cut at the container's edges unless the graphics state is put back). A table
    /// that takes the window's width reaches past the container: those pictures are drawn here,
    /// after everything else, wherever what is being drawn shows them.
    override func draw(_ dirtyRect: NSRect) {
        guard drawsBreakouts, let layoutManager = layoutManager as? InlineLayoutManager else {
            super.draw(dirtyRect)
            return
        }
        NSGraphicsContext.saveGraphicsState()
        super.draw(dirtyRect)
        NSGraphicsContext.restoreGraphicsState()
        let origin = textContainerOrigin
        layoutManager.drawBreakouts(in: dirtyRect.offsetBy(dx: -origin.x, dy: -origin.y), at: origin)
    }

    /// A click on a drawn task box toggles it instead of moving the caret.
    override func mouseDown(with event: NSEvent) {
        if presentation == .inline, let box = taskBox(at: convert(event.locationInWindow, from: nil)) {
            toggle(taskBox: box)
            return
        }
        super.mouseDown(with: event)
    }

    /// The `[ ]` whose drawn checkbox is under `point` (view coordinates); nil on revealed lines, which
    /// show the source. The box stands left of its item's text, where no character is, so it is found
    /// from the line on screen at that height and the marker its paragraph carries.
    func taskBox(at point: NSPoint) -> NSRange? {
        guard presentation == .inline, let layoutManager, let textContainer, let textStorage, textStorage.length > 0 else { return nil }
        let origin = textContainerOrigin
        let local = NSPoint(x: point.x - origin.x, y: point.y - origin.y)
        let glyph = layoutManager.glyphIndex(for: NSPoint(x: textContainer.size.width / 2, y: local.y), in: textContainer)
        guard glyph < layoutManager.numberOfGlyphs else { return nil }
        var glyphs = NSRange()
        let rect = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &glyphs)
        let used = layoutManager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
        let first = layoutManager.characterIndexForGlyph(at: glyphs.location)
        guard used.minY <= local.y, local.y <= used.maxY, first < textStorage.length, !NSLocationInRange(first, revealed),
              let marker = textStorage.attribute(.listMarker, at: first, effectiveRange: nil) as? ListMarker, case .task = marker.kind,
              let offset = marker.boxOffset else { return nil }
        let text = textStorage.mutableString
        let paragraph = text.paragraphRange(for: NSRange(location: first, length: 0))
        // Only the item's first line on screen has the box.
        guard glyphs.location == 0 || layoutManager.characterIndexForGlyph(at: glyphs.location - 1) < paragraph.location
                || layoutManager.lineFragmentRect(forGlyphAt: glyphs.location - 1, effectiveRange: nil).minY < rect.minY else { return nil }
        let baseline = rect.minY + layoutManager.location(forGlyphAt: glyphs.location).y
        let box = InlineLayoutManager.taskBox(of: marker, columnLeft: rect.minX + textContainer.lineFragmentPadding, baseline: baseline, style: style)
        let range = NSRange(location: paragraph.location + offset, length: 3)
        guard box.insetBy(dx: -3, dy: -3).contains(local), NSMaxRange(range) <= text.length, text.character(at: range.location) == 0x5B else { return nil }
        return range
    }

    /// Flips `[ ]`/`[x]` through the undoable change path; the caret stays where it is.
    func toggle(taskBox box: NSRange) {
        guard let textStorage, box.length == 3 else { return }
        let middle = NSRange(location: box.location + 1, length: 1)
        let replacement = currentText.character(at: middle.location) == 0x20 ? "x" : " "
        guard shouldChangeText(in: middle, replacementString: replacement) else { return }
        textStorage.replaceCharacters(in: middle, with: replacement)
        keepsReplacedLook = true
        didChangeText()
        keepsReplacedLook = false
    }

    // MARK: A wide table scrolls sideways

    /// What the wheel gesture under way is doing: nothing here (it is the document's), held back while
    /// the fingers rest over a wide table, or scrolling that table's picture, which shows in `window`.
    private enum WheelGesture {
        case document
        case held
        case table(MathPicture, window: NSRect)
    }

    private var wheelGesture = WheelGesture.document
    /// How far one step of a wheel without fine deltas scrolls a table sideways.
    private static let wheelStep: CGFloat = 16

    /// An override of `scrollWheel` alone would take the scroll view's own tracking of gestures from
    /// the whole editor; all but a table's sideways gestures still go to it.
    override class var isCompatibleWithResponsiveScrolling: Bool { true }

    /// A sideways gesture over a table too wide for the column scrolls that table, as it scrolls in
    /// its box on the page; any other is the document's.
    override func scrollWheel(with event: NSEvent) {
        if scrollsTable(with: event) { return }
        super.scrollWheel(with: event)
    }

    /// The picture scrolled sideways under `point` (view coordinates) and the part of the view it
    /// shows in: a table too wide for the column, in Live Preview.
    func sidewaysPicture(at point: NSPoint) -> (picture: MathPicture, window: NSRect)? {
        guard presentation == .inline, let layoutManager = layoutManager as? InlineLayoutManager, let textContainer else { return nil }
        let origin = textContainerOrigin
        guard let found = layoutManager.sidewaysPicture(at: NSPoint(x: point.x - origin.x, y: point.y - origin.y), in: textContainer) else { return nil }
        return (found.picture, found.window.offsetBy(dx: origin.x, dy: origin.y))
    }

    /// Whether `event` belongs to a wide table under the pointer, which it then scrolls sideways. A
    /// gesture is the table's from its start to the end of its momentum when it starts sideways over
    /// one, and the document's otherwise, whichever way it turns later; a wheel's every event stands
    /// alone (with Shift held, an up-and-down wheel turns sideways).
    func scrollsTable(with event: NSEvent) -> Bool {
        let point = convert(event.locationInWindow, from: nil)
        let isSideways = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
        if event.phase.isEmpty, event.momentumPhase.isEmpty {
            guard isSideways, let table = sidewaysPicture(at: point) else { return false }
            scroll(table.picture, by: -event.scrollingDeltaX * (event.hasPreciseScrollingDeltas ? 1 : Self.wheelStep), in: table.window)
            return true
        }
        if event.phase.contains(.mayBegin) {
            // Fingers at rest, and no telling yet which way they go: over a wide table the scroll view
            // is not told, or it would track the whole gesture itself.
            wheelGesture = sidewaysPicture(at: point) == nil ? .document : .held
        } else if event.phase.contains(.began) {
            if isSideways, let table = sidewaysPicture(at: point) {
                wheelGesture = .table(table.picture, window: table.window)
            } else {
                wheelGesture = .document
            }
        }
        switch wheelGesture {
        case .document:
            return false
        case .held:
            if event.phase.contains(.ended) || event.phase.contains(.cancelled) { wheelGesture = .document }
            return true
        case .table(let picture, let window):
            scroll(picture, by: -event.scrollingDeltaX, in: window)
            if event.momentumPhase.contains(.ended) || event.momentumPhase.contains(.cancelled) { wheelGesture = .document }
            return true
        }
    }

    private func scroll(_ picture: MathPicture, by delta: CGFloat, in window: NSRect) {
        guard let layoutManager = layoutManager as? InlineLayoutManager, layoutManager.scroll(picture, by: delta) else { return }
        setNeedsDisplay(window)
    }

    /// Opens what a link in Live Preview leads to; tests put their own in its place.
    var opensLink: ((URL) -> Void)?

    /// A click on a rendered link follows it, as on the page: a destination opens (`LinkOpener`), a
    /// link into the document (`#heading`, a footnote's number) scrolls there. Only rendered text has
    /// links; the caret's own line is source, where a click puts the caret. ⌥-click puts the caret
    /// into a rendered link's text instead, which reveals its line.
    override func clicked(onLink link: Any, at charIndex: Int) {
        let destination = (link as? String) ?? (link as? URL)?.absoluteString ?? ""
        if NSApp.currentEvent?.modifierFlags.contains(.option) == true {
            setSelectedRange(NSRange(location: charIndex, length: 0))
        } else if destination.hasPrefix("#") {
            scroll(toAnchor: String(destination.dropFirst()))
        } else if let url = URL(string: destination, relativeTo: baseURL)?.absoluteURL {
            if let opensLink {
                opensLink(url)
            } else {
                LinkOpener.open(url, from: baseURL, attachments: attachmentSearch, in: window)
            }
        }
    }

    /// Told where the rendered link under the pointer leads, as the status bar shows it
    /// (`LinkTarget.display`), and nil when the pointer is over none: a link's text says nothing about
    /// its destination, and a plain click follows it.
    var onHoverLink: ((String?) -> Void)?
    private var hoveredLink: String?
    private var hoverTracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTracking { removeTrackingArea(hoverTracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        hoverTracking = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        reportHover(linkTarget(at: convert(event.locationInWindow, from: nil)))
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        reportHover(nil)
    }

    private func reportHover(_ target: String?) {
        guard target != hoveredLink else { return }
        hoveredLink = target
        onHoverLink?(target)
    }

    /// Where the rendered link at `point` (view coordinates) leads, as a click there would open it: a
    /// place in the document as `#name`, anything else resolved against the document's folder. Nil
    /// where no rendered link is drawn; revealed lines are source and have none.
    func linkTarget(at point: NSPoint) -> String? {
        guard presentation == .inline, let layoutManager, let textContainer, let textStorage, textStorage.length > 0 else { return nil }
        let origin = textContainerOrigin
        let local = NSPoint(x: point.x - origin.x, y: point.y - origin.y)
        let glyph = layoutManager.glyphIndex(for: local, in: textContainer)
        guard glyph < layoutManager.numberOfGlyphs,
              layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: textContainer).contains(local) else { return nil }
        let index = layoutManager.characterIndexForGlyph(at: glyph)
        guard index < textStorage.length, let link = textStorage.attribute(.link, at: index, effectiveRange: nil) else { return nil }
        let destination = (link as? String) ?? (link as? URL)?.absoluteString ?? ""
        if destination.hasPrefix("#") { return destination }
        guard let url = URL(string: destination, relativeTo: baseURL)?.absoluteURL else { return destination.isEmpty ? nil : destination }
        return LinkTarget.display(url.absoluteString)
    }

    /// Scrolls to what an in-page link names, when the text has it. A footnote that is not written at
    /// the text's end, where the page sets the footnotes, shows nothing where it is written: the
    /// caret goes to it, which shows its source.
    func scroll(toAnchor anchor: String) {
        let name = anchor.removingPercentEncoding ?? anchor
        guard let line = line(ofAnchor: name) else { return }
        if name.hasPrefix("fn-"), let reading = currentReading, reading.facts.lines.indices.contains(line), reading.facts.lines[line].layout.leaf == .other {
            setSelectedRange(NSRange(location: reading.facts.lines[line].range.location, length: 0))
            scrollRangeToVisible(selectedRange())
            return
        }
        scroll(toLine: Double(line))
    }

    /// The 0-based line the page's element with the id `name` comes from: a footnote's definition
    /// (`fn-label`) or first reference (`fnref-label`), or the heading with that id (GitHub's slug of
    /// its text, a taken one counted on: `HeadingAnchors`).
    func line(ofAnchor name: String) -> Int? {
        let text = string as NSString
        let footnoteAnchors: [(String, MarkdownHighlighter.Token.Kind)] = [("fnref-", .footnoteReference), ("fn-", .footnoteDefinition)]
        for (prefix, kind) in footnoteAnchors where name.hasPrefix(prefix) {
            let label = MarkdownHighlighter.normalized(label: String(name.dropFirst(prefix.count)))
            let tokens = reading?.tokens ?? MarkdownHighlighter.tokens(in: string)
            // `[^label]` or `[^label]:`
            let closing = kind == .footnoteReference ? 1 : 2
            if let token = tokens.first(where: { $0.kind == kind && $0.range.length > 2 + closing
                && MarkdownHighlighter.normalized(label: text.substring(with: NSRange(location: $0.range.location + 2, length: $0.range.length - 2 - closing))) == label }) {
                return lineIndex.line(at: token.range.location)
            }
        }
        let headings = MarkdownOutline.headings(in: string)
        let ids = HeadingAnchors.ids(for: headings.map(\.text))
        return zip(headings, ids).first { $0.1 == name }.map { $0.0.line - 1 }
    }

    // MARK: Pasted and dropped attachments

    /// Pasteboard contents that become attachments: files first, then picture data.
    static let attachmentPasteboardTypes: [NSPasteboard.PasteboardType] = [.fileURL, .png, .tiff, NSPasteboard.PasteboardType("public.jpeg")]

    /// Files and pictures ahead of the inherited types, so a copied file or picture pastes (and
    /// drops) as an attachment while text still pastes as text.
    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        Self.attachmentPasteboardTypes + super.readablePasteboardTypes
    }

    override func dragOperation(for dragInfo: any NSDraggingInfo, type: NSPasteboard.PasteboardType) -> NSDragOperation {
        Self.attachmentPasteboardTypes.contains(type) && baseURL != nil ? .copy : super.dragOperation(for: dragInfo, type: type)
    }

    /// `paste:` lands here with the preferred type; files and pictures become attachments.
    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard Self.attachmentPasteboardTypes.contains(type), baseURL != nil else {
            return super.readSelection(from: pboard, type: type)
        }
        return importAttachments(from: pboard)
    }

    /// A drop of files or pictures inserts at the drop point; anything else is NSTextView's business.
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let pasteboard = sender.draggingPasteboard
        guard baseURL != nil, pasteboard.availableType(from: Self.attachmentPasteboardTypes) != nil else {
            return super.performDragOperation(sender)
        }
        let point = convert(sender.draggingLocation, from: nil)
        setSelectedRange(NSRange(location: characterIndexForInsertion(at: point), length: 0))
        return importAttachments(from: pasteboard)
    }

    /// Shows an attachment that could not be stored; nil means `presentError`. Tests replace it, since
    /// an error presented without a window is an app-modal alert.
    var presentImportError: ((Error) -> Void)?

    /// Copies the pasteboard's files (or writes its picture) where new attachments go and inserts
    /// the Markdown for them at the selection, undoably. False when it holds neither. An error is
    /// shown and counts as handled: NSTextView would otherwise paste the pasteboard's text, the file's
    /// path, in its place.
    @discardableResult
    func importAttachments(from pasteboard: NSPasteboard) -> Bool {
        guard let baseURL else { return false }
        let importer = AttachmentImporter(search: attachmentSearch, destination: attachmentDestination)
        do {
            let stored: [URL]
            if let files = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [NSURL], !files.isEmpty {
                let urls = files.map { $0 as URL }
                if Self.isLargeImport(urls) {
                    importInBackground(urls, with: importer, for: baseURL)
                    return true
                }
                stored = try urls.map { try importer.store(fileAt: $0, for: baseURL) }
            } else if let picture = Self.pictureData(on: pasteboard) {
                stored = [try importer.store(picture.data, named: AttachmentImporter.pastedImageName(extension: picture.extension), for: baseURL)]
            } else {
                return false
            }
            let markdown = stored.map { AttachmentImporter.markdown(for: $0, relativeTo: baseURL) }.joined(separator: "\n")
            insertText(markdown, replacementRange: selectedRange())
            return true
        } catch {
            if let presentImportError { presentImportError(error) } else { _ = presentError(error) }
            return true
        }
    }

    /// Files at least this large in all, or any folder, are copied and compared off the main thread.
    static let largeImportBytes = 16 << 20

    /// Whether storing `urls` may take long: a folder (a tree to copy) or `largeImportBytes` and more.
    private static func isLargeImport(_ urls: [URL]) -> Bool {
        var total = 0
        for url in urls {
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
            if values?.isDirectory == true { return true }
            total += values?.fileSize ?? 0
        }
        return total >= largeImportBytes
    }

    /// Stores large files off the main thread (PERF-10: comparing and copying 256 MB froze the editor
    /// for 1.5–2.4 s) and inserts their Markdown when done: where the paste or drop was when the text
    /// is unchanged meanwhile, at the selection otherwise.
    private func importInBackground(_ urls: [URL], with importer: AttachmentImporter, for baseURL: URL) {
        let range = selectedRange()
        let before = string
        Task { @MainActor [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                Result { try urls.map { try importer.store(fileAt: $0, for: baseURL) } }
            }.value
            guard let self else { return }
            switch result {
            case .success(let stored):
                let markdown = stored.map { AttachmentImporter.markdown(for: $0, relativeTo: baseURL) }.joined(separator: "\n")
                self.insertText(markdown, replacementRange: self.string == before ? range : self.selectedRange())
            case .failure(let error):
                if let presentImportError = self.presentImportError { presentImportError(error) } else { _ = self.presentError(error) }
            }
        }
    }

    /// PNG or JPEG bytes as they are on the pasteboard; any other picture re-encoded as PNG.
    private static func pictureData(on pasteboard: NSPasteboard) -> (data: Data, extension: String)? {
        if let data = pasteboard.data(forType: .png) { return (data, "png") }
        if let data = pasteboard.data(forType: NSPasteboard.PasteboardType("public.jpeg")) { return (data, "jpg") }
        guard let image = NSImage(pasteboard: pasteboard), let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return nil }
        return (png, "png")
    }

    // MARK: Undo

    /// The editor's own undo manager. Registering edits with the window's (NSDocument's) manager made
    /// the document count changes, autosave its stale copy and complain about the model's own writes.
    private let editorUndoManager = UndoManager()

    override var undoManager: UndoManager? { editorUndoManager }

    @objc func undo(_ sender: Any?) {
        editorUndoManager.undo()
    }

    @objc func redo(_ sender: Any?) {
        editorUndoManager.redo()
    }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        switch item.action {
        case #selector(undo(_:)): editorUndoManager.canUndo
        case #selector(redo(_:)): editorUndoManager.canRedo
        default: super.validateUserInterfaceItem(item)
        }
    }

    // MARK: Auto-pairing

    var autoPairingEnabled = true
    var continuesLists = true
    /// How many whole styling passes (`rehighlight()`) ran, for tests.
    private(set) var passes = 0

    /// Front matter, fenced code and `$$` blocks as of the last highlighting pass: Markdown takes them
    /// literally, so Return there is a line break, not a list or quote continuation that removed a
    /// marker-only YAML or console line or added `+ ` after a diff line (BUG-27).
    private var literalBlocks: [NSRange] = []

    private func isInLiteralBlock(_ location: Int) -> Bool {
        literalBlocks.contains { $0.location <= location && location <= NSMaxRange($0) }
    }
    private var pairing = AutoPairing()
    private var isApplyingPairEdit = false
    private var isMultiRangeChange = false

    /// The storage's own string, without copying it into a Swift String.
    private var currentText: NSString { textStorage?.mutableString ?? NSMutableString() }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        guard autoPairingEnabled, replacementRange.location == NSNotFound, !hasMarkedText(),
              let typed = (string as? String) ?? (string as? NSAttributedString)?.string,
              let edit = pairing.typed(typed, in: currentText, selection: selectedRange()) else {
            super.insertText(string, replacementRange: replacementRange)
            return
        }
        apply(edit)
    }

    override func insertNewline(_ sender: Any?) {
        guard !hasMarkedText(), selectedRange().length == 0 else {
            super.insertNewline(sender)
            return
        }
        if autoPairingEnabled, let edit = pairing.newline(in: currentText, selection: selectedRange()) {
            apply(edit)
        } else if continuesLists, !isInLiteralBlock(selectedRange().location),
                  let edit = ListContinuation.edit(in: currentText, at: selectedRange().location) {
            pairing.textChanged(in: edit.range, replacementLength: (edit.replacement as NSString).length)
            apply(edit)
        } else {
            super.insertNewline(sender)
        }
    }

    override func deleteBackward(_ sender: Any?) {
        if autoPairingEnabled, !hasMarkedText(), let edit = pairing.deleteBackward(in: currentText, selection: selectedRange()) {
            apply(edit)
        } else {
            super.deleteBackward(sender)
        }
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting stillSelectingFlag: Bool) {
        if !isMovingVertically { verticalAnchor = nil }
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelectingFlag)
        if !isApplyingPairEdit, let range = ranges.first?.rangeValue {
            pairing.selectionChanged(to: range)
        }
        updateReveal(stillSelecting: stillSelectingFlag)
    }

    /// Every character change NSTextView makes for the user (typing, paste, delete, drag, undo, find
    /// bar replace) announces its exact range here first; the text storage delegate only sees ranges
    /// widened by attribute fix-ups, which is why it is not used.
    override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
        let allowed = super.shouldChangeText(in: affectedCharRange, replacementString: replacementString)
        if allowed, !isApplyingPairEdit, !isMultiRangeChange, let replacement = replacementString {
            pairing.textChanged(in: affectedCharRange, replacementLength: (replacement as NSString).length)
        }
        if allowed {
            // A change of attributes alone (no replacement) and several ranges at once are no one stretch.
            if !isMultiRangeChange, let replacement = replacementString {
                noteEdit(in: affectedCharRange, replacementLength: (replacement as NSString).length)
            } else {
                typedEdit = (0, 0, 0, false)
            }
        }
        return allowed
    }

    /// A one-range call is the ordinary edit above (NSTextView nests the two); several ranges at
    /// once (Replace All) make every tracked position unreliable, so the pairs are forgotten.
    override func shouldChangeText(inRanges affectedRanges: [NSValue], replacementStrings: [String]?) -> Bool {
        guard affectedRanges.count > 1 else {
            return super.shouldChangeText(inRanges: affectedRanges, replacementStrings: replacementStrings)
        }
        isMultiRangeChange = true
        defer { isMultiRangeChange = false }
        let allowed = super.shouldChangeText(inRanges: affectedRanges, replacementStrings: replacementStrings)
        if allowed {
            pairing.reset()
        }
        return allowed
    }

    /// Runs one decision through the normal, undoable insertion path with our own mapping switched off.
    private func apply(_ edit: AutoPairing.Edit) {
        isApplyingPairEdit = true
        defer { isApplyingPairEdit = false }
        if edit.range.length > 0 || !edit.replacement.isEmpty {
            insertText(edit.replacement, replacementRange: edit.range)
        }
        setSelectedRange(edit.selection)
    }

    // MARK: Formatting commands

    /// Format ▸ …: the command's one edit (`FormattingCommands`), through the path the pairing edits take.
    func perform(_ command: FormattingCommands.Command) {
        guard isEditable, !hasMarkedText(), let edit = FormattingCommands.edit(command, in: currentText, selection: selectedRange()) else { return }
        apply(formatting: edit)
    }

    /// An address pasted over a selection makes the selection a link to it.
    override func paste(_ sender: Any?) {
        if !pasteLink(from: .general) { super.paste(sender) }
    }

    /// Links the selection to the address `pasteboard` holds as text. False, and nothing done, without
    /// a selection or an address, and for files and pictures, which paste as attachments.
    @discardableResult
    func pasteLink(from pasteboard: NSPasteboard) -> Bool {
        guard isEditable, !hasMarkedText(), selectedRange().length > 0, pasteboard.availableType(from: Self.attachmentPasteboardTypes) == nil,
              let address = pasteboard.string(forType: .string),
              let edit = FormattingCommands.linkPaste(address, in: currentText, selection: selectedRange()) else { return false }
        apply(formatting: edit)
        return true
    }

    /// One undo step, apart from what was typed before and what is typed after: the text view takes an
    /// insertion next to the last typed character for more typing, and undid both together.
    private func apply(formatting edit: AutoPairing.Edit) {
        pairing.textChanged(in: edit.range, replacementLength: (edit.replacement as NSString).length)
        breakUndoCoalescing()
        apply(edit)
        breakUndoCoalescing()
        scrollRangeToVisible(selectedRange())
    }

    // MARK: Up and down

    /// Where ↑ and ↓ keep the caret, from the text container's left edge, while one follows another;
    /// any other change of the selection forgets it.
    private var verticalAnchor: CGFloat?
    private var isMovingVertically = false

    override func moveDown(_ sender: Any?) {
        if !moveCaret(down: true) { super.moveDown(sender) }
    }

    override func moveUp(_ sender: Any?) {
        if !moveCaret(down: false) { super.moveUp(sender) }
    }

    /// A line on screen: its glyphs, its rect in the text container, and whether it is the empty line
    /// after the text's last line break, which has no glyphs.
    private struct ScreenLine {
        let glyphs: NSRange
        let rect: NSRect
        var isExtra = false
    }

    /// ↑ and ↓ in the inline presentation: to the line on screen above or below, at the place the
    /// caret keeps. NSTextView's own pick the character from the next line's glyphs, and the hidden
    /// markers a paragraph starts with are laid out at the end of the line before it: ↓ landed on
    /// them, in the paragraph after the one it should reach, whenever that one was empty or shorter
    /// than the caret's place (the empty line before every heading, quote and code block was skipped).
    /// False when this does not apply (the source look, marked text, several selections).
    private func moveCaret(down: Bool) -> Bool {
        guard presentation == .inline, !hasMarkedText(), selectedRanges.count == 1, let layoutManager, let textContainer, let textStorage,
              textStorage.length > 0, textStorage.length <= highlightingLimit else { return false }
        // The blocks drawn as pictures are known for the text as it was last styled.
        if isStyledAside, textStorage.length <= wholePassLimit { rehighlight() }
        let text = textStorage.mutableString
        let selection = selectedRange()
        let caret = down ? NSMaxRange(selection) : selection.location
        let upstream = selection.length == 0 && selectionAffinity == .upstream
        guard let current = screenLine(ofCaretAt: caret, upstream: upstream) else { return false }
        let anchor = verticalAnchor ?? caretPlace(at: caret, in: current)
        var destination: (location: Int, affinity: NSSelectionAffinity)
        if let target = screenLine(next: down, to: current) {
            destination = character(at: anchor, in: target, text: text, layoutManager: layoutManager, textContainer: textContainer)
            if down, let block = collapsedBlock(endingInLineAt: destination.location, text: text) {
                // A block drawn as a picture shows its last line break only: ↓ enters it at its first line.
                destination = (block.location, .downstream)
            }
        } else {
            // Past the first or the last line: to the text's start or end, as NSTextView goes.
            destination = (down ? text.length : 0, .downstream)
        }
        isMovingVertically = true
        verticalAnchor = anchor
        setSelectedRanges([NSValue(range: NSRange(location: destination.location, length: 0))], affinity: destination.affinity, stillSelecting: false)
        isMovingVertically = false
        scrollRangeToVisible(selectedRange())
        return true
    }

    /// The diagram or formula block drawn as a picture whose last line holds `location`: the block's
    /// other lines are hidden, line breaks and all, so they are no lines on screen.
    private func collapsedBlock(endingInLineAt location: Int, text: NSString) -> NSRange? {
        guard let textStorage, location <= text.length, !isStyledAside else { return nil }
        let lineStart = text.lineRange(for: NSRange(location: location, length: 0)).location
        guard lineStart > 0, textStorage.attribute(.hiddenMarker, at: lineStart - 1, effectiveRange: nil) != nil else { return nil }
        return markers.blocks.first { $0.location < lineStart && NSLocationInRange(lineStart, $0) }
    }

    /// The line on screen the caret at `index` is in. A caret at a soft line break belongs to the line
    /// before it when `upstream`. An index whose glyphs are hidden (a selection ending where a rendered
    /// paragraph starts) counts as the first character of its line that shows.
    private func screenLine(ofCaretAt index: Int, upstream: Bool) -> ScreenLine? {
        guard let layoutManager, let textStorage, layoutManager.numberOfGlyphs > 0 else { return nil }
        let text = textStorage.mutableString
        if index >= text.length {
            if layoutManager.extraLineFragmentTextContainer != nil {
                return ScreenLine(glyphs: NSRange(location: layoutManager.numberOfGlyphs, length: 0), rect: layoutManager.extraLineFragmentRect, isExtra: true)
            }
            return screenLine(holdingGlyph: layoutManager.numberOfGlyphs - 1)
        }
        var visible = index
        var contentsEnd = 0
        text.getLineStart(nil, end: nil, contentsEnd: &contentsEnd, for: NSRange(location: index, length: 0))
        while visible < contentsEnd, textStorage.attribute(.hiddenMarker, at: visible, effectiveRange: nil) != nil { visible += 1 }
        let glyph = layoutManager.glyphIndexForCharacter(at: visible)
        guard let line = screenLine(holdingGlyph: glyph) else { return nil }
        if upstream, glyph == line.glyphs.location, glyph > 0, index > 0, !Self.isLineBreak(text.character(at: index - 1)) {
            return screenLine(holdingGlyph: glyph - 1)
        }
        return line
    }

    private func screenLine(holdingGlyph glyph: Int) -> ScreenLine? {
        guard let layoutManager, glyph >= 0, glyph < layoutManager.numberOfGlyphs else { return nil }
        var glyphs = NSRange()
        let rect = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &glyphs)
        return glyphs.length > 0 ? ScreenLine(glyphs: glyphs, rect: rect) : nil
    }

    /// The line on screen after (or before) `line`; nil past the last (or the first).
    private func screenLine(next down: Bool, to line: ScreenLine) -> ScreenLine? {
        guard let layoutManager else { return nil }
        if down {
            guard !line.isExtra else { return nil }
            if NSMaxRange(line.glyphs) < layoutManager.numberOfGlyphs { return screenLine(holdingGlyph: NSMaxRange(line.glyphs)) }
            guard layoutManager.extraLineFragmentTextContainer != nil else { return nil }
            return ScreenLine(glyphs: NSRange(location: layoutManager.numberOfGlyphs, length: 0), rect: layoutManager.extraLineFragmentRect, isExtra: true)
        }
        return screenLine(holdingGlyph: (line.isExtra ? layoutManager.numberOfGlyphs : line.glyphs.location) - 1)
    }

    /// How far from the text container's left edge the caret at `index` stands in `line`.
    private func caretPlace(at index: Int, in line: ScreenLine) -> CGFloat {
        guard let layoutManager, let textContainer, let textStorage else { return 0 }
        if line.isExtra { return layoutManager.extraLineFragmentUsedRect.minX }
        let glyph = index < textStorage.length ? layoutManager.glyphIndexForCharacter(at: index) : layoutManager.numberOfGlyphs
        // After the line's last glyph: the text's end, or a soft line break the caret stays before.
        guard glyph < NSMaxRange(line.glyphs) else {
            return layoutManager.lineFragmentUsedRect(forGlyphAt: NSMaxRange(line.glyphs) - 1, effectiveRange: nil).maxX - textContainer.lineFragmentPadding
        }
        // Hidden glyphs before the line's first one that shows stand where it does.
        return line.rect.minX + layoutManager.location(forGlyphAt: max(glyph, line.glyphs.location)).x
    }

    /// The caret position in `line` nearest `place`: within the line of text `line` shows, so never on
    /// the hidden markers of the next paragraph that are laid out at its end. At the left edge of a
    /// paragraph's first line it is the paragraph's start, before the markers hidden there.
    private func character(at place: CGFloat, in line: ScreenLine, text: NSString, layoutManager: NSLayoutManager,
                           textContainer: NSTextContainer) -> (location: Int, affinity: NSSelectionAffinity) {
        guard !line.isExtra else { return (text.length, .downstream) }
        let first = layoutManager.characterIndexForGlyph(at: line.glyphs.location)
        var lineStart = 0, contentsEnd = 0
        text.getLineStart(&lineStart, end: nil, contentsEnd: &contentsEnd, for: NSRange(location: first, length: 0))
        // Where the line on screen ends: at the line break, or before it where the text wraps.
        let shown = NSMaxRange(layoutManager.characterRange(forGlyphRange: line.glyphs, actualGlyphRange: nil))
        // A line on screen holds several lines of the text where the page joins them (their breaks are
        // blanks): it ends with the last of them.
        while contentsEnd < shown, contentsEnd < text.length, textStorage?.attribute(.spacer, at: contentsEnd, effectiveRange: nil) != nil {
            var lineEnd = 0
            text.getLineStart(nil, end: &lineEnd, contentsEnd: nil, for: NSRange(location: contentsEnd, length: 0))
            guard lineEnd > contentsEnd, lineEnd < text.length else { break }
            text.getLineStart(nil, end: nil, contentsEnd: &contentsEnd, for: NSRange(location: lineEnd, length: 0))
        }
        let wraps = shown < contentsEnd
        let end = wraps ? shown : contentsEnd
        var fraction: CGFloat = 0
        var index = layoutManager.characterIndex(for: NSPoint(x: place, y: line.rect.midY), in: textContainer, fractionOfDistanceBetweenInsertionPoints: &fraction)
        if fraction > 0.5, index < text.length { index = NSMaxRange(text.rangeOfComposedCharacterSequence(at: index)) }
        if index <= first {
            // Left of the first character that shows: the paragraph's start when only hidden markers come before it.
            let startsParagraph = (lineStart..<first).allSatisfy { textStorage?.attribute(.hiddenMarker, at: $0, effectiveRange: nil) != nil }
            return (startsParagraph ? lineStart : first, .downstream)
        }
        guard index < end else { return (end, wraps ? .upstream : .downstream) }
        return (index, .downstream)
    }

    private static func isLineBreak(_ character: unichar) -> Bool {
        [0x0A, 0x0D, 0x2028, 0x2029, 0x0085].contains(character)
    }

    // MARK: Scrolling to the caret

    /// Room kept between the line scrolled into view and the edge of the visible part.
    static let scrollMargin: CGFloat = 8

    /// Scrolls the least that shows the lines of `range`, when they are less than half a screen away:
    /// the caret went a line up or down, or text was typed at the edge. NSTextView centers whatever
    /// was out of sight, so every arrow key at the edge of the visible part moved the text half a
    /// screen. What is further away (a search result, the other end of the document) is centered as
    /// before, with text around it.
    override func scrollRangeToVisible(_ range: NSRange) {
        guard let lines = rect(ofLinesIn: range) else {
            super.scrollRangeToVisible(range)
            return
        }
        let visible = visibleRect
        let wanted = lines.insetBy(dx: 0, dy: -Self.scrollMargin)
        let above = visible.minY - wanted.minY
        let below = wanted.maxY - visible.maxY
        guard above > 0 || below > 0 else { return }
        guard wanted.height <= visible.height, max(above, below) <= visible.height / 2 else {
            super.scrollRangeToVisible(range)
            return
        }
        scrollToVisible(NSRect(x: visible.minX, y: wanted.minY, width: visible.width, height: wanted.height))
    }

    /// The lines on screen that hold `range` (the caret's line for an empty one), in the view's coordinates.
    private func rect(ofLinesIn range: NSRange) -> NSRect? {
        guard let layoutManager, let textContainer, let textStorage, textStorage.length > 0, NSMaxRange(range) <= textStorage.length else { return nil }
        let origin = textContainerOrigin
        if range.length == 0 {
            guard let line = screenLine(ofCaretAt: range.location, upstream: selectionAffinity == .upstream) else { return nil }
            return line.rect.offsetBy(dx: origin.x, dy: origin.y)
        }
        let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        guard glyphs.length > 0 else { return nil }
        return layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer).offsetBy(dx: origin.x, dy: origin.y)
    }

    // MARK: Scroll math

    /// 0-based logical line at the top of the visible area plus the fraction scrolled into it.
    func visibleTopLine() -> Double {
        guard let layoutManager, let textContainer, let clipView = enclosingScrollView?.contentView else { return 0 }
        let y = clipView.bounds.origin.y - textContainerInset.height
        guard y > 0, layoutManager.numberOfGlyphs > 0 else { return 0 }
        let glyphIndex = layoutManager.glyphIndex(for: NSPoint(x: 0, y: y), in: textContainer)
        var glyphs = NSRange()
        let used = layoutManager.lineFragmentUsedRect(forGlyphAt: glyphIndex, effectiveRange: &glyphs)
        // In the room under a line (Live Preview keeps the page's margins there, and its blank lines
        // have no height): the next line that has some is the one at the top.
        if y >= used.maxY, used.height > 0 || NSMaxRange(glyphs) < layoutManager.numberOfGlyphs {
            var next = NSMaxRange(glyphs)
            while next < layoutManager.numberOfGlyphs {
                var following = NSRange()
                let rect = layoutManager.lineFragmentUsedRect(forGlyphAt: next, effectiveRange: &following)
                if rect.height > 0 || following.length == 0 { break }
                next = NSMaxRange(following)
            }
            if next < layoutManager.numberOfGlyphs {
                let shown = Self.firstShownCharacter(from: layoutManager.characterIndexForGlyph(at: next), in: textStorage)
                return Double(lineIndex.line(at: shown))
            }
        }
        let characterIndex = layoutManager.characterIndexForGlyph(at: glyphIndex)
        let line = lineIndex.line(at: characterIndex)
        let rect = boundingRect(ofLine: line)
        let fraction = rect.height > 0 ? min(max((y - rect.minY) / rect.height, 0), 1) : 0
        return Double(line) + fraction
    }

    /// `index`, or the first character after it that shows when hidden markers stand there: a line on
    /// screen starts with the next paragraph's hidden markers only when nothing else is left of it.
    private static func firstShownCharacter(from index: Int, in storage: NSTextStorage?) -> Int {
        guard let storage else { return index }
        var shown = index
        var hidden = NSRange()
        // By stretches: a table under its picture is tens of thousands of hidden characters.
        while shown < storage.length - 1, storage.attribute(.hiddenMarker, at: shown, effectiveRange: &hidden) != nil {
            shown = min(max(shown + 1, NSMaxRange(hidden)), storage.length - 1)
        }
        return shown
    }

    /// A line asked for while the view had no size to scroll in (its window is still opening, with
    /// `uncial --line`): `completeLayout()` goes there once the text is laid out at its size.
    private var lineToScrollTo: Double?

    /// Scrolls so the fractional 0-based `line` sits at the top edge.
    func scroll(toLine line: Double) {
        guard let scrollView = enclosingScrollView else { return }
        let clipView = scrollView.contentView
        guard clipView.bounds.height > 0 else {
            lineToScrollTo = line
            return
        }
        lineToScrollTo = nil
        let whole = min(max(Int(line.rounded(.down)), 0), lineIndex.count - 1)
        let rect = boundingRect(ofLine: whole)
        let fraction = min(max(line - Double(whole), 0), 1)
        // The text's start is its top, with the room above the first line: the preview at its top
        // would otherwise leave the editor that room short.
        var y = line <= 0 ? 0 : rect.minY + fraction * rect.height + textContainerInset.height
        let maxY = max(0, frame.height - clipView.bounds.height)
        y = min(max(y, 0), maxY)
        isProgrammaticScroll = true
        clipView.scroll(to: NSPoint(x: clipView.bounds.origin.x, y: y))
        scrollView.reflectScrolledClipView(clipView)
        isProgrammaticScroll = false
    }

    private func boundingRect(ofLine line: Int) -> NSRect {
        guard let layoutManager, let textContainer, layoutManager.numberOfGlyphs > 0 else { return .zero }
        let characters = lineIndex.range(ofLine: line)
        if characters.length == 0 {
            if characters.location >= (string as NSString).length {
                return layoutManager.extraLineFragmentRect
            }
            let glyph = layoutManager.glyphIndexForCharacter(at: characters.location)
            return layoutManager.lineFragmentRect(forGlyphAt: min(glyph, layoutManager.numberOfGlyphs - 1), effectiveRange: nil)
        }
        // The markers a line starts with are laid out at the end of the line before, which is not this
        // line's place: a heading was found a line too high.
        var first = characters.location
        while first < NSMaxRange(characters) - 1, textStorage?.attribute(.hiddenMarker, at: first, effectiveRange: nil) != nil { first += 1 }
        let glyphs = layoutManager.glyphRange(forCharacterRange: NSRange(location: first, length: NSMaxRange(characters) - first), actualCharacterRange: nil)
        return layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
    }
}

extension ThemedTextView: NSLayoutManagerDelegate {
    /// Hides markers (zero-width `.null` glyphs) and makes a control glyph of every character that
    /// stands for something of a width of its own: a picture's anchor, a blank (`.spacer`), as the
    /// text's look says (`.hiddenMarker`, `.mathPicture`, `.spacer`; see `markGlyphs`). Works only from
    /// the arrays it is handed and from the text's attributes: any glyph-tree query here throws
    /// "reentrant glyph generation problem" (probed 2026-09-15).
    func layoutManager(_ layoutManager: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>, properties: UnsafePointer<NSLayoutManager.GlyphProperty>, characterIndexes: UnsafePointer<Int>, font: NSFont, forGlyphRange glyphRange: NSRange) -> Int {
        guard presentation == .inline, glyphRange.length > 0, let textStorage else { return 0 }
        let count = glyphRange.length
        let first = characterIndexes[0]
        let span = NSRange(location: first, length: characterIndexes[count - 1] - first + 1)
        guard NSMaxRange(span) <= textStorage.length else { return 0 }
        let hidden = Self.stretches(of: .hiddenMarker, in: span, of: textStorage)
        let pictures = Self.stretches(of: .mathPicture, in: span, of: textStorage)
        let blanks = Self.stretches(of: .spacer, in: span, of: textStorage)
        guard !hidden.isEmpty || !pictures.isEmpty || !blanks.isEmpty else { return 0 }
        let breaks = Self.stretches(of: .hiddenBreak, in: span, of: textStorage)
        var newProperties = Array(UnsafeBufferPointer(start: properties, count: count))
        // The stretches are in order and apart: found by halving, for every glyph of a text.
        func holds(_ stretches: [NSRange], _ character: Int) -> Bool {
            var low = 0
            var high = stretches.count - 1
            while low <= high {
                let middle = (low + high) / 2
                if character < stretches[middle].location {
                    high = middle - 1
                } else if character >= NSMaxRange(stretches[middle]) {
                    low = middle + 1
                } else {
                    return true
                }
            }
            return false
        }
        for index in 0..<count {
            let character = characterIndexes[index]
            // A blank and a picture's anchor show wherever they stand: on a marker (a backtick is a
            // code box's padding), in a block that is hidden whole under its picture (a diagram's
            // closing fence). What the page does not show at all carries neither (`InlineStyle`).
            if holds(blanks, character) || holds(pictures, character) {
                newProperties[index] = .controlCharacter
            } else if holds(hidden, character), !holds(breaks, character) {
                // A line break kept in a long hidden stretch stays the line break it is.
                newProperties[index] = .null
            }
        }
        layoutManager.setGlyphs(glyphs, properties: newProperties, characterIndexes: characterIndexes, font: font, forGlyphRange: glyphRange)
        return count
    }

    /// Whether a line on screen is one of a long hidden stretch's own: hidden all through, with a line
    /// break that was kept (`.hiddenBreak`). It has no height, whatever its block's lines have.
    static func isHiddenLine(_ characters: NSRange, of storage: NSTextStorage) -> Bool {
        var hidden = NSRange()
        guard characters.length > 0, storage.attribute(.hiddenMarker, at: characters.location, effectiveRange: nil) != nil,
              storage.attribute(.hiddenMarker, at: characters.location, longestEffectiveRange: &hidden, in: characters) != nil,
              NSMaxRange(hidden) >= NSMaxRange(characters) else { return false }
        var index = characters.location
        while index < NSMaxRange(characters) {
            var run = NSRange()
            if storage.attribute(.hiddenBreak, at: index, longestEffectiveRange: &run, in: characters) != nil { return true }
            index = max(NSMaxRange(run), index + 1)
        }
        return false
    }

    /// The stretches of `range` that carry `key`, in order.
    private static func stretches(of key: NSAttributedString.Key, in range: NSRange, of storage: NSTextStorage) -> [NSRange] {
        var found: [NSRange] = []
        var index = range.location
        while index < NSMaxRange(range) {
            var run = NSRange()
            if storage.attribute(key, at: index, longestEffectiveRange: &run, in: range) != nil {
                found.append(run)
            }
            index = max(NSMaxRange(run), index + 1)
        }
        return found
    }

    /// A picture's anchor and a blank are control glyphs laid out as whitespace of their width…
    func layoutManager(_ layoutManager: NSLayoutManager, shouldUse action: NSLayoutManager.ControlCharacterAction, forControlCharacterAt charIndex: Int) -> NSLayoutManager.ControlCharacterAction {
        boxWidth(at: charIndex) != nil ? .whitespace : action
    }

    func layoutManager(_ layoutManager: NSLayoutManager, boundingBoxForControlGlyphAt glyphIndex: Int, for textContainer: NSTextContainer, proposedLineFragment proposedRect: NSRect, glyphPosition: NSPoint, characterIndex charIndex: Int) -> NSRect {
        NSRect(origin: glyphPosition, size: NSSize(width: boxWidth(at: charIndex) ?? 0, height: proposedRect.height))
    }

    /// The width the character at `index` is laid out with when it stands for a picture or a blank.
    private func boxWidth(at index: Int) -> CGFloat? {
        guard let textStorage, index < textStorage.length else { return nil }
        if let blank = textStorage.attribute(.spacer, at: index, effectiveRange: nil) as? NSNumber { return CGFloat(blank.doubleValue) }
        return (textStorage.attribute(.mathPicture, at: index, effectiveRange: nil) as? MathPicture)?.advance
    }

    /// …and a line is laid out as CSS lays its line box out, from what its characters carry: the
    /// block's line height with the font centered in it (`.pageLine`, read at the line's first
    /// character; the markers of the next paragraph, hidden at this line's end, do not count), grown
    /// where a picture stands higher above the baseline or lower under it; above it the room its block
    /// keeps there (`.spaceAbove`), under it the block's own room, the page's margin to the next block
    /// (`.blockGap`) and a revealed paragraph's picture (`.inlineImage`). The used rect is the line box.
    /// Paragraph spacing would not do: TextKit 1 applies none before the text's first paragraph and none
    /// after a line whose fragment also holds the next paragraph's hidden markers (probed 2026-09-26),
    /// which is where pictures under a paragraph used to land on its text.
    func layoutManager(_ layoutManager: NSLayoutManager, shouldSetLineFragmentRect lineFragmentRect: UnsafeMutablePointer<NSRect>, lineFragmentUsedRect: UnsafeMutablePointer<NSRect>, baselineOffset: UnsafeMutablePointer<CGFloat>, in textContainer: NSTextContainer, forGlyphRange glyphRange: NSRange) -> Bool {
        guard presentation == .inline, let textStorage else { return false }
        let characters = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        guard characters.length > 0, NSMaxRange(characters) <= textStorage.length else { return false }
        if Self.isHiddenLine(characters, of: textStorage) {
            lineFragmentRect.pointee.size.height = 0
            lineFragmentUsedRect.pointee.origin.y = lineFragmentRect.pointee.origin.y
            lineFragmentUsedRect.pointee.size.height = 0
            baselineOffset.pointee = 0
            return true
        }
        guard let line = textStorage.attribute(.pageLine, at: characters.location, effectiveRange: nil) as? PageLine else { return false }
        var above = line.baseline
        var below = line.height - line.baseline
        for anchor in Self.stretches(of: .mathPicture, in: characters, of: textStorage) {
            // A picture of text (an emoji, a footnote's number) is a glyph as far as the line goes.
            guard let picture = textStorage.attribute(.mathPicture, at: anchor.location, effectiveRange: nil) as? MathPicture, !picture.isText else { continue }
            // As the page's line holds an `<img>` or a formula: what it shows, standing on the baseline.
            above = max(above, picture.above)
            below = max(below, picture.below)
        }
        // Raised and lowered text has a line box of its own, which the line holds.
        for stretch in Self.stretches(of: .lineReach, in: characters, of: textStorage) {
            guard let reach = textStorage.attribute(.lineReach, at: stretch.location, effectiveRange: nil) as? LineReach else { continue }
            above = max(above, reach.above)
            below = max(below, reach.below)
        }
        var top: CGFloat = 0
        if let stretch = Self.stretches(of: .spaceAbove, in: characters, of: textStorage).first,
           let space = textStorage.attribute(.spaceAbove, at: stretch.location, effectiveRange: nil) as? NSNumber {
            top = CGFloat(space.doubleValue)
        }
        var under: CGFloat = 0
        if let stretch = Self.stretches(of: .blockGap, in: characters, of: textStorage).first,
           let gap = textStorage.attribute(.blockGap, at: stretch.location, effectiveRange: nil) as? BlockGap {
            under += gap.height
        }
        if let stretch = Self.stretches(of: .inlineImage, in: characters, of: textStorage).first,
           let image = textStorage.attribute(.inlineImage, at: stretch.location, effectiveRange: nil) as? InlineImage {
            under += image.size.height + InlineStyle.imageGap
        }
        lineFragmentRect.pointee.size.height = top + above + below + under
        lineFragmentUsedRect.pointee.origin.y = lineFragmentRect.pointee.origin.y + top
        lineFragmentUsedRect.pointee.size.height = above + below
        baselineOffset.pointee = top + above
        return true
    }
}
