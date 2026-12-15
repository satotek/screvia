import CoreGraphics
import Foundation

/// What kind of sensitive information Auto Blur found.
nonisolated enum SensitiveKind: String, Equatable, Hashable, CaseIterable, Sendable {
    case email
    case phoneNumber
    case credentialURL
    case creditCard
    case secretToken
    case face
}

/// A sensitive substring inside a single line of recognized text.
nonisolated struct SensitiveTextMatch: Equatable, Sendable {
    let range: Range<String.Index>
    let kind: SensitiveKind
}

/// A region to blur, in annotation space (0...1, top-left origin).
nonisolated struct SensitiveRegion: Equatable, Sendable {
    let rect: CGRect
    let kind: SensitiveKind
}

/// Finds sensitive substrings (emails, phone numbers, URLs carrying
/// credentials or tokens, Luhn-valid card numbers, and secret-looking tokens)
/// inside plain text. Pure and nonisolated so Vision can call it off the main
/// actor.
nonisolated enum SensitiveTextMatcher {
    static func matches(in text: String) -> [SensitiveTextMatch] {
        guard !text.isEmpty else {
            return []
        }

        var candidates: [SensitiveTextMatch] = []
        candidates.append(contentsOf: dataDetectorMatches(in: text))
        candidates.append(contentsOf: credentialURLRegexMatches(in: text))
        candidates.append(contentsOf: emailRegexMatches(in: text))
        candidates.append(contentsOf: japanesePhoneRegexMatches(in: text))
        candidates.append(contentsOf: creditCardMatches(in: text))
        candidates.append(contentsOf: secretTokenMatches(in: text))

        return resolveOverlaps(candidates, in: text)
    }

    /// Standard Luhn checksum over ASCII digits.
    static func isValidLuhn(_ digits: String) -> Bool {
        guard !digits.isEmpty else {
            return false
        }
        var sum = 0
        var shouldDouble = false
        for scalar in digits.unicodeScalars.reversed() {
            guard scalar.value >= 0x30, scalar.value <= 0x39 else {
                return false
            }
            var digit = Int(scalar.value - 0x30)
            if shouldDouble {
                digit *= 2
                if digit > 9 {
                    digit -= 9
                }
            }
            sum += digit
            shouldDouble.toggle()
        }
        return sum % 10 == 0
    }

    /// Shannon entropy in bits per character.
    static func shannonEntropy(_ string: String) -> Double {
        guard !string.isEmpty else {
            return 0
        }
        var counts: [Character: Int] = [:]
        for character in string {
            counts[character, default: 0] += 1
        }
        let length = Double(string.count)
        return counts.values.reduce(0.0) { total, count in
            let probability = Double(count) / length
            return total - probability * log2(probability)
        }
    }

    // MARK: - NSDataDetector (links, emails, phone numbers)

    private static func dataDetectorMatches(in text: String) -> [SensitiveTextMatch] {
        let types = NSTextCheckingResult.CheckingType.link.rawValue
            | NSTextCheckingResult.CheckingType.phoneNumber.rawValue
        guard let detector = try? NSDataDetector(types: types) else {
            return []
        }

        let nsRange = NSRange(text.startIndex..., in: text)
        var results: [SensitiveTextMatch] = []

        for result in detector.matches(in: text, options: [], range: nsRange) {
            guard let range = Range(result.range, in: text) else {
                continue
            }
            let substring = String(text[range])
            switch result.resultType {
            case .link:
                if let url = result.url, url.scheme?.lowercased() == "mailto" {
                    if isPlausibleEmail(substring) {
                        results.append(SensitiveTextMatch(range: range, kind: .email))
                    }
                } else if isCredentialURL(substring) {
                    results.append(SensitiveTextMatch(range: range, kind: .credentialURL))
                }
            case .phoneNumber:
                if hasClearPhoneBoundaries(range, in: text), isPlausiblePhoneNumber(substring) {
                    results.append(SensitiveTextMatch(range: range, kind: .phoneNumber))
                }
            default:
                break
            }
        }
        return results
    }

    // MARK: - URLs with credentials or sensitive query parameters

    private static var urlRegex: Regex<Substring> {
        #/(?:https?|ftp|sftp|postgres(?:ql)?|mysql|redis|rediss|mongodb(?:\+srv)?|amqp|amqps|wss?)://[A-Za-z0-9\-._~:/?#\[\]@!$&'()*+,;=%]+/#
    }

    private static let sensitiveQueryKeys: Set<String> = [
        "token", "accesstoken", "refreshtoken", "idtoken", "authtoken",
        "oauthtoken", "privatetoken", "sessiontoken", "csrftoken", "xsrftoken",
        "apitoken", "bearertoken", "securitytoken", "xamzsecuritytoken",
        "apikey", "secret", "secretkey", "clientsecret", "apisecret",
        "password", "passwd", "pwd", "pass", "auth", "authorization",
        "bearer", "credential", "credentials", "xamzcredential",
        "sig", "signature", "xamzsignature", "session", "sessionid",
        "sid", "jwt", "pat", "cookie"
    ]

    private static let moderateQueryKeys: Set<String> = ["key", "code"]

    private static func credentialURLRegexMatches(in text: String) -> [SensitiveTextMatch] {
        text.matches(of: urlRegex).compactMap { match in
            let trimmedRange = trimmingTrailingPunctuation(match.range, in: text)
            guard trimmedRange.lowerBound < trimmedRange.upperBound else {
                return nil
            }
            let candidate = String(text[trimmedRange])
            guard isCredentialURL(candidate) else {
                return nil
            }
            return SensitiveTextMatch(range: trimmedRange, kind: .credentialURL)
        }
    }

    private static func trimmingTrailingPunctuation(
        _ range: Range<String.Index>,
        in text: String
    ) -> Range<String.Index> {
        let trailingPunctuation: Set<Character> = [".", ",", ";", ":", "!", "?", ")", "]"]
        var end = range.upperBound
        while end > range.lowerBound {
            let prev = text.index(before: end)
            if trailingPunctuation.contains(text[prev]) {
                end = prev
            } else {
                break
            }
        }
        return range.lowerBound..<end
    }

    private static func isCredentialURL(_ urlString: String) -> Bool {
        if hasUserInfoPassword(in: urlString) {
            return true
        }
        guard let components = URLComponents(string: urlString) else {
            return false
        }
        if let password = components.password, !password.isEmpty {
            return true
        }
        var items = components.queryItems ?? []
        if let fragment = components.fragment, fragment.contains("="),
           let fragmentItems = URLComponents(string: "https://example.invalid?\(fragment)")?.queryItems {
            items.append(contentsOf: fragmentItems)
        }
        return items.contains { item in
            guard let value = item.value, !value.isEmpty else {
                return false
            }
            let normalizedName = item.name
                .lowercased()
                .filter { $0 != "_" && $0 != "-" }
            if sensitiveQueryKeys.contains(normalizedName) {
                return true
            }
            if moderateQueryKeys.contains(normalizedName), value.count >= 8 {
                return true
            }
            return isStandaloneSecretToken(value)
        }
    }

    private static func hasUserInfoPassword(in urlString: String) -> Bool {
        guard let schemeRange = urlString.range(of: "://") else {
            return false
        }
        let afterScheme = urlString[schemeRange.upperBound...]
        let authorityEnd = afterScheme.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) ?? afterScheme.endIndex
        let authority = afterScheme[..<authorityEnd]
        guard let atIndex = authority.lastIndex(of: "@") else {
            return false
        }
        let userInfo = authority[..<atIndex]
        guard let colonIndex = userInfo.firstIndex(of: ":") else {
            return false
        }
        let password = userInfo[userInfo.index(after: colonIndex)...]
        return !password.isEmpty
    }

    // MARK: - Emails

    private static var emailRegex: Regex<Substring> {
        #/[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}/#
    }

    private static func emailRegexMatches(in text: String) -> [SensitiveTextMatch] {
        text.matches(of: emailRegex).compactMap { match in
            guard hasClearBoundaries(
                match.range,
                in: text,
                before: isEmailLocalChar,
                after: isEmailDomainChar
            ) else {
                return nil
            }
            let candidate = String(text[match.range])
            guard isPlausibleEmail(candidate) else {
                return nil
            }
            return SensitiveTextMatch(range: match.range, kind: .email)
        }
    }

    private static func isPlausibleEmail(_ candidate: String) -> Bool {
        let parts = candidate.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2 else {
            return false
        }
        let local = parts[0]
        let domain = parts[1]
        guard !local.isEmpty, !local.hasPrefix("."), !local.hasSuffix("."), !local.contains("..") else {
            return false
        }
        let labels = domain.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, labels.allSatisfy({ !$0.isEmpty }) else {
            return false
        }
        guard let tld = labels.last, tld.count >= 2, tld.allSatisfy({ $0.isASCII && $0.isLetter }) else {
            return false
        }
        return true
    }

    // MARK: - Phone numbers

    private static var japanesePhoneRegex: Regex<Substring> {
        #/(?:\+81[- ]?\d{1,4}[- ]?\d{1,4}[- ]?\d{3,4}|0\d{1,4}-\d{1,4}-\d{3,4})/#
    }

    private static var dateLikeRegex: Regex<Substring> {
        #/^(?:\d{4}[-/.]\d{1,2}[-/.]\d{1,2}|\d{1,2}[-/.]\d{1,2}[-/.]\d{4})$/#
    }

    private static var ipv4LikeRegex: Regex<Substring> {
        #/^\d{1,3}(?:\.\d{1,3}){3}$/#
    }

    private static func japanesePhoneRegexMatches(in text: String) -> [SensitiveTextMatch] {
        text.matches(of: japanesePhoneRegex).compactMap { match in
            guard hasClearBoundaries(
                match.range,
                in: text,
                before: isASCIIAlphanumeric,
                after: isASCIIAlphanumeric
            ) else {
                return nil
            }
            let candidate = String(text[match.range])
            let digitCount = candidate.filter { $0.isASCII && $0.isNumber }.count
            guard (10...12).contains(digitCount) else {
                return nil
            }
            return SensitiveTextMatch(range: match.range, kind: .phoneNumber)
        }
    }

    private static func hasClearPhoneBoundaries(_ range: Range<String.Index>, in text: String) -> Bool {
        if range.lowerBound > text.startIndex {
            let prev = text.index(before: range.lowerBound)
            let char = text[prev]
            if isASCIIAlphanumeric(char) {
                return false
            }
            if (char == "-" || char == " "), prev > text.startIndex,
               text[text.index(before: prev)].isASCII && text[text.index(before: prev)].isNumber {
                return false
            }
        }
        if range.upperBound < text.endIndex {
            let char = text[range.upperBound]
            if isASCIIAlphanumeric(char) {
                return false
            }
            let after = text.index(after: range.upperBound)
            if (char == "-" || char == " "), after < text.endIndex,
               text[after].isASCII && text[after].isNumber {
                return false
            }
        }
        return true
    }

    private static func isPlausiblePhoneNumber(_ candidate: String) -> Bool {
        let trimmed = candidate.trimmingCharacters(in: .whitespaces)
        if trimmed.wholeMatch(of: dateLikeRegex) != nil || trimmed.wholeMatch(of: ipv4LikeRegex) != nil {
            return false
        }
        let digits = trimmed.filter { $0.isASCII && $0.isNumber }
        guard (7...15).contains(digits.count), Set(digits).count > 1 else {
            return false
        }
        let hasStrongPhonePunctuation = trimmed.contains { $0 == "-" || $0 == "(" || $0 == ")" || $0 == "+" }
        if hasStrongPhonePunctuation {
            return true
        }
        // Space-only groups (e.g. "2025 2026" or "4111 1111") need at least 10
        // digits to avoid blurring pairs of years or short IDs.
        if trimmed.contains(" ") {
            return digits.count >= 10
        }
        // Bare digits without punctuation: only Japanese domestic numbers (0...).
        return (10...11).contains(digits.count) && digits.hasPrefix("0")
    }

    // MARK: - Credit cards

    private static var creditCardCandidateRegex: Regex<Substring> {
        #/\d(?:[ -]?\d){12,18}/#
    }

    private static func creditCardMatches(in text: String) -> [SensitiveTextMatch] {
        text.matches(of: creditCardCandidateRegex).compactMap { match in
            guard hasClearBoundaries(
                match.range,
                in: text,
                before: isASCIIAlphanumeric,
                after: isASCIIAlphanumeric
            ) else {
                return nil
            }
            let candidate = String(text[match.range])
            guard isPlausibleCreditCard(candidate) else {
                return nil
            }
            return SensitiveTextMatch(range: match.range, kind: .creditCard)
        }
    }

    private static func isPlausibleCreditCard(_ candidate: String) -> Bool {
        let hasSpace = candidate.contains(" ")
        let hasHyphen = candidate.contains("-")
        if hasSpace && hasHyphen {
            return false
        }
        if hasSpace || hasHyphen {
            let separator: Character = hasSpace ? " " : "-"
            let groups = candidate.split(separator: separator, omittingEmptySubsequences: false)
            if groups.contains(where: { $0.count < 2 }) {
                return false
            }
        }
        let digits = candidate.filter { $0.isASCII && $0.isNumber }
        guard (13...19).contains(digits.count) else {
            return false
        }
        // All-zeroes (and any repeated single digit) trivially pass Luhn.
        guard Set(digits).count > 1 else {
            return false
        }
        return isValidLuhn(digits)
    }

    // MARK: - Secret tokens

    private static var prefixedSecretRegex: Regex<Substring> {
        #/(?:sk-(?:proj-|ant-api\d+-|svcacct-)?[A-Za-z0-9_-]{16,}|(?:sk|pk|rk)_(?:live|test)_[A-Za-z0-9]{16,}|gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|(?:AKIA|ASIA|ABIA|ACCA)[0-9A-Z]{16}|xox[baprs]-[A-Za-z0-9-]{10,}|AIza[0-9A-Za-z_-]{35}|glpat-[A-Za-z0-9_-]{20,}|hf_[A-Za-z0-9]{20,}|npm_[A-Za-z0-9]{20,}|pypi-[A-Za-z0-9_-]{20,})/#
    }

    private static var jwtRegex: Regex<Substring> {
        #/eyJ[A-Za-z0-9_-]{4,}\.eyJ[A-Za-z0-9_-]{4,}(?:\.[A-Za-z0-9_-]+)?/#
    }

    private static var hexCandidateRegex: Regex<Substring> {
        #/[0-9a-fA-F]{24,}/#
    }

    private static var base64CandidateRegex: Regex<Substring> {
        #/[A-Za-z0-9][A-Za-z0-9+/_-]{23,}={0,2}/#
    }

    private static var uuidRegex: Regex<Substring> {
        #/^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$/#
    }

    private static func secretTokenMatches(in text: String) -> [SensitiveTextMatch] {
        var results: [SensitiveTextMatch] = []

        for match in text.matches(of: prefixedSecretRegex) {
            if hasClearBoundaries(match.range, in: text, before: isTokenChar, after: isTokenChar) {
                results.append(SensitiveTextMatch(range: match.range, kind: .secretToken))
            }
        }
        for match in text.matches(of: jwtRegex) {
            if hasClearBoundaries(match.range, in: text, before: isTokenChar, after: isTokenChar) {
                results.append(SensitiveTextMatch(range: match.range, kind: .secretToken))
            }
        }
        for match in text.matches(of: hexCandidateRegex) {
            if hasClearBoundaries(match.range, in: text, before: isASCIIAlphanumeric, after: isASCIIAlphanumeric) {
                let candidate = String(text[match.range])
                if isHighEntropyHex(candidate) {
                    results.append(SensitiveTextMatch(range: match.range, kind: .secretToken))
                }
            }
        }
        for match in text.matches(of: base64CandidateRegex) {
            if hasClearBoundaries(match.range, in: text, before: isBase64BodyChar, after: isBase64TrailingChar) {
                let candidate = String(text[match.range])
                if isHighEntropyBase64(candidate) {
                    results.append(SensitiveTextMatch(range: match.range, kind: .secretToken))
                }
            }
        }
        return results
    }

    // MARK: - Character boundaries

    private static func hasClearBoundaries(
        _ range: Range<String.Index>,
        in text: String,
        before forbiddenBefore: (Character) -> Bool,
        after forbiddenAfter: (Character) -> Bool
    ) -> Bool {
        if range.lowerBound > text.startIndex {
            let previous = text[text.index(before: range.lowerBound)]
            if forbiddenBefore(previous) {
                return false
            }
        }
        if range.upperBound < text.endIndex {
            let next = text[range.upperBound]
            if forbiddenAfter(next) {
                return false
            }
        }
        return true
    }

    private static func isASCIIAlphanumeric(_ c: Character) -> Bool {
        c.isASCII && (c.isLetter || c.isNumber)
    }

    private static func isTokenChar(_ c: Character) -> Bool {
        isASCIIAlphanumeric(c) || c == "_" || c == "-"
    }

    private static func isEmailLocalChar(_ c: Character) -> Bool {
        isASCIIAlphanumeric(c) || c == "." || c == "_" || c == "%" || c == "+" || c == "-"
    }

    private static func isEmailDomainChar(_ c: Character) -> Bool {
        isASCIIAlphanumeric(c) || c == "." || c == "-"
    }

    private static func isBase64BodyChar(_ c: Character) -> Bool {
        isASCIIAlphanumeric(c) || c == "+" || c == "/" || c == "_" || c == "-"
    }

    private static func isBase64TrailingChar(_ c: Character) -> Bool {
        isBase64BodyChar(c) || c == "="
    }

    private static func isStandaloneSecretToken(_ candidate: String) -> Bool {
        if candidate.wholeMatch(of: prefixedSecretRegex) != nil || candidate.wholeMatch(of: jwtRegex) != nil {
            return true
        }
        if candidate.wholeMatch(of: hexCandidateRegex) != nil, isHighEntropyHex(candidate) {
            return true
        }
        if candidate.wholeMatch(of: base64CandidateRegex) != nil, isHighEntropyBase64(candidate) {
            return true
        }
        return false
    }

    private static func isHighEntropyHex(_ candidate: String) -> Bool {
        guard candidate.count >= 24 else {
            return false
        }
        let hasDigit = candidate.contains { $0.isASCII && $0.isNumber }
        let hasHexLetter = candidate.contains { ($0 >= "a" && $0 <= "f") || ($0 >= "A" && $0 <= "F") }
        guard hasDigit && hasHexLetter else {
            return false
        }
        return shannonEntropy(candidate) >= 3.0
    }

    private static func isHighEntropyBase64(_ candidate: String) -> Bool {
        guard candidate.count >= 24 else {
            return false
        }
        // Standard UUIDs are resource identifiers, not secrets.
        if candidate.wholeMatch(of: uuidRegex) != nil {
            return false
        }
        // Avoid matching slash-separated filesystem or URL paths.
        if candidate.contains("/") {
            let segments = candidate.split(separator: "/")
            let wordSegments = segments.filter { segment in
                segment.count >= 3 && segment.allSatisfy { $0.isASCII && ($0.isLetter || $0 == "_" || $0 == "-") }
            }
            if segments.count >= 2 && wordSegments.count >= 2 {
                return false
            }
        }

        let hasUpper = candidate.contains { $0.isASCII && $0.isUppercase }
        let hasLower = candidate.contains { $0.isASCII && $0.isLowercase }
        let hasDigit = candidate.contains { $0.isASCII && $0.isNumber }
        let hasPadding = candidate.hasSuffix("=")

        // Identifiers without digits (CamelCase, snake_case) are not secrets.
        // Standard base64 strings may end with `=` even without digits.
        guard (hasDigit && (hasUpper || hasLower)) || (hasPadding && hasUpper && hasLower) else {
            return false
        }
        // Tokens containing `-` or `_` (snake_case, kebab-case, dated names)
        // must mix upper, lower, and digits like URL-safe base64.
        if candidate.contains("-") || candidate.contains("_") {
            guard hasUpper && hasLower && hasDigit else {
                return false
            }
        }
        return shannonEntropy(candidate) >= 3.6
    }

    // MARK: - Overlap resolution

    private static func priority(of kind: SensitiveKind) -> Int {
        switch kind {
        case .credentialURL: 5
        case .secretToken: 4
        case .creditCard: 3
        case .email: 2
        case .phoneNumber: 1
        case .face: 0
        }
    }

    private static func resolveOverlaps(
        _ candidates: [SensitiveTextMatch],
        in text: String
    ) -> [SensitiveTextMatch] {
        let sorted = candidates.sorted { lhs, rhs in
            let lp = priority(of: lhs.kind)
            let rp = priority(of: rhs.kind)
            if lp != rp {
                return lp > rp
            }
            let lLen = text.distance(from: lhs.range.lowerBound, to: lhs.range.upperBound)
            let rLen = text.distance(from: rhs.range.lowerBound, to: rhs.range.upperBound)
            if lLen != rLen {
                return lLen > rLen
            }
            return lhs.range.lowerBound < rhs.range.lowerBound
        }

        var accepted: [SensitiveTextMatch] = []
        for candidate in sorted {
            if !accepted.contains(where: { $0.range.overlaps(candidate.range) }) {
                accepted.append(candidate)
            }
        }
        return accepted.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }
}
