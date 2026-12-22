import AppKit
import SwiftUI

private final class PopupWindowController {
    private var window: NSWindow?

    func show(viewModel: ImporterViewModel) {
        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let contentView = MenuBarContentView(viewModel: viewModel)
        let hosting = NSHostingController(rootView: contentView)
        let win = NSWindow(contentViewController: hosting)
        win.title = "SDImporter 匯入"
        win.styleMask = [.titled, .closable, .miniaturizable]
        win.isReleasedWhenClosed = false
        win.center()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = win
    }
}

@main
struct SDImporterApp: App {
    @StateObject private var viewModel: ImporterViewModel
    private let popupController = PopupWindowController()

    init() {
        let vm = ImporterViewModel()
        let controller = popupController
        vm.onRequestOpenPopup = { [weak vm] in
            guard let vm else { return }
            controller.show(viewModel: vm)
        }
        _viewModel = StateObject(wrappedValue: vm)
    }

    var body: some Scene {
        MenuBarExtra("SDImporter", systemImage: "sdcard.fill") {
            MenuBarContentView(viewModel: viewModel)
        }
        .menuBarExtraStyle(.window)

        Window("SDImporter 設定", id: "settings") {
            SettingsView(viewModel: viewModel)
        }
        .windowResizability(.contentSize)
    }
}
