import AppKit
import Sparkle
import SwiftUI

@main
struct CapsuleApp: App {
    @State private var model: AppModel
    @NSApplicationDelegateAdaptor(CapsuleAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppPreferenceKeys.appearanceMode)
    private var appearanceRawValue = AppearanceMode.system.rawValue
    @AppStorage(AppPreferenceKeys.language)
    private var languageRawValue = AppLanguage.system.rawValue
    private let galleryFixture = DesignSystemGalleryFixture.current
    private let visualFixture: VisualUIFixtureConfiguration

    @MainActor
    init() {
        let environment = ProcessInfo.processInfo.environment
        let fixture = VisualUIFixtureConfiguration(environment: environment)
        let appModel = AppModel(autoReload: !fixture.isEnabled)
        if fixture.kind == .remoteDocker {
            RemoteDockerUIFixture.applyIfEnabled(
                to: appModel,
                environment: environment
            )
        } else if fixture.kind == .localRuntime {
            do {
                try LocalRuntimeUIFixture.applyIfEnabled(
                    to: appModel,
                    environment: environment
                )
            } catch {
                appModel.startupBlocker = "Capsule could not create the controlled Local Runtime UI fixture."
                appModel.isReady = true
            }
        } else if fixture.kind == .tools {
            do {
                try ToolsUIFixture.applyIfEnabled(
                    to: appModel,
                    environment: environment
                )
            } catch {
                appModel.startupBlocker = "Capsule could not create the controlled Tools UI fixture."
                appModel.isReady = true
            }
        }
        _model = State(initialValue: appModel)
        visualFixture = fixture
    }

    var body: some Scene {
        WindowGroup {
            CapsuleThemeHost {
                if galleryFixture.isEnabled {
                    ComponentGallery()
                        .dynamicTypeSize(galleryFixture.dynamicTypeSize)
                } else {
                    WorkspaceView(
                        model: model,
                        visualFixture: visualFixture
                    )
                }
            }
                .frame(
                    minWidth: 760,
                    minHeight: 480
                )
                .preferredColorScheme(
                    visualFixture.isEnabled
                        ? visualFixture.appearance.preferredColorScheme
                        : appearanceMode.preferredColorScheme
                )
                .environment(
                    \.locale,
                    visualFixture.isEnabled
                        ? visualFixture.language.locale
                        : language.locale
                )
                .task(id: scenePhase) {
                    if !visualFixture.isEnabled {
                        await model.handleScenePhase(scenePhase)
                    }
                }
                .onAppear {
                    appDelegate.model = model
                    galleryFixture.applyWindowSizeIfNeeded()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(
            width: galleryFixture.defaultWidth,
            height: galleryFixture.defaultHeight
        )
        .commands {
            CommandGroup(after: .appInfo) {
                Button(copy("shell.command.checkForUpdates")) {
                    appDelegate.updateController.checkForUpdates()
                }
            }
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
                            await refreshLocalRuntime()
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
        CapsuleCopy.localized(
            key,
            locale: visualFixture.isEnabled
                ? visualFixture.language.locale
                : language.locale
        )
    }

    @MainActor
    private func refreshLocalRuntime() async {
        if visualFixture.kind == .localRuntime {
            do {
                try LocalRuntimeUIFixture.applyIfEnabled(to: model)
            } catch {
                model.show(error)
            }
        } else {
            await model.refreshLocalRuntime()
        }
    }
}

struct VisualUIFixtureConfiguration {
    enum Kind: Equatable {
        case none
        case remoteDocker
        case localRuntime
        case tools
    }

    let kind: Kind
    let appearance: AppearanceMode
    let language: AppLanguage
    let toolsState: ToolsUIFixtureState

    var isEnabled: Bool { kind != .none }

    init(environment: [String: String]) {
        if environment["CAPSULE_TOOLS_UI_FIXTURE"] == "1" {
            kind = .tools
            appearance = AppearanceMode(
                storedValue: environment["CAPSULE_TOOLS_UI_THEME"]
                    ?? AppearanceMode.dark.rawValue
            )
            language = AppLanguage(
                storedValue: environment["CAPSULE_TOOLS_UI_LANGUAGE"]
                    ?? AppLanguage.english.rawValue
            )
            toolsState = ToolsUIFixtureState(
                environmentValue: environment["CAPSULE_TOOLS_UI_STATE"]
            )
        } else if environment["CAPSULE_LOCAL_RUNTIME_UI_FIXTURE"] == "1" {
            kind = .localRuntime
            appearance = AppearanceMode(
                storedValue: environment["CAPSULE_LOCAL_RUNTIME_UI_THEME"]
                    ?? AppearanceMode.dark.rawValue
            )
            language = AppLanguage(
                storedValue: environment["CAPSULE_LOCAL_RUNTIME_UI_LANGUAGE"]
                    ?? AppLanguage.english.rawValue
            )
            toolsState = .settings
        } else if environment["CAPSULE_REMOTE_DOCKER_UI_FIXTURE"] == "1" {
            kind = .remoteDocker
            appearance = AppearanceMode(
                storedValue: environment["CAPSULE_REMOTE_DOCKER_UI_THEME"]
                    ?? AppearanceMode.dark.rawValue
            )
            language = AppLanguage(
                storedValue: environment["CAPSULE_REMOTE_DOCKER_UI_LANGUAGE"]
                    ?? AppLanguage.english.rawValue
            )
            toolsState = .settings
        } else {
            kind = .none
            appearance = .system
            language = .system
            toolsState = .settings
        }
    }

    static let current = Self(environment: ProcessInfo.processInfo.environment)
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

struct CapsuleSheetWindowConfigurator: NSViewRepresentable {
    let width: CGFloat
    let minHeight: CGFloat

    func makeNSView(context: Context) -> CapsuleSheetWindowConfigurationView {
        CapsuleSheetWindowConfigurationView(
            width: width,
            minHeight: minHeight
        )
    }

    func updateNSView(
        _ view: CapsuleSheetWindowConfigurationView,
        context: Context
    ) {
        view.update(width: width, minHeight: minHeight)
    }
}

@MainActor
final class CapsuleSheetWindowConfigurationView: NSView {
    private var width: CGFloat
    private var minHeight: CGFloat

    init(width: CGFloat, minHeight: CGFloat) {
        self.width = width
        self.minHeight = minHeight
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        configureWindow()
    }

    func update(width: CGFloat, minHeight: CGFloat) {
        self.width = width
        self.minHeight = minHeight
        configureWindow()
    }

    private func configureWindow() {
        guard let window else { return }

        let minimumContentSize = NSSize(width: width, height: minHeight)
        let minimumFrameSize = window.frameRect(
            forContentRect: NSRect(origin: .zero, size: minimumContentSize)
        ).size

        window.styleMask.insert(.resizable)
        window.isMovable = true
        window.isMovableByWindowBackground = true
        window.minSize = minimumFrameSize
        window.maxSize = NSSize(
            width: minimumFrameSize.width,
            height: CGFloat.greatestFiniteMagnitude
        )
        window.contentMinSize = minimumContentSize
        window.contentMaxSize = NSSize(
            width: width,
            height: CGFloat.greatestFiniteMagnitude
        )

        let currentContentSize = window.contentView?.bounds.size
            ?? window.contentRect(forFrameRect: window.frame).size
        if abs(currentContentSize.width - width) > 0.5
            || currentContentSize.height < minHeight {
            window.setContentSize(
                NSSize(
                    width: width,
                    height: max(currentContentSize.height, minHeight)
                )
            )
        }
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
final class CapsuleUpdateController {
    private let checkAction: () -> Void

    init(checkAction: @escaping () -> Void) {
        self.checkAction = checkAction
    }

    convenience init() {
        let controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        self.init {
            controller.checkForUpdates(nil)
        }
    }

    func checkForUpdates() {
        checkAction()
    }
}

@MainActor
final class CapsuleAppDelegate: NSObject, NSApplicationDelegate {
    let updateController = CapsuleUpdateController()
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
