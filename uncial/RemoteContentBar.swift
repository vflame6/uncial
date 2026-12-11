import SwiftUI

/// What a document window says above its panes when its page was kept off the web: remote content
/// is off by default, so a file from anywhere can be opened without telling a server about it, and a
/// reader who wants this document's images gets them with one click, for this window alone. Settings ▸
/// General ▸ Privacy has the switch for every document and the folders that load without asking.
struct RemoteContentBar: View {
    /// How many references to the web were not loaded (`DocumentViewModel.blockedRemoteReferences`).
    let count: Int
    let load: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "eye.slash")
                .foregroundStyle(.secondary)
            Text("Remote content blocked")
            Text(Self.detail(count))
                .foregroundStyle(.secondary)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            Button("Load for This Document", action: load)
                .controlSize(.small)
                .layoutPriority(1)
        }
        .font(.callout)
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
        .help("Images and other files this document names on the web were not loaded, so opening it told no server. Settings ▸ General ▸ Privacy changes this for every document or for the folders you trust.")
    }

    /// What was held back, in a few words.
    static func detail(_ count: Int) -> String {
        count == 1 ? String(localized: "1 reference to the web was not loaded.") : String(localized: "\(count) references to the web were not loaded.")
    }
}
