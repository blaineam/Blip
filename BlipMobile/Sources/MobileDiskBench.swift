import SwiftUI
import UniformTypeIdentifiers

// Disk speed test for iOS (#feedback: "port disk speed tests too — internal or external").
// Internal = the app's own container (the system SSD; sandbox paths hit the same NAND).
// External = any folder the user picks in Files — USB-C drives, SMB shares mounted by
// Files, whatever. Security-scoped access, test file cleaned up in ALL exits.
//
// Method mirrors the Mac's DiskSpeedTester philosophy: sequential write then read of one
// large file with F_NOCACHE so we measure the medium, not the unified buffer cache.

struct DiskBenchResult: Equatable {
    let writeMBps: Double
    let readMBps: Double
    let volumeName: String
    let date: Date
}

@MainActor
final class MobileDiskBench: ObservableObject {
    enum Phase: Equatable { case idle, writing, reading, done, failed(String) }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var liveMBps: Double = 0
    @Published private(set) var result: DiskBenchResult?

    var isRunning: Bool { phase == .writing || phase == .reading }

    private var task: Task<Void, Never>?

    func cancel() { task?.cancel(); phase = .idle; liveMBps = 0 }

    /// Set when a manual run was refused because today's 2 free disk speed tests are spent.
    @Published private(set) var freeRunsSpent = false

    /// The Storage screen's button: counts the run against the free daily allowance (Blip Pro
    /// lifts it) and does not start when spent. `runInternal()` itself is ungated.
    func runInternalCounted() {
        guard !isRunning else { return }
        guard MobilePro.consumeSpeedRun(.disk) else { freeRunsSpent = true; return }
        freeRunsSpent = false
        runInternal()
    }

    func runInternal() {
        #if DEBUG
        if UITestMode.isActive { startUITestRun(name: "Internal storage"); return }
        #endif
        let dir = FileManager.default.temporaryDirectory
        run(in: dir, name: "Internal storage", scoped: false)
    }

    func runExternal(at url: URL) {
        let name = (try? url.resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? url.lastPathComponent
        run(in: url, name: name, scoped: true)
    }

    private func run(in dir: URL, name: String, scoped: Bool) {
        guard !isRunning else { return }
        phase = .writing
        liveMBps = 0
        result = nil
        task = Task.detached(priority: .userInitiated) { [weak self] in
            let scopeGranted = scoped ? dir.startAccessingSecurityScopedResource() : false
            defer { if scopeGranted { dir.stopAccessingSecurityScopedResource() } }
            let file = dir.appendingPathComponent(".blip-diskbench-\(UUID().uuidString).bin")
            defer { try? FileManager.default.removeItem(at: file) }
            do {
                let write = try Self.sequentialWrite(to: file, limit: Self.byteLimit(external: scoped)) { mbps in
                    Task { @MainActor in self?.liveMBps = mbps }
                }
                if Task.isCancelled { return }
                await MainActor.run { self?.phase = .reading; self?.liveMBps = 0 }
                let read = try Self.sequentialRead(from: file) { mbps in
                    Task { @MainActor in self?.liveMBps = mbps }
                }
                if Task.isCancelled { return }
                await MainActor.run {
                    guard let self else { return }
                    self.result = DiskBenchResult(writeMBps: write, readMBps: read, volumeName: name, date: Date())
                    self.phase = .done
                    self.liveMBps = 0
                }
            } catch {
                if Task.isCancelled { return }
                await MainActor.run { self?.phase = .failed((error as NSError).localizedDescription) }
            }
        }
    }

    #if DEBUG
    /// UI-test stand-in for the real run (512 MB of disk I/O): the same writing → reading
    /// phases with canned live MB/s, then a fixed 2950 / 3400 MB/s result.
    /// `-UITestDiskOutcome cancel` holds in the reading phase until the run is cancelled.
    private func startUITestRun(name: String) {
        guard !isRunning else { return }
        phase = .writing
        liveMBps = 0
        result = nil
        let holdForCancel = UITestMode.value("UITestDiskOutcome") == "cancel"
        task = Task { [weak self] in
            for mbps in [1200.0, 2400, 2950] {
                try? await Task.sleep(nanoseconds: 150_000_000)
                guard let self, !Task.isCancelled else { return }
                self.liveMBps = mbps
            }
            guard let self, !Task.isCancelled else { return }
            self.phase = .reading
            self.liveMBps = 0
            for mbps in [1800.0, 3100, 3400] {
                try? await Task.sleep(nanoseconds: 150_000_000)
                guard !Task.isCancelled else { return }
                self.liveMBps = mbps
            }
            if holdForCancel {
                while !Task.isCancelled { try? await Task.sleep(nanoseconds: 50_000_000) }
                return
            }
            self.result = DiskBenchResult(writeMBps: 2950, readMBps: 3400, volumeName: name, date: Date())
            self.phase = .done
            self.liveMBps = 0
        }
    }
    #endif

    // Up to 512 MB (external) in 8 MB chunks — enough to escape burst caches on real media without
    // chewing minutes on a slow thumb drive; budget-capped at ~20 s per direction.
    nonisolated private static let chunk = 8 << 20
    // Variables only so tests can shrink the file / force the budget path; production never writes them.
    nonisolated(unsafe) static var maxBytes = 512 << 20
    nonisolated(unsafe) static var budget = 20.0

    // Internal-storage runs write to the phone's own NAND, which iOS flags as excessive disk
    // writes (Hopps: 630 MB attributed to one path). 128 MB is still past the burst cache;
    // external volumes keep the full size since the drive is what's being measured.
    // Variable only so a UI test can hold a run open; production never writes it.
    nonisolated(unsafe) static var internalMaxBytes = 128 << 20

    /// How many bytes a run may write.
    nonisolated static func byteLimit(external: Bool) -> Int {
        external ? maxBytes : min(maxBytes, internalMaxBytes)
    }

    nonisolated private static func sequentialWrite(to url: URL, limit: Int, live: @escaping @Sendable (Double) -> Void) throws -> Double {
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        _ = fcntl(handle.fileDescriptor, F_NOCACHE, 1)
        let data = Data(repeating: 0xB1, count: chunk)   // incompressible enough for NAND; fixed pattern is fine for throughput
        let start = CFAbsoluteTimeGetCurrent()
        var written = 0
        while written < limit {
            if Task.isCancelled { break }
            let elapsed = CFAbsoluteTimeGetCurrent() - start
            if elapsed > budget { break }
            try handle.write(contentsOf: data)
            written += chunk
            live(Double(written) / max(elapsed, 0.05) / 1_048_576)
        }
        try handle.synchronize()   // include the flush — honesty over flattery
        let elapsed = CFAbsoluteTimeGetCurrent() - start
        // Fast storage can finish the whole 512 MB in under 0.2 s; that's a result, not a
        // failure ("The file couldn't be saved" on a fast drive was the old behaviour).
        guard written > 0, elapsed > 0 else { throw CocoaError(.fileWriteUnknown) }
        return Double(written) / elapsed / 1_048_576
    }

    nonisolated private static func sequentialRead(from url: URL, live: @escaping @Sendable (Double) -> Void) throws -> Double {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        _ = fcntl(handle.fileDescriptor, F_NOCACHE, 1)
        let start = CFAbsoluteTimeGetCurrent()
        var read = 0
        while true {
            if Task.isCancelled { break }
            let elapsed = CFAbsoluteTimeGetCurrent() - start
            if elapsed > budget { break }
            guard let data = try handle.read(upToCount: chunk), !data.isEmpty else { break }
            read += data.count
            live(Double(read) / max(elapsed, 0.05) / 1_048_576)
        }
        let elapsed = CFAbsoluteTimeGetCurrent() - start
        guard read > 0, elapsed > 0 else { throw CocoaError(.fileReadUnknown) }
        return Double(read) / elapsed / 1_048_576
    }
}

/// The Storage detail's disk-test section, including the external-folder picker.
struct MobileDiskBenchSection: View {
    @ObservedObject var bench: MobileDiskBench
    @State private var showPicker = false

    var body: some View {
        Section {
            if bench.isRunning {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(bench.phase == .writing ? "Writing…" : "Reading…")
                            .font(.callout.weight(.medium))
                            .accessibilityIdentifier("storage.disk.phase")
                        Spacer()
                        Text(String(format: "%.0f MB/s", bench.liveMBps))
                            .font(.system(.callout, design: .rounded).weight(.bold))
                            .contentTransition(.numericText())
                            .accessibilityIdentifier("storage.disk.live")
                    }
                    ProgressView().frame(maxWidth: .infinity)
                    Button("Cancel", role: .destructive) { bench.cancel() }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("storage.disk.cancel")
                }
            } else {
                if let r = bench.result {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(r.volumeName).font(.callout.weight(.semibold))
                            .accessibilityIdentifier("storage.disk.result.volume")
                        HStack(spacing: 16) {
                            Label {
                                Text(String(localized: "\(Int(r.writeMBps.rounded())) MB/s write"))
                                    .accessibilityIdentifier("storage.disk.result.write")
                            } icon: {
                                Image(systemName: "arrow.down.doc")
                            }
                            Label {
                                Text(String(localized: "\(Int(r.readMBps.rounded())) MB/s read"))
                                    .accessibilityIdentifier("storage.disk.result.read")
                            } icon: {
                                Image(systemName: "arrow.up.doc")
                            }
                        }
                        .font(.callout)
                    }
                }
                if case .failed(let why) = bench.phase {
                    Label(why, systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(.orange)
                }
                Button { bench.runInternalCounted() } label: {
                    Label("Test Internal Storage", systemImage: "internaldrive")
                }
                .accessibilityIdentifier("storage.disk.runInternal")
                if bench.freeRunsSpent && !MobilePro.allows(.speedTests) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(MobilePro.spentMessage(.disk))
                            .font(.footnote)
                            .accessibilityIdentifier("storage.disk.spent")
                        Button("Unlock Blip Pro") { MobilePro.showSheet() }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("storage.disk.spent.unlock")
                    }
                }
                if MobilePro.allows(.externalDisks) {
                    Button { showPicker = true } label: {
                        Label("Test External Volume…", systemImage: "externaldrive")
                    }
                    .accessibilityIdentifier("storage.disk.pickFolder")
                } else {
                    Button { MobilePro.showSheet() } label: {
                        HStack { Label("Test External Volume…", systemImage: "externaldrive"); Spacer(); ProBadge() }
                    }
                    .accessibilityIdentifier("storage.disk.pickFolder.locked")
                }
            }
        } header: {
            Text("Disk Speed")
        } footer: {
            Text("Sequential write-then-read of a large temporary file with caching disabled, flush included. External volumes: pick any folder in Files — a USB-C drive, an SMB share — and the test runs there. The test file is removed afterward.")
        }
        .fileImporter(isPresented: $showPicker, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result, MobilePro.allows(.externalDisks) { bench.runExternal(at: url) }
        }
    }
}
