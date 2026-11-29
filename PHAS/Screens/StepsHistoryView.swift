import SwiftUI
import Charts

// MARK: - Steps history (opens when the Home "Weekly Steps" card is tapped)
struct StepsHistoryView: View {
    @EnvironmentObject var healthKit: HealthKitManager
    @Environment(\.dismiss) private var dismiss

    enum SpanOption: Int, CaseIterable, Identifiable {
        case week = 7, month = 30, threeMonths = 90
        var id: Int { rawValue }
        var title: String { self == .week ? "7 days" : self == .month ? "30 days" : "3 months" }
    }
    struct Day: Identifiable { let date: Date; let steps: Double; var id: Date { date } }

    @State private var range: SpanOption = .threeMonths
    @State private var days: [Day] = []
    @State private var loading = true
    @State private var selected: Date?

    private var goal: Double { Double(healthKit.stepGoal) }
    private var shown: [Day] { Array(days.suffix(range.rawValue)) }
    private var withData: [Day] { shown.filter { $0.steps > 0 } }
    private var average: Double { withData.isEmpty ? 0 : withData.map { $0.steps }.reduce(0, +) / Double(withData.count) }
    private var best: Day? { shown.max { $0.steps < $1.steps } }
    private var goalDays: Int { shown.filter { $0.steps >= goal }.count }
    private var selectedDay: Day? {
        guard let s = selected else { return nil }
        return shown.min { abs($0.date.timeIntervalSince(s)) < abs($1.date.timeIntervalSince(s)) }
    }

    var body: some View {
        ZStack {
            Color.phNavy.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Steps History").font(.system(size: 24, weight: .bold, design: .rounded)).foregroundColor(.white)
                            Text("Real data from Apple Health · touch the chart to see a day").font(.system(size: 11)).foregroundColor(.phTextMuted)
                        }
                        Spacer()
                        RefreshButton { load() }
                        Button { dismiss() } label: {
                            Image(systemName: "xmark.circle.fill").font(.system(size: 24)).foregroundColor(.phTextDim)
                        }
                    }.padding(.top, 20)

                    Picker("Range", selection: $range) {
                        ForEach(SpanOption.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: range) { _, _ in selected = nil }

                    PHCard {
                        if loading {
                            ProgressView().tint(.white).frame(maxWidth: .infinity, minHeight: 220)
                        } else if withData.isEmpty {
                            Text("No step data found for this period. Make sure Health access is allowed and carry your iPhone.")
                                .font(.system(size: 12)).foregroundColor(.phTextDim).frame(maxWidth: .infinity, minHeight: 120)
                        } else {
                            chart
                        }
                    }

                    if let d = selectedDay {
                        InsightBanner(icon: "hand.tap.fill",
                                      text: "\(d.date.formatted(date: .complete, time: .omitted)): \(Int(d.steps)) steps" + (d.steps >= goal ? " — goal reached ✓" : " (goal \(Int(goal)))"),
                                      color: .phBlue)
                    }

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        MetricTile(icon: "chart.bar.fill", label: "Average per day", value: "\(Int(average)) steps", color: .phBlue)
                        MetricTile(icon: "sum", label: "Total", value: "\(Int(withData.map { $0.steps }.reduce(0, +)))", color: .phTeal)
                        MetricTile(icon: "flag.checkered", label: "Goal reached", value: "\(goalDays) of \(shown.count) days", color: .phGreen)
                        MetricTile(icon: "trophy.fill", label: "Best day", value: best.map { "\(Int($0.steps))" } ?? "—", color: .phAmber)
                    }
                    Spacer().frame(height: 30)
                }
                .padding(.horizontal, 18)
            }
        }
        .onAppear { load() }
        .presentationDragIndicator(.visible)
    }

    private var chart: some View {
        Chart {
            ForEach(shown) { d in
                BarMark(x: .value("Day", d.date, unit: .day), y: .value("Steps", d.steps))
                    .foregroundStyle(d.steps >= goal ? Color.phGreen : Color.phBlue.opacity(0.7))
                    .cornerRadius(2)
            }
            RuleMark(y: .value("Goal", goal))
                .foregroundStyle(Color.phAmber.opacity(0.8))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .annotation(position: .top, alignment: .leading) {
                    Text("Goal \(Int(goal))").font(.system(size: 9)).foregroundColor(.phAmber)
                }
            if average > 0 {
                RuleMark(y: .value("Average", average))
                    .foregroundStyle(Color.phTeal.opacity(0.8))
                    .lineStyle(StrokeStyle(lineWidth: 1))
            }
            if let d = selectedDay {
                RuleMark(x: .value("Selected", d.date, unit: .day)).foregroundStyle(Color.white.opacity(0.5))
            }
        }
        .chartXSelection(value: $selected)
        .chartXAxis {
            AxisMarks(values: .stride(by: range == .week ? .day : .weekOfYear, count: range == .threeMonths ? 2 : 1)) { _ in
                AxisGridLine(); AxisValueLabel(format: axisFormat)
            }
        }
        .frame(height: 240)
    }

    private var axisFormat: Date.FormatStyle {
        range == .week ? Date.FormatStyle.dateTime.weekday(.abbreviated) : Date.FormatStyle.dateTime.day().month(.abbreviated)
    }

    private func load() {
        loading = true
        healthKit.fetchDailyHistory(days: 90) { hk in
            DispatchQueue.main.async {
                let cal = Calendar.current
                let today = cal.startOfDay(for: Date())
                days = (0..<90).map { off in
                    let d = cal.date(byAdding: .day, value: -(89 - off), to: today)!
                    var steps = hk[d]?.steps ?? 0
                    if d == today { steps = max(steps, Double(healthKit.stepCount)) }   // live count for today
                    return Day(date: d, steps: steps)
                }
                loading = false
            }
        }
    }
}
