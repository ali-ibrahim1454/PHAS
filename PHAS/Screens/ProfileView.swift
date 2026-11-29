import SwiftUI
import HealthKit

// MARK: - Profile & Health Summary Module
// Shows user profile, real HealthKit data summary, and health vitals

struct ProfileView: View {
    @EnvironmentObject var healthKit: HealthKitManager
    @AppStorage("userName")   var userName   = ""
    @AppStorage("userAge")    var userAge    = 22
    @AppStorage("userHeight") var userHeight = 175   // cm
    @AppStorage("userWeight") var userWeight = 70    // kg
    @AppStorage("isLoggedIn") var isLoggedIn = false
    @AppStorage("hasCompletedOnboarding") var hasCompletedOnboarding = false

    @State private var editingName   = false
    @State private var nameError: String? = nil
    private var shownName: String {
        userName.isEmpty ? AuthManager().fullName(for: UserDefaults.standard.string(forKey: "loggedInEmail") ?? "") : userName
    }
    @State private var tempName      = ""
    @State private var showSignOut   = false

    var bmi: Double {
        let h = Double(ProfileLimits.clamp(userHeight, ProfileLimits.height)) / 100
        return Double(ProfileLimits.clamp(userWeight, ProfileLimits.weight)) / (h * h)
    }

    var bmiCategory: (String, Color) {
        switch bmi {
        case ..<18.5: return ("Underweight", .phAmber)
        case 18.5..<25: return ("Normal",    .phGreen)
        case 25..<30: return ("Overweight",  .phAmber)
        default:      return ("Obese",       .phRed)
        }
    }

    var body: some View {
        ZStack {
            Color.phNavy.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {

                    // ── Profile Card ──────────────────────────
                    VStack(spacing: 16) {
                        // Avatar
                        ZStack {
                            Circle()
                                .fill(LinearGradient.phPrimaryDiag)
                                .frame(width: 90, height: 90)
                            Text(String(shownName.prefix(2)).uppercased())
                                .font(.system(size: 32, weight: .bold))
                                .foregroundColor(.white)
                        }
                        .padding(.top, 28)

                        // Name
                        if editingName {
                            HStack(spacing: 10) {
                                TextField("Your name", text: $tempName)
                                    .font(.system(size: 20, weight: .semibold))
                                    .foregroundColor(.white)
                                    .tint(.phBlue)
                                    .multilineTextAlignment(.center)
                                    .onChange(of: tempName) { _, v in let f = AuthValidator.filterNameInput(v); if f != v { tempName = f } }
                                Button {
                                    if let e = AuthValidator.validateName(tempName) { nameError = e }
                                    else { userName = AuthValidator.cleanName(tempName); nameError = nil; editingName = false }
                                } label: {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 22))
                                        .foregroundColor(.phGreen)
                                }
                            }
                            .padding(.horizontal, 40)
                            if let e = nameError { Text(e).font(.system(size: 11)).foregroundColor(.phRed) }
                        } else {
                            HStack(spacing: 8) {
                                Text(shownName)
                                    .font(.system(size: 22, weight: .bold, design: .rounded))
                                    .foregroundColor(.white)
                                Button {
                                    tempName = shownName
                                    editingName = true
                                } label: {
                                    Image(systemName: "pencil.circle")
                                        .font(.system(size: 18))
                                        .foregroundColor(.phTextDim)
                                }
                            }
                        }

                        Text("Personal Health Analytics User")
                            .font(.system(size: 13))
                            .foregroundColor(.phTextMuted)

                        // HealthKit status badge
                        HStack(spacing: 6) {
                            Circle()
                                .fill(healthKit.isAuthorized ? Color.phGreen : Color.phAmber)
                                .frame(width: 7, height: 7)
                            Text(healthKit.isAuthorized
                                 ? "HealthKit Connected"
                                 : "HealthKit Not Authorized")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(healthKit.isAuthorized ? .phGreen : .phAmber)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background((healthKit.isAuthorized ? Color.phGreen : Color.phAmber).opacity(0.1))
                        .overlay(Capsule().stroke((healthKit.isAuthorized ? Color.phGreen : Color.phAmber).opacity(0.3), lineWidth: 0.5))
                        .clipShape(Capsule())
                        .padding(.bottom, 12)
                    }
                    .frame(maxWidth: .infinity)
                    .background(Color.phCardBG)
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.phCardBorder, lineWidth: 0.5))
                    .cornerRadius(20)
                    .padding(.horizontal, 20)
                    .padding(.top, 16)

                    // ── Body Metrics ──────────────────────────
                    SectionLabel(text: "Body Metrics").padding(.horizontal, 20).padding(.top, 20)

                    PHCard {
                        VStack(spacing: 14) {
                            // BMI display
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("BMI")
                                        .font(.system(size: 11))
                                        .foregroundColor(.phTextMuted)
                                    HStack(alignment: .lastTextBaseline, spacing: 6) {
                                        Text(String(format: "%.1f", bmi))
                                            .font(.system(size: 32, weight: .bold, design: .rounded))
                                            .foregroundColor(.white)
                                        Text(bmiCategory.0)
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundColor(bmiCategory.1)
                                    }
                                }
                                Spacer()
                                VStack(spacing: 4) {
                                    BMIGauge(bmi: bmi)
                                        .frame(width: 80, height: 40)
                                }
                            }

                            Divider().background(Color.phCardBorder)

                            // Editable metrics (hold the + / - to change quickly; values stay inside realistic limits)
                            ProfileMetricRow(icon: "ruler", label: "Height", value: "\(userHeight) cm", color: .phBlue) {
                                HStack(spacing: 8) {
                                    Text("\(userHeight) cm").font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                                        .frame(width: 62, alignment: .trailing)
                                    Stepper("", value: $userHeight, in: ProfileLimits.height).labelsHidden()
                                }
                            }
                            .onChange(of: userHeight) { _, v in healthKit.profileHeight = v }

                            Divider().background(Color.phCardBorder)

                            ProfileMetricRow(icon: "scalemass", label: "Weight", value: "\(userWeight) kg", color: .phTeal) {
                                HStack(spacing: 8) {
                                    Text("\(userWeight) kg").font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                                        .frame(width: 62, alignment: .trailing)
                                    Stepper("", value: $userWeight, in: ProfileLimits.weight).labelsHidden()
                                }
                            }
                            .onChange(of: userWeight) { _, v in healthKit.profileWeight = v }

                            Divider().background(Color.phCardBorder)

                            ProfileMetricRow(icon: "calendar", label: "Age", value: "\(userAge) years", color: .phAmber) {
                                HStack(spacing: 8) {
                                    Text("\(userAge) yrs").font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                                        .frame(width: 62, alignment: .trailing)
                                    Stepper("", value: $userAge, in: ProfileLimits.age).labelsHidden()
                                }
                            }
                            .onChange(of: userAge) { _, v in healthKit.profileAge = v }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 6)

                    // ── Live Health Vitals (from HealthKit) ───
                    SectionLabel(text: "Live Vitals from HealthKit")
                        .padding(.horizontal, 20)
                        .padding(.top, 20)

                    PHCard {
                        VStack(spacing: 12) {
                            VitalRow(icon: "figure.walk",      label: "Steps Today",
                                     value: healthKit.stepCount > 0 ? "\(healthKit.stepCount)" : "—",
                                     color: .phBlue)
                            Divider().background(Color.phCardBorder)
                            VitalRow(icon: "flame.fill",        label: "Active Calories",
                                     value: healthKit.activeCalories > 0 ? "\(Int(healthKit.activeCalories)) kcal" : "—",
                                     color: .phAmber)
                            Divider().background(Color.phCardBorder)
                            VitalRow(icon: "figure.run",        label: "Active Minutes",
                                     value: healthKit.activeMinutes > 0 ? "\(healthKit.activeMinutes) min" : "—",
                                     color: .phTeal)
                            Divider().background(Color.phCardBorder)
                            VitalRow(icon: "moon.stars.fill",   label: "Last Night Sleep",
                                     value: healthKit.displaySleepHours > 0 ? String(format: "%.1fh", healthKit.displaySleepHours) : "—",
                                     color: .phPurple)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 6)

                    // ── App Info ──────────────────────────────
                    SectionLabel(text: "App Info").padding(.horizontal, 20).padding(.top, 20)

                    PHCard {
                        VStack(spacing: 0) {
                            InfoRow(label: "Version",    value: "1.0  (50% — Phase 1)")
                            Divider().background(Color.phCardBorder).padding(.vertical, 8)
                            InfoRow(label: "Data",       value: "Stored locally on-device")
                            Divider().background(Color.phCardBorder).padding(.vertical, 8)
                            InfoRow(label: "Frameworks", value: "HealthKit · CoreMotion · CoreData")
                            Divider().background(Color.phCardBorder).padding(.vertical, 8)
                            InfoRow(label: "FYP Phase",  value: "Phase 1 of 2")
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 6)

                    // ── Sign Out ──────────────────────────────
                    Button { showSignOut = true } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                            Text("Sign Out")
                                .font(.system(size: 15, weight: .semibold))
                        }
                        .foregroundColor(.phRed)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(Color.phRed.opacity(0.08))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.phRed.opacity(0.3), lineWidth: 0.5))
                        .cornerRadius(14)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 16)

                    Spacer().frame(height: 100)
                }
            }
                .refreshable { healthKit.fetchAllData() }
        }
        .alert("Sign Out?", isPresented: $showSignOut) {
            Button("Sign Out", role: .destructive) {
                isLoggedIn = false
                hasCompletedOnboarding = false
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your health data stays on this device.")
        }
    }
}

// MARK: - Supporting Views

struct ProfileMetricRow<Control: View>: View {
    let icon: String
    let label: String
    let value: String
    let color: Color
    let control: Control

    init(icon: String, label: String, value: String, color: Color, @ViewBuilder control: () -> Control) {
        self.icon = icon; self.label = label
        self.value = value; self.color = color
        self.control = control()
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16))
                .foregroundColor(color)
                .frame(width: 22)
            Text(label)
                .font(.system(size: 14))
                .foregroundColor(.white)
            Spacer()
            control
        }
    }
}

struct VitalRow: View {
    let icon: String; let label: String; let value: String; let color: Color
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 16)).foregroundColor(color).frame(width: 22)
            Text(label).font(.system(size: 13)).foregroundColor(.phTextMuted)
            Spacer()
            Text(value).font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
        }
    }
}

struct InfoRow: View {
    let label: String; let value: String
    var body: some View {
        HStack {
            Text(label).font(.system(size: 13)).foregroundColor(.phTextMuted)
            Spacer()
            Text(value).font(.system(size: 12, weight: .medium)).foregroundColor(.phTextDim)
        }
    }
}

struct BMIGauge: View {
    let bmi: Double
    var progress: CGFloat {
        CGFloat(min(max((bmi - 15) / 25, 0), 1))
    }
    var color: Color {
        bmi < 18.5 ? .phAmber : bmi < 25 ? .phGreen : bmi < 30 ? .phAmber : .phRed
    }
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(LinearGradient(
                        colors: [.phAmber, .phGreen, .phAmber, .phRed],
                        startPoint: .leading, endPoint: .trailing
                    ))
                    .opacity(0.25)
                    .frame(height: 8)
                    .frame(maxWidth: .infinity)

                Circle()
                    .fill(color)
                    .frame(width: 14, height: 14)
                    .offset(x: max(0, min(geo.size.width - 14, (geo.size.width - 14) * progress)))
                    .offset(y: -3)
            }
            .frame(height: 8)
            .padding(.top, 16)
        }
    }
}
