import AppKit
import SwiftUI

@main
struct CapsuleApp: App {
    @StateObject private var model: AppModel
    @NSApplicationDelegateAdaptor(CapsuleAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppPreferenceKeys.appearanceMode)
    private var appearanceRawValue = AppearanceMode.system.rawValue
    @AppStorage(AppPreferenceKeys.language)
    private var languageRawValue = AppLanguage.system.rawValue
    private let galleryFixture = DesignSystemGalleryFixture.current
    private let remoteDockerFixtureEnabled: Bool
    private let remoteDockerFixtureAppearance: AppearanceMode
    private let remoteDockerFixtureLanguage: AppLanguage

    @MainActor
    init() {
        let environment = ProcessInfo.processInfo.environment
        let enabled = environment[
            "CAPSULE_REMOTE_DOCKER_UI_FIXTURE"
        ] == "1"
        let appModel = AppModel(autoReload: !enabled)
        if enabled {
            RemoteDockerUIFixture.applyIfEnabled(to: appModel)
        }
        _model = StateObject(wrappedValue: appModel)
        remoteDockerFixtureEnabled = enabled
        remoteDockerFixtureAppearance = AppearanceMode(
            storedValue: environment["CAPSULE_REMOTE_DOCKER_UI_THEME"]
                ?? AppearanceMode.dark.rawValue
        )
        remoteDockerFixtureLanguage = AppLanguage(
            storedValue: environment["CAPSULE_REMOTE_DOCKER_UI_LANGUAGE"]
                ?? AppLanguage.english.rawValue
        )
    }

    var body: some Scene {
        WindowGroup {
            CapsuleThemeHost {
                if galleryFixture.isEnabled {
                    ComponentGallery()
                        .dynamicTypeSize(galleryFixture.dynamicTypeSize)
                } else {
                    WorkspaceView(model: model)
                }
            }
                .frame(
                    minWidth: 760,
                    minHeight: 480
                )
                .preferredColorScheme(
                    remoteDockerFixtureEnabled
                        ? remoteDockerFixtureAppearance.preferredColorScheme
                        : appearanceMode.preferredColorScheme
                )
                .environment(
                    \.locale,
                    remoteDockerFixtureEnabled
                        ? remoteDockerFixtureLanguage.locale
                        : language.locale
                )
                .task(id: scenePhase) {
                    if !remoteDockerFixtureEnabled {
                        await model.handleScenePhase(scenePhase)
                    }
                }
                .onAppear {
                    appDelegate.model = model
                    galleryFixture.applyWindowSizeIfNeeded()
                }
        }
        .defaultSize(
            width: galleryFixture.defaultWidth,
            height: galleryFixture.defaultHeight
        )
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
                Button(
                    copy(
                        model.destination == .localRuntime
                            ? "shell.command.refreshLocalRuntime"
                            : "shell.command.refreshHost"
                    )
                ) {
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

                Button(copy("shell.command.searchHosts")) {
                    model.shellCommand = nil
                    Task { @MainActor in
                        await Task.yield()
                        model.shellCommand = .focusHostSearch
                    }
                }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(
                    model.destination != .allHosts
                        && model.destination != .unhealthy
                )

                Button(copy("shell.command.showLocalRuntime")) {
                    model.destination = .localRuntime
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])

                Button(copy("shell.command.cancelCurrent")) {
                    Task { await model.cancelCurrentOperation() }
                }
                .keyboardShortcut(".", modifiers: .command)
                .disabled(
                    model.activeRemoteCommandRequest == nil
                        && model.activeRemoteDockerRequest == nil
                        && model.localRuntimeOperationTask == nil
                        && model.localRuntimeResourceTask == nil
                        && model.localRuntimeLogTask == nil
                )
            }
        }
    }

    private var appearanceMode: AppearanceMode {
        AppearanceMode(storedValue: appearanceRawValue)
    }

    private var language: AppLanguage {
        AppLanguage(storedValue: languageRawValue)
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: language.locale)
    }

}

struct DesignSystemGalleryFixture {
    let isEnabled: Bool
    let hasExplicitWindowSize: Bool
    let defaultWidth: CGFloat
    let defaultHeight: CGFloat
    let dynamicTypeSize: DynamicTypeSize

    static let current = DesignSystemGalleryFixture(
        environment: ProcessInfo.processInfo.environment
    )

    init(environment: [String: String]) {
        isEnabled = environment["CAPSULE_DESIGN_SYSTEM_GALLERY_FIXTURE"] == "1"
        let widthKey = isEnabled
            ? "CAPSULE_DESIGN_SYSTEM_GALLERY_WIDTH"
            : "CAPSULE_WINDOW_WIDTH"
        let heightKey = isEnabled
            ? "CAPSULE_DESIGN_SYSTEM_GALLERY_HEIGHT"
            : "CAPSULE_WINDOW_HEIGHT"
        hasExplicitWindowSize = environment[widthKey] != nil
            || environment[heightKey] != nil
        defaultWidth = Self.dimension(
            environment[widthKey],
            fallback: isEnabled ? 760 : 1_220,
            minimum: 760
        )
        defaultHeight = Self.dimension(
            environment[heightKey],
            fallback: isEnabled ? 600 : 760,
            minimum: 480
        )
        dynamicTypeSize = environment[
            "CAPSULE_DESIGN_SYSTEM_GALLERY_TEXT_SCALE"
        ] == "200" ? .accessibility1 : .large
    }

    @MainActor
    func applyWindowSizeIfNeeded() {
        guard hasExplicitWindowSize else { return }
        Task { @MainActor in
            await Task.yield()
            guard let window = NSApp.windows.first(where: { $0.canBecomeKey }) else {
                return
            }
            var frame = window.frame
            frame.origin.y += frame.height - defaultHeight
            frame.size = NSSize(width: defaultWidth, height: defaultHeight)
            window.setFrame(frame, display: true)
        }
    }

    private static func dimension(
        _ storedValue: String?,
        fallback: CGFloat,
        minimum: CGFloat
    ) -> CGFloat {
        guard let storedValue,
              let value = Double(storedValue),
              value.isFinite else {
            return fallback
        }
        return max(CGFloat(value), minimum)
    }
}

enum Theme {
    static let canvas = dynamic(\.appBackground)
    static let sidebar = dynamic(\.sidebarBackground)
    static let panel = dynamic(\.panelBackground)
    static let elevated = dynamic(\.raisedBackground)
    static let border = dynamic(\.defaultBorder)
    static let primaryText = dynamic(\.primaryText)
    static let accent = dynamic(\.accent)
    static let warning = dynamic(\.warning)
    static let danger = dynamic(\.danger)
    static let info = dynamic(\.info)
    static let focus = dynamic(\.focus)

    private static func dynamic(
        _ keyPath: KeyPath<CapsulePalette, CapsuleColorValue>
    ) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let palette = switch appearance.bestMatch(from: [
                .accessibilityHighContrastDarkAqua,
                .accessibilityHighContrastAqua,
                .darkAqua,
                .aqua
            ]) {
            case .accessibilityHighContrastDarkAqua:
                CapsulePalette.darkHighContrast
            case .accessibilityHighContrastAqua:
                CapsulePalette.lightHighContrast
            case .darkAqua:
                CapsulePalette.dark
            default:
                CapsulePalette.light
            }
            let value = palette[keyPath: keyPath]
            return NSColor(
                calibratedRed: value.red,
                green: value.green,
                blue: value.blue,
                alpha: value.alpha
            )
        })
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
