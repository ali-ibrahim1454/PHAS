import SwiftUI
import CoreData

// MARK: - Main Tab View
struct MainTabView: View {
    @ObservedObject private var router = AppRouter.shared
    @EnvironmentObject var healthKit: HealthKitManager
    @EnvironmentObject var motion: MotionManager
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $router.selectedTab) {
                HomeDashboardView().tag(0)
                ActivityView().tag(1)
                GaitBalanceView().tag(2)
                SleepMonitorView().tag(3)
                MoreView().tag(4)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            PHTabBar(selected: $router.selectedTab)
        }
        .ignoresSafeArea(edges: .bottom)
        .onAppear {
            healthKit.fetchAllData()
            motion.startAll()
            GaitBalanceManager.shared.startPassiveMonitoring()
            BackgroundCoordinator.shared.start()
            SleepMonitorManager.shared.start()
            DailyScoreService.shared.start()
            PatternDetectionService.shared.autoRefreshIfNeeded()
        }
        .onChange(of: router.selectedTab) { _, _ in
            healthKit.fetchSteps()
            healthKit.fetchActiveCalories()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                healthKit.fetchAllData()
                motion.refreshSedentary()
                BackgroundCoordinator.shared.runAll(maxSeconds: 30, completion: nil)
                SleepMonitorManager.shared.tick()
                DailyScoreService.shared.refreshFromStore()
            }
        }
    }
}

// MARK: - Coming Soon View
struct ComingSoonView: View {
    let icon: String
    let title: String
    let subtitle: String
    let color: Color

    var body: some View {
        ZStack {
            Color.phNavy.ignoresSafeArea()
            VStack(spacing: 24) {
                ZStack {
                    Circle()
                        .fill(color.opacity(0.12))
                        .frame(width: 110, height: 110)
                    Image(systemName: icon)
                        .font(.system(size: 44))
                        .foregroundStyle(
                            LinearGradient(colors: [color, .phTeal],
                                           startPoint: .topLeading,
                                           endPoint: .bottomTrailing)
                        )
                }

                VStack(spacing: 10) {
                    Text(title)
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .foregroundColor(.white)

                    Text(subtitle)
                        .font(.system(size: 14))
                        .foregroundColor(.phTextMuted)
                        .multilineTextAlignment(.center)
                        .lineSpacing(4)
                        .padding(.horizontal, 40)
                }

                // Progress badge
                HStack(spacing: 8) {
                    Image(systemName: "hammer.fill")
                        .font(.system(size: 12))
                        .foregroundColor(color)
                    Text("In Development — Phase 2")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(color)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(color.opacity(0.1))
                .overlay(Capsule().stroke(color.opacity(0.3), lineWidth: 0.5))
                .clipShape(Capsule())

                // What's planned
                PHCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("PLANNED FEATURES")
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(1.2)
                            .foregroundColor(.phTextDim)

                        ForEach(plannedFeatures, id: \.self) { feature in
                            HStack(spacing: 10) {
                                Image(systemName: "circle.dotted")
                                    .font(.system(size: 12))
                                    .foregroundColor(color.opacity(0.6))
                                Text(feature)
                                    .font(.system(size: 13))
                                    .foregroundColor(.phTextMuted)
                            }
                        }
                    }
                }
                .padding(.horizontal, 28)
            }
            .padding(.bottom, 100)
        }
    }

    var plannedFeatures: [String] {
        switch title {
        case "Analytics":
            return [
                "7-day & 30-day health score charts",
                "Step count bar graphs",
                "Sleep quality trend lines",
                "AI-generated weekly summaries"
            ]
        case "Alerts":
            return [
                "Inactivity reminders after 2h",
                "Sleep quality warnings",
                "Gait irregularity notifications",
                "Step goal milestone alerts"
            ]
        default:
            return [
                "PDF health report export",
                "Notification preference toggles",
                "Daily step & sleep goals",
                "Data privacy controls"
            ]
        }
    }
}

// MARK: - Home Dashboard
struct HomeDashboardView: View {
    @EnvironmentObject var healthKit: HealthKitManager
    @EnvironmentObject var motion: MotionManager
    @Environment(\.managedObjectContext) var ctx
    @State private var showStepsHistory = false

    // AppStorage — when these change SwiftUI re-renders this view automatically
    @AppStorage("userAge")    var userAge    = 22
    @AppStorage("userHeight") var userHeight = 175
    @AppStorage("userWeight") var userWeight = 70

    // Computed directly from AppStorage — updates every render
    var currentStepGoal: Int {
        healthKit.computeGoal(age: userAge, height: userHeight, weight: userWeight)   // same formula as notifications, PDF, patterns
    }

    private let authManager = AuthManager()

    var displayName: String {
        // 1. Try stored full name from signup
        let email = UserDefaults.standard.string(forKey: "loggedInEmail") ?? ""
        let full = authManager.fullName(for: email)
        if !full.isEmpty {
            return full.components(separatedBy: " ").first ?? full
        }
        // 2. Try name saved directly (Apple/Google login)
        if let saved = UserDefaults.standard.string(forKey: "userDisplayName"), !saved.isEmpty {
            return saved.components(separatedBy: " ").first ?? saved
        }
        // 3. Fallback to email prefix
        if !email.isEmpty {
            return email.components(separatedBy: "@").first?.capitalized ?? "there"
        }
        return "there"
    }

    var initials: String {
        let email = UserDefaults.standard.string(forKey: "loggedInEmail") ?? ""
        let full = authManager.fullName(for: email).isEmpty
            ? (UserDefaults.standard.string(forKey: "userDisplayName") ?? email)
            : authManager.fullName(for: email)
        let parts = full.components(separatedBy: " ").filter { !$0.isEmpty }
        if parts.count >= 2 {
            return "\(parts[0].prefix(1))\(parts[1].prefix(1))".uppercased()
        }
        return String(full.prefix(2)).uppercased()
    }

    @FetchRequest(
        sortDescriptors: [NSSortDescriptor(key: "date", ascending: false)],
        predicate: NSPredicate(format: "date >= %@",
            NSDate(timeIntervalSinceNow: -7 * 24 * 3600))
    ) var recentSessions: FetchedResults<HealthSession>

    @State private var ringProgress: CGFloat = 0
    @State private var cardsVisible = false
    @State private var isRefreshing = false

    var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        if h < 12 { return "Good morning," }
        if h < 17 { return "Good afternoon," }
        return "Good evening,"
    }

    var scoreColor: Color {
        healthKit.healthScore >= 75 ? .phGreen
        : healthKit.healthScore >= 50 ? .phAmber
        : .phRed
    }

    var body: some View {
        ZStack {
            Color.phNavy.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {

                    // ── Header ──────────────────────────────
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(greeting)
                                .font(.system(size: 13))
                                .foregroundColor(.phTextMuted)
                            Text("\(displayName) 👋")
                                .font(.system(size: 22, weight: .bold, design: .rounded))
                                .foregroundColor(.white)
                        }
                        Spacer()
                        Button(action: {
                            withAnimation(.spring(response: 0.4)) { isRefreshing = true }
                            healthKit.fetchAllData()
                            healthKit.fetchWeeklyData()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                withAnimation { isRefreshing = false }
                            }
                        }) {
                            Image(systemName: "arrow.clockwise.circle.fill")
                                .font(.system(size: 22))
                                .foregroundColor(isRefreshing ? .phBlue : .phTextDim)
                                .rotationEffect(.degrees(isRefreshing ? 360 : 0))
                                .animation(isRefreshing ? .linear(duration: 1).repeatForever(autoreverses: false) : .default, value: isRefreshing)
                        }
                        ZStack {
                            Circle()
                                .fill(LinearGradient.phPrimaryDiag)
                                .frame(width: 42, height: 42)
                            Text(initials)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.white)
                        }.padding(.leading, 10)
                    }
                    .padding(.horizontal, 22)
                    .padding(.top, 16)

                    // ── Health Score Ring ────────────────────
                    VStack(spacing: 10) {
                        ZStack {
                            Circle()
                                .fill(scoreColor.opacity(0.07))
                                .frame(width: 175, height: 175)
                                .blur(radius: 12)

                            Circle()
                                .stroke(Color.white.opacity(0.07), lineWidth: 14)
                                .frame(width: 155, height: 155)

                            Circle()
                                .trim(from: 0, to: ringProgress)
                                .stroke(
                                    AngularGradient(
                                        gradient: Gradient(colors: [.phBlue, .phTeal, scoreColor]),
                                        center: .center
                                    ),
                                    style: StrokeStyle(lineWidth: 14, lineCap: .round)
                                )
                                .frame(width: 155, height: 155)
                                .rotationEffect(.degrees(-90))
                                .animation(
                                    .spring(response: 1.4, dampingFraction: 0.7).delay(0.3),
                                    value: ringProgress
                                )

                            VStack(spacing: 3) {
                                Text(String(format: "%.0f", healthKit.healthScore))
                                    .font(.system(size: 48, weight: .bold, design: .rounded))
                                    .foregroundColor(.white)
                                    .contentTransition(.numericText())
                                    .animation(.spring(response: 0.5), value: healthKit.healthScore)
                                Text("Health Score")
                                    .font(.system(size: 11))
                                    .foregroundColor(.phTextMuted)
                            }
                        }

                        HStack(spacing: 5) {
                            Image(systemName: "sensor.tag.radiowaves.forward.fill")
                                .font(.system(size: 10))
                            Text("Live · HealthKit + CoreMotion")
                                .font(.system(size: 11))
                        }
                        .foregroundColor(.phGreen)
                    }
                    .padding(.vertical, 22)

                    // ── 4 Stat Cards ─────────────────────────
                    LazyVGrid(
                        columns: [GridItem(.flexible()), GridItem(.flexible())],
                        spacing: 10
                    ) {
                        DashboardCard(
                            icon: "figure.walk",
                            label: "Steps Today",
                            value: formatNum(healthKit.stepCount),
                            sub: "Goal: \(formatNum(currentStepGoal))  ·  \(stepPct)%",
                            accent: .phBlue,
                            progress: min(Double(healthKit.stepCount) / Double(currentStepGoal), 1.0)
                        )
                        DashboardCard(
                            icon: "flame.fill",
                            label: "Active Calories",
                            value: "\(Int(healthKit.activeCalories)) kcal",
                            sub: "\(healthKit.activeMinutes) active minutes",
                            accent: .phAmber,
                            progress: min(healthKit.activeCalories / 500, 1.0)
                        )
                        DashboardCard(
                            icon: "moon.stars.fill",
                            label: "Sleep Quality",
                            value: "\(Int(healthKit.sleepQualityPercent))%",
                            sub: healthKit.displaySleepHours > 0 ? String(format: "%.1fh last night", healthKit.displaySleepHours) : "No sleep data yet",
                            accent: .phPurple,
                            progress: healthKit.sleepQualityPercent / 100
                        )
                        DashboardCard(
                            icon: "bolt.fill",
                            label: "Energy Level",
                            value: healthKit.energyLevel,
                            sub: motion.currentActivity.rawValue,
                            accent: .phTeal,
                            progress: healthKit.healthScore / 100
                        )
                    }
                    .padding(.horizontal, 16)
                    .opacity(cardsVisible ? 1 : 0)
                    .offset(y: cardsVisible ? 0 : 20)
                    .animation(.spring(response: 0.6).delay(0.4), value: cardsVisible)

                    // ── Gait + Sleep environment (SRDS dashboard) ──
                    HStack(spacing: 10) {
                        Button { AppRouter.shared.selectedTab = 2 } label: {
                            DashboardCard(
                                icon: "figure.walk.motion",
                                label: "Gait Quality",
                                value: healthKit.gaitScoreToday.map { "\(Int($0))/100" } ?? "—",
                                sub: healthKit.balanceScoreToday.map { "Balance \(Int($0))%" } ?? "Tap to run a walk analysis",
                                accent: .phTeal,
                                progress: (healthKit.gaitScoreToday ?? 0) / 100)
                        }.buttonStyle(.plain)
                        Button { AppRouter.shared.selectedTab = 3 } label: {
                            DashboardCard(
                                icon: "waveform.badge.mic",
                                label: "Sleep Environment",
                                value: healthKit.sleepEnvScoreToday.map { "\(Int($0))/100" } ?? "—",
                                sub: healthKit.monitorAvgNoise.map { String(format: "%.0f dB avg noise", $0) } ?? "Set a schedule in Sleep",
                                accent: .phPurple,
                                progress: (healthKit.sleepEnvScoreToday ?? 0) / 100)
                        }.buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)



                    // ── Weekly Chart — tap to open the 3-month history ──
                    Button { showStepsHistory = true } label: {
                        PHCard {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Text("Weekly Steps")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundColor(.phTextMuted)
                                    Spacer()
                                    Text("Tap for 3-month view")
                                        .font(.system(size: 10))
                                        .foregroundColor(.phBlue)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundColor(.phBlue)
                                }
                                WeeklyStepsChart(
                                    sessions: Array(recentSessions),
                                    liveSteps: healthKit.weeklySteps
                                )
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .sheet(isPresented: $showStepsHistory) {
                        StepsHistoryView().environmentObject(healthKit)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)

                    // ── Insight Banner ────────────────────────
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "lightbulb.fill")
                            .font(.system(size: 13))
                            .foregroundColor(.phAmber)
                            .padding(.top, 1)
                        Text(dynamicInsight)
                            .font(.system(size: 12))
                            .foregroundColor(Color(hex: "#b4c8ff").opacity(0.8))
                            .lineSpacing(3)
                    }
                    .padding(13)
                    .background(Color.phBlue.opacity(0.08))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(Color.phBlue.opacity(0.2), lineWidth: 0.5)
                    )
                    .cornerRadius(14)
                    .padding(.horizontal, 16)
                    .padding(.top, 10)

                    Spacer().frame(height: 100)
                }
            }
        }
        .onAppear {
            ringProgress = CGFloat(healthKit.healthScore / 100)
            cardsVisible  = true
        }
        .onChange(of: healthKit.healthScore) { _, newScore in
            withAnimation(.spring(response: 1.2)) {
                ringProgress = CGFloat(newScore / 100)
            }
        }
    }

    var stepPct: Int { Int(Double(healthKit.stepCount) / Double(currentStepGoal) * 100) }

    func formatNum(_ n: Int) -> String {
        let f = NumberFormatter(); f.numberStyle = .decimal
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    var dynamicInsight: String {
        if healthKit.stepCount >= currentStepGoal {
            return "🎉 Step goal hit! \(formatNum(healthKit.stepCount)) steps today — excellent activity level."
        }
        if motion.isStationary {
            return "You've been stationary. A 5-minute walk adds ~500 steps and directly boosts your health score."
        }
        if healthKit.sleepHours > 0 && healthKit.sleepHours < 6 {
            return "Sleep was \(String(format: "%.1f", healthKit.sleepHours))h — below the 7h goal. Prioritise rest tonight."
        }
        let remaining = currentStepGoal - healthKit.stepCount
        return "You're at \(stepPct)% of your step goal. \(formatNum(max(0, remaining))) more steps will close the ring."
    }
}

// MARK: - Dashboard Card
struct DashboardCard: View {
    let icon: String
    let label: String
    let value: String
    let sub: String
    let accent: Color
    var progress: Double = 0

    var body: some View {
        PHCard(padding: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .foregroundColor(accent)

                Text(label)
                    .font(.system(size: 10))
                    .foregroundColor(.phTextMuted)

                Text(value)
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)

                Text(sub)
                    .font(.system(size: 10))
                    .foregroundColor(.phTextDim)
                    .lineLimit(2)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.white.opacity(0.08))
                            .frame(height: 3)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(accent)
                            .frame(width: geo.size.width * CGFloat(min(progress, 1.0)), height: 3)
                            .animation(.spring(response: 1.0), value: progress)
                    }
                }
                .frame(height: 3)
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Weekly Steps Chart
struct WeeklyStepsChart: View {
    let sessions: [HealthSession]
    let liveSteps: [Double]

    // Generate correct day labels: last 7 days ending today
    var actualDayLabels: [String] {
        let cal = Calendar.current
        let fmt = DateFormatter()
        fmt.dateFormat = "EEE"  // Mon, Tue, Wed...
        return (0..<7).map { offset in
            let date = cal.date(byAdding: .day, value: -(6 - offset), to: Date())!
            return String(fmt.string(from: date).prefix(3))
        }
    }

    var todayIdx: Int { 6 }

    var chartData: [(day: String, steps: Double)] {
        let labels = actualDayLabels
        if !sessions.isEmpty {
            let reversed = Array(sessions.prefix(7).reversed())
            return labels.enumerated().map { i, label in
                let steps = i < reversed.count ? Double(reversed[i].steps) : 0
                return (label, steps)
            }
        }
        return labels.enumerated().map { i, label in
            (label, liveSteps.indices.contains(i) ? liveSteps[i] : 0)
        }
    }

    var maxVal: Double { max(chartData.map(\.steps).max() ?? 1, 1) }

    var body: some View {
        VStack(spacing: 8) {
            // Bars
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(Array(chartData.enumerated()), id: \.offset) { i, item in
                    VStack(spacing: 4) {
                        // Show step count above bar only if > 0
                        if item.steps > 0 {
                            Text(item.steps >= 1000
                                 ? String(format: "%.1fk", item.steps / 1000)
                                 : "\(Int(item.steps))")
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundColor(i == todayIdx ? .phTeal : .phTextDim)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        } else {
                            Text("—")
                                .font(.system(size: 8))
                                .foregroundColor(.phTextDim.opacity(0.4))
                        }

                        RoundedRectangle(cornerRadius: 5)
                            .fill(
                                i == todayIdx
                                ? AnyShapeStyle(LinearGradient(
                                    colors: [.phTeal, .phBlue],
                                    startPoint: .top, endPoint: .bottom))
                                : AnyShapeStyle(item.steps > 0
                                    ? Color.phBlue.opacity(0.45)
                                    : Color.white.opacity(0.06))
                            )
                            .frame(height: max(6, CGFloat(item.steps / maxVal) * 70))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 95, alignment: .bottom)

            // Day labels
            HStack(spacing: 6) {
                ForEach(Array(chartData.enumerated()), id: \.offset) { i, item in
                    Text(item.day)
                        .font(.system(size: 9, weight: i == todayIdx ? .semibold : .regular))
                        .foregroundColor(i == todayIdx ? .phTeal : .phTextDim)
                        .frame(maxWidth: .infinity)
                }
            }

            // Legend
            HStack(spacing: 16) {
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(LinearGradient(colors: [.phTeal, .phBlue], startPoint: .leading, endPoint: .trailing))
                        .frame(width: 14, height: 6)
                    Text("Today")
                        .font(.system(size: 9))
                        .foregroundColor(.phTextDim)
                }
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.phBlue.opacity(0.45))
                        .frame(width: 14, height: 6)
                    Text("Previous days")
                        .font(.system(size: 9))
                        .foregroundColor(.phTextDim)
                }
                Spacer()
                if chartData.allSatisfy({ $0.steps == 0 }) {
                    Text("No data yet")
                        .font(.system(size: 9))
                        .foregroundColor(.phTextDim)
                }
            }
            .padding(.top, 2)
        }
    }
}
