import AppKit
import CSVCore

/// One open .csv file. Info.plist names this class (NSDocumentClass = CSVDocument) for the
/// public.comma-separated-values-text type, which is the only type the app reads or writes.
@objc(CSVDocument)
final class CSVDocument: NSDocument {
    private(set) var grid = Grid()
    private(set) var format = CSVFormat()

    /// Set by the grid view controller to refresh itself after any change (edits, undo, revert).
    var onGridChange: (() -> Void)?
    var onFormatChange: (() -> Void)?

    // Classic Save semantics: Cmd-S writes the file, closing asks about unsaved changes.
    // (Autosave-in-place would silently rewrite data files while you edit.)
    override class var autosavesInPlace: Bool { false }

    override func makeWindowControllers() {
        addWindowController(GridWindowController(document: self))
    }

    override func read(from data: Data, ofType typeName: String) throws {
        let (rows, format) = try CSVFile.decode(data)
        self.grid = Grid(rows: rows)
        self.format = format
        onGridChange?()
        onFormatChange?()
    }

    override func data(ofType typeName: String) throws -> Data {
        try CSVFile.encode(grid.rows, format: format)
    }

    // MARK: Undoable changes

    /// Applies `body` to a copy of the grid; registers one undo step if anything changed.
    @discardableResult
    func modify(_ actionName: String, _ body: (inout Grid) -> Void) -> Bool {
        var updated = grid
        body(&updated)
        guard updated != grid else { return false }
        replaceGrid(with: updated, actionName: actionName)
        return true
    }

    private func replaceGrid(with newGrid: Grid, actionName: String) {
        let old = grid
        grid = newGrid
        undoManager?.registerUndo(withTarget: self) { $0.replaceGrid(with: old, actionName: actionName) }
        undoManager?.setActionName(actionName)
        onGridChange?()
    }

    private func replaceFormat(with newFormat: CSVFormat, actionName: String) {
        guard newFormat != format else { return }
        let old = format
        format = newFormat
        undoManager?.registerUndo(withTarget: self) { $0.replaceFormat(with: old, actionName: actionName) }
        undoManager?.setActionName(actionName)
        onFormatChange?()
    }

    // MARK: Format menu

    @objc func setTextEncoding(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let encoding = CSVTextEncoding(rawValue: raw) else { return }
        var f = format
        f.encoding = encoding
        replaceFormat(with: f, actionName: "Change Text Encoding")
    }

    @objc func setLineEnding(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let ending = CSVLineEnding(rawValue: raw) else { return }
        var f = format
        f.lineEnding = ending
        replaceFormat(with: f, actionName: "Change Line Endings")
    }

    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(setTextEncoding(_:)):
            item.state = (item.representedObject as? String) == format.encoding.rawValue ? .on : .off
            return true
        case #selector(setLineEnding(_:)):
            item.state = (item.representedObject as? String) == format.lineEnding.rawValue ? .on : .off
            return true
        default:
            return super.validateMenuItem(item)
        }
    }
}
