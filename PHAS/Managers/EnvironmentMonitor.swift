import AVFoundation
import SwiftUI
import Combine

// MARK: - Environment Monitor (microphone level metering — no audio is stored)
/// Uses AVAudioRecorder metering writing to /dev/null, so only numeric levels exist (SRDS §Microphone).
/// Readings are estimates: dB SPL ≈ dBFS + calibration offset (SR-02).
final class EnvironmentMonitor: ObservableObject {
    static let shared = EnvironmentMonitor()

    private var recorder: AVAudioRecorder?
    private var meterTimer: Timer?
    private var interruptionObserver: NSObjectProtocol?

    @Published var noiseLevelDB: Double = 0
    @Published var noiseCategory: NoiseCategory = .quiet
    @Published var isMonitoring = false
    @Published var permissionDenied = false
    @Published var noiseBuffer: [Double] = Array(repeating: 0, count: 60)
    private var bufferIndex = 0

    /// Called ~2×/second on the main thread with the current estimated dB.
    var onSample: ((Double) -> Void)?

    static let calibrationKey = "micCalibrationOffsetDB"
    /// Typical iPhone mic: 0 dBFS ≈ 90–100 dB SPL in measurement mode. User-adjustable.
    var calibrationOffset: Double {
        let v = UserDefaults.standard.double(forKey: Self.calibrationKey)
        return v == 0 ? 90 : v
    }

    func requestPermission(_ completion: @escaping (Bool) -> Void) {
        AVAudioApplication.requestRecordPermission { granted in
            DispatchQueue.main.async { self.permissionDenied = !granted; completion(granted) }
        }
    }

    func start() {
        guard !isMonitoring else { return }
        requestPermission { [weak self] granted in
            guard let self = self, granted else { return }
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.record, mode: .measurement, options: [])
                try session.setActive(true)
                let settings: [String: Any] = [
                    AVFormatIDKey: Int(kAudioFormatAppleLossless),
                    AVSampleRateKey: 44100.0,
                    AVNumberOfChannelsKey: 1,
                    AVEncoderAudioQualityKey: AVAudioQuality.min.rawValue
                ]
                let rec = try AVAudioRecorder(url: URL(fileURLWithPath: "/dev/null"), settings: settings)
                rec.isMeteringEnabled = true
                guard rec.record() else { return }
                self.recorder = rec
                self.isMonitoring = true
                self.meterTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
                self.observeInterruptions()
            } catch {
                print("Mic monitor error: \(error)")
            }
        }
    }

    private func tick() {
        guard let rec = recorder else { return }
        rec.updateMeters()
        let dbfs = Double(rec.averagePower(forChannel: 0))
        guard dbfs > -159 else { return }           // recorder still warming up
        let db = max(0, min(120, dbfs + calibrationOffset))
        noiseLevelDB = db
        noiseCategory = NoiseCategory.classify(db)
        noiseBuffer[bufferIndex % 60] = db
        bufferIndex += 1
        onSample?(db)
    }

    private func observeInterruptions() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            guard let self = self, self.isMonitoring,
                  let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .ended else { return }
            try? AVAudioSession.sharedInstance().setActive(true)
            self.recorder?.record()
        }
    }

    func stop() {
        meterTimer?.invalidate(); meterTimer = nil
        recorder?.stop(); recorder = nil
        if let o = interruptionObserver { NotificationCenter.default.removeObserver(o); interruptionObserver = nil }
        isMonitoring = false
        onSample = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    var orderedNoiseBuffer: [Double] {
        let idx = bufferIndex % 60
        return Array(noiseBuffer[idx...]) + Array(noiseBuffer[..<idx])
    }
}
