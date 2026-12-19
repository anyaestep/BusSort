import Foundation
import AVFoundation
import Observation
#if os(iOS)
import UIKit
#endif

/// Discrete tactile events bridged to iOS 17+ SwiftUI `.sensoryFeedback` on the mounted UI hierarchy.
public enum HapticEvent: Equatable, Sendable {
    case busTap
    case passengerBoard
    case blocked
    case booster
    case levelWin
    case levelLose
}

/// Unique trigger value carrying a monotonic sequence number so back-to-back events of the same
/// kind (such as rapid bus taps) always fire `.sensoryFeedback(trigger:)`.
public struct HapticSignalTrigger: Equatable, Sendable {
    public let sequence: UInt64
    public let event: HapticEvent
}

/// Observable trigger bus consumed by `SensoryFeedbackBridgeView`.
@MainActor
@Observable
public final class HapticFeedbackBus {
    public fileprivate(set) var latestTrigger: HapticSignalTrigger? = nil
    public init() {}
}

/// Procedural pentatonic marimba sound + SwiftUI `.sensoryFeedback` tactile bus (zero external assets).
/// Respects iOS silent switch via `.ambient` audio session and mixes cleanly with user music.
@MainActor
public final class TactileFeedbackEngine {
    public static let shared = TactileFeedbackEngine()

    public let hapticBus = HapticFeedbackBus()

    /// Controls procedural marimba audio playback (wired to the HUD speaker mute toggle).
    public var isEnabled: Bool = true {
        didSet {
            if !isEnabled {
                suspendAudioIfNeeded()
            }
        }
    }

    /// Controls iPhone Taptic Engine feedback independently of speaker mute so players
    /// who mute sound still feel crisp haptics on taps, boarding, and departures.
    public var isHapticsEnabled: Bool = true

    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let sampleRate: Double = 44_100
    private var isPlayerAttached = false
    private var isEngineStarted = false
    private var format: AVAudioFormat?
    private var cachedBuffers: [String: AVAudioPCMBuffer] = [:]
    private var isAudioSessionConfigured = false
    private var fanfareTasks: [Task<Void, Never>] = []
    private var lastTapHapticTime: TimeInterval = -.infinity
    private var lastBoardingHapticTime: TimeInterval = -.infinity
    private var lastAlertHapticTime: TimeInterval = -.infinity
    private var hapticFireCount: Int = 0
    private var hapticSequence: UInt64 = 0

    #if os(iOS)
    private var cachedHapticWindowID: ObjectIdentifier?
    private var cachedSelectionGenerator: UISelectionFeedbackGenerator?

    @available(iOS 17.5, *)
    private func activeKeyWindow() -> UIWindow? {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene,
                  windowScene.activationState == .foregroundActive else { continue }
            if let key = windowScene.windows.first(where: \.isKeyWindow) {
                return key
            }
            if let first = windowScene.windows.first {
                return first
            }
        }
        return nil
    }

    @available(iOS 17.5, *)
    private func viewAttachedSelectionGenerator() -> UISelectionFeedbackGenerator? {
        guard let window = activeKeyWindow() else { return nil }
        let wid = ObjectIdentifier(window)
        if cachedHapticWindowID == wid,
           let sel = cachedSelectionGenerator {
            return sel
        }
        let sel = UISelectionFeedbackGenerator(view: window)
        cachedHapticWindowID = wid
        cachedSelectionGenerator = sel
        return sel
    }
    #endif

    /// Exposed for energy/thermal regression tests to confirm the audio engine suspends when muted or backgrounded.
    public var isAudioEngineRunning: Bool { isEngineStarted }
    /// Exposed for tests to verify procedural tone buffers are cached rather than re-synthesized on every tap.
    public var cachedToneBufferCount: Int { cachedBuffers.count }
    /// Exposed for regression tests to verify haptics are rate-limited and gated by `isHapticsEnabled`.
    public var totalHapticsTriggered: Int { hapticFireCount }

    /// Minimum spacing between boarding ticks (`300 ms`) safely exceeds both single-wave
    /// cadence (`165 ms`) and wave+carousel-reload jitter (`230–270 ms`) while landing cleanly
    /// on continuous 2-wave beats (`330 ms`).
    public static let boardingHapticMinInterval: TimeInterval = 0.30

    public func resetHapticMetricsForTesting() {
        lastTapHapticTime = -.infinity
        lastBoardingHapticTime = -.infinity
        lastAlertHapticTime = -.infinity
        hapticFireCount = 0
        hapticSequence = 0
        hapticBus.latestTrigger = nil
    }

    /// Pre-arms the iOS Taptic Engine ahead of a bus arriving at the dock so the first
    /// boarding tick fires without cold hardware wake-up latency.
    public func prepareBoardingHaptics() {
        guard isHapticsEnabled else { return }
        #if os(iOS)
        if #available(iOS 17.5, *) {
            viewAttachedSelectionGenerator()?.prepare()
        }
        #endif
    }

    // Warm C-major pentatonic marimba scale across 2 octaves
    private let pentatonicHz: [Double] = [
        523.25, 587.33, 659.25, 783.99, 880.00,
        1046.50, 1174.66, 1318.51, 1567.98, 1760.00
    ]

    private init() {}

    /// Enforces `isHapticsEnabled` gating and a per-channel minimum cooldown so taps,
    /// boarding waves, and alerts never swallow each other and never buzz uncontrollably.
    @discardableResult
    private func emitHaptic(
        _ event: HapticEvent,
        lastTimestamp: inout TimeInterval,
        minInterval: TimeInterval,
        now: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) -> Bool {
        guard isHapticsEnabled else { return false }
        guard (now - lastTimestamp) >= minInterval else { return false }
        #if os(iOS)
        if event == .passengerBoard {
            // Never queue high-frequency boarding ticks onto SwiftUI's async `.sensoryFeedback` bus;
            // fire synchronously through a view-attached prepared generator while foreground-active.
            guard #available(iOS 17.5, *),
                  let selection = viewAttachedSelectionGenerator() else {
                return false
            }
            lastTimestamp = now
            hapticFireCount += 1
            hapticSequence &+= 1
            selection.selectionChanged()
            selection.prepare()
            return true
        }
        #endif
        lastTimestamp = now
        hapticFireCount += 1
        hapticSequence &+= 1
        hapticBus.latestTrigger = HapticSignalTrigger(sequence: hapticSequence, event: event)
        return true
    }

    /// Stops `AVAudioEngine` and deactivates the audio session when muted or backgrounded
    /// so the hardware audio DSP is not kept awake when inactive. Never called on a short
    /// foreground idle timer, because toggling `AVAudioSession` mid-gameplay stalls iOS Taptic Engine IPC.
    public func suspendAudioIfNeeded() {
        for task in fanfareTasks {
            task.cancel()
        }
        fanfareTasks.removeAll()
        guard isEngineStarted else { return }
        playerNode.stop()
        engine.pause()
        engine.stop()
        isEngineStarted = false
        isAudioSessionConfigured = false
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        #endif
    }

    private func ensureAudioReady() {
        guard !isEngineStarted else { return }
        #if os(iOS)
        if !isAudioSessionConfigured {
            try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
            try? AVAudioSession.sharedInstance().setActive(true)
            isAudioSessionConfigured = true
        }
        #endif
        let fmt = self.format ?? AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)
        guard let fmt else { return }
        self.format = fmt
        if !isPlayerAttached {
            engine.attach(playerNode)
            engine.connect(playerNode, to: engine.mainMixerNode, format: fmt)
            engine.mainMixerNode.outputVolume = 0.35
            isPlayerAttached = true
        }
        do {
            try engine.start()
            playerNode.play()
            isEngineStarted = true
        } catch {
            isEngineStarted = false
        }
    }

    private func playTone(frequencies: [Double], duration: Double, amplitude: Float = 0.22, harmonicMix: Double = 0.18) {
        guard isEnabled else { return }
        ensureAudioReady()
        guard isEngineStarted, let fmt = format else { return }

        let cacheKey = "\(frequencies)-\(duration)-\(amplitude)-\(harmonicMix)"
        let buffer: AVAudioPCMBuffer
        if let existing = cachedBuffers[cacheKey] {
            buffer = existing
        } else {
            let frameCount = AVAudioFrameCount(max(64, Int(sampleRate * duration)))
            guard let created = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: frameCount) else { return }
            created.frameLength = frameCount
            guard let channel = created.floatChannelData?[0] else { return }

            let norm = 1.0 / Double(max(1, frequencies.count))
            for i in 0..<Int(frameCount) {
                let t = Double(i) / sampleRate
                // Fast 4ms wooden attack + warm exponential marimba decay
                let attack = min(1.0, t / 0.004)
                let decay = exp(-t * (6.5 / max(0.06, duration)))
                let env = attack * decay

                var sample = 0.0
                for hz in frequencies {
                    let fund = sin(2.0 * .pi * hz * t)
                    let overtone = sin(2.0 * .pi * (hz * 2.0) * t) * harmonicMix * exp(-t * 18.0)
                    sample += (fund + overtone) * norm
                }
                channel[i] = Float(sample * env) * amplitude
            }
            cachedBuffers[cacheKey] = created
            buffer = created
        }

        playerNode.scheduleBuffer(buffer, at: nil, options: [.interrupts], completionHandler: nil)
    }

    public func playBusTap() {
        emitHaptic(.busTap, lastTimestamp: &lastTapHapticTime, minInterval: 0.06)
        playTone(frequencies: [392.0, 523.25], duration: 0.075, amplitude: 0.16, harmonicMix: 0.12)
    }

    public func playPassengerBoard(stepIndex: Int, at timestamp: TimeInterval? = nil) {
        // Throttled 300 ms minimum spacing suppresses single-wave (165 ms) and carousel-reload (230–270 ms) jitter pops.
        emitHaptic(
            .passengerBoard,
            lastTimestamp: &lastBoardingHapticTime,
            minInterval: Self.boardingHapticMinInterval,
            now: timestamp ?? ProcessInfo.processInfo.systemUptime
        )
        let idx = min(pentatonicHz.count - 1, max(0, stepIndex))
        playTone(frequencies: [pentatonicHz[idx]], duration: 0.13, amplitude: 0.20, harmonicMix: 0.22)
    }

    public func playBusDepart() {
        // Audio-only on departure so no delayed pop fires +165 ms after visual loading already finished.
        playTone(frequencies: [523.25, 659.25, 783.99], duration: 0.28, amplitude: 0.24, harmonicMix: 0.15)
    }

    public func playBlocked() {
        emitHaptic(.blocked, lastTimestamp: &lastAlertHapticTime, minInterval: 0.20)
        playTone(frequencies: [145.0, 118.0], duration: 0.11, amplitude: 0.22, harmonicMix: 0.08)
    }

    public func playBooster() {
        emitHaptic(.booster, lastTimestamp: &lastTapHapticTime, minInterval: 0.08)
        playTone(frequencies: [659.25, 987.77], duration: 0.20, amplitude: 0.20, harmonicMix: 0.20)
    }

    public func playLevelWin() {
        emitHaptic(.levelWin, lastTimestamp: &lastAlertHapticTime, minInterval: 0.25)
        for task in fanfareTasks {
            task.cancel()
        }
        fanfareTasks.removeAll()
        guard isEnabled else { return }
        let notes: [Double] = [523.25, 659.25, 783.99, 1046.50]
        for (i, hz) in notes.enumerated() {
            let task = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(i) * 95_000_000)
                guard let self, !Task.isCancelled, self.isEnabled else { return }
                self.playTone(frequencies: [hz, hz * 1.5], duration: 0.34, amplitude: 0.22, harmonicMix: 0.18)
            }
            fanfareTasks.append(task)
        }
    }

    public func playLevelLose() {
        emitHaptic(.levelLose, lastTimestamp: &lastAlertHapticTime, minInterval: 0.25)
        playTone(frequencies: [293.66, 261.63], duration: 0.32, amplitude: 0.18, harmonicMix: 0.08)
    }
}
