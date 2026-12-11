import SwiftUI

/// Window footer: the editing mode on the left, the document's line, word and character counts on the
/// right. While the pointer is over a link, where the link leads stands in the mode's place.
struct StatusBarView: View {
    let mode: EditorMode
    let statistics: DocumentStatistics
    /// The link under the pointer, if any.
    var hover: LinkHover?

    var body: some View {
        HStack(spacing: 16) {
            if let target = hover?.target {
                // The start of a destination is its host: that end stays when it is cut.
                Label(target, systemImage: "link")
                    .truncationMode(.tail)
                    .accessibilityLabel("Link to \(target)")
            } else {
                Label(mode.title, systemImage: mode.systemImage)
            }
            Spacer(minLength: 0)
            Group {
                Text(DocumentStatistics.phrase(statistics.lines, "line"))
                Text(DocumentStatistics.phrase(statistics.words, "word"))
                Text(DocumentStatistics.phrase(statistics.characters, "character"))
            }
            .fixedSize()
        }
        .font(.caption)
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}
