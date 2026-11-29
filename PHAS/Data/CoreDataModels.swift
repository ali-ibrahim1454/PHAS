import CoreData
import Foundation

// MARK: - HealthSession (CoreData Entity)
// Add this entity manually in PHASModel.xcdatamodeld
// Entity Name: HealthSession
// Codegen: Manual/None (use this file)

@objc(HealthSession)
public class HealthSession: NSManagedObject {}

extension HealthSession {
    @nonobjc public class func fetchRequest() -> NSFetchRequest<HealthSession> {
        return NSFetchRequest<HealthSession>(entityName: "HealthSession")
    }

    @NSManaged public var id: UUID?
    @NSManaged public var date: Date
    @NSManaged public var steps: Int64
    @NSManaged public var activeMinutes: Int64
    @NSManaged public var caloriesBurned: Double
    @NSManaged public var sleepQuality: Double       // 0–100
    @NSManaged public var sleepDuration: Double      // hours
    @NSManaged public var healthScore: Double        // 0–100
    @NSManaged public var walkingSymmetry: Double    // 0–100
    @NSManaged public var stabilityScore: Double     // 0–100
    @NSManaged public var noiseLevel: Double         // dB
    @NSManaged public var energyLevel: String
    @NSManaged public var fallRisk: String
    // Component scores used by the Daily Health Score (SRDS). -1 means "not measured".
    @NSManaged public var activityScore: Double
    @NSManaged public var gaitScore: Double
    @NSManaged public var balanceScore: Double
    @NSManaged public var sleepEnvScore: Double
}

extension HealthSession: Identifiable {}

// MARK: - AccelerometerSample (CoreData Entity)
// Entity Name: AccelerometerSample

@objc(AccelerometerSample)
public class AccelerometerSample: NSManagedObject {}

extension AccelerometerSample {
    @nonobjc public class func fetchRequest() -> NSFetchRequest<AccelerometerSample> {
        return NSFetchRequest<AccelerometerSample>(entityName: "AccelerometerSample")
    }

    @NSManaged public var id: UUID?
    @NSManaged public var timestamp: Date
    @NSManaged public var x: Double
    @NSManaged public var y: Double
    @NSManaged public var z: Double
    @NSManaged public var magnitude: Double
}

extension AccelerometerSample: Identifiable {}

// MARK: - PHASAlert (CoreData Entity)
// Entity Name: PHASAlert

@objc(PHASAlert)
public class PHASAlert: NSManagedObject {}

extension PHASAlert {
    @nonobjc public class func fetchRequest() -> NSFetchRequest<PHASAlert> {
        return NSFetchRequest<PHASAlert>(entityName: "PHASAlert")
    }

    @NSManaged public var id: UUID?
    @NSManaged public var timestamp: Date
    @NSManaged public var title: String
    @NSManaged public var message: String
    @NSManaged public var type: String
    @NSManaged public var isRead: Bool
}

extension PHASAlert: Identifiable {}


// MARK: - GaitSession (CoreData Entity)
@objc(GaitSession)
public class GaitSession: NSManagedObject {}

extension GaitSession {
    @nonobjc public class func fetchRequest() -> NSFetchRequest<GaitSession> {
        return NSFetchRequest<GaitSession>(entityName: "GaitSession")
    }
    @NSManaged public var id: UUID?
    @NSManaged public var date: Date
    @NSManaged public var sessionType: String      // "walk" | "auto" | "balance"
    @NSManaged public var duration: Double         // seconds
    @NSManaged public var stepCount: Int64
    @NSManaged public var cadence: Double          // steps/min
    @NSManaged public var lateralSway: Double      // rad/s
    @NSManaged public var strideRegularity: Double // 0-1
    @NSManaged public var stepSymmetry: Double     // 0-100
    @NSManaged public var gaitScore: Double        // 0-100 (-1 for balance tests)
    @NSManaged public var balanceIndex: Double     // 0 perfect .. 1 unstable
    @NSManaged public var accelSway: Double        // g RMS (balance test)
    @NSManaged public var anomalyDetected: Bool
}
extension GaitSession: Identifiable {}

// MARK: - SleepEnvironmentRecord (CoreData Entity)
@objc(SleepEnvironmentRecord)
public class SleepEnvironmentRecord: NSManagedObject {}

extension SleepEnvironmentRecord {
    @nonobjc public class func fetchRequest() -> NSFetchRequest<SleepEnvironmentRecord> {
        return NSFetchRequest<SleepEnvironmentRecord>(entityName: "SleepEnvironmentRecord")
    }
    @NSManaged public var id: UUID?
    @NSManaged public var date: Date               // day the night ended (wake-up day)
    @NSManaged public var startTime: Date
    @NSManaged public var endTime: Date
    @NSManaged public var avgNoiseLevel: Double
    @NSManaged public var peakNoiseLevel: Double
    @NSManaged public var noiseCategory: String
    @NSManaged public var sleepEnvScore: Double
    @NSManaged public var sleepQualityScore: Double // -1 if sleep onset not detected
    @NSManaged public var sleepDurationHours: Double
    @NSManaged public var disturbanceCount: Int64
    @NSManaged public var sampleCount: Int64        // minutes of noise samples
    @NSManaged public var wasTestSession: Bool
}
extension SleepEnvironmentRecord: Identifiable {}

// MARK: - DetectedPattern (CoreData Entity)
@objc(DetectedPattern)
public class DetectedPattern: NSManagedObject {}

extension DetectedPattern {
    @nonobjc public class func fetchRequest() -> NSFetchRequest<DetectedPattern> {
        return NSFetchRequest<DetectedPattern>(entityName: "DetectedPattern")
    }
    @NSManaged public var id: UUID?
    @NSManaged public var patternType: String
    @NSManaged public var patternLabel: String
    @NSManaged public var detail: String
    @NSManaged public var trendDirection: String
    @NSManaged public var detectedAt: Date
    @NSManaged public var rangeStart: Date
    @NSManaged public var rangeEnd: Date
    @NSManaged public var evidenceCount: Int64
}
extension DetectedPattern: Identifiable {}
