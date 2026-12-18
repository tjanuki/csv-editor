import AppKit

/// Lets the column header manage the pointer near column borders, including the few points
/// just outside the header where the resize cursor stays on (see GridHeaderView.stickiness).
final class GridWindow: NSWindow {
    weak var gridHeader: GridHeaderView?

    override func sendEvent(_ event: NSEvent) {
        // A press in the sticky margin just outside the header, while the resize cursor shows, resizes.
        if event.type == .leftMouseDown, let header = gridHeader, header.hotColumn != nil,
           !header.visibleRect.contains(header.convert(event.locationInWindow, from: nil)) {
            header.mouseDown(with: event)
            return
        }
        super.sendEvent(event)
        switch event.type {
        case .mouseMoved, .mouseEntered, .mouseExited, .leftMouseUp, .scrollWheel:
            gridHeader?.updateCursor(atWindowPoint: mouseLocationOutsideOfEventStream)
        default:
            break
        }
    }
}

final class GridWindowController: NSWindowController, NSWindowDelegate {
    private let gridController: GridViewController

    init(document: CSVDocument) {
        gridController = GridViewController(document: document)
        let window = GridWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1000, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.contentViewController = gridController
        window.gridHeader = gridController.headerView
        window.setContentSize(NSSize(width: 1000, height: 640))
        window.minSize = NSSize(width: 420, height: 240)
        super.init(window: window)
        window.delegate = self
        shouldCascadeWindows = true
        window.center()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Cells are edited with our own field editor, so that Undo while typing only
    /// reverts the cell instead of undoing earlier changes to the table.
    func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? {
        if let field = client as? NSTextField, field.superview is GridCellView {
            return gridController.fieldEditor
        }
        return nil
    }
}
