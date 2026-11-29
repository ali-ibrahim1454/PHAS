import CoreData
import Foundation
import Combine

// MARK: - Persistence Controller
class PersistenceController {
    static let shared = PersistenceController()

    let container: NSPersistentContainer

    init(inMemory: Bool = false) {
        container = NSPersistentContainer(name: "PHASModel")

        if inMemory {
            container.persistentStoreDescriptions.first?.url = URL(fileURLWithPath: "/dev/null")
        }
        // Lightweight migration so the new Phase-2 attributes/entities load on an existing store
        container.persistentStoreDescriptions.forEach {
            $0.shouldMigrateStoreAutomatically = true
            $0.shouldInferMappingModelAutomatically = true
            // SR-08: encrypted at rest while device is locked
            $0.setOption(FileProtectionType.complete as NSObject,
                         forKey: NSPersistentStoreFileProtectionKey)
        }

        container.loadPersistentStores { [container] description, error in
            guard let error = error else { return }
            print("CoreData load error: \(error.localizedDescription) — resetting the local store")
            // last resort: remove the unreadable store file and start empty instead of crashing at launch
            if let url = description.url {
                try? container.persistentStoreCoordinator.destroyPersistentStore(at: url, ofType: description.type, options: nil)
            }
            container.loadPersistentStores { _, error2 in
                if let error2 = error2 { fatalError("CoreData load error: \(error2.localizedDescription)") }
            }
        }
        container.viewContext.automaticallyMergesChangesFromParent = true
        container.viewContext.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
    }

    /// Empty in-memory store for SwiftUI previews (no fake data is inserted).
    static var preview: PersistenceController = PersistenceController(inMemory: true)

    func save() {
        let ctx = container.viewContext
        guard ctx.hasChanges else { return }
        do { try ctx.save() } catch { print("CoreData save error: \(error)") }
    }
}

// MARK: - Aggregates read back from stored sessions
struct TodayGaitAggregate {
    var gaitScore: Double?        // duration-weighted mean of walking sessions
    var balanceScore: Double?     // (1 - balanceIndex) * 100
    var stepSymmetry: Double?
    var cadence: Double?
    var lateralSway: Double?
    var strideRegularity: Double?
    var anomalyToday: Bool = false
    var sessionCount: Int = 0
}

// MARK: - CoreData Repository
class HealthRepository: ObservableObject {
    private let context: NSManagedObjectContext

    init(context: NSManagedObjectContext) { self.context = context }

    // MARK: Daily HealthSession
    struct DailyInput {
        var steps: Int
        var activeMinutes: Int
        var calories: Double
        var sleepQuality: Double
        var sleepDuration: Double
        var healthScore: Double
        var activityScore: Double
        var gaitScore: Double?
        var balanceScore: Double?
        var sleepEnvScore: Double?
        var walkingSymmetry: Double?
        var noiseLevel: Double?
        var energyLevel: String
        var fallRisk: String
    }

    func saveSession(_ d: DailyInput) {
        let today = Calendar.current.startOfDay(for: Date())
        let session = fetchSession(for: today) ?? HealthSession(context: context)

        session.id = session.id ?? UUID()
        session.date = today
        session.steps = Int64(d.steps)
        session.activeMinutes = Int64(d.activeMinutes)
        session.caloriesBurned = d.calories
        session.sleepQuality = d.sleepQuality
        session.sleepDuration = d.sleepDuration
        session.healthScore = d.healthScore
        session.activityScore = d.activityScore
        session.gaitScore = d.gaitScore ?? -1
        session.balanceScore = d.balanceScore ?? -1
        session.sleepEnvScore = d.sleepEnvScore ?? -1
        session.walkingSymmetry = d.walkingSymmetry ?? -1
        session.stabilityScore = d.balanceScore ?? -1
        session.noiseLevel = d.noiseLevel ?? -1
        session.energyLevel = d.energyLevel
        session.fallRisk = d.fallRisk
        PersistenceController.shared.save()
    }

    func fetchSession(for date: Date) -> HealthSession? {
        let request: NSFetchRequest<HealthSession> = HealthSession.fetchRequest()
        let start = Calendar.current.startOfDay(for: date)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start)!
        request.predicate = NSPredicate(format: "date >= %@ AND date < %@", start as CVarArg, end as CVarArg)
        request.fetchLimit = 1
        return try? context.fetch(request).first
    }

    func fetchRecentSessions(days: Int = 7) -> [HealthSession] {
        let request: NSFetchRequest<HealthSession> = HealthSession.fetchRequest()
        let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: Date())!
        request.predicate = NSPredicate(format: "date >= %@", cutoff as CVarArg)
        request.sortDescriptors = [NSSortDescriptor(key: "date", ascending: true)]
        return (try? context.fetch(request)) ?? []
    }

    // MARK: Gait & Balance
    func saveGait(type: String, metrics m: GaitMetrics, date: Date = Date()) {
        let s = GaitSession(context: context)
        s.id = UUID(); s.date = date; s.sessionType = type
        s.duration = m.duration; s.stepCount = Int64(m.stepCount)
        s.cadence = m.cadence; s.lateralSway = m.lateralSway
        s.strideRegularity = m.strideRegularity; s.stepSymmetry = m.stepSymmetry
        s.gaitScore = m.gaitScore; s.balanceIndex = m.balanceIndex
        s.accelSway = 0; s.anomalyDetected = m.anomaly
        PersistenceController.shared.save()
    }

    func saveBalance(_ m: BalanceMetrics) {
        let s = GaitSession(context: context)
        s.id = UUID(); s.date = Date(); s.sessionType = "balance"
        s.duration = m.duration; s.stepCount = 0; s.cadence = 0
        s.lateralSway = m.angularSway; s.strideRegularity = 0; s.stepSymmetry = 0
        s.gaitScore = -1; s.balanceIndex = m.balanceIndex
        s.accelSway = m.accelSway; s.anomalyDetected = m.unstable
        PersistenceController.shared.save()
    }

    /// True if a manual walk / balance test was saved around this time (avoids counting the same walk twice).
    func hasManualSession(near date: Date) -> Bool {
        let req: NSFetchRequest<GaitSession> = GaitSession.fetchRequest()
        req.predicate = NSPredicate(format: "sessionType != %@ AND date >= %@ AND date <= %@", "auto",
                                    date.addingTimeInterval(-180) as NSDate, date.addingTimeInterval(180) as NSDate)
        return ((try? context.count(for: req)) ?? 0) > 0
    }

    func todayGaitAggregate() -> TodayGaitAggregate {
        let req: NSFetchRequest<GaitSession> = GaitSession.fetchRequest()
        let start = Calendar.current.startOfDay(for: Date())
        req.predicate = NSPredicate(format: "date >= %@", start as CVarArg)
        let all = (try? context.fetch(req)) ?? []
        var agg = TodayGaitAggregate()
        agg.sessionCount = all.count
        agg.anomalyToday = all.contains { $0.anomalyDetected }

        let walks = all.filter { $0.sessionType != "balance" && $0.gaitScore >= 0 }
        let totalDur = walks.reduce(0) { $0 + max($1.duration, 1) }
        if totalDur > 0 {
            func w(_ kp: KeyPath<GaitSession, Double>) -> Double {
                walks.reduce(0) { $0 + $1[keyPath: kp] * max($1.duration, 1) } / totalDur
            }
            agg.gaitScore = w(\.gaitScore)
            agg.stepSymmetry = w(\.stepSymmetry)
            agg.cadence = w(\.cadence)
            agg.lateralSway = w(\.lateralSway)
            agg.strideRegularity = w(\.strideRegularity)
        }
        // FR-19: stationary balance tests take priority, otherwise walking sway
        let tests = all.filter { $0.sessionType == "balance" }
        let source = tests.isEmpty ? walks.filter { $0.balanceIndex >= 0 } : tests   // pocket walks have no sway
        if !source.isEmpty {
            let idx = source.reduce(0) { $0 + $1.balanceIndex } / Double(source.count)
            agg.balanceScore = (1 - idx) * 100
        }
        return agg
    }

    // MARK: Sleep
    func saveSleep(_ r: SleepNightResult) {
        let s = SleepEnvironmentRecord(context: context)
        s.id = UUID()
        s.date = Calendar.current.startOfDay(for: r.end)
        s.startTime = r.start; s.endTime = r.end
        s.avgNoiseLevel = r.avgNoise; s.peakNoiseLevel = r.peakNoise
        s.noiseCategory = r.envScore >= 0 ? r.category.rawValue : "—"
        s.sleepEnvScore = r.envScore
        s.sleepQualityScore = r.qualityScore ?? -1
        s.sleepDurationHours = r.sleepHours
        s.disturbanceCount = Int64(r.disturbances)
        s.sampleCount = Int64(r.minutesSampled)
        s.wasTestSession = r.isTest
        PersistenceController.shared.save()
    }

    /// Latest real (non-test) night that ended today
    func todaySleepRecord() -> SleepEnvironmentRecord? {
        let req: NSFetchRequest<SleepEnvironmentRecord> = SleepEnvironmentRecord.fetchRequest()
        let start = Calendar.current.startOfDay(for: Date())
        req.predicate = NSPredicate(format: "date >= %@ AND wasTestSession == NO", start as CVarArg)
        req.sortDescriptors = [NSSortDescriptor(key: "endTime", ascending: false)]
        req.fetchLimit = 1
        return try? context.fetch(req).first
    }

    // MARK: Patterns
    func replaceDetectedPatterns(_ patterns: [PatternResult], rangeStart: Date, rangeEnd: Date) {
        let req: NSFetchRequest<NSFetchRequestResult> = NSFetchRequest(entityName: "DetectedPattern")
        _ = try? context.execute(NSBatchDeleteRequest(fetchRequest: req))
        for p in patterns {
            let d = DetectedPattern(context: context)
            d.id = UUID(); d.patternType = p.type.rawValue; d.patternLabel = p.label
            d.detail = p.detail; d.trendDirection = p.trend.rawValue
            d.detectedAt = Date(); d.rangeStart = rangeStart; d.rangeEnd = rangeEnd
            d.evidenceCount = Int64(p.evidence)
        }
        PersistenceController.shared.save()
    }

    // MARK: Alerts
    func logAlert(title: String, message: String, type: String) {
        let a = PHASAlert(context: context)
        a.id = UUID(); a.timestamp = Date(); a.title = title
        a.message = message; a.type = type; a.isRead = false
        PersistenceController.shared.save()
    }

    func deleteAllData() {
        let entities = ["HealthSession", "AccelerometerSample", "PHASAlert",
                        "GaitSession", "SleepEnvironmentRecord", "DetectedPattern"]
        for entity in entities {
            let request = NSFetchRequest<NSFetchRequestResult>(entityName: entity)
            let delete = NSBatchDeleteRequest(fetchRequest: request)
            delete.resultType = .resultTypeObjectIDs
            if let result = try? context.execute(delete) as? NSBatchDeleteResult,
               let ids = result.result as? [NSManagedObjectID] {
                NSManagedObjectContext.mergeChanges(fromRemoteContextSave: [NSDeletedObjectsKey: ids],
                                                    into: [context])
            }
        }
        PersistenceController.shared.save()
    }
}
