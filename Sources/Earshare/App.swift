import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidBecomeActive(_ notification: Notification) { Model.shared.refresh() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ notification: Notification) { Model.shared.stop() }
}

@main
struct EarshareApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = Model.shared

    var body: some Scene {
        Window("Earshare", id: "main") {
            ContentView(model: model)
        }
        .windowResizability(.contentSize)

        MenuBarExtra {
            ContentView(model: model, inMenuBar: true)
        } label: {
            Image(systemName: model.state == .sharing ? "headphones.circle.fill" : "headphones")
                .accessibilityLabel(model.state == .sharing ? "Earshare, sharing" : "Earshare")
        }
        .menuBarExtraStyle(.window)
    }
}
