import CoreMotion
import Foundation

@MainActor
final class AirMouseController: ObservableObject {
    @Published private(set) var isRunning = false
    @Published var dpadMode = false

    private let motionManager = CMMotionManager()
    private var sensitivity: Double = 1.0
    private var onMove: ((Int, Int) -> Void)?
    private var onDpadBegin: ((RemoteCommand) -> Void)?
    private var onDpadEnd: ((RemoteCommand) -> Void)?
    private var residualX: Double = 0
    private var residualY: Double = 0
    private var heldDpadCommand: RemoteCommand?
    private var lastDpadSwitchTime = Date.distantPast
    private var dpadReferenceRoll: Double?
    private var dpadReferencePitch: Double?
    private var isActive = false

    func configure(
        sensitivity: Double,
        onMove: @escaping (Int, Int) -> Void,
        onDpadBegin: @escaping (RemoteCommand) -> Void,
        onDpadEnd: @escaping (RemoteCommand) -> Void
    ) {
        self.sensitivity = sensitivity
        self.onMove = onMove
        self.onDpadBegin = onDpadBegin
        self.onDpadEnd = onDpadEnd
    }

    func updateSensitivity(_ value: Double) {
        sensitivity = value
    }

    func start() {
        isActive = true
        resume()
    }

    func stop() {
        isActive = false
        pause()
        residualX = 0
        residualY = 0
    }

    func pause() {
        motionManager.stopDeviceMotionUpdates()
        isRunning = false
        releaseHeldDpad()
        dpadReferenceRoll = nil
        dpadReferencePitch = nil
    }

    func resume() {
        guard isActive, !isRunning, motionManager.isDeviceMotionAvailable else { return }
        motionManager.deviceMotionUpdateInterval = 1.0 / 60.0
        isRunning = true
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let motion else { return }
            self.handleMotion(motion)
        }
    }

    func recenter() {
        residualX = 0
        residualY = 0
        releaseHeldDpad()
        dpadReferenceRoll = nil
        dpadReferencePitch = nil
    }

    func toggleDpadMode() {
        dpadMode.toggle()
        releaseHeldDpad()
        lastDpadSwitchTime = .distantPast
        dpadReferenceRoll = nil
        dpadReferencePitch = nil
    }

    private func releaseHeldDpad() {
        if let command = heldDpadCommand {
            heldDpadCommand = nil
            onDpadEnd?(command)
        }
    }

    private func handleMotion(_ motion: CMDeviceMotion) {
        let rate = motion.rotationRate
        if dpadMode {
            if dpadReferenceRoll == nil {
                dpadReferenceRoll = motion.attitude.roll
                dpadReferencePitch = motion.attitude.pitch
                return
            }

            let rawRollDelta = motion.attitude.roll - (dpadReferenceRoll ?? motion.attitude.roll)
            let rawPitchDelta = motion.attitude.pitch - (dpadReferencePitch ?? motion.attitude.pitch)
            let rollDelta = atan2(sin(rawRollDelta), cos(rawRollDelta))
            let pitchDelta = atan2(sin(rawPitchDelta), cos(rawPitchDelta))
            let enterThreshold = 0.22
            let exitThreshold = 0.10
            let absRoll = abs(rollDelta)
            let absPitch = abs(pitchDelta)
            let peak = max(absRoll, absPitch)

            if peak > enterThreshold {
                let zIsDominant = absRoll > absPitch * 1.18
                let xIsDominant = absPitch > absRoll * 1.18
                guard zIsDominant || xIsDominant else { return }
                let command: RemoteCommand = zIsDominant
                    ? (rollDelta < 0 ? .right : .left)
                    : (pitchDelta < 0 ? .down : .up)
                let now = Date()
                let switchingAxes: Bool = {
                    guard let held = heldDpadCommand else { return false }
                    let heldIsHorizontal = held == .left || held == .right
                    let nextIsHorizontal = command == .left || command == .right
                    return heldIsHorizontal != nextIsHorizontal
                }()
                let canSwitch = !switchingAxes || now.timeIntervalSince(lastDpadSwitchTime) > 0.14
                if heldDpadCommand != command && canSwitch {
                    releaseHeldDpad()
                    heldDpadCommand = command
                    lastDpadSwitchTime = now
                    onDpadBegin?(command)
                }
            } else if peak < exitThreshold {
                releaseHeldDpad()
            }
            return
        } else if heldDpadCommand != nil {
            releaseHeldDpad()
        }

        let deadzone = 0.04
        let rawX = abs(rate.z) > deadzone ? -rate.z : 0
        let rawY = abs(rate.x) > deadzone ? -rate.x : 0
        guard rawX != 0 || rawY != 0 else { return }

        let gain = 18.0 * sensitivity
        residualX += rawX * gain
        residualY += rawY * gain

        let dx = Int(residualX.rounded(.towardZero))
        let dy = Int(residualY.rounded(.towardZero))
        guard dx != 0 || dy != 0 else { return }

        residualX -= Double(dx)
        residualY -= Double(dy)
        onMove?(dx, dy)
    }

    deinit {
        let manager = motionManager
        Task { @MainActor in
            manager.stopDeviceMotionUpdates()
        }
    }
}
