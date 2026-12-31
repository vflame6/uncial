import AppKit
import SwiftUI

/// `PaneSplitView` for SwiftUI content. A hidden pane renders nothing, so the editor and the preview
/// come and go with the mode exactly as they did as `HSplitView` children.
///
/// With `keepsLeading` the leading pane's content, once it has shown, stays while the pane is
/// hidden: out of the window, as it was. The editor is the leading pane, and coming back from Read
/// Only it was built anew every time: its text read, styled and laid out again, 80 ms for a report
/// of 85,000 characters and a moment of plain text for a long one.
struct SplitPanes<Leading: View, Trailing: View>: NSViewRepresentable {
    var showsLeading: Bool
    var showsTrailing: Bool
    var ratio: Double
    var keepsLeading = false
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var trailing: () -> Trailing

    func makeCoordinator() -> Coordinator {
        let coordinator = Coordinator(
            leading: NSHostingView(rootView: Pane(isShown: showsLeading, content: leading())),
            trailing: NSHostingView(rootView: Pane(isShown: showsTrailing, content: trailing()))
        )
        coordinator.leadingHasShown = showsLeading
        return coordinator
    }

    func makeNSView(context: Context) -> PaneSplitView {
        PaneSplitView(leading: context.coordinator.leading, trailing: context.coordinator.trailing)
    }

    func updateNSView(_ view: PaneSplitView, context: Context) {
        let coordinator = context.coordinator
        if showsLeading { coordinator.leadingHasShown = true }
        coordinator.leading.rootView = Pane(isShown: showsLeading || (keepsLeading && coordinator.leadingHasShown), content: leading())
        coordinator.trailing.rootView = Pane(isShown: showsTrailing, content: trailing())
        view.show(leading: showsLeading, trailing: showsTrailing, ratio: ratio)
    }

    final class Coordinator {
        let leading: NSHostingView<Pane<Leading>>
        let trailing: NSHostingView<Pane<Trailing>>
        /// Whether the leading pane has shown its content: from then on it may be kept.
        var leadingHasShown = false

        init(leading: NSHostingView<Pane<Leading>>, trailing: NSHostingView<Pane<Trailing>>) {
            self.leading = leading
            self.trailing = trailing
            // The split view owns the sizes; no SwiftUI size constraints on the panes.
            leading.sizingOptions = []
            trailing.sizingOptions = []
        }
    }

    struct Pane<Content: View>: View {
        let isShown: Bool
        let content: Content

        var body: some View {
            if isShown {
                content
            }
        }
    }
}
