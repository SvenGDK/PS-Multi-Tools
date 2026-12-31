import SwiftUI

/// An open text with its changes. It owns the input field, so the text, the cursor and the steps for "Undo" stay when the user leaves the page or folds the device.
@MainActor @Observable
final class TextDocument {
    @ObservationIgnored fileprivate let field: LongTextView

    /// Counts the changes. While a file is saved, the user can go on typing.
    var version = 0
    /// The version that is saved.
    var savedVersion = 0
    var wrapsLines = true
    private(set) var canUndo = false
    private(set) var canRedo = false

    init(_ text: String) {
        field = LongTextView(text)
        field.onChange = { [weak self] in self?.changed() }
    }

    var hasChanges: Bool { version != savedVersion }

    var text: String {
        var text = field.input.textStorage.string
        text.makeContiguousUTF8()
        return text
    }

    func undo() { field.input.undoManager?.undo() }

    func redo() { field.input.undoManager?.redo() }

    private func changed() {
        version += 1
        // The field writes down the step for "Undo" after it has told about the change.
        DispatchQueue.main.async { [self] in
            canUndo = field.input.undoManager?.canUndo ?? false
            canRedo = field.input.undoManager?.canRedo ?? false
        }
    }

    /// Shows another text. Only the part that differs is replaced, so the place on the page stays. "Undo" takes it back.
    func replace(_ other: String) {
        let old = Array(field.input.textStorage.string.utf16), new = Array(other.utf16)
        if old == new { return }
        let most = min(old.count, new.count)
        var start = 0
        while start < most && old[start] == new[start] { start += 1 }
        // A character of two units must not be cut in two.
        if start > 0 && UTF16.isLeadSurrogate(old[start - 1]) { start -= 1 }
        var end = 0
        while end < most - start && old[old.count - 1 - end] == new[new.count - 1 - end] { end += 1 }
        if end > 0 && UTF16.isTrailSurrogate(old[old.count - end]) { end -= 1 }
        let input = field.input
        guard let first = input.position(from: input.beginningOfDocument, offset: start), let last = input.position(from: first, offset: old.count - start - end), let range = input.textRange(from: first, to: last) else { return }
        input.replace(range, withText: String(decoding: new[start..<new.count - end], as: UTF16.self))
        field.show(new.count - end, takesFocus: false)
    }

    /// Puts the cursor in front of a character and scrolls to it, as soon as the field is on the screen.
    /// - Parameter offset: Counts UTF-16 units, as `NSRange` does.
    func moveTo(_ offset: Int) { field.show(offset, takesFocus: true) }

    /// Opens the search of iOS above the keyboard.
    func find() { field.input.findInteraction?.presentFindNavigator(showingReplace: true) }
}

/// The input field for a long text. The one of SwiftUI measures the complete text after every letter, which takes too long for files with thousands of lines.
struct LongTextField: UIViewRepresentable {
    private let document: TextDocument
    private let label: String
    private let wrapsLines: Bool
    private let colors: Palette

    init(_ document: TextDocument, _ label: String) {
        self.document = document
        self.label = label
        wrapsLines = document.wrapsLines
        colors = palette
    }

    func makeUIView(context: Context) -> LongTextHolder { LongTextHolder() }

    func updateUIView(_ holder: LongTextHolder, context: Context) {
        let field = document.field
        holder.show(field)
        field.input.accessibilityLabel = label
        field.wrapsLines = wrapsLines
        field.use(colors)
    }
}

/// The place of the field on a page. The field itself belongs to its document.
final class LongTextHolder: UIView {
    private weak var field: UIView?

    fileprivate func show(_ field: UIView) {
        if field.superview === self { return }
        self.field?.removeFromSuperview()
        self.field = field
        field.frame = bounds
        addSubview(field)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if field?.superview === self { field?.frame = bounds }
    }
}

/// The text field of iOS, which only lays out the visible lines. Without wrapped lines it is as wide as the longest line and moves sideways.
private final class LongTextView: UIView, UITextViewDelegate, NSTextStorageDelegate {
    private static let margin: CGFloat = 12
    /// Width of a tab in letters.
    private static let tab: CGFloat = 2

    let input = UITextView()
    var onChange: () -> Void = {}
    private let sideways = UIScrollView()
    private let letter: CGFloat
    /// Width of the longest line. It only grows, so the page does not jump while the user types.
    private var longest: CGFloat = 0
    private var lastHeight: CGFloat = 0
    private var colors: Palette?
    /// The user wants to go on at the cursor, but the field was not on the screen yet.
    private var isWaiting = false

    var wrapsLines = true {
        didSet {
            if wrapsLines == oldValue { return }
            if !wrapsLines { measure(input.textStorage.string as NSString) }
            sideways.contentOffset = .zero
            setNeedsLayout()
        }
    }

    init(_ text: String) {
        let font = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .monospacedSystemFont(ofSize: 13, weight: .regular), maximumPointSize: 22)
        letter = ("0" as NSString).size(withAttributes: [.font: font]).width
        super.init(frame: .zero)

        let style = NSMutableParagraphStyle()
        style.tabStops = []
        style.defaultTabInterval = letter * Self.tab
        // Code reads from left to right in every language.
        style.alignment = .left
        style.baseWritingDirection = .leftToRight
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: style, .foregroundColor: UIColor.label]
        input.attributedText = NSAttributedString(string: text, attributes: attributes)
        input.typingAttributes = attributes
        input.backgroundColor = .clear
        input.textContainerInset = UIEdgeInsets(top: 8, left: Self.margin, bottom: 24, right: Self.margin)
        input.textContainer.lineFragmentPadding = 0
        input.semanticContentAttribute = .forceLeftToRight
        input.autocorrectionType = .no
        input.autocapitalizationType = .none
        input.spellCheckingType = .no
        input.smartQuotesType = .no
        input.smartDashesType = .no
        input.smartInsertDeleteType = .no
        input.inlinePredictionType = .no
        if #available(iOS 18, *) {
            input.writingToolsBehavior = .none
            input.mathExpressionCompletionType = .no
        }
        input.alwaysBounceVertical = true
        input.keyboardDismissMode = .interactive
        input.isFindInteractionEnabled = true
        input.selectedRange = NSRange(location: 0, length: 0)
        input.delegate = self
        input.textStorage.delegate = self

        sideways.semanticContentAttribute = .forceLeftToRight
        sideways.contentInsetAdjustmentBehavior = .never
        sideways.showsVerticalScrollIndicator = false
        sideways.scrollsToTop = false
        sideways.delegate = self
        sideways.addSubview(input)
        addSubview(sideways)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// Takes over the colors of a theme. This goes through the complete text, so it only happens after a change.
    func use(_ colors: Palette) {
        if colors === self.colors { return }
        self.colors = colors
        input.tintColor = UIColor(colors.accentText)
        input.textColor = UIColor(colors.fg)
    }

    func show(_ place: Int, takesFocus: Bool) {
        input.selectedRange = NSRange(location: min(max(place, 0), input.textStorage.length), length: 0)
        if window == nil || bounds.isEmpty { isWaiting = isWaiting || takesFocus } else { goOn(takesFocus: takesFocus) }
    }

    private func goOn(takesFocus: Bool) {
        isWaiting = false
        if takesFocus { input.becomeFirstResponder() }
        input.scrollRangeToVisible(input.selectedRange)
        showSideways()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        sideways.frame = bounds
        let width = wrapsLines ? bounds.width : max(bounds.width, longest)
        let frame = CGRect(x: 0, y: 0, width: width, height: bounds.height)
        if input.frame != frame { input.frame = frame }
        if sideways.contentSize != frame.size { sideways.contentSize = frame.size }
        moveIndicator()
        // The keyboard takes a part of the page. The cursor must not disappear behind it.
        if bounds.height < lastHeight && input.isFirstResponder {
            input.scrollRangeToVisible(input.selectedRange)
            showSideways()
        }
        lastHeight = bounds.height
        if isWaiting && window != nil && !bounds.isEmpty { DispatchQueue.main.async { [self] in if isWaiting { goOn(takesFocus: true) } } }
    }

    /// The bar for the height stays at the edge of the screen when the text moves sideways.
    private func moveIndicator() {
        let hidden = max(0, input.frame.width - sideways.contentOffset.x - bounds.width)
        if input.verticalScrollIndicatorInsets.right != hidden { input.verticalScrollIndicatorInsets.right = hidden }
    }

    /// The field itself only moves up and down.
    private func showSideways() {
        guard !wrapsLines, let end = input.selectedTextRange?.end else { return }
        let cursor = input.caretRect(for: end)
        guard cursor.minX.isFinite else { return }
        sideways.scrollRectToVisible(CGRect(x: max(0, cursor.minX - letter * 3), y: 0, width: letter * 6, height: 1), animated: false)
    }

    func scrollViewDidScroll(_ view: UIScrollView) { if view === sideways { moveIndicator() } }

    func textViewDidChangeSelection(_ view: UITextView) { if view.isFirstResponder && view.selectedRange.length == 0 { showSideways() } }

    /// Reports the changes of the user as well as the ones of the page.
    func textStorage(_ storage: NSTextStorage, didProcessEditing kinds: NSTextStorage.EditActions, range: NSRange, changeInLength: Int) {
        if !kinds.contains(.editedCharacters) { return }
        onChange()
        if wrapsLines { return }
        let text = storage.string as NSString
        measure(text.substring(with: text.lineRange(for: range)) as NSString)
    }

    /// Compares the lines of a text with the longest one so far. All letters have the same width. Only signs that are no letters of ASCII can be wider.
    private func measure(_ text: NSString) {
        var width: CGFloat = 0
        var most: CGFloat = 0
        for unit in (text as String).utf16 {
            switch unit {
            case 10, 13: width = 0
            case 9: width = (floor(width / Self.tab) + 1) * Self.tab
            default: width += unit < 128 ? 1 : 2
            }
            if width > most { most = width }
        }
        let needed = ceil((most + 1) * letter) + 2 * Self.margin
        if needed <= longest { return }
        longest = needed
        setNeedsLayout()
    }
}
