import AppKit
import SwiftUI
import PrismWire

private struct PrismAccentColorKey: EnvironmentKey {
    static let defaultValue: Color = .accentColor
}

public extension EnvironmentValues {
    /// Active global accent color across all Prism windows, sheets, canvases, and the floating dropzone.
    var prismAccentColor: Color {
        get { self[PrismAccentColorKey.self] }
        set { self[PrismAccentColorKey.self] = newValue }
    }
}

public struct PrismAccentPreset: Identifiable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let swatch: Color

    public init(id: String, title: String, swatch: Color) {
        self.id = id
        self.title = title
        self.swatch = swatch
    }
}

public enum PrismPalette {
    public static let downloading = Color(red: 0.16, green: 0.52, blue: 0.96)
    public static let completed = Color(red: 0.18, green: 0.68, blue: 0.44)
    public static let paused = Color(red: 0.86, green: 0.58, blue: 0.18)
    public static let processing = Color(red: 0.46, green: 0.40, blue: 0.88)
    public static let failed = Color(red: 0.86, green: 0.28, blue: 0.30)
    public static let queued = Color.secondary

    public static let accentPresets: [PrismAccentPreset] = [
        PrismAccentPreset(id: "system", title: "跟随系统", swatch: .accentColor),
        PrismAccentPreset(id: "blue", title: "棱镜蓝", swatch: downloading),
        PrismAccentPreset(id: "indigo", title: "深空靛紫", swatch: .indigo),
        PrismAccentPreset(id: "teal", title: "青碧色", swatch: .teal),
        PrismAccentPreset(id: "green", title: "翡翠绿", swatch: completed),
        PrismAccentPreset(id: "orange", title: "琥珀橙", swatch: .orange),
        PrismAccentPreset(id: "pink", title: "樱花粉", swatch: .pink),
    ]

    public static func statusColor(_ status: DownloadStatus, accent: Color = downloading) -> Color {
        switch status {
        case .downloading, .connecting:
            return accent
        case .completed:
            return completed
        case .paused, .idle:
            return paused
        case .processing, .retrying:
            return processing
        case .failed:
            return failed
        case .queued:
            return queued
        }
    }

    public static func statusIcon(_ status: DownloadStatus) -> String {
        switch status {
        case .idle: return "clock"
        case .queued: return "text.line.first.and.arrowtriangle.forward"
        case .connecting: return "antenna.radiowaves.left.and.right"
        case .downloading: return "arrow.down.circle.fill"
        case .retrying: return "arrow.clockwise.circle.fill"
        case .paused: return "pause.circle.fill"
        case .processing: return "wand.and.sparkles"
        case .completed: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }

    public static func categoryIcon(categoryId: String, kind: ItemKind = .http, fileName: String = "") -> String {
        if kind == .torrent { return "point.3.connected.trianglepath.dotted" }
        if kind == .video || kind == .hls || kind == .dash { return "film.stack" }

        switch categoryId {
        case "video": return "play.rectangle"
        case "music", "audio": return "waveform"
        case "compressed", "archive": return "doc.zipper"
        case "documents": return "doc.richtext"
        case "programs": return "shippingbox"
        case "images": return "photo"
        default: break
        }

        let lower = fileName.lowercased()
        if lower.hasSuffix(".dmg") || lower.hasSuffix(".pkg") || lower.hasSuffix(".iso") {
            return "opticaldiscdrive"
        } else if lower.hasSuffix(".pdf") {
            return "doc.text"
        } else if lower.hasSuffix(".zip") || lower.hasSuffix(".7z") || lower.hasSuffix(".rar") || lower.hasSuffix(".tar.gz") {
            return "doc.zipper"
        } else if lower.hasSuffix(".mp4") || lower.hasSuffix(".mkv") || lower.hasSuffix(".mov") || lower.hasSuffix(".webm") {
            return "film"
        } else if lower.hasSuffix(".mp3") || lower.hasSuffix(".flac") || lower.hasSuffix(".m4a") || lower.hasSuffix(".wav") {
            return "music.note"
        } else if lower.hasSuffix(".gguf") || lower.hasSuffix(".safetensors") {
            return "cpu"
        }
        return "doc"
    }

    public static func colorFromHex(_ hex: String) -> Color? {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") { cleaned.removeFirst() }
        guard cleaned.count == 6, let val = UInt64(cleaned, radix: 16) else { return nil }
        let r = Double((val >> 16) & 0xFF) / 255.0
        let g = Double((val >> 8) & 0xFF) / 255.0
        let b = Double(val & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }

    public static func hexString(from color: Color) -> String? {
        guard let ns = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        let r = Int((ns.redComponent * 255.0).rounded())
        let g = Int((ns.greenComponent * 255.0).rounded())
        let b = Int((ns.blueComponent * 255.0).rounded())
        return String(format: "#%02x%02x%02x", max(0, min(255, r)), max(0, min(255, g)), max(0, min(255, b)))
    }

    /// Returns a tint override for SwiftUI `.tint(...)`, or `nil` when following the macOS system accent color.
    public static func tintOverride(for appearance: AppearanceSettings) -> Color? {
        switch appearance.accent.lowercased() {
        case "system", "":
            return nil
        case "blue", "prism":
            return downloading
        case "indigo", "purple":
            return Color.indigo
        case "teal", "cyan":
            return Color.teal
        case "green", "emerald":
            return completed
        case "orange", "amber":
            return Color.orange
        case "pink", "rose":
            return Color.pink
        case "custom":
            return colorFromHex(appearance.customAccent)
        default:
            return colorFromHex(appearance.accent)
        }
    }

    /// Always returns a concrete `Color` suitable for foregrounds, canvases, and gradients.
    public static func resolvedAccent(for appearance: AppearanceSettings) -> Color {
        tintOverride(for: appearance) ?? .accentColor
    }

    public static func colorScheme(for theme: String) -> ColorScheme? {
        switch theme {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    public static func accentColor(named name: String) -> Color? {
        var fake = AppearanceSettings()
        fake.accent = name
        return tintOverride(for: fake)
    }
}

private struct PrismThemedModifier: ViewModifier {
    let appearance: AppearanceSettings

    func body(content: Content) -> some View {
        let tint = PrismPalette.tintOverride(for: appearance)
        let resolved = PrismPalette.resolvedAccent(for: appearance)

        // macOS Light/Dark/System appearance is driven authoritatively by `NSApp.appearance`
        // in `PrismAppDelegate.applyGlobalAppAppearance` so AppKit NSScroller, titlebars,
        // Liquid Glass sidebars, and SwiftUI views never fall out of sync.
        content
            .tint(tint)
            .environment(\.prismAccentColor, resolved)
            .environment(\.prismLightweightMode, appearance.lightweight)
    }
}

public extension View {
    /// Applies global accent tint, custom accent environment key, lightweight mode, and Light/Dark scheme uniformly.
    func prismThemed(appearance: AppearanceSettings) -> some View {
        modifier(PrismThemedModifier(appearance: appearance))
    }
}

public struct PrismStatusPill: View {
    public let status: DownloadStatus
    public let detail: String?
    @Environment(\.prismAccentColor) private var accentColor
    @Environment(\.backgroundProminence) private var backgroundProminence

    public init(status: DownloadStatus, detail: String? = nil) {
        self.status = status
        self.detail = detail
    }

    public var body: some View {
        let isProminent = backgroundProminence == .increased
        let color = PrismPalette.statusColor(status, accent: accentColor)
        HStack(spacing: 4) {
            Image(systemName: PrismPalette.statusIcon(status))
                .font(.caption.weight(.semibold))
            Text(detail?.isEmpty == false ? detail! : status.localizedTitle)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
        }
        .foregroundStyle(isProminent ? Color.white : color)
        .padding(.horizontal, 9)
        .padding(.vertical, 3.5)
        .background(isProminent ? Color.white.opacity(0.22) : color.opacity(0.14), in: Capsule())
    }
}
