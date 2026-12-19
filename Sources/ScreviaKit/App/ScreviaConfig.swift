import Foundation

/// A JSON configuration file that overlays Screvia's stored preferences.
///
/// Declarative configuration managers (Nix / Home Manager and friends)
/// write this file; Screvia applies it over UserDefaults at every launch,
/// so the keys it names win over values changed in Settings. See
/// docs/configuration.md.
enum ScreviaConfig {
    /// Where the configuration file is looked for, in order:
    /// `$SCREVIA_CONFIG_FILE`, then `$XDG_CONFIG_HOME/screvia/config.json`,
    /// then `~/.config/screvia/config.json`.
    static func searchPath(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        if let envPath = environment["SCREVIA_CONFIG_FILE"], !envPath.isEmpty {
            let expanded = NSString(string: envPath).expandingTildeInPath
            if expanded.hasPrefix("/") {
                return URL(fileURLWithPath: expanded)
            }
            return homeDirectory.appendingPathComponent(expanded)
        }
        let configHome = environment["XDG_CONFIG_HOME"]
            .flatMap { $0.hasPrefix("/") ? $0 : nil }
            ?? homeDirectory.appendingPathComponent(".config").path
        return URL(fileURLWithPath: configHome)
            .appendingPathComponent("screvia/config.json")
    }

    /// The configuration file's values, or empty when there is no usable
    /// file. A missing file is the normal case, so only unreadable or
    /// malformed files are logged.
    static func load(from url: URL) -> [String: Any] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        guard let object = try? JSONSerialization.jsonObject(with: data),
            let dictionary = object as? [String: Any]
        else {
            Log.app.warning("Configuration file is not a JSON object; ignoring it")
            return [:]
        }
        return dictionary
    }

    static func loadFromSearchPath(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [String: Any] {
        load(from: searchPath(environment: environment, homeDirectory: homeDirectory))
    }

    /// Writes the configuration's known keys into `defaults`, so every
    /// reader (ScreviaSettings, the accent roots, ...) sees the same
    /// values. Unknown keys and values of the wrong type are ignored.
    /// The file-name counter is Screvia's own state and is never taken
    /// from the file.
    static func apply(_ configuration: [String: Any], to defaults: UserDefaults) {
        applyKeys(stringKeys, configuration: configuration, to: defaults) { $0 as? String }
        applyKeys(boolKeys, configuration: configuration, to: defaults) { $0 as? Bool }
        applyKeys(doubleKeys, configuration: configuration, to: defaults) {
            ($0 as? NSNumber)?.doubleValue
        }
        applyKeys(intKeys, configuration: configuration, to: defaults) {
            ($0 as? NSNumber)?.intValue
        }
        applyAnnotationStyle(configuration, to: defaults)
    }

    private static func applyKeys<T>(
        _ keys: [String],
        configuration: [String: Any],
        to defaults: UserDefaults,
        cast: (Any) -> T?
    ) {
        for key in keys {
            guard let raw = configuration[key] else { continue }
            guard let value = cast(raw) else {
                Log.app.warning(
                    "Ignoring configuration key \(key, privacy: .public) with an unexpected type"
                )
                continue
            }
            defaults.set(value, forKey: key)
        }
    }

    private static func applyAnnotationStyle(
        _ configuration: [String: Any],
        to defaults: UserDefaults
    ) {
        let key = ScreviaSettings.Key.annotationStyle
        guard let raw = configuration[key] else { return }
        guard let object = raw as? [String: Any],
            let data = try? JSONSerialization.data(withJSONObject: object),
            (try? JSONDecoder().decode(AnnotationStyle.self, from: data)) != nil
        else {
            Log.app.warning(
                "Ignoring configuration key \(key, privacy: .public) with an unexpected type"
            )
            return
        }
        defaults.set(data, forKey: key)
    }

    private static let stringKeys = [
        ScreviaSettings.Key.saveDirectoryPath,
        ScreviaSettings.Key.imageFormat,
        ScreviaSettings.Key.thumbnailPosition,
        ScreviaSettings.Key.backgroundStyle,
        ScreviaSettings.Key.colorCodeFormat,
        ScreviaSettings.Key.fileNameTemplate,
        ScreviaSettings.Key.accentChoice,
        ScreviaSettings.Key.selectionDimming,
        ScreviaSettings.Key.textLanguage,
    ]

    private static let boolKeys = [
        ScreviaSettings.Key.copyToClipboard,
        ScreviaSettings.Key.showThumbnail,
        ScreviaSettings.Key.playSound,
        ScreviaSettings.Key.includeWindowShadow,
        ScreviaSettings.Key.shadowEnabled,
        ScreviaSettings.Key.saveToFile,
        ScreviaSettings.Key.openEditorAfterCapture,
        ScreviaSettings.Key.includeCursor,
        ScreviaSettings.Key.downscaleRetina,
        ScreviaSettings.Key.hideDesktopIcons,
        ScreviaSettings.Key.showsLoupe,
        ScreviaSettings.Key.snapToElements,
        ScreviaSettings.Key.usesSystemAreaSelection,
        ScreviaSettings.Key.showsRecordingIndicator,
        ScreviaSettings.Key.textJoinLines,
        ScreviaSettings.Key.showsSelectionGuides,
    ]

    private static let doubleKeys = [
        ScreviaSettings.Key.jpegQuality,
        ScreviaSettings.Key.thumbnailDuration,
        ScreviaSettings.Key.padding,
        ScreviaSettings.Key.cornerRadius,
    ]

    private static let intKeys = [
        ScreviaSettings.Key.captureDelay,
        ScreviaSettings.Key.historyLimit,
    ]
}
