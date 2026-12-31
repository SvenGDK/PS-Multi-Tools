import SwiftUI

/// A text area for codes: letters of the same width, no corrections, from left to right in every language. It scrolls its lines itself, so texts with thousands of
/// lines stay quick.
struct CheatArea: View {
    private static let largestLetter: CGFloat = 22
    private static let margins = CGSize(width: 14, height: 10)

    private let label: String
    private let text: String
    private let lines: Int
    private let placeholder: String
    private let onFocus: (Bool) -> Void
    private let onChange: ((String) -> Void)?
    @ScaledMetric(relativeTo: .footnote) private var letter: CGFloat = 13

    /// - Parameters:
    ///   - lines: Height of the area.
    ///   - onFocus: Gets true when the user goes into the area, and false at the end.
    ///   - onChange: Gets the text after every change. Nil for a text that the user can only read and copy.
    init(_ label: String, _ text: String, lines: Int, placeholder: String = "", onFocus: @escaping (Bool) -> Void = { _ in }, onChange: ((String) -> Void)? = nil) {
        self.label = label
        self.text = text
        self.lines = lines
        self.placeholder = placeholder
        self.onFocus = onFocus
        self.onChange = onChange
    }

    var body: some View {
        let letter = min(letter, Self.largestLetter), margins = Self.margins
        CheatField(label: label, text: text, letter: letter, margins: margins, colors: palette, onFocus: onFocus, onChange: onChange)
            .overlay(alignment: .topLeading) {
                if text.isEmpty && !placeholder.isEmpty {
                    Text(placeholder).font(.body).foregroundStyle(palette.fgMuted)
                        .padding(.horizontal, margins.width).padding(.vertical, margins.height)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .frame(height: ceil(letter * 1.2) * CGFloat(lines) + 2 * margins.height)
    }
}

private struct CheatField: UIViewRepresentable {
    let label: String
    let text: String
    /// Size of the letters.
    let letter: CGFloat
    let margins: CGSize
    let colors: Palette
    let onFocus: (Bool) -> Void
    let onChange: ((String) -> Void)?

    func makeCoordinator() -> CheatObserver { CheatObserver() }

    func makeUIView(context: Context) -> UITextView {
        let field = UITextView()
        field.delegate = context.coordinator
        field.isEditable = onChange != nil
        field.backgroundColor = .clear
        field.textContainerInset = UIEdgeInsets(top: margins.height, left: margins.width, bottom: margins.height, right: margins.width)
        field.textContainer.lineFragmentPadding = 0
        // Otherwise the text would move inside of the area when the page moves the area below its bars.
        field.contentInsetAdjustmentBehavior = .never
        field.semanticContentAttribute = .forceLeftToRight
        field.keyboardDismissMode = .interactive
        field.isFindInteractionEnabled = true
        PlainSigns.use(in: field)
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.inlinePredictionType = .no
        if #available(iOS 18, *) { field.writingToolsBehavior = .none }
        // A file that the user drops here belongs to the page, which opens it.
        if let drop = field.textDropInteraction { field.removeInteraction(drop) }
        return field
    }

    func updateUIView(_ field: UITextView, context: Context) {
        let observer = context.coordinator
        observer.onFocus = onFocus
        observer.onChange = onChange
        field.accessibilityLabel = label
        let isOther = observer.text != text, hasOtherLook = observer.colors !== colors || observer.letter != letter
        // While the user types, the field has the text already. To set it again would move the cursor.
        if !isOther && !hasOtherLook { return }
        observer.text = text
        observer.colors = colors
        observer.letter = letter
        field.tintColor = UIColor(colors.accentText)
        let attributes = attributes
        if isOther { replace(field, attributes) } else { field.textStorage.setAttributes(attributes, range: NSRange(location: 0, length: field.textStorage.length)) }
        field.typingAttributes = attributes
    }

    private var attributes: [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.alignment = .left
        style.baseWritingDirection = .leftToRight
        return [.font: UIFont.monospacedSystemFont(ofSize: letter, weight: .regular), .foregroundColor: UIColor(colors.fg), .paragraphStyle: style]
    }

    private func replace(_ field: UITextView, _ attributes: [NSAttributedString.Key: Any]) {
        let place = field.contentOffset
        field.attributedText = NSAttributedString(string: text, attributes: attributes)
        if field.isEditable {
            // The steps for "Undo" belong to the earlier text.
            field.undoManager?.removeAllActions()
            field.selectedRange = NSRange(location: 0, length: 0)
            field.contentOffset = .zero
        } else {
            // The result changes with every letter of the source. The user goes on reading at the same line.
            field.layoutIfNeeded()
            field.contentOffset.y = max(0, min(place.y, field.contentSize.height - field.bounds.height))
        }
    }
}

/// Knows what a field shows and tells about its changes.
private final class CheatObserver: NSObject, UITextViewDelegate {
    /// Nil before the first text.
    var text: String?
    var colors: Palette?
    var letter: CGFloat = 0
    var onFocus: (Bool) -> Void = { _ in }
    var onChange: ((String) -> Void)?

    func textViewDidChange(_ field: UITextView) {
        var text = field.text ?? ""
        text.makeContiguousUTF8()
        self.text = text
        onChange?(text)
    }

    func textViewDidBeginEditing(_ field: UITextView) {
        onFocus(true)
        // The keyboard may cover the area when it has opened.
        field.scrollIntoPage(after: 0.45)
    }

    func textViewDidEndEditing(_ field: UITextView) { onFocus(false) }
}
