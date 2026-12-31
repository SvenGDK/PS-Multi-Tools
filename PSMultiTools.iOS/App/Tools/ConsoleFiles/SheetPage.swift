import SwiftUI

/// A window that slides up from below, with a title and a button that closes it.
struct SheetPage<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView { VStack(alignment: .leading, spacing: 14) { content }.padding(EdgeInsets(top: 8, leading: Metrics.edge, bottom: 24, trailing: Metrics.edge)) }
                .scrollDismissesKeyboard(.interactively)
                .background(palette.solid)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(t("Close")) { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
