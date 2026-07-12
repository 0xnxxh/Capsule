import CapsuleCore
import SwiftUI

struct LocalRuntimeResourcesView: View {
    @ObservedObject var model: AppModel
    let section: LocalRuntimeSection
    @State private var runID = ""
    @State private var runArguments = ""
    @State private var selectedRunImage = ""
    @State private var stopTimeout = "30"
    @State private var forceDelete = false
    @State private var pullReference = ""
    @State private var buildContext = ""
    @State private var buildTag = ""
    @State private var buildNoCache = false
    @State private var tagTarget = ""
    @State private var runPresetName = ""

    var body: some View {
        switch model.localRuntimeResources {
        case .idle:
            EmptyView()
        case .refreshing:
            ProgressView("Reading typed container and image truth…")
                .runtimeCard()
        case .failed(let lastKnown, let failure):
            VStack(alignment: .leading, spacing: 8) {
                Label(failure.localRuntimeMessage, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Theme.warning)
                if let lastKnown {
                    Text("Retained last-known truth — not current")
                        .font(.caption.weight(.semibold))
                    runtimeFact("Containers", "\(containerValues(lastKnown.containers).count)")
                    runtimeFact("Images", "\(imageValues(lastKnown.images).count)")
                    runtimeFact("Sampled", lastKnown.attemptedAt.formatted(date: .abbreviated, time: .standard))
                }
            }
            .runtimeCard(color: Theme.warning)
            .accessibilityIdentifier("local-runtime-resources-last-known")
        case .loaded(let inventory):
            if section == .containers { containersCard(inventory) }
            if section == .images { imagesCard(inventory) }
            detailCard
            logsCard
        }
    }

    private func containersCard(
        _ inventory: LocalRuntimeResourceInventory
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Containers", systemImage: "shippingbox")
                    .font(.headline)
                Spacer()
                Button("Stats") { Task { await model.refreshLocalRuntimeStats() } }
                    .disabled(inventory.binding.service.state != .running)
                    .accessibilityIdentifier("local-runtime-container-stats")
            }
            snapshotStatus(inventory.containers)
            if inventory.containers.isEmptySuccess {
                Text("No containers.").foregroundStyle(.secondary)
                    .accessibilityIdentifier("local-runtime-containers-empty")
            }
            ForEach(containerValues(inventory.containers), id: \.id) { container in
                containerRow(container)
            }
            if inventory.binding.service.state == .running {
                Divider()
                Text("Run Container").font(.subheadline.weight(.semibold))
                TextField("Exact container ID", text: $runID)
                    .accessibilityIdentifier("local-runtime-run-id")
                Picker("Image", selection: $selectedRunImage) {
                    Text("Select a current image").tag("")
                    ForEach(imageValues(inventory.images), id: \.reference) { image in
                        Text(image.reference.rawValue).tag(image.reference.rawValue)
                    }
                }
                TextField("Init arguments, one argument per line", text: $runArguments, axis: .vertical)
                    .lineLimit(2...6)
                    .accessibilityIdentifier("local-runtime-run-arguments")
                Button("Plan Run") {
                    guard let image = imageValues(inventory.images).first(where: {
                        $0.reference.rawValue == selectedRunImage
                    }) else { return }
                    model.prepareLocalRuntimeContainerRun(
                        id: runID,
                        image: image,
                        initArguments: runArguments
                    )
                }
                .disabled(runID.isEmpty || selectedRunImage.isEmpty)
                .accessibilityIdentifier("local-runtime-container-run")
                HStack {
                    TextField("Preset name", text: $runPresetName)
                    Button("Save Run Preset") {
                        let name = runPresetName
                        Task {
                            await model.createLocalRuntimePreset(
                                name: name,
                                payload: .containerRun(
                                    name: runID,
                                    imageReference: selectedRunImage
                                )
                            )
                        }
                    }
                    .disabled(
                        runPresetName.isEmpty || runID.isEmpty || selectedRunImage.isEmpty
                    )
                    .accessibilityIdentifier("local-runtime-container-run-preset")
                }
            }
        }
        .runtimeCard()
        .accessibilityIdentifier("local-runtime-containers-card")
    }

    private func containerRow(_ container: LocalContainerSummary) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Button(container.id.rawValue) { model.selectLocalRuntimeContainer(container) }
                    .buttonStyle(.plain)
                    .font(.system(.body, design: .monospaced).weight(.semibold))
                Spacer()
                Text(container.state.rawValue).foregroundStyle(.secondary)
            }
            Text(container.imageReference).font(.caption).foregroundStyle(.secondary)
            if let stats = model.localRuntimeStats?.values.first(where: { $0.id == container.id }) {
                Text("memory \(bytes(stats.memoryUsageBytes)) · cpu \(number(stats.cpuUsageMicroseconds)) µs · processes \(number(stats.processCount))")
                    .font(.caption.monospaced())
            }
            HStack {
                Button("Logs") { model.startLocalRuntimeLogs(container) }
                if container.state == .stopped {
                    Button("Start") { model.prepareLocalRuntimeContainerStart(container) }
                } else {
                    Button("Stop") {
                        model.prepareLocalRuntimeContainerStop(
                            container,
                            timeoutSeconds: Int(stopTimeout)
                        )
                    }
                    Button("Kill", role: .destructive) {
                        model.prepareLocalRuntimeContainerKill(container)
                    }
                }
                Spacer()
                TextField("Stop seconds", text: $stopTimeout)
                    .frame(width: 90)
                Toggle("Force", isOn: $forceDelete).toggleStyle(.checkbox)
                Button("Delete", role: .destructive) {
                    model.prepareLocalRuntimeContainerDelete(container, force: forceDelete)
                }
            }
            .disabled(model.localRuntimeResourceTask != nil)
        }
        .padding(.vertical, 5)
        .accessibilityIdentifier("local-runtime-container-\(container.id.rawValue)")
    }

    private func imagesCard(_ inventory: LocalRuntimeResourceInventory) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Images", systemImage: "square.stack.3d.up")
                .font(.headline)
            snapshotStatus(inventory.images)
            if inventory.images.isEmptySuccess {
                Text("No images.").foregroundStyle(.secondary)
                    .accessibilityIdentifier("local-runtime-images-empty")
            }
            ForEach(imageValues(inventory.images), id: \.reference) { image in
                imageRow(image)
            }
            if inventory.binding.service.state == .running {
                Divider()
                Text("Pull / Build").font(.subheadline.weight(.semibold))
                HStack {
                    TextField("Image reference", text: $pullReference)
                    Button("Check Pull") { model.prepareLocalRuntimeImagePull(pullReference) }
                        .disabled(pullReference.isEmpty)
                        .accessibilityIdentifier("local-runtime-image-pull")
                }
                Text("Authenticated and unclassified registry access is intentionally blocked until Gate 7.")
                    .font(.caption).foregroundStyle(Theme.warning)
                TextField("Absolute build context path", text: $buildContext)
                    .accessibilityIdentifier("local-runtime-build-context")
                TextField("Result tag", text: $buildTag)
                    .accessibilityIdentifier("local-runtime-build-tag")
                HStack {
                    Toggle("No cache", isOn: $buildNoCache).toggleStyle(.checkbox)
                    Spacer()
                    Button("Plan Build") {
                        model.prepareLocalRuntimeImageBuild(
                            contextPath: buildContext,
                            tag: buildTag,
                            noCache: buildNoCache
                        )
                    }
                    .disabled(buildContext.isEmpty || buildTag.isEmpty)
                    .accessibilityIdentifier("local-runtime-image-build")
                    Button("Plan Prune", role: .destructive) {
                        model.prepareLocalRuntimeImagePrune(allUnused: true)
                    }
                    .accessibilityIdentifier("local-runtime-image-prune")
                }
            }
        }
        .runtimeCard()
        .accessibilityIdentifier("local-runtime-images-card")
    }

    private func imageRow(_ image: LocalImageSummary) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Button(image.reference.rawValue) { model.selectLocalRuntimeImage(image) }
                .buttonStyle(.plain)
                .font(.system(.body, design: .monospaced).weight(.semibold))
            Text(image.digest).font(.caption.monospaced()).foregroundStyle(.secondary)
            HStack {
                TextField("New tag", text: $tagTarget)
                Button("Tag") { model.prepareLocalRuntimeImageTag(image, target: tagTarget) }
                    .disabled(tagTarget.isEmpty)
                Button("Check Push") { model.prepareLocalRuntimeImagePush(image) }
                Spacer()
                Toggle("Force", isOn: $forceDelete).toggleStyle(.checkbox)
                Button("Delete", role: .destructive) {
                    model.prepareLocalRuntimeImageDelete(image, force: forceDelete)
                }
            }
            .disabled(model.localRuntimeResourceTask != nil)
        }
        .padding(.vertical, 5)
        .accessibilityIdentifier("local-runtime-image-\(image.reference.rawValue)")
    }

    @ViewBuilder
    private var detailCard: some View {
        switch model.localRuntimeDetail {
        case .idle:
            EmptyView()
        case .loading(let identity):
            ProgressView("Inspecting \(identity)…").runtimeCard()
        case .failed(let failure):
            Label(failure.localRuntimeMessage, systemImage: "exclamationmark.triangle")
                .runtimeCard(color: Theme.warning)
        case .container(let detail):
            VStack(alignment: .leading, spacing: 8) {
                Label("Container Detail", systemImage: "doc.text.magnifyingglass").font(.headline)
                runtimeFact("ID", detail.summary.id.rawValue)
                runtimeFact("State", detail.summary.state.rawValue)
                runtimeFact("Image", detail.summary.imageReference)
                runtimeFact("Mounts", detail.mountSources.joined(separator: ", ").nilIfEmpty ?? "None")
                runtimeFact("Networks", detail.networkNames.joined(separator: ", ").nilIfEmpty ?? "None")
                runtimeFact("Read only", detail.readOnly ? "Yes" : "No")
            }
            .runtimeCard()
            .accessibilityIdentifier("local-runtime-container-detail")
        case .image(let detail):
            VStack(alignment: .leading, spacing: 8) {
                Label("Image Detail", systemImage: "doc.text.magnifyingglass").font(.headline)
                runtimeFact("Reference", detail.summary.reference.rawValue)
                runtimeFact("Digest", detail.summary.digest)
                runtimeFact("Variants", "\(detail.summary.variants.count)")
            }
            .runtimeCard()
            .accessibilityIdentifier("local-runtime-image-detail")
        case .volume(let detail):
            VStack(alignment: .leading, spacing: 8) {
                Label("Volume Detail", systemImage: "externaldrive").font(.headline)
                runtimeFact("Name", detail.summary.id.rawValue)
                runtimeFact("Driver", detail.summary.driver)
                runtimeFact("Format", detail.summary.format)
                runtimeFact("Size", bytes(detail.summary.sizeBytes))
                runtimeFact("Source", detail.source)
                HStack {
                    Button("Reveal in Finder") {
                        model.revealLocalRuntimePathInFinder(detail.source)
                    }
                    Button("Open in Terminal") {
                        model.openLocalRuntimePathInTerminal(detail.source)
                    }
                }
                .accessibilityIdentifier("local-runtime-volume-handoff")
            }
            .runtimeCard()
            .accessibilityIdentifier("local-runtime-volume-detail")
        case .network(let detail):
            VStack(alignment: .leading, spacing: 8) {
                Label("Network Detail", systemImage: "network").font(.headline)
                runtimeFact("Name", detail.summary.id.rawValue)
                runtimeFact("Mode", detail.summary.mode)
                runtimeFact("Plugin", detail.summary.plugin)
                runtimeFact("IPv4 subnet", detail.summary.ipv4Subnet ?? "None")
                runtimeFact("IPv6 subnet", detail.summary.ipv6Subnet ?? "None")
                runtimeFact("IPv4 gateway", detail.ipv4Gateway ?? "None")
                runtimeFact("Built in", detail.summary.isBuiltin ? "Yes" : "No")
            }
            .runtimeCard()
            .accessibilityIdentifier("local-runtime-network-detail")
        }
    }

    @ViewBuilder
    private var logsCard: some View {
        if let logs = model.localRuntimeLogs {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("Logs · \(logs.containerID.rawValue)", systemImage: "text.alignleft")
                        .font(.headline)
                    Spacer()
                    if model.localRuntimeLogTask != nil {
                        Button("Cancel") { Task { await model.cancelLocalRuntimeLogs() } }
                    }
                }
                ScrollView {
                    Text(logs.output.isEmpty ? "Waiting for output…" : logs.output)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 100, maxHeight: 240)
                runtimeFact("Bytes", "stdout \(logs.standardOutputBytes), stderr \(logs.standardErrorBytes)")
                if !logs.truncatedStreams.isEmpty {
                    Label("Output truncated: \(streamNames(logs.truncatedStreams))", systemImage: "scissors")
                        .foregroundStyle(Theme.warning)
                }
                if let result = logs.result {
                    runtimeFact("Termination", "\(result.terminationReason) · \(result.terminationStatus)")
                    if let failure = result.failure {
                        Text(failure.localRuntimeMessage).foregroundStyle(Theme.warning)
                    }
                }
            }
            .runtimeCard()
            .accessibilityIdentifier("local-runtime-logs")
        }
    }

    private func snapshotStatus<Value>(
        _ snapshot: LocalRuntimeResourceSnapshot<Value>
    ) -> some View where Value: Equatable & Sendable {
        VStack(alignment: .leading, spacing: 3) {
            Text(snapshot.availability.localRuntimeTitle)
                .font(.caption.weight(.semibold))
            Text(snapshot.availability.localRuntimeMessage)
                .font(.caption).foregroundStyle(.secondary)
            if let sampledAt = snapshot.provenance?.sampledAt {
                Text("sampled \(sampledAt.formatted(date: .abbreviated, time: .standard)) · CLI \(snapshot.provenance?.binding.surface.version.version.description ?? "unknown")")
                    .font(.caption2.monospaced()).foregroundStyle(.secondary)
            }
            if !snapshot.issues.isEmpty {
                Text("Excluded malformed items: \(snapshot.issues.count)")
                    .font(.caption).foregroundStyle(Theme.warning)
            }
        }
    }

    private func containerValues(
        _ snapshot: LocalRuntimeResourceSnapshot<LocalContainerSummary>
    ) -> [LocalContainerSummary] {
        snapshot.values.isEmpty ? snapshot.lastKnownValues ?? [] : snapshot.values
    }

    private func imageValues(
        _ snapshot: LocalRuntimeResourceSnapshot<LocalImageSummary>
    ) -> [LocalImageSummary] {
        snapshot.values.isEmpty ? snapshot.lastKnownValues ?? [] : snapshot.values
    }

    private func bytes(_ value: UInt64?) -> String {
        value.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .memory) }
            ?? "unknown"
    }

    private func number(_ value: UInt64?) -> String { value.map(String.init) ?? "unknown" }

    private func streamNames(_ streams: Set<LocalProcessOutputStream>) -> String {
        streams.map(\.rawValue).sorted().joined(separator: ", ")
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
