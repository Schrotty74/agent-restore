import AppKit
import SwiftUI

enum BackupTheme: String, CaseIterable {
    case system, glass, ivory, autumn

    var label: String {
        switch self {
        case .system: "System"
        case .glass: "Glass"
        case .ivory: "Elfenbein"
        case .autumn: "Herbst"
        }
    }

    func palette(isDark: Bool) -> ThemePalette? {
        switch (self, isDark) {
        case (.ivory, _):
            ThemePalette(start: 0xFFFCF4, end: 0xF5ECD9, panel: 0xFFFEFA,
                         border: 0xD9CBAE, text: 0x392E22, accent: 0x76501D)
        case (.autumn, false):
            ThemePalette(start: 0xFBECDA, end: 0xEBC3A0, panel: 0xFFF3E5,
                         border: 0xDBAB85, text: 0x41271D, accent: 0x9C3D20)
        case (.autumn, true):
            ThemePalette(start: 0x622718, end: 0x2C1615, panel: 0x4B221B,
                         border: 0x995337, text: 0xFFF0DF, accent: 0xFFB477)
        default:
            nil
        }
    }
}

struct ThemePalette {
    let start: UInt32
    let end: UInt32
    let panel: UInt32
    let border: UInt32
    let text: UInt32
    let accent: UInt32

    var ink: Color { color(text) }
    var tint: Color { color(accent) }
    var surface: Color { color(panel) }
    var outline: Color { color(border) }
    var background: LinearGradient {
        LinearGradient(colors: [color(start), color(end)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private func color(_ rgb: UInt32) -> Color {
        Color(red: Double((rgb >> 16) & 0xFF) / 255,
              green: Double((rgb >> 8) & 0xFF) / 255,
              blue: Double(rgb & 0xFF) / 255)
    }
}

struct SystemWindowBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        LinearGradient(
            colors: colorScheme == .dark
                ? [Color(red: 0.08, green: 0.13, blue: 0.23), Color(red: 0.04, green: 0.07, blue: 0.13)]
                : [Color(red: 0.93, green: 0.97, blue: 1.0), Color(red: 0.83, green: 0.91, blue: 0.97)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

struct WindowGlassBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

struct BackupWindowThemeModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let theme: BackupTheme

    private var palette: ThemePalette? { theme.palette(isDark: colorScheme == .dark) }
    private var usesGlassSurfaces: Bool { theme == .glass && !reduceTransparency }

    func body(content: Content) -> some View {
        content
            .foregroundStyle(palette?.ink ?? .primary)
            .tint(palette?.tint)
            .ivoryContentAppearance(theme)
            .background {
                if let palette {
                    palette.background.ignoresSafeArea()
                } else if usesGlassSurfaces {
                    WindowGlassBackground().ignoresSafeArea()
                } else {
                    SystemWindowBackground().ignoresSafeArea()
                }
            }
    }
}

extension View {
    func backupWindowTheme(_ theme: BackupTheme) -> some View {
        modifier(BackupWindowThemeModifier(theme: theme))
    }

    func ivoryContentAppearance(_ theme: BackupTheme) -> some View {
        self.transformEnvironment(\.colorScheme) { scheme in
            if theme == .ivory { scheme = .light }
        }
    }

    @ViewBuilder func themePanel(glass: Bool, dark: Bool, radius: CGFloat, palette: ThemePalette?) -> some View {
        if let palette {
            let shape = RoundedRectangle(cornerRadius: radius)
            self.background(palette.surface, in: shape)
                .overlay { shape.strokeBorder(palette.outline).allowsHitTesting(false) }
        } else if glass {
            if #available(macOS 26.0, *) {
                self.glassEffect(.regular, in: .rect(cornerRadius: radius))
            } else {
                self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius))
            }
        } else {
            self.background(dark ? Color.white.opacity(0.07) : Color.white.opacity(0.72), in: RoundedRectangle(cornerRadius: radius))
        }
    }

    @ViewBuilder func themeIcon(palette: ThemePalette?, solid: Bool) -> some View {
        if let palette {
            self.background(palette.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        } else if solid {
            self.background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        } else if #available(macOS 26.0, *) {
            self.glassEffect(.regular.tint(.cyan.opacity(0.16)), in: .rect(cornerRadius: 14))
        } else {
            self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
        }
    }

    func nativeRestoreGlass() -> some View {
        modifier(NativeRestoreGlass())
    }
}

struct NativeRestoreGlass: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceTransparency {
            content.buttonStyle(.bordered).buttonBorderShape(.capsule)
        } else if #available(macOS 27.0, *), !reduceMotion {
            content.buttonStyle(.glass(.regular.interactive()))
        } else if #available(macOS 26.0, *) {
            content.buttonStyle(.glass)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

struct ActionButton: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let title: String
    let systemImage: String
    let action: () -> Void

    init(_ title: String, systemImage: String, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.action = action
    }

    private var iconButton: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage).labelStyle(.iconOnly)
        }
    }

    var body: some View {
        if reduceTransparency {
            iconButton.buttonStyle(.borderless)
        } else if #available(macOS 27.0, *) {
            InteractiveGlassButton(title: title, systemImage: systemImage, tint: nil, iconOnly: true, action: action)
        } else if #available(macOS 26.0, *) {
            iconButton.buttonStyle(.glass).buttonBorderShape(.capsule)
        } else {
            iconButton.buttonStyle(.bordered)
        }
    }
}

struct ActionMenuEntry {
    let title: String
    var selected = false
    let action: () -> Void
}

struct ActionMenu: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let title: String
    var accessibilityLabel: String? = nil
    let entries: [ActionMenuEntry]

    var body: some View {
        if #available(macOS 27.0, *), !reduceTransparency {
            InteractiveGlassButton(title: title, systemImage: nil, tint: nil,
                                   accessibilityTitle: accessibilityLabel,
                                   menuEntries: entries, action: {})
        } else {
            Menu {
                ForEach(entries.indices, id: \.self) { index in
                    let entry = entries[index]
                    Button(action: entry.action) {
                        if entry.selected {
                            Label(entry.title, systemImage: "checkmark")
                        } else {
                            Text(entry.title)
                        }
                    }
                }
            } label: {
                Text(title)
            }
            .menuStyle(.button)
            .accessibilityLabel(accessibilityLabel ?? title)
        }
    }
}

@available(macOS 27.0, *)
struct InteractiveGlassButton: NSViewRepresentable {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    let title: String
    let systemImage: String?
    let tint: Color?
    var iconOnly = false
    var detail: String? = nil
    var folderLabel: AnyView? = nil
    var accessibilityTitle: String? = nil
    var menuEntries: [ActionMenuEntry] = []
    let action: () -> Void

    final class Coordinator: NSObject {
        var action: () -> Void
        var entries: [ActionMenuEntry] = []
        init(action: @escaping () -> Void) { self.action = action }
        @objc func activate(_ button: NSButton) {
            if entries.isEmpty {
                action()
            } else {
                presentMenu(from: button)
            }
        }
        func presentMenu(from view: NSView) {
            let menu = NSMenu()
            for (index, entry) in entries.enumerated() {
                let item = NSMenuItem(title: entry.title, action: #selector(selectEntry(_:)), keyEquivalent: "")
                item.target = self
                item.tag = index
                item.state = entry.selected ? .on : .off
                menu.addItem(item)
            }
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.bounds.minY), in: view)
        }
        @objc private func selectEntry(_ item: NSMenuItem) {
            guard entries.indices.contains(item.tag) else { return }
            entries[item.tag].action()
        }
    }

    final class FolderLabelView: NSHostingView<AnyView> {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    final class GlassView: NSGlassEffectView {
        let buttonContainer = NSView()
        let button = NSButton()
        var folderLabelView: FolderLabelView?

        override func layout() {
            super.layout()
            if cornerRadius != bounds.height / 2 { cornerRadius = bounds.height / 2 }
            if contentView === buttonContainer {
                buttonContainer.frame = buttonContainer.superview?.bounds ?? bounds
                button.frame = buttonContainer.bounds
                folderLabelView?.frame = buttonContainer.bounds
            } else {
                button.frame = button.superview?.bounds ?? bounds
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    func makeNSView(context: Context) -> GlassView {
        let view = GlassView()
        view.button.setButtonType(.momentaryPushIn)
        view.button.isBordered = false
        view.button.imagePosition = .imageLeading
        view.button.imageHugsTitle = true
        view.button.lineBreakMode = .byTruncatingTail
        view.button.target = context.coordinator
        view.button.action = #selector(Coordinator.activate(_:))
        if folderLabel != nil || iconOnly {
            view.buttonContainer.addSubview(view.button)
            if let folderLabel {
                let labelView = FolderLabelView(rootView: folderLabel)
                view.buttonContainer.addSubview(labelView)
                view.folderLabelView = labelView
            }
            view.contentView = view.buttonContainer
        } else {
            view.contentView = view.button
        }
        return view
    }

    func updateNSView(_ view: GlassView, context: Context) {
        context.coordinator.action = action
        context.coordinator.entries = menuEntries
        let label = accessibilityTitle ?? title
        view.button.font = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        view.button.imagePosition = iconOnly ? .imageOnly : .imageLeading
        view.button.setAccessibilityLabel(label)
        view.button.setAccessibilityValue(detail ?? (accessibilityTitle == nil ? nil : title))
        if let folderLabel {
            view.folderLabelView?.rootView = AnyView(folderLabel.opacity(isEnabled ? 1 : 0.42))
            view.button.title = ""
        } else if iconOnly {
            view.button.title = ""
        } else {
            view.button.title = menuEntries.isEmpty ? title : title + "  ⌄"
        }
        view.button.image = folderLabel == nil
            ? systemImage.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
            : nil
        view.button.isEnabled = isEnabled
        view.tintColor = tint.map { NSColor($0).withAlphaComponent(0.38) }
        view.effectIsInteractive = isEnabled && !reduceMotion
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: GlassView, context: Context) -> CGSize? {
        let size = nsView.button.intrinsicContentSize
        if let label = nsView.folderLabelView {
            return CGSize(width: proposal.width.flatMap { $0.isFinite ? max(0, $0) : nil } ?? label.fittingSize.width,
                          height: 60)
        }
        if iconOnly {
            let side = max(34, size.width, size.height)
            return CGSize(width: side, height: side)
        }
        return CGSize(width: size.width + (systemImage == nil ? 24 : 36),
                      height: max(size.height, systemImage == nil ? 24 : 32))
    }
}
