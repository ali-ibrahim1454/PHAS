import Foundation
import CoreMotion

/// Fallback when the app was NOT running overnight.
/// The iPhone's motion chip keeps ~7 days of activity history (stationary / walking / …) even when
/// PHAS is closed. A long uninterrupted "stationary" stretch inside the sleep window = the phone
/// (and normally its owner) was still. This is an ESTIMATE of sleep time, without any noise data.
enum SleepMotionEstimator {
    struct Estimate { let onset: Date; let hours: Double }

    private static let manager = CMMotionActivityManager()

    static func estimate(from start: Date, to end: Date, completion: @escaping (Estimate?) -> Void) {
        guard CMMotionActivityManager.isActivityAvailable(), end > start else { completion(nil); return }
        manager.queryActivityStarting(from: start, to: end, to: .main) { acts, _ in
            guard let acts = acts, !acts.isEmpty else { completion(nil); return }

            // stationary segments clipped to the window
            var segments: [(Date, Date)] = []
            for (i, a) in acts.enumerated() where a.stationary && a.confidence != .low {
                let segEnd = i + 1 < acts.count ? acts[i + 1].startDate : end
                let s = max(a.startDate, start), e = min(segEnd, end)
                if e > s { segments.append((s, e)) }
            }
            // merge neighbours separated by < 10 min (short phone touches don't wake you up)
            var merged: [(Date, Date)] = []
            for seg in segments.sorted(by: { $0.0 < $1.0 }) {
                if let l = merged.last, seg.0.timeIntervalSince(l.1) < 600 { merged[merged.count - 1].1 = max(l.1, seg.1) }
                else { merged.append(seg) }
            }
            // only stretches of 30+ minutes count as sleep
            let sleepSegs = merged.filter { $0.1.timeIntervalSince($0.0) >= 30 * 60 }
            guard let first = sleepSegs.first else { completion(nil); return }
            let hours = sleepSegs.reduce(0) { $0 + $1.1.timeIntervalSince($1.0) } / 3600
            completion(Estimate(onset: first.0, hours: hours))
        }
    }
}
