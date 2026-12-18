import AppKit

// MARK: - Table view: spreadsheet-style cell selection instead of row selection

final class GridTableView: NSTableView {
    weak var controller: GridViewController?

    /// Keeps the table from getting narrower while (and after) a column border is dragged.
    /// Otherwise, when scrolled to the right end, shrinking a column pulls the scroll position back
    /// and the border slides away from the pointer. Released once scrolled back within the columns.
    var minimumWidth: CGFloat?

    /// Width of the columns themselves.
    var columnsWidth: CGFloat { numberOfColumns > 0 ? rect(ofColumn: numberOfColumns - 1).maxX : 0 }

    override func setFrameSize(_ newSize: NSSize) {
        var size = newSize
        if let minimum = minimumWidth { size.width = max(size.width, minimum) }
        super.setFrameSize(size)
    }

    /// Called on scroll: drop the extra width once that can't move the view.
    func releaseMinimumWidthIfPossible() {
        guard minimumWidth != nil, visibleRect.maxX <= columnsWidth + 0.5 else { return }
        minimumWidth = nil
        tile()
    }

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        if controller?.handleKeyDown(event) == true { return }
        super.keyDown(with: event)
    }

    /// Clicks go to the table (not to the cell's label) unless they land in the cell being edited.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        if let editing = controller?.editingField, hit.isDescendant(of: editing) { return hit }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        guard let controller else { return super.mouseDown(with: event) }
        controller.cellMouseDown(event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        controller?.cellMenu(for: event)
    }

    // NSTableView's own Select All selects rows; route it to cell selection.
    override func selectAll(_ sender: Any?) {
        controller?.selectAllCells()
    }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(selectAll(_:)) { return controller?.editingField == nil }
        return super.validateUserInterfaceItem(item)
    }
}

// MARK: - Cell view

final class GridCellView: NSTableCellView {
    static let reuseIdentifier = NSUserInterfaceItemIdentifier("GridCell")

    var isInSelection = false { didSet { if oldValue != isInSelection { needsDisplay = true } } }
    var isCursor = false { didSet { if oldValue != isCursor { needsDisplay = true } } }

    init() {
        super.init(frame: .zero)
        identifier = Self.reuseIdentifier

        let field = NSTextField(labelWithString: "")
        field.lineBreakMode = .byTruncatingTail
        field.cell?.truncatesLastVisibleLine = true
        field.isEditable = false
        field.isSelectable = false
        field.drawsBackground = false
        field.isBordered = false
        field.focusRingType = .none
        field.translatesAutoresizingMaskIntoConstraints = false
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addSubview(field)
        textField = field

        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        Self.drawCell(text: nil, font: nil, in: bounds, selected: isInSelection, cursor: isCursor)
    }

    /// Cell background, grid lines, selection and cursor; and the text when `text` is given
    /// (the table's cells show text with their label instead). Assumes a flipped view.
    static func drawCell(text: String?, font: NSFont?, in rect: NSRect, selected: Bool, cursor: Bool) {
        if selected {
            NSColor.selectedContentBackgroundColor.withAlphaComponent(0.18).setFill()
            rect.fill()
        }
        NSColor.gridColor.setFill()
        NSRect(x: rect.maxX - 1, y: rect.minY, width: 1, height: rect.height).fill()
        NSRect(x: rect.minX, y: rect.maxY - 1, width: rect.width, height: 1).fill()
        if let text, let font, !text.isEmpty {
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byTruncatingTail
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph]
            let lineHeight = ceil(font.ascender - font.descender + font.leading)
            (text as NSString).draw(in: NSRect(x: rect.minX + 10, y: rect.midY - lineHeight / 2, width: max(rect.width - 20, 0), height: lineHeight),
                                    withAttributes: attrs)
        }
        if cursor {
            let path = NSBezierPath(rect: rect.insetBy(dx: 1, dy: 1))
            path.lineWidth = 2
            NSColor.controlAccentColor.setStroke()
            path.stroke()
        }
    }
}

// MARK: - Frozen panes

/// A fixed copy of row 1 (`.row`) or column A (`.column`), drawn over the scrolling table.
/// It sits inside the scroll view above the clip view, so it never moves on the frozen axis.
final class FrozenPaneView: NSView {
    enum Kind { case row, column }
    let kind: Kind
    weak var controller: GridViewController?

    init(kind: Kind, controller: GridViewController) {
        self.kind = kind
        self.controller = controller
        super.init(frame: .zero)
        isHidden = true
        clipsToBounds = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }

    override func mouseDown(with event: NSEvent) { controller?.cellMouseDown(event) }
    override func menu(for event: NSEvent) -> NSMenu? { controller?.cellMenu(for: event) }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        bounds.fill()
        guard let controller, let table = controller.tableIfLoaded else { return }
        let height = table.rowHeight

        switch kind {
        case .row:
            let visible = table.columnIndexes(in: table.visibleRect)
            for col in visible where !(col == 0 && controller.freezeFirstColumn) {
                let colRect = convert(table.rect(ofColumn: col), from: table)
                drawCell(controller, row: 0, col: col, in: NSRect(x: colRect.minX, y: 0, width: colRect.width, height: height))
            }
            if controller.freezeFirstColumn, let first = table.tableColumns.first {
                drawCell(controller, row: 0, col: 0, in: NSRect(x: 0, y: 0, width: first.width, height: height))
                drawEdge(NSRect(x: first.width - 1, y: 0, width: 1, height: height))
            }
            drawEdge(NSRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1))
        case .column:
            let width = table.tableColumns.first?.width ?? 0
            let rows = table.rows(in: table.visibleRect)
            for row in rows.location..<NSMaxRange(rows) {
                let rowRect = convert(table.rect(ofRow: row), from: table)
                drawCell(controller, row: row, col: 0, in: NSRect(x: 0, y: rowRect.minY, width: width, height: height))
            }
            drawEdge(NSRect(x: bounds.maxX - 1, y: 0, width: 1, height: bounds.height))
        }
    }

    private func drawEdge(_ rect: NSRect) {
        NSColor.tertiaryLabelColor.setFill()
        rect.fill()
    }

    private func drawCell(_ controller: GridViewController, row: Int, col: Int, in rect: NSRect) {
        let sel = controller.selection
        let isCursor = controller.cursor == CellPos(row: row, col: col)
        let isSelected = !sel.isSingleCell && sel.contains(row: row, col: col) && !isCursor
        let font = (row == 0 && controller.boldHeaderRow && controller.document.grid.rowCount > 0) ? controller.headerFont : controller.cellFont
        let text = GridViewController.displayString(controller.document.grid[row, col])
        NSColor.textBackgroundColor.setFill()
        rect.fill()
        GridCellView.drawCell(text: text, font: font, in: rect, selected: isSelected, cursor: isCursor)
    }
}

// MARK: - Corner above the row numbers

final class HeaderCornerView: NSView {
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
        NSColor.separatorColor.setFill()
        NSRect(x: bounds.maxX - 1, y: 0, width: 1, height: bounds.height).fill()
        NSColor.gridColor.setFill()
        NSRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1).fill()
    }
}

// MARK: - Column header: double-click fits a column; column A stays put when frozen

final class GridHeaderView: NSTableHeaderView {
    weak var controller: GridViewController?

    init(controller: GridViewController) {
        self.controller = controller
        super.init(frame: NSRect(x: 0, y: 0, width: 0, height: 28))
        // Our own cursor handling: the header's built-in resize cursor only shows within ~1 pt of a border.
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseMoved, .cursorUpdate, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// The frozen copy of column A's header, when scrolled sideways.
    private var frozenHeaderRect: NSRect? {
        guard let controller, controller.freezeFirstColumn, let table = tableView, table.numberOfColumns > 0 else { return nil }
        let left = controller.visibleCellArea(in: self).minX
        var rect = headerRect(ofColumn: 0)
        guard left > rect.minX + 0.5 else { return nil }  // not scrolled sideways: the real header shows
        rect.origin.x = left
        return rect
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let rect = frozenHeaderRect, let column = tableView?.tableColumns.first else { return }
        NSColor.windowBackgroundColor.setFill()
        rect.fill()
        column.headerCell.draw(withFrame: rect, in: self)
        NSColor.tertiaryLabelColor.setFill()
        NSRect(x: rect.maxX - 1, y: rect.minY, width: 1, height: rect.height).fill()
    }

    // MARK: Column borders: resize cursor, drag to resize, double-click to fit

    /// How far the resize area reaches into each column next to a border.
    static let borderReach: CGFloat = 16

    /// Reach into a column of the given width: at most a third of it, so narrow columns can still be clicked.
    private static func reach(into width: CGFloat) -> CGFloat { min(borderReach, width / 3) }

    /// The draggable area around each visible column's right border, keyed by that column.
    func resizeZones() -> [(column: Int, rect: NSRect)] {
        guard let table = tableView else { return [] }
        var zones: [(Int, NSRect)] = []
        let frozen = frozenHeaderRect
        let columns = table.tableColumns
        for col in table.columnIndexes(in: visibleRect) {
            let x = headerRect(ofColumn: col).maxX
            let left = Self.reach(into: columns[col].width)
            let right = col + 1 < columns.count ? Self.reach(into: columns[col + 1].width) : Self.borderReach
            if let frozen, x - left < frozen.maxX { continue }  // hidden under the frozen column A
            zones.append((col, NSRect(x: x - left, y: bounds.minY, width: left + right, height: bounds.height)))
        }
        if let frozen, columns.count > 1 {
            let left = Self.reach(into: columns[0].width), right = Self.reach(into: columns[1].width)
            zones.append((0, NSRect(x: frozen.maxX - left, y: bounds.minY, width: left + right, height: bounds.height)))
        }
        return zones
    }

    func resizeColumn(at point: NSPoint) -> Int? {
        resizeZones().first { $0.rect.contains(point) }?.column
    }

    /// Once the resize cursor shows, it stays until the pointer is this far outside the zone
    /// (in any direction, including just above the header), so small hand movements at the
    /// zone's edge don't flip the cursor back and forth.
    static let stickiness: CGFloat = 6

    /// The column whose border currently shows the resize cursor.
    private(set) var hotColumn: Int? {
        didSet { hotColumn == nil ? stopGuardingCursor() : startGuardingCursor() }
    }

    /// While the pointer is on a border, checks what macOS actually draws and restores the resize
    /// cursor if something outside the app replaced it. (Background utilities that react to physical
    /// mouse movement were seen resetting it to an arrow in some screen areas.)
    private var cursorGuard: Timer?

    private func startGuardingCursor() {
        guard cursorGuard == nil else { return }
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            guard let self, self.window?.isKeyWindow == true else { return }
            self.restoreResizeCursorIfReplaced()
        }
        RunLoop.main.add(timer, forMode: .common)
        cursorGuard = timer
    }

    /// One check of the cursor guard. Returns true if it had to restore the resize cursor.
    @discardableResult
    func restoreResizeCursorIfReplaced() -> Bool {
        guard hotColumn != nil, !isDraggingBorder, !Self.systemIsShowing(.resizeLeftRight) else { return false }
        NSCursor.resizeLeftRight.set()
        return true
    }

    var isGuardingCursor: Bool { cursorGuard != nil }

    private func stopGuardingCursor() {
        cursorGuard?.invalidate()
        cursorGuard = nil
    }

    /// Whether macOS is drawing this cursor right now (NSCursor.current only knows what this app last set).
    private static func systemIsShowing(_ cursor: NSCursor) -> Bool {
        guard let system = NSCursor.currentSystem else { return false }
        return system.hotSpot == cursor.hotSpot && system.image.size == cursor.image.size
    }
    private var isDraggingBorder = false

    /// The border column under a window point, taking the sticky margin around the current one into account.
    func borderColumn(atWindowPoint windowPoint: NSPoint) -> Int? {
        let point = convert(windowPoint, from: nil)
        if let hot = hotColumn, let zone = resizeZones().first(where: { $0.column == hot }),
           zone.rect.insetBy(dx: -Self.stickiness, dy: -Self.stickiness).contains(point) {
            return hot
        }
        guard visibleRect.contains(point) else { return nil }
        return resizeColumn(at: point)
    }

    /// Sets the pointer for a window location: left-right arrows near a column border, an arrow elsewhere
    /// in the header. Outside the header (and its sticky margin) the cursor is left to the other views.
    func updateCursor(atWindowPoint windowPoint: NSPoint) {
        guard window != nil, !isDraggingBorder else { return }
        let wasHot = hotColumn != nil
        hotColumn = borderColumn(atWindowPoint: windowPoint)
        let inHeader = visibleRect.contains(convert(windowPoint, from: nil))
        if hotColumn != nil {
            // Always set (not only when NSCursor.current differs): something else may have changed what's drawn.
            NSCursor.resizeLeftRight.set()
        } else if inHeader || wasHot, NSCursor.current != .arrow {
            NSCursor.arrow.set()
        }
    }

    override func mouseMoved(with event: NSEvent) { updateCursor(atWindowPoint: event.locationInWindow) }
    override func cursorUpdate(with event: NSEvent) { updateCursor(atWindowPoint: event.locationInWindow) }
    override func mouseEntered(with event: NSEvent) { updateCursor(atWindowPoint: event.locationInWindow) }
    override func mouseExited(with event: NSEvent) { updateCursor(atWindowPoint: event.locationInWindow) }
    // The built-in cursor areas are narrower than ours and would fight with them.
    override func resetCursorRects() {}

    override func mouseDown(with event: NSEvent) {
        guard let controller, let table = tableView as? GridTableView else { return super.mouseDown(with: event) }
        let point = convert(event.locationInWindow, from: nil)

        if let col = borderColumn(atWindowPoint: event.locationInWindow) {
            if event.clickCount >= 2 {
                controller.fitColumnToContent(col)
            } else {
                dragResize(column: col, table: table, from: event)
            }
            return
        }
        if let frozen = frozenHeaderRect, frozen.contains(point) {
            controller.selectColumn(0, extend: event.modifierFlags.contains(.shift))
            return
        }
        super.mouseDown(with: event)  // a click on the label selects the column
    }

    private func dragResize(column col: Int, table: GridTableView, from event: NSEvent) {
        let column = table.tableColumns[col]
        let startX = convert(event.locationInWindow, from: nil).x
        let startWidth = column.width
        table.minimumWidth = table.frame.width
        NSCursor.resizeLeftRight.push()
        var lastLocation = event.locationInWindow
        isDraggingBorder = true
        defer {
            isDraggingBorder = false
            NSCursor.pop()
            table.minimumWidth = max(table.columnsWidth, table.visibleRect.maxX)
            table.tile()
            updateCursor(atWindowPoint: lastLocation)
        }
        while let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), next.type == .leftMouseDragged {
            lastLocation = next.locationInWindow
            let x = convert(next.locationInWindow, from: nil).x
            column.width = min(max(startWidth + x - startX, column.minWidth), column.maxWidth)
        }
    }
}

// MARK: - Row numbers (a vertical ruler, so they stay put when scrolling sideways)

final class RowHeaderRulerView: NSRulerView {
    weak var controller: GridViewController?
    private let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)

    init(scrollView: NSScrollView, controller: GridViewController) {
        self.controller = controller
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        reservedThicknessForMarkers = 0
        reservedThicknessForAccessoryView = 0
        ruleThickness = 40
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }
    override var requiredThickness: CGFloat { ruleThickness }

    func updateThickness(rowCount: Int) {
        let digits = String(max(rowCount, 1)).count
        let thickness = max(40, CGFloat(digits) * 8 + 18)
        if thickness != ruleThickness { ruleThickness = thickness }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
        NSColor.separatorColor.setFill()
        NSRect(x: bounds.maxX - 1, y: bounds.minY, width: 1, height: bounds.height).fill()

        guard let controller, let table = controller.tableIfLoaded else { return }
        let cellArea = controller.visibleCellArea(in: self)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: NSRect(x: 0, y: cellArea.minY, width: bounds.width, height: cellArea.height)).addClip()

        let selectedRows = controller.selection.rows
        let visible = table.rows(in: table.visibleRect)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .right
        func drawLabel(_ row: Int, in rect: NSRect, frozen: Bool) {
            if frozen {
                NSColor.windowBackgroundColor.setFill()
                rect.fill()
            }
            let isSelected = selectedRows.contains(row)
            if isSelected {
                NSColor.selectedContentBackgroundColor.withAlphaComponent(0.25).setFill()
                rect.fill()
            }
            NSColor.gridColor.setFill()
            NSRect(x: 0, y: rect.maxY - 1, width: rect.width, height: 1).fill()
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: isSelected ? NSColor.labelColor : NSColor.secondaryLabelColor,
                .paragraphStyle: paragraph,
            ]
            let label = "\(row + 1)" as NSString
            let height = label.size(withAttributes: attrs).height
            label.draw(in: NSRect(x: 2, y: rect.midY - height / 2, width: rect.width - 8, height: height), withAttributes: attrs)
            if frozen {
                NSColor.tertiaryLabelColor.setFill()
                NSRect(x: 0, y: rect.maxY - 1, width: rect.width, height: 1).fill()
            }
        }
        for row in visible.location..<NSMaxRange(visible) {
            let rowRect = table.rect(ofRow: row)
            let top = convert(NSPoint(x: 0, y: rowRect.minY), from: table).y
            drawLabel(row, in: NSRect(x: 0, y: top, width: bounds.width - 1, height: rowRect.height), frozen: false)
        }
        if controller.freezeFirstRow {
            drawLabel(0, in: NSRect(x: 0, y: cellArea.minY, width: bounds.width - 1, height: table.rowHeight), frozen: true)
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    override func mouseDown(with event: NSEvent) {
        guard let controller, let table = controller.tableIfLoaded else { return }
        func row(for event: NSEvent) -> Int {
            if controller.freezeFirstRow {
                let local = convert(event.locationInWindow, from: nil)
                let top = controller.visibleCellArea(in: self).minY
                if local.y >= top && local.y < top + table.rowHeight { return 0 }
            }
            let point = table.convert(event.locationInWindow, from: nil)
            let row = table.row(at: NSPoint(x: 0, y: point.y))
            if row >= 0 { return row }
            return point.y < 0 ? 0 : table.numberOfRows - 1
        }
        window?.makeFirstResponder(table)
        controller.selectRows(through: row(for: event), extend: event.modifierFlags.contains(.shift))
        while let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), next.type == .leftMouseDragged {
            table.autoscroll(with: next)
            controller.selectRows(through: row(for: next), extend: true)
        }
    }
}

// MARK: - Field editor used while editing a cell

final class GridFieldEditor: NSTextView {
    /// The cell's value when editing started; Undo while typing restores it.
    var originalText = ""

    convenience init() {
        self.init(frame: .zero)
        isFieldEditor = true
        isRichText = false
        allowsUndo = false
        importsGraphics = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
    }

    @objc func undo(_ sender: Any?) {
        string = originalText
        setSelectedRange(NSRange(location: (string as NSString).length, length: 0))
        didChangeText()
    }

    @objc func redo(_ sender: Any?) {}

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(undo(_:)) {
            (item as? NSMenuItem)?.title = "Undo Typing"
            return string != originalText
        }
        if item.action == #selector(redo(_:)) {
            (item as? NSMenuItem)?.title = "Redo"
            return false
        }
        return super.validateUserInterfaceItem(item)
    }
}
