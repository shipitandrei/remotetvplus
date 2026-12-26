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
            let enterThreshold = 0.85
            let exitThreshold = 0.45
            let absZ = abs(rate.z)
            let absX = abs(rate.x)
            let peak = max(absZ, absX)

            if peak > enterThreshold {
                let command: RemoteCommand = absZ > absX
                    ? (rate.z < 0 ? .right : .left)
                    : (rate.x < 0 ? .down : .up)
                if heldDpadCommand != command {
                    releaseHeldDpad()
                    heldDpadCommand = command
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
