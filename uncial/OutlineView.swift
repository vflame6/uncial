import AppKit
import SwiftUI
import UncialCore

/// Which heading the outline marks.
nonisolated enum OutlineSelection {
    /// The index of the heading the reader is in when `topLine` (1-based, with a fraction) is at the top
    /// of the pane: the last heading that starts above that line or less than a line below it, so the
    /// blank line before a heading does not hold the mark back; nil above the first heading. Less than a
    /// line, not a line: of two headings on consecutive lines the one at the top is marked, the one
    /// just clicked.
    static func current(in headings: [MarkdownOutline.Heading], topLine: Double) -> Int? {
        headings.lastIndex { Double($0.line) < topLine + 1 }
    }
}

/// The document's headings in a column at the window's leading edge (View ▸ Show Outline), in every
/// mode. A click sends the panes to the heading; the heading the reader is in is marked, from the line
/// the panes report as they scroll (`ScrollSyncController.topLine`). A plain column, not the sidebar of
/// a split view: see `PaneLimits` for what a split view's answer to `toggleSidebar:` has cost.
struct OutlineView: View {
    static let width: CGFloat = 220
    /// Room around the rows, and the height of one.
    static let padding: CGFloat = 8
    static let rowHeight: CGFloat = 24
    /// How far a heading is set in per level below the shallowest one in the document.
    static let indent: CGFloat = 12

    let headings: [MarkdownOutline.Heading]
    /// Knows the line at the top of the panes. Read here and not in the document view, so that a
    /// scroll updates this column and nothing else.
    let sync: ScrollSyncController
    let reveal: (MarkdownOutline.Heading) -> Void

    var body: some View {
        let current = OutlineSelection.current(in: headings, topLine: sync.topLine)
        let shallowest = headings.map(\.level).min() ?? 1
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(headings.indices, id: \.self) { index in
                        OutlineRow(heading: headings[index], depth: headings[index].level - shallowest, isCurrent: index == current) {
                            reveal(headings[index])
                        }
                        .equatable()
                        .id(index)
                    }
                }
                .padding(Self.padding)
            }
            .onChange(of: current) { _, marked in
                // The mark stays in sight: the least scrolling that shows its row.
                if let marked { proxy.scrollTo(marked) }
            }
        }
        .overlay(alignment: .top) {
            if headings.isEmpty {
                Text("No Headings")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.top, 20)
            }
        }
        .frame(width: Self.width)
        .frame(maxHeight: .infinity)
        .background(SidebarBackground())
    }
}

/// One heading: a line of text, set in by its depth, marked while the reader is in it.
private struct OutlineRow: View, Equatable {
    let heading: MarkdownOutline.Heading
    let depth: Int
    let isCurrent: Bool
    let action: () -> Void

    /// What a row shows, its action aside: every scroll of a pane evaluates the column again, and only
    /// the rows whose mark changed are drawn again.
    nonisolated static func == (lhs: OutlineRow, rhs: OutlineRow) -> Bool {
        lhs.heading == rhs.heading && lhs.depth == rhs.depth && lhs.isCurrent == rhs.isCurrent
    }

    var body: some View {
        Button(action: action) {
            Text(heading.text)
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.tail)
                .foregroundStyle(isCurrent ? .primary : .secondary)
                .padding(.leading, CGFloat(depth) * OutlineView.indent)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: OutlineView.rowHeight, maxHeight: OutlineView.rowHeight, alignment: .leading)
                .background(isCurrent ? Color.accentColor.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(heading.text)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

/// The system's sidebar material behind the outline.
private struct SidebarBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
