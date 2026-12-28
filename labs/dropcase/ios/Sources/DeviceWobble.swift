import CoreMotion

/// A damped spring in screen coordinates. Only render poses are displaced.
final class DeviceWobble {
    private let sensors = CMMotionManager()
    private var offset = SIMD2<Float>.zero
    private var velocity = SIMD2<Float>.zero

    func enable(_ enabled: Bool) {
        if !enabled {
            sensors.stopDeviceMotionUpdates()
            offset = .zero
            velocity = .zero
        } else if sensors.isDeviceMotionAvailable && !sensors.isDeviceMotionActive {
            sensors.deviceMotionUpdateInterval = 1.0 / 60
            sensors.startDeviceMotionUpdates()
        }
    }

    func step(_ dt: Float) {
        guard let data = sensors.deviceMotion else { return }
        let a = data.userAcceleration
        let g = data.rotationRate
        let x = -a.x * 1.4 + g.y * 0.17 - g.z * 0.18
        let y = a.y * 1.4 + g.x * 0.17 - a.z * 0.42
        let target = SIMD2<Float>(Float(max(-1,min(1,x))), Float(max(-1,min(1,y))))
        let h = min(dt, 0.05) / 4
        for _ in 0..<4 {
            velocity += ((target - offset) * 625 - velocity * 15) * h
            offset += velocity * h
        }
    }

    func apply(_ p: inout LetterPose, index: Int, unit: Float) {
        let gain = 0.78 + Float(index * 7 % 5) * 0.055
        let x = max(-1, min(1, offset.x)) * gain
        let y = max(-1, min(1, offset.y)) * gain
        p.x += x * unit * 0.12
        p.y += (y * 0.09 - abs(x) * 0.06) * unit
        p.roll += x * 0.22 + y * (index.isMultiple(of: 2) ? 0.13 : -0.13)
        p.ry += x * 0.31
        p.rx -= y * 0.27
    }
}
