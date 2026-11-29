import SwiftUI

// MARK: - Root View
struct RootView: View {
    @AppStorage("hasCompletedOnboarding") var hasCompletedOnboarding = false
    @AppStorage("isLoggedIn") var isLoggedIn = false
    @AppStorage("hasGrantedPermissions") var hasGrantedPermissions = false
    @State private var showSplash = true

    var body: some View {
        ZStack {
            if showSplash {
                SplashView()
                    .transition(.opacity)
            } else if !hasCompletedOnboarding {
                OnboardingView()
                    .transition(.opacity)
            } else if !isLoggedIn {
                NavigationStack { LoginView() }
                    .transition(.opacity)
            } else if !hasGrantedPermissions {
                PermissionsView()
                    .transition(.opacity)
            } else {
                MainTabView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.5), value: showSplash)
        .animation(.easeInOut(duration: 0.5), value: hasCompletedOnboarding)
        .animation(.easeInOut(duration: 0.5), value: isLoggedIn)
        .animation(.easeInOut(duration: 0.5), value: hasGrantedPermissions)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) {
                showSplash = false
            }
        }
    }
}

// MARK: - Splash View
struct SplashView: View {
    @State private var ringScale: CGFloat = 0.7
    @State private var opacity: Double = 0
    @State private var loadingProgress: CGFloat = 0.1
    @State private var glowOpacity: Double = 0.3

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: "#061428"), Color(hex: "#0a1f3d"), Color(hex: "#040d1e")],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ).ignoresSafeArea()

            RadialGradient(
                colors: [Color.phBlue.opacity(glowOpacity), .clear],
                center: .center, startRadius: 0, endRadius: 160
            )
            .frame(width: 320, height: 320)

            VStack(spacing: 0) {
                Spacer()

                ZStack {
                    Circle()
                        .stroke(Color.phBlue.opacity(0.25), lineWidth: 1.5)
                        .frame(width: 110, height: 110)
                        .scaleEffect(ringScale)
                    PHLogoView(size: 90)
                }
                .opacity(opacity)
                .padding(.bottom, 28)

                VStack(spacing: 8) {
                    Text("PHAS")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundColor(.white).tracking(3)
                    Text("PERSONAL HEALTH ANALYTICS")
                        .font(.system(size: 11, weight: .medium)).tracking(2.5)
                        .foregroundColor(Color.phTeal.opacity(0.8))
                    Text("Your Health Insights, Powered by iPhone")
                        .font(.system(size: 13))
                        .foregroundColor(.phTextMuted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40).padding(.top, 4)
                }
                .opacity(opacity)

                Spacer()

                VStack(spacing: 10) {
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.white.opacity(0.08))
                            .frame(width: 140, height: 3)
                        RoundedRectangle(cornerRadius: 4)
                            .fill(LinearGradient.phPrimary)
                            .frame(width: 140 * loadingProgress, height: 3)
                            .animation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true), value: loadingProgress)
                    }
                    Text("Initializing sensors...")
                        .font(.system(size: 11)).foregroundColor(.phTextDim)
                }
                .opacity(opacity)
                .padding(.bottom, 60)
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.8, dampingFraction: 0.6)) { ringScale = 1.0 }
            withAnimation(.easeIn(duration: 0.6).delay(0.3)) { opacity = 1.0 }
            withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) {
                loadingProgress = 0.75
                glowOpacity = 0.18
            }
        }
    }
}

// MARK: - Onboarding
struct OnboardingView: View {
    @AppStorage("hasCompletedOnboarding") var hasCompletedOnboarding = false
    @State private var page = 0

    private let titles = [
        "Motion Tracking\nvia Phone Sensors",
        "Sleep Environment\nMonitoring",
        "100% Private,\nAll On-Device"
    ]
    private let descs = [
        "Using your iPhone's accelerometer and gyroscope, PHAS continuously monitors movement patterns, activity, and gait — no wearable needed.",
        "PHAS analyses ambient conditions while you sleep — detecting noise, light exposure, and night-time movement to score your sleep quality.",
        "Every piece of your health data stays on your iPhone. No cloud uploads, no third-party sharing. Your data belongs only to you."
    ]

    var body: some View {
        ZStack {
            Color.phNavyDeep.ignoresSafeArea()
            VStack(spacing: 0) {
                // Illustration
                Group {
                    switch page {
                    case 0: MotionIllustration()
                    case 1: SleepIllustration()
                    default: PrivacyIllustration()
                    }
                }
                .frame(height: 240)
                .padding(.top, 20)
                .id(page)
                .transition(.asymmetric(
                    insertion: .move(edge: .trailing).combined(with: .opacity),
                    removal: .move(edge: .leading).combined(with: .opacity)
                ))
                .animation(.spring(response: 0.4), value: page)

                // Step dots
                HStack(spacing: 6) {
                    ForEach(0..<3) { i in
                        Capsule()
                            .fill(i == page ? Color.phBlue : Color.white.opacity(0.2))
                            .frame(width: i == page ? 22 : 6, height: 6)
                            .animation(.spring(response: 0.4), value: page)
                    }
                }
                .padding(.top, 24)

                // Text
                VStack(alignment: .leading, spacing: 12) {
                    Text(titles[page])
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    Text(descs[page])
                        .font(.system(size: 14))
                        .foregroundColor(.phTextMuted)
                        .lineSpacing(4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 28)
                .padding(.top, 24)
                .id("text_\(page)")
                .animation(.easeInOut(duration: 0.3), value: page)

                Spacer()

                VStack(spacing: 14) {
                    PHPrimaryButton(title: page == 2 ? "Get Started" : "Continue") {
                        if page < 2 {
                            withAnimation { page += 1 }
                        } else {
                            hasCompletedOnboarding = true
                        }
                    }
                    if page < 2 {
                        Button("Skip") { hasCompletedOnboarding = true }
                            .font(.system(size: 14))
                            .foregroundColor(.phTextDim)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 48)
            }
        }
    }
}

// MARK: - Illustrations
struct MotionIllustration: View {
    @State private var phase: CGFloat = 0

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24)
                .fill(LinearGradient(
                    colors: [Color(hex: "#0d1f3c"), Color(hex: "#103060")],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ))
                .padding(.horizontal, 24)

            ZStack {
                ForEach([80, 60, 40] as [Int], id: \.self) { s in
                    Circle()
                        .stroke(Color.phBlue.opacity(s == 80 ? 0.15 : s == 60 ? 0.3 : 0.5), lineWidth: 1)
                        .frame(width: CGFloat(s), height: CGFloat(s))
                }
                SineWaveShape(phase: phase, amplitude: 20)
                    .stroke(
                        LinearGradient(colors: [.phBlue, .phTeal], startPoint: .leading, endPoint: .trailing),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                    )
                    .frame(width: 160, height: 50)
                Circle().fill(Color.phTeal).frame(width: 8, height: 8)
            }
        }
        .onAppear {
            withAnimation(.linear(duration: 2).repeatForever(autoreverses: false)) {
                phase = .pi * 2
            }
        }
    }
}

struct SleepIllustration: View {
    @State private var glow: Double = 0.3

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24)
                .fill(LinearGradient(
                    colors: [Color(hex: "#0d1a30"), Color(hex: "#0a1520")],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ))
                .padding(.horizontal, 24)

            ZStack {
                Circle()
                    .fill(Color.phPurple.opacity(glow))
                    .frame(width: 80, height: 80)
                    .offset(x: 60, y: -50)
                    .blur(radius: 20)
                Image(systemName: "moon.stars.fill")
                    .font(.system(size: 44))
                    .foregroundColor(Color.phPurple.opacity(0.8))
                    .offset(x: 60, y: -50)
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(hex: "#3c50a0").opacity(0.5))
                    .frame(width: 140, height: 45)
                    .offset(y: 30)
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(hex: "#3c50a0").opacity(0.7))
                    .frame(width: 50, height: 38)
                    .offset(x: -40, y: 28)
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: true)) {
                glow = 0.15
            }
        }
    }
}

struct PrivacyIllustration: View {
    @State private var scale: CGFloat = 0.9

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24)
                .fill(LinearGradient(
                    colors: [Color(hex: "#0a1a20"), Color(hex: "#0d2030")],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ))
                .padding(.horizontal, 24)

            ZStack {
                Circle()
                    .fill(Color.phGreen.opacity(0.12))
                    .frame(width: 120, height: 120)
                    .blur(radius: 20)
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 72))
                    .foregroundStyle(LinearGradient(
                        colors: [.phGreen, .phTeal],
                        startPoint: .top, endPoint: .bottom
                    ))
                    .scaleEffect(scale)
                ForEach([-1, 1] as [Int], id: \.self) { side in
                    Image(systemName: "iphone")
                        .font(.system(size: 30))
                        .foregroundColor(Color.phGreen.opacity(0.4))
                        .offset(x: CGFloat(side) * 90)
                }
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: true)) {
                scale = 1.05
            }
        }
    }
}
