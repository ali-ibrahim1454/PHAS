import SwiftUI
import Charts
import CoreData

// MARK: - Screen 6 — Sleep Environment Monitor
struct SleepMonitorView: View {
    @ObservedObject private var sleep = SleepMonitorManager.shared
    @ObservedObject private var mic = EnvironmentMonitor.shared
    @EnvironmentObject var healthKit: HealthKitManager

    @FetchRequest(
        sortDescriptors: [NSSortDescriptor(key: "endTime", ascending: false)],
        predicate: NSPredicate(format: "endTime >= %@", NSDate(timeIntervalSinceNow: -30 * 24 * 3600))
    ) private var records: FetchedResults<SleepEnvironmentRecord>

    private var nights: [SleepEnvironmentRecord] { records.filter { !$0.wasTestSession } }
    private var latest: SleepEnvironmentRecord? { records.first }

    var body: some View {
        ZStack {
            Color.phNavy.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    ScreenHeader(title: "Sleep Environment",
                                 subtitle: sleep.state == .sleeping ? "Monitoring in progress" : (sleep.enabled ? "Scheduled · \(timeString(sleep.startMinutes)) – \(timeString(sleep.endMinutes))" : "Monitoring off"),
                                 live: sleep.state == .sleeping,
                                 onRefresh: refreshAll)

                    DisclaimerBanner(text: "Noise levels are estimates from the iPhone microphone, not calibrated acoustic measurements. No audio is recorded or stored.")

                    scheduleCard
                    if sleep.state == .sleeping { liveCard }
                    if let m = sleep.message { InsightBanner(icon: "info.circle.fill", text: m, color: .phBlue) }
                    if mic.permissionDenied {
                        InsightBanner(icon: "mic.slash.fill", text: "Microphone permission is denied, so sleep monitoring is disabled. Enable it in Settings › PHAS.", color: .phRed)
                    }
                    if let r = latest { lastNightCard(r) }
                    trendCard
                    recommendations
                    Spacer().frame(height: 100)
                }
                .padding(.horizontal, 18)
            }
            .refreshable { refreshAll() }
        }
    }

    private func refreshAll() {
        DailyScoreService.shared.refreshFromStore()
        SleepMonitorManager.shared.tick()
        healthKit.fetchSleep()
    }

    // MARK: Schedule (FR-22)
    private var scheduleCard: some View {
        PHCard {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: $sleep.enabled) {
                    Text("Sleep schedule").font(.system(size: 14, weight: .semibold)).foregroundColor(.white)
                }.tint(.phPurple)
                HStack {
                    DatePicker("Bedtime", selection: timeBinding(get: { sleep.startMinutes }, set: { sleep.startMinutes = $0 }),
                               displayedComponents: .hourAndMinute)
                }.foregroundColor(.white)
                HStack {
                    DatePicker("Wake-up", selection: timeBinding(get: { sleep.endMinutes }, set: { sleep.endMinutes = $0 }),
                               displayedComponents: .hourAndMinute)
                }.foregroundColor(.white)
                if let w = sleep.scheduleWarning {
                    Label(w, systemImage: "exclamationmark.triangle.fill").font(.system(size: 11, weight: .semibold)).foregroundColor(.phRed)
                }
                Text("iOS cannot start the microphone from a closed app. You'll get a reminder at bedtime — open PHAS, keep it running with the phone charging on the bed or nightstand, and monitoring starts automatically. It stops by itself at wake-up time.")
                    .font(.system(size: 11)).foregroundColor(.phTextDim).lineSpacing(2)
                if sleep.state == .awake {
                    Button { sleep.startNow() } label: {
                        Label(sleep.isInsideWindow() ? "Start monitoring now" : "Run a test session (max 30 min)", systemImage: "moon.zzz.fill")
                            .font(.system(size: 14, weight: .semibold)).foregroundColor(.phPurple)
                            .frame(maxWidth: .infinity).frame(height: 46)
                            .background(Color.phPurple.opacity(0.12)).cornerRadius(12)
                    }
                }
            }
        }
    }

    // MARK: Live card
    private var liveCard: some View {
        PHCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(sleep.isTestSession ? "TEST SESSION" : "TONIGHT").font(.system(size: 10, weight: .semibold)).tracking(1.2).foregroundColor(.phGreen)
                    Spacer()
                    if let s = sleep.sessionStart {
                        Text(s, style: .timer).font(.system(size: 12, design: .monospaced)).foregroundColor(.white)
                    }
                }
                HStack(alignment: .lastTextBaseline, spacing: 6) {
                    Text(String(format: "%.0f", mic.noiseLevelDB)).font(.system(size: 44, weight: .bold, design: .rounded)).foregroundColor(.white)
                    Text("dB (est.)").font(.system(size: 12)).foregroundColor(.phTextMuted)
                    Spacer()
                    Label(mic.noiseCategory.rawValue, systemImage: mic.noiseCategory.icon)
                        .font(.system(size: 12, weight: .semibold)).foregroundColor(mic.noiseCategory.color)
                }
                NoiseBarsView(values: mic.orderedNoiseBuffer).frame(height: 50)
                HStack(spacing: 10) {
                    MetricTile(icon: "clock", label: "Minutes sampled", value: "\(sleep.minutesSampled)", color: .phBlue)
                    MetricTile(icon: "bed.double.fill", label: "Disturbances", value: "\(sleep.disturbances)", color: .phAmber)
                    MetricTile(icon: "moon.fill", label: "Asleep since", value: sleep.sleepOnset.map { $0.formatted(date: .omitted, time: .shortened) } ?? "detecting…", color: .phPurple)
                }
                Button { sleep.stop() } label: {
                    Text("Stop & save").font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                        .frame(maxWidth: .infinity).frame(height: 46).background(Color.phRed.opacity(0.75)).cornerRadius(12)
                }
            }
        }
    }

    // MARK: Last night
    private func lastNightCard(_ r: SleepEnvironmentRecord) -> some View {
        PHCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionLabel(text: r.wasTestSession ? "Last test session" : "Last night")
                    Spacer()
                    Text(r.endTime.formatted(date: .abbreviated, time: .shortened)).font(.system(size: 10)).foregroundColor(.phTextDim)
                }
                HStack(spacing: 8) {
                    ScoreGauge(title: "Sleep Environment Score", value: r.sleepEnvScore >= 0 ? r.sleepEnvScore : nil,
                               color: r.sleepEnvScore >= 0 ? scoreColor(r.sleepEnvScore) : .phPurple, size: 104)
                    ScoreGauge(title: "Sleep Quality", value: r.sleepQualityScore >= 0 ? r.sleepQualityScore : nil,
                               color: r.sleepQualityScore >= 0 ? scoreColor(r.sleepQualityScore) : .phPurple, size: 104)
                }
                if r.sampleCount > 0 {
                    let cat = NoiseCategory(rawValue: r.noiseCategory) ?? .moderate
                    MetricRow(label: "Environment", value: cat.rawValue, valueColor: cat.color)
                    MetricRow(label: "Average / peak noise", value: String(format: "%.0f / %.0f dB", r.avgNoiseLevel, r.peakNoiseLevel))
                } else {
                    InsightBanner(icon: "iphone.motion",
                                  text: "PHAS was not running, so this night was estimated from the iPhone's motion history. There is no noise data. Keep the app open at bedtime for full results.",
                                  color: .phBlue)
                }
                MetricRow(label: "Estimated sleep time", value: r.sleepDurationHours > 0 ? String(format: "%.1f h", r.sleepDurationHours) : "not detected")
                MetricRow(label: "Disturbances", value: "\(r.disturbanceCount)")
                if r.sampleCount > 0 { MetricRow(label: "Noise samples", value: "\(r.sampleCount) min") }
            }
        }
    }

    // MARK: 7-day trend (FR-25)
    private struct Night: Identifiable { let day: Date; let score: Double; var id: Date { day } }
    private var last7: [Night] {
        nights.filter { $0.sleepEnvScore >= 0 }.prefix(7).map { Night(day: $0.date, score: $0.sleepEnvScore) }.reversed()
    }

    private var trendCard: some View {
        PHCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(text: "Environment score · last 7 nights")
                if last7.isEmpty {
                    Text("No nights recorded yet. Complete a night (or a test session) to see your trend.").font(.system(size: 12)).foregroundColor(.phTextDim)
                } else {
                    Chart(last7) { n in
                        BarMark(x: .value("Night", n.day, unit: .day), y: .value("Score", n.score))
                            .foregroundStyle(scoreColor(n.score)).cornerRadius(4)
                    }
                    .chartYScale(domain: 0...100).frame(height: 130)
                    let avg = last7.map { $0.score }.reduce(0, +) / Double(last7.count)
                    Text(String(format: "Average %.0f over %d night(s)", avg, last7.count)).font(.system(size: 11)).foregroundColor(.phTextMuted)
                }
            }
        }
    }

    // MARK: Recommendations (FR-26) — environment advice only, no medical claims (SR-03)
    @ViewBuilder private var recommendations: some View {
        let recent = nights.filter { $0.sleepEnvScore >= 0 }.prefix(7)
        let poor = recent.filter { $0.sleepEnvScore < 60 }.count
        if recent.count >= 3 && poor >= 3 {
            InsightBanner(icon: "lightbulb.fill",
                          text: "Your bedroom has scored below 60 on \(poor) of the last \(recent.count) nights. Consider closing windows, moving the phone and other noise sources away from the bed, or using a fan or white-noise source at a steady, low volume.",
                          color: .phAmber)
        } else if recent.count >= 3 {
            InsightBanner(icon: "checkmark.seal.fill", text: "Your sleep environment has been consistently good. Keep your routine.", color: .phGreen)
        }
    }

    // MARK: Helpers
    private func timeString(_ minutes: Int) -> String {
        let d = Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date())!
        return d.formatted(date: .omitted, time: .shortened)
    }
    private func timeBinding(get: @escaping () -> Int, set: @escaping (Int) -> Void) -> Binding<Date> {
        Binding(
            get: { Calendar.current.date(bySettingHour: get() / 60, minute: get() % 60, second: 0, of: Date())! },
            set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); set((c.hour ?? 0) * 60 + (c.minute ?? 0)) })
    }
}
