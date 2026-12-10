import UIKit
import CoreHaptics

/// Phone vibration: a light tick for button presses and the game's rumble from the PS4.
final class Haptics {
    private var engine: CHHapticEngine?
    private var player: CHHapticPatternPlayer?
    private let light = UIImpactFeedbackGenerator(style: .light)

    private var supported: Bool { CHHapticEngine.capabilitiesForHardware().supportsHaptics }

    func tick() { light.impactOccurred() }

    /// `large` and `small` are the PS4's two motor strengths, 0...255.
    func rumble(large: Int, small: Int) {
        if large <= 0 && small <= 0 { stop(); return }
        let intensity = Float(max(large, small)) / 255
        let sharpness = Float(small) / Float(max(large + small, 1))
        play(intensity: intensity, sharpness: sharpness, duration: 0.4)
    }

    func stop() {
        try? player?.stop(atTime: CHHapticTimeImmediate)
        player = nil
    }

    private func play(intensity: Float, sharpness: Float, duration: TimeInterval) {
        guard supported else {
            light.impactOccurred(intensity: CGFloat(intensity))
            return
        }
        do {
            let engine = try ensureEngine()
            try? player?.stop(atTime: CHHapticTimeImmediate)
            let event = CHHapticEvent(
                eventType: .hapticContinuous,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
                ],
                relativeTime: 0,
                duration: duration)
            let pattern = try CHHapticPattern(events: [event], parameters: [])
            let newPlayer = try engine.makePlayer(with: pattern)
            try newPlayer.start(atTime: CHHapticTimeImmediate)
            player = newPlayer
        } catch {
            self.engine = nil
            player = nil
        }
    }

    private func ensureEngine() throws -> CHHapticEngine {
        if let engine = engine { return engine }
        let created = try CHHapticEngine()
        created.isAutoShutdownEnabled = true
        created.stoppedHandler = { [weak self] _ in self?.engine = nil; self?.player = nil }
        created.resetHandler = { [weak self] in self?.engine = nil; self?.player = nil }
        try created.start()
        engine = created
        return created
    }
}
