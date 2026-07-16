import CoreMotion
import Observation
import SwiftUI
import UIKit

@MainActor
@Observable
final class ParallaxMotion {
    private let motionManager = CMMotionManager()
    private var updateTask: Task<Void, Never>?
    private var baseline: SIMD2<Double>?
    private var orientation: UIDeviceOrientation = .portrait

    private(set) var offset: CGSize = .zero

    func setEnabled(_ isEnabled: Bool) {
        isEnabled ? start() : stop()
    }

    func start() {
        guard updateTask == nil, motionManager.isDeviceMotionAvailable else { return }
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        updateOrientation()
        motionManager.deviceMotionUpdateInterval = 1.0 / 30.0
        motionManager.startDeviceMotionUpdates(using: .xArbitraryZVertical)

        updateTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                self?.sampleMotion()
                try? await Task.sleep(for: .milliseconds(33))
            }
        }
    }

    func stop() {
        updateTask?.cancel()
        updateTask = nil
        motionManager.stopDeviceMotionUpdates()
        UIDevice.current.endGeneratingDeviceOrientationNotifications()
        baseline = nil
        offset = .zero
    }

    private func sampleMotion() {
        guard let attitude = motionManager.deviceMotion?.attitude else { return }
        let previousOrientation = orientation
        updateOrientation()
        if orientation != previousOrientation { baseline = nil }

        let tilt = screenTilt(attitude: attitude)
        guard let baseline else {
            self.baseline = tilt
            return
        }

        let maximumTilt = 0.16
        let depth: CGFloat = 16
        let x = CGFloat(clamp(tilt.x - baseline.x, to: -maximumTilt...maximumTilt)) * depth
        let y = CGFloat(clamp(tilt.y - baseline.y, to: -maximumTilt...maximumTilt)) * depth
        offset = CGSize(
            width: offset.width * 0.82 + x * 0.18,
            height: offset.height * 0.82 + y * 0.18
        )
    }

    private func updateOrientation() {
        let current = UIDevice.current.orientation
        if current.isPortrait || current.isLandscape { orientation = current }
    }

    private func screenTilt(attitude: CMAttitude) -> SIMD2<Double> {
        switch orientation {
        case .landscapeLeft:
            SIMD2(-attitude.pitch, attitude.roll)
        case .landscapeRight:
            SIMD2(attitude.pitch, -attitude.roll)
        case .portraitUpsideDown:
            SIMD2(-attitude.roll, -attitude.pitch)
        default:
            SIMD2(attitude.roll, attitude.pitch)
        }
    }

    private func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        min(range.upperBound, max(range.lowerBound, value))
    }
}
