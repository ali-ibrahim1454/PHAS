import SwiftUI
import Charts

// MARK: - Screen 7 — Health Patterns
struct HealthPatternsView: View {
    @ObservedObject private var service = PatternDetectionService.shared

    var body: some View {
        ZStack {
            Color.phNavy.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    ScreenHeader(title: "Health Patterns", subtitle: rangeText, live: false,
                                 onRefresh: { service.refresh() })

                    if service.isAnalyzing && service.days.isEmpty {
                        ProgressView().tint(.white).padding(.top, 40)
                    } else if service.insufficient {
                        InsightBanner(icon: "hourglass",
                                      text: "Insufficient data for pattern analysis: \(service.daysWithData) of the 7 days needed have data. Keep using PHAS and carry your iPhone — patterns appear automatically.",
                                      color: .phAmber)
                    } else if service.patterns.isEmpty {
                        InsightBanner(icon: "checkmark.seal.fill",
                                      text: "No unusual patterns found in the last 14 days (\(service.daysWithData) days analysed). Your routine looks consistent.",
                                      color: .phGreen)
                    }

                    ForEach(service.patterns) { p in patternCard(p) }

                    if !service.days.isEmpty { activityChart }

                    if let u = service.lastUpdated {
                        Text("Last analysed \(u.formatted(date: .abbreviated, time: .shortened)) · refreshed at least weekly")
                            .font(.system(size: 10)).foregroundColor(.phTextDim)
                    }
                    Spacer().frame(height: 100)
                }
                .padding(.horizontal, 18)
            }
        }
        .onAppear { service.refresh() }
        .refreshable { service.refresh() }
    }

    private var rangeText: String {
        guard let s = service.rangeStart, let e = service.rangeEnd else { return "Rolling 14-day analysis" }
        return "\(s.formatted(date: .abbreviated, time: .omitted)) – \(e.formatted(date: .abbreviated, time: .omitted))"
    }

    private func patternCard(_ p: PatternResult) -> some View {
        let color: Color = p.trend == .improving ? .phGreen : p.trend == .declining ? .phAmber : .phBlue
        return PHCard {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10).fill(color.opacity(0.15)).frame(width: 40, height: 40)
                    Image(systemName: p.trend.icon).font(.system(size: 16, weight: .bold)).foregroundColor(color)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(p.label).font(.system(size: 14, weight: .semibold)).foregroundColor(.white)
                    Text(p.detail).font(.system(size: 11)).foregroundColor(.phTextMuted)
                    Text("\(p.trend.rawValue) · based on \(p.evidence) data point(s)").font(.system(size: 10)).foregroundColor(color)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var activityChart: some View {
        PHCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(text: "Daily activity score · analysed days")
                Chart(service.days) { d in
                    BarMark(x: .value("Day", d.date, unit: .day), y: .value("Activity", d.activityScore))
                        .foregroundStyle(d.hasData ? scoreColor(d.activityScore) : Color.white.opacity(0.1)).cornerRadius(3)
                }
                .chartYScale(domain: 0...100)
                .chartXAxis { AxisMarks(values: .stride(by: .day, count: 2)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow)) } }
                .frame(height: 130)
            }
        }
    }
}
