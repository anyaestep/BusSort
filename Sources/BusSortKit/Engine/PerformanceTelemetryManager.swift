import Foundation
import Observation
import SwiftUI
import UniformTypeIdentifiers
#if canImport(Darwin)
import Darwin
#endif
#if os(iOS)
import QuartzCore
#endif

/// Categories of hot-path render, engine, haptic, and persistence ticks counted while Debug Mode is ON.
public enum TelemetryRenderCounterKind: String, CaseIterable, Codable, Sendable {
    case mainBody
    case lotGrid
    case holdingBays
    case stationQueues
    case carouselCanvas
    case boardingWave
    case hapticFired
    case hapticSuppressed
    case autosave
}

/// One 1 Hz telemetry snapshot captured while Debug Mode is enabled.
public struct TelemetrySample: Codable, Equatable, Sendable {
    public let elapsedSeconds: Double
    public let cpuUsagePercent: Double
    public let memoryFootprintMB: Double
    public let fps: Double
    public let droppedFrames: Int
    public let thermalState: String
    public let thermalRawValue: Int
    public let renderDeltas: [String: Int]
}

/// One timestamped gameplay, thermal, or haptic diagnostic event.
public struct TelemetryEvent: Codable, Equatable, Sendable {
    public let elapsedSeconds: Double
    public let category: String
    public let detail: String
}

/// Aggregate summary computed when exporting a telemetry report.
public struct TelemetrySummary: Codable, Equatable, Sendable {
    public let durationSeconds: Double
    public let sampleCount: Int
    public let avgCPUPercent: Double
    public let peakCPUPercent: Double
    public let avgMemoryMB: Double
    public let peakMemoryMB: Double
    public let minFPS: Double
    public let totalDroppedFrames: Int
    public let peakThermalState: String
    public let totalRenderCounts: [String: Int]
}

/// Active board & settings context attached to an exported telemetry report.
public struct TelemetryGameContext: Codable, Equatable, Sendable {
    public let levelNumber: Int
    public let gridRows: Int
    public let gridCols: Int
    public let totalBuses: Int
    public let lotBusCount: Int
    public let dockedBusCount: Int
    public let remainingPassengers: Int
    public let isSoundEnabled: Bool
    public let isHapticsEnabled: Bool
    public let isZenMode: Bool
    public let isFeverMode: Bool
    public let hasRestrictedBoardingArc: Bool
    public let boardingGateWindow: Int
    public let busVisualStyle: String

    public init(
        levelNumber: Int,
        gridRows: Int,
        gridCols: Int,
        totalBuses: Int,
        lotBusCount: Int,
        dockedBusCount: Int,
        remainingPassengers: Int,
        isSoundEnabled: Bool,
        isHapticsEnabled: Bool,
        isZenMode: Bool,
        isFeverMode: Bool,
        hasRestrictedBoardingArc: Bool,
        boardingGateWindow: Int,
        busVisualStyle: String
    ) {
        self.levelNumber = levelNumber
        self.gridRows = gridRows
        self.gridCols = gridCols
        self.totalBuses = totalBuses
        self.lotBusCount = lotBusCount
        self.dockedBusCount = dockedBusCount
        self.remainingPassengers = remainingPassengers
        self.isSoundEnabled = isSoundEnabled
        self.isHapticsEnabled = isHapticsEnabled
        self.isZenMode = isZenMode
        self.isFeverMode = isFeverMode
        self.hasRestrictedBoardingArc = hasRestrictedBoardingArc
        self.boardingGateWindow = boardingGateWindow
        self.busVisualStyle = busVisualStyle
    }
}

/// Full JSON report saved to `Documents/Telemetry/`, mirrored to iCloud container if available,
/// and exported via SwiftUI `.fileExporter` / `ShareLink`.
public struct TelemetryReport: Codable, Equatable, Sendable {
    public let generatedAtISO8601: String
    public let appVersion: String
    public let appBuild: String
    public let osVersion: String
    public let deviceModel: String
    public let processorCount: Int
    public let physicalMemoryGB: Double
    public let isLowPowerMode: Bool
    public let gameContext: TelemetryGameContext
    public let summary: TelemetrySummary
    public let samples: [TelemetrySample]
    public let events: [TelemetryEvent]
}

/// SwiftUI `FileDocument` wrapper enabling 1-tap "Save to iCloud Drive" via `.fileExporter`.
public struct TelemetryReportDocument: FileDocument {
    public static var readableContentTypes: [UTType] { [.json] }
    public var data: Data

    public init(data: Data = Data()) {
        self.data = data
    }

    public init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Result returned when persisting a telemetry report locally (and optionally mirroring to iCloud).
public struct TelemetryExportResult: Sendable {
    public let localURL: URL?
    public let iCloudURL: URL?
    public let document: TelemetryReportDocument
    public let filename: String
    public let statusMessage: String
}

/// Opt-in performance & thermal telemetry collector.
/// - When `isDebugModeEnabled == false` (default): zero timers, zero `CADisplayLink`, zero observers,
///   and zero `@Observable` subscriptions inside SwiftUI `body` (`recordRender` reads an `@ObservationIgnored` flag).
/// - When `isDebugModeEnabled == true`: samples CPU %, physical memory footprint MB, FPS/slow frames,
///   thermal state transitions, render counts, and haptic events at 1 Hz without causing render loops.
@MainActor
@Observable
public final class PerformanceTelemetryManager {
    public static let shared = PerformanceTelemetryManager()
    nonisolated public static let debugModeStorageKey = "BusSort.DebugModeEnabled"
    nonisolated public static let exportFolderBookmarkStorageKey = "BusSort.TelemetryExportFolderBookmark"
    public static let maxSamples = 300
    public static let maxEvents = 250

    // MARK: - Observable UI Snapshot Properties (updated at most once per second while ON)

    public var isDebugModeEnabled: Bool {
        didSet {
            isRecordingActive = isDebugModeEnabled
            storageDefaults.set(isDebugModeEnabled, forKey: storageKey)
            if isDebugModeEnabled {
                startMonitoringIfNeeded()
            } else {
                stopMonitoring()
            }
        }
    }

    public private(set) var cpuUsagePercent: Double = 0
    public private(set) var memoryFootprintMB: Double = 0
    public private(set) var fpsEstimate: Double = 0
    public private(set) var droppedFrames: Int = 0
    public private(set) var thermalStateLabel: String = "Nominal"
    public private(set) var thermalRawValue: Int = 0
    public private(set) var recentLotRendersPerSec: Int = 0
    public private(set) var recentBayRendersPerSec: Int = 0
    public private(set) var recentCarouselRendersPerSec: Int = 0
    public private(set) var recentMainBodyPerSec: Int = 0
    public private(set) var recentHapticCount: Int = 0
    public private(set) var sampleCount: Int = 0
    public private(set) var eventCount: Int = 0
    public private(set) var lastExportMessage: String? = nil
    public private(set) var linkedExportFolderName: String? = nil
    public private(set) var linkedExportFolderIsCloud: Bool = false

    // MARK: - Observation-Free Hot-Path State (never triggers SwiftUI redraws!)

    @ObservationIgnored private var isRecordingActive: Bool = false
    @ObservationIgnored private var isAppActive: Bool = true
    @ObservationIgnored private var sessionStartTime: TimeInterval = ProcessInfo.processInfo.systemUptime
    @ObservationIgnored private var totalCounters: [TelemetryRenderCounterKind: Int] = [:]
    @ObservationIgnored private var windowCounters: [TelemetryRenderCounterKind: Int] = [:]
    @ObservationIgnored private var samples: [TelemetrySample] = []
    @ObservationIgnored private var events: [TelemetryEvent] = []
    @ObservationIgnored private var samplerTask: Task<Void, Never>?
    @ObservationIgnored private var thermalObserver: NSObjectProtocol?
    @ObservationIgnored private var storageKey: String
    @ObservationIgnored private var storageDefaults: UserDefaults

    // Frame timing accumulators (iOS CADisplayLink only while Debug Mode is ON and app active)
    @ObservationIgnored private var windowFrameCount: Int = 0
    @ObservationIgnored private var windowDroppedFrames: Int = 0
    @ObservationIgnored private var lastFrameTimestamp: CFTimeInterval = 0
    #if os(iOS)
    @ObservationIgnored private var displayLink: CADisplayLink?
    @ObservationIgnored private var displayLinkProxy: DisplayLinkProxy?
    #endif

    #if os(iOS)
    private final class DisplayLinkProxy: NSObject {
        weak var owner: PerformanceTelemetryManager?
        @MainActor @objc func handleTick(_ link: CADisplayLink) {
            owner?.onDisplayLinkTick(timestamp: link.timestamp)
        }
    }
    #endif

    public init(
        storageKey: String = PerformanceTelemetryManager.debugModeStorageKey,
        storageDefaults: UserDefaults = .standard,
        autoStartIfPersisted: Bool = true
    ) {
        self.storageKey = storageKey
        self.storageDefaults = storageDefaults
        let persisted = autoStartIfPersisted ? storageDefaults.bool(forKey: storageKey) : false
        self.isDebugModeEnabled = persisted
        self.isRecordingActive = persisted
        refreshLinkedExportFolderState()
        if persisted {
            startMonitoringIfNeeded()
        }
    }

    public static func isCloudDriveURL(_ url: URL) -> Bool {
        if let vals = try? url.resourceValues(forKeys: [.isUbiquitousItemKey]), vals.isUbiquitousItem == true {
            return true
        }
        let path = url.path
        if path.contains("Mobile Documents") {
            return true
        }
        if path.localizedCaseInsensitiveContains("icloud") {
            return true
        }
        return false
    }

    private func refreshLinkedExportFolderState() {
        guard let bookmark = storageDefaults.data(forKey: Self.exportFolderBookmarkStorageKey) else {
            linkedExportFolderName = nil
            linkedExportFolderIsCloud = false
            return
        }
        var isStale = false
        #if os(macOS)
        let resolved = try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &isStale)
        #else
        let resolved = try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &isStale)
        #endif
        if let resolved {
            linkedExportFolderName = resolved.lastPathComponent
            linkedExportFolderIsCloud = Self.isCloudDriveURL(resolved)
        } else {
            linkedExportFolderName = nil
            linkedExportFolderIsCloud = false
        }
    }

    @discardableResult
    public func saveExportFolderBookmark(for folderURL: URL) -> Bool {
        let didAccess = folderURL.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                folderURL.stopAccessingSecurityScopedResource()
            }
        }
        do {
            #if os(macOS)
            let data = try folderURL.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
            #else
            let data = try folderURL.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            #endif
            storageDefaults.set(data, forKey: Self.exportFolderBookmarkStorageKey)
            linkedExportFolderName = folderURL.lastPathComponent
            linkedExportFolderIsCloud = Self.isCloudDriveURL(folderURL)
            if linkedExportFolderIsCloud {
                lastExportMessage = "Linked iCloud folder: \(folderURL.lastPathComponent). Future saves go straight to iCloud Drive."
            } else {
                lastExportMessage = "Linked folder: \(folderURL.lastPathComponent) (on device — choose iCloud Drive to sync to Mac)."
            }
            return true
        } catch {
            lastExportMessage = "Could not link folder \(folderURL.lastPathComponent)."
            return false
        }
    }

    public func clearExportFolderBookmark() {
        storageDefaults.removeObject(forKey: Self.exportFolderBookmarkStorageKey)
        linkedExportFolderName = nil
        linkedExportFolderIsCloud = false
        lastExportMessage = "Unlinked export folder."
    }

    // MARK: - Zero-Overhead Hot-Path Recorders (read ONLY @ObservationIgnored storage)

    public func recordRender(_ kind: TelemetryRenderCounterKind) {
        guard isRecordingActive else { return }
        totalCounters[kind, default: 0] += 1
        windowCounters[kind, default: 0] += 1
    }

    public func recordEvent(category: String, detail: String) {
        guard isRecordingActive else { return }
        let elapsed = max(0, ProcessInfo.processInfo.systemUptime - sessionStartTime)
        events.append(TelemetryEvent(elapsedSeconds: (elapsed * 100).rounded() / 100, category: category, detail: detail))
        if events.count > Self.maxEvents {
            events.removeFirst(events.count - Self.maxEvents)
        }
    }

    public func setAppActive(_ active: Bool) {
        isAppActive = active
        guard isRecordingActive else { return }
        if active {
            startMonitoringIfNeeded()
        } else {
            stopMonitoring()
        }
    }

    public func resetTelemetry() {
        sessionStartTime = ProcessInfo.processInfo.systemUptime
        totalCounters.removeAll()
        windowCounters.removeAll()
        samples.removeAll()
        events.removeAll()
        windowFrameCount = 0
        windowDroppedFrames = 0
        lastFrameTimestamp = 0
        cpuUsagePercent = 0
        memoryFootprintMB = 0
        fpsEstimate = 0
        droppedFrames = 0
        recentLotRendersPerSec = 0
        recentBayRendersPerSec = 0
        recentCarouselRendersPerSec = 0
        recentMainBodyPerSec = 0
        recentHapticCount = 0
        sampleCount = 0
        eventCount = 0
        lastExportMessage = nil
    }

    // MARK: - Monitoring Lifecycle

    private func startMonitoringIfNeeded() {
        guard isRecordingActive, isAppActive else { return }
        if thermalObserver == nil {
            thermalObserver = NotificationCenter.default.addObserver(
                forName: ProcessInfo.thermalStateDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.isRecordingActive else { return }
                    let state = ProcessInfo.processInfo.thermalState
                    let label = Self.label(for: state)
                    self.thermalStateLabel = label
                    self.thermalRawValue = state.rawValue
                    self.recordEvent(category: "thermal", detail: "Changed to \(label)")
                }
            }
        }
        let currentThermal = ProcessInfo.processInfo.thermalState
        thermalStateLabel = Self.label(for: currentThermal)
        thermalRawValue = currentThermal.rawValue

        #if os(iOS)
        if displayLink == nil {
            let proxy = DisplayLinkProxy()
            proxy.owner = self
            let link = CADisplayLink(target: proxy, selector: #selector(DisplayLinkProxy.handleTick(_:)))
            link.add(to: .main, forMode: .common)
            displayLinkProxy = proxy
            displayLink = link
            lastFrameTimestamp = 0
        }
        #endif

        if samplerTask == nil {
            samplerTask = Task { @MainActor [weak self] in
                while let self, !Task.isCancelled, self.isRecordingActive, self.isAppActive {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    guard !Task.isCancelled, self.isRecordingActive, self.isAppActive else { break }
                    self.captureSampleNow()
                }
            }
        }
    }

    private func stopMonitoring() {
        samplerTask?.cancel()
        samplerTask = nil
        if let observer = thermalObserver {
            NotificationCenter.default.removeObserver(observer)
            thermalObserver = nil
        }
        #if os(iOS)
        displayLink?.invalidate()
        displayLink = nil
        displayLinkProxy = nil
        lastFrameTimestamp = 0
        #endif
    }

    private func onDisplayLinkTick(timestamp: CFTimeInterval) {
        guard isRecordingActive else { return }
        if lastFrameTimestamp > 0 {
            let dt = timestamp - lastFrameTimestamp
            if dt > 0.025 {
                windowDroppedFrames += 1
            }
        }
        lastFrameTimestamp = timestamp
        windowFrameCount += 1
    }

    /// Captures a single sample immediately (also callable directly by unit tests).
    public func captureSampleNow() {
        guard isRecordingActive else { return }
        let elapsed = max(0, ProcessInfo.processInfo.systemUptime - sessionStartTime)
        let cpu = Self.currentProcessCPUUsagePercent()
        let memMB = Self.currentPhysicalMemoryMB()
        let thermal = ProcessInfo.processInfo.thermalState
        let thermalLabel = Self.label(for: thermal)

        let deltas = windowCounters
        windowCounters.removeAll(keepingCapacity: true)
        var rawDeltas: [String: Int] = [:]
        for (k, v) in deltas {
            rawDeltas[k.rawValue] = v
        }

        let measuredFPS = Double(windowFrameCount)
        let measuredDrops = windowDroppedFrames
        windowFrameCount = 0
        windowDroppedFrames = 0

        let sample = TelemetrySample(
            elapsedSeconds: (elapsed * 100).rounded() / 100,
            cpuUsagePercent: (cpu * 10).rounded() / 10,
            memoryFootprintMB: (memMB * 10).rounded() / 10,
            fps: measuredFPS,
            droppedFrames: measuredDrops,
            thermalState: thermalLabel,
            thermalRawValue: thermal.rawValue,
            renderDeltas: rawDeltas
        )
        samples.append(sample)
        if samples.count > Self.maxSamples {
            samples.removeFirst(samples.count - Self.maxSamples)
        }

        cpuUsagePercent = sample.cpuUsagePercent
        memoryFootprintMB = sample.memoryFootprintMB
        fpsEstimate = sample.fps
        droppedFrames = sample.droppedFrames
        thermalStateLabel = thermalLabel
        thermalRawValue = thermal.rawValue
        recentLotRendersPerSec = deltas[.lotGrid, default: 0]
        recentBayRendersPerSec = deltas[.holdingBays, default: 0]
        recentCarouselRendersPerSec = deltas[.carouselCanvas, default: 0]
        recentMainBodyPerSec = deltas[.mainBody, default: 0]
        recentHapticCount = totalCounters[.hapticFired, default: 0]
        sampleCount = samples.count
        eventCount = events.count
    }

    // MARK: - Reporting & iCloud Drive Export

    public func buildReport(context: TelemetryGameContext) -> TelemetryReport {
        let info = Bundle.main.infoDictionary
        let version = (info?["CFBundleShortVersionString"] as? String) ?? "1.1"
        let build = (info?["CFBundleVersion"] as? String) ?? "12"
        let duration = max(0, ProcessInfo.processInfo.systemUptime - sessionStartTime)

        let avgCPU = samples.isEmpty ? 0 : samples.reduce(0) { $0 + $1.cpuUsagePercent } / Double(samples.count)
        let peakCPU = samples.map(\.cpuUsagePercent).max() ?? 0
        let avgMem = samples.isEmpty ? 0 : samples.reduce(0) { $0 + $1.memoryFootprintMB } / Double(samples.count)
        let peakMem = samples.map(\.memoryFootprintMB).max() ?? 0
        let fpsSamples = samples.map(\.fps).filter { $0 > 0 }
        let minFPS = fpsSamples.min() ?? 0
        let totalDrops = samples.reduce(0) { $0 + $1.droppedFrames }
        let peakThermalRaw = samples.map(\.thermalRawValue).max() ?? ProcessInfo.processInfo.thermalState.rawValue
        let peakThermalLabel = Self.label(forRawValue: peakThermalRaw)

        var totalMap: [String: Int] = [:]
        for (k, v) in totalCounters {
            totalMap[k.rawValue] = v
        }

        let summary = TelemetrySummary(
            durationSeconds: (duration * 100).rounded() / 100,
            sampleCount: samples.count,
            avgCPUPercent: (avgCPU * 10).rounded() / 10,
            peakCPUPercent: (peakCPU * 10).rounded() / 10,
            avgMemoryMB: (avgMem * 10).rounded() / 10,
            peakMemoryMB: (peakMem * 10).rounded() / 10,
            minFPS: minFPS,
            totalDroppedFrames: totalDrops,
            peakThermalState: peakThermalLabel,
            totalRenderCounts: totalMap
        )

        let isoFormatter = ISO8601DateFormatter()
        let memGB = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824.0
        return TelemetryReport(
            generatedAtISO8601: isoFormatter.string(from: Date()),
            appVersion: version,
            appBuild: build,
            osVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            deviceModel: Self.hardwareModelIdentifier(),
            processorCount: ProcessInfo.processInfo.processorCount,
            physicalMemoryGB: (memGB * 100).rounded() / 100,
            isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            gameContext: context,
            summary: summary,
            samples: samples,
            events: events
        )
    }

    public func exportReportToDisk(context: TelemetryGameContext, directoryOverride: URL? = nil) -> TelemetryExportResult {
        let report = buildReport(context: context)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = (try? encoder.encode(report)) ?? Data()
        let document = TelemetryReportDocument(data: data)

        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = df.string(from: Date())
        let filename = "BusSort-Telemetry-B\(report.appBuild)-L\(context.levelNumber)-\(stamp).json"

        let fm = FileManager.default
        var localURL: URL?
        let baseDocs = directoryOverride ?? fm.urls(for: .documentDirectory, in: .userDomainMask).first
        if let baseDocs {
            let folder = baseDocs.appendingPathComponent("Telemetry", isDirectory: true)
            do {
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
                let fileURL = folder.appendingPathComponent(filename)
                try data.write(to: fileURL, options: .atomic)
                localURL = fileURL
            } catch {
                localURL = nil
            }
        }

        var iCloudURL: URL?
        var linkedFolderURL: URL?
        if directoryOverride == nil,
           let bookmark = storageDefaults.data(forKey: Self.exportFolderBookmarkStorageKey) {
            var isStale = false
            #if os(macOS)
            let resolved = try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &isStale)
            #else
            let resolved = try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &isStale)
            #endif
            if let folderURL = resolved {
                let didAccess = folderURL.startAccessingSecurityScopedResource()
                defer {
                    if didAccess {
                        folderURL.stopAccessingSecurityScopedResource()
                    }
                }
                let targetFile = folderURL.appendingPathComponent(filename)
                do {
                    try data.write(to: targetFile, options: .atomic)
                    linkedFolderURL = targetFile
                    if Self.isCloudDriveURL(folderURL) {
                        iCloudURL = targetFile
                    }
                    if isStale {
                        #if os(macOS)
                        if let refreshed = try? folderURL.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) {
                            storageDefaults.set(refreshed, forKey: Self.exportFolderBookmarkStorageKey)
                        }
                        #else
                        if let refreshed = try? folderURL.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
                            storageDefaults.set(refreshed, forKey: Self.exportFolderBookmarkStorageKey)
                        }
                        #endif
                    }
                } catch {
                    linkedFolderURL = nil
                }
            }
        }

        if directoryOverride == nil,
           iCloudURL == nil,
           let ubiquityRoot = fm.url(forUbiquityContainerIdentifier: nil) {
            let iCloudFolder = ubiquityRoot
                .appendingPathComponent("Documents", isDirectory: true)
                .appendingPathComponent("Telemetry", isDirectory: true)
            do {
                try fm.createDirectory(at: iCloudFolder, withIntermediateDirectories: true)
                let cloudFile = iCloudFolder.appendingPathComponent(filename)
                try data.write(to: cloudFile, options: .atomic)
                iCloudURL = cloudFile
            } catch {
                iCloudURL = nil
            }
        }

        let status: String
        if let cloudURL = iCloudURL {
            status = "Saved \(filename) directly to iCloud Drive (\(cloudURL.deletingLastPathComponent().lastPathComponent))."
        } else if let linkedURL = linkedFolderURL {
            status = "Saved \(filename) to linked folder \(linkedURL.deletingLastPathComponent().lastPathComponent) (on device — choose iCloud Drive to sync)."
        } else if localURL != nil {
            status = "Saved \(filename) on iPhone (Files → On My iPhone → Telemetry). Link iCloud Drive once to save directly to iCloud."
        } else {
            status = "Prepared \(filename). Choose iCloud Drive in the picker to save."
        }
        lastExportMessage = status
        return TelemetryExportResult(
            localURL: localURL,
            iCloudURL: iCloudURL,
            document: document,
            filename: filename,
            statusMessage: status
        )
    }

    // MARK: - Darwin System Probes

    public static func label(for state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: return "Nominal"
        case .fair: return "Fair"
        case .serious: return "Serious"
        case .critical: return "Critical"
        @unknown default: return "Unknown"
        }
    }

    private static func label(forRawValue raw: Int) -> String {
        ProcessInfo.ThermalState(rawValue: raw).map(label(for:)) ?? "Unknown"
    }

    public static func currentPhysicalMemoryMB() -> Double {
        #if canImport(Darwin)
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kerr: kern_return_t = withUnsafeMutablePointer(to: &info) { infoPtr in
            infoPtr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), intPtr, &count)
            }
        }
        if kerr == KERN_SUCCESS {
            return Double(info.phys_footprint) / 1_048_576.0
        }
        #endif
        return 0
    }

    public static func currentProcessCPUUsagePercent() -> Double {
        #if canImport(Darwin)
        var threadList: thread_act_array_t?
        var threadCount: mach_msg_type_number_t = 0
        let result = task_threads(mach_task_self_, &threadList, &threadCount)
        guard result == KERN_SUCCESS, let threads = threadList else { return 0 }
        defer {
            let size = vm_size_t(Int(threadCount) * MemoryLayout<thread_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: threads), size)
        }

        var totalUsage: Double = 0
        for idx in 0..<Int(threadCount) {
            var basicInfo = thread_basic_info()
            var infoCount = mach_msg_type_number_t(MemoryLayout<thread_basic_info>.size / MemoryLayout<integer_t>.size)
            let kerr: kern_return_t = withUnsafeMutablePointer(to: &basicInfo) { ptr in
                ptr.withMemoryRebound(to: integer_t.self, capacity: Int(infoCount)) { intPtr in
                    thread_info(threads[idx], thread_flavor_t(THREAD_BASIC_INFO), intPtr, &infoCount)
                }
            }
            if kerr == KERN_SUCCESS && (basicInfo.flags & TH_FLAGS_IDLE) == 0 {
                totalUsage += (Double(basicInfo.cpu_usage) / Double(TH_USAGE_SCALE)) * 100.0
            }
        }
        return totalUsage
        #else
        return 0
        #endif
    }

    private static func hardwareModelIdentifier() -> String {
        #if canImport(Darwin)
        var systemInfo = utsname()
        uname(&systemInfo)
        let mirror = Mirror(reflecting: systemInfo.machine)
        return mirror.children.reduce(into: "") { acc, elem in
            guard let byte = elem.value as? Int8, byte != 0 else { return }
            acc.append(Character(UnicodeScalar(UInt8(byte))))
        }
        #else
        return "unknown"
        #endif
    }
}
