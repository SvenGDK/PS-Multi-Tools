import QuickLook
import SwiftUI

private struct IsInFrontKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    /// False on a page that the user does not see. The same tool can be open in two entries of the main menu, and both of its pages know about its windows. When the hidden page opens one of them, iOS 17 shows
    /// no window any more. So only the page in front opens windows.
    var isInFront: Bool {
        get { self[IsInFrontKey.self] }
        set { self[IsInFrontKey.self] = newValue }
    }
}

/// These functions take the place of `sheet`, `fullScreenCover` and `quickLookPreview`.
extension View {
    /// A window that iOS slides over the page.
    func window(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> some View) -> some View {
        modifier(SwitchedWindow(isPresented: isPresented, onDismiss: onDismiss, window: content))
    }

    /// A window that iOS slides over the page, for example with the details of a row in a list.
    ///
    /// iOS tells the end of a window only after its animation, also when the app itself has closed it. If the user has opened the next row by then, the functions of iOS close this one, too.
    /// Here it stays.
    /// - Parameters:
    ///   - item: What the window shows, nil without a window.
    ///   - onDismiss: Runs when the window is gone.
    func window<Item: Identifiable>(_ item: Binding<Item?>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping (Item) -> some View) -> some View {
        modifier(SlidingWindow(item: item, onDismiss: onDismiss, window: content))
    }

    /// A page above everything else, until it closes itself.
    func cover(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> some View) -> some View { modifier(SwitchedCover(isPresented: isPresented, page: content)) }

    /// A page above everything else, until it closes itself.
    /// - Parameter item: What the page shows, nil without a page.
    func cover<Item: Identifiable>(_ item: Binding<Item?>, @ViewBuilder content: @escaping (Item) -> some View) -> some View { modifier(ItemCover(item: item, page: content)) }

    /// Shows a file with the preview of iOS.
    func preview(_ file: Binding<URL?>) -> some View { modifier(FilePreview(file: file)) }
}

private struct SwitchedWindow<Window: View>: ViewModifier {
    @Binding var isPresented: Bool
    let onDismiss: (() -> Void)?
    let window: () -> Window
    @Environment(\.isInFront) private var isInFront

    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding { isInFront && isPresented } set: { if isInFront { isPresented = $0 } }, onDismiss: onDismiss, content: window)
    }
}

private struct SlidingWindow<Item: Identifiable, Window: View>: ViewModifier {
    @Binding var item: Item?
    let onDismiss: (() -> Void)?
    let window: (Item) -> Window
    @Environment(\.isInFront) private var isInFront
    /// What the window on the screen shows, nil as soon as the app has closed it.
    @State private var shown: Item.ID?

    func body(content: Content) -> some View {
        content
            .sheet(item: Binding { isInFront ? item : nil } set: { if isInFront { take($0) } }, onDismiss: onDismiss) { item in window(item).onAppear { shown = item.id } }
            .onChange(of: item?.id) { if item == nil { shown = nil } }
    }

    private func take(_ next: Item?) {
        if next == nil && (item == nil || item?.id != shown) { return }
        item = next
    }
}

private struct SwitchedCover<Page: View>: ViewModifier {
    @Binding var isPresented: Bool
    let page: () -> Page
    @Environment(\.isInFront) private var isInFront

    func body(content: Content) -> some View { content.fullScreenCover(isPresented: Binding { isInFront && isPresented } set: { if isInFront { isPresented = $0 } }, content: page) }
}

private struct ItemCover<Item: Identifiable, Page: View>: ViewModifier {
    @Binding var item: Item?
    let page: (Item) -> Page
    @Environment(\.isInFront) private var isInFront

    func body(content: Content) -> some View { content.fullScreenCover(item: Binding { isInFront ? item : nil } set: { if isInFront { item = $0 } }, content: page) }
}

private struct FilePreview: ViewModifier {
    @Binding var file: URL?
    @Environment(\.isInFront) private var isInFront

    func body(content: Content) -> some View { content.quickLookPreview(Binding { isInFront ? file : nil } set: { if isInFront { file = $0 } }) }
}
