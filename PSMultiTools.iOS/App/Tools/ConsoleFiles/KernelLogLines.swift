import CoreText
import SwiftUI

/// How the lines of the log look.
struct KernelLogLook: Equatable {
    let rules: LogRules
    let size: Int
    let wraps: Bool
    let color: Color
    let background: Color
}

/// A place in the log that stays the same while new lines arrive and old ones go.
struct KernelLogPlace {
    /// Number of the line at the upper edge, see ``LogView/first``.
    let line: Int
    /// The part of this line that is hidden, up to 1. Below 0 when there is still room above the first line.
    let hidden: CGFloat
}

/// The visible lines of the log. A fast log replaces all of them several times per second, and 100,000 lines are too many for a list of SwiftUI. This view knows the
/// exact place of every line and only draws what is on the screen.
struct KernelLogLines: UIViewRepresentable {
    let rows: KernelLogRows
    let look: KernelLogLook
    /// The view shows the newest lines until the user scrolls up.
    let follows: Bool
    let place: KernelLogPlace?
    let onColumns: (Int) -> Void
    let onFollow: (Bool) -> Void
    let onPlace: (KernelLogPlace) -> Void
    let onTap: (String) -> Void

    func makeCoordinator() -> KernelLogControl { KernelLogControl(place) }

    func makeUIView(context: Context) -> UIView { context.coordinator.table }

    func updateUIView(_ view: UIView, context: Context) {
        let control = context.coordinator
        control.onColumns = onColumns
        control.onFollow = onFollow
        control.onPlace = onPlace
        control.onTap = onTap
        control.update(rows, look, follows: follows)
    }
}

/// A font whose letters all have the same width, and the rows that it needs.
private struct LogFont {
    /// Between two lines.
    static let gap: CGFloat = 2
    static let edges = UIEdgeInsets(top: 6, left: 12, bottom: 10, right: 12)

    let font: UIFont
    let letter: CGFloat
    let row: CGFloat
    /// From the upper edge of a row to the line that the letters stand on.
    let base: CGFloat

    init(_ size: Int) {
        font = .monospacedSystemFont(ofSize: CGFloat(size), weight: .regular)
        letter = (String(repeating: "0", count: 100) as NSString).size(withAttributes: [.font: font]).width / 100
        row = (CGFloat(size) * 1.4).rounded(.up)
        base = ((row - font.ascender + font.descender) / 2 + font.ascender).rounded()
    }
}

private final class LogTable: UICollectionView {
    var afterLayout: () -> Void = {}

    override func layoutSubviews() {
        super.layoutSubviews()
        afterLayout()
    }
}

@MainActor
final class KernelLogControl: NSObject, UICollectionViewDataSource, UICollectionViewDelegate, UIGestureRecognizerDelegate {
    private static let cell = "line"

    var onColumns: (Int) -> Void = { _ in }
    var onFollow: (Bool) -> Void = { _ in }
    /// The user has moved the lines. The next view starts there, for example when they come back to the page.
    var onPlace: (KernelLogPlace) -> Void = { _ in }
    var onTap: (String) -> Void = { _ in }

    private let places = LogLayout()
    private let list: LogTable
    /// The newest state of the log.
    private var newest: KernelLogRows?
    /// The state on the screen, nil before there was one that fits the page.
    private var rows: KernelLogRows?
    private var look: KernelLogLook?
    /// The text has another size or other colors than on the screen.
    private var isOutdated = false
    private var follows = true
    /// The line that the view shows while it does not follow the log. It stays there until the user moves it, whatever happens to the other lines and to the page.
    private var place: KernelLogPlace?
    /// The view moves itself. Every other movement comes from the user.
    private var isMoving = false
    /// The list has new content or another size and still has to go to its place. It only knows its height after the next layout.
    private var isUnplaced = false
    /// The lines have other heights than before, or the oldest ones are gone.
    private var isShifted = false
    private var shownSize = CGSize.zero

    var table: UIView { list }

    init(_ place: KernelLogPlace?) {
        self.place = place
        list = LogTable(frame: .zero, collectionViewLayout: places)
        super.init()
        list.register(LogCell.self, forCellWithReuseIdentifier: Self.cell)
        list.dataSource = self
        list.delegate = self
        // A new block of lines replaces the cells, also the one below the finger, so the page looks for the line itself.
        list.allowsSelection = false
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.delegate = self
        list.addGestureRecognizer(tap)
        list.isDirectionalLockEnabled = true
        list.alwaysBounceVertical = true
        list.isPrefetchingEnabled = false
        list.contentInsetAdjustmentBehavior = .always
        // The lines are English, also in languages that run from right to left.
        list.semanticContentAttribute = .forceLeftToRight
        list.accessibilityIdentifier = "kernel-log"
        list.afterLayout = { [weak self] in self?.afterLayout() }
    }

    // MARK: Content

    fileprivate func update(_ rows: KernelLogRows, _ look: KernelLogLook, follows: Bool) {
        let wantsEnd = follows && !self.follows
        self.follows = follows
        newest = rows
        if look != self.look {
            isOutdated = true
            self.look = look
            places.font = LogFont(look.size)
            let background = UIColor(look.background)
            list.backgroundColor = background
            list.indicatorStyle = background.isBright ? .black : .white
        }
        if !showNewest() && wantsEnd { move { goToEnd() } }
    }

    /// The number of letters that fit into a row decides how many rows the lines need. Nil before the view has a size.
    private var columns: Int? {
        guard let look, list.bounds.width > 0 else { return nil }
        return look.wraps ? max(8, Int((list.bounds.width - LogFont.edges.left - LogFont.edges.right) / places.font.letter)) : 0
    }

    /// Shows the newest lines when they are not on the screen yet. Rows for another width or font size do not fit. The right ones are on their way then.
    @discardableResult
    private func showNewest() -> Bool {
        guard let newest, let columns else { return false }
        onColumns(columns)
        if newest.columns != columns || (newest === rows && !isOutdated) { return false }
        if isOutdated || newest.lines.first != rows?.lines.first || newest.columns != rows?.columns { isShifted = true }
        rows = newest
        isOutdated = false
        isUnplaced = true
        places.rows = newest
        places.invalidateLayout()
        // Without the oldest lines the list is shorter. When it stands behind its new end then, iOS leads it back with an animation, which would carry it far away from
        // its place. So it goes there first.
        if isShifted { move { goToPlace() } }
        list.reloadData()
        list.layoutIfNeeded()
        return true
    }

    private func afterLayout() {
        if list.bounds.isEmpty {
            shownSize = .zero
            return
        }
        if list.bounds.size != shownSize {
            shownSize = list.bounds.size
            isUnplaced = true
            isShifted = true
            // The new rows get a layout of their own.
            if showNewest() { return }
        }
        if !isUnplaced { return }
        let isTouched = list.isTracking || list.isDragging || list.isDecelerating, keepsPlace = follows || !isShifted
        isUnplaced = false
        isShifted = false
        // Nothing pulls the lines away from below the finger. New ones at the end do not move the others.
        if !isTouched || !keepsPlace { move { goToPlace() } }
    }

    // MARK: Places

    private func move(_ block: () -> Void) {
        let before = isMoving
        isMoving = true
        block()
        isMoving = before
    }

    private var lowest: CGFloat { max(-list.adjustedContentInset.top, places.collectionViewContentSize.height - list.bounds.height + list.adjustedContentInset.bottom) }

    /// Also ends a movement of the list that is still going on.
    private func go(to y: CGFloat) { list.setContentOffset(CGPoint(x: list.contentOffset.x, y: y), animated: false) }

    private func goToEnd() { go(to: lowest) }

    /// Shows the newest lines, or the ones that the user has scrolled to.
    private func goToPlace() {
        guard let rows, rows.count > 0 else { return }
        if follows { return goToEnd() }
        guard let place else { return }
        let line = place.line - rows.lines.first
        // Without this line, the page begins with the oldest one that is still there.
        let y = line < 0 ? 0 : line < rows.count ? places.top(of: line) + place.hidden * places.height(of: line) : .infinity
        let wanted = min(max(y, 0) - list.adjustedContentInset.top, lowest)
        if abs(list.contentOffset.y - wanted) > 0.5 { go(to: wanted) }
    }

    private func currentPlace() -> KernelLogPlace? {
        guard let rows, rows.count > 0 else { return nil }
        let y = list.contentOffset.y + list.adjustedContentInset.top, line = places.line(at: y)
        return KernelLogPlace(line: rows.lines.first + line, hidden: min((y - places.top(of: line)) / places.height(of: line), 1))
    }

    /// Remembers what the user sees now.
    private func keepPlace() {
        guard let now = currentPlace() else { return }
        place = now
        onPlace(now)
    }

    func scrollViewDidScroll(_ view: UIScrollView) {
        // A change of the size moves the lines, too, for example when the user turns the device, and so does a page that goes away.
        guard !isMoving, !isUnplaced, view.window != nil, view.bounds.size == shownSize, rows?.lines.isEmpty == false else { return }
        let isAtEnd = view.contentOffset.y >= lowest - places.font.row
        if !isAtEnd { keepPlace() }
        if isAtEnd == follows { return }
        follows = isAtEnd
        onFollow(isAtEnd)
    }

    /// The page has more or less room at its lower edge, for example when it comes to the screen. The newest line stays above the edge.
    func scrollViewDidChangeAdjustedContentInset(_ view: UIScrollView) { if follows && !isUnplaced { move { goToPlace() } } }

    /// The user taps on the bar at the top of the screen. New lines must not stop the way up.
    func scrollViewShouldScrollToTop(_ view: UIScrollView) -> Bool {
        if follows && view.contentOffset.y > places.font.row {
            keepPlace()
            follows = false
            onFollow(false)
        }
        return true
    }

    // MARK: Lines

    func collectionView(_ view: UICollectionView, numberOfItemsInSection section: Int) -> Int { rows?.count ?? 0 }

    func collectionView(_ view: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
        let cell = view.dequeueReusableCell(withReuseIdentifier: Self.cell, for: path)
        if let cell = cell as? LogCell, let look, let rows {
            let line = rows.lines[path.item]
            cell.show(line, look, places.font, rows.columns) { [weak self] in self?.onTap(line) }
        }
        return cell
    }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        let y = gesture.location(in: list).y
        guard let rows, rows.count > 0, y >= 0, y <= places.top(of: rows.count) else { return }
        onTap(rows.lines[places.line(at: y)])
    }

    /// The touch that stops a moving list means no line.
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool { !list.isDecelerating }
}

/// The place of a line. The part of a long line that goes on beside the page is drawn when the user moves the page sideways.
private final class LogPlaceAttributes: UICollectionViewLayoutAttributes {
    var shift: CGFloat = 0

    override func copy(with zone: NSZone? = nil) -> Any {
        let copy = super.copy(with: zone)
        (copy as? LogPlaceAttributes)?.shift = shift
        return copy
    }

    override func isEqual(_ other: Any?) -> Bool { (other as? LogPlaceAttributes)?.shift == shift && super.isEqual(other) }
}

/// Puts the lines below each other. The numbers of their rows are known, so nothing has to be measured.
private final class LogLayout: UICollectionViewLayout {
    var rows: KernelLogRows?
    var font = LogFont(12)

    override class var layoutAttributesClass: AnyClass { LogPlaceAttributes.self }

    private var count: Int { rows?.count ?? 0 }

    private var isWide: Bool { rows?.columns == 0 }

    func top(of line: Int) -> CGFloat { LogFont.edges.top + CGFloat(rows?.rowsAbove(line) ?? 0) * font.row + CGFloat(line) * LogFont.gap }

    func height(of line: Int) -> CGFloat { CGFloat(rows?.rowsOf(line) ?? 1) * font.row + LogFont.gap }

    /// The line at a height, the nearest one outside of the log.
    func line(at y: CGFloat) -> Int {
        var low = 0, high = max(0, count - 1)
        while low < high {
            let middle = (low + high + 1) / 2
            if top(of: middle) <= y { low = middle } else { high = middle - 1 }
        }
        return low
    }

    override var collectionViewContentSize: CGSize {
        let page = collectionView?.bounds.width ?? 0
        let width = isWide ? max(page, LogFont.edges.left + LogFont.edges.right + CGFloat(rows?.longest ?? 0) * font.letter) : page
        return CGSize(width: width, height: count == 0 ? 0 : top(of: count) + LogFont.edges.bottom)
    }

    override func layoutAttributesForElements(in area: CGRect) -> [UICollectionViewLayoutAttributes]? {
        var found: [UICollectionViewLayoutAttributes] = []
        var line = line(at: area.minY)
        while line < count && top(of: line) < area.maxY {
            if let place = layoutAttributesForItem(at: IndexPath(item: line, section: 0)) { found.append(place) }
            line += 1
        }
        return found
    }

    override func layoutAttributesForItem(at path: IndexPath) -> UICollectionViewLayoutAttributes? {
        guard path.item < count, let page = collectionView else { return nil }
        let place = LogPlaceAttributes(forCellWith: path)
        // Every cell is as wide as the page. It stays there and moves its text, because a layer as wide as a very long line would be too large.
        let shift = isWide ? min(max(page.contentOffset.x, 0), max(0, collectionViewContentSize.width - page.bounds.width)) : 0
        place.frame = CGRect(x: shift, y: top(of: path.item), width: page.bounds.width, height: height(of: path.item))
        place.shift = shift
        return place
    }

    override func shouldInvalidateLayout(forBoundsChange new: CGRect) -> Bool {
        guard let old = collectionView?.bounds else { return true }
        return old.width != new.width || (isWide && old.minX != new.minX)
    }
}

private final class LogCell: UICollectionViewCell {
    private let text = LogText()
    private var onTap: () -> Void = {}

    override init(frame: CGRect) {
        super.init(frame: frame)
        text.frame = contentView.bounds
        text.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(text)
        isAccessibilityElement = true
        accessibilityTraits = .staticText
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ line: String, _ look: KernelLogLook, _ font: LogFont, _ columns: Int, _ onTap: @escaping () -> Void) {
        self.onTap = onTap
        accessibilityLabel = line
        accessibilityHint = t("Options")
        text.show(KernelLogText.shown(line), look, font, columns)
    }

    override func apply(_ place: UICollectionViewLayoutAttributes) {
        super.apply(place)
        text.shift = (place as? LogPlaceAttributes)?.shift ?? 0
    }

    override func accessibilityActivate() -> Bool {
        onTap()
        return true
    }
}

/// Draws one line of the log with its colored words.
private final class LogText: UIView {
    private static let colorKey = NSAttributedString.Key(kCTForegroundColorAttributeName as String)

    private var text = ""
    private var look: KernelLogLook?
    private var font = LogFont(12)
    private var columns = 0
    var shift: CGFloat = 0 { didSet { if shift != oldValue { setNeedsDisplay() } } }

    init() {
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ text: String, _ look: KernelLogLook, _ font: LogFont, _ columns: Int) {
        self.text = text
        self.look = look
        self.font = font
        self.columns = columns
        setNeedsDisplay()
    }

    override func draw(_ area: CGRect) {
        guard let look, !text.isEmpty, let context = UIGraphicsGetCurrentContext() else { return }
        let whole = NSMutableAttributedString(string: text, attributes: [.font: font.font, Self.colorKey: UIColor(look.color).cgColor])
        for part in look.rules.colorsIn(text) { whole.addAttribute(Self.colorKey, value: UIColor(argb: part.color).cgColor, range: NSRange(location: part.start, length: part.end - part.start)) }
        // The letters of CoreText stand on their heads in the views of iOS.
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        var place = CGPoint(x: LogFont.edges.left - shift, y: LogFont.gap / 2 + font.base)
        func draw(_ start: Int, _ end: Int) {
            context.textPosition = place
            CTLineDraw(CTLineCreateWithAttributedString(whole.attributedSubstring(from: NSRange(location: start, length: end - start))), context)
        }
        if columns > 0 {
            KernelLogText.cut(text, columns) { start, end in
                draw(start, end)
                place.y += font.row
            }
            return
        }
        // Of a very long line, only the visible part is needed. Other letters than the ones of ASCII can have another width, so those lines are drawn completely.
        if whole.length == text.utf8.count {
            let first = min(max(0, Int(shift / font.letter) - 2), whole.length), last = min(whole.length, first + Int(bounds.width / font.letter) + 4)
            place.x += CGFloat(first) * font.letter
            draw(first, last)
        } else {
            draw(0, whole.length)
        }
    }
}

extension UIColor {
    /// - Parameter argb: 0xAARRGGBB, as ``LogRule`` has it.
    convenience init(argb: Int) {
        self.init(red: CGFloat(argb >> 16 & 255) / 255, green: CGFloat(argb >> 8 & 255) / 255, blue: CGFloat(argb & 255) / 255, alpha: CGFloat(argb >> 24 & 255) / 255)
    }

    /// Red, green and blue as one number, for "#RRGGBB".
    var rgb: Int {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        getRed(&red, green: &green, blue: &blue, alpha: nil)
        return [red, green, blue].reduce(0) { $0 << 8 | Int((min(max($1, 0), 1) * 255).rounded()) }
    }

    /// Dark letters are easier to read on it than bright ones.
    fileprivate var isBright: Bool { (rgb >> 16 & 255) * 299 + (rgb >> 8 & 255) * 587 + (rgb & 255) * 114 > 128_000 }
}
