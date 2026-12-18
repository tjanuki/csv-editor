import AppKit
import CSVCore

struct CellPos: Equatable {
    var row: Int
    var col: Int
}

struct CellRange: Equatable {
    var rows: ClosedRange<Int>
    var cols: ClosedRange<Int>

    init(_ a: CellPos, _ b: CellPos) {
        rows = min(a.row, b.row)...max(a.row, b.row)
        cols = min(a.col, b.col)...max(a.col, b.col)
    }

    var isSingleCell: Bool { rows.count == 1 && cols.count == 1 }
    func contains(row: Int, col: Int) -> Bool { rows.contains(row) && cols.contains(col) }
}

extension Notification.Name {
    static let gridAppearanceChanged = Notification.Name("GridAppearanceChanged")
}

enum Defaults {
    static let boldHeaderRow = "BoldHeaderRow"
    static let freezeFirstRow = "FreezeFirstRow"
    static let freezeFirstColumn = "FreezeFirstColumn"
}

final class GridViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate, NSMenuItemValidation {
    let document: CSVDocument
    let fieldEditor = GridFieldEditor()
    let contextMenu = NSMenu()

    private let scrollView = NSScrollView()
    private let table = GridTableView()
    private var rowRuler: RowHeaderRulerView!
    private let statusLabel = NSTextField(labelWithString: "")
    private let searchField = NSSearchField()

    let cellFont = NSFont.systemFont(ofSize: 13)
    let headerFont = NSFont.boldSystemFont(ofSize: 13)
    private static let defaultColumnWidth: CGFloat = 100
    /// Empty space shown past the data, so there is somewhere to type new rows and columns.
    private static let minDisplayRows = 40
    private static let minDisplayColumns = 10

    // Selection: `cursor` is the active cell; the range spans `anchor`...`cursor`.
    private(set) var cursor = CellPos(row: 0, col: 0)
    private var anchor = CellPos(row: 0, col: 0)
    var selection: CellRange { CellRange(anchor, cursor) }

    // Editing state
    private(set) weak var editingField: NSTextField?
    private var editingPos: CellPos?
    private var discardEdit = false
    private var moveAfterEdit: (rows: Int, cols: Int)?

    /// Where the view was scrolled before editing a frozen cell (editing scrolls it into the table).
    private var scrollBeforeFrozenEdit: NSPoint?

    // Frozen panes: fixed copies of row 1 / column A drawn over the scrolling table.
    private(set) var freezeFirstRow = UserDefaults.standard.bool(forKey: Defaults.freezeFirstRow)
    private(set) var freezeFirstColumn = UserDefaults.standard.bool(forKey: Defaults.freezeFirstColumn)
    private var rowPane: FrozenPaneView!
    private var columnPane: FrozenPaneView!
    /// Covers the corner above the row numbers, where the header would otherwise show when scrolled.
    private let headerCorner = HeaderCornerView()

    var tableIfLoaded: NSTableView? { isViewLoaded ? table : nil }
    var headerView: GridHeaderView? { table.headerView as? GridHeaderView }

    var boldHeaderRow: Bool { UserDefaults.standard.bool(forKey: Defaults.boldHeaderRow) }
    private var displayRowCount: Int { max(document.grid.rowCount + 1, Self.minDisplayRows) }
    private var displayColumnCount: Int { max(document.grid.columnCount + 1, Self.minDisplayColumns) }

    init(document: CSVDocument) {
        self.document = document
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // MARK: - View setup

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 640))

        table.controller = self
        table.style = .plain
        table.headerView = GridHeaderView(controller: self)
        table.rowHeight = 26
        table.intercellSpacing = .zero
        table.gridStyleMask = []
        table.selectionHighlightStyle = .none
        table.allowsColumnReordering = false
        table.allowsColumnSelection = false
        table.allowsEmptySelection = true
        table.columnAutoresizingStyle = .noColumnAutoresizing
        table.usesAlternatingRowBackgroundColors = false
        table.backgroundColor = .textBackgroundColor
        table.focusRingType = .none
        table.dataSource = self
        table.delegate = self

        scrollView.documentView = table
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        rowRuler = RowHeaderRulerView(scrollView: scrollView, controller: self)
        scrollView.verticalRulerView = rowRuler
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = true
        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollView.contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled(_:)), name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
        NotificationCenter.default.addObserver(self, selector: #selector(clipResized(_:)), name: NSView.frameDidChangeNotification, object: scrollView.contentView)

        // Above the scrolling cells, below the scrollers. The row pane covers the column pane's top.
        columnPane = FrozenPaneView(kind: .column, controller: self)
        rowPane = FrozenPaneView(kind: .row, controller: self)
        scrollView.addSubview(columnPane, positioned: .above, relativeTo: scrollView.contentView)
        scrollView.addSubview(rowPane, positioned: .above, relativeTo: columnPane)
        scrollView.addSubview(headerCorner)

        // The grid sits on a rounded card, inset from the window edges.
        let card = NSBox()
        card.boxType = .custom
        card.cornerRadius = 8
        card.borderWidth = 1
        card.borderColor = .separatorColor
        card.fillColor = .textBackgroundColor
        card.contentViewMargins = NSSize(width: 1, height: 1)
        card.titlePosition = .noTitle
        card.translatesAutoresizingMaskIntoConstraints = false
        let cardContent = NSView()
        cardContent.wantsLayer = true
        cardContent.layer?.cornerRadius = 7
        cardContent.layer?.masksToBounds = true
        card.contentView = cardContent
        cardContent.addSubview(scrollView)

        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        searchField.placeholderString = "Find"
        searchField.controlSize = .small
        searchField.font = .systemFont(ofSize: 11)
        searchField.sendsWholeSearchString = true
        searchField.target = self
        searchField.action = #selector(searchFieldSubmitted(_:))
        searchField.translatesAutoresizingMaskIntoConstraints = false

        let margin: CGFloat = 14
        for v in [card, statusLabel, searchField] as [NSView] { root.addSubview(v) }
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: cardContent.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: cardContent.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: cardContent.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: cardContent.bottomAnchor),

            card.topAnchor.constraint(equalTo: root.topAnchor, constant: margin - 2),
            card.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: margin),
            card.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -margin),
            card.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -36),

            statusLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 4),
            statusLabel.centerYAnchor.constraint(equalTo: root.bottomAnchor, constant: -18),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: searchField.leadingAnchor, constant: -10),

            searchField.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            searchField.centerYAnchor.constraint(equalTo: root.bottomAnchor, constant: -18),
            searchField.widthAnchor.constraint(equalToConstant: 200),
        ])
        view = root

        buildContextMenu()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        document.onGridChange = { [weak self] in self?.gridDidChange() }
        document.onFormatChange = { [weak self] in self?.updateStatus() }
        NotificationCenter.default.addObserver(self, selector: #selector(appearanceChanged(_:)), name: .gridAppearanceChanged, object: nil)

        syncColumns()
        autosizeColumns()
        table.reloadData()
        rowRuler.updateThickness(rowCount: displayRowCount)
        layoutFrozenPanes()
        setSelection(cursor: CellPos(row: 0, col: 0), scroll: false)
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(table)
    }

    private func buildContextMenu() {
        let items: [(String, Selector)?] = [
            ("Cut", #selector(cut(_:))),
            ("Copy", #selector(copy(_:))),
            ("Paste", #selector(paste(_:))),
            ("Clear Contents", #selector(delete(_:))),
            nil,
            ("Insert Row Above", #selector(insertRowAbove(_:))),
            ("Insert Row Below", #selector(insertRowBelow(_:))),
            ("Delete Rows", #selector(deleteRows(_:))),
            nil,
            ("Insert Column Left", #selector(insertColumnLeft(_:))),
            ("Insert Column Right", #selector(insertColumnRight(_:))),
            ("Delete Columns", #selector(deleteColumns(_:))),
        ]
        for item in items {
            if let (title, action) = item {
                contextMenu.addItem(withTitle: title, action: action, keyEquivalent: "")
            } else {
                contextMenu.addItem(.separator())
            }
        }
    }

    static func columnName(_ index: Int) -> String {
        var n = index + 1
        var name = ""
        while n > 0 {
            let r = (n - 1) % 26
            name = String(Character(UnicodeScalar(UInt8(65 + r)))) + name
            n = (n - 1) / 26
        }
        return name
    }

    private static func cellName(_ pos: CellPos) -> String { "\(columnName(pos.col))\(pos.row + 1)" }

    /// Line breaks would make a one-line cell look empty, so show them as a symbol.
    static func displayString(_ value: String) -> String {
        guard value.utf8.contains(where: { $0 == 10 || $0 == 13 }) else { return value }
        return value
            .replacingOccurrences(of: "\r\n", with: " ⏎ ")
            .replacingOccurrences(of: "\n", with: " ⏎ ")
            .replacingOccurrences(of: "\r", with: " ⏎ ")
    }

    // MARK: - Columns

    private func syncColumns() {
        let wanted = displayColumnCount
        while table.tableColumns.count > wanted, let last = table.tableColumns.last {
            table.removeTableColumn(last)
        }
        while table.tableColumns.count < wanted {
            let index = table.tableColumns.count
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(String(index)))
            column.title = Self.columnName(index)
            column.headerCell.alignment = .center
            column.width = Self.defaultColumnWidth
            column.minWidth = 30
            column.maxWidth = 4000
            column.resizingMask = .userResizingMask
            table.addTableColumn(column)
        }
    }

    /// Fits columns to their content (sampling the first rows so large files open quickly).
    private func autosizeColumns() {
        let grid = document.grid
        guard grid.rowCount > 0 else { return }
        let sampleRows = min(grid.rowCount, 300)
        for col in 0..<min(grid.columnCount, table.tableColumns.count) {
            var widest: CGFloat = 0
            for row in 0..<sampleRows {
                let font = (row == 0 && boldHeaderRow) ? headerFont : cellFont
                let text = Self.displayString(grid[row, col]) as NSString
                widest = max(widest, text.size(withAttributes: [.font: font]).width)
                if widest >= 320 { break }
            }
            table.tableColumns[col].width = min(max(widest + 22, 50), 320)
        }
    }

    // MARK: - Data source / delegate

    func numberOfRows(in tableView: NSTableView) -> Int { displayRowCount }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let tableColumn, let col = Int(tableColumn.identifier.rawValue) else { return nil }
        let cell = (tableView.makeView(withIdentifier: GridCellView.reuseIdentifier, owner: nil) as? GridCellView) ?? GridCellView()
        configure(cell, row: row, col: col)
        return cell
    }

    private func configure(_ cell: GridCellView, row: Int, col: Int) {
        guard let field = cell.textField, field !== editingField else { return }
        field.stringValue = Self.displayString(document.grid[row, col])
        field.font = (row == 0 && boldHeaderRow && document.grid.rowCount > 0) ? headerFont : cellFont
        let sel = selection
        cell.isCursor = (row == cursor.row && col == cursor.col)
        cell.isInSelection = !sel.isSingleCell && sel.contains(row: row, col: col) && !cell.isCursor
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { false }

    /// Clicking a column header selects the whole column (shift extends).
    func tableView(_ tableView: NSTableView, didClick tableColumn: NSTableColumn) {
        guard let col = Int(tableColumn.identifier.rawValue) else { return }
        selectColumn(col, extend: NSEvent.modifierFlags.contains(.shift))
    }

    func selectColumn(_ col: Int, extend: Bool) {
        view.window?.makeFirstResponder(table)
        let lastRow = displayRowCount - 1
        setSelection(cursor: CellPos(row: 0, col: col), anchor: CellPos(row: lastRow, col: extend ? anchor.col : col), scroll: false)
    }

    /// Double-clicking a column border fits the column to its content.
    func fitColumnToContent(_ col: Int) {
        guard col >= 0, col < table.tableColumns.count else { return }
        let grid = document.grid
        let column = table.tableColumns[col]
        var widest = (column.title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11)]).width
        for row in 0..<min(grid.rowCount, 20_000) {
            let font = (row == 0 && boldHeaderRow) ? headerFont : cellFont
            widest = max(widest, (Self.displayString(grid[row, col]) as NSString).size(withAttributes: [.font: font]).width)
        }
        column.width = min(max(widest + 24, 40), 1200)
    }

    @objc private func scrolled(_ note: Notification) {
        rowRuler.needsDisplay = true
        rowPane.needsDisplay = true
        columnPane.needsDisplay = true
        if freezeFirstColumn { table.headerView?.needsDisplay = true }
        table.releaseMinimumWidthIfPossible()
    }


    @objc private func clipResized(_ note: Notification) {
        layoutFrozenPanes()
    }

    func tableViewColumnDidResize(_ notification: Notification) {
        layoutFrozenPanes()
    }

    @objc private func appearanceChanged(_ note: Notification) {
        table.reloadData()
        redrawFrozenPanes()
    }

    // MARK: - Frozen panes

    /// The part of the clip view where cells are actually visible, i.e. not under the column
    /// header or the row numbers (the clip view extends beneath both), in `view`'s coordinates.
    func visibleCellArea(in view: NSView) -> NSRect {
        let clip = scrollView.contentView
        var area = view.convert(clip.bounds, from: clip)
        let flipped = view.isFlipped
        if let header = table.headerView, let headerClip = header.superview, !header.isHidden {
            let h = view.convert(headerClip.bounds, from: headerClip)
            if flipped {
                let top = max(area.minY, h.maxY)
                area = NSRect(x: area.minX, y: top, width: area.width, height: max(area.maxY - top, 0))
            } else {
                area.size.height = max(min(area.maxY, h.minY) - area.minY, 0)
            }
        }
        if rowRuler.superview != nil {
            let r = view.convert(rowRuler.bounds, from: rowRuler)
            let left = max(area.minX, r.maxX)
            area = NSRect(x: left, y: area.minY, width: max(area.maxX - left, 0), height: area.height)
        }
        return area
    }

    private func layoutFrozenPanes() {
        guard isViewLoaded, rowPane != nil else { return }
        let area = visibleCellArea(in: scrollView)
        let rowHeight = table.rowHeight
        let firstWidth = table.tableColumns.first?.width ?? 0
        rowPane.frame = NSRect(x: area.minX, y: scrollView.isFlipped ? area.minY : area.maxY - rowHeight,
                               width: area.width, height: rowHeight)
        columnPane.frame = NSRect(x: area.minX, y: area.minY, width: min(firstWidth, area.width), height: area.height)
        if let headerClip = table.headerView?.superview, rowRuler.superview != nil {
            let ruler = scrollView.convert(rowRuler.bounds, from: rowRuler)
            let header = scrollView.convert(headerClip.bounds, from: headerClip)
            headerCorner.frame = NSRect(x: ruler.minX, y: header.minY, width: ruler.width, height: header.height)
        }
        updateFrozenPaneVisibility()
        redrawFrozenPanes()
    }

    /// A pane hides while one of its cells is being edited (the edit happens in the real cell underneath).
    private func updateFrozenPaneVisibility() {
        rowPane.isHidden = !freezeFirstRow || editingPos?.row == 0
        columnPane.isHidden = !freezeFirstColumn || editingPos?.col == 0
    }

    private func redrawFrozenPanes() {
        rowPane?.needsDisplay = true
        columnPane?.needsDisplay = true
        rowRuler?.needsDisplay = true
        table.headerView?.needsDisplay = true
    }

    @objc func toggleFreezeFirstRow(_ sender: Any?) {
        freezeFirstRow.toggle()
        UserDefaults.standard.set(freezeFirstRow, forKey: Defaults.freezeFirstRow)
        layoutFrozenPanes()
        scrollToCursor()
    }

    @objc func toggleFreezeFirstColumn(_ sender: Any?) {
        freezeFirstColumn.toggle()
        UserDefaults.standard.set(freezeFirstColumn, forKey: Defaults.freezeFirstColumn)
        layoutFrozenPanes()
        scrollToCursor()
    }

    /// Like scrollRowToVisible / scrollColumnToVisible, but keeps the cursor out from under the frozen panes.
    private func scrollToCursor() {
        let frozenRowCell = freezeFirstRow && cursor.row == 0
        let frozenColumnCell = freezeFirstColumn && cursor.col == 0
        if !frozenRowCell {
            table.scrollRowToVisible(cursor.row)
            if freezeFirstRow {
                let rowRect = table.rect(ofRow: cursor.row), visible = visibleCellArea(in: table)
                if rowRect.minY < visible.minY + table.rowHeight {
                    scrollTable(by: NSPoint(x: 0, y: rowRect.minY - table.rowHeight - visible.minY))
                }
            }
        }
        if !frozenColumnCell {
            table.scrollColumnToVisible(cursor.col)
            if freezeFirstColumn, let first = table.tableColumns.first {
                let colRect = table.rect(ofColumn: cursor.col), visible = visibleCellArea(in: table)
                if colRect.minX < visible.minX + first.width {
                    scrollTable(by: NSPoint(x: colRect.minX - first.width - visible.minX, y: 0))
                }
            }
        }
    }

    private func scrollTable(by delta: NSPoint) {
        let clip = scrollView.contentView
        var origin = clip.bounds.origin
        origin.x += delta.x
        origin.y += delta.y
        // Scrolling through the document view keeps the column header in step.
        table.scroll(clip.constrainBoundsRect(NSRect(origin: origin, size: clip.bounds.size)).origin)
    }

    // MARK: - Mouse (shared by the table and the frozen panes)

    /// The cell under a point in window coordinates; frozen panes take precedence over the cells beneath them.
    func cellPosition(atWindowPoint windowPoint: NSPoint, clampToBounds: Bool) -> CellPos? {
        let point = table.convert(windowPoint, from: nil)
        var row = table.row(at: point), col = table.column(at: point)
        if clampToBounds {
            if row < 0 { row = point.y < 0 ? 0 : table.numberOfRows - 1 }
            if col < 0 { col = point.x < 0 ? 0 : table.numberOfColumns - 1 }
        }
        func inPane(_ pane: FrozenPaneView) -> Bool {
            !pane.isHidden && pane.bounds.contains(pane.convert(windowPoint, from: nil))
        }
        if inPane(rowPane) { row = 0 }
        if inPane(columnPane) { col = 0 }
        guard row >= 0, col >= 0 else { return nil }
        return CellPos(row: row, col: col)
    }

    func cellMouseDown(_ event: NSEvent) {
        view.window?.makeFirstResponder(table)  // commits an edit in progress
        guard let pos = cellPosition(atWindowPoint: event.locationInWindow, clampToBounds: false) else { return }
        if event.clickCount >= 2 {
            beginEditing(at: pos)
            return
        }
        select(pos, extend: event.modifierFlags.contains(.shift))

        // Drag to extend the selection.
        while let next = view.window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), next.type == .leftMouseDragged {
            table.autoscroll(with: next)
            if let dragged = cellPosition(atWindowPoint: next.locationInWindow, clampToBounds: true) {
                extendSelection(to: dragged)
            }
        }
    }

    func cellMenu(for event: NSEvent) -> NSMenu? {
        view.window?.makeFirstResponder(table)
        if let pos = cellPosition(atWindowPoint: event.locationInWindow, clampToBounds: false) {
            prepareContextMenu(at: pos)
        }
        return contextMenu
    }

    // MARK: - Model changes

    private func gridDidChange() {
        guard isViewLoaded else { return }
        if editingField != nil {
            discardEdit = true
            view.window?.makeFirstResponder(table)
        }
        syncColumns()
        table.reloadData()
        rowRuler.updateThickness(rowCount: displayRowCount)
        layoutFrozenPanes()
        setSelection(cursor: cursor, anchor: anchor, scroll: false)
    }

    // MARK: - Selection

    private func clamp(_ pos: CellPos) -> CellPos {
        CellPos(row: min(max(pos.row, 0), displayRowCount - 1),
                col: min(max(pos.col, 0), displayColumnCount - 1))
    }

    func setSelection(cursor newCursor: CellPos, anchor newAnchor: CellPos? = nil, scroll: Bool = true) {
        cursor = clamp(newCursor)
        anchor = clamp(newAnchor ?? newCursor)
        refreshSelectionDisplay()
        if scroll { scrollToCursor() }
        updateStatus()
    }

    private func refreshSelectionDisplay() {
        let sel = selection
        let cursor = self.cursor
        table.enumerateAvailableRowViews { rowView, row in
            for col in 0..<rowView.numberOfColumns {
                guard let cell = rowView.view(atColumn: col) as? GridCellView else { continue }
                cell.isCursor = (row == cursor.row && col == cursor.col)
                cell.isInSelection = !sel.isSingleCell && sel.contains(row: row, col: col) && !cell.isCursor
            }
        }
        redrawFrozenPanes()
    }

    func select(_ pos: CellPos, extend: Bool) {
        setSelection(cursor: pos, anchor: extend ? anchor : pos)
    }

    func extendSelection(to pos: CellPos) {
        setSelection(cursor: pos, anchor: anchor)
    }

    func selectRows(through row: Int, extend: Bool) {
        let lastCol = displayColumnCount - 1
        let anchorRow = extend ? anchor.row : row
        setSelection(cursor: CellPos(row: row, col: 0), anchor: CellPos(row: anchorRow, col: lastCol), scroll: false)
        table.scrollRowToVisible(row)
    }

    func selectAllCells() {
        let grid = document.grid
        setSelection(cursor: CellPos(row: 0, col: 0),
                     anchor: CellPos(row: max(grid.rowCount - 1, 0), col: max(grid.columnCount - 1, 0)),
                     scroll: false)
    }

    func prepareContextMenu(at pos: CellPos) {
        if !selection.contains(row: pos.row, col: pos.col) { select(pos, extend: false) }
    }

    private func moveCursor(rows dr: Int, cols dc: Int, extend: Bool) {
        let target = CellPos(row: cursor.row + dr, col: cursor.col + dc)
        setSelection(cursor: target, anchor: extend ? anchor : target)
    }

    private func updateStatus() {
        let grid = document.grid
        let sel = selection
        let location = sel.isSingleCell
            ? Self.cellName(cursor)
            : "\(Self.cellName(CellPos(row: sel.rows.lowerBound, col: sel.cols.lowerBound))):\(Self.cellName(CellPos(row: sel.rows.upperBound, col: sel.cols.upperBound)))  (\(sel.rows.count) × \(sel.cols.count))"
        let size = "\(grid.rowCount.formatted()) rows × \(grid.columnCount.formatted()) columns"
        let fmt = "\(document.format.encoding.displayName) · \(document.format.lineEnding.shortName)"
        statusLabel.stringValue = [location, size, fmt].joined(separator: "     ")
    }

    // MARK: - Keyboard

    func handleKeyDown(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let shift = flags.contains(.shift)
        let jump = flags.contains(.command)
        let far = 1_000_000_000
        let pageRows = max(Int(scrollView.contentView.bounds.height / table.rowHeight) - 1, 1)

        if let key = event.specialKey {
            switch key {
            case .upArrow: moveCursor(rows: jump ? -far : -1, cols: 0, extend: shift); return true
            case .downArrow: moveCursor(rows: jump ? lastDataRowOffset() : 1, cols: 0, extend: shift); return true
            case .leftArrow: moveCursor(rows: 0, cols: jump ? -far : -1, extend: shift); return true
            case .rightArrow: moveCursor(rows: 0, cols: jump ? lastDataColOffset() : 1, extend: shift); return true
            case .pageUp: moveCursor(rows: -pageRows, cols: 0, extend: shift); return true
            case .pageDown: moveCursor(rows: pageRows, cols: 0, extend: shift); return true
            case .home: setSelection(cursor: CellPos(row: 0, col: 0)); return true
            case .end: setSelection(cursor: CellPos(row: max(document.grid.rowCount - 1, 0), col: max(document.grid.columnCount - 1, 0))); return true
            case .tab: moveCursor(rows: 0, cols: 1, extend: false); return true
            case .backTab: moveCursor(rows: 0, cols: -1, extend: false); return true
            case .carriageReturn, .enter, .f2: beginEditing(at: cursor); return true
            case .delete, .deleteForward: clearSelection(actionName: "Clear"); return true
            default: break
            }
        }
        if event.keyCode == 53 {  // Escape: collapse the selection to the active cell
            setSelection(cursor: cursor, scroll: false)
            return true
        }
        if flags.contains(.command) || flags.contains(.control) { return false }

        // Any printable key starts editing, replacing the cell (like a spreadsheet).
        guard let scalar = event.characters?.unicodeScalars.first,
              !CharacterSet.controlCharacters.contains(scalar),
              !(0xF700...0xF8FF).contains(scalar.value) else { return false }
        beginEditing(at: cursor, typing: event)
        return true
    }

    /// Cmd-Down / Cmd-Right go to the last row / column that has data.
    private func lastDataRowOffset() -> Int { max(document.grid.rowCount - 1, 0) - cursor.row }
    private func lastDataColOffset() -> Int { max(document.grid.columnCount - 1, 0) - cursor.col }

    // MARK: - Editing

    func beginEditing(at pos: CellPos, typing event: NSEvent? = nil) {
        guard editingField == nil else { return }
        setSelection(cursor: pos)
        let target = cursor
        if (freezeFirstRow && target.row == 0) || (freezeFirstColumn && target.col == 0) {
            // Edit the real cell under the pane: scroll it into view, and scroll back afterwards.
            scrollBeforeFrozenEdit = scrollView.contentView.bounds.origin
            table.scrollRowToVisible(target.row)
            table.scrollColumnToVisible(target.col)
        }
        table.layoutSubtreeIfNeeded()
        guard let cell = table.view(atColumn: cursor.col, row: cursor.row, makeIfNecessary: true) as? GridCellView,
              let field = cell.textField else { return }

        let original = document.grid[cursor.row, cursor.col]
        editingPos = cursor
        editingField = field
        updateFrozenPaneVisibility()
        discardEdit = false
        moveAfterEdit = nil
        fieldEditor.originalText = original

        field.isEditable = true
        field.isSelectable = true
        field.cell?.isScrollable = true
        field.delegate = self
        field.stringValue = event == nil ? original : ""

        guard view.window?.makeFirstResponder(field) == true else {
            endEditingCleanup(field)
            return
        }
        guard let editor = field.currentEditor() as? NSTextView else { return }
        if let event {
            // Goes through the input method, so Japanese input etc. works from the first key.
            editor.keyDown(with: event)
        } else {
            editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard control === editingField else { return false }
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            let up = NSApp.currentEvent?.modifierFlags.contains(.shift) == true
            moveAfterEdit = (up ? -1 : 1, 0)
        case #selector(NSResponder.insertTab(_:)):
            moveAfterEdit = (0, 1)
        case #selector(NSResponder.insertBacktab(_:)):
            moveAfterEdit = (0, -1)
        case #selector(NSResponder.cancelOperation(_:)), #selector(NSResponder.complete(_:)):
            discardEdit = true
        default:
            return false  // e.g. Option-Return inserts a line break inside the cell
        }
        view.window?.makeFirstResponder(table)
        return true
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard let field = obj.object as? NSTextField, field === editingField, let pos = editingPos else { return }
        let newValue = field.stringValue
        let discard = discardEdit
        endEditingCleanup(field)

        if !discard && newValue != document.grid[pos.row, pos.col] {
            document.modify("Edit Cell") { $0.setValue(newValue, row: pos.row, column: pos.col) }
        } else {
            field.stringValue = Self.displayString(document.grid[pos.row, pos.col])
        }
        if let origin = scrollBeforeFrozenEdit {
            scrollBeforeFrozenEdit = nil
            table.scroll(origin)
        }
        if let move = moveAfterEdit {
            moveAfterEdit = nil
            moveCursor(rows: move.rows, cols: move.cols, extend: false)
        }
    }

    private func endEditingCleanup(_ field: NSTextField) {
        editingField = nil
        editingPos = nil
        discardEdit = false
        field.isEditable = false
        field.isSelectable = false
        field.cell?.isScrollable = false
        field.delegate = nil
        updateFrozenPaneVisibility()
        redrawFrozenPanes()
    }

    // MARK: - Clipboard

    /// Selected cells within the data, as rows of strings.
    private func selectedValues() -> [[String]] {
        let grid = document.grid
        let sel = selection
        let lastRow = min(sel.rows.upperBound, grid.rowCount - 1)
        let lastCol = min(sel.cols.upperBound, grid.columnCount - 1)
        guard sel.rows.lowerBound <= lastRow, sel.cols.lowerBound <= lastCol else { return [] }
        return (sel.rows.lowerBound...lastRow).map { r in (sel.cols.lowerBound...lastCol).map { c in grid[r, c] } }
    }

    @objc func copy(_ sender: Any?) {
        let values = selectedValues()
        let text: String
        if values.count == 1 && values[0].count == 1 {
            text = values[0][0]
        } else {
            // Tab-separated, which Numbers, Excel and Google Sheets all paste as cells.
            text = CSV.serialize(values, delimiter: "\t", lineEnding: "\n", endsWithNewline: false)
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    @objc func cut(_ sender: Any?) {
        copy(sender)
        clearSelection(actionName: "Cut")
    }

    @objc func paste(_ sender: Any?) {
        guard let text = NSPasteboard.general.string(forType: .string) else { NSSound.beep(); return }
        let block: [[String]]
        if text.contains("\t") || text.contains(where: \.isNewline) {
            block = CSV.parse(text, delimiter: UInt8(ascii: "\t"))
        } else {
            block = [[text]]
        }
        guard !block.isEmpty else { return }

        let sel = selection
        let top = sel.rows.lowerBound, left = sel.cols.lowerBound
        if block.count == 1 && block[0].count == 1 && !sel.isSingleCell {
            // One value pasted into a range fills the range.
            let value = block[0][0]
            let lastRow = min(sel.rows.upperBound, displayRowCount - 1)
            document.modify("Paste") { grid in
                for r in top...lastRow { for c in sel.cols { grid.setValue(value, row: r, column: c) } }
            }
            return
        }
        document.modify("Paste") { grid in
            for (i, row) in block.enumerated() {
                for (j, value) in row.enumerated() { grid.setValue(value, row: top + i, column: left + j) }
            }
        }
        let width = block.map(\.count).max() ?? 1
        setSelection(cursor: CellPos(row: top, col: left),
                     anchor: CellPos(row: top + block.count - 1, col: left + width - 1))
    }

    @objc func delete(_ sender: Any?) {
        clearSelection(actionName: "Clear")
    }

    private func clearSelection(actionName: String) {
        let sel = selection
        document.modify(actionName) { grid in
            let lastRow = min(sel.rows.upperBound, grid.rowCount - 1)
            let lastCol = min(sel.cols.upperBound, grid.columnCount - 1)
            guard sel.rows.lowerBound <= lastRow, sel.cols.lowerBound <= lastCol else { return }
            for r in sel.rows.lowerBound...lastRow {
                for c in sel.cols.lowerBound...lastCol { grid.setValue("", row: r, column: c) }
            }
        }
    }

    // MARK: - Rows and columns

    @objc func insertRowAbove(_ sender: Any?) {
        let row = selection.rows.lowerBound
        document.modify("Insert Row") { $0.insertRows(at: min(row, $0.rowCount)) }
        setSelection(cursor: CellPos(row: row, col: cursor.col))
    }

    @objc func insertRowBelow(_ sender: Any?) {
        let row = selection.rows.upperBound + 1
        document.modify("Insert Row") { $0.insertRows(at: min(row, $0.rowCount)) }
        setSelection(cursor: CellPos(row: row, col: cursor.col))
    }

    @objc func deleteRows(_ sender: Any?) {
        let rows = selection.rows
        let name = rows.count == 1 ? "Delete Row" : "Delete Rows"
        document.modify(name) { $0.removeRows(in: rows) }
        setSelection(cursor: CellPos(row: rows.lowerBound, col: cursor.col))
    }

    @objc func insertColumnLeft(_ sender: Any?) {
        let col = selection.cols.lowerBound
        document.modify("Insert Column") { $0.insertColumns(at: min(col, $0.columnCount)) }
        setSelection(cursor: CellPos(row: cursor.row, col: col))
    }

    @objc func insertColumnRight(_ sender: Any?) {
        let col = selection.cols.upperBound + 1
        document.modify("Insert Column") { $0.insertColumns(at: min(col, $0.columnCount)) }
        setSelection(cursor: CellPos(row: cursor.row, col: col))
    }

    @objc func deleteColumns(_ sender: Any?) {
        let cols = selection.cols
        let name = cols.count == 1 ? "Delete Column" : "Delete Columns"
        document.modify(name) { $0.removeColumns(in: cols) }
        setSelection(cursor: CellPos(row: cursor.row, col: cols.lowerBound))
    }

    @objc func editSelectedCell(_ sender: Any?) {
        beginEditing(at: cursor)
    }

    @objc func toggleBoldHeaderRow(_ sender: Any?) {
        UserDefaults.standard.set(!boldHeaderRow, forKey: Defaults.boldHeaderRow)
        NotificationCenter.default.post(name: .gridAppearanceChanged, object: nil)
    }

    // MARK: - Find

    @objc func showFind(_ sender: Any?) {
        view.window?.makeFirstResponder(searchField)
    }

    @objc func findNext(_ sender: Any?) { find(forward: true) }
    @objc func findPrevious(_ sender: Any?) { find(forward: false) }

    @objc private func searchFieldSubmitted(_ sender: NSSearchField) {
        guard !sender.stringValue.isEmpty else { return }
        let backwards = NSApp.currentEvent?.modifierFlags.contains(.shift) == true
        find(forward: !backwards)
    }

    private func find(forward: Bool) {
        let query = searchField.stringValue
        let grid = document.grid
        let total = grid.rowCount * grid.columnCount
        guard !query.isEmpty, total > 0 else { NSSound.beep(); return }

        let start = min(cursor.row, grid.rowCount - 1) * grid.columnCount + min(cursor.col, grid.columnCount - 1)
        for step in 1...total {
            let index = ((start + (forward ? step : -step)) % total + total) % total
            let pos = CellPos(row: index / grid.columnCount, col: index % grid.columnCount)
            if grid[pos.row, pos.col].range(of: query, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) != nil {
                setSelection(cursor: pos)
                return
            }
        }
        NSSound.beep()
    }

    // MARK: - Menu validation

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let editing = editingField != nil
        switch item.action {
        case #selector(toggleBoldHeaderRow(_:)):
            item.state = boldHeaderRow ? .on : .off
            return true
        case #selector(toggleFreezeFirstRow(_:)):
            item.state = freezeFirstRow ? .on : .off
            return !editing
        case #selector(toggleFreezeFirstColumn(_:)):
            item.state = freezeFirstColumn ? .on : .off
            return !editing
        case #selector(showFind(_:)):
            return true
        case #selector(findNext(_:)), #selector(findPrevious(_:)):
            return !searchField.stringValue.isEmpty
        case #selector(paste(_:)):
            return !editing && NSPasteboard.general.string(forType: .string) != nil
        case #selector(deleteRows(_:)):
            item.title = selection.rows.count == 1 ? "Delete Row" : "Delete Rows"
            return !editing && selection.rows.lowerBound < document.grid.rowCount
        case #selector(deleteColumns(_:)):
            item.title = selection.cols.count == 1 ? "Delete Column" : "Delete Columns"
            return !editing && selection.cols.lowerBound < document.grid.columnCount
        default:
            // Disabled while typing in a cell, so Option-arrow shortcuts reach the text instead.
            return !editing
        }
    }
}
