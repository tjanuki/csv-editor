import AppKit
import CSVCore
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [Defaults.boldHeaderRow: true])
        NSApp.mainMenu = MainMenu.build(appDelegate: self)
    }

    /// Asks macOS to open .csv files with this app instead of Numbers.
    @objc func makeDefaultCSVApp(_ sender: Any?) {
        guard Bundle.main.bundleIdentifier != nil else {
            showAlert("Run the bundled app (CSV Editor.app) to set it as the default.", info: nil)
            return
        }
        NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: .commaSeparatedText) { error in
            DispatchQueue.main.async {
                if let error {
                    self.showAlert("Couldn't make CSV Editor the default app for CSV files.", info: error.localizedDescription)
                } else {
                    self.showAlert("CSV Editor now opens .csv files.", info: "Double-click any .csv file in Finder to open it here.")
                }
            }
        }
    }

    private func showAlert(_ message: String, info: String?) {
        let alert = NSAlert()
        alert.messageText = message
        if let info { alert.informativeText = info }
        alert.runModal()
    }
}

enum MainMenu {
    static func build(appDelegate: AppDelegate) -> NSMenu {
        let main = NSMenu()
        let appName = "CSV Editor"

        // App
        let app = submenu(appName, in: main)
        app.addItem(withTitle: "About \(appName)", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        let makeDefault = app.addItem(withTitle: "Make Default App for CSV Files", action: #selector(AppDelegate.makeDefaultCSVApp(_:)), keyEquivalent: "")
        makeDefault.target = appDelegate
        app.addItem(.separator())
        let services = app.addItem(withTitle: "Services", action: nil, keyEquivalent: "")
        services.submenu = NSMenu()
        NSApp.servicesMenu = services.submenu
        app.addItem(.separator())
        app.addItem(withTitle: "Hide \(appName)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
            .keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Quit \(appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        // File
        let file = submenu("File", in: main)
        file.addItem(withTitle: "New", action: #selector(NSDocumentController.newDocument(_:)), keyEquivalent: "n")
        file.addItem(withTitle: "Open…", action: #selector(NSDocumentController.openDocument(_:)), keyEquivalent: "o")
        let recent = file.addItem(withTitle: "Open Recent", action: nil, keyEquivalent: "")
        let recentMenu = NSMenu(title: "Open Recent")
        recentMenu.addItem(withTitle: "Clear Menu", action: #selector(NSDocumentController.clearRecentDocuments(_:)), keyEquivalent: "")
        recent.submenu = recentMenu
        file.addItem(.separator())
        file.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        file.addItem(withTitle: "Save", action: #selector(NSDocument.save(_:)), keyEquivalent: "s")
        file.addItem(withTitle: "Save As…", action: #selector(NSDocument.saveAs(_:)), keyEquivalent: "S")
        file.addItem(withTitle: "Revert to Saved", action: #selector(NSDocument.revertToSaved(_:)), keyEquivalent: "")

        // Edit
        let edit = submenu("Edit", in: main)
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Delete", action: #selector(NSText.delete(_:)), keyEquivalent: "")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(.separator())
        let find = edit.addItem(withTitle: "Find", action: nil, keyEquivalent: "")
        let findMenu = NSMenu(title: "Find")
        findMenu.addItem(withTitle: "Find…", action: #selector(GridViewController.showFind(_:)), keyEquivalent: "f")
        findMenu.addItem(withTitle: "Find Next", action: #selector(GridViewController.findNext(_:)), keyEquivalent: "g")
        findMenu.addItem(withTitle: "Find Previous", action: #selector(GridViewController.findPrevious(_:)), keyEquivalent: "G")
        find.submenu = findMenu

        // Table
        let table = submenu("Table", in: main)
        let arrow = { (key: Int) in String(Character(UnicodeScalar(key)!)) }
        table.addItem(withTitle: "Insert Row Above", action: #selector(GridViewController.insertRowAbove(_:)), keyEquivalent: arrow(NSUpArrowFunctionKey))
            .keyEquivalentModifierMask = [.option]
        table.addItem(withTitle: "Insert Row Below", action: #selector(GridViewController.insertRowBelow(_:)), keyEquivalent: arrow(NSDownArrowFunctionKey))
            .keyEquivalentModifierMask = [.option]
        table.addItem(withTitle: "Insert Column Left", action: #selector(GridViewController.insertColumnLeft(_:)), keyEquivalent: arrow(NSLeftArrowFunctionKey))
            .keyEquivalentModifierMask = [.option]
        table.addItem(withTitle: "Insert Column Right", action: #selector(GridViewController.insertColumnRight(_:)), keyEquivalent: arrow(NSRightArrowFunctionKey))
            .keyEquivalentModifierMask = [.option]
        table.addItem(.separator())
        table.addItem(withTitle: "Delete Row", action: #selector(GridViewController.deleteRows(_:)), keyEquivalent: "")
        table.addItem(withTitle: "Delete Column", action: #selector(GridViewController.deleteColumns(_:)), keyEquivalent: "")
        table.addItem(.separator())
        table.addItem(withTitle: "Edit Cell", action: #selector(GridViewController.editSelectedCell(_:)), keyEquivalent: "i")
            .keyEquivalentModifierMask = [.control]

        // Format
        let format = submenu("Format", in: main)
        let encodingItem = format.addItem(withTitle: "Text Encoding", action: nil, keyEquivalent: "")
        let encodingMenu = NSMenu(title: "Text Encoding")
        for encoding in CSVTextEncoding.allCases {
            let item = encodingMenu.addItem(withTitle: encoding.displayName, action: #selector(CSVDocument.setTextEncoding(_:)), keyEquivalent: "")
            item.representedObject = encoding.rawValue
        }
        encodingItem.submenu = encodingMenu
        let endingItem = format.addItem(withTitle: "Line Endings", action: nil, keyEquivalent: "")
        let endingMenu = NSMenu(title: "Line Endings")
        for ending in CSVLineEnding.allCases {
            let item = endingMenu.addItem(withTitle: ending.displayName, action: #selector(CSVDocument.setLineEnding(_:)), keyEquivalent: "")
            item.representedObject = ending.rawValue
        }
        endingItem.submenu = endingMenu

        // View
        let view = submenu("View", in: main)
        view.addItem(withTitle: "Freeze First Row", action: #selector(GridViewController.toggleFreezeFirstRow(_:)), keyEquivalent: "")
        view.addItem(withTitle: "Freeze First Column", action: #selector(GridViewController.toggleFreezeFirstColumn(_:)), keyEquivalent: "")
        view.addItem(.separator())
        view.addItem(withTitle: "Bold First Row", action: #selector(GridViewController.toggleBoldHeaderRow(_:)), keyEquivalent: "")
        view.addItem(.separator())
        view.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
            .keyEquivalentModifierMask = [.command, .control]

        // Window
        let window = submenu("Window", in: main)
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        window.addItem(.separator())
        window.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        NSApp.windowsMenu = window

        return main
    }

    private static func submenu(_ title: String, in main: NSMenu) -> NSMenu {
        let item = main.addItem(withTitle: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        item.submenu = menu
        return menu
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
