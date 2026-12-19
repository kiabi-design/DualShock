import Foundation
import GameController
import UIKit
import CoreMotion

/// Manages all external input sources (Bluetooth gamepad, keyboard) and merges with touch input.
final class InputManager {
    static let shared = InputManager()

    // MARK: - Public state
    private(set) var connectedGamepad: GCController?

    func forgetGamepad() {
        if let controller = connectedGamepad {
            clearGamepadInputs(controller)
            connectedGamepad = nil
            onGamepadStateChange?(nil)
        }
    }
    private(set) var connectedKeyboard: GCKeyboard?
    private(set) var connectedMouse: GCMouse?

    // Callbacks
    var onGamepadStateChange: ((GCController?) -> Void)?
    var onKeyboardStateChange: ((GCKeyboard?) -> Void)?
    var onMouseStateChange: ((GCMouse?) -> Void)?
    var onMergedInput: ((PadState) -> Void)?

    // Touch input (from ControllerView)
    private var touchInput = PadState()

    // Gamepad input
    private var gamepadInput = PadState()

    // Keyboard input
    private var keyboardInput = PadState()

    // Mouse input
    internal var mouseInput = PadState()

    // Gyro steering input (merged into left stick X)
    private var gyroSteeringInput = PadState()

    // Gyro steering (phone tilt -> left stick X for racing games)
    private var motionManager: CMMotionManager?
    private var _gyroSteeringEnabled = false
    private var _gyroSteeringSensitivity: Double = 1.0  // multiplier
    private var _gyroSteeringDeadzone: Double = 0.05   // radians (~3 degrees)
    private var _gyroSteeringSmoothing: Double = 0.85  // low-pass filter (0-1)
    private var gyroSteeringZeroRoll: Double = 0      // calibrated zero offset
    private var gyroSteeringLastLX: Double = 128      // smoothed output
    private var gyroSteeringCurrentAngle: Double?     // latest wheel angle (for calibration)
    private var _gyroSteeringTarget: GyroTarget = .left // which stick the gyro replaces
    private var gyroSteeringZeroPitch: Double = 0      // calibrated forward/back tilt
    private var gyroSteeringLastLY: Double = 128       // smoothed output Y
    private var gyroSteeringCurrentPitch: Double?      // latest forward/back tilt (for calibration)
    // Right stick (camera) works on how fast the phone moves, not on how far it is tilted
    private var gyroRateBiasWheel: Double = 0          // calibrated sensor drift
    private var gyroRateBiasTilt: Double = 0
    private var gyroRateWheelAvg: Double = 0           // slow average of the raw rates (for calibration)
    private var gyroRateTiltAvg: Double = 0

    // Gamepad's own gyroscope (DualShock 4 / DualSense motion sensors) drives the right stick (camera / aim)
    private var _gamepadGyroEnabled = false
    private var _gamepadGyroInvertX = false
    private var _gamepadGyroInvertY = false
    private var gamepadGyroInput = PadState()
    // Touch camera (swipe on the right part of the screen): added on top of every other camera source
    private var swipeRX = 128
    private var swipeRY = 128
    private var gamepadGyroLastX: Double = 128
    private var gamepadGyroLastY: Double = 128

    // Camera inversion: applies to everything that moves the right stick (gyro, mouse, sticks)
    private var _cameraInvertX = false
    private var _cameraInvertY = false

    // Keyboard: WASD as the left stick, GTA-style vehicle mode
    private var _keyboardWASDStick = true
    private var kbDir = (up: false, down: false, left: false, right: false)
    private var mappedL2: Int = 0
    private var mappedR2: Int = 0
    private var pressedKinds: [String: Kind] = [:]

    // Mouse look: accumulated movement is turned into stick deflection 60 times a second
    private var mouseAccumX = 0.0
    private var mouseAccumY = 0.0
    private var mouseTimer: Timer?
    private var scrollClearWork: DispatchWorkItem?

    // Public getters
    /// Called when gyro steering is switched from the on-screen button.
    /// Which stick the gyro drives (both axes). Only one stick at a time, so there are never conflicts.
    enum GyroTarget: String { case left, right }

    var onGyroSteeringChange: ((Bool) -> Void)?
    var isGyroSteeringEnabled: Bool { _gyroSteeringEnabled }
    var gyroSteeringTarget: GyroTarget { _gyroSteeringTarget }
    var gyroSteeringEnabled: Bool { _gyroSteeringEnabled }
    var cameraInvertX: Bool { _cameraInvertX }
    var cameraInvertY: Bool { _cameraInvertY }
    var keyboardWASDStick: Bool { _keyboardWASDStick }
    var gamepadGyroEnabled: Bool { _gamepadGyroEnabled }
    var gamepadGyroInvertX: Bool { _gamepadGyroInvertX }
    var gamepadGyroInvertY: Bool { _gamepadGyroInvertY }
    /// True when the connected gamepad reports rotation rate (DualShock 4, DualSense, ...).
    var gamepadHasMotion: Bool { connectedGamepad?.motion?.hasRotationRate ?? false }
    private var gamepadGyroActive: Bool { _gamepadGyroEnabled && gamepadHasMotion }
    var gyroSteeringSensitivity: Double { _gyroSteeringSensitivity }
    var gyroSteeringDeadzone: Double { _gyroSteeringDeadzone }
    var gyroSteeringSmoothing: Double { _gyroSteeringSmoothing }

    // Mouse mode: shooter (mouse = right stick + L2/R2) or racing (mouse = right stick only)
    enum MouseMode: String { case shooter, racing
        var title: String {
            switch self {
            case .shooter: return "Shooter"
            case .racing: return "Racing"
            }
        }
        func select() { UserDefaults.standard.set(rawValue, forKey: "mouseMode") }
    }
    private var mouseMode: MouseMode {
        get {
            let raw = UserDefaults.standard.string(forKey: "mouseMode") ?? "shooter"
            return MouseMode(rawValue: raw) ?? .shooter
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "mouseMode") }
    }

    // Key mapping: KeyCode -> Kind
    // KeyCode is a string like "KeyW", "ArrowUp", "Space", etc.
    private var keyMapping: [String: Kind] = [:]

    private init() {
        setupGameControllerObservers()
        setupKeyboardObservers()
        setupMouseObservers()
        loadGyroSteeringSettings()
        loadExtraSettings()
        loadKeyMapping()
        if keyMapping.isEmpty { setupDefaultKeyMapping() }
    }

    private func loadExtraSettings() {
        let defaults = UserDefaults.standard
        _cameraInvertX = defaults.bool(forKey: "cameraInvertX")
        _cameraInvertY = defaults.bool(forKey: "cameraInvertY")
        _keyboardWASDStick = defaults.object(forKey: "keyboardWASDStick") != nil ? defaults.bool(forKey: "keyboardWASDStick") : true
    }

    /// Camera swipe from the screen. It is ADDED to the right stick, so it never overrides the gyroscope,
    /// the mouse or a physical stick: they all work together.
    func setCameraSwipe(rx: Int, ry: Int) {
        guard rx != swipeRX || ry != swipeRY else { return }
        swipeRX = rx
        swipeRY = ry
        mergeAndEmit()
    }

    /// Global camera inversion for every camera source (gyro, gamepad gyro, mouse, sticks).
    func setCameraInvert(x: Bool, y: Bool) {
        _cameraInvertX = x
        _cameraInvertY = y
        UserDefaults.standard.set(x, forKey: "cameraInvertX")
        UserDefaults.standard.set(y, forKey: "cameraInvertY")
        mergeAndEmit()
    }

    /// WASD = left stick (default) or WASD = D-pad.
    func setKeyboardWASDStick(_ on: Bool) {
        _keyboardWASDStick = on
        UserDefaults.standard.set(on, forKey: "keyboardWASDStick")
        kbDir = (false, false, false, false)
        applyWASDMapping()
        saveKeyMapping()
        updateKeyboardMovement()
    }

    private func applyWASDMapping() {
        let dpad: [(String, Kind)] = [("KeyW", .up), ("KeyA", .left), ("KeyS", .down), ("KeyD", .right)]
        for (code, kind) in dpad {
            if _keyboardWASDStick { keyMapping.removeValue(forKey: code) } else { keyMapping[code] = kind }
        }
    }

    // MARK: - Gyro Steering

    private func loadGyroSteeringSettings() {
        _gyroSteeringEnabled = UserDefaults.standard.bool(forKey: "gyroSteeringEnabled")
        // A stored 0 is a legitimate value (e.g. zero deadzone), so only fall back when nothing was saved.
        let defaults = UserDefaults.standard
        _gyroSteeringSensitivity = defaults.object(forKey: "gyroSteeringSensitivity") != nil ? defaults.double(forKey: "gyroSteeringSensitivity") : 1.0
        _gyroSteeringDeadzone = defaults.object(forKey: "gyroSteeringDeadzone") != nil ? defaults.double(forKey: "gyroSteeringDeadzone") : 0.05
        _gyroSteeringSmoothing = defaults.object(forKey: "gyroSteeringSmoothing") != nil ? defaults.double(forKey: "gyroSteeringSmoothing") : 0.85
        gyroSteeringZeroRoll = UserDefaults.standard.double(forKey: "gyroSteeringZeroAngle")
        gyroSteeringZeroPitch = defaults.double(forKey: "gyroSteeringZeroPitch")
        _gyroSteeringTarget = GyroTarget(rawValue: defaults.string(forKey: "gyroSteeringTarget") ?? "") ?? .left
        _gamepadGyroEnabled = defaults.bool(forKey: "gamepadGyroEnabled")
        _gamepadGyroInvertX = defaults.bool(forKey: "gamepadGyroInvertX")
        _gamepadGyroInvertY = defaults.bool(forKey: "gamepadGyroInvertY")
        if _gyroSteeringEnabled {
            startGyroSteering()
        }
    }

    /// Dragging a slider fires dozens of changes a second; writing all gyro keys for each one kept the main
    /// thread busy (the same thread that sends the controller input). Saved once the slider settles.
    private var gyroSaveWork: DispatchWorkItem?

    private func scheduleGyroSettingsSave() {
        gyroSaveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveGyroSteeringSettings() }
        gyroSaveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    private func saveGyroSteeringSettings() {
        UserDefaults.standard.set(_gyroSteeringEnabled, forKey: "gyroSteeringEnabled")
        UserDefaults.standard.set(_gyroSteeringSensitivity, forKey: "gyroSteeringSensitivity")
        UserDefaults.standard.set(_gyroSteeringDeadzone, forKey: "gyroSteeringDeadzone")
        UserDefaults.standard.set(_gyroSteeringSmoothing, forKey: "gyroSteeringSmoothing")
        UserDefaults.standard.set(gyroSteeringZeroRoll, forKey: "gyroSteeringZeroAngle")
        UserDefaults.standard.set(gyroSteeringZeroPitch, forKey: "gyroSteeringZeroPitch")
        UserDefaults.standard.set(_gyroSteeringTarget.rawValue, forKey: "gyroSteeringTarget")
    }

    func toggleGyroSteering() {
        _gyroSteeringEnabled.toggle()
        onGyroSteeringChange?(_gyroSteeringEnabled)
        saveGyroSteeringSettings()
        if _gyroSteeringEnabled {
            startGyroSteering()
        } else {
            stopGyroSteering()
        }
    }

    /// nil = gyro off, otherwise gyro replaces that stick completely (the other stick is untouched).
    func setGyroSteering(target: GyroTarget?) {
        guard let target = target else {
            setGyroSteeringEnabled(false)
            onGyroSteeringChange?(false)
            return
        }
        if target != _gyroSteeringTarget { gyroRateBiasWheel = 0; gyroRateBiasTilt = 0 }
        _gyroSteeringTarget = target
        if _gyroSteeringEnabled {
            saveGyroSteeringSettings()
            mergeAndEmit()   // the previously driven stick goes back to its normal sources immediately
        } else {
            setGyroSteeringEnabled(true)
        }
        onGyroSteeringChange?(true)
    }

    func setGyroSteeringEnabled(_ enabled: Bool) {
        guard _gyroSteeringEnabled != enabled else { return }
        _gyroSteeringEnabled = enabled
        saveGyroSteeringSettings()
        if enabled {
            startGyroSteering()
        } else {
            stopGyroSteering()
        }
    }

    func setGyroSteeringSensitivity(_ value: Double) {
        _gyroSteeringSensitivity = max(0.1, min(3.0, value))
        scheduleGyroSettingsSave()
    }

    func setGyroSteeringDeadzone(_ value: Double) {
        _gyroSteeringDeadzone = max(0, min(0.3, value))
        scheduleGyroSettingsSave()
    }

    func setGyroSteeringSmoothing(_ value: Double) {
        _gyroSteeringSmoothing = max(0, min(0.99, value))
        scheduleGyroSettingsSave()
    }

    func setGamepadGyroEnabled(_ enabled: Bool) {
        _gamepadGyroEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "gamepadGyroEnabled")
        applyGamepadMotion()
    }

    func setGamepadGyroInvert(x: Bool, y: Bool) {
        _gamepadGyroInvertX = x
        _gamepadGyroInvertY = y
        UserDefaults.standard.set(x, forKey: "gamepadGyroInvertX")
        UserDefaults.standard.set(y, forKey: "gamepadGyroInvertY")
    }

    /// Back to factory values (used by "Reset All" in Settings so the cached values don't overwrite the reset).
    func resetGyroSteeringSettings() {
        let wasEnabled = _gyroSteeringEnabled
        _gyroSteeringEnabled = false
        _gyroSteeringSensitivity = 1.0
        _gyroSteeringDeadzone = 0.05
        _gyroSteeringSmoothing = 0.85
        gyroSteeringZeroRoll = 0
        gyroSteeringZeroPitch = 0
        _gyroSteeringTarget = .left
        _gamepadGyroInvertX = false
        _gamepadGyroInvertY = false
        UserDefaults.standard.set(false, forKey: "gamepadGyroInvertX")
        UserDefaults.standard.set(false, forKey: "gamepadGyroInvertY")
        setGamepadGyroEnabled(false)
        saveGyroSteeringSettings()
        if wasEnabled { stopGyroSteering() }
    }

    func calibrateGyroSteeringZero() {
        // Current hold position becomes the stick center (wheel angle and forward/back tilt)
        if let angle = gyroSteeringCurrentAngle { gyroSteeringZeroRoll = angle }
        if let pitch = gyroSteeringCurrentPitch { gyroSteeringZeroPitch = pitch }
        // Camera mode: hold the phone still while calibrating and the small constant drift of the sensor is removed
        if abs(gyroRateWheelAvg) < 0.3 && abs(gyroRateTiltAvg) < 0.3 {
            gyroRateBiasWheel = gyroRateWheelAvg
            gyroRateBiasTilt = gyroRateTiltAvg
        }
        saveGyroSteeringSettings()
    }

    private func startGyroSteering() {
        guard motionManager == nil else { return }
        let manager = CMMotionManager()
        guard manager.isDeviceMotionAvailable else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 60.0  // 60 Hz
        motionManager = manager

        // Gravity only, no magnetometer needed. Delivered on the main queue so all input state
        // is touched from one thread.
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self = self, let motion = motion, self._gyroSteeringEnabled else { return }
            self.processGyroSteering(motion)
        }
    }

    private func stopGyroSteering() {
        motionManager?.stopDeviceMotionUpdates()
        motionManager = nil
        gyroSteeringCurrentAngle = nil
        gyroSteeringCurrentPitch = nil
        gyroRateBiasWheel = 0; gyroRateBiasTilt = 0; gyroRateWheelAvg = 0; gyroRateTiltAvg = 0
        // Reset the left stick to center when disabled
        gyroSteeringLastLX = 128
        gyroSteeringLastLY = 128
        gyroSteeringInput.lx = 128
        gyroSteeringInput.ly = 128
        mergeAndEmit()
    }

    /// Steering-wheel angle in radians (positive = turned right / clockwise as seen by the player),
    /// taken from the gravity vector: rotation of the phone around the screen normal. Works in both
    /// landscape orientations; nil when the phone lies flat.
    private func wheelAngle(from gravity: CMAcceleration) -> Double? {
        let gx = gravity.x, gy = gravity.y
        guard hypot(gx, gy) > 0.35 else { return nil }
        return gx < 0 ? atan2(-gy, -gx) : atan2(gy, gx)
    }

    /// Forward/back tilt in radians (positive = top edge tilted away from the player), also from gravity.
    private func tiltPitch(from gravity: CMAcceleration) -> Double {
        return atan2(-gravity.z, hypot(gravity.x, gravity.y))
    }

    /// Angle difference wrapped into -pi...pi so crossing +-180 degrees can't flip the stick.
    private func wrapped(_ angle: Double) -> Double {
        var a = angle
        while a > .pi { a -= 2 * .pi }
        while a < -.pi { a += 2 * .pi }
        return a
    }

    /// Deadzone is removed from the range (the stick starts at 0, no jump); full deflection at ~30 degrees,
    /// scaled by sensitivity. Result is -1...1.
    private func normalizedAxis(_ delta: Double) -> Double {
        let magnitude = abs(delta)
        guard magnitude > _gyroSteeringDeadzone else { return 0 }
        let signed = (delta < 0 ? -1.0 : 1.0) * (magnitude - _gyroSteeringDeadzone)
        let fullLock: Double = 0.52
        return max(-1.0, min(1.0, signed / fullLock * _gyroSteeringSensitivity))
    }

    /// Rotation speed (rad/s) to stick deflection -1...1. Full deflection at ~2 rad/s (115 deg/s) with sensitivity 1.0;
    /// the deadzone is a speed threshold here (small movements and sensor noise are ignored).
    private func normalizedRate(_ rate: Double) -> Double {
        let magnitude = abs(rate)
        guard magnitude > _gyroSteeringDeadzone else { return 0 }
        let fullRate: Double = 2.0
        let signed = (rate < 0 ? -1.0 : 1.0) * (magnitude - _gyroSteeringDeadzone)
        return max(-1.0, min(1.0, signed / fullRate * _gyroSteeringSensitivity))
    }

    private func processGyroSteering(_ motion: CMDeviceMotion) {
        if _gyroSteeringTarget == .right {
            processPhoneAim(motion)
            return
        }

        // Left stick (wheel): the stick follows the tilt angle itself
        guard let angle = wheelAngle(from: motion.gravity) else {
            // Flat on a table: behave as centered
            gyroSteeringCurrentAngle = nil
            gyroSteeringCurrentPitch = nil
            applySteering(x: 0, y: 0, rateMode: false)
            return
        }
        let pitch = tiltPitch(from: motion.gravity)
        gyroSteeringCurrentAngle = angle
        gyroSteeringCurrentPitch = pitch

        let x = normalizedAxis(wrapped(angle - gyroSteeringZeroRoll))
        // Top edge toward the player = stick up, away = stick down (up = smaller Y on PS4)
        let y = normalizedAxis(pitch - gyroSteeringZeroPitch)
        applySteering(x: x, y: y, rateMode: false)
    }

    /// Right stick: real gyro aiming (like a handheld console). Turning the whole phone left/right around the
    /// vertical axis moves the camera horizontally, tipping it up/down moves it vertically. The stick follows how
    /// fast the phone moves, so the camera stops the moment the phone stops. It does not matter how the phone is
    /// held, and rotating it like a steering wheel (around the screen axis) does nothing special.
    private func processPhoneAim(_ motion: CMDeviceMotion) {
        let w = motion.rotationRate
        let g = motion.gravity
        let len = max(1e-6, (g.x * g.x + g.y * g.y + g.z * g.z).squareRoot())
        let gx = g.x / len, gy = g.y / len, gz = g.z / len

        // Turning right (clockwise seen from above) = rotation along the gravity direction
        let turn = w.x * gx + w.y * gy + w.z * gz

        // Left-right axis of the screen in landscape is the device y axis; make it horizontal
        let side: Double = gx < 0 ? -1 : 1
        let dot = side * gy
        var lx = -dot * gx, ly = side - dot * gy, lz = -dot * gz
        let ll = (lx * lx + ly * ly + lz * lz).squareRoot()
        var pitchUp = 0.0
        if ll > 0.2 {
            lx /= ll; ly /= ll; lz /= ll
            // Positive = top edge moving away from the player
            pitchUp = -(w.x * lx + w.y * ly + w.z * lz)
        }

        gyroRateWheelAvg += (turn - gyroRateWheelAvg) * 0.1
        gyroRateTiltAvg += (pitchUp - gyroRateTiltAvg) * 0.1
        let x = normalizedRate(turn - gyroRateBiasWheel)
        let y = normalizedRate(pitchUp - gyroRateBiasTilt)
        applySteering(x: x, y: y, rateMode: true)
    }

    /// Both axes of the stick, -1...1 each.
    private func applySteering(x: Double, y: Double, rateMode: Bool) {
        let targetX = min(255, max(1, 128 + x * 127))
        let targetY = min(255, max(1, 128 + y * 127))
        if rateMode {
            // No coasting: when the phone stops the stick is centered at once; only light smoothing while moving.
            let s = _gyroSteeringSmoothing * 0.3
            gyroSteeringLastLX = x == 0 ? 128 : gyroSteeringLastLX * s + targetX * (1 - s)
            gyroSteeringLastLY = y == 0 ? 128 : gyroSteeringLastLY * s + targetY * (1 - s)
        } else {
            gyroSteeringLastLX = gyroSteeringLastLX * _gyroSteeringSmoothing + targetX * (1 - _gyroSteeringSmoothing)
            gyroSteeringLastLY = gyroSteeringLastLY * _gyroSteeringSmoothing + targetY * (1 - _gyroSteeringSmoothing)
        }
        gyroSteeringInput.lx = Int(gyroSteeringLastLX.rounded())
        gyroSteeringInput.ly = Int(gyroSteeringLastLY.rounded())
        mergeAndEmit()
    }

    // MARK: - Gamepad

    private func setupGameControllerObservers() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(controllerDidConnect(_:)),
            name: .GCControllerDidConnect,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(controllerDidDisconnect(_:)),
            name: .GCControllerDidDisconnect,
            object: nil
        )

        // Check for already connected controllers
        for controller in GCController.controllers() {
            controllerDidConnect(Notification(name: .GCControllerDidConnect, object: controller))
        }
    }

    @objc private func controllerDidConnect(_ notification: Notification) {
        guard let controller = notification.object as? GCController else { return }
        print("[InputManager] Gamepad connected: \(controller.vendorName ?? "Unknown")")

        // Prefer gamepads over other controller types (mouse, keyboard via GCController)
        guard controller.extendedGamepad != nil || controller.microGamepad != nil else { return }

        // A full gamepad (Xbox, DualShock, DualSense, ...) that has just been plugged in or paired takes over
        // from the previous one at once. A remote-style micro gamepad never replaces a full one.
        if let current = connectedGamepad {
            if current === controller { return }
            if controller.extendedGamepad == nil && current.extendedGamepad != nil { return }
            clearGamepadInputs(current)
        }
        connectedGamepad = controller
        setupGamepadInputs(controller)
        onGamepadStateChange?(controller)
    }

    @objc private func controllerDidDisconnect(_ notification: Notification) {
        guard let controller = notification.object as? GCController else { return }
        print("[InputManager] Gamepad disconnected: \(controller.vendorName ?? "Unknown")")

        if connectedGamepad === controller {
            clearGamepadInputs(controller)
            connectedGamepad = nil
            onGamepadStateChange?(nil)
            // Another gamepad is still attached (e.g. cable pulled, Bluetooth one still on): use it
            let rest = GCController.controllers().filter { $0 !== controller }
            if let next = rest.first(where: { $0.extendedGamepad != nil }) ?? rest.first(where: { $0.microGamepad != nil }) {
                controllerDidConnect(Notification(name: .GCControllerDidConnect, object: next))
            }
        }
    }

    private func setupGamepadInputs(_ controller: GCController) {
        // Extended gamepad (full layout: 2 sticks, D-pad, 4 face, 4 triggers, 4 buttons)
        if let ext = controller.extendedGamepad {
            // Xbox / PS buttons would otherwise open Control Center, the screenshot menu and so on:
            // while the app is in front they belong to the game.
            ext.buttonHome?.preferredSystemGestureState = .disabled
            ext.buttonMenu.preferredSystemGestureState = .disabled
            ext.buttonOptions?.preferredSystemGestureState = .disabled
            ext.valueChangedHandler = { [weak self] _, _ in
                self?.processExtendedGamepad(ext)
            }
            // Take the current position right away (sticks held while connecting)
            processExtendedGamepad(ext)
        }
        // Micro gamepad (Apple TV remote style)
        else if let micro = controller.microGamepad {
            micro.valueChangedHandler = { [weak self] _, _ in
                self?.processMicroGamepad(micro)
            }
        }
        applyGamepadMotion()
    }

    /// Starts or stops the gamepad's own motion sensors depending on the setting.
    private func applyGamepadMotion() {
        guard let controller = connectedGamepad, let motion = controller.motion else { return }
        if _gamepadGyroEnabled && motion.hasRotationRate {
            motion.sensorsActive = true
            motion.valueChangedHandler = { [weak self] m in
                self?.processGamepadMotion(m)
            }
        } else {
            motion.valueChangedHandler = nil
            motion.sensorsActive = false
            gamepadGyroLastX = 128
            gamepadGyroLastY = 128
            gamepadGyroInput.lx = 128
            gamepadGyroInput.ly = 128
            mergeAndEmit()
        }
    }

    /// Gamepad gyro -> right stick, "aim" style: the stick follows how fast the controller is turned, so the
    /// camera moves while the controller moves and stops when it stops. Uses the same sensitivity, deadzone and
    /// smoothing as the phone gyroscope. Axes: turning right / tipping the front up are positive before inversion.
    private func processGamepadMotion(_ motion: GCMotion) {
        let w = motion.rotationRate
        var turn: Double
        var pitchUp: Double
        if motion.hasGravityAndUserAcceleration {
            // Split the rotation into "around the vertical" (turn) and "around the left-right axis" (pitch)
            // with the gravity vector, so it works however the controller is held.
            let g = motion.gravity
            let len = max(1e-6, (g.x * g.x + g.y * g.y + g.z * g.z).squareRoot())
            let gx = g.x / len, gy = g.y / len, gz = g.z / len
            turn = w.x * gx + w.y * gy + w.z * gz
            // The controller's x axis made horizontal = the left-right axis
            var lx = 1 - gx * gx, ly = -gx * gy, lz = -gx * gz
            let ll = (lx * lx + ly * ly + lz * lz).squareRoot()
            if ll > 0.2 {
                lx /= ll; ly /= ll; lz /= ll
                pitchUp = w.x * lx + w.y * ly + w.z * lz
            } else {
                pitchUp = 0
            }
        } else {
            turn = -w.y
            pitchUp = w.x
        }
        if _gamepadGyroInvertX { turn = -turn }
        if _gamepadGyroInvertY { pitchUp = -pitchUp }

        let x = normalizedRate(turn)
        let y = -normalizedRate(pitchUp)
        let targetX = min(255, max(1, 128 + x * 127))
        let targetY = min(255, max(1, 128 + y * 127))
        // Same as the phone camera mode: centered at once when the controller stops
        let smoothing = _gyroSteeringSmoothing * 0.3
        gamepadGyroLastX = x == 0 ? 128 : gamepadGyroLastX * smoothing + targetX * (1 - smoothing)
        gamepadGyroLastY = y == 0 ? 128 : gamepadGyroLastY * smoothing + targetY * (1 - smoothing)
        gamepadGyroInput.lx = Int(gamepadGyroLastX.rounded())
        gamepadGyroInput.ly = Int(gamepadGyroLastY.rounded())
        mergeAndEmit()
    }

    private func clearGamepadInputs(_ controller: GCController) {
        controller.extendedGamepad?.valueChangedHandler = nil
        controller.microGamepad?.valueChangedHandler = nil
        controller.motion?.valueChangedHandler = nil
        controller.motion?.sensorsActive = false
        gamepadGyroLastX = 128
        gamepadGyroLastY = 128
        gamepadGyroInput = PadState()
        gamepadInput = PadState()
        mergeAndEmit()
    }

    private func processExtendedGamepad(_ ext: GCExtendedGamepad) {
        var s = PadState()

        // Sticks. Xbox sticks rest a few percent off center; without a deadzone that drift would permanently
        // override the on-screen sticks, so the center is cut out and the rest is rescaled.
        let left = stickWithDeadzone(ext.leftThumbstick.xAxis.value, ext.leftThumbstick.yAxis.value)
        s.lx = clamp255(128 + Int(left.x * 127))
        s.ly = clamp255(128 - Int(left.y * 127))

        let right = stickWithDeadzone(ext.rightThumbstick.xAxis.value, ext.rightThumbstick.yAxis.value)
        s.rx = clamp255(128 + Int(right.x * 127))
        s.ry = clamp255(128 - Int(right.y * 127))

        // D-pad (separate from left stick on extended gamepad)
        if ext.dpad.up.isPressed { s.buttons |= Kind.up.bit }
        if ext.dpad.down.isPressed { s.buttons |= Kind.down.bit }
        if ext.dpad.left.isPressed { s.buttons |= Kind.left.bit }
        if ext.dpad.right.isPressed { s.buttons |= Kind.right.bit }

        // Face buttons
        if ext.buttonA.isPressed { s.buttons |= Kind.cross.bit }      // A = Cross
        if ext.buttonB.isPressed { s.buttons |= Kind.circle.bit }     // B = Circle
        if ext.buttonX.isPressed { s.buttons |= Kind.square.bit }     // X = Square
        if ext.buttonY.isPressed { s.buttons |= Kind.triangle.bit }   // Y = Triangle

        // Triggers
        if ext.leftShoulder.isPressed { s.buttons |= Kind.l1.bit }
        if ext.rightShoulder.isPressed { s.buttons |= Kind.r1.bit }
        s.l2 = Int(ext.leftTrigger.value * 255)
        s.r2 = Int(ext.rightTrigger.value * 255)
        // Xbox triggers are analog only: the digital L2 / R2 bit is set once they are pressed a little
        if s.l2 > 30 || ext.leftTrigger.isPressed { s.buttons |= Kind.l2.bit }
        if s.r2 > 30 || ext.rightTrigger.isPressed { s.buttons |= Kind.r2.bit }

        // Stick clicks
        if ext.leftThumbstickButton?.isPressed ?? false { s.buttons |= Kind.l3.bit }
        if ext.rightThumbstickButton?.isPressed ?? false { s.buttons |= Kind.r3.bit }

        // Menu buttons
        if ext.buttonMenu.isPressed { s.buttons |= Kind.options.bit }            // Xbox Menu = Options
        if ext.buttonOptions?.isPressed ?? false { s.buttons |= Kind.share.bit } // Xbox View = Share
        if ext.buttonHome?.isPressed ?? false { s.buttons |= Kind.ps.bit }       // Xbox logo = PS

        gamepadInput = s
        mergeAndEmit()
    }

    /// Radial deadzone: the center is cut out, the rest is stretched back to 0...1 so the stick does not jump.
    private func stickWithDeadzone(_ x: Float, _ y: Float) -> (x: Float, y: Float) {
        let deadzone: Float = 0.12
        let len = (x * x + y * y).squareRoot()
        if len <= deadzone { return (0, 0) }
        let k = min(1, (len - deadzone) / (1 - deadzone)) / len
        return (x * k, y * k)
    }

    private func processMicroGamepad(_ micro: GCMicroGamepad) {
        var s = PadState()

        // D-pad / touch surface
        s.lx = clamp255(128 + Int(micro.dpad.xAxis.value * 127))
        s.ly = clamp255(128 - Int(micro.dpad.yAxis.value * 127))

        // Button A
        if micro.buttonA.isPressed { s.buttons |= Kind.cross.bit }

        // Button X (menu)
        if micro.buttonX.isPressed { s.buttons |= Kind.options.bit }

        gamepadInput = s
        mergeAndEmit()
    }

    // MARK: - Keyboard

    private func setupKeyboardObservers() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(keyboardDidConnect(_:)),
            name: .GCKeyboardDidConnect,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(keyboardDidDisconnect(_:)),
            name: .GCKeyboardDidDisconnect,
            object: nil
        )

        // Check for already connected keyboards
        if let keyboard = GCKeyboard.coalesced {
            keyboardDidConnect(Notification(name: .GCKeyboardDidConnect, object: keyboard))
        }
    }

    @objc private func keyboardDidConnect(_ notification: Notification) {
        guard let keyboard = notification.object as? GCKeyboard else { return }
        print("[InputManager] Keyboard connected")

        connectedKeyboard = keyboard
        setupKeyboardInputs(keyboard)
        onKeyboardStateChange?(keyboard)
    }

    @objc private func keyboardDidDisconnect(_ notification: Notification) {
        guard let keyboard = notification.object as? GCKeyboard else { return }
        print("[InputManager] Keyboard disconnected")

        if connectedKeyboard === keyboard {
            clearKeyboardInputs(keyboard)
            connectedKeyboard = nil
            onKeyboardStateChange?(nil)
        }
    }

    private func setupKeyboardInputs(_ keyboard: GCKeyboard) {
        // Use coalesced keyboard for all key events
        // Handler signature: (GCKeyboardInput, GCKey, GCKeyCode, Bool)
        // GCKeyCode is the USB HID usage code type
        GCKeyboard.coalesced?.keyboardInput?.keyChangedHandler = { [weak self] _, _, keyCode, pressed in
            self?.processKey(keyCode, pressed: pressed)
        }
    }

    private func clearKeyboardInputs(_ keyboard: GCKeyboard) {
        keyboard.keyboardInput?.keyChangedHandler = nil
        keyboardInput = PadState()
        mergeAndEmit()
    }

    // MARK: - Mouse

    private func setupMouseObservers() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(mouseDidConnect(_:)),
            name: .GCMouseDidConnect,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(mouseDidDisconnect(_:)),
            name: .GCMouseDidDisconnect,
            object: nil
        )

        // Check for already connected mice
        for controller in GCController.controllers() {
            if let mouse = controller as? GCMouse {
                mouseDidConnect(Notification(name: .GCMouseDidConnect, object: mouse))
            }
        }
    }

    @objc private func mouseDidConnect(_ notification: Notification) {
        guard let mouse = notification.object as? GCMouse else { return }
        print("[InputManager] Mouse connected")

        connectedMouse = mouse
        setupMouseInputs(mouse)
        onMouseStateChange?(mouse)
    }

    @objc private func mouseDidDisconnect(_ notification: Notification) {
        guard let mouse = notification.object as? GCMouse else { return }
        print("[InputManager] Mouse disconnected")

        if connectedMouse === mouse {
            clearMouseInputs(mouse)
            connectedMouse = nil
            onMouseStateChange?(nil)
        }
    }

    private func setupMouseInputs(_ mouse: GCMouse) {
        // Mouse movement -> right stick
        // Handler signature: (GCMouseInput, Float, Float) - deltaX, deltaY are Float
        mouse.mouseInput?.mouseMovedHandler = { [weak self] _, deltaX, deltaY in
            self?.processMouseMove(deltaX: Double(deltaX), deltaY: Double(deltaY))
        }

        // Mouse buttons: leftButton is non-optional, rightButton/middleButton are optional
        mouse.mouseInput?.leftButton.valueChangedHandler = { [weak self] _, _, pressed in
            self?.processMouseButton(.left, pressed: pressed)
        }
        mouse.mouseInput?.rightButton?.valueChangedHandler = { [weak self] _, _, pressed in
            self?.processMouseButton(.right, pressed: pressed)
        }
        mouse.mouseInput?.middleButton?.valueChangedHandler = { [weak self] _, _, pressed in
            self?.processMouseButton(.middle, pressed: pressed)
        }

        // Scroll wheel - GCDeviceCursor is non-optional
        mouse.mouseInput?.scroll.valueChangedHandler = { [weak self] _, xValue, yValue in
            self?.processMouseScroll(xValue: Double(xValue), yValue: Double(yValue))
        }
        startMouseTimer()
    }

    private func clearMouseInputs(_ mouse: GCMouse) {
        mouse.mouseInput?.mouseMovedHandler = nil
        mouse.mouseInput?.leftButton.valueChangedHandler = nil
        mouse.mouseInput?.rightButton?.valueChangedHandler = nil
        mouse.mouseInput?.middleButton?.valueChangedHandler = nil
        mouse.mouseInput?.scroll.valueChangedHandler = nil
        stopMouseTimer()
        mouseInput = PadState()
        mergeAndEmit()
    }

    /// Mouse movement is collected and turned into stick deflection every 1/60 s. When the mouse stops the
    /// stick returns to the center right away (before, the last movement stayed on the stick).
    private func processMouseMove(deltaX: Double, deltaY: Double) {
        mouseAccumX += deltaX
        mouseAccumY += deltaY
    }

    private func startMouseTimer() {
        guard mouseTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in self?.mouseTick() }
        RunLoop.main.add(timer, forMode: .common)
        mouseTimer = timer
    }

    private func stopMouseTimer() {
        mouseTimer?.invalidate()
        mouseTimer = nil
        mouseAccumX = 0
        mouseAccumY = 0
    }

    private func mouseTick() {
        let scale: Double = 0.015 * 127
        func axis(_ delta: Double) -> Int {
            guard abs(delta) > 0.01 else { return 128 }
            // Start above the usual in-game stick deadzone so slow movements are not swallowed
            let magnitude = min(127.0, 14.0 + abs(delta) * scale)
            return Int((128.0 + (delta < 0 ? -magnitude : magnitude)).rounded())
        }
        let rx = clamp255(axis(mouseAccumX))
        let ry = clamp255(axis(-mouseAccumY))   // GameController: positive = up
        mouseAccumX = 0
        mouseAccumY = 0
        if rx != mouseInput.rx || ry != mouseInput.ry {
            mouseInput.rx = rx
            mouseInput.ry = ry
            mergeAndEmit()
        }
    }

    // Use string-based button identifier since GCMouseButton doesn't exist
    private enum MouseButton { case left, right, middle }

    /// Same in every mode: left = R2 (fire / gas), right = L2 (aim / brake), middle = touchpad.
    private func processMouseButton(_ button: MouseButton, pressed: Bool) {
        switch button {
        case .left:
            if pressed { mouseInput.buttons |= Kind.r2.bit; mouseInput.r2 = 255 }
            else { mouseInput.buttons &= ~Kind.r2.bit; mouseInput.r2 = 0 }
        case .right:
            if pressed { mouseInput.buttons |= Kind.l2.bit; mouseInput.l2 = 255 }
            else { mouseInput.buttons &= ~Kind.l2.bit; mouseInput.l2 = 0 }
        case .middle:
            if pressed { mouseInput.buttons |= Kind.touchpad.bit }
            else { mouseInput.buttons &= ~Kind.touchpad.bit }
        }
        mergeAndEmit()
    }

    private func processMouseScroll(xValue: Double, yValue: Double) {
        // Wheel notch = a short R1 / L1 pulse. Zero values are the wheel settling, not a new notch.
        guard yValue != 0 else { return }
        let both = Kind.r1.bit | Kind.l1.bit
        mouseInput.buttons &= ~both
        mouseInput.buttons |= yValue > 0 ? Kind.r1.bit : Kind.l1.bit
        scrollClearWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.mouseInput.buttons &= ~both
            self?.mergeAndEmit()
        }
        scrollClearWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
        mergeAndEmit()
    }

    private func movementDirection(_ code: String) -> Int? {
        switch code {
        case "KeyW": return 0
        case "KeyS": return 1
        case "KeyA": return 2
        case "KeyD": return 3
        default: return nil
        }
    }

    private func processKey(_ keyCode: GCKeyCode, pressed: Bool) {
        let codeStr = keyCodeString(keyCode)

        // W A S D = left stick (movement), unless switched to D-pad in settings
        if _keyboardWASDStick, let direction = movementDirection(codeStr) {
            switch direction {
            case 0: kbDir.up = pressed
            case 1: kbDir.down = pressed
            case 2: kbDir.left = pressed
            default: kbDir.right = pressed
            }
            updateKeyboardMovement()
            return
        }

        var kind: Kind
        if pressed {
            guard let mapped = keyMapping[codeStr] else { return }
            kind = mapped
            // Vehicle ("Racing") mode: Space is the handbrake (R1) instead of the jump
            if mouseMode == .racing && codeStr == "Space" && kind == .square { kind = .r1 }
            pressedKinds[codeStr] = kind
        } else {
            // Release exactly what this key pressed, even if the mode changed meanwhile
            guard let held = pressedKinds.removeValue(forKey: codeStr) ?? keyMapping[codeStr] else { return }
            kind = held
        }

        if pressed { keyboardInput.buttons |= kind.bit } else { keyboardInput.buttons &= ~kind.bit }
        if kind == .l2 { mappedL2 = pressed ? 255 : 0 }
        if kind == .r2 { mappedR2 = pressed ? 255 : 0 }
        updateKeyboardTriggers()
        mergeAndEmit()
    }

    /// Left stick from W A S D. In vehicle mode only A/D steer; W is the gas (R2) and S the brake (L2).
    private func updateKeyboardMovement() {
        var x = (kbDir.right ? 1.0 : 0.0) - (kbDir.left ? 1.0 : 0.0)
        var y = (kbDir.down ? 1.0 : 0.0) - (kbDir.up ? 1.0 : 0.0)
        if mouseMode == .racing {
            y = 0
        } else if x != 0 && y != 0 {
            x *= 0.7071
            y *= 0.7071
        }
        keyboardInput.lx = Int((128 + x * 127).rounded())
        keyboardInput.ly = Int((128 + y * 127).rounded())
        updateKeyboardTriggers()
        mergeAndEmit()
    }

    private func updateKeyboardTriggers() {
        let racing = mouseMode == .racing
        let r2 = max(mappedR2, (racing && kbDir.up) ? 255 : 0)
        let l2 = max(mappedL2, (racing && kbDir.down) ? 255 : 0)
        keyboardInput.r2 = r2
        keyboardInput.l2 = l2
        if r2 > 0 { keyboardInput.buttons |= Kind.r2.bit } else { keyboardInput.buttons &= ~Kind.r2.bit }
        if l2 > 0 { keyboardInput.buttons |= Kind.l2.bit } else { keyboardInput.buttons &= ~Kind.l2.bit }
    }

    /// Convert GCKeyCode (USB HID usage code) to string identifier matching our mapping
    private func keyCodeString(_ keyCode: GCKeyCode) -> String {
        // Common key codes (USB HID Keyboard/Keypad page 0x07)
        let code = keyCode.rawValue
        switch code {
        // Letters
        case 0x04: return "KeyA"
        case 0x05: return "KeyB"
        case 0x06: return "KeyC"
        case 0x07: return "KeyD"
        case 0x08: return "KeyE"
        case 0x09: return "KeyF"
        case 0x0A: return "KeyG"
        case 0x0B: return "KeyH"
        case 0x0C: return "KeyI"
        case 0x0D: return "KeyJ"
        case 0x0E: return "KeyK"
        case 0x0F: return "KeyL"
        case 0x10: return "KeyM"
        case 0x11: return "KeyN"
        case 0x12: return "KeyO"
        case 0x13: return "KeyP"
        case 0x14: return "KeyQ"
        case 0x15: return "KeyR"
        case 0x16: return "KeyS"
        case 0x17: return "KeyT"
        case 0x18: return "KeyU"
        case 0x19: return "KeyV"
        case 0x1A: return "KeyW"
        case 0x1B: return "KeyX"
        case 0x1C: return "KeyY"
        case 0x1D: return "KeyZ"
        // Numbers
        case 0x1E: return "Digit1"
        case 0x1F: return "Digit2"
        case 0x20: return "Digit3"
        case 0x21: return "Digit4"
        case 0x22: return "Digit5"
        case 0x23: return "Digit6"
        case 0x24: return "Digit7"
        case 0x25: return "Digit8"
        case 0x26: return "Digit9"
        case 0x27: return "Digit0"
        case 0x28: return "Enter"
        // Special
        case 0x2A: return "Backspace"
        case 0x2B: return "Tab"
        case 0x2C: return "Space"
        case 0x2D: return "Minus"
        case 0x2E: return "Equal"
        case 0x2F: return "BracketLeft"
        case 0x30: return "BracketRight"
        case 0x31: return "Backslash"
        case 0x33: return "Semicolon"
        case 0x34: return "Quote"
        case 0x35: return "Backquote"
        case 0x36: return "Comma"
        case 0x37: return "Period"
        case 0x38: return "Slash"
        case 0x39: return "CapsLock"
        // Function keys
        case 0x3A: return "F1"
        case 0x3B: return "F2"
        case 0x3C: return "F3"
        case 0x3D: return "F4"
        case 0x3E: return "F5"
        case 0x3F: return "F6"
        case 0x40: return "F7"
        case 0x41: return "F8"
        case 0x42: return "F9"
        case 0x43: return "F10"
        case 0x44: return "F11"
        case 0x45: return "F12"
        // Modifiers
        case 0xE0: return "ControlLeft"
        case 0xE1: return "ShiftLeft"
        case 0xE2: return "AltLeft"
        case 0xE3: return "MetaLeft"      // Command / Windows
        case 0xE4: return "ControlRight"
        case 0xE5: return "ShiftRight"
        case 0xE6: return "AltRight"
        case 0xE7: return "MetaRight"
        // Arrows
        case 0x50: return "ArrowLeft"
        case 0x51: return "ArrowRight"
        case 0x52: return "ArrowDown"
        case 0x53: return "ArrowUp"
        // Other
        case 0x29: return "Escape"
        default: return "Key_\(code)"
        }
    }

    // MARK: - Key Mapping

    private func loadKeyMapping() {
        let key = "keyMapping.v2"
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([String: String].self, from: data) {
            for (keyCode, kindStr) in saved {
                if let kind = Kind(rawValue: kindStr) {
                    keyMapping[keyCode] = kind
                }
            }
        }
    }

    func saveKeyMapping() {
        let key = "keyMapping.v2"
        var raw: [String: String] = [:]
        for (keyCode, kind) in keyMapping {
            raw[keyCode] = kind.rawValue
        }
        if let data = try? JSONEncoder().encode(raw) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    func setKeyMapping(_ keyCode: String, _ kind: Kind?) {
        if let kind = kind {
            keyMapping[keyCode] = kind
        } else {
            keyMapping.removeValue(forKey: keyCode)
        }
        saveKeyMapping()
    }

    func getKeyMapping() -> [String: Kind] { keyMapping }

    /// Default layout = GTA V on PC, translated to the PS4 button that does the same thing in the game.
    /// W A S D (left stick), mouse (right stick, R2 fire, L2 aim) are handled separately.
    func setupDefaultKeyMapping() {
        let defaults: [(String, Kind)] = [
            ("Space", .square),        // Jump / dodge   (vehicle mode: handbrake = R1)
            ("ShiftLeft", .cross),     // Sprint
            ("KeyF", .triangle),       // Enter / exit vehicle
            ("KeyR", .circle),         // Reload / melee
            ("KeyQ", .r1),             // Take cover
            ("ControlLeft", .l3),      // Stealth mode
            ("KeyE", .l3),             // Horn (vehicle)
            ("KeyC", .r3),             // Look behind
            ("Tab", .l1),              // Weapon wheel
            ("KeyH", .right),          // Headlights / next weapon
            ("ArrowUp", .up),          // Phone
            ("ArrowDown", .down),
            ("ArrowLeft", .left),
            ("ArrowRight", .right),
            ("AltLeft", .down),        // Character switch
            ("KeyV", .touchpad),       // Camera view
            ("KeyM", .touchpad),       // Interaction menu
            ("KeyP", .options),        // Pause
            ("Escape", .options),
            ("Enter", .cross),         // Menus: accept
            ("Backspace", .circle),    // Menus: back
            ("F12", .share),
            ("F1", .ps),
        ]
        keyMapping.removeAll()
        for (code, kind) in defaults {
            keyMapping[code] = kind
        }
        applyWASDMapping()
        saveKeyMapping()
    }

    // MARK: - Touch input (from ControllerView)

    func updateTouchInput(_ state: PadState) {
        touchInput = state
        mergeAndEmit()
    }

    // MARK: - Merge

    private func mergeAndEmit() {
        var merged = PadState()

        // Start with touch
        merged = touchInput

        // Merge gamepad: OR buttons, take analog values if non-centered
        merged.buttons |= gamepadInput.buttons
        if gamepadInput.lx != 128 || gamepadInput.ly != 128 {
            merged.lx = gamepadInput.lx
            merged.ly = gamepadInput.ly
        }
        if gamepadInput.rx != 128 || gamepadInput.ry != 128 {
            merged.rx = gamepadInput.rx
            merged.ry = gamepadInput.ry
        }
        merged.l2 = max(merged.l2, gamepadInput.l2)
        merged.r2 = max(merged.r2, gamepadInput.r2)

        // Merge keyboard: OR buttons, W A S D as the left stick
        merged.buttons |= keyboardInput.buttons
        if keyboardInput.lx != 128 || keyboardInput.ly != 128 {
            merged.lx = keyboardInput.lx
            merged.ly = keyboardInput.ly
        }
        merged.l2 = max(merged.l2, keyboardInput.l2)
        merged.r2 = max(merged.r2, keyboardInput.r2)

        // Merge mouse: OR buttons, take analog (right stick)
        merged.buttons |= mouseInput.buttons
        if mouseInput.rx != 128 || mouseInput.ry != 128 {
            merged.rx = camX(mouseInput.rx)
            merged.ry = camY(mouseInput.ry)
        }
        merged.l2 = max(merged.l2, mouseInput.l2)
        merged.r2 = max(merged.r2, mouseInput.r2)

        // Gamepad gyro drives the right stick unless a stick/mouse is being used on that side
        if gamepadGyroActive {
            let rightInUse = gamepadInput.rx != 128 || gamepadInput.ry != 128
                || touchInput.rx != 128 || touchInput.ry != 128
                || mouseInput.rx != 128 || mouseInput.ry != 128
            if !rightInUse {
                merged.rx = camX(gamepadGyroInput.lx)
                merged.ry = camY(gamepadGyroInput.ly)
            }
        }

        // Gyro acts as one whole stick (X and Y): the one chosen in Settings. As soon as a physical stick,
        // the mouse or the on-screen stick of that same side is used, it takes over, so touch keeps working
        // while gyro is on. The other stick is never affected.
        if gyroSteeringEnabled {
            switch _gyroSteeringTarget {
            case .left:
                let inUse = gamepadInput.lx != 128 || gamepadInput.ly != 128
                    || touchInput.lx != 128 || touchInput.ly != 128
                    || keyboardInput.lx != 128 || keyboardInput.ly != 128
                if !inUse {
                    merged.lx = gyroSteeringInput.lx
                    merged.ly = gyroSteeringInput.ly
                }
            case .right:
                // The gamepad's own gyro already owns the right stick when it is on
                let inUse = gamepadGyroActive
                    || gamepadInput.rx != 128 || gamepadInput.ry != 128
                    || touchInput.rx != 128 || touchInput.ry != 128
                    || mouseInput.rx != 128 || mouseInput.ry != 128
                if !inUse {
                    merged.rx = camX(gyroSteeringInput.lx)
                    merged.ry = camY(gyroSteeringInput.ly)
                }
            }
        }

        // The GYRO on-screen button only toggles gyro locally. It is not a PS4 button, and sending its
        // custom bit made the PS4 side answer with an error notice.
        merged.buttons &= ~Kind.gyroToggle.bit

        // Touch camera (swipe to look): its deflection is summed with whatever else drives the right stick
        if swipeRX != 128 || swipeRY != 128 {
            merged.rx = clamp255(merged.rx + (camX(swipeRX) - 128))
            merged.ry = clamp255(merged.ry + (camY(swipeRY) - 128))
        }

        onMergedInput?(merged)
    }

    private func clamp255(_ v: Int) -> Int { min(max(v, 0), 255) }

    /// Camera inversion applies only to sources that *aim* the camera (gyro, mouse, swipe-to-look).
    /// The on-screen stick and a physical gamepad stick are passed through untouched, so "up" is always up.
    private func camX(_ v: Int) -> Int { _cameraInvertX ? clamp255(256 - v) : v }
    private func camY(_ v: Int) -> Int { _cameraInvertY ? clamp255(256 - v) : v }
}