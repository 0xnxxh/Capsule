import AppKit
import SwiftUI

@main
struct CapsuleApp: App {
    @StateObject private var model = AppModel()
    @NSApplicationDelegateAdaptor(CapsuleAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            WorkspaceView(model: model)
                .frame(minWidth: 900, minHeight: 620)
                .preferredColorScheme(model.document.settings.preferDarkAppearance ? .dark : nil)
                .task(id: scenePhase) {
                    await model.handleScenePhase(scenePhase)
                }
                .onAppear { appDelegate.model = model }
        }
        .defaultSize(width: 1_220, height: 760)
        .commands {
            CommandGroup(replacing: .appTermination) {
                Button("Quit Capsule") {
                    Task {
                        await model.prepareForTermination()
                        NSApp.terminate(nil)
                    }
                }
                .keyboardShortcut("q", modifiers: .command)
            }
            CommandGroup(after: .sidebar) {
                Button(model.destination == .localRuntime ? "Refresh Local Runtime" : "Refresh Current Host") {
                    Task {
                        if model.destination == .localRuntime {
                            await model.refreshLocalRuntime()
                        } else {
                            await model.refreshSelectedHost()
                        }
                    }
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(model.destination != .localRuntime && model.selectedHost == nil)

                Button("Show Local Runtime") {
                    model.destination = .localRuntime
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])

                Button("Cancel Local Runtime Operation") {
                    Task { await model.cancelLocalRuntimeResources() }
                }
                .keyboardShortcut(".", modifiers: .command)
                .disabled(
                    model.destination != .localRuntime
                        || (model.localRuntimeResourceTask == nil
                            && model.localRuntimeLogTask == nil)
                )
            }
        }
    }

}

@MainActor
final class CapsuleAppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?
    private var terminationReplyPending = false

    func applicationShouldTerminate(
        _ sender: NSApplication
    ) -> NSApplication.TerminateReply {
        let terminalIsActive = model?.terminalPresentation != nil
        let remoteCommandIsActive = model?.activeRemoteCommandRequest != nil
        let remoteDockerIsActive = model?.activeRemoteDockerRequest != nil
        let localRuntimeIsActive = model?.localRuntimeOperationTask != nil
            || model?.localRuntimeResourceTask != nil
            || model?.localRuntimeLogTask != nil
        guard terminalIsActive || remoteCommandIsActive || remoteDockerIsActive
                || localRuntimeIsActive else {
            return .terminateNow
        }
        guard !terminationReplyPending else { return .terminateLater }
        guard let model else { return .terminateNow }
        terminationReplyPending = true
        Task.detached(priority: .userInitiated) { [weak self, weak sender] in
            await model.prepareForTermination()
            await MainActor.run {
                self?.terminationReplyPending = false
                sender?.reply(toApplicationShouldTerminate: true)
            }
        }
        return .terminateLater
    }
}
