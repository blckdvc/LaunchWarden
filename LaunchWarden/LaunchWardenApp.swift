import SwiftUI

@main
struct LaunchWardenApp: App {
    @State private var store = StartupStore()
    @State private var monitor = ProcessMonitor()
    @State private var updater = Updater()
    @AppStorage(UIZoom.key) private var zoom = 1.0
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
                .environment(monitor)
                .environment(updater)
                .uiZoom(zoom)
                .background { ZoomShortcutCatcher() }
                .sheet(isPresented: Binding(get: { updater.showSheet }, set: { updater.showSheet = $0 })) {
                    UpdateSheet().environment(updater)
                }
                .task { updater.checkOnLaunchIfNeeded() }
                .frame(minWidth: 1000, minHeight: 600)
                .background { WindowFrameAutosave(name: "LaunchWardenMain") }
        }
        .defaultSize(width: 1280, height: 800)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About LaunchWarden") { openWindow(id: "about") }
            }
            CommandGroup(after: .toolbar) {
                Button("Refresh") { Task { await store.refresh() } }
                    .keyboardShortcut("r")
            }
            ZoomCommands()
            UpdateCommands(updater: updater, store: store)
        }

        Window("About LaunchWarden", id: "about") {
            AboutView()
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .restorationBehavior(.disabled)
    }
}
