import AppKit

/// Screvia's own mark, the app icon's two sheets as a one-colour glyph.
enum ScreviaMark {
    /// The status bar glyph, also used as the capture hub's heading mark.
    ///
    /// A vector PDF rather than an SF Symbol, so the menu bar carries Screvia's
    /// own mark instead of one shared with every other capture tool. Template
    /// mode has to be set explicitly here — SF Symbols get it for free, bundled
    /// images do not, and without it the glyph goes solid black in dark mode.
    static func image() -> NSImage? {
        // Deliberately not Bundle.module: SwiftPM's generated accessor calls
        // fatalError when the resource bundle is missing, which would turn a
        // missing icon into a launch crash. ScreviaBundle finds the bundle
        // and asks it for the file, rather than guessing a path inside it:
        // the bundle keeps its files in Contents/Resources, and a guessed
        // path without Contents left the menu bar on the fallback symbol.
        if let url = ScreviaBundle.resources.url(forResource: "MenuBarIcon", withExtension: "pdf"),
           let image = NSImage(contentsOf: url) {
            image.isTemplate = true
            image.accessibilityDescription = "Screvia"
            return image
        }

        Log.ui.error("MenuBarIcon.pdf missing from the bundle; falling back to an SF Symbol")
        return NSImage(
            systemSymbolName: "camera.viewfinder",
            accessibilityDescription: "Screvia"
        )
    }
}
