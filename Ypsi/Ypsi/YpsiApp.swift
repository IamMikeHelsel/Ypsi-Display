import AppKit
import SwiftUI

@main
struct YpsiApp: App {
    @NSApplicationDelegateAdaptor(YpsiApplicationDelegate.self) private var delegate
    @StateObject private var workspace: DisplayWorkspace
    @Environment(\.openWindow) private var openWindow
    @State private var page = WorkspacePage.display
    private let isRunningTests: Bool

    init() {
        let testing = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        isRunningTests = testing
        _workspace = StateObject(
            wrappedValue: DisplayWorkspace(enableIntegrations: !testing, loadDisplays: !testing))
    }

    var body: some Scene {
        Window("Ypsi", id: "workspace") {
            if !isRunningTests {
                ContentView(workspace: workspace, page: $page)
                    .onAppear { delegate.connect(workspace, openWindow: openWindow) }
            }
        }
        .defaultSize(width: 854, height: 760)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    page = .settings
                    delegate.showWorkspace()
                }.keyboardShortcut(",")
            }
        }

        MenuBarExtra {
            if !isRunningTests {
                QuickControls(workspace: workspace, page: $page)
                    .onAppear { delegate.connect(workspace, openWindow: openWindow) }
            }
        } label: {
            Label("Ypsi", systemImage: "display")
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class YpsiApplicationDelegate: NSObject, NSApplicationDelegate {
    weak var workspace: DisplayWorkspace?
    private var openWindow: OpenWindowAction?

    func connect(_ workspace: DisplayWorkspace, openWindow: OpenWindowAction) {
        self.workspace = workspace
        self.openWindow = openWindow
        workspace.onShortcutPreview = { [weak self] in self?.showWorkspace() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool)
        -> Bool
    {
        showWorkspace()
        return false
    }

    func showWorkspace() {
        NSApp.activate(ignoringOtherApps: true)
        openWindow?(id: "workspace")
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if workspace?.prepareForTermination() == false {
            showWorkspace()
            return .terminateCancel
        }
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        workspace?.shutdown()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
