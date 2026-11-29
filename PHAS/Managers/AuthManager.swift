import Foundation
import SwiftUI
import Combine
import CryptoKit
import Security

// MARK: - AuthManager
class AuthManager: ObservableObject {

    // ── EmailJS credentials (free tier) ──────────────────────────────────
    // 1. Sign up at https://www.emailjs.com (free — 200 emails/month)
    // 2. Create an Email Service (Gmail / Outlook / etc.) → copy Service ID
    // 3. Create an Email Template with variables: {{otp_code}}, {{to_email}}
    //    Subject: "Your PHAS verification code"
    //    Body:    "Your PHAS OTP is: {{otp_code}}  (expires in 10 minutes)"
    // 4. Copy your Public Key from Account → API Keys
    // 5. Paste the three values below:
    static let emailJSServiceID  = "YOUR_SERVICE_ID"   // e.g. "service_abc123"
    static let emailJSTemplateID = "YOUR_TEMPLATE_ID"  // e.g. "template_xyz789"
    static let emailJSPublicKey  = "YOUR_PUBLIC_KEY"   // e.g. "AbCdEfGhIjKlMnOp"
    // ─────────────────────────────────────────────────────────────────────

    // UserDefaults keys
    private static let accountsKey = "phas_accounts"    // [email: passwordHash]
    private static let namesKey    = "phas_names"        // [email: fullName]

    // In-memory OTP state
    private var pendingOTP: String?
    private var otpExpiry: Date?
    private var otpTargetEmail: String?

    // MARK: Account storage helpers

    private func loadAccounts() -> [String: String] {
        (UserDefaults.standard.dictionary(forKey: Self.accountsKey) as? [String: String]) ?? [:]
    }

    private func saveAccounts(_ dict: [String: String]) {
        UserDefaults.standard.set(dict, forKey: Self.accountsKey)
    }

    private func loadNames() -> [String: String] {
        (UserDefaults.standard.dictionary(forKey: Self.namesKey) as? [String: String]) ?? [:]
    }

    private func saveNames(_ dict: [String: String]) {
        UserDefaults.standard.set(dict, forKey: Self.namesKey)
    }

    /// Very simple hash — good enough for a local demo; replace with CryptoKit SHA-256 for production
    // Passwords are stored as "v2$<random salt>$<SHA-256(salt + password)>".
    // Older accounts (weak FNV hash) can still sign in and are upgraded automatically.
    private func sha256(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    private func makeHash(_ password: String) -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let salt = bytes.map { String(format: "%02x", $0) }.joined()
        return "v2$\(salt)$\(sha256(salt + password))"
    }
    private func legacyHash(_ password: String) -> String {
        var result: UInt64 = 14695981039346656037
        for byte in password.utf8 { result ^= UInt64(byte); result &*= 1099511628211 }
        return String(result, radix: 16)
    }
    private func matches(_ password: String, stored: String) -> Bool {
        if stored.hasPrefix("v2$") {
            let p = stored.components(separatedBy: "$")
            return p.count == 3 && sha256(p[1] + password) == p[2]
        }
        return stored == legacyHash(password)
    }

    // MARK: - Public API

    /// Create a new account (called only AFTER the e-mail OTP was verified). Returns nil on success.
    func createAccount(fullName: String, email: String, password: String) -> String? {
        let key = AuthValidator.normalizedEmail(email)
        var accounts = loadAccounts()
        guard accounts[key] == nil else { return "An account with this email already exists." }
        accounts[key] = makeHash(password)
        saveAccounts(accounts)
        var names = loadNames()
        names[key] = AuthValidator.cleanName(fullName)
        saveNames(names)
        return nil
    }

    // MARK: Sign-up is staged until the OTP is verified
    struct PendingSignup { let fullName: String; let email: String; let password: String }
    private(set) var pendingSignup: PendingSignup?

    func stageSignup(fullName: String, email: String, password: String) {
        pendingSignup = PendingSignup(fullName: fullName, email: AuthValidator.normalizedEmail(email), password: password)
    }

    func completeSignup(email: String) -> String? {
        guard let p = pendingSignup, p.email == AuthValidator.normalizedEmail(email) else {
            return "Sign-up session expired. Please go back and sign up again."
        }
        let err = createAccount(fullName: p.fullName, email: p.email, password: p.password)
        if err == nil { pendingSignup = nil }
        return err
    }

    /// Validate credentials. Returns nil on success, error string on failure.
    /// 5 wrong passwords lock the account for 60 seconds.
    func validateLogin(email: String, password: String) -> String? {
        let key = AuthValidator.normalizedEmail(email)
        let d = UserDefaults.standard
        if let until = d.object(forKey: "phas_lock_" + key) as? Date, until > Date() {
            return "Too many attempts. Try again in \(Int(until.timeIntervalSinceNow.rounded(.up))) seconds."
        }
        var accounts = loadAccounts()
        guard let stored = accounts[key] else { return "No account found with this email." }
        guard matches(password, stored: stored) else {
            let fails = d.integer(forKey: "phas_fail_" + key) + 1
            if fails >= 5 {
                d.set(Date().addingTimeInterval(60), forKey: "phas_lock_" + key)
                d.set(0, forKey: "phas_fail_" + key)
                return "Too many wrong attempts. Try again in 60 seconds."
            }
            d.set(fails, forKey: "phas_fail_" + key)
            return "Incorrect password. \(5 - fails) attempt(s) left."
        }
        d.removeObject(forKey: "phas_fail_" + key); d.removeObject(forKey: "phas_lock_" + key)
        if !stored.hasPrefix("v2$") { accounts[key] = makeHash(password); saveAccounts(accounts) }   // upgrade old hash
        return nil
    }

    func accountExists(email: String) -> Bool {
        loadAccounts()[AuthValidator.normalizedEmail(email)] != nil
    }

    func fullName(for email: String) -> String {
        loadNames()[AuthValidator.normalizedEmail(email)] ?? ""
    }

    func updatePassword(email: String, newPassword: String) {
        let key = AuthValidator.normalizedEmail(email)
        var accounts = loadAccounts()
        accounts[key] = makeHash(newPassword)
        saveAccounts(accounts)
    }

    /// Checks that the e-mail domain really exists and has a mail server (only the domain is sent,
    /// to Google's public DNS). If the check cannot run (offline) it does not block the user.
    func checkMailDomain(_ email: String, completion: @escaping (Bool) -> Void) {
        let domain = AuthValidator.normalizedEmail(email).components(separatedBy: "@").last ?? ""
        guard var comps = URLComponents(string: "https://dns.google/resolve") else { completion(true); return }
        comps.queryItems = [URLQueryItem(name: "name", value: domain), URLQueryItem(name: "type", value: "MX")]
        guard let url = comps.url else { completion(true); return }
        URLSession.shared.dataTask(with: URLRequest(url: url, timeoutInterval: 6)) { data, _, _ in
            DispatchQueue.main.async {
                guard let data = data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    completion(true); return
                }
                let status = json["Status"] as? Int ?? 0                      // 3 = domain does not exist
                let answers = json["Answer"] as? [[String: Any]] ?? []
                completion(status == 0 && !answers.isEmpty)
            }
        }.resume()
    }

    // MARK: - OTP

    func generateOTP() -> String {
        String(format: "%06d", Int.random(in: 0...999999))
    }

    private var otpAttempts = 0
    private var lastOTPSent: Date?
    /// Message for the screen after a failed verifyOTP().
    private(set) var lastOTPError = "Invalid or expired code. Please try again."

    func storeOTP(_ otp: String, for email: String) {
        pendingOTP   = otp
        otpExpiry    = Date().addingTimeInterval(10 * 60)   // 10 minutes
        otpTargetEmail = AuthValidator.normalizedEmail(email)
        otpAttempts = 0
        lastOTPSent = Date()
    }

    /// Seconds the user must still wait before a new code may be requested (30 s cooldown).
    func resendWait() -> Int {
        guard let last = lastOTPSent else { return 0 }
        return max(0, 30 - Int(Date().timeIntervalSince(last)))
    }

    func verifyOTP(_ input: String, for email: String) -> Bool {
        guard let stored = pendingOTP, let expiry = otpExpiry, let target = otpTargetEmail,
              target == AuthValidator.normalizedEmail(email) else {
            lastOTPError = "No active code. Please request a new one."
            return false
        }
        guard Date() < expiry else {
            pendingOTP = nil; otpExpiry = nil
            lastOTPError = "This code has expired. Please request a new one."
            return false
        }
        guard input == stored else {
            otpAttempts += 1
            if otpAttempts >= 5 {                       // stop guessing
                pendingOTP = nil; otpExpiry = nil
                lastOTPError = "Too many wrong codes. Please request a new code."
            } else {
                lastOTPError = "Wrong code. \(5 - otpAttempts) attempt(s) left."
            }
            return false
        }
        // Consume the OTP
        pendingOTP     = nil
        otpExpiry      = nil
        otpTargetEmail = nil
        return true
    }

    // MARK: - EmailJS sender

    /// Sends a real OTP email via EmailJS REST API. Completion receives nil on success, error string on failure.
    func sendOTPEmail(to email: String, otp: String, completion: @escaping (String?) -> Void) {
        guard
            Self.emailJSServiceID  != "YOUR_SERVICE_ID",
            Self.emailJSTemplateID != "YOUR_TEMPLATE_ID",
            Self.emailJSPublicKey  != "YOUR_PUBLIC_KEY"
        else {
            #if DEBUG
            // Credentials not configured — development only: the OTP is printed in the Xcode console
            print("⚠️  EmailJS not configured. OTP for \(email): \(otp)")
            completion(nil)
            #else
            completion("Email service is not configured.")
            #endif
            return
        }

        let url = URL(string: "https://api.emailjs.com/api/v1.0/email/send")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = [
            "service_id":  Self.emailJSServiceID,
            "template_id": Self.emailJSTemplateID,
            "user_id":     Self.emailJSPublicKey,
            "template_params": [
                "to_email": email,
                "otp_code": otp
            ]
        ]

        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        URLSession.shared.dataTask(with: request) { _, response, error in
            DispatchQueue.main.async {
                if let error = error {
                    completion("Network error: \(error.localizedDescription)")
                    return
                }
                let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
                if statusCode == 200 {
                    completion(nil)
                } else {
                    completion("Email service error (code \(statusCode)). Check your EmailJS credentials.")
                }
            }
        }.resume()
    }
}
