import CoreMotion
import Foundation

@MainActor
final class AirMouseController: ObservableObject {
    @Published private(set) var isRunning = false

    private let motionManager = CMMotionManager()
    private var sensitivity: Double = 1.0
    private var onMove: ((Int, Int) -> Void)?
    private var residualX: Double = 0
    private var residualY: Double = 0
    private var isActive = false

    func configure(sensitivity: Double, onMove: @escaping (Int, Int) -> Void) {
        self.sensitivity = sensitivity
        self.onMove = onMove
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
    }

    private func handleMotion(_ motion: CMDeviceMotion) {
        let rate = motion.rotationRate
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
