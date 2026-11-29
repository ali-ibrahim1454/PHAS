import Foundation

// MARK: - One fused Core Motion sample (accelerometer + gyroscope)
struct MotionSample {
    let t: TimeInterval                 // seconds (CMDeviceMotion.timestamp)
    let ux: Double, uy: Double, uz: Double      // user acceleration, g (gravity removed)
    let gx: Double, gy: Double, gz: Double      // rotation rate, rad/s
    let grx: Double, gry: Double, grz: Double   // gravity unit vector (device frame)

    /// Vertical acceleration (g), positive = upward. Orientation independent.
    var vertical: Double { -(ux * grx + uy * gry + uz * grz) }

    var userMagnitude: Double { sqrt(ux * ux + uy * uy + uz * uz) }

    /// Angular rate in the horizontal plane (rad/s) – removes turning about the vertical axis.
    var horizontalGyro: Double {
        let d = gx * grx + gy * gry + gz * grz
        let hx = gx - d * grx, hy = gy - d * gry, hz = gz - d * grz
        return sqrt(hx * hx + hy * hy + hz * hz)
    }

    /// Linear acceleration in the horizontal plane (g).
    var horizontalAcc: Double {
        let d = ux * grx + uy * gry + uz * grz
        let hx = ux - d * grx, hy = uy - d * gry, hz = uz - d * grz
        return sqrt(hx * hx + hy * hy + hz * hz)
    }
}

// MARK: - Where the phone is carried
/// Pocket carrying swings with the thigh, so side-to-side sway is NOT trustworthy there:
/// sway (and the balance value derived from it) is left out and the score uses cadence + regularity only.
enum GaitPlacement: String, CaseIterable, Identifiable {
    case handChest = "Hand / Chest", pocket = "Pocket", bag = "Bag / Belt"
    var id: String { rawValue }
    var icon: String { self == .handChest ? "hand.raised.fill" : self == .pocket ? "tshirt.fill" : "bag.fill" }
    var usesSway: Bool { self != .pocket }
    var swayThreshold: Double { self == .bag ? 0.8 : GaitConfig.walkingSwayThreshold }
    var hint: String {
        switch self {
        case .handChest: return "Most accurate: sway and balance are measured."
        case .pocket:    return "Steps, cadence and regularity only. Sway is not measured in a pocket."
        case .bag:       return "Sway is measured with a looser limit."
        }
    }
}

// MARK: - Tunable constants (SRDS §Gait Quality Score Calculation)
enum GaitConfig {
    static let minPeakInterval = 0.30          // s  (max ≈200 steps/min)
    static let minPeakAmplitude = 0.04         // g  (PEAK_THRESHOLD floor)
    static let thresholdSigma = 0.5            // adaptive threshold = mean + 0.5σ
    static let smoothingWindowSeconds = 0.10
    static let maxStepInterval = 2.0           // s  (longer = pause/turn, ignored)
    static let maxIntervalVariance = 0.0225    // s² (MAX_VARIANCE_THRESHOLD, σ = 0.15 s)
    static let idealCadence: ClosedRange<Double> = 80...120
    static let walkingSwayThreshold = 0.5      // rad/s (SWAY_THRESHOLD; = SRDS "100 - sway*200")
    static let anomalyScore = 50.0
    static let minSteps = 8
    static let minWalkDuration = 6.0           // s
    // Stationary balance test (FR-19) – tune with real test subjects
    static let standingGyroThreshold = 0.10    // rad/s
    static let standingAccThreshold = 0.03     // g RMS
    static let minBalanceDuration = 20.0       // s
    static let maxStandingGyro = 1.0           // above this the user was clearly moving
}

// MARK: - Results
struct GaitMetrics {
    var cadence: Double            // steps/min
    var lateralSway: Double        // rad/s (horizontal-plane mean |ω|)
    var strideRegularity: Double   // 0...1
    var stepSymmetry: Double       // 0...100
    var stepCount: Int
    var duration: Double           // s
    var cadenceScore: Double
    var swayScore: Double
    var strideScore: Double
    var gaitScore: Double          // 0...100
    var balanceIndex: Double       // 0 (perfect) ... 1 (very unstable)
    var anomaly: Bool
    var swayUsed: Bool = true       // false when carried in a pocket
    var amplitudeCV: Double = 0     // step-to-step variation of the vertical peaks (steadiness)
    var balanceEstimated: Bool = false   // balanceIndex came from step steadiness, not from the gyroscope

    var regularityLabel: String {
        switch strideRegularity {
        case 0.85...: return "Excellent"
        case 0.65...: return "Good"
        case 0.40...: return "Fair"
        default:      return "Irregular"
        }
    }
}

struct BalanceMetrics {
    var angularSway: Double   // rad/s
    var accelSway: Double     // g RMS
    var balanceIndex: Double  // 0...1
    var duration: Double
    var balanceScore: Double { (1 - balanceIndex) * 100 }
    var unstable: Bool { balanceIndex >= 0.7 }
}

enum GaitAnalysisError: LocalizedError {
    case tooShort, notEnoughSteps, irregular, tooMuchMovement
    var errorDescription: String? {
        switch self {
        case .tooShort:        return "Not enough data yet. Walk for at least 10 seconds."
        case .notEnoughSteps:  return "Not enough steps detected. Hold the phone at waist/chest level and walk steadily."
        case .irregular:       return "Walking was too interrupted to analyse. Try a continuous walk."
        case .tooMuchMovement: return "Too much movement during the balance test. Stand still and try again."
        }
    }
}

// MARK: - Engine (pure, no UI / no framework dependencies)
enum GaitAnalysisEngine {

    struct Peak { let index: Int; let time: Double; let amp: Double }

    static func movingAverage(_ x: [Double], window: Int) -> [Double] {
        guard window > 1, x.count > window else { return x }
        var prefix = [Double](repeating: 0, count: x.count + 1)
        for i in 0..<x.count { prefix[i + 1] = prefix[i] + x[i] }
        let half = window / 2
        return (0..<x.count).map { i in
            let lo = max(0, i - half), hi = min(x.count - 1, i + half)
            return (prefix[hi + 1] - prefix[lo]) / Double(hi - lo + 1)
        }
    }

    /// SRDS Step 1: local maxima above threshold, with a refractory period.
    static func detectPeaks(_ v: [Double], times: [Double]) -> [Peak] {
        guard v.count > 3 else { return [] }
        let mean = v.reduce(0, +) / Double(v.count)
        let std = sqrt(v.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(v.count))
        let thr = max(GaitConfig.minPeakAmplitude, mean + GaitConfig.thresholdSigma * std)
        var peaks: [Peak] = []
        for i in 1..<(v.count - 1) where v[i] > v[i - 1] && v[i] >= v[i + 1] && v[i] > thr {
            let p = Peak(index: i, time: times[i], amp: v[i])
            if let last = peaks.last, p.time - last.time < GaitConfig.minPeakInterval {
                if p.amp > last.amp { peaks[peaks.count - 1] = p }
            } else {
                peaks.append(p)
            }
        }
        return peaks
    }

    static func symmetry(_ a: [Double], _ b: [Double]) -> Double? {
        guard !a.isEmpty, !b.isEmpty else { return nil }
        let ma = a.reduce(0, +) / Double(a.count)
        let mb = b.reduce(0, +) / Double(b.count)
        let avg = (ma + mb) / 2
        guard avg > 0 else { return nil }
        return max(0, min(100, 100 * (1 - abs(ma - mb) / avg)))
    }

    // MARK: Walking analysis
    static func analyzeWalking(_ samples: [MotionSample], placement: GaitPlacement = .handChest) -> Result<GaitMetrics, GaitAnalysisError> {
        guard samples.count > 20, let first = samples.first, let last = samples.last else { return .failure(.tooShort) }
        let duration = last.t - first.t
        guard duration >= GaitConfig.minWalkDuration else { return .failure(.tooShort) }

        let rate = Double(samples.count) / duration
        let window = max(3, Int(rate * GaitConfig.smoothingWindowSeconds))
        let vertical = movingAverage(samples.map { $0.vertical }, window: window)
        let times = samples.map { $0.t }
        let peaks = detectPeaks(vertical, times: times)
        guard peaks.count >= GaitConfig.minSteps else { return .failure(.notEnoughSteps) }

        // Cadence
        let cadence = Double(peaks.count) / (duration / 60.0)

        // Stride regularity (variance of consecutive peak intervals)
        let allIntervals = zip(peaks.dropFirst(), peaks).map { $0.time - $1.time }
        let intervals = allIntervals.filter { $0 <= GaitConfig.maxStepInterval }
        guard intervals.count >= 4 else { return .failure(.irregular) }
        let mean = intervals.reduce(0, +) / Double(intervals.count)
        let variance = intervals.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(intervals.count)
        let regularity = max(0, 1 - variance / GaitConfig.maxIntervalVariance)

        // Lateral sway (horizontal-plane gyroscope magnitude)
        let sway = samples.map { $0.horizontalGyro }.reduce(0, +) / Double(samples.count)

        // Left/right symmetry from alternating peaks (amplitude + timing)
        let amps = peaks.map { $0.amp }
        let odd = amps.enumerated().filter { $0.offset % 2 == 1 }.map { $0.element }
        let even = amps.enumerated().filter { $0.offset % 2 == 0 }.map { $0.element }
        let oddI = allIntervals.enumerated().filter { $0.offset % 2 == 1 && $0.element <= 2 }.map { $0.element }
        let evenI = allIntervals.enumerated().filter { $0.offset % 2 == 0 && $0.element <= 2 }.map { $0.element }
        let ampMean = amps.reduce(0, +) / Double(amps.count)
        let ampStd = sqrt(amps.map { ($0 - ampMean) * ($0 - ampMean) }.reduce(0, +) / Double(amps.count))
        let ampCV = ampMean > 0 ? ampStd / ampMean : 0
        let parts = [symmetry(odd, even), symmetry(oddI, evenI)].compactMap { $0 }
        let stepSym = parts.isEmpty ? 0 : parts.reduce(0, +) / Double(parts.count)

        // SRDS scoring
        let cadenceScore: Double
        if GaitConfig.idealCadence.contains(cadence) { cadenceScore = 100 }
        else if cadence < GaitConfig.idealCadence.lowerBound { cadenceScore = max(0, 100 - (GaitConfig.idealCadence.lowerBound - cadence) * 3) }
        else { cadenceScore = max(0, 100 - (cadence - GaitConfig.idealCadence.upperBound) * 3) }
        let useSway = placement.usesSway
        let swayScore = max(0, 100 - (sway / placement.swayThreshold) * 100)
        let strideScore = regularity * 100
        let gait = (useSway
            ? cadenceScore * 0.40 + swayScore * 0.35 + strideScore * 0.25
            : (cadenceScore * 0.40 + strideScore * 0.25) / 0.65).rounded()

        let balanceIndex = useSway ? min(1.0, sway / placement.swayThreshold) : -1   // -1 = not measured
        let anomaly = gait < GaitConfig.anomalyScore || (useSway && sway > placement.swayThreshold)

        return .success(GaitMetrics(
            cadence: cadence, lateralSway: sway, strideRegularity: regularity, stepSymmetry: stepSym,
            stepCount: peaks.count, duration: duration,
            cadenceScore: cadenceScore, swayScore: swayScore, strideScore: strideScore,
            gaitScore: gait, balanceIndex: balanceIndex, anomaly: anomaly, swayUsed: useSway, amplitudeCV: ampCV))
    }

    // MARK: Walking analysis from RECORDED accelerometer data (background recording, no gyroscope)
    /// Gravity is estimated with a 1-second moving average, the rest is user acceleration.
    /// Sway cannot be measured without the gyroscope, so balance is ESTIMATED from step-to-step steadiness.
    static func analyzeRecorded(_ raw: [(t: TimeInterval, x: Double, y: Double, z: Double)]) -> Result<GaitMetrics, GaitAnalysisError> {
        guard raw.count > 150 else { return .failure(.tooShort) }
        let xs = movingAverage(raw.map { $0.x }, window: 51)
        let ys = movingAverage(raw.map { $0.y }, window: 51)
        let zs = movingAverage(raw.map { $0.z }, window: 51)
        var samples: [MotionSample] = []
        samples.reserveCapacity(raw.count)
        for (i, r) in raw.enumerated() {
            let gm = max(sqrt(xs[i] * xs[i] + ys[i] * ys[i] + zs[i] * zs[i]), 1e-6)
            samples.append(MotionSample(t: r.t, ux: r.x - xs[i], uy: r.y - ys[i], uz: r.z - zs[i],
                                        gx: 0, gy: 0, gz: 0, grx: xs[i] / gm, gry: ys[i] / gm, grz: zs[i] / gm))
        }
        switch analyzeWalking(samples, placement: .pocket) {
        case .failure(let e): return .failure(e)
        case .success(var m):
            m.balanceIndex = min(1, m.amplitudeCV / 0.6)     // tunable, not clinically validated
            m.balanceEstimated = true
            return .success(m)
        }
    }

    // MARK: Stationary balance analysis (FR-19)
    static func analyzeStanding(_ samples: [MotionSample]) -> Result<BalanceMetrics, GaitAnalysisError> {
        guard samples.count > 50, let first = samples.first, let last = samples.last else { return .failure(.tooShort) }
        let duration = last.t - first.t
        guard duration >= GaitConfig.minBalanceDuration else { return .failure(.tooShort) }

        let ang = samples.map { $0.horizontalGyro }.reduce(0, +) / Double(samples.count)
        let acc = sqrt(samples.map { $0.horizontalAcc * $0.horizontalAcc }.reduce(0, +) / Double(samples.count))
        guard ang < GaitConfig.maxStandingGyro else { return .failure(.tooMuchMovement) }

        let idx = 0.6 * min(1, ang / GaitConfig.standingGyroThreshold)
                + 0.4 * min(1, acc / GaitConfig.standingAccThreshold)
        return .success(BalanceMetrics(angularSway: ang, accelSway: acc, balanceIndex: min(1, idx), duration: duration))
    }
}
