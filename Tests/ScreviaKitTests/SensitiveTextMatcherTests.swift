import AppKit
import CoreGraphics
import XCTest

@testable import ScreviaKit

final class SensitiveTextMatcherTests: XCTestCase {
    private func matchedSubstrings(in text: String, kind: SensitiveKind? = nil) -> [(String, SensitiveKind)] {
        SensitiveTextMatcher.matches(in: text)
            .filter { kind == nil || $0.kind == kind }
            .map { (String(text[$0.range]), $0.kind) }
    }

    private func assertRect(
        _ actual: CGRect,
        _ expected: CGRect,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(actual.minX, expected.minX, accuracy: 1e-9, file: file, line: line)
        XCTAssertEqual(actual.minY, expected.minY, accuracy: 1e-9, file: file, line: line)
        XCTAssertEqual(actual.width, expected.width, accuracy: 1e-9, file: file, line: line)
        XCTAssertEqual(actual.height, expected.height, accuracy: 1e-9, file: file, line: line)
    }

    // MARK: - Emails

    func testMatchesEmailsAndOnlyTheEmailSubstring() {
        let text = "Contact taro.yamada+work@sub.example.co.jp for details"
        let hits = matchedSubstrings(in: text)

        XCTAssertEqual(hits.count, 1)
        XCTAssertEqual(hits.first?.0, "taro.yamada+work@sub.example.co.jp")
        XCTAssertEqual(hits.first?.1, .email)
    }

    func testMatchesEmailInsideJapaneseText() {
        let text = "お問い合わせはsupport@screvia.example.comまでお願いします"
        let hits = matchedSubstrings(in: text)

        XCTAssertEqual(hits.count, 1)
        XCTAssertEqual(hits.first?.0, "support@screvia.example.com")
        XCTAssertEqual(hits.first?.1, .email)
    }

    func testIgnoresNonEmails() {
        let text = "Mention @alice or check foo@localhost and value@.com"
        XCTAssertTrue(SensitiveTextMatcher.matches(in: text).isEmpty)
    }

    // MARK: - Phone numbers

    func testMatchesInternationalAndUSPhoneNumbers() {
        let text = "Call +1 (415) 555-0199 or 555-234-5678 today"
        let hits = matchedSubstrings(in: text, kind: .phoneNumber)

        XCTAssertEqual(hits.map(\.0), ["+1 (415) 555-0199", "555-234-5678"])
    }

    func testMatchesJapanesePhoneNumbersInsideJapaneseText() {
        let text = "電話番号: 090-1234-5678（代表 03-5555-0123）"
        let hits = matchedSubstrings(in: text, kind: .phoneNumber)

        XCTAssertEqual(hits.map(\.0), ["090-1234-5678", "03-5555-0123"])
    }

    func testIgnoresDatesVersionsIPsAndPlainNumbers() {
        let text = "Updated 2026-10-25 at 12:34:56 on 192.168.1.10 (v1.2.3, 1920x1080, #12345678)"
        XCTAssertTrue(SensitiveTextMatcher.matches(in: text).isEmpty)
    }

    // MARK: - URLs with credentials or tokens

    func testMatchesURLWithUserInfoCredentialsWithoutDuplicateEmail() {
        let text = "DB: postgres://admin:s3cr3tPass@db.internal.example.com:5432/app"
        let hits = matchedSubstrings(in: text)

        XCTAssertEqual(hits.count, 1)
        XCTAssertEqual(hits.first?.0, "postgres://admin:s3cr3tPass@db.internal.example.com:5432/app")
        XCTAssertEqual(hits.first?.1, .credentialURL)
    }

    func testMatchesURLWithSensitiveQueryParameters() {
        let text = "リンク: https://api.example.com/v1/export?access_token=abc123xyz789&format=json を開く"
        let hits = matchedSubstrings(in: text)

        XCTAssertEqual(hits.count, 1)
        XCTAssertEqual(hits.first?.0, "https://api.example.com/v1/export?access_token=abc123xyz789&format=json")
        XCTAssertEqual(hits.first?.1, .credentialURL)
    }

    func testMatchesURLWithAPIKeyOrSignatureInQuery() {
        let text = "GET https://storage.example.com/file.png?X-Amz-Signature=deadbeef1234&api_key=mysecretkey"
        let hits = matchedSubstrings(in: text)

        XCTAssertEqual(hits.count, 1)
        XCTAssertEqual(hits.first?.1, .credentialURL)
    }

    func testIgnoresOrdinaryURLsWithoutCredentials() {
        let text = "Docs: https://example.com/guide?page=2&lang=ja&key=name and https://github.com/satotek/screvia"
        XCTAssertTrue(SensitiveTextMatcher.matches(in: text).isEmpty)
    }

    // MARK: - Credit cards & Luhn

    func testLuhnAlgorithmValidatesAndRejectsDigits() {
        XCTAssertTrue(SensitiveTextMatcher.isValidLuhn("4111111111111111"))
        XCTAssertTrue(SensitiveTextMatcher.isValidLuhn("4532015112830366"))
        XCTAssertTrue(SensitiveTextMatcher.isValidLuhn("378282246310005"))
        XCTAssertFalse(SensitiveTextMatcher.isValidLuhn("4111111111111112"))
        XCTAssertFalse(SensitiveTextMatcher.isValidLuhn("4532015112830367"))
        XCTAssertFalse(SensitiveTextMatcher.isValidLuhn(""))
        XCTAssertFalse(SensitiveTextMatcher.isValidLuhn("abcd"))
    }

    func testMatchesLuhnValidCreditCardsInMixedJapaneseText() {
        let text = "カード番号 4532-0151-1283-0366 または 3782 822463 10005 を入力"
        let hits = matchedSubstrings(in: text)

        XCTAssertEqual(hits.map(\.0), ["4532-0151-1283-0366", "3782 822463 10005"])
        XCTAssertEqual(hits.map(\.1), [.creditCard, .creditCard])
    }

    func testIgnoresLuhnInvalidCardNumbersAndAllZeroes() {
        let text = "Invalid 4111-1111-1111-1112 and zeros 0000 0000 0000 0000 and short 4111 1111"
        XCTAssertTrue(SensitiveTextMatcher.matches(in: text).isEmpty)
    }

    // MARK: - Secret tokens

    func testMatchesPrefixedAPIKeysAndAWSKeys() {
        let openai = "sk-proj-AbCdEf1234567890GhIjKlMn"
        let github = "ghp_1234567890abcdefABCDEF1234567890ab"
        let aws = "AKIAIOSFODNN7EXAMPLE"
        let text = "キー: \(openai) / \(github) / \(aws)"
        let hits = matchedSubstrings(in: text, kind: .secretToken)

        XCTAssertEqual(hits.map(\.0), [openai, github, aws])
    }

    func testMatchesJWTs() {
        let jwt = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U"
        let text = "Authorization: Bearer \(jwt)"
        let hits = matchedSubstrings(in: text, kind: .secretToken)

        XCTAssertEqual(hits.map(\.0), [jwt])
    }

    func testMatchesHighEntropyHexAndBase64Tokens() {
        let hex = "9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08"
        let base64 = "SGVsbG8gV29ybGQgZnJvbSBTY3JldmlhIQ=="
        let text = "digest=\(hex) secret=\(base64)"
        let hits = matchedSubstrings(in: text, kind: .secretToken)

        XCTAssertEqual(hits.map(\.0), [hex, base64])
    }

    func testIgnoresIdentifiersPathsLowEntropyAndShortStrings() {
        let text = """
        AnnotationEditorController NSLocalizedDescriptionKey application_configuration_file
        Sources/ScreviaKit/Imaging/TextRecognizer.swift
        aaaaaaaaaaaaaaaaaaaaaaaa abc123abc123abc123abc123
        550e8400-e29b-41d4-a716-446655440000 short12345
        """
        XCTAssertTrue(SensitiveTextMatcher.matches(in: text).isEmpty)
    }

    // MARK: - Coordinate mapping (Vision -> AnnotationSpace)

    func testMapsVisionBottomLeftRectToAnnotationTopLeftSpace() {
        // Vision top-left region: x=0.1, y=0.75, w=0.3, h=0.15 (maxY=0.9 -> top y=0.1)
        let topLeft = AnnotationSpace.fromVision(CGRect(x: 0.1, y: 0.75, width: 0.3, height: 0.15))
        assertRect(topLeft, CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.15))

        // Vision bottom-right region: x=0.6, y=0.05, w=0.3, h=0.1 (maxY=0.15 -> top y=0.85)
        let bottomRight = AnnotationSpace.fromVision(CGRect(x: 0.6, y: 0.05, width: 0.3, height: 0.1))
        assertRect(bottomRight, CGRect(x: 0.6, y: 0.85, width: 0.3, height: 0.1))

        // Vision centered region stays centered.
        let center = AnnotationSpace.fromVision(CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))
        assertRect(center, CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))
    }

    func testFromVisionAppliesPaddingAndClampsToArea() {
        let padded = AnnotationSpace.fromVision(
            CGRect(x: 0.2, y: 0.5, width: 0.2, height: 0.1),
            padding: CGSize(width: 0.01, height: 0.02)
        )
        // Flipped y = 1 - 0.6 = 0.4; padded -> (0.19, 0.38, 0.22, 0.14)
        assertRect(padded, CGRect(x: 0.19, y: 0.38, width: 0.22, height: 0.14))

        // Near top-left corner clamps to 0...1.
        let clamped = AnnotationSpace.fromVision(
            CGRect(x: 0.005, y: 0.95, width: 0.1, height: 0.045),
            padding: CGSize(width: 0.02, height: 0.02)
        )
        // Flipped = (0.005, 0.005, 0.1, 0.045); padded = (-0.015, -0.015, 0.14, 0.085)
        // Clamped to unit = (0, 0, 0.125, 0.07)
        assertRect(clamped, CGRect(x: 0, y: 0, width: 0.125, height: 0.07))

        // Completely outside crop returns null/empty.
        let outside = AnnotationSpace.fromVision(
            CGRect(x: 0.0, y: 0.9, width: 0.1, height: 0.1),
            within: CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
        )
        XCTAssertTrue(outside.isEmpty)
    }

    // MARK: - Vision sub-rect integration

    private func renderedImage(lines: [String]) -> CGImage {
        let width = 1200
        let lineHeight = 100
        let height = lineHeight * max(lines.count, 1) + 80
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        for (index, line) in lines.enumerated() {
            (line as NSString).draw(
                at: CGPoint(x: 40, y: height - 40 - lineHeight * (index + 1)),
                withAttributes: [.font: NSFont.systemFont(ofSize: 48), .foregroundColor: NSColor.black]
            )
        }
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()!
    }

    func testVisionDetectorBlursOnlySensitiveSubstringNotWholeLine() async throws {
        let probe = renderedImage(lines: ["Probe 123"])
        do {
            _ = try await SensitiveRegionDetector.detect(in: probe)
        } catch {
            throw XCTSkip("Vision detection is unavailable here: \(error)")
        }

        let image = renderedImage(lines: [
            "Public heading:           user@example.com",
            "普通のテキストです"
        ])
        let regions = try await SensitiveRegionDetector.detect(in: image)

        XCTAssertEqual(regions.count, 1)
        let region = try XCTUnwrap(regions.first)
        XCTAssertEqual(region.kind, .email)
        // Top line -> top half of image (top-left origin: minY < 0.5).
        XCTAssertLessThan(region.rect.maxY, 0.55)
        // Only the email on the right half, leaving "Public heading:" unblurred.
        XCTAssertGreaterThan(region.rect.minX, 0.35)
    }

    func testVisionDetectorReturnsEmptyForBenignImage() async throws {
        let image = renderedImage(lines: ["Hello Screvia", "画面を撮影する"])
        let regions: [SensitiveRegion]
        do {
            regions = try await SensitiveRegionDetector.detect(in: image)
        } catch {
            throw XCTSkip("Vision detection is unavailable here: \(error)")
        }
        XCTAssertTrue(regions.isEmpty)
    }
}
