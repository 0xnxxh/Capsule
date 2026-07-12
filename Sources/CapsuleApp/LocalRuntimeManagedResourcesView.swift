import CapsuleCore
import SwiftUI

struct LocalRuntimeManagedResourcesView: View {
    @ObservedObject var model: AppModel
    let section: LocalRuntimeSection
    @State private var volumeName = ""
    @State private var volumeSizeBytes = ""
    @State private var networkName = ""
    @State private var networkHostOnly = false
    @State private var networkIPv4 = ""
    @State private var networkIPv6 = ""
    @State private var registryEndpoint = ""
    @State private var registryAccount = ""
    @State private var registryScheme = LocalRegistryScheme.https
    @State private var presetName = ""

    var body: some View {
        if case .loaded(let inventory) = model.localRuntimeResources {
            if section == .volumes { volumesCard(inventory) }
            if section == .networks { networksCard(inventory) }
            if section == .registries {
                registriesCard(inventory)
                presetsCard
            }
        }
    }

    private func volumesCard(_ inventory: LocalRuntimeResourceInventory) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            resourceHeader("Volumes", symbol: "externaldrive", snapshot: inventory.volumes)
            if displayedVolumes(inventory.volumes).isEmpty {
                Text("No volumes.").foregroundStyle(.secondary)
            }
            ForEach(displayedVolumes(inventory.volumes), id: \.id) { volume in
                HStack {
                    Button(volume.id.rawValue) { model.selectLocalRuntimeVolume(volume) }
                        .buttonStyle(.plain)
                        .font(.system(.body, design: .monospaced).weight(.semibold))
                    Text(volume.driver).foregroundStyle(.secondary)
                    Spacer()
                    Text(volume.sizeBytes.map(formatBytes) ?? "unknown size")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Delete", role: .destructive) {
                        model.prepareLocalRuntimeVolumeDelete(volume)
                    }
                    .disabled(!isCurrent(inventory.volumes))
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("local-runtime-volume-\(volume.id.rawValue)")
            }
            Divider()
            Text("Create Volume").font(.subheadline.weight(.semibold))
            TextField("Volume name", text: $volumeName)
                .accessibilityIdentifier("local-runtime-volume-name")
            TextField("Optional size in bytes", text: $volumeSizeBytes)
                .accessibilityIdentifier("local-runtime-volume-size")
            HStack {
                Button("Plan Create") {
                    model.prepareLocalRuntimeVolumeCreate(
                        name: volumeName,
                        sizeBytes: UInt64(volumeSizeBytes)
                    )
                }
                .disabled(volumeName.isEmpty || !isCurrent(inventory.volumes))
                Button("Save Preset") {
                    savePreset(.volumeCreate(name: volumeName, sizeBytes: UInt64(volumeSizeBytes)))
                }
                .disabled(presetName.isEmpty || volumeName.isEmpty)
                Spacer()
                Button("Plan Prune", role: .destructive) {
                    model.prepareLocalRuntimeVolumePrune()
                }
                .disabled(!isCurrent(inventory.volumes))
            }
        }
        .runtimeCard()
        .accessibilityIdentifier("local-runtime-volumes-card")
    }

    private func networksCard(_ inventory: LocalRuntimeResourceInventory) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            resourceHeader("Networks", symbol: "network", snapshot: inventory.networks)
            if displayedNetworks(inventory.networks).isEmpty {
                Text("No networks.").foregroundStyle(.secondary)
            }
            ForEach(displayedNetworks(inventory.networks), id: \.id) { network in
                HStack {
                    Button(network.id.rawValue) { model.selectLocalRuntimeNetwork(network) }
                        .buttonStyle(.plain)
                        .font(.system(.body, design: .monospaced).weight(.semibold))
                    Text(network.mode).foregroundStyle(.secondary)
                    if network.isBuiltin { Text("Built in").font(.caption).foregroundStyle(Theme.warning) }
                    Spacer()
                    Button("Delete", role: .destructive) {
                        model.prepareLocalRuntimeNetworkDelete(network)
                    }
                    .disabled(!isCurrent(inventory.networks) || network.isBuiltin)
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("local-runtime-network-\(network.id.rawValue)")
            }
            Divider()
            Text("Create Network").font(.subheadline.weight(.semibold))
            TextField("Network name", text: $networkName)
                .accessibilityIdentifier("local-runtime-network-name")
            HStack {
                TextField("Optional IPv4 CIDR", text: $networkIPv4)
                TextField("Optional IPv6 CIDR", text: $networkIPv6)
            }
            Toggle("Host only", isOn: $networkHostOnly).toggleStyle(.checkbox)
            HStack {
                Button("Plan Create") { prepareNetworkCreate() }
                    .disabled(networkName.isEmpty || !isCurrent(inventory.networks))
                Button("Save Preset") {
                    savePreset(
                        .networkCreate(
                            name: networkName,
                            hostOnly: networkHostOnly,
                            ipv4Subnet: networkIPv4.nilIfBlank,
                            ipv6Subnet: networkIPv6.nilIfBlank
                        )
                    )
                }
                .disabled(presetName.isEmpty || networkName.isEmpty)
                Spacer()
                Button("Plan Prune", role: .destructive) {
                    model.prepareLocalRuntimeNetworkPrune()
                }
                .disabled(!isCurrent(inventory.networks))
            }
        }
        .runtimeCard()
        .accessibilityIdentifier("local-runtime-networks-card")
    }

    private func registriesCard(_ inventory: LocalRuntimeResourceInventory) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            resourceHeader("Registry Credentials", symbol: "key", snapshot: inventory.registries)
            Text("Apple Keychain owns credential secrets. Capsule displays only endpoint/account metadata and never imports existing secret values.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if displayedRegistries(inventory.registries).isEmpty {
                Text("No registry credential metadata.").foregroundStyle(.secondary)
            }
            ForEach(displayedRegistries(inventory.registries), id: \.endpoint) { registry in
                HStack {
                    VStack(alignment: .leading) {
                        Text(registry.endpoint.rawValue).font(.body.monospaced())
                        Text(registry.account.rawValue).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Plan Logout", role: .destructive) {
                        model.prepareLocalRuntimeRegistryLogout(registry)
                    }
                    .disabled(!isCurrent(inventory.registries))
                }
                .accessibilityIdentifier("local-runtime-registry-\(registry.endpoint.rawValue)")
            }
            Divider()
            Text("Login").font(.subheadline.weight(.semibold))
            TextField("Registry endpoint", text: $registryEndpoint)
                .accessibilityIdentifier("local-runtime-registry-endpoint")
            TextField("Account", text: $registryAccount)
                .accessibilityIdentifier("local-runtime-registry-account")
            Picker("Scheme", selection: $registryScheme) {
                Text("HTTPS").tag(LocalRegistryScheme.https)
                Text("Auto").tag(LocalRegistryScheme.auto)
                Text("HTTP (loopback only)").tag(LocalRegistryScheme.http)
            }
            .pickerStyle(.menu)
            HStack {
                Button("Plan Login") {
                    model.prepareLocalRuntimeRegistryLogin(
                        endpoint: registryEndpoint,
                        account: registryAccount,
                        scheme: registryScheme
                    )
                }
                .disabled(
                    registryEndpoint.isEmpty
                        || registryAccount.isEmpty
                        || !isCurrent(inventory.registries)
                )
                Button("Save Preset") {
                    savePreset(
                        .registryLogin(
                            endpoint: registryEndpoint,
                            account: registryAccount,
                            scheme: registryScheme
                        )
                    )
                }
                .disabled(presetName.isEmpty || registryEndpoint.isEmpty || registryAccount.isEmpty)
            }
        }
        .runtimeCard()
        .accessibilityIdentifier("local-runtime-registries-card")
    }

    private var presetsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Saved Presets", systemImage: "bookmark")
                .font(.headline)
            TextField("Preset name for the current form", text: $presetName)
                .accessibilityIdentifier("local-runtime-preset-name")
            if model.document.localRuntimePresets.isEmpty {
                Text("No typed presets.").foregroundStyle(.secondary)
            }
            ForEach(model.document.localRuntimePresets) { preset in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(preset.name).fontWeight(.medium)
                        Text(preset.summary).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Prepare") { model.prepareLocalRuntimePreset(preset) }
                    Button("Delete", role: .destructive) {
                        Task { await model.deleteLocalRuntimePreset(id: preset.id) }
                    }
                }
                .accessibilityIdentifier("local-runtime-preset-\(preset.id.uuidString)")
            }
        }
        .runtimeCard()
        .accessibilityIdentifier("local-runtime-presets-card")
    }

    private func resourceHeader<Value>(
        _ title: String,
        symbol: String,
        snapshot: LocalRuntimeResourceSnapshot<Value>
    ) -> some View where Value: Equatable & Sendable {
        HStack {
            Label(title, systemImage: symbol).font(.headline)
            Spacer()
            Text(snapshot.availability.localRuntimeTitle)
                .font(.caption.weight(.semibold))
                .foregroundStyle(isCurrent(snapshot) ? .secondary : Theme.warning)
        }
    }

    private func isCurrent<Value>(
        _ snapshot: LocalRuntimeResourceSnapshot<Value>
    ) -> Bool where Value: Equatable & Sendable {
        snapshot.availability == .available || snapshot.availability == .partial
    }

    private func displayedVolumes(
        _ snapshot: LocalRuntimeResourceSnapshot<LocalVolumeSummary>
    ) -> [LocalVolumeSummary] {
        snapshot.values.isEmpty ? snapshot.lastKnownValues ?? [] : snapshot.values
    }

    private func displayedNetworks(
        _ snapshot: LocalRuntimeResourceSnapshot<LocalNetworkSummary>
    ) -> [LocalNetworkSummary] {
        snapshot.values.isEmpty ? snapshot.lastKnownValues ?? [] : snapshot.values
    }

    private func displayedRegistries(
        _ snapshot: LocalRuntimeResourceSnapshot<LocalRegistrySummary>
    ) -> [LocalRegistrySummary] {
        snapshot.values.isEmpty ? snapshot.lastKnownValues ?? [] : snapshot.values
    }

    private func prepareNetworkCreate() {
        model.prepareLocalRuntimeNetworkCreate(
            name: networkName,
            hostOnly: networkHostOnly,
            ipv4Subnet: networkIPv4.nilIfBlank,
            ipv6Subnet: networkIPv6.nilIfBlank
        )
    }

    private func savePreset(_ payload: LocalRuntimePresetPayload) {
        let name = presetName
        Task { await model.createLocalRuntimePreset(name: name, payload: payload) }
    }

    private func formatBytes(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}

private extension LocalRuntimePreset {
    var summary: String {
        switch payload {
        case .containerRun(let name, let image): "Run \(name) from \(image)"
        case .volumeCreate(let name, let size):
            "Create volume \(name)\(size.map { " (\($0) bytes)" } ?? "")"
        case .networkCreate(let name, let hostOnly, let ipv4, let ipv6):
            "Create network \(name), host-only \(hostOnly), IPv4 \(ipv4 ?? "auto"), IPv6 \(ipv6 ?? "auto")"
        case .registryLogin(let endpoint, let account, let scheme):
            "Login \(account) at \(endpoint) via \(scheme.rawValue)"
        }
    }
}

private extension String {
    var nilIfBlank: String? {
        trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self
    }
}
