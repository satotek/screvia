import AppKit
import Foundation

enum SystemSettingsService {
    static func openScreenRecordingSettings() {
        openPrivacySettings(.screenRecording)
    }

    static func openAccessibilitySettings() {
        openPrivacySettings(.accessibility)
    }

    static func openPrivacySettings(_ pane: PrivacyPane) {
        guard let url = pane.settingsURL else {
            return
        }
        NSWorkspace.shared.open(url)
        PermissionGuidePanelController.shared.show(for: pane)
    }

    static func revealFolder(at url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.open(url)
    }
}
