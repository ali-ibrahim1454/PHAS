import SwiftUI
import Charts
import CoreData

// MARK: - Screen 5 — Gait & Balance Diagnostics
struct GaitBalanceView: View {
    @EnvironmentObject var motion: MotionManager
    @EnvironmentObject var healthKit: HealthKitManager
    @ObservedObject private var gait = GaitBalanceManager.shared
    @ObservedObject private var bg = BackgroundGaitService.shared

    @FetchRequest(
        sortDescriptors: [NSSortDescriptor(key: "date", ascending: false)],
        predicate: NSPredicate(format: "date >= %@", NSDate(timeIntervalSinceNow: -14 * 24 * 3600))
    ) private var sessions: FetchedResults<GaitSession>

    var body: some View {
        ZStack {
            Color.phNavy.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    ScreenHeader(title: "Gait & Balance",
                                 subtitle: motion.sensorsAvailable ? "Live · \(motion.currentActivity.rawValue) · \(Int(motion.sampleRateHz)) Hz" : "Motion sensors unavailable on this device",
                                 live: motion.sensorsAvailable,
                                 onRefresh: refreshAll)

                    DisclaimerBanner(text: "Results are not a medical diagnosis and do not replace professional medical evaluation.")

                    // Gauges
                    PHCard {
                        HStack(spacing: 8) {
                            ScoreGauge(title: "Gait Quality Score", value: healthKit.gaitScoreToday,
                                       color: healthKit.gaitScoreToday.map(scoreColor) ?? .phTeal)
                            ScoreGauge(title: "Balance Stability", value: healthKit.balanceScoreToday,
                                       color: healthKit.balanceScoreToday.map(scoreColor) ?? .phBlue)
                        }
                    }

                    controlCard

                    if let m = gait.lastGait { walkResult(m) }
                    if let b = gait.lastBalance { balanceResult(b) }

                    if gait.today.sessionCount > 0 { todayCard }
                    appleMetricsCard
                    trendCard
                    historyCard

                    autoMonitoringCard
                    Spacer().frame(height: 100)
                }
                .padding(.horizontal, 18)
            }
        }
        .onAppear { gait.refreshToday() }
        .refreshable { refreshAll() }
    }

    private func refreshAll() {
        DailyScoreService.shared.refreshFromStore()
        BackgroundGaitService.shared.analyzePending()
        gait.refreshToday()
        healthKit.fetchAllData()
        motion.refreshSedentary()
    }

    // MARK: Control card
    @ViewBuilder private var controlCard: some View {
        PHCard {
            VStack(alignment: .leading, spacing: 12) {
                switch gait.mode {
                case .idle:
                    Text("ANALYSE NOW").font(.system(size: 10, weight: .semibold)).tracking(1.2).foregroundColor(.phTextDim)
                    Text("Hold the phone at waist or chest level and walk naturally in a straight line for 30+ seconds. For the balance test, hold it against your chest and stand still.")
                        .font(.system(size: 12)).foregroundColor(.phTextMuted).lineSpacing(3)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("WHERE IS THE PHONE?").font(.system(size: 10, weight: .semibold)).tracking(1.2).foregroundColor(.phTextDim)
                        HStack(spacing: 8) {
                            ForEach(GaitPlacement.allCases) { p in
                                Button { gait.placement = p } label: {
                                    Label(p.rawValue, systemImage: p.icon)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(gait.placement == p ? .white : .phTextMuted)
                                        .lineLimit(1).minimumScaleFactor(0.7)
                                        .frame(maxWidth: .infinity).frame(height: 38)
                                        .background(gait.placement == p ? Color.phBlue : Color.white.opacity(0.06))
                                        .cornerRadius(10)
                                }
                            }
                        }
                        Text(gait.placement.hint).font(.system(size: 11)).foregroundColor(.phTextDim)
                    }
                    PHPrimaryButton(title: "Start Gait Analysis") { gait.startWalkSession() }
                    Button { gait.startBalanceTest() } label: {
                        Label("Balance Test (30 s)", systemImage: "figure.stand")
                            .font(.system(size: 15, weight: .semibold)).foregroundColor(.phTeal)
                            .frame(maxWidth: .infinity).frame(height: 48)
                            .background(Color.phTeal.opacity(0.1)).cornerRadius(14)
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.phTeal.opacity(0.3), lineWidth: 1))
                    }
                    if !motion.sensorsAvailable {
                        Text("Gait analysis needs a real iPhone — the simulator has no motion sensors.")
                            .font(.system(size: 11)).foregroundColor(.phAmber)
                    }
                case .countdown(let n):
                    VStack(spacing: 8) {
                        Text("Place the phone against your chest and stand still").font(.system(size: 12)).foregroundColor(.phTextMuted)
                        Text("\(n)").font(.system(size: 64, weight: .bold, design: .rounded)).foregroundColor(.phTeal)
                        stopButton("Cancel") { gait.cancel() }
                    }.frame(maxWidth: .infinity)
                case .walking:
                    HStack { Text("RECORDING WALK").font(.system(size: 10, weight: .semibold)).tracking(1.2).foregroundColor(.phGreen); Spacer()
                        Text(String(format: "%.0f s", gait.elapsed)).font(.system(size: 13, design: .monospaced)).foregroundColor(.white) }
                    AccelerometerWaveView(buffer: motion.orderedBuffer, color: .phTeal).frame(height: 60)
                    HStack(spacing: 10) {
                        MetricTile(icon: "shoeprints.fill", label: "Steps", value: "\(gait.liveSteps)", color: .phBlue)
                        MetricTile(icon: "metronome.fill", label: "Cadence", value: gait.liveCadence > 0 ? String(format: "%.0f spm", gait.liveCadence) : "…", color: .phTeal)
                        MetricTile(icon: "waveform.path", label: "Sway", value: String(format: "%.2f", gait.liveSway), color: .phPurple)
                    }
                    stopButton("Stop & Analyse") { gait.stopWalkSession() }
                case .balance:
                    HStack { Text("BALANCE TEST — STAND STILL").font(.system(size: 10, weight: .semibold)).tracking(1.2).foregroundColor(.phGreen); Spacer()
                        Text(String(format: "%.0f / %.0f s", gait.elapsed, GaitBalanceManager.balanceTestSeconds)).font(.system(size: 12, design: .monospaced)).foregroundColor(.white) }
                    ProgressView(value: min(gait.elapsed / GaitBalanceManager.balanceTestSeconds, 1)).tint(.phTeal)
                    MetricTile(icon: "waveform.path", label: "Live sway (rad/s)", value: String(format: "%.3f", gait.liveSway), color: .phPurple)
                    stopButton("Cancel") { gait.cancel() }
                }
                if let e = gait.errorMessage {
                    Text(e).font(.system(size: 12)).foregroundColor(.phRed)
                }
            }
        }
    }

    private func stopButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                .frame(maxWidth: .infinity).frame(height: 48)
                .background(Color.phRed.opacity(0.75)).cornerRadius(14)
        }
    }

    // MARK: Results
    private func walkResult(_ m: GaitMetrics) -> some View {
        VStack(spacing: 10) {
            HStack { SectionLabel(text: "Last walking session"); Spacer()
                Text("Score \(Int(m.gaitScore))").font(.system(size: 12, weight: .bold)).foregroundColor(scoreColor(m.gaitScore)) }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                MetricTile(icon: "metronome.fill", label: "Cadence", value: String(format: "%.0f steps/min", m.cadence), color: .phTeal)
                MetricTile(icon: "arrow.left.arrow.right", label: "Stride regularity", value: "\(m.regularityLabel) · \(Int(m.strideRegularity * 100))%", color: .phBlue)
                MetricTile(icon: "figure.walk.motion", label: "Step symmetry", value: String(format: "%.0f%%", m.stepSymmetry), color: .phGreen)
                MetricTile(icon: "waveform.path", label: "Lateral sway", value: m.swayUsed ? String(format: "%.2f rad/s", m.lateralSway) : "not measured (pocket)", color: .phPurple)
                MetricTile(icon: "shoeprints.fill", label: "Steps analysed", value: "\(m.stepCount) in \(Int(m.duration))s", color: .phAmber)
                MetricTile(icon: "shield.fill", label: "Balance index", value: m.swayUsed ? String(format: "%.2f (0 = best)", m.balanceIndex) : "not measured", color: .phBlue)
            }
            if m.anomaly {
                InsightBanner(icon: "exclamationmark.triangle.fill",
                              text: "Gait irregularity detected. If this keeps happening, please consult a healthcare professional.", color: .phRed)
            }
        }
    }

    private func balanceResult(_ b: BalanceMetrics) -> some View {
        VStack(spacing: 10) {
            HStack { SectionLabel(text: "Last balance test"); Spacer()
                Text("Stability \(Int(b.balanceScore))").font(.system(size: 12, weight: .bold)).foregroundColor(scoreColor(b.balanceScore)) }
            HStack(spacing: 10) {
                MetricTile(icon: "waveform.path", label: "Angular sway", value: String(format: "%.3f rad/s", b.angularSway), color: .phPurple)
                MetricTile(icon: "arrow.left.and.right", label: "Lateral accel.", value: String(format: "%.1f mg", b.accelSway * 1000), color: .phTeal)
            }
            if b.unstable {
                InsightBanner(icon: "exclamationmark.triangle.fill",
                              text: "Balance instability detected. If this keeps happening, please consult a healthcare professional.", color: .phRed)
            }
        }
    }

    private var todayCard: some View {
        PHCard {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "Today · \(gait.today.sessionCount) session(s)")
                if let c = gait.today.cadence { MetricRow(label: "Average cadence", value: String(format: "%.0f steps/min", c)) }
                if let s = gait.today.stepSymmetry { MetricRow(label: "Step symmetry", value: String(format: "%.0f%%", s)) }
                if let r = gait.today.strideRegularity { MetricRow(label: "Stride regularity", value: String(format: "%.0f%%", r * 100)) }
                MetricRow(label: "Fall-risk indicator", value: healthKit.fallRisk,
                          valueColor: healthKit.fallRisk == "Low" ? .phGreen : healthKit.fallRisk == "Moderate" ? .phAmber : .phRed)
            }
        }
    }

    // MARK: Automatic monitoring (works with the app closed)
    private var autoMonitoringCard: some View {
        PHCard {
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: $gait.autoCapture) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Automatic gait monitoring").font(.system(size: 14, weight: .semibold)).foregroundColor(.white)
                        Text(bg.recorderAvailable ? "ON · works in the background" : "Needs PHAS to be open on this iPhone")
                            .font(.system(size: 11, weight: .medium)).foregroundColor(bg.recorderAvailable ? .phGreen : .phAmber)
                    }
                }.tint(.phTeal)
                Text(bg.recorderAvailable
                     ? "Your iPhone records its motion even when PHAS is closed. PHAS finds your walks, analyses them and sends a notification: an alert if something looks wrong, and one \"all normal\" message a day. iOS decides when a closed app may wake up, so results can arrive with a delay. Opening the app analyses everything immediately."
                     : "This iPhone cannot record motion in the background, so automatic analysis only runs while PHAS is open.")
                    .font(.system(size: 11)).foregroundColor(.phTextDim).lineSpacing(2)
                Text("In the background the gyroscope is not available: sway is not measured and balance is only an estimate from how steady your steps are. Use the Balance Test for an accurate value.")
                    .font(.system(size: 10)).foregroundColor(.phTextDim)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(bg.lastAnalysis.map { "Last checked " + $0.formatted(date: .omitted, time: .shortened) } ?? "Not checked yet")
                            .font(.system(size: 11)).foregroundColor(.phTextMuted)
                        if !bg.lastResultText.isEmpty { Text(bg.lastResultText).font(.system(size: 10)).foregroundColor(.phTextDim) }
                    }
                    Spacer()
                    Button { bg.analyzePending() } label: {
                        Text(bg.isAnalyzing ? "Analysing…" : "Analyse now")
                            .font(.system(size: 12, weight: .semibold)).foregroundColor(.phTeal)
                            .padding(.horizontal, 14).frame(height: 34)
                            .background(Color.phTeal.opacity(0.12)).cornerRadius(10)
                    }.disabled(bg.isAnalyzing || !bg.recorderAvailable)
                }
            }
        }
    }

    // MARK: iPhone's own passive walking metrics (no button needed)
    private var appleMetricsCard: some View {
        PHCard {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "From your iPhone · automatic")
                MetricRow(label: "Walking speed", value: healthKit.walkingSpeed > 0 ? String(format: "%.2f m/s", healthKit.walkingSpeed) : "—")
                MetricRow(label: "Walking asymmetry", value: healthKit.walkingAsymmetry > 0 ? String(format: "%.1f %%", healthKit.walkingAsymmetry) : "—")
                MetricRow(label: "Double support time", value: healthKit.walkingDoubleSupportTime > 0 ? String(format: "%.1f %%", healthKit.walkingDoubleSupportTime) : "—")
                Text("Your iPhone measures these by itself while it is carried (for example in a pocket). Values appear after you have walked with the phone for a while.")
                    .font(.system(size: 10)).foregroundColor(.phTextDim)
            }
        }
    }

    // MARK: Trend (per-day mean gait score)
    private struct DayPoint: Identifiable { let day: Date; let gait: Double?; let balance: Double?; var id: Date { day } }
    private var dayPoints: [DayPoint] {
        let cal = Calendar.current
        let grouped = Dictionary(grouping: Array(sessions)) { cal.startOfDay(for: $0.date) }
        return grouped.keys.sorted().map { d in
            let g = grouped[d]!.filter { $0.gaitScore >= 0 }.map { $0.gaitScore }
            let b = grouped[d]!.map { (1 - $0.balanceIndex) * 100 }
            return DayPoint(day: d, gait: g.isEmpty ? nil : g.reduce(0, +) / Double(g.count),
                            balance: b.isEmpty ? nil : b.reduce(0, +) / Double(b.count))
        }
    }

    private var trendCard: some View {
        PHCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(text: "Trend · last 14 days")
                if dayPoints.isEmpty {
                    Text("No sessions yet — run a gait analysis to start your trend.").font(.system(size: 12)).foregroundColor(.phTextDim)
                } else {
                    Chart {
                        ForEach(dayPoints) { p in
                            if let g = p.gait {
                                LineMark(x: .value("Day", p.day, unit: .day), y: .value("Score", g), series: .value("Metric", "Gait"))
                                    .foregroundStyle(Color.phTeal)
                                PointMark(x: .value("Day", p.day, unit: .day), y: .value("Score", g)).foregroundStyle(Color.phTeal)
                            }
                            if let b = p.balance {
                                LineMark(x: .value("Day", p.day, unit: .day), y: .value("Score", b), series: .value("Metric", "Balance"))
                                    .foregroundStyle(Color.phBlue)
                                PointMark(x: .value("Day", p.day, unit: .day), y: .value("Score", b)).foregroundStyle(Color.phBlue)
                            }
                        }
                    }
                    .chartYScale(domain: 0...100).frame(height: 140)
                    HStack(spacing: 14) {
                        Label("Gait", systemImage: "circle.fill").foregroundColor(.phTeal)
                        Label("Balance", systemImage: "circle.fill").foregroundColor(.phBlue)
                    }.font(.system(size: 10))
                }
            }
        }
    }

    private var historyCard: some View {
        PHCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(text: "Session history")
                if sessions.isEmpty {
                    Text("Nothing recorded yet.").font(.system(size: 12)).foregroundColor(.phTextDim)
                }
                ForEach(sessions.prefix(8)) { s in
                    HStack {
                        Image(systemName: s.sessionType == "balance" ? "figure.stand" : "figure.walk")
                            .foregroundColor(s.anomalyDetected ? .phRed : .phTeal).frame(width: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.sessionType == "balance" ? "Balance test" : s.sessionType == "auto" ? "Auto-captured walk" : "Walking session")
                                .font(.system(size: 13, weight: .medium)).foregroundColor(.white)
                            Text(s.date.formatted(date: .abbreviated, time: .shortened)).font(.system(size: 10)).foregroundColor(.phTextDim)
                        }
                        Spacer()
                        Text(s.sessionType == "balance" ? String(format: "%.0f%% stable", (1 - s.balanceIndex) * 100)
                             : String(format: "%.0f · %.0f spm", s.gaitScore, s.cadence))
                            .font(.system(size: 12, weight: .semibold)).foregroundColor(.phTextMuted)
                    }
                }
            }
        }
    }
}
