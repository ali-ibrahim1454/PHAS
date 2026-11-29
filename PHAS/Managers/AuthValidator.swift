import Foundation

/// Input checks for sign-up / login / profile. Pure functions, no UI.
enum AuthValidator {

    // MARK: Name
    static func cleanName(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .whitespaces).filter { !$0.isEmpty }.joined(separator: " ")
    }

    private static func allowedNameChar(_ c: Character) -> Bool {
        c.isLetter || c == " " || c == "'" || c == "-" || c == "."
    }

    /// Live typing filter: digits and symbols are removed while the user types.
    static func filterNameInput(_ s: String) -> String {
        String(s.filter(allowedNameChar).prefix(50))
    }

    static func validateName(_ raw: String) -> String? {
        let n = cleanName(raw)
        if n.isEmpty { return "Enter your full name." }
        if n.contains(where: { $0.isNumber }) { return "Name cannot contain numbers." }
        if n.contains(where: { !allowedNameChar($0) }) { return "Name can only contain letters, spaces, - ' and ." }
        if let f = n.first, !f.isLetter { return "Name must start with a letter." }
        if n.filter({ $0.isLetter }).count < 2 { return "Name must have at least 2 letters." }
        if n.count > 50 { return "Name is too long (maximum 50 characters)." }
        return nil
    }

    // MARK: Email
    static func normalizedEmail(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static let typoDomains: [String: String] = [
        "gmial.com": "gmail.com", "gmai.com": "gmail.com", "gamil.com": "gmail.com", "gmail.con": "gmail.com",
        "gmail.co": "gmail.com", "gnail.com": "gmail.com", "gmaill.com": "gmail.com", "gmail.cm": "gmail.com",
        "gmail.om": "gmail.com", "gmil.com": "gmail.com", "hotmial.com": "hotmail.com", "hotmail.con": "hotmail.com",
        "hotmal.com": "hotmail.com", "yaho.com": "yahoo.com", "yahooo.com": "yahoo.com", "yahoo.con": "yahoo.com",
        "outlok.com": "outlook.com", "outlook.con": "outlook.com", "icloud.con": "icloud.com", "iclod.com": "icloud.com"]

    private static let disposableDomains: Set<String> = [
        "mailinator.com", "10minutemail.com", "guerrillamail.com", "tempmail.com", "temp-mail.org", "yopmail.com",
        "trashmail.com", "sharklasers.com", "getnada.com", "dispostable.com", "maildrop.cc", "throwawaymail.com",
        "fakeinbox.com", "mailnesia.com", "mintemail.com", "tempinbox.com"]

    /// strict = true for sign-up (rejects typos, disposable and impossible Gmail names).
    /// strict = false for login so older accounts can still sign in.
    static func validateEmail(_ raw: String, strict: Bool = true) -> String? {
        let bad = "Enter a valid email address (for example name@gmail.com)."
        let e = normalizedEmail(raw)
        if e.isEmpty { return "Enter your email address." }
        if e.count > 254 || e.contains(" ") { return bad }
        let parts = e.components(separatedBy: "@")
        guard parts.count == 2 else { return bad }
        let local = parts[0], domain = parts[1]
        guard local.count >= 1, local.count <= 64,
              local.range(of: "^[a-z0-9]+([._%+-][a-z0-9]+)*$", options: .regularExpression) != nil,
              domain.range(of: "^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z]{2,24}$", options: .regularExpression) != nil
        else { return bad }
        guard strict else { return nil }

        if let fix = typoDomains[domain] { return "Did you mean \(local)@\(fix)?" }
        if disposableDomains.contains(domain) { return "Temporary (disposable) email addresses are not allowed." }
        if domain == "gmail.com" || domain == "googlemail.com" {
            // Real Gmail names: 6–30 letters, numbers or dots (no underscores, no leading/trailing/double dots)
            let base = local.components(separatedBy: "+").first ?? local
            let letters = base.replacingOccurrences(of: ".", with: "")
            if base.range(of: "^[a-z0-9]+(\\.[a-z0-9]+)*$", options: .regularExpression) == nil
                || letters.count < 6 || letters.count > 30 {
                return "This is not a valid Gmail address. Gmail names have 6–30 letters, numbers or dots."
            }
        }
        return nil
    }

    // MARK: Password
    private static let commonPasswords: Set<String> = [
        "password", "password1", "password123", "12345678", "123456789", "1234567890", "qwerty123", "qwertyui",
        "iloveyou", "11111111", "abc12345", "admin123", "welcome1", "letmein1", "passw0rd"]

    static func validatePassword(_ pw: String, email: String = "") -> String? {
        if pw.count < 8 { return "Password must be at least 8 characters." }
        if pw.count > 64 { return "Password is too long (maximum 64 characters)." }
        if pw.range(of: "[A-Za-z]", options: .regularExpression) == nil { return "Password must contain at least one letter." }
        if pw.range(of: "[0-9]", options: .regularExpression) == nil { return "Password must contain at least one number." }
        if commonPasswords.contains(pw.lowercased()) { return "That password is too common. Please choose a stronger one." }
        let local = normalizedEmail(email).components(separatedBy: "@").first ?? ""
        if local.count >= 4 && pw.lowercased().contains(local) { return "Password must not contain your email name." }
        return nil
    }
}
