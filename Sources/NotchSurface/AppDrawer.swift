// SPDX-License-Identifier: MIT
import AppKit
import NotchCore
import NotchTheme
import SwiftUI

/// Every app in the notch as a grid, like Launchpad: the ones in the tab row, the ones kept in the
/// drawer only, and those turned off, dimmed. A click opens one, turning it on first if it was off,
/// and the grid button in the header comes back here. The last tile edits the tab row in place
/// (`TabEditor`) and turns into Done; a right-click puts an app on the row or keeps it in the drawer.
/// A small notch gets smaller tiles, so every app fits without scrolling; they scroll only if even
/// those don't fit.
struct AppDrawer: View {
    let preferences: NotchPreferences
    /// The app open under the drawer, lit.
    let current: FeatureID
    /// Editing the tab row; nil outside edit mode.
    var editor: TabEditor?
    let open: (FeatureID) -> Void
    /// Starts editing, or ends it.
    let edit: () -> Void

    @State private var query = ""
    @AppStorage("launcher.list") private var listMode = false

    private var matches: [FeatureID] {
        if editor != nil { return preferences.tabOrder }
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return preferences.tabOrder.filter {
            term.isEmpty || $0.title.localizedCaseInsensitiveContains(term)
                || ($0 == .media && "music".localizedCaseInsensitiveContains(term))
                || ($0 == .shelf && "files".localizedCaseInsensitiveContains(term))
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            if editor == nil {
                HStack(spacing: 8) {
                    ThemeSymbol("magnifyingglass").foregroundStyle(.themeSecondary)
                    TextField("Find an app", text: $query)
                        .textFieldStyle(.plain)
                        .onSubmit { if let first = matches.first { open(first) } }
                    if !query.isEmpty {
                        Button { query = "" } label: { ThemeSymbol("xmark.circle.fill") }
                            .accessibilityLabel("Clear search")
                    }
                    Button { listMode.toggle() } label: {
                        ThemeSymbol(listMode ? "square.grid.2x2" : "list.bullet")
                    }
                    .help(listMode ? "Grid view" : "List view")
                    Button("Edit", action: edit)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(.themeAccent.opacity(0.16), in: Capsule())
                }
                .buttonStyle(.plain)
                .themeFont(.body, size: 12, weight: .medium)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .themePlatter(0.08, in: RoundedRectangle(cornerRadius: 10))
            }
            if matches.isEmpty && editor == nil {
                Text("No matching apps").foregroundStyle(.themeSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if listMode && editor == nil {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(matches, id: \.self) { app in
                            Button { open(app) } label: {
                                HStack(spacing: 10) {
                                    AppIcon(feature: app, lit: app == current, compact: true)
                                    Text(app.title).themeFont(.body, size: 13, weight: .medium)
                                    Spacer()
                                    Text(!preferences.isEnabled(app) ? "Off" :
                                        preferences.rowTabs.contains(app) ? "Favourite" : "")
                                        .themeFont(.body, size: 11).foregroundStyle(.themeSecondary)
                                    ThemeSymbol("chevron.right").themeFont(.body, size: 10)
                                }
                                .padding(.horizontal, 10).padding(.vertical, 7)
                                .themePlatter(app == current ? 0.14 : 0.05, in: RoundedRectangle(cornerRadius: 9))
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                }
            } else {
                launcher
            }
        }
    }

    private var launcher: some View {
        ViewThatFits(in: .vertical) {
            grid(compact: false)
            grid(compact: true)
            ScrollView(.vertical) { grid(compact: true) }
                .scrollIndicators(.never)
        }
    }

    private func grid(compact: Bool) -> some View {
        let apps = matches
        let width: CGFloat = compact ? 58 : 72
        return LazyVGrid(
            columns: [GridItem(.adaptive(minimum: width, maximum: width), spacing: compact ? 2 : 6)],
            spacing: compact ? 6 : 10
        ) {
            ForEach(Array(apps.enumerated()), id: \.element) { index, feature in
                Group {
                    if let editor, !preferences.rowTabs.contains(feature) {
                        EditingTile(editor: editor, feature: feature, compact: compact)
                    } else {
                        tile(feature, compact: compact)
                    }
                }
                .modifier(Entrance(order: index))
            }
            if editor != nil { editTile(compact: compact).modifier(Entrance(order: apps.count)) }
        }
        .padding(.vertical, 2)
        // A tab dragged down from the row lights the grid it would drop into.
        .themePlatter(editor?.hiding == true ? 0.08 : 0, in: RoundedRectangle(cornerRadius: 14))
        .animation(.easeOut(duration: 0.15), value: editor?.hiding)
    }

    private func tile(_ feature: FeatureID, compact: Bool) -> some View {
        let off = !preferences.isEnabled(feature)
        let inRow = preferences.rowTabs.contains(feature)
        return DrawerTile(title: feature.title, compact: compact, dimmed: off) { hovering in
            AppIcon(feature: feature, lit: feature == current, hovering: hovering, compact: compact)
        } action: {
            open(feature)
        }
        .allowsHitTesting(editor == nil)  // while editing, the row's own tabs move it
        .help(off ? "Turn \(feature.title) on and open it" : "Open \(feature.title)")
        .accessibilityLabel(off ? "\(feature.title), off" : feature.title)
        .accessibilityAddTraits(feature == current ? .isSelected : [])
        .contextMenu {
            if inRow {
                Button("Keep in the Drawer Only") { preferences.moveToDrawer(feature) }
                    .disabled(preferences.rowTabs.count <= 1)  // the row keeps at least one tab
            } else {
                Button(off ? "Turn On and Add to the Row" : "Add to the Row") {
                    preferences.place(feature, at: preferences.rowTabs.count)
                }
            }
        }
    }

    /// Edit, or Done while editing, solid then: the tile clicked to start is the one that ends it.
    private func editTile(compact: Bool) -> some View {
        let editing = editor != nil
        return DrawerTile(title: editing ? "Done" : "Edit", compact: compact, dimmed: false) { hovering in
            let shape = RoundedRectangle(cornerRadius: compact ? 10 : 13, style: .continuous)
            ThemeIcon(editing ? .done : .edit, size: compact ? 18 : 21)
                .frame(width: compact ? 36 : 42, height: compact ? 36 : 42)
                .themePlatter(editing ? 0.24 : hovering ? 0.1 : 0, in: shape)
                .overlay(
                    shape.strokeBorder(
                        .themeInk.opacity(editing ? 0.55 : 0.35),
                        style: StrokeStyle(lineWidth: 1, dash: editing ? [] : [3, 2.5])))
        } action: {
            edit()
        }
        .help(editing ? "Done editing tabs" : "Arrange the tab row")
        .accessibilityLabel(editing ? "Done editing tabs" : "Edit the tab row")
    }
}

/// An app's symbol on a rounded plate, as the drawer and the editor's tray show it: lit for the
/// open app, a little brighter under the pointer.
struct AppIcon: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(NotchPreferences.launcherStyleKey) private var style = "theme"
    @Environment(\.theme) private var theme
    @Environment(\.colorSchemeContrast) private var contrast

    private var hasColour: Bool {
        contrast != .increased && (style == "colour" || (style == "theme" && theme.id == "midnight"))
    }

    private var tint: Color {
        let ink = theme.color(.ink)
        guard hasColour else { return ink }
        let base: Color
        switch feature {
        case .home: base = .purple
        case .media: base = .pink
        case .sound: base = .cyan
        case .shelf: base = .blue
        case .clipboard: base = .indigo
        case .calendar: base = .red
        case .tasks: base = .green
        case .notes: base = .yellow
        case .shortcuts: base = .purple
        case .timer: base = .orange
        case .network: base = .cyan
        case .mirror: base = .gray
        case .prompter: base = .blue
        case .usage: base = .mint
        case .agents: base = .teal
        }
        // Keep coloured glyphs readable against both Paper and the dark themes.
        let fraction = theme.appearance.colorScheme == .light ? 0.42 : 0.32
        let source = NSColor(base).usingColorSpace(.sRGB)
        let target = NSColor(ink).usingColorSpace(.sRGB)
        guard let source, let target, let mixed = source.blended(withFraction: fraction, of: target) else {
            return ink
        }
        return Color(nsColor: mixed)
    }

    let feature: FeatureID
    var lit = false
    var hovering = false
    var compact = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: compact ? 10 : 13, style: .continuous)
        ThemeIcon(feature, size: compact ? 21 : 25)
            .foregroundStyle(hasColour && theme.appearance == .dark ? Color.white : tint)
            .shadow(color: hasColour ? .black.opacity(0.20) : .clear, radius: 1, y: 1)
            .frame(width: compact ? 36 : 42, height: compact ? 36 : 42)
            .themePlatter(lit ? 0.16 : hovering ? 0.14 : style == "minimal" ? 0 : 0.07, in: shape)
            .background {
                if hasColour {
                    let dark = theme.appearance == .dark
                    shape.fill(LinearGradient(
                        colors: [tint.opacity(dark ? 0.94 : 0.09), tint.opacity(dark ? 0.42 : 0.26)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                    if dark {
                        shape.fill(LinearGradient(colors: [.black.opacity(0.05), .black.opacity(0.34)],
                                                  startPoint: .top, endPoint: .bottom))
                    }
                    shape.strokeBorder(LinearGradient(
                        colors: [Color.white.opacity(0.48), .clear, tint.opacity(0.6)],
                        startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                }
            }
            .overlay {
                if style != "minimal" || hovering {
                    shape.strokeBorder(.themeInk.opacity(hovering ? 0.28 : 0.1), lineWidth: 0.5)
                }
            }
            .overlay {
                if lit { shape.inset(by: -2).stroke(.themeAccent, lineWidth: 1.5) }
            }
            .scaleEffect(hovering && !reduceMotion ? 1.06 : 1)
            .offset(y: hovering && !reduceMotion ? -1 : 0)
    }
}

/// A drawer tile: an icon over its name, which springs down a little when pressed.
private struct DrawerTile<Icon: View>: View {
    let title: String
    let compact: Bool
    let dimmed: Bool
    @ViewBuilder let icon: (_ hovering: Bool) -> Icon
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            TileLabel(title: title, compact: compact, hovering: hovering) { icon(hovering) }
                .opacity(dimmed ? 0.72 : 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(TilePress())
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// A tile's face, in the drawer and while editing there: an icon over its name.
struct TileLabel<Icon: View>: View {
    let title: String
    let compact: Bool
    var hovering = false
    @ViewBuilder let icon: Icon

    var body: some View {
        VStack(spacing: compact ? 3 : 4) {
            icon
            Text(title)
                .themeFont(.body, size: compact ? 10.5 : 11.5, weight: .medium)
                .minimumScaleFactor(0.8)
                .foregroundStyle(.themeInk.opacity(hovering ? 1 : 0.86))
                .lineLimit(1)
        }
        .frame(width: compact ? 58 : 72)
    }
}

private struct TilePress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Tiles pop in one after another when the drawer opens, the way Launchpad's icons arrive.
private struct Entrance: ViewModifier {
    let order: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(shown || reduceMotion ? 1 : 0.96)
            .opacity(shown ? 1 : 0)
            .onAppear {
                let pop: Animation? =
                    reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.9).delay(Double(min(order, 8)) * 0.008)
                withAnimation(pop) { shown = true }
            }
    }
}
