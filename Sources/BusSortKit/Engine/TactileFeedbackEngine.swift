import Foundation
import AVFoundation
#if os(iOS)
import UIKit
#endif

/// Procedural pentatonic marimba sound + iPhone Taptic Engine feedback engine (zero external assets).
/// Respects iOS silent switch via `.ambient` audio session and mixes cleanly with user music.
@MainActor
public final class TactileFeedbackEngine {
    public static let shared = TactileFeedbackEngine()

    public var isEnabled: Bool = true {
        didSet {
            if !isEnabled {
                suspendAudioIfNeeded()
            }
        }
    }

    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let sampleRate: Double = 44_100
    private var isPlayerAttached = false
    private var isEngineStarted = false
    private var format: AVAudioFormat?
    private var cachedBuffers: [String: AVAudioPCMBuffer] = [:]
    private var idleSuspendTask: Task<Void, Never>?
    private var fanfareTasks: [Task<Void, Never>] = []
    private var lastHapticTimestamp: TimeInterval = -.infinity
    private var hapticFireCount: Int = 0

    /// Exposed for energy/thermal regression tests to confirm the audio engine suspends when muted or backgrounded.
    public var isAudioEngineRunning: Bool { isEngineStarted }
    /// Exposed for tests to verify procedural tone buffers are cached rather than re-synthesized on every tap.
    public var cachedToneBufferCount: Int { cachedBuffers.count }
    /// Exposed for regression tests to verify haptics are rate-limited and gated by `isEnabled`.
    public var totalHapticsTriggered: Int { hapticFireCount }

    public func resetHapticMetricsForTesting() {
        lastHapticTimestamp = -.infinity
        hapticFireCount = 0
    }

    // Warm C-major pentatonic marimba scale across 2 octaves
    private let pentatonicHz: [Double] = [
        523.25, 587.33, 659.25, 783.99, 880.00,
        1046.50, 1174.66, 1318.51, 1567.98, 1760.00
    ]

    #if os(iOS)
    private let selectionHaptic = UISelectionFeedbackGenerator()
    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private let notificationHaptic = UINotificationFeedbackGenerator()
    #endif

    private init() {}

    /// Enforces `isEnabled` gating and a strict minimum cooldown between Taptic Engine pulses
    /// so rapid boarding waves or chained departures never cause continuous buzzing.
    @discardableResult
    private func consumeHapticBudget(
        minInterval: TimeInterval,
        now: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) -> Bool {
        guard isEnabled else { return false }
        guard (now - lastHapticTimestamp) >= minInterval else { return false }
        lastHapticTimestamp = now
        hapticFireCount += 1
        return true
    }

    /// Stops `AVAudioEngine` and deactivates the audio session when idle, muted, or backgrounded
    /// so the hardware audio DSP is not kept awake continuously.
    public func suspendAudioIfNeeded() {
        idleSuspendTask?.cancel()
        idleSuspendTask = nil
        for task in fanfareTasks {
            task.cancel()
        }
        fanfareTasks.removeAll()
        guard isEngineStarted else { return }
        playerNode.stop()
        engine.pause()
        engine.stop()
        isEngineStarted = false
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        #endif
    }

    private func scheduleIdleSuspend() {
        idleSuspendTask?.cancel()
        idleSuspendTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard let self, !Task.isCancelled else { return }
            self.suspendAudioIfNeeded()
        }
    }

    private func ensureAudioReady() {
        guard !isEngineStarted else { return }
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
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

        playerNode.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        scheduleIdleSuspend()
    }

    public func playBusTap() {
        if consumeHapticBudget(minInterval: 0.06) {
            #if os(iOS)
            lightImpact.impactOccurred(intensity: 0.65)
            #endif
        }
        playTone(frequencies: [392.0, 523.25], duration: 0.075, amplitude: 0.16, harmonicMix: 0.12)
    }

    public func playPassengerBoard(stepIndex: Int) {
        // Only emit a single subtle selection tick at the start of a boarding wave,
        // strictly throttled so automated boarding triads never buzz continuously.
        if stepIndex == 0 && consumeHapticBudget(minInterval: 0.35) {
            #if os(iOS)
            selectionHaptic.selectionChanged()
            #endif
        }
        let idx = min(pentatonicHz.count - 1, max(0, stepIndex))
        playTone(frequencies: [pentatonicHz[idx]], duration: 0.13, amplitude: 0.20, harmonicMix: 0.22)
    }

    public func playBusDepart() {
        if consumeHapticBudget(minInterval: 0.28) {
            #if os(iOS)
            mediumImpact.impactOccurred(intensity: 0.70)
            #endif
        }
        playTone(frequencies: [523.25, 659.25, 783.99], duration: 0.28, amplitude: 0.24, harmonicMix: 0.15)
    }

    public func playBlocked() {
        if consumeHapticBudget(minInterval: 0.25) {
            #if os(iOS)
            notificationHaptic.notificationOccurred(.warning)
            #endif
        }
        playTone(frequencies: [145.0, 118.0], duration: 0.11, amplitude: 0.22, harmonicMix: 0.08)
    }

    public func playBooster() {
        if consumeHapticBudget(minInterval: 0.12) {
            #if os(iOS)
            mediumImpact.impactOccurred(intensity: 0.80)
            #endif
        }
        playTone(frequencies: [659.25, 987.77], duration: 0.20, amplitude: 0.20, harmonicMix: 0.20)
    }

    public func playLevelWin() {
        if consumeHapticBudget(minInterval: 0.30) {
            #if os(iOS)
            notificationHaptic.notificationOccurred(.success)
            #endif
        }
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
        if consumeHapticBudget(minInterval: 0.30) {
            #if os(iOS)
            notificationHaptic.notificationOccurred(.error)
            #endif
        }
        playTone(frequencies: [293.66, 261.63], duration: 0.32, amplitude: 0.18, harmonicMix: 0.08)
    }
}
