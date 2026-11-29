import Foundation

enum NoiseCategory: String {
    case quiet = "Quiet", moderate = "Moderate", noisy = "Noisy"

    /// SRDS: Quiet < 30 dB, Moderate 30–50 dB, Noisy > 50 dB
    static func classify(_ db: Double) -> NoiseCategory {
        if db < 30 { return .quiet }
        if db <= 50 { return .moderate }
        return .noisy
    }
    var icon: String {
        switch self {
        case .quiet: return "speaker.fill"
        case .moderate: return "speaker.wave.2.fill"
        case .noisy: return "speaker.wave.3.fill"
        }
    }
}

struct SleepNightResult {
    var start: Date
    var end: Date
    var avgNoise: Double
    var peakNoise: Double
    var category: NoiseCategory
    var envScore: Double          // -1 = no noise data (night estimated from phone motion only)
    var qualityScore: Double?     // nil when sleep onset was never detected
    var sleepHours: Double
    var disturbances: Int
    var minutesSampled: Int
    var isTest: Bool
}

enum SleepScoring {
    /// SRDS "CalculateSleepEnvironmentScore" – returns nil when there are no readings (no fake default).
    static func environmentScore(noiseLevels: [Double]) -> (avg: Double, category: NoiseCategory, score: Double)? {
        guard !noiseLevels.isEmpty else { return nil }
        let avg = noiseLevels.reduce(0, +) / Double(noiseLevels.count)
        let cat = NoiseCategory.classify(avg)
        let score: Double
        switch cat {
        case .quiet:
            score = min(100, 100 - (avg / 30) * 20)
        case .moderate:
            score = ((79 - ((avg - 30) / 20) * 39)).rounded()
        case .noisy:
            score = (39 - min(1, (avg - 50) / 50) * 39).rounded()
        }
        return (avg, cat, max(0, score))
    }

    /// Sleep quality from duration + disturbances + environment (FR "Sleep Quality Scoring").
    static func qualityScore(sleepHours: Double, disturbances: Int, envScore: Double) -> Double {
        let durationScore = min(1, sleepHours / 7.0) * 100
        let perHour = Double(disturbances) / max(sleepHours, 0.5)
        let disturbanceScore = max(0, 100 - perHour * 12)
        return (0.40 * durationScore + 0.30 * disturbanceScore + 0.30 * envScore).rounded()
    }
}
