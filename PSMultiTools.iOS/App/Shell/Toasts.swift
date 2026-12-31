import SwiftUI

/// Short messages at the bottom of the screen, one at a time.
@MainActor @Observable
final class Toasts {
    struct Message: Identifiable, Equatable {
        let id = UUID()
        let text: String
        let action: String?
        let onAction: @MainActor () -> Void

        static func == (a: Message, b: Message) -> Bool { a.id == b.id }
    }

    private(set) var current: Message?

    func show(_ text: String, _ action: String?, _ onAction: @escaping @MainActor () -> Void) {
        let message = Message(text: text, action: action, onAction: onAction)
        current = message
        UIAccessibility.post(notification: .announcement, argument: text)
        Task {
            try? await Task.sleep(for: .seconds(action == nil ? 4 : 8))
            if current == message { current = nil }
        }
    }

    func close() { current = nil }
}

struct ToastView: View {
    var body: some View {
        let toasts = AppHost.shared.toasts
        ZStack {
            if let message = toasts.current {
                HStack(spacing: 12) {
                    Text(message.text).font(.subheadline).foregroundStyle(palette.fg).lineLimit(4)
                    if let action = message.action {
                        Button(action) {
                            toasts.close()
                            message.onAction()
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.accentText)
                        .buttonStyle(.plain)
                        .frame(minHeight: 32)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(palette.bgPopup, in: .rect(cornerRadius: 16))
                .overlay { RoundedRectangle(cornerRadius: 16).stroke(palette.lineStrong) }
                .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
                .padding(.horizontal, 16)
                .padding(.bottom, 64)
                .frame(maxWidth: 560)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .onTapGesture { toasts.close() }
                .accessibilityIdentifier("toast")
            }
        }
        .animation(.snappy, value: toasts.current)
    }
}
