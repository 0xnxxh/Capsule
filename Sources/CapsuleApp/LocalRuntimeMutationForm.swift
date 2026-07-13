import CapsuleCore
import SwiftUI

struct LocalRuntimeMutationForm: View {
    @ObservedObject var model: AppModel
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    let draft: LocalRuntimeMutationDraft
    let cancel: () -> Void
    @State private var primary = ""
    @State private var secondary = ""
    @State private var tertiary = ""
    @State private var flag = false
    @State private var registryScheme = LocalRegistryScheme.https

    var body: some View {
        CapsuleModal {
            CapsuleSectionHeader(
                title: copy(titleKey),
                detail: copy(detailKey)
            )
        } bodyContent: {
            VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                fields
                if case .registryLogin = draft {
                    Text(copy("runtime.registry.secretBoundary"))
                        .font(CapsuleTypography.caption)
                        .foregroundStyle(theme.palette.secondaryText.color)
                }
            }
            .accessibilityIdentifier("local-runtime-mutation-form")
        } footer: {
            HStack {
                Button(copy("common.cancel"), action: cancel)
                    .buttonStyle(.capsuleSecondary)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(copy("runtime.action.prepare")) {
                    submit()
                    cancel()
                }
                .buttonStyle(.capsulePrimary)
                .disabled(!canSubmit)
                .keyboardShortcut(.defaultAction)
            }
        }
        .capsuleSheet(
            width: 620,
            minHeight: modalHeight,
            idealHeight: modalHeight + 140
        )
    }

    @ViewBuilder
    private var fields: some View {
        switch draft {
        case .containerRun:
            field("runtime.field.containerID", text: $primary)
            CapsuleSelectField(
                label: copy("runtime.field.image"),
                selection: $secondary,
                options: [""] + imageReferences,
                optionLabel: { $0.isEmpty ? copy("runtime.field.image.select") : $0 }
            )
            field("runtime.field.arguments", text: $tertiary)
        case .imagePull:
            field("runtime.field.imageReference", text: $primary)
        case .imageBuild:
            field("runtime.field.buildContext", text: $primary)
            field("runtime.field.resultTag", text: $secondary)
            CapsuleToggle(
                isOn: $flag,
                label: copy("runtime.field.noCache"),
                detail: copy("runtime.field.noCache.detail")
            )
        case .imageTag(let image):
            RuntimeFactRow(
                title: copy("runtime.field.sourceImage"),
                value: image.reference.rawValue
            )
            field("runtime.field.targetTag", text: $primary)
        case .volumeCreate:
            field("runtime.field.volumeName", text: $primary)
            field("runtime.field.optionalSize", text: $secondary)
        case .networkCreate:
            field("runtime.field.networkName", text: $primary)
            field("runtime.field.ipv4", text: $secondary)
            field("runtime.field.ipv6", text: $tertiary)
            CapsuleToggle(
                isOn: $flag,
                label: copy("runtime.field.hostOnly"),
                detail: copy("runtime.field.hostOnly.detail")
            )
        case .registryLogin:
            field("runtime.field.registryEndpoint", text: $primary)
            field("runtime.field.account", text: $secondary)
            CapsuleSelectField(
                label: copy("runtime.field.scheme"),
                selection: $registryScheme,
                options: [.https, .auto, .http],
                optionLabel: { copy("runtime.registry.scheme.\($0.rawValue)") }
            )
        }
    }

    private func field(_ key: String, text: Binding<String>) -> some View {
        CapsuleField(label: copy(key), hint: nil, error: nil) {
            TextField(copy(key), text: text)
        }
    }

    private var canSubmit: Bool {
        switch draft {
        case .containerRun: !primary.isEmpty && !secondary.isEmpty
        case .imagePull: !primary.isEmpty
        case .imageBuild: !primary.isEmpty && !secondary.isEmpty
        case .imageTag: !primary.isEmpty
        case .volumeCreate: !primary.isEmpty && UInt64(secondary).map { $0 > 0 } != false
        case .networkCreate: !primary.isEmpty
        case .registryLogin: !primary.isEmpty && !secondary.isEmpty
        }
    }

    private func submit() {
        switch draft {
        case .containerRun:
            guard let image = currentImages.first(where: {
                $0.reference.rawValue == secondary
            }) else { return }
            model.prepareLocalRuntimeContainerRun(
                id: primary,
                image: image,
                initArguments: tertiary
            )
        case .imagePull:
            model.prepareLocalRuntimeImagePull(primary)
        case .imageBuild:
            model.prepareLocalRuntimeImageBuild(
                contextPath: primary,
                tag: secondary,
                noCache: flag
            )
        case .imageTag(let image):
            model.prepareLocalRuntimeImageTag(image, target: primary)
        case .volumeCreate:
            model.prepareLocalRuntimeVolumeCreate(
                name: primary,
                sizeBytes: secondary.isEmpty ? nil : UInt64(secondary)
            )
        case .networkCreate:
            model.prepareLocalRuntimeNetworkCreate(
                name: primary,
                hostOnly: flag,
                ipv4Subnet: secondary.nilIfBlank,
                ipv6Subnet: tertiary.nilIfBlank
            )
        case .registryLogin:
            model.prepareLocalRuntimeRegistryLogin(
                endpoint: primary,
                account: secondary,
                scheme: registryScheme
            )
        }
    }

    private var currentImages: [LocalImageSummary] {
        let snapshot: LocalRuntimeResourceSnapshot<LocalImageSummary>? = switch model.localRuntimeResources {
        case .loaded(let inventory): inventory.images
        case .failed(let inventory?, _): inventory.images
        case .idle, .refreshing, .failed(nil, _): nil
        }
        guard let snapshot else { return [] }
        return snapshot.values.isEmpty ? snapshot.lastKnownValues ?? [] : snapshot.values
    }

    private var imageReferences: [String] {
        currentImages.map(\.reference.rawValue).sorted()
    }

    private var titleKey: String {
        switch draft {
        case .containerRun: "runtime.form.containerRun.title"
        case .imagePull: "runtime.form.imagePull.title"
        case .imageBuild: "runtime.form.imageBuild.title"
        case .imageTag: "runtime.form.imageTag.title"
        case .volumeCreate: "runtime.form.volumeCreate.title"
        case .networkCreate: "runtime.form.networkCreate.title"
        case .registryLogin: "runtime.form.registryLogin.title"
        }
    }

    private var detailKey: String {
        switch draft {
        case .containerRun: "runtime.form.containerRun.detail"
        case .imagePull: "runtime.form.imagePull.detail"
        case .imageBuild: "runtime.form.imageBuild.detail"
        case .imageTag: "runtime.form.imageTag.detail"
        case .volumeCreate: "runtime.form.volumeCreate.detail"
        case .networkCreate: "runtime.form.networkCreate.detail"
        case .registryLogin: "runtime.form.registryLogin.detail"
        }
    }

    private var modalHeight: CGFloat {
        switch draft {
        case .containerRun, .imageBuild, .networkCreate: 520
        case .registryLogin: 460
        case .imagePull, .imageTag, .volumeCreate: 390
        }
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

private extension String {
    var nilIfBlank: String? {
        trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self
    }
}
