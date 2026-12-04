import SwiftUI

@main
struct ZapretApp: App {
    @StateObject private var engine = EngineController()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(engine)
                .frame(minWidth: 340, idealWidth: 360, maxWidth: 420,
                       minHeight: 420, idealHeight: 460, maxHeight: 560)
                .task {
                    if CommandLine.arguments.contains("--start") {
                        await engine.setEnabled(true)
                    }
                }
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)

        MenuBarExtra {
            MenuBarView()
                .environmentObject(engine)
        } label: {
            Image(systemName: engine.isRunning ? "shield.checkered" : "shield")
        }
    }
}
