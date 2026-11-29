import SwiftUI

// MARK: - "More" tab: Patterns, Tips, Profile, Report
struct MoreView: View {
    var body: some View {
        NavigationStack {
            ZStack {
                Color.phNavy.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 12) {
                        ScreenHeader(title: "More", subtitle: "Insights, tips, profile and reports", live: false)
                        NavigationLink { HealthPatternsView() } label: {
                            SubScreenNavCard(icon: "chart.line.uptrend.xyaxis", title: "Health Patterns", sub: "Recurring behaviours in the last 14 days", accent: .phBlue)
                        }
                        NavigationLink { HealthTipsView() } label: {
                            SubScreenNavCard(icon: "lightbulb.fill", title: "Health Tips", sub: "Evidence-based guidance", accent: .phAmber)
                        }
                        NavigationLink { ProfileView() } label: {
                            SubScreenNavCard(icon: "person.crop.circle.fill", title: "Profile & Vitals", sub: "Your details and live HealthKit vitals", accent: .phTeal)
                        }
                        NavigationLink { PDFReportView() } label: {
                            SubScreenNavCard(icon: "doc.richtext.fill", title: "Health Report", sub: "Export a PDF: 1 day, 7 days or 3 months", accent: .phPurple)
                        }
                        Spacer().frame(height: 100)
                    }
                    .padding(.horizontal, 18)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
    }
}
