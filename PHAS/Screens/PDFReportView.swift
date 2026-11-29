import SwiftUI
import Combine
import PDFKit
import CoreData

// MARK: - Report period
enum ReportRange: String, CaseIterable, Identifiable {
    case today, week, threeMonths
    var id: String { rawValue }
    var title: String { self == .today ? "1 Day" : self == .week ? "7 Days" : "3 Months" }
    var kind: String { self == .today ? "Daily report" : self == .week ? "7-day average report" : "3-month average report" }
    var days: Int { self == .today ? 1 : self == .week ? 7 : 90 }
}

enum RowStatus { case none, normal, abnormal }

struct ReportRow {
    let label: String
    let value: String
    var status: RowStatus = .none      // .normal = blue tick, .abnormal = red cross
}

struct ReportSection: Identifiable {
    let id = UUID()
    let title: String
    let icon: String
    let color: Color
    let rows: [ReportRow]
}

struct ReportReview {
    var summary: String = ""
    var advice: [String] = []
}

struct ReportProfile {
    let name: String; let age: Int; let height: Int; let weight: Int
    let bmi: Double; let bmiCategory: String; let stepGoal: Int
}

// MARK: - Builds the report from REAL data for the chosen period
final class ReportBuilder: ObservableObject {
    @Published var sections: [ReportSection] = []
    @Published var review = ReportReview()
    @Published var periodText = ""
    @Published var loading = false

    func load(range: ReportRange, hk: HealthKitManager, motion: MotionManager, profile: ReportProfile) {
        loading = true
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let start = cal.date(byAdding: .day, value: -(range.days - 1), to: today)!
        let df = DateFormatter(); df.dateFormat = "d MMM yyyy"
        periodText = range == .today ? df.string(from: today) : "\(df.string(from: start)) – \(df.string(from: today))"

        if range == .today {
            finish(range, start, [:], hk, motion, profile)
        } else {
            hk.fetchDailyHistory(days: range.days) { [weak self] days in
                DispatchQueue.main.async { self?.finish(range, start, days, hk, motion, profile) }
            }
        }
    }

    private func avg(_ x: [Double]) -> Double? { x.isEmpty ? nil : x.reduce(0, +) / Double(x.count) }
    private func f(_ v: Double?, _ format: String) -> String { v.map { String(format: format, $0) } ?? "—" }
    private func risk(_ g: Double?, _ b: Double?) -> String {
        guard let w = [g, b].compactMap({ $0 }).min() else { return "Not assessed" }
        return w >= 75 ? "Low" : w >= 55 ? "Moderate" : "High"
    }

    private func finish(_ range: ReportRange, _ start: Date, _ hkDays: [Date: HealthKitManager.HKDay],
                        _ hk: HealthKitManager, _ motion: MotionManager, _ p: ReportProfile) {
        let ctx = PersistenceController.shared.container.viewContext
        let gReq: NSFetchRequest<GaitSession> = GaitSession.fetchRequest()
        gReq.predicate = NSPredicate(format: "date >= %@", start as NSDate)
        let gait = (try? ctx.fetch(gReq)) ?? []
        let sReq: NSFetchRequest<SleepEnvironmentRecord> = SleepEnvironmentRecord.fetchRequest()
        sReq.predicate = NSPredicate(format: "date >= %@ AND wasTestSession == NO", start as NSDate)
        let nights = (try? ctx.fetch(sReq)) ?? []
        let hReq: NSFetchRequest<HealthSession> = HealthSession.fetchRequest()
        hReq.predicate = NSPredicate(format: "date >= %@", start as NSDate)
        let stored = (try? ctx.fetch(hReq)) ?? []

        // ---- status marking (blue tick = normal, red cross = needs attention) + review advice ----
        var advice: [String] = []
        var normalCount = 0
        func mk(_ label: String, _ value: String, ok: Bool?, advice a: String? = nil) -> ReportRow {
            guard let ok = ok else { return ReportRow(label: label, value: value) }
            if ok { normalCount += 1 } else if let a = a, !advice.contains(a) { advice.append(a) }
            return ReportRow(label: label, value: value, status: ok ? .normal : .abnormal)
        }
        // For today's report the day is not over yet: only mark a goal as "not met" after 8 pm
        let dayOpen = range == .today && Calendar.current.component(.hour, from: Date()) < 20
        func goalMet(_ achieved: Bool) -> Bool? { achieved ? true : (dayOpen ? nil : false) }
        let goal = Double(p.stepGoal)
        var out: [ReportSection] = []

        // Patient
        let bmiAdvice: String? = p.bmi < 18.5
            ? "Your BMI is below the healthy range. A balanced diet with enough calories and light strength activity can help; consider talking to a doctor or dietitian."
            : p.bmi >= 30
            ? "Your BMI is in the obese range. Regular walking (your step goal is already raised for this), a balanced diet and enough sleep help; please get a personal plan from a doctor or dietitian."
            : "Your BMI is in the overweight range. Regular walking (your step goal is already raised for this), a balanced diet and enough sleep help."
        out.append(ReportSection(title: "PATIENT INFORMATION", icon: "person.fill", color: .phBlue, rows: [
            ReportRow(label: "Name", value: p.name), ReportRow(label: "Age", value: "\(p.age) years"),
            ReportRow(label: "Height", value: "\(p.height) cm"), ReportRow(label: "Weight", value: "\(p.weight) kg"),
            mk("BMI", String(format: "%.1f (%@)", p.bmi, p.bmiCategory), ok: p.bmi >= 18.5 && p.bmi < 25, advice: bmiAdvice),
            ReportRow(label: "Daily Step Goal", value: "\(p.stepGoal) steps")]))

        // Health score
        let scoreAdvice = "Your overall health score is below 60. Improve daily steps, active minutes and sleep first."
        if range == .today {
            out.append(ReportSection(title: "OVERALL HEALTH SCORE", icon: "waveform.path.ecg", color: .phBlue, rows: [
                mk("Health Score", "\(Int(hk.healthScore))/100 · \(hk.scoreCategory)", ok: hk.healthScore >= 60, advice: scoreAdvice),
                ReportRow(label: "Energy Level", value: hk.energyLevel)]))
        } else {
            let scores = stored.map { $0.healthScore }.filter { $0 > 0 }
            let a = avg(scores)
            out.append(ReportSection(title: "OVERALL HEALTH SCORE", icon: "waveform.path.ecg", color: .phBlue, rows: [
                mk("Average Health Score", a.map { "\(Int($0))/100 over \(scores.count) day(s)" } ?? "—", ok: a.map { $0 >= 60 }, advice: scoreAdvice)]))
        }

        // Activity
        let stepsAdvice = "Your steps are below your daily goal of \(p.stepGoal). Add short 10-minute walks after meals or take the stairs."
        let activeAdvice = "Aim for at least 30 active minutes every day (brisk walking counts)."
        if range == .today {
            out.append(ReportSection(title: "ACTIVITY", icon: "figure.walk", color: .phTeal, rows: [
                mk("Steps", "\(hk.stepCount)", ok: goalMet(Double(hk.stepCount) >= goal), advice: stepsAdvice),
                ReportRow(label: "Active Calories", value: "\(Int(hk.activeCalories)) kcal"),
                mk("Active Minutes", "\(hk.activeMinutes) min", ok: goalMet(hk.activeMinutes >= 30), advice: activeAdvice),
                ReportRow(label: "Distance", value: String(format: "%.2f km", motion.liveDistance / 1000)),
                ReportRow(label: "Floors Climbed", value: "\(motion.floorsAscended)")]))
        } else {
            let tracked = hkDays.filter { $0.value.steps > 0 }
            let steps = tracked.values.map { $0.steps }
            let avgSteps = avg(steps)
            let avgActive = avg(tracked.values.map { $0.activeMinutes })
            let reached = steps.filter { $0 >= goal }.count
            var rows: [ReportRow] = [
                ReportRow(label: "Days with step data", value: "\(tracked.count) of \(range.days)"),
                mk("Average steps per day", f(avgSteps, "%.0f"), ok: avgSteps.map { $0 >= goal },
                   advice: "On average your steps are below your daily goal of \(p.stepGoal). Try to fix a daily walking time."),
                ReportRow(label: "Total steps", value: String(format: "%.0f", steps.reduce(0, +))),
                ReportRow(label: "Best day", value: f(steps.max(), "%.0f")),
                mk("Days goal reached", "\(reached) of \(tracked.count)", ok: tracked.isEmpty ? nil : reached * 2 >= tracked.count,
                   advice: "You reached your step goal on fewer than half of the days."),
                mk("Average active minutes per day", f(avgActive, "%.0f min"), ok: avgActive.map { $0 >= 30 }, advice: activeAdvice),
                ReportRow(label: "Average active calories per day", value: f(avg(tracked.values.map { $0.calories }), "%.0f kcal"))]
            if range == .threeMonths {
                let df = DateFormatter(); df.dateFormat = "d MMM"
                for m in 0..<3 {
                    let s = Calendar.current.date(byAdding: .day, value: m * 30, to: start)!
                    let e = Calendar.current.date(byAdding: .day, value: m * 30 + 29, to: start)!
                    let v = hkDays.filter { $0.key >= s && $0.key <= e && $0.value.steps > 0 }.values.map { $0.steps }
                    rows.append(ReportRow(label: "Month \(m + 1) (\(df.string(from: s)) – \(df.string(from: e)))", value: f(avg(v), "%.0f steps/day")))
                }
            }
            out.append(ReportSection(title: "ACTIVITY (AVERAGES)", icon: "figure.walk", color: .phTeal, rows: rows))
        }

        // Sleep
        let lowSleep = "You slept less than 7 hours. Adults need 7–9 hours: keep a fixed bedtime and avoid screens before sleep."
        let highSleep = "You slept more than 9 hours. If you still feel tired during the day, consider talking to a doctor."
        let qualAdvice = "Your sleep quality is low. Reduce noise, keep the room dark and cool, and keep a regular schedule."
        let envAdvice = "Your sleep environment score is low. Close windows, move noise sources away from the bed, or use steady low white noise."
        let noiseAdvice = "Your bedroom was noisy (above 50 dB). Reduce noise around your bed."
        func hoursOK(_ h: Double) -> Bool? { h <= 0 ? nil : (7...9).contains(h) }
        func hoursAdvice(_ h: Double) -> String { h < 7 ? lowSleep : highSleep }
        if range == .today {
            let h = hk.displaySleepHours
            out.append(ReportSection(title: "SLEEP", icon: "moon.stars.fill", color: .phPurple, rows: [
                mk("Sleep Duration", String(format: "%.1f h", h), ok: hoursOK(h), advice: hoursAdvice(h)),
                mk("Sleep Quality", "\(Int(hk.sleepQualityPercent))%", ok: hk.sleepQualityPercent > 0 ? hk.sleepQualityPercent >= 70 : nil, advice: qualAdvice),
                mk("Sleep Environment Score", hk.sleepEnvScoreToday.map { "\(Int($0))/100" } ?? "—", ok: hk.sleepEnvScoreToday.map { $0 >= 60 }, advice: envAdvice),
                mk("Average Night Noise", hk.monitorAvgNoise.map { String(format: "%.0f dB (est.)", $0) } ?? "—", ok: hk.monitorAvgNoise.map { $0 <= 50 }, advice: noiseAdvice)]))
        } else if nights.isEmpty {
            out.append(ReportSection(title: "SLEEP ENVIRONMENT", icon: "moon.stars.fill", color: .phPurple,
                                     rows: [ReportRow(label: "Nights recorded", value: "0 — use the Sleep tab to monitor nights")]))
        } else {
            let hours = nights.map { $0.sleepDurationHours }.filter { $0 > 0 }
            let q = nights.map { $0.sleepQualityScore }.filter { $0 >= 0 }
            let withNoise = nights.filter { $0.sampleCount > 0 && $0.sleepEnvScore >= 0 }
            let quiet = withNoise.filter { $0.noiseCategory == "Quiet" }.count
            let mod = withNoise.filter { $0.noiseCategory == "Moderate" }.count
            let noisy = withNoise.filter { $0.noiseCategory == "Noisy" }.count
            let envA = avg(withNoise.map { $0.sleepEnvScore }), noiseA = avg(withNoise.map { $0.avgNoiseLevel })
            let hoursA = avg(hours), qualA = avg(q), distA = avg(withNoise.map { Double($0.disturbanceCount) })
            out.append(ReportSection(title: "SLEEP ENVIRONMENT (AVERAGES)", icon: "moon.stars.fill", color: .phPurple, rows: [
                ReportRow(label: "Nights recorded", value: "\(nights.count)"),
                mk("Average environment score", f(envA, "%.0f /100"), ok: envA.map { $0 >= 60 }, advice: envAdvice),
                mk("Average noise (estimate)", f(noiseA, "%.0f dB"), ok: noiseA.map { $0 <= 50 }, advice: noiseAdvice),
                mk("Average sleep time", f(hoursA, "%.1f h"), ok: hoursA.flatMap { hoursOK($0) }, advice: hoursA.map { hoursAdvice($0) }),
                mk("Average sleep quality", f(qualA, "%.0f /100"), ok: qualA.map { $0 >= 70 }, advice: qualAdvice),
                mk("Average disturbances per night", f(distA, "%.1f"), ok: distA.map { $0 <= 3 },
                   advice: "You were disturbed often during sleep (more than 3 times per night). Check noise and comfort in your room."),
                ReportRow(label: "Quiet / Moderate / Noisy nights", value: "\(quiet) / \(mod) / \(noisy)")]))
        }

        // Gait & balance
        let walks = gait.filter { $0.sessionType != "balance" && $0.gaitScore >= 0 }
        let tests = gait.filter { $0.sessionType == "balance" }
        let balSrc = tests.isEmpty ? walks.filter { $0.balanceIndex >= 0 } : tests
        let gaitAvg = avg(walks.map { $0.gaitScore })
        let balAvg = avg(balSrc.map { (1 - $0.balanceIndex) * 100 })
        let cadA = avg(walks.map { $0.cadence }), symA = avg(walks.map { $0.stepSymmetry })
        let regA = avg(walks.map { $0.strideRegularity * 100 })
        let flagged = gait.filter { $0.anomalyDetected }.count
        let riskText = risk(gaitAvg, balAvg)
        var gRows: [ReportRow] = [
            ReportRow(label: "Walking sessions / balance tests", value: "\(walks.count) / \(tests.count)"),
            mk("Gait quality score", f(gaitAvg, "%.0f /100"), ok: gaitAvg.map { $0 >= 70 },
               advice: "Your gait score is low. For accurate results hold the phone at chest level; if low scores continue, consult a healthcare professional."),
            mk("Balance stability", f(balAvg, "%.0f /100"), ok: balAvg.map { $0 >= 70 },
               advice: "Your balance stability is low. Practise simple standing-balance exercises and consult a professional if you feel unsteady."),
            mk("Cadence", f(cadA, "%.0f steps/min"), ok: cadA.map { (80...120).contains($0) },
               advice: "Your walking cadence is outside the usual 80–120 steps/min. Try a steady, comfortable pace."),
            mk("Step symmetry", f(symA, "%.0f %%"), ok: symA.map { $0 >= 85 },
               advice: "Your left/right step symmetry is low. If you notice a limp or pain, see a healthcare professional."),
            mk("Stride regularity", f(regA, "%.0f %%"), ok: regA.map { $0 >= 65 },
               advice: "Your stride is irregular. Walk on flat ground at a steady pace and repeat the test."),
            mk("Irregularities flagged", "\(flagged)", ok: gait.isEmpty ? nil : flagged == 0,
               advice: "PHAS flagged gait irregularities. Please consult a healthcare professional if this repeats."),
            mk("Fall-risk indicator", riskText, ok: riskText == "Not assessed" ? nil : riskText == "Low",
               advice: "Your fall-risk indicator is not Low. Take care on stairs and wet floors and consider a professional check.")]
        if range == .today {
            gRows.append(mk("Walking speed (Apple Health)", hk.walkingSpeed > 0 ? String(format: "%.2f m/s", hk.walkingSpeed) : "—",
                            ok: hk.walkingSpeed > 0 ? hk.walkingSpeed >= 1.0 : nil,
                            advice: "Your walking speed is slow (below 1.0 m/s). Regular brisk walks can improve it."))
        }
        out.append(ReportSection(title: range == .today ? "GAIT & BALANCE" : "GAIT & BALANCE (AVERAGES)",
                                 icon: "figure.walk.motion", color: .phGreen, rows: gRows))

        // Daily gait & balance detail: every session today, or one line per day for the last 7 days
        if range == .today {
            let timeF = DateFormatter(); timeF.dateFormat = "HH:mm"
            var rows: [ReportRow] = []
            for g in gait.sorted(by: { $0.date < $1.date }).prefix(25) {
                let t = timeF.string(from: g.date)
                if g.sessionType == "balance" {
                    let st = (1 - g.balanceIndex) * 100
                    rows.append(mk("\(t) · Balance test", String(format: "Stability %.0f%%", st), ok: st >= 70))
                } else {
                    let kind = g.sessionType == "auto" ? "Walk (automatic)" : "Walk"
                    rows.append(mk("\(t) · \(kind)", String(format: "Gait %.0f · %.0f steps/min", g.gaitScore, g.cadence), ok: g.gaitScore >= 70))
                }
            }
            if rows.isEmpty { rows = [ReportRow(label: "Sessions today", value: "none recorded yet")] }
            out.append(ReportSection(title: "TODAY'S GAIT & BALANCE SESSIONS", icon: "list.bullet.rectangle", color: .phGreen, rows: rows))
        } else if range == .week {
            let cal = Calendar.current, dayF = DateFormatter()
            dayF.dateFormat = "EEE d MMM"
            var rows: [ReportRow] = []
            for off in (0..<7).reversed() {
                let day = cal.date(byAdding: .day, value: -off, to: cal.startOfDay(for: Date()))!
                let next = cal.date(byAdding: .day, value: 1, to: day)!
                let ds = gait.filter { $0.date >= day && $0.date < next }
                if ds.isEmpty { rows.append(ReportRow(label: dayF.string(from: day), value: "no sessions")); continue }
                let w = ds.filter { $0.sessionType != "balance" && $0.gaitScore >= 0 }
                let tt = ds.filter { $0.sessionType == "balance" }
                let src = tt.isEmpty ? w.filter { $0.balanceIndex >= 0 } : tt
                let g = avg(w.map { $0.gaitScore }), b = avg(src.map { (1 - $0.balanceIndex) * 100 })
                let value = "Gait \(f(g, "%.0f")) · Balance \(f(b, "%.0f")) · \(ds.count) session(s)"
                rows.append(mk(dayF.string(from: day), value, ok: (g ?? 100) >= 70 && (b ?? 100) >= 70))
            }
            out.append(ReportSection(title: "DAILY GAIT & BALANCE (LAST 7 DAYS)", icon: "calendar", color: .phGreen, rows: rows))
        }

        // Review
        var rev = ReportReview()
        if normalCount == 0 && advice.isEmpty {
            rev.summary = "There is not enough measured data in this period for a review yet. Keep using PHAS for a few days."
        } else if advice.isEmpty {
            rev.summary = "All \(normalCount) measured values are in the normal range. Keep up your routine."
        } else {
            rev.summary = "\(normalCount) measured value(s) are in the normal range and \(advice.count) need attention."
            rev.advice = advice
        }
        review = rev
        sections = out
        loading = false
    }
}

// MARK: - PDF Report Screen
struct PDFReportView: View {
    @EnvironmentObject var healthKit: HealthKitManager
    @EnvironmentObject var motion: MotionManager
    @StateObject private var builder = ReportBuilder()
    @State private var range: ReportRange = .today
    @State private var isGenerating = false
    @State private var pdfURL: URL? = nil
    @State private var showShareSheet = false
    @State private var glowScale: CGFloat = 0.9

    private let authManager = AuthManager()
    var userName: String {
        let email = UserDefaults.standard.string(forKey: "loggedInEmail") ?? ""
        return authManager.fullName(for: email).isEmpty
            ? (UserDefaults.standard.string(forKey: "userDisplayName") ?? "User")
            : authManager.fullName(for: email)
    }

    var userAge:    Int { UserDefaults.standard.integer(forKey: "userAge") > 0 ? UserDefaults.standard.integer(forKey: "userAge") : 22 }
    var userHeight: Int { UserDefaults.standard.integer(forKey: "userHeight") > 0 ? UserDefaults.standard.integer(forKey: "userHeight") : 175 }
    var userWeight: Int { UserDefaults.standard.integer(forKey: "userWeight") > 0 ? UserDefaults.standard.integer(forKey: "userWeight") : 70 }

    var bmiValue: Double {
        let h = Double(ProfileLimits.clamp(userHeight, ProfileLimits.height)) / 100.0
        return Double(ProfileLimits.clamp(userWeight, ProfileLimits.weight)) / (h * h)
    }

    // Always compute fresh from current profile values
    var currentStepGoal: Int {
        healthKit.computeGoal(age: userAge, height: userHeight, weight: userWeight)
    }

    var bmiCategory: String {
        switch bmiValue {
        case ..<18.5: return "Underweight"
        case 18.5..<25: return "Normal"
        case 25..<30: return "Overweight"
        default: return "Obese"
        }
    }

    var profile: ReportProfile {
        ReportProfile(name: userName, age: userAge, height: userHeight, weight: userWeight,
                      bmi: bmiValue, bmiCategory: bmiCategory, stepGoal: currentStepGoal)
    }

    func reload() {
        pdfURL = nil
        builder.load(range: range, hk: healthKit, motion: motion, profile: profile)
    }

    var body: some View {
        ZStack {
            Color.phNavy.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 20) {
                    HStack {
                        Spacer()
                        RefreshButton { healthKit.fetchAllData(); reload() }
                    }.padding(.horizontal, 20).padding(.top, 8)

                    ZStack {
                        Circle().fill(Color.phBlue.opacity(0.15)).frame(width: 90, height: 90).scaleEffect(glowScale)
                            .animation(.easeInOut(duration: 2).repeatForever(autoreverses: true), value: glowScale)
                        Circle().fill(Color.phBlue.opacity(0.1)).frame(width: 68, height: 68)
                        Image(systemName: "doc.richtext.fill")
                            .font(.system(size: 30)).foregroundStyle(LinearGradient.phPrimaryDiag)
                    }

                    VStack(spacing: 6) {
                        Text("Health Report").font(.system(size: 24, weight: .bold, design: .rounded)).foregroundColor(.white)
                        Text("Choose the period for your PDF").font(.system(size: 13)).foregroundColor(.phTextMuted)
                    }

                    Picker("Period", selection: $range) {
                        ForEach(ReportRange.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 20)

                    Text(range == .today ? "Today's live values" : "Averages over \(range == .week ? "the last 7 days" : "the last 3 months"): \(builder.periodText)")
                        .font(.system(size: 12)).foregroundColor(.phTextMuted)

                    if builder.loading {
                        ProgressView().tint(.white).frame(height: 120)
                    } else {
                        HStack(spacing: 16) {
                            Label("Normal", systemImage: "checkmark.circle.fill").foregroundColor(.phBlue)
                            Label("Needs attention", systemImage: "xmark.circle.fill").foregroundColor(.phRed)
                        }
                        .font(.system(size: 11, weight: .medium))
                        ForEach(builder.sections) { sec in
                            PHCard {
                                VStack(alignment: .leading, spacing: 12) {
                                    Text(sec.title).font(.system(size: 10, weight: .semibold)).tracking(1.2).foregroundColor(.phTextDim)
                                    ForEach(Array(sec.rows.enumerated()), id: \.offset) { _, r in
                                        ReportRowItem(icon: sec.icon, color: sec.color, label: r.label, value: r.value, status: r.status)
                                    }
                                }
                            }.padding(.horizontal, 20)
                        }
                        PHCard {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("REVIEW").font(.system(size: 10, weight: .semibold)).tracking(1.2).foregroundColor(.phTextDim)
                                Text(builder.review.summary).font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                                ForEach(Array(builder.review.advice.enumerated()), id: \.offset) { _, a in
                                    HStack(alignment: .top, spacing: 8) {
                                        Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundColor(.phRed).padding(.top, 2)
                                        Text(a).font(.system(size: 12)).foregroundColor(.phTextMuted).fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                                Text("This review is generated automatically from your measured data and is not a medical diagnosis.")
                                    .font(.system(size: 10)).foregroundColor(.phTextDim)
                            }
                        }.padding(.horizontal, 20)
                    }

                    PHPrimaryButton(title: isGenerating ? "Generating…" : "Generate PDF — \(range.title)", isLoading: isGenerating) {
                        generatePDF()
                    }
                    .padding(.horizontal, 20)
                    .disabled(builder.loading || builder.sections.isEmpty)

                    if pdfURL != nil {
                        Button(action: { showShareSheet = true }) {
                            HStack(spacing: 10) {
                                Image(systemName: "square.and.arrow.up")
                                Text("Share Report")
                            }
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.phBlue)
                            .frame(maxWidth: .infinity).frame(height: 50)
                            .background(Color.phBlue.opacity(0.1))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.phBlue.opacity(0.3), lineWidth: 1))
                            .cornerRadius(14)
                        }.padding(.horizontal, 20).transition(.opacity.combined(with: .scale))
                    }
                    Spacer().frame(height: 100)
                }
            }
            .refreshable { healthKit.fetchAllData(); reload() }
        }
        .onAppear { glowScale = 1.0; reload() }
        .onChange(of: range) { _, _ in reload() }
        .sheet(isPresented: $showShareSheet) {
            if let url = pdfURL { ShareSheet(url: url) }
        }
    }

    func generatePDF() {
        let secs = builder.sections, rev = builder.review, period = builder.periodText, kind = range.kind, name = userName
        isGenerating = true
        DispatchQueue.global(qos: .userInitiated).async {
            let url = PDFRenderer.render(sections: secs, review: rev, period: period, kind: kind, name: name)
            DispatchQueue.main.async {
                pdfURL = url
                isGenerating = false
                showShareSheet = true
            }
        }
    }
}

// MARK: - PDF drawing
enum PDFRenderer {
    static let pageW: CGFloat = 595, pageH: CGFloat = 842, margin: CGFloat = 50
    private static let bg = UIColor(red: 0.06, green: 0.08, blue: 0.14, alpha: 1)

    /// Blue circle with a tick = normal, red circle with a cross = needs attention.
    static func drawMark(_ ctx: CGContext, _ status: RowStatus, x: CGFloat, y: CGFloat) {
        guard status != .none else { return }
        let blue = UIColor(red: 0.20, green: 0.52, blue: 1.0, alpha: 1), red = UIColor(red: 0.95, green: 0.25, blue: 0.25, alpha: 1)
        ctx.setFillColor((status == .normal ? blue : red).cgColor)
        ctx.fillEllipse(in: CGRect(x: x - 6, y: y - 6, width: 12, height: 12))
        ctx.setStrokeColor(UIColor.white.cgColor); ctx.setLineWidth(1.6); ctx.setLineCap(.round); ctx.setLineJoin(.round)
        if status == .normal {
            ctx.move(to: CGPoint(x: x - 3, y: y)); ctx.addLine(to: CGPoint(x: x - 0.8, y: y + 2.4)); ctx.addLine(to: CGPoint(x: x + 3.2, y: y - 2.6))
        } else {
            ctx.move(to: CGPoint(x: x - 2.6, y: y - 2.6)); ctx.addLine(to: CGPoint(x: x + 2.6, y: y + 2.6))
            ctx.move(to: CGPoint(x: x + 2.6, y: y - 2.6)); ctx.addLine(to: CGPoint(x: x - 2.6, y: y + 2.6))
        }
        ctx.strokePath()
    }

    static func render(sections: [ReportSection], review: ReportReview, period: String, kind: String, name: String) -> URL {
        let data = NSMutableData()
        UIGraphicsBeginPDFContextToData(data, CGRect(x: 0, y: 0, width: pageW, height: pageH), nil)
        UIGraphicsBeginPDFPage()
        var ctx = UIGraphicsGetCurrentContext()!
        ctx.setFillColor(bg.cgColor); ctx.fill(CGRect(x: 0, y: 0, width: pageW, height: pageH))
        ctx.setFillColor(UIColor(red: 0.1, green: 0.4, blue: 0.9, alpha: 0.9).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: pageW, height: 90))

        "PHAS Health Report".draw(at: CGPoint(x: margin, y: 20), withAttributes: [
            .font: UIFont.systemFont(ofSize: 22, weight: .bold), .foregroundColor: UIColor.white])
        let sub: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 11), .foregroundColor: UIColor.white.withAlphaComponent(0.85)]
        "\(kind) · \(period)".draw(at: CGPoint(x: margin, y: 48), withAttributes: sub)
        let f = DateFormatter(); f.dateStyle = .long; f.timeStyle = .short
        "Prepared for \(name) · Generated \(f.string(from: Date()))".draw(at: CGPoint(x: margin, y: 64), withAttributes: sub)

        var y: CGFloat = 112
        let width = pageW - margin * 2

        func footer() {
            "Generated by PHAS (Physical Health Analytics System). For personal reference only — not a medical diagnosis."
                .draw(at: CGPoint(x: margin, y: pageH - 36), withAttributes: [.font: UIFont.systemFont(ofSize: 8), .foregroundColor: UIColor.lightGray])
        }
        func ensure(_ needed: CGFloat) {
            guard y + needed > pageH - 60 else { return }
            footer()
            UIGraphicsBeginPDFPage()
            ctx = UIGraphicsGetCurrentContext()!
            ctx.setFillColor(bg.cgColor); ctx.fill(CGRect(x: 0, y: 0, width: pageW, height: pageH))
            y = 50
        }

        for sec in sections {
            ensure(80)
            ctx.setFillColor(UIColor(red: 0.1, green: 0.4, blue: 0.9, alpha: 0.25).cgColor)
            ctx.fill(CGRect(x: margin, y: y, width: width, height: 22))
            sec.title.draw(at: CGPoint(x: margin + 8, y: y + 6), withAttributes: [
                .font: UIFont.systemFont(ofSize: 9, weight: .semibold),
                .foregroundColor: UIColor(red: 0.4, green: 0.7, blue: 1.0, alpha: 1)])
            y += 28
            for (i, r) in sec.rows.enumerated() {
                ensure(26)
                if i % 2 == 0 { ctx.setFillColor(UIColor.white.withAlphaComponent(0.03).cgColor); ctx.fill(CGRect(x: margin, y: y, width: width, height: 24)) }
                drawMark(ctx, r.status, x: margin + 14, y: y + 12)
                r.label.draw(at: CGPoint(x: margin + 26, y: y + 6), withAttributes: [
                    .font: UIFont.systemFont(ofSize: 11), .foregroundColor: UIColor(white: 0.7, alpha: 1)])
                let va: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: UIColor.white]
                let w = (r.value as NSString).size(withAttributes: va).width
                r.value.draw(at: CGPoint(x: margin + width - w - 8, y: y + 6), withAttributes: va)
                ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.06).cgColor); ctx.setLineWidth(0.5)
                ctx.move(to: CGPoint(x: margin, y: y + 24)); ctx.addLine(to: CGPoint(x: margin + width, y: y + 24)); ctx.strokePath()
                y += 24
            }
            y += 14
        }

        // ---- Review ----
        ensure(110)
        ctx.setFillColor(UIColor(red: 0.1, green: 0.4, blue: 0.9, alpha: 0.25).cgColor)
        ctx.fill(CGRect(x: margin, y: y, width: width, height: 22))
        "REVIEW".draw(at: CGPoint(x: margin + 8, y: y + 6), withAttributes: [
            .font: UIFont.systemFont(ofSize: 9, weight: .semibold),
            .foregroundColor: UIColor(red: 0.4, green: 0.7, blue: 1.0, alpha: 1)])
        y += 30
        func paragraph(_ text: String, size: CGFloat, weight: UIFont.Weight, color: UIColor, indent: CGFloat) {
            let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color]
            let w = width - indent - 8
            let h = ceil((text as NSString).boundingRect(with: CGSize(width: w, height: .greatestFiniteMagnitude),
                                                         options: .usesLineFragmentOrigin, attributes: attrs, context: nil).height)
            ensure(h + 10)
            (text as NSString).draw(in: CGRect(x: margin + indent, y: y, width: w, height: h), withAttributes: attrs)
            y += h + 8
        }
        paragraph(review.summary, size: 11, weight: .semibold, color: .white, indent: 8)
        for a in review.advice {
            ensure(30)
            drawMark(ctx, .abnormal, x: margin + 14, y: y + 7)
            paragraph(a, size: 10.5, weight: .regular, color: UIColor(white: 0.8, alpha: 1), indent: 26)
        }
        paragraph("This review is generated automatically from measured data and is not a medical diagnosis.",
                  size: 8.5, weight: .regular, color: UIColor.lightGray, indent: 8)
        footer()
        UIGraphicsEndPDFContext()

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("PHAS_Report_\(Int(Date().timeIntervalSince1970)).pdf")
        data.write(to: url, atomically: true)
        return url
    }
}

// MARK: - Report Row Item (preview)
struct ReportRowItem: View {
    let icon: String; let color: Color; let label: String; let value: String
    var status: RowStatus = .none
    var body: some View {
        HStack(spacing: 10) {
            Group {
                switch status {
                case .normal:   Image(systemName: "checkmark.circle.fill").foregroundColor(.phBlue)
                case .abnormal: Image(systemName: "xmark.circle.fill").foregroundColor(.phRed)
                case .none:     Image(systemName: icon).foregroundColor(color)
                }
            }
            .font(.system(size: 14)).frame(width: 20)
            Text(label).font(.system(size: 13)).foregroundColor(.phTextMuted)
            Spacer()
            Text(value).font(.system(size: 13, weight: .semibold))
                .foregroundColor(status == .abnormal ? .phRed : .white).multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - Share Sheet
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
