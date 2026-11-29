import CoreMotion
import Combine
import SwiftUI

// MARK: - Motion Manager (CoreMotion) — single owner of all motion sensors
final class MotionManager: ObservableObject {
    static let shared = MotionManager()

    private let motionManager = CMMotionManager()
    private let pedometer = CMPedometer()
    private let activityManager = CMMotionActivityManager()
    private let altimeter = CMAltimeter()
    private let motionQueue: OperationQueue = {
        let q = OperationQueue(); q.name = "phas.motion"; q.maxConcurrentOperationCount = 1
        q.qualityOfService = .userInitiated; return q
    }()

    // MARK: Published live values
    @Published var accelerometerX: Double = 0
    @Published var accelerometerY: Double = 0
    @Published var accelerometerZ: Double = 0
    @Published var accelerometerMagnitude: Double = 0
    @Published var gyroX: Double = 0
    @Published var gyroY: Double = 0
    @Published var gyroZ: Double = 0
    @Published var pitch: Double = 0
    @Published var roll: Double = 0
    @Published var yaw: Double = 0

    @Published var liveSteps: Int = 0
    @Published var liveDistance: Double = 0
    @Published var livePace: Double = 0
    @Published var liveCadence: Double = 0

    @Published var currentActivity: ActivityType = .unknown
    @Published var isStationary: Bool = false
    @Published var sensorsAvailable: Bool = true
    @Published var sampleRateHz: Double = 50

    @Published var floorsAscended: Int = 0
    @Published var floorsDescended: Int = 0
    @Published var relativeAltitude: Double = 0
    @Published var sedentarySeconds: Double = 0
    @Published var activeSecondsToday: Double = 0     // walking + running + cycling (iPhone motion chip)

    @Published var accelerometerBuffer: [Double] = Array(repeating: 0, count: 60)
    private var bufferIndex = 0

    // MARK: Thread-safe snapshots for background consumers
    private let lock = NSLock()
    private var listeners: [UUID: (MotionSample) -> Void] = [:]
    private var _activity: ActivityType = .unknown
    private var _lowPower = false
    private var lastSedentaryRefresh = Date.distantPast

    var activitySnapshot: ActivityType { lock.lock(); defer { lock.unlock() }; return _activity }
    var isLowPowerSnapshot: Bool { lock.lock(); defer { lock.unlock() }; return _lowPower }

    enum ActivityType: String {
        case walking = "Walking", running = "Running", cycling = "Cycling"
        case stationary = "Stationary", unknown = "Unknown"
        var icon: String {
            switch self {
            case .walking: return "figure.walk"
            case .running: return "figure.run"
            case .cycling: return "figure.outdoor.cycle"
            case .stationary: return "chair"
            case .unknown: return "questionmark.circle"
            }
        }
    }

    // MARK: Listener API (used by Gait & Sleep modules)
    @discardableResult
    func addListener(_ handler: @escaping (MotionSample) -> Void) -> UUID {
        let id = UUID(); lock.lock(); listeners[id] = handler; lock.unlock(); return id
    }
    func removeListener(_ id: UUID) { lock.lock(); listeners[id] = nil; lock.unlock() }

    /// 10 Hz while sleep monitoring (battery), 50 Hz otherwise (SRDS: 50 Hz gait sampling).
    func setLowPowerMode(_ on: Bool) {
        lock.lock(); _lowPower = on; lock.unlock()
        DispatchQueue.main.async {
            self.sampleRateHz = on ? 10 : 50
            if self.motionManager.isDeviceMotionActive { self.startDeviceMotion() }
        }
    }

    // MARK: Start / stop
    func startAll() {
        guard !motionManager.isDeviceMotionActive else { return }
        startDeviceMotion()
        startPedometer()
        startActivityMonitor()
        startAltimeter()
    }

    func stopAll() {
        motionManager.stopDeviceMotionUpdates()
        pedometer.stopUpdates()
        activityManager.stopActivityUpdates()
        altimeter.stopRelativeAltitudeUpdates()
    }

    // MARK: Fused accelerometer + gyroscope stream
    private func startDeviceMotion() {
        guard motionManager.isDeviceMotionAvailable else { sensorsAvailable = false; return }
        sensorsAvailable = true
        motionManager.stopDeviceMotionUpdates()
        let hz = sampleRateHz
        motionManager.deviceMotionUpdateInterval = 1.0 / hz
        let uiEvery = max(1, Int((hz / 15.0).rounded()))
        var counter = 0

        motionManager.startDeviceMotionUpdates(to: motionQueue) { [weak self] m, _ in
            guard let self = self, let m = m else { return }
            let g = m.gravity
            let gm = max(sqrt(g.x * g.x + g.y * g.y + g.z * g.z), 1e-6)
            let s = MotionSample(t: m.timestamp,
                                 ux: m.userAcceleration.x, uy: m.userAcceleration.y, uz: m.userAcceleration.z,
                                 gx: m.rotationRate.x, gy: m.rotationRate.y, gz: m.rotationRate.z,
                                 grx: g.x / gm, gry: g.y / gm, grz: g.z / gm)

            self.lock.lock(); let ls = Array(self.listeners.values); self.lock.unlock()
            ls.forEach { $0(s) }

            counter += 1
            guard counter % uiEvery == 0 else { return }
            let ax = m.userAcceleration.x + g.x, ay = m.userAcceleration.y + g.y, az = m.userAcceleration.z + g.z
            let mag = sqrt(ax * ax + ay * ay + az * az)
            let att = m.attitude, rr = m.rotationRate
            DispatchQueue.main.async {
                self.accelerometerX = ax; self.accelerometerY = ay; self.accelerometerZ = az
                self.accelerometerMagnitude = mag
                self.gyroX = rr.x; self.gyroY = rr.y; self.gyroZ = rr.z
                self.pitch = att.pitch * 180 / .pi
                self.roll = att.roll * 180 / .pi
                self.yaw = att.yaw * 180 / .pi
                self.accelerometerBuffer[self.bufferIndex % 60] = mag - 1.0
                self.bufferIndex += 1
            }
        }
    }

    // MARK: Pedometer (steps, distance, cadence, floors) — one handler
    private func startPedometer() {
        guard CMPedometer.isStepCountingAvailable() else { return }
        pedometer.startUpdates(from: Calendar.current.startOfDay(for: Date())) { [weak self] data, _ in
            DispatchQueue.main.async {
                guard let self = self, let data = data else { return }
                self.liveSteps = data.numberOfSteps.intValue
                self.liveDistance = data.distance?.doubleValue ?? self.liveDistance
                if let pace = data.currentPace { self.livePace = pace.doubleValue }
                if let c = data.currentCadence { self.liveCadence = c.doubleValue * 60 }
                else if self.currentActivity != .walking && self.currentActivity != .running { self.liveCadence = 0 }
                if CMPedometer.isFloorCountingAvailable() {
                    self.floorsAscended = data.floorsAscended?.intValue ?? self.floorsAscended
                    self.floorsDescended = data.floorsDescended?.intValue ?? self.floorsDescended
                }
            }
        }
    }

    // MARK: Activity classification + real sedentary time
    private func startActivityMonitor() {
        guard CMMotionActivityManager.isActivityAvailable() else { return }
        refreshSedentary()
        activityManager.startActivityUpdates(to: .main) { [weak self] a in
            guard let self = self, let a = a else { return }
            let type: ActivityType = a.running ? .running : a.walking ? .walking
                : a.cycling ? .cycling : a.stationary ? .stationary : .unknown
            self.lock.lock(); self._activity = type; self.lock.unlock()
            self.currentActivity = type
            self.isStationary = a.stationary
            if Date().timeIntervalSince(self.lastSedentaryRefresh) > 60 { self.refreshSedentary() }
        }
    }

    /// From CMMotionActivity history: stationary time (07:00–23:00) and today's active minutes.
    func refreshSedentary() {
        guard CMMotionActivityManager.isActivityAvailable() else { return }
        lastSedentaryRefresh = Date()
        let cal = Calendar.current
        let dayStart = cal.startOfDay(for: Date())
        let wakeStart = dayStart.addingTimeInterval(7 * 3600), wakeEnd = dayStart.addingTimeInterval(23 * 3600)
        activityManager.queryActivityStarting(from: dayStart, to: Date(), to: .main) { [weak self] acts, _ in
            guard let self = self, let acts = acts else { return }
            var total = 0.0, active = 0.0
            for (i, a) in acts.enumerated() {
                let end = i + 1 < acts.count ? acts[i + 1].startDate : Date()
                if a.stationary {
                    let s = max(a.startDate, wakeStart), e = min(end, wakeEnd)
                    if e > s { total += e.timeIntervalSince(s) }
                } else if (a.walking || a.running || a.cycling) && a.confidence != .low {
                    active += max(0, end.timeIntervalSince(a.startDate))
                }
            }
            self.activeSecondsToday = active
            HealthKitManager.shared.updateMotionActiveMinutes(Int(active / 60))
            self.sedentarySeconds = total
        }
    }

    private func startAltimeter() {
        guard CMAltimeter.isRelativeAltitudeAvailable() else { return }
        altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
            guard let self = self, let data = data else { return }
            self.relativeAltitude = data.relativeAltitude.doubleValue
        }
    }

    // MARK: Helpers
    var orderedBuffer: [Double] {
        let idx = bufferIndex % 60
        return Array(accelerometerBuffer[idx...]) + Array(accelerometerBuffer[..<idx])
    }

    var sedentaryMinutesEstimate: Int { Int(sedentarySeconds / 60) }
}
