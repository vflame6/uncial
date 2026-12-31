import AppKit
import SwiftUI
import Testing
@testable import Uncial

/// `SplitPanes`: the panes' content comes and goes with them, but for a leading pane that is kept.
@MainActor
@Suite struct SplitPanesTests {
    /// What the leading pane's content made of itself.
    @Observable
    final class Probe {
        var showsLeading = true
        @ObservationIgnored var made = 0
        @ObservationIgnored var dismantled = 0
        @ObservationIgnored weak var view: NSView?
    }

    /// A view of AppKit's that counts how often it is made and taken down.
    private struct Counted: NSViewRepresentable {
        let probe: Probe

        func makeNSView(context: Context) -> NSView {
            probe.made += 1
            let view = NSView()
            probe.view = view
            return view
        }

        func makeCoordinator() -> Probe { probe }

        func updateNSView(_ view: NSView, context: Context) {}

        static func dismantleNSView(_ view: NSView, coordinator: Probe) {
            coordinator.dismantled += 1
        }
    }

    private struct Panes: View {
        let probe: Probe
        let keeps: Bool

        var body: some View {
            SplitPanes(showsLeading: probe.showsLeading, showsTrailing: true, ratio: 0.5, keepsLeading: keeps) {
                Counted(probe: probe)
            } trailing: {
                Color.clear
            }
        }
    }

    private func window(_ probe: Probe, keeps: Bool) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 400), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Panes(probe: probe, keeps: keeps))
        window.layoutIfNeeded()
        // In the windows' list, as a document's is: SwiftUI then keeps its views up to date.
        window.orderFront(nil)
        return window
    }

    /// The editor's pane keeps its view while Read Only hides it, and shows that very view again:
    /// built anew at every return, the editor read, styled and laid out its text each time. A pane
    /// that is not kept lets its content go, as the preview's does with its web process.
    @Test(arguments: [true, false])
    func aLeadingPaneThatIsKeptShowsTheSameViewAgain(keeps: Bool) async {
        let probe = Probe()
        let window = window(probe, keeps: keeps)
        defer { window.close() }
        await eventually { probe.made == 1 && probe.view?.window != nil }
        #expect(probe.made == 1)
        let first = probe.view
        probe.showsLeading = false
        await eventually { first?.window == nil }
        #expect(first?.window == nil, "the hidden pane is still in the window")
        // Out of the window SwiftUI brings a pane up to date when it gets to it, or not at all: here it does.
        var pane = first
        while let above = pane?.superview { pane = above }
        pane?.layoutSubtreeIfNeeded()
        pane?.displayIfNeeded()
        await eventually(within: 1) { probe.dismantled == 1 }
        #expect(probe.dismantled == (keeps ? 0 : 1))
        probe.showsLeading = true
        await eventually { probe.view?.window != nil && probe.made == (keeps ? 1 : 2) }
        #expect(probe.view?.window != nil)
        #expect(probe.made == (keeps ? 1 : 2))
        #expect((probe.view === first) == keeps)
    }
}
