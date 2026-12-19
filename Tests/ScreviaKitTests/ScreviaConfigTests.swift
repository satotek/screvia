import XCTest

@testable import ScreviaKit

@MainActor
final class ScreviaConfigTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        try await super.setUp()
        suiteName = "ScreviaConfigTests-\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        try await super.tearDown()
    }

    // MARK: - Applying configuration

    func testConfigurationOverridesStoredPreferences() {
        let settings = ScreviaSettings(
            defaults: defaults,
            configuration: [
                "playSound": true,
                "imageFormat": "jpeg",
                "captureDelay": 5,
                "jpegQuality": 0.5,
                "fileNameTemplate": "Shot-{date}",
            ]
        )

        XCTAssertTrue(settings.playSound)
        XCTAssertEqual(settings.imageFormat, .jpeg)
        XCTAssertEqual(settings.captureDelay, 5)
        XCTAssertEqual(settings.jpegQuality, 0.5)
        XCTAssertEqual(settings.fileNameTemplate, "Shot-{date}")
    }

    func testConfigurationWithWrongTypesIsIgnored() {
        let settings = ScreviaSettings(
            defaults: defaults,
            configuration: [
                "playSound": "yes",
                "imageFormat": 3,
                "captureDelay": "soon",
            ]
        )

        XCTAssertFalse(settings.playSound)
        XCTAssertEqual(settings.imageFormat, .png)
        XCTAssertEqual(settings.captureDelay, 0)
    }

    func testUnknownAndStateKeysAreIgnored() {
        let settings = ScreviaSettings(
            defaults: defaults,
            configuration: [
                "nonsense": true,
                "fileNameCounter": 99,
            ]
        )

        XCTAssertEqual(settings.fileNameCounter, 0)
    }

    func testAnnotationStyleFromConfiguration() throws {
        var style = AnnotationStyle.standard
        style.fontSize = 36
        let data = try JSONEncoder().encode(style)
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )

        let settings = ScreviaSettings(
            defaults: defaults,
            configuration: ["annotationStyle": object]
        )

        XCTAssertEqual(settings.annotationStyle.fontSize, 36)
    }

    // MARK: - Loading

    func testLoadReadsJSONObjectFromFile() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("screvia-config-\(UUID().uuidString).json")
        try Data(#"{ "playSound": true, "captureDelay": 3 }"#.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let loaded = ScreviaConfig.load(from: url)
        let settings = ScreviaSettings(defaults: defaults, configuration: loaded)

        XCTAssertTrue(settings.playSound)
        XCTAssertEqual(settings.captureDelay, 3)
    }

    func testLoadMissingFileReturnsEmpty() {
        let url = URL(fileURLWithPath: "/nonexistent/screvia/config.json")
        XCTAssertTrue(ScreviaConfig.load(from: url).isEmpty)
    }

    // MARK: - Search path

    func testSearchPathPrefersEnvironmentFile() {
        let home = URL(fileURLWithPath: "/Users/test", isDirectory: true)
        let url = ScreviaConfig.searchPath(
            environment: ["SCREVIA_CONFIG_FILE": "/tmp/custom.json"],
            homeDirectory: home
        )
        XCTAssertEqual(url.path, "/tmp/custom.json")
    }

    func testSearchPathUsesXDGConfigHome() {
        let home = URL(fileURLWithPath: "/Users/test", isDirectory: true)
        let url = ScreviaConfig.searchPath(
            environment: ["XDG_CONFIG_HOME": "/tmp/xdg"],
            homeDirectory: home
        )
        XCTAssertEqual(url.path, "/tmp/xdg/screvia/config.json")
    }

    func testSearchPathFallsBackToDotConfigUnderHome() {
        let home = URL(fileURLWithPath: "/Users/test", isDirectory: true)
        let url = ScreviaConfig.searchPath(environment: [:], homeDirectory: home)
        XCTAssertEqual(url.path, "/Users/test/.config/screvia/config.json")
    }
}
