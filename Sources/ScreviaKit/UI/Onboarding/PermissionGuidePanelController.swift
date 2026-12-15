import AppKit
import ApplicationServices
import SwiftUI

enum PrivacyPane {
    case screenRecording
    case accessibility

    var settingsURL: URL? {
        let anchor = switch self {
        case .screenRecording: "Privacy_ScreenCapture"
        case .accessibility: "Privacy_Accessibility"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")
    }

    var isGranted: Bool {
        switch self {
        case .screenRecording: ScreenRecordingPermission.isGranted
        case .accessibility: AXIsProcessTrusted()
        }
    }
}

/// Floats over System Settings while a privacy pane is open, holding an icon
/// of this very app to drag into the list. The list only accepts an app by
/// its bundle, and dragging the running copy is what guarantees the grant
/// lands on the build the user is actually using, not a stale copy elsewhere.
final class PermissionGuidePanelController {
    static let shared = PermissionGuidePanelController()

    private static let settingsBundleID = "com.apple.systempreferences"
    /// System Settings can take a moment to launch and draw its window.
    private static let windowWaitLimit: Duration = .seconds(10)
    /// The privacy list's +/− bar and the window margin below it.
    private static let bottomBarClearance: CGFloat = 56

    private var panel: NSPanel?
    private var pane: PrivacyPane?
    private var timer: Timer?
    private var shownAt = ContinuousClock.now
    private var hasSeenSettingsWindow = false

    func show(for pane: PrivacyPane) {
        close()
        guard !pane.isGranted else {
            return
        }

        let hosting = NSHostingView(
            rootView: PermissionGuideView(
                appIcon: NSWorkspace.shared.icon(forFile: Bundle.main.bundleURL.path(percentEncoded: false)),
                appURL: Bundle.main.bundleURL,
                onRelaunch: pane == .screenRecording ? { ScreenRecordingPermission.relaunch() } : nil,
                onClose: { [weak self] in self?.close() }
            )
            .screviaAccented()
        )
        hosting.sizingOptions = []
        let size = hosting.fittingSize

        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // ScreviaSurface draws its own shadow inside the transparent margin.
        panel.hasShadow = false
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        panel.contentView = hosting

        self.panel = panel
        self.pane = pane
        shownAt = .now
        hasSeenSettingsWindow = false

        let timer = Timer(timeInterval: 0.2, repeats: true) { _ in
            MainActor.assumeIsolated { [weak self] in
                self?.follow()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        follow()
    }

    func close() {
        timer?.invalidate()
        timer = nil
        panel?.orderOut(nil)
        panel = nil
        pane = nil
    }

    /// Polled rather than observed: System Settings posts nothing we can
    /// subscribe to when its window moves.
    private func follow() {
        guard let panel, let pane else {
            return
        }

        // Accessibility, unlike Screen Recording, is re-read live, so the
        // guide can leave on its own once the switch is on.
        if pane == .accessibility, pane.isGranted {
            close()
            return
        }

        guard let settingsFrame = Self.settingsWindowFrame() else {
            if hasSeenSettingsWindow || ContinuousClock.now - shownAt > Self.windowWaitLimit {
                close()
            } else {
                panel.orderOut(nil)
            }
            return
        }
        hasSeenSettingsWindow = true

        // Above every app, the panel would linger over whatever the user
        // switched to; it belongs to System Settings only.
        let settingsIsFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.settingsBundleID
        guard settingsIsFront || NSApp.isActive else {
            panel.orderOut(nil)
            return
        }

        // Sit just above the list's +/− bar, pointing up into the list, so
        // the pane's title and description stay readable.
        let size = panel.frame.size
        let insets = PermissionGuideView.shadowInsets
        let sidebarWidth = min(240, settingsFrame.width * 0.32)
        let contentMidX = settingsFrame.minX + sidebarWidth + (settingsFrame.width - sidebarWidth) / 2
        let origin = NSPoint(
            x: contentMidX - size.width / 2,
            y: settingsFrame.minY + Self.bottomBarClearance - insets.bottom
        )
        if panel.frame.origin != origin {
            panel.setFrameOrigin(origin)
        }
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
    }

    /// Window bounds and owners are readable without Screen Recording, which
    /// is exactly the permission this guide may be helping to grant.
    private static func settingsWindowFrame() -> NSRect? {
        let pids = Set(
            NSRunningApplication.runningApplications(withBundleIdentifier: settingsBundleID)
                .map(\.processIdentifier)
        )
        guard !pids.isEmpty,
              let infos = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]
        else {
            return nil
        }

        for info in infos {
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid),
                  (info[kCGWindowLayer as String] as? Int) == 0,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict),
                  bounds.width > 200, bounds.height > 200
            else {
                continue
            }
            // Quartz measures from the top of the primary display, AppKit
            // from its bottom.
            let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
            return NSRect(
                x: bounds.minX,
                y: primaryHeight - bounds.maxY,
                width: bounds.width,
                height: bounds.height
            )
        }
        return nil
    }
}

struct PermissionGuideView: View {
    @Environment(\.screviaAccent) private var accent
    /// Room around the card for ScreviaSurface's shadow, which a borderless
    /// panel would otherwise clip. The panel controller offsets by it too.
    static let shadowInsets = EdgeInsets(top: 16, leading: 28, bottom: 40, trailing: 28)

    let appIcon: NSImage
    let appURL: URL
    let onRelaunch: (() -> Void)?
    let onClose: () -> Void

    var body: some View {
        ScreviaSurface {
            HStack(alignment: .center, spacing: 14) {
                VStack(spacing: 4) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(accent)
                        .symbolEffect(.bounce, options: .repeating)

                    DraggableAppIcon(appIcon: appIcon, appURL: appURL)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.text("permissionGuide.instruction"))
                        .font(.system(size: 13, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)

                    if let onRelaunch {
                        HStack(spacing: 8) {
                            Text(L10n.text("permissionGuide.relaunchHint"))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Button(L10n.text("permission.relaunch"), action: onRelaunch)
                                .controlSize(.small)
                        }
                    }
                }

                Spacer(minLength: 0)

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                        .background(ScreviaTheme.surface, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.text("app.dismiss"))
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .padding(14)
            .frame(width: 380)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Self.shadowInsets)
    }
}

/// The app icon, sitting in a dashed slot it can be lifted out of. Hover
/// raises it and shows the open hand, so it reads as something to pick up
/// before the user has tried to drag it.
private struct DraggableAppIcon: View {
    @Environment(\.screviaAccent) private var accent
    let appIcon: NSImage
    let appURL: URL

    @State private var isHovering = false

    var body: some View {
        Image(nsImage: appIcon)
            .resizable()
            .interpolation(.high)
            .frame(width: 44, height: 44)
            .shadow(color: .black.opacity(isHovering ? 0.35 : 0), radius: 6, y: 4)
            .scaleEffect(isHovering ? 1.08 : 1)
            .offset(y: isHovering ? -2 : 0)
            .padding(6)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        accent.opacity(isHovering ? 0.9 : 0.55),
                        style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])
                    )
                    .background(
                        accent.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
            }
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .animation(.spring(duration: 0.25, bounce: 0.4), value: isHovering)
            .onHover { isHovering = $0 }
            .pointerStyle(.grabIdle)
            .onDrag {
                NSItemProvider(object: appURL as NSURL)
            }
            .help(L10n.text("permissionGuide.dragHelp"))
    }
}

#if DEBUG
#Preview("Permission guide — Screen Recording") {
    PermissionGuideView(
        appIcon: NSApplication.shared.applicationIconImage,
        appURL: Bundle.main.bundleURL,
        onRelaunch: {},
        onClose: {}
    )
}

#Preview("Permission guide — Accessibility") {
    PermissionGuideView(
        appIcon: NSApplication.shared.applicationIconImage,
        appURL: Bundle.main.bundleURL,
        onRelaunch: nil,
        onClose: {}
    )
}
#endif
