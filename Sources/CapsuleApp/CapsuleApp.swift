import SwiftUI

@main
struct CapsuleApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            WorkspaceView(model: model)
                .frame(minWidth: 900, minHeight: 620)
                .preferredColorScheme(model.document.settings.preferDarkAppearance ? .dark : nil)
                .task(id: scenePhase) {
                    await model.handleScenePhase(scenePhase)
                }
        }
        .defaultSize(width: 1_220, height: 760)
        .commands {
            CommandGroup(after: .sidebar) {
                Button("Refresh Current Host") {
                    Task { await model.refreshSelectedHost() }
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(model.selectedHost == nil)
            }
        }
    }
}
