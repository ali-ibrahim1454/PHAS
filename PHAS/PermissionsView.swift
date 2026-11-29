import SwiftUI
import CoreMotion
import UserNotifications

// MARK: - Permissions View
struct PermissionsView: View {
    @AppStorage("hasGrantedPermissions") var hasGrantedPermissions = false
    @EnvironmentObject var healthKit: HealthKitManager
    @EnvironmentObject var motion: MotionManager
    @State private var cardsOffset: CGFloat = 40
    @State private var iconOpacity: Double = 0
    @State private var motionGranted: Bool? = nil
    @State private var healthGranted: Bool? = nil
    @State private var notifGranted: Bool? = nil
    @State private var isRequesting = false

    let permissions: [(icon: String, label: String, desc: String, color: Color, badge: String)] = [
        ("heart.text.square.fill", "Health & Fitness", "Steps, calories, walking metrics, sleep schedule", .phBlue, "Required"),
        ("figure.walk.motion",     "Motion & Activity", "Accelerometer, gyroscope, gait analysis",       .phTeal, "Required"),
        ("mic.fill",               "Microphone",        "Sleep noise level monitoring only",              .phGreen, "Required"),
        ("bell.badge.fill",        "Notifications",     "Health alerts, inactivity & sleep reminders",   .phAmber, "Optional"),
        ("internaldrive.fill",     "Local Storage",     "All data encrypted on-device, never uploaded",  Color(hex: "#a855f7"), "Auto")
    ]

    var body: some View {
        ZStack {
            Color.phNavyDeep.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: "gearshape.2.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(LinearGradient.phPrimaryDiag)
                    .opacity(iconOpacity)
                    .padding(.top, 52).padding(.bottom, 16)

                Text("Allow Access")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundColor(.white).padding(.bottom, 8)

                Text("PHAS needs a few permissions to begin monitoring your health. All data stays on your device — never shared or uploaded.")
                    .font(.system(size: 13)).foregroundColor(.phTextMuted).lineSpacing(3).padding(.bottom, 28)

                VStack(spacing: 10) {
                    ForEach(Array(permissions.enumerated()), id: \.offset) { i, perm in
                        PermissionCard(
                            icon: perm.icon, label: perm.label, desc: perm.desc,
                            iconColor: perm.color, badge: perm.badge,
                            granted: i == 0 ? healthGranted : i == 1 ? motionGranted : i == 2 ? notifGranted : nil
                        )
                        .offset(y: cardsOffset)
                        .opacity(cardsOffset == 0 ? 1 : 0)
                        .animation(.spring(response: 0.5, dampingFraction: 0.7).delay(Double(i) * 0.07), value: cardsOffset)
                    }
                }

                Spacer()

                HStack(spacing: 8) {
                    Image(systemName: "lock.shield.fill").foregroundColor(.phGreen).font(.system(size: 13))
                    Text("Your data is processed entirely on-device using Apple's CoreMotion and HealthKit frameworks.")
                        .font(.system(size: 11)).foregroundColor(.phTextDim).lineSpacing(2)
                }
                .padding(12)
                .background(Color.phGreen.opacity(0.07))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.phGreen.opacity(0.2), lineWidth: 0.5))
                .cornerRadius(12)
                .padding(.bottom, 16)

                PHPrimaryButton(
                    title: isRequesting ? "Requesting..." : "Allow & Continue",
                    isLoading: isRequesting
                ) {
                    requestAllPermissions()
                }
                .padding(.bottom, 48)
            }
            .padding(.horizontal, 24)
        }
        .onAppear {
            withAnimation(.easeIn(duration: 0.4)) { iconOpacity = 1 }
            withAnimation { cardsOffset = 0 }
        }
    }

    func requestAllPermissions() {
        isRequesting = true
        healthKit.requestAuthorization()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            let mgr = CMMotionManager()
            if mgr.isDeviceMotionAvailable {
                motionGranted = true
                motion.startAll()
            } else {
                motionGranted = false   // no fake data: modules show "sensors unavailable"
            }
        }

        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
                DispatchQueue.main.async { notifGranted = granted }
            }

        // Microphone prompt only — metering runs solely inside the sleep window (SR-12)
        EnvironmentMonitor.shared.requestPermission { _ in }

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            isRequesting = false
            hasGrantedPermissions = true
        }
    }
}

// MARK: - Permission Card
struct PermissionCard: View {
    let icon: String
    let label: String
    let desc: String
    let iconColor: Color
    let badge: String
    var granted: Bool?

    var badgeColor: Color {
        switch badge {
        case "Required": return .phGreen
        case "Optional": return Color.white.opacity(0.4)
        default:         return .phBlue
        }
    }

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12).fill(iconColor.opacity(0.15)).frame(width: 46, height: 46)
                Image(systemName: icon).font(.system(size: 19)).foregroundColor(iconColor)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(label).font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                Text(desc).font(.system(size: 11)).foregroundColor(.phTextMuted)
            }
            Spacer()
            if let granted = granted {
                Image(systemName: granted ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundColor(granted ? .phGreen : .phRed)
            } else {
                Text(badge)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(badgeColor)
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(badgeColor.opacity(0.12))
                    .overlay(Capsule().stroke(badgeColor.opacity(0.3), lineWidth: 0.5))
                    .clipShape(Capsule())
            }
        }
        .padding(14)
        .background(Color.phCardBG)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.phCardBorder, lineWidth: 0.5))
        .cornerRadius(14)
    }
}
