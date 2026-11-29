import SwiftUI

// Shared AuthManager instance used across all auth views
private let auth = AuthManager()

// MARK: - Login
struct LoginView: View {
    @AppStorage("isLoggedIn") var isLoggedIn = false
    @State private var email = ""; @State private var password = ""
    @State private var isLoading = false; @State private var errorMsg = ""
    @State private var logoScale: CGFloat = 0.7; @State private var opacity: Double = 0

    var body: some View {
        ZStack {
            Color.phNavyDeep.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    VStack(spacing: 14) {
                        PHLogoView(size: 80).scaleEffect(logoScale)
                            .animation(.spring(response: 0.6, dampingFraction: 0.7).delay(0.1), value: logoScale)
                        Text("Welcome Back").font(.system(size: 26, weight: .bold, design: .rounded)).foregroundColor(.white)
                        Text("Sign in to your health dashboard").font(.system(size: 14)).foregroundColor(.phTextMuted)
                    }.padding(.top, 56).padding(.bottom, 40)

                    VStack(spacing: 14) {
                        PHTextField(placeholder: "Email Address", icon: "envelope", text: $email)
                        PHTextField(placeholder: "Password", icon: "lock", text: $password, isSecure: true)
                        HStack {
                            Spacer()
                            NavigationLink(destination: ForgotPasswordView()) {
                                Text("Forgot Password?").font(.system(size: 13, weight: .medium)).foregroundColor(.phBlue)
                            }
                        }
                    }.padding(.horizontal, 28)

                    if !errorMsg.isEmpty {
                        Text(errorMsg).font(.system(size: 12)).foregroundColor(.phRed)
                            .padding(.horizontal, 28).padding(.top, 10).transition(.opacity)
                    }

                    PHPrimaryButton(title: "Sign In", isLoading: isLoading) { signIn() }
                        .padding(.horizontal, 28).padding(.top, 24)

                    HStack(spacing: 4) {
                        Text("Don't have an account?").font(.system(size: 14)).foregroundColor(.phTextMuted)
                        NavigationLink(destination: SignUpView()) {
                            Text("Sign Up").font(.system(size: 14, weight: .semibold)).foregroundColor(.phBlue)
                        }
                    }.padding(.top, 28).padding(.bottom, 40)
                }
            }
        }
        .navigationBarHidden(true)
        .opacity(opacity)
        .onAppear { logoScale = 1.0; withAnimation(.easeIn(duration: 0.5)) { opacity = 1 } }
    }

    func signIn() {
        errorMsg = ""
        let mail = AuthValidator.normalizedEmail(email)
        if let e = AuthValidator.validateEmail(mail, strict: false) { errorMsg = e; return }
        guard !password.isEmpty else { errorMsg = "Enter your password."; return }
        isLoading = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            isLoading = false
            if let err = auth.validateLogin(email: mail, password: password) {
                withAnimation { errorMsg = err }
            } else {
                UserDefaults.standard.set(mail, forKey: "loggedInEmail")
                let n = auth.fullName(for: mail)
                if !n.isEmpty { UserDefaults.standard.set(n, forKey: "userName") }
                isLoggedIn = true
            }
        }
    }
}

// MARK: - Sign Up
struct SignUpView: View {
    @Environment(\.dismiss) var dismiss
    @AppStorage("isLoggedIn") var isLoggedIn = false
    @State private var fullName = ""; @State private var email = ""
    @State private var password = ""; @State private var confirmPassword = ""
    @State private var isLoading = false; @State private var errorMsg = ""
    @State private var agreedToTerms = false   // consent must be given by the user
    @State private var navigateToOTP = false

    var passwordStrength: Int {
        var s = 0
        if password.count >= 8 { s += 1 }
        if password.count >= 12 { s += 1 }
        if password.range(of: "[A-Z]", options: .regularExpression) != nil { s += 1 }
        if password.range(of: "[0-9!@#$%]", options: .regularExpression) != nil { s += 1 }
        return min(s, 4)
    }
    var strengthLabel: String { ["", "Weak", "Fair", "Good", "Strong"][passwordStrength] }
    var strengthColor: Color { [.phRed, .phRed, .phAmber, .phBlue, .phGreen][passwordStrength] }

    var body: some View {
        ZStack {
            Color.phNavyDeep.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    VStack(spacing: 14) {
                        PHLogoView(size: 64).padding(.top, 20)
                        Text("Create Account").font(.system(size: 26, weight: .bold, design: .rounded)).foregroundColor(.white)
                        Text("Start your health journey today").font(.system(size: 14)).foregroundColor(.phTextMuted)
                    }.padding(.bottom, 36)

                    VStack(spacing: 14) {
                        PHTextField(placeholder: "Full Name (letters only)", icon: "person", text: $fullName)
                            .onChange(of: fullName) { _, v in let f = AuthValidator.filterNameInput(v); if f != v { fullName = f } }
                        PHTextField(placeholder: "Email Address", icon: "envelope", text: $email)
                        PHTextField(placeholder: "Password (8+ chars, letters & numbers)", icon: "lock", text: $password, isSecure: true)

                        if !password.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 5) {
                                    ForEach(0..<4) { i in
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(i < passwordStrength ? strengthColor : Color.white.opacity(0.1))
                                            .frame(height: 4)
                                            .animation(.easeInOut(duration: 0.2), value: passwordStrength)
                                    }
                                }
                                HStack {
                                    Text("Strength:").font(.system(size: 11)).foregroundColor(.phTextDim)
                                    Text(strengthLabel).font(.system(size: 11, weight: .semibold)).foregroundColor(strengthColor)
                                }
                            }
                        }

                        PHTextField(placeholder: "Confirm Password", icon: "lock.fill", text: $confirmPassword, isSecure: true)
                    }.padding(.horizontal, 28)

                    HStack(alignment: .top, spacing: 8) {
                        Button(action: { agreedToTerms.toggle() }) {
                            Image(systemName: agreedToTerms ? "checkmark.square.fill" : "square")
                                .font(.system(size: 16)).foregroundColor(agreedToTerms ? .phBlue : .phTextDim)
                        }
                        (Text("I agree to the ").font(.system(size: 12)).foregroundColor(.phTextDim)
                         + Text("Privacy Policy").font(.system(size: 12, weight: .medium)).foregroundColor(.phBlue)
                         + Text(" and ").font(.system(size: 12)).foregroundColor(.phTextDim)
                         + Text("Terms of Use").font(.system(size: 12, weight: .medium)).foregroundColor(.phBlue))
                    }.padding(.horizontal, 28).padding(.top, 14)

                    if !errorMsg.isEmpty {
                        Text(errorMsg).font(.system(size: 12)).foregroundColor(.phRed)
                            .padding(.horizontal, 28).padding(.top, 8).transition(.opacity)
                    }

                    PHPrimaryButton(title: "Create Account", isLoading: isLoading) { signUp() }
                        .padding(.horizontal, 28).padding(.top, 20)

                    NavigationLink(
                        destination: SignUpOTPVerifyView(email: email),
                        isActive: $navigateToOTP
                    ) { EmptyView() }

                    HStack(spacing: 4) {
                        Text("Already have an account?").font(.system(size: 14)).foregroundColor(.phTextMuted)
                        Button("Sign In") { dismiss() }.font(.system(size: 14, weight: .semibold)).foregroundColor(.phBlue)
                    }.padding(.top, 24).padding(.bottom, 40)
                }
            }
        }
        .navigationBarHidden(true)
        .overlay(backButton, alignment: .topLeading)
    }

    var backButton: some View {
        Button(action: { dismiss() }) {
            Image(systemName: "chevron.left").font(.system(size: 16, weight: .semibold)).foregroundColor(.white)
                .frame(width: 40, height: 40).background(Color.white.opacity(0.08)).clipShape(Circle())
        }.padding(.leading, 20).padding(.top, 16)
    }

    func signUp() {
        errorMsg = ""
        if let e = AuthValidator.validateName(fullName) { errorMsg = e; return }
        let mail = AuthValidator.normalizedEmail(email)
        if let e = AuthValidator.validateEmail(mail) { errorMsg = e; return }
        if let e = AuthValidator.validatePassword(password, email: mail) { errorMsg = e; return }
        guard password == confirmPassword else { errorMsg = "Passwords do not match."; return }
        guard agreedToTerms else { errorMsg = "Please agree to the Privacy Policy and Terms."; return }
        guard !auth.accountExists(email: mail) else { errorMsg = "An account with this email already exists."; return }
        isLoading = true
        // 1) the e-mail domain must really exist and accept mail  2) the OTP proves the address is real and yours
        auth.checkMailDomain(mail) { domainOK in
            guard domainOK else {
                isLoading = false
                withAnimation { errorMsg = "This email domain does not exist or cannot receive mail. Please check the spelling." }
                return
            }
            // The account is only created AFTER the OTP is verified
            auth.stageSignup(fullName: AuthValidator.cleanName(fullName), email: mail, password: password)
            let otp = auth.generateOTP()
            auth.storeOTP(otp, for: mail)
            auth.sendOTPEmail(to: mail, otp: otp) { err in
                isLoading = false
                if let err = err {
                    withAnimation { errorMsg = err }
                } else {
                    email = mail
                    navigateToOTP = true
                }
            }
        }
    }
}

// MARK: - Sign Up OTP Verify
struct SignUpOTPVerifyView: View {
    @Environment(\.dismiss) var dismiss
    @AppStorage("isLoggedIn") var isLoggedIn = false
    let email: String

    @State private var otpCode = ""
    @State private var isLoading = false
    @State private var errorMsg = ""
    @State private var glowScale: CGFloat = 0.9

    var body: some View {
        ZStack {
            Color.phNavyDeep.ignoresSafeArea()
            VStack(spacing: 0) {
                ZStack {
                    Circle().fill(Color.phBlue.opacity(0.15)).frame(width: 110, height: 110).scaleEffect(glowScale)
                        .animation(.easeInOut(duration: 2).repeatForever(autoreverses: true), value: glowScale)
                    Circle().fill(Color.phBlue.opacity(0.1)).frame(width: 80, height: 80)
                    Image(systemName: "envelope.badge").font(.system(size: 36, weight: .medium))
                        .foregroundStyle(LinearGradient.phPrimaryDiag)
                }.padding(.top, 80).padding(.bottom, 30)

                Text("Verify Your Email").font(.system(size: 26, weight: .bold, design: .rounded)).foregroundColor(.white).padding(.bottom, 12)
                Text("We sent a 6-digit code to\n\(email)")
                    .font(.system(size: 14)).foregroundColor(.phTextMuted).multilineTextAlignment(.center)
                    .lineSpacing(3).padding(.horizontal, 40).padding(.bottom, 40)

                VStack(spacing: 16) {
                    PHTextField(placeholder: "Enter 6-digit OTP", icon: "key", text: $otpCode)
                        .onChange(of: otpCode) { _, v in let f = String(v.filter { $0.isNumber }.prefix(6)); if f != v { otpCode = f } }
                        .padding(.horizontal, 28)

                    if !errorMsg.isEmpty {
                        Text(errorMsg).font(.system(size: 12)).foregroundColor(.phRed)
                            .padding(.horizontal, 28).transition(.opacity)
                    }

                    PHPrimaryButton(title: "Verify & Continue", isLoading: isLoading) { verifyOTP() }
                        .padding(.horizontal, 28)
                }

                Spacer()
                Button(action: resendOTP) {
                    Text("Didn't receive it? Resend")
                        .font(.system(size: 14)).foregroundColor(.phBlue)
                }.padding(.bottom, 48)
            }
        }
        .navigationBarHidden(true)
        .overlay(backButton, alignment: .topLeading)
        .onAppear { glowScale = 1.0 }
    }

    var backButton: some View {
        Button(action: { dismiss() }) {
            Image(systemName: "chevron.left").font(.system(size: 16, weight: .semibold)).foregroundColor(.white)
                .frame(width: 40, height: 40).background(Color.white.opacity(0.08)).clipShape(Circle())
        }.padding(.leading, 20).padding(.top, 16)
    }

    func verifyOTP() {
        errorMsg = ""
        guard otpCode.count == 6 else { withAnimation { errorMsg = "Please enter the full 6-digit code." }; return }
        isLoading = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            isLoading = false
            if auth.verifyOTP(otpCode, for: email) {
                if let err = auth.completeSignup(email: email) { withAnimation { errorMsg = err }; return }
                let mail = AuthValidator.normalizedEmail(email)
                UserDefaults.standard.set(mail, forKey: "loggedInEmail")
                UserDefaults.standard.set(auth.fullName(for: mail), forKey: "userName")
                isLoggedIn = true
            } else {
                withAnimation { errorMsg = auth.lastOTPError }
            }
        }
    }

    func resendOTP() {
        let wait = auth.resendWait()
        if wait > 0 { withAnimation { errorMsg = "Please wait \(wait) seconds before requesting a new code." }; return }
        otpCode = ""
        let otp = auth.generateOTP()
        auth.storeOTP(otp, for: email)
        auth.sendOTPEmail(to: email, otp: otp) { err in
            withAnimation { errorMsg = err != nil ? "Failed to resend. Check your connection." : "" }
        }
    }
}

// MARK: - Forgot Password
struct ForgotPasswordView: View {
    @Environment(\.dismiss) var dismiss
    @State private var email = ""; @State private var isLoading = false
    @State private var errorMsg = ""
    @State private var navigateToOTP = false
    @State private var glowScale: CGFloat = 0.9

    var body: some View {
        ZStack {
            Color.phNavyDeep.ignoresSafeArea()
            VStack(spacing: 0) {
                ZStack {
                    Circle().fill(Color.phBlue.opacity(0.15)).frame(width: 110, height: 110).scaleEffect(glowScale)
                        .animation(.easeInOut(duration: 2).repeatForever(autoreverses: true), value: glowScale)
                    Circle().fill(Color.phBlue.opacity(0.1)).frame(width: 80, height: 80)
                    Image(systemName: "lock.rotation").font(.system(size: 36, weight: .medium))
                        .foregroundStyle(LinearGradient.phPrimaryDiag)
                }.padding(.top, 80).padding(.bottom, 30)

                Text("Forgot Password?").font(.system(size: 26, weight: .bold, design: .rounded)).foregroundColor(.white).padding(.bottom, 12)
                Text("Enter your email and we'll send you\na 6-digit verification code.")
                    .font(.system(size: 14)).foregroundColor(.phTextMuted).multilineTextAlignment(.center)
                    .lineSpacing(3).padding(.horizontal, 40).padding(.bottom, 40)

                VStack(spacing: 16) {
                    PHTextField(placeholder: "Email Address", icon: "envelope", text: $email).padding(.horizontal, 28)

                    if !errorMsg.isEmpty {
                        Text(errorMsg).font(.system(size: 12)).foregroundColor(.phRed)
                            .padding(.horizontal, 28).transition(.opacity)
                    }

                    PHPrimaryButton(title: "Send OTP Code", isLoading: isLoading) { sendOTP() }
                        .padding(.horizontal, 28)
                }

                NavigationLink(
                    destination: OTPVerifyView(email: email),
                    isActive: $navigateToOTP
                ) { EmptyView() }

                Spacer()
                HStack(spacing: 4) {
                    Text("Remember your password?").font(.system(size: 14)).foregroundColor(.phTextMuted)
                    Button("Sign In") { dismiss() }.font(.system(size: 14, weight: .semibold)).foregroundColor(.phBlue)
                }.padding(.bottom, 48)
            }
        }
        .navigationBarHidden(true)
        .overlay(backButton, alignment: .topLeading)
        .onAppear { glowScale = 1.0 }
    }

    var backButton: some View {
        Button(action: { dismiss() }) {
            Image(systemName: "chevron.left").font(.system(size: 16, weight: .semibold)).foregroundColor(.white)
                .frame(width: 40, height: 40).background(Color.white.opacity(0.08)).clipShape(Circle())
        }.padding(.leading, 20).padding(.top, 16)
    }

    func sendOTP() {
        errorMsg = ""
        if let e = AuthValidator.validateEmail(email, strict: false) {
            withAnimation { errorMsg = e }
            return
        }
        guard auth.accountExists(email: email) else {
            withAnimation { errorMsg = "No account found with this email." }
            return
        }
        isLoading = true
        let otp = auth.generateOTP()
        auth.storeOTP(otp, for: email)
        auth.sendOTPEmail(to: email, otp: otp) { err in
            isLoading = false
            if let err = err {
                withAnimation { errorMsg = err }
            } else {
                navigateToOTP = true
            }
        }
    }
}

// MARK: - OTP Verify (Forgot Password → Reset Password)
struct OTPVerifyView: View {
    @Environment(\.dismiss) var dismiss
    let email: String

    @State private var otpCode = ""
    @State private var isLoading = false
    @State private var errorMsg = ""
    @State private var navigateToReset = false
    @State private var glowScale: CGFloat = 0.9

    var body: some View {
        ZStack {
            Color.phNavyDeep.ignoresSafeArea()
            VStack(spacing: 0) {
                ZStack {
                    Circle().fill(Color.phBlue.opacity(0.15)).frame(width: 110, height: 110).scaleEffect(glowScale)
                        .animation(.easeInOut(duration: 2).repeatForever(autoreverses: true), value: glowScale)
                    Circle().fill(Color.phBlue.opacity(0.1)).frame(width: 80, height: 80)
                    Image(systemName: "envelope.badge").font(.system(size: 36, weight: .medium))
                        .foregroundStyle(LinearGradient.phPrimaryDiag)
                }.padding(.top, 80).padding(.bottom, 30)

                Text("Check Your Email").font(.system(size: 26, weight: .bold, design: .rounded)).foregroundColor(.white).padding(.bottom, 12)
                Text("We sent a 6-digit code to\n\(email)")
                    .font(.system(size: 14)).foregroundColor(.phTextMuted).multilineTextAlignment(.center)
                    .lineSpacing(3).padding(.horizontal, 40).padding(.bottom, 40)

                VStack(spacing: 16) {
                    PHTextField(placeholder: "Enter 6-digit OTP", icon: "key", text: $otpCode)
                        .onChange(of: otpCode) { _, v in let f = String(v.filter { $0.isNumber }.prefix(6)); if f != v { otpCode = f } }
                        .padding(.horizontal, 28)

                    if !errorMsg.isEmpty {
                        Text(errorMsg).font(.system(size: 12)).foregroundColor(.phRed)
                            .padding(.horizontal, 28).transition(.opacity)
                    }

                    PHPrimaryButton(title: "Verify Code", isLoading: isLoading) { verifyOTP() }
                        .padding(.horizontal, 28)
                }

                NavigationLink(
                    destination: ResetPasswordView(email: email),
                    isActive: $navigateToReset
                ) { EmptyView() }

                Spacer()
                Button(action: resendOTP) {
                    Text("Didn't receive it? Resend")
                        .font(.system(size: 14)).foregroundColor(.phBlue)
                }.padding(.bottom, 48)
            }
        }
        .navigationBarHidden(true)
        .overlay(backButton, alignment: .topLeading)
        .onAppear { glowScale = 1.0 }
    }

    var backButton: some View {
        Button(action: { dismiss() }) {
            Image(systemName: "chevron.left").font(.system(size: 16, weight: .semibold)).foregroundColor(.white)
                .frame(width: 40, height: 40).background(Color.white.opacity(0.08)).clipShape(Circle())
        }.padding(.leading, 20).padding(.top, 16)
    }

    func verifyOTP() {
        errorMsg = ""
        guard otpCode.count == 6 else { withAnimation { errorMsg = "Please enter the full 6-digit code." }; return }
        isLoading = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            isLoading = false
            if auth.verifyOTP(otpCode, for: email) {
                navigateToReset = true
            } else {
                withAnimation { errorMsg = auth.lastOTPError }
            }
        }
    }

    func resendOTP() {
        let wait = auth.resendWait()
        if wait > 0 { withAnimation { errorMsg = "Please wait \(wait) seconds before requesting a new code." }; return }
        otpCode = ""
        let otp = auth.generateOTP()
        auth.storeOTP(otp, for: email)
        auth.sendOTPEmail(to: email, otp: otp) { err in
            withAnimation { errorMsg = err != nil ? "Failed to resend. Check your connection." : "" }
        }
    }
}

// MARK: - Reset Password
struct ResetPasswordView: View {
    @Environment(\.dismiss) var dismiss
    let email: String

    @State private var newPassword = ""; @State private var confirmPassword = ""
    @State private var isLoading = false; @State private var isSuccess = false
    @State private var showError = false; @State private var resetError = "Passwords do not match."; @State private var glowScale: CGFloat = 0.9

    var strength: Int {
        var s = 0
        if newPassword.count >= 8 { s += 1 }
        if newPassword.count >= 12 { s += 1 }
        if newPassword.range(of: "[A-Z]", options: .regularExpression) != nil { s += 1 }
        if newPassword.range(of: "[0-9!@#]", options: .regularExpression) != nil { s += 1 }
        return min(s, 4)
    }
    var strengthLabel: String { ["", "Weak", "Fair", "Good", "Strong"][strength] }
    var strengthColor: Color { [.phRed, .phRed, .phAmber, .phBlue, .phGreen][strength] }

    var body: some View {
        ZStack {
            Color.phNavyDeep.ignoresSafeArea()
            if isSuccess {
                ResetSuccessView().transition(.opacity.combined(with: .scale))
            } else {
                VStack(spacing: 0) {
                    ZStack {
                        Circle().fill(Color.phGreen.opacity(0.15)).frame(width: 110, height: 110).scaleEffect(glowScale)
                            .animation(.easeInOut(duration: 2).repeatForever(autoreverses: true), value: glowScale)
                        Circle().fill(Color.phGreen.opacity(0.1)).frame(width: 80, height: 80)
                        Image(systemName: "checkmark.shield.fill").font(.system(size: 38))
                            .foregroundStyle(LinearGradient(colors: [.phGreen, .phTeal], startPoint: .top, endPoint: .bottom))
                    }.padding(.top, 70).padding(.bottom, 28)

                    Text("Set New Password").font(.system(size: 26, weight: .bold, design: .rounded)).foregroundColor(.white).padding(.bottom, 10)
                    Text("Create a strong new password for your account")
                        .font(.system(size: 14)).foregroundColor(.phTextMuted).multilineTextAlignment(.center).padding(.bottom, 36)

                    VStack(spacing: 14) {
                        PHTextField(placeholder: "New Password", icon: "lock", text: $newPassword, isSecure: true)
                        if !newPassword.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 5) {
                                    ForEach(0..<4) { i in
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(i < strength ? strengthColor : Color.white.opacity(0.1))
                                            .frame(height: 4).animation(.easeInOut(duration: 0.2), value: strength)
                                    }
                                }
                                HStack {
                                    Text("Strength:").font(.system(size: 11)).foregroundColor(.phTextDim)
                                    Text(strengthLabel).font(.system(size: 11, weight: .semibold)).foregroundColor(strengthColor)
                                }
                            }
                        }
                        PHTextField(placeholder: "Confirm New Password", icon: "lock.fill", text: $confirmPassword, isSecure: true)
                    }.padding(.horizontal, 28)

                    if showError {
                        Text(resetError).font(.system(size: 12)).foregroundColor(.phRed)
                            .padding(.top, 8).transition(.opacity)
                    }

                    PHPrimaryButton(title: "Reset Password", isLoading: isLoading) { resetPassword() }
                        .padding(.horizontal, 28).padding(.top, 20)

                    Spacer()
                    Button("Back to Sign In") { dismiss() }
                        .font(.system(size: 14, weight: .medium)).foregroundColor(.phBlue).padding(.bottom, 48)
                }
            }
        }
        .navigationBarHidden(true)
        .overlay(alignment: .topLeading) {
            if !isSuccess {
                Button(action: { dismiss() }) {
                    Image(systemName: "chevron.left").font(.system(size: 16, weight: .semibold)).foregroundColor(.white)
                        .frame(width: 40, height: 40).background(Color.white.opacity(0.08)).clipShape(Circle())
                }.padding(.leading, 20).padding(.top, 16)
            }
        }
        .animation(.spring(response: 0.5), value: isSuccess)
        .onAppear { glowScale = 1.0 }
    }

    func resetPassword() {
        showError = false
        if let e = AuthValidator.validatePassword(newPassword, email: email) { withAnimation { resetError = e; showError = true }; return }
        resetError = "Passwords do not match."
        guard newPassword == confirmPassword else { withAnimation { showError = true }; return }
        isLoading = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            isLoading = false
            auth.updatePassword(email: email, newPassword: newPassword)
            withAnimation { isSuccess = true }
        }
    }
}

// MARK: - Reset Success
struct ResetSuccessView: View {
    @AppStorage("isLoggedIn") var isLoggedIn = false
    @State private var ringScale: CGFloat = 0.5; @State private var opacity: Double = 0

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            ZStack {
                ForEach([1.6, 1.3, 1.0] as [Double], id: \.self) { scale in
                    Circle().stroke(Color.phGreen.opacity(0.12 / scale), lineWidth: 1)
                        .frame(width: 110, height: 110).scaleEffect(CGFloat(scale) * ringScale)
                }
                Circle().fill(Color.phGreen.opacity(0.15)).frame(width: 100, height: 100)
                Image(systemName: "checkmark.circle.fill").font(.system(size: 64)).foregroundColor(.phGreen)
            }.opacity(opacity).padding(.bottom, 32)

            Text("Password Reset!").font(.system(size: 28, weight: .bold, design: .rounded)).foregroundColor(.white).padding(.bottom, 14)
            Text("Your password has been updated successfully.\nYou can now sign in with your new password.")
                .font(.system(size: 14)).foregroundColor(.phTextMuted).multilineTextAlignment(.center)
                .lineSpacing(3).padding(.horizontal, 40)

            Spacer()
            VStack(spacing: 20) {
                PHPrimaryButton(title: "Back to Sign In") { isLoggedIn = false }.padding(.horizontal, 28)
                VStack(spacing: 6) {
                    PHLogoView(size: 36)
                    Text("PHAS").font(.system(size: 11, weight: .semibold)).tracking(2).foregroundColor(.phTextDim)
                }
            }.padding(.bottom, 48)
        }
        .opacity(opacity)
        .onAppear {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.6)) { ringScale = 1.0; opacity = 1.0 }
        }
    }
}
