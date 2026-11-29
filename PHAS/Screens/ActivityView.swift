import SwiftUI
import CoreData

// MARK: - Activity View
struct ActivityView: View {
    @EnvironmentObject var healthKit: HealthKitManager
    @EnvironmentObject var motion: MotionManager
    @AppStorage("activityAlertsEnabled") private var alertsEnabled = true

    var sedentaryFormatted: String {
        let mins = motion.sedentaryMinutesEstimate
        let h = mins / 60; let m = mins % 60
        return h > 0 ? "\(h)h \(m)m" : "\(m)m"
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.phNavy.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {

                        // ── Header ───────────────────────────
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Activity")
                                    .font(.system(size: 26, weight: .bold, design: .rounded))
                                    .foregroundColor(.white)
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(Color.phGreen)
                                        .frame(width: 6, height: 6)
                                    Text("Live · \(motion.currentActivity.rawValue)")
                                        .font(.system(size: 12))
                                        .foregroundColor(.phTextMuted)
                                }
                            }
                            Spacer()
                            RefreshButton {
                                healthKit.fetchAllData()
                                motion.refreshSedentary()
                            }
                            .padding(.top, 4)
                        }
                        .padding(.top, 16)

                        // ── Top Stats ────────────────────────
                        HStack(spacing: 10) {
                            ActivityTile(
                                icon: "figure.walk",
                                value: formatNum(healthKit.stepCount),
                                label: "Steps",
                                accent: .phBlue,
                                highlighted: motion.currentActivity == .walking
                            )
                            ActivityTile(
                                icon: "timer",
                                value: "\(healthKit.activeMinutes)",
                                label: "Active min",
                                accent: .phGreen,
                                highlighted: false
                            )
                            ActivityTile(
                                icon: "road.lanes",
                                value: String(format: "%.2f", motion.liveDistance / 1000),
                                label: "km",
                                accent: .phTeal,
                                highlighted: false
                            )
                        }

                        // ── Live Accelerometer Wave ──────────
                        PHCard {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text("Live Accelerometer · CoreMotion")
                                        .font(.system(size: 11))
                                        .foregroundColor(.phTextMuted)
                                    Spacer()
                                    HStack(spacing: 4) {
                                        Circle()
                                            .fill(Color.phGreen)
                                            .frame(width: 6, height: 6)
                                        Text("LIVE")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundColor(.phGreen)
                                            .tracking(1)
                                    }
                                }

                                AccelerometerWaveView(
                                    buffer: motion.orderedBuffer,
                                    color: .phBlue
                                )
                                .frame(height: 72)

                                // Raw XYZ values
                                HStack {
                                    Text("X: \(motion.accelerometerX, specifier: "%.2f")")
                                    Spacer()
                                    Text("Y: \(motion.accelerometerY, specifier: "%.2f")")
                                    Spacer()
                                    Text("Z: \(motion.accelerometerZ, specifier: "%.2f")")
                                }
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundColor(.phTextDim)
                            }
                        }

                        // ── Calories + Cadence ────────────────
                        HStack(spacing: 10) {
                            PHCard(padding: 14) {
                                VStack(alignment: .leading, spacing: 5) {
                                    Image(systemName: "flame.fill")
                                        .font(.system(size: 16))
                                        .foregroundColor(.phAmber)
                                    Text("Calories")
                                        .font(.system(size: 10))
                                        .foregroundColor(.phTextMuted)
                                    Text("\(Int(healthKit.activeCalories)) kcal")
                                        .font(.system(size: 20, weight: .bold, design: .rounded))
                                        .foregroundColor(.white)
                                    Text("Active burn today")
                                        .font(.system(size: 10))
                                        .foregroundColor(.phTextDim)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }

                            PHCard(padding: 14) {
                                VStack(alignment: .leading, spacing: 5) {
                                    Image(systemName: "figure.walk.motion")
                                        .font(.system(size: 16))
                                        .foregroundColor(.phPurple)
                                    Text("Walking Speed")
                                        .font(.system(size: 10))
                                        .foregroundColor(.phTextMuted)
                                    Text(healthKit.walkingSpeed > 0
                                         ? String(format: "%.1f km/h", healthKit.walkingSpeed * 3.6)
                                         : "—")
                                        .font(.system(size: 20, weight: .bold, design: .rounded))
                                        .foregroundColor(.white)
                                    Text(healthKit.walkingSpeed > 0
                                         ? (healthKit.walkingSpeed * 3.6 > 5 ? "Brisk pace" : "Normal pace")
                                         : "Start walking")
                                        .font(.system(size: 10))
                                        .foregroundColor(.phTextDim)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }

                        // ── Sedentary + Floors ────────────────
                        HStack(spacing: 10) {
                            PHCard(padding: 14) {
                                VStack(alignment: .leading, spacing: 5) {
                                    Image(systemName: "chair.fill")
                                        .font(.system(size: 16))
                                        .foregroundColor(.phAmber)
                                    Text("Sedentary")
                                        .font(.system(size: 10))
                                        .foregroundColor(.phTextMuted)
                                    Text(sedentaryFormatted)
                                        .font(.system(size: 20, weight: .bold, design: .rounded))
                                        .foregroundColor(.white)
                                    Label(
                                        motion.isStationary ? "Currently idle" : "Moving now",
                                        systemImage: motion.isStationary
                                            ? "exclamationmark.circle"
                                            : "checkmark.circle"
                                    )
                                    .font(.system(size: 10))
                                    .foregroundColor(motion.isStationary ? .phAmber : .phGreen)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }

                            PHCard(padding: 14) {
                                VStack(alignment: .leading, spacing: 5) {
                                    Image(systemName: "arrow.up.stairs")
                                        .font(.system(size: 16))
                                        .foregroundColor(.phBlue)
                                    Text("Floors")
                                        .font(.system(size: 10))
                                        .foregroundColor(.phTextMuted)
                                    Text("\(motion.floorsAscended)")
                                        .font(.system(size: 20, weight: .bold, design: .rounded))
                                        .foregroundColor(.white)
                                    Text("\(motion.floorsDescended) descended")
                                        .font(.system(size: 10))
                                        .foregroundColor(.phTextDim)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }

                        // ── Inactivity Tip ────────────────────
                        if motion.isStationary {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 13))
                                    .foregroundColor(.phAmber)
                                    .padding(.top, 1)
                                Text("You've been stationary. A short walk improves circulation and boosts your score.")
                                    .font(.system(size: 12))
                                    .foregroundColor(.phAmber.opacity(0.85))
                                    .lineSpacing(3)
                            }
                            .padding(13)
                            .background(Color.phAmber.opacity(0.08))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14)
                                    .stroke(Color.phAmber.opacity(0.2), lineWidth: 0.5)
                            )
                            .cornerRadius(14)
                        }

                        PHCard {
                            Toggle(isOn: $alertsEnabled) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Activity reminders").font(.system(size: 14, weight: .semibold)).foregroundColor(.white)
                                    Text("Notifications when you reach your step goal and after 60 minutes without moving (08:00–21:00). They work in the background; a phone left on a table counts as \"not moving\".")
                                        .font(.system(size: 10)).foregroundColor(.phTextDim)
                                }
                            }.tint(.phTeal)
                        }
                        Spacer().frame(height: 100)
                    }
                    .padding(.horizontal, 18)
                }
                .refreshable { healthKit.fetchAllData(); motion.refreshSedentary() }
            }
        }
    }

    func formatNum(_ n: Int) -> String {
        let f = NumberFormatter(); f.numberStyle = .decimal
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

}

// MARK: - Activity Stat Tile
struct ActivityTile: View {
    let icon: String
    let value: String
    let label: String
    let accent: Color
    let highlighted: Bool

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundColor(accent)
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundColor(.white)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(label)
                .font(.system(size: 10))
                .foregroundColor(.phTextMuted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(highlighted ? accent.opacity(0.10) : Color.phCardBG)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(
                    highlighted ? accent.opacity(0.4) : Color.phCardBorder,
                    lineWidth: highlighted ? 1 : 0.5
                )
        )
        .cornerRadius(14)
    }
}


