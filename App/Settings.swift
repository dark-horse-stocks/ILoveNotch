// SPDX-License-Identifier: MIT
import AppKit
import Carbon.HIToolbox
import NotchCore
import NotchFeatures
import NotchTheme
import ServiceManagement
import SwiftUI

/// Accessory apps have no app menu, so Settings opens from the menu bar item or the notch's gear
/// button, and activates the app while it's up. It's laid out like System Settings: a sidebar of
/// pages, each marked by a colored icon, and the chosen page as a grouped form.
@MainActor
final class SettingsWindowController {
    private let preferences: NotchPreferences
    private let updater: Updater
    private let notchKey: HotKey
    private let clipboardKey: HotKey
    private let previewAnimation: () -> Void
    private let featureSettings: (FeatureID) -> AnyView?
    private let selection = SettingsSelection()
    private var window: NSWindow?

    /// `featureSettings` supplies each tab's own settings, as the sections of its page.
    init(
        preferences: NotchPreferences, updater: Updater, notchKey: HotKey, clipboardKey: HotKey,
        previewAnimation: @escaping () -> Void, featureSettings: @escaping (FeatureID) -> AnyView?
    ) {
        self.preferences = preferences
        self.updater = updater
        self.notchKey = notchKey
        self.clipboardKey = clipboardKey
        self.previewAnimation = previewAnimation
        self.featureSettings = featureSettings
    }

    /// Shows Settings, on `page` when one is given.
    func show(_ page: SettingsSelection.Page? = nil) {
        if let page { selection.page = page }
        if window == nil {
            let root = SettingsView(
                preferences: preferences, updater: updater, notchKey: notchKey, clipboardKey: clipboardKey,
                previewAnimation: previewAnimation, featureSettings: featureSettings, selection: selection)
            let host = NSHostingController(rootView: root)
            // The page's name goes in the toolbar, over a sidebar that runs to the top of the window.
            host.sceneBridgingOptions = [.title, .toolbars]
            let window = NSWindow(contentViewController: host)
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.toolbarStyle = .unified
            window.title = selection.page.title  // SwiftUI brings the title over when the page changes
            window.isReleasedWhenClosed = false
            window.setContentSize(SettingsView.size)
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

/// Which Settings page is showing, so the notch and the menu bar item can open a given one.
@MainActor
@Observable
final class SettingsSelection {
    enum Page: Hashable {
        case about, general, appearance, displays, activities
        case feature(FeatureID)
    }
    var page = Page.general
}

struct SettingsView: View {
    /// System Settings' proportions: a fixed width, and taller if you like.
    static let size = CGSize(width: 715, height: 720)

    let preferences: NotchPreferences
    let updater: Updater
    let notchKey: HotKey
    let clipboardKey: HotKey
    let previewAnimation: () -> Void
    let featureSettings: (FeatureID) -> AnyView?
    @Bindable var selection: SettingsSelection
    @State private var search = ""

    private func includes(_ page: SettingsSelection.Page) -> Bool {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let keywords = page == .appearance ? "theme colour color tint accent size tabs icons corners animation" : ""
        return query.isEmpty || (page.title + " " + page.summary + " " + keywords)
            .localizedCaseInsensitiveContains(query)
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection.page) {
                AppRow().tag(SettingsSelection.Page.about)
                Section {
                    ForEach([SettingsSelection.Page.general, .appearance, .displays, .activities], id: \.self) {
                        if includes($0) { SidebarRow(page: $0).tag($0) }
                    }
                }
                Section("Tabs") {
                    ForEach(preferences.tabOrder.filter { includes(.feature($0)) }, id: \.self) { feature in
                        SidebarRow(page: .feature(feature), off: !preferences.isEnabled(feature))
                            .tag(SettingsSelection.Page.feature(feature))
                    }
                }
            }
            .searchable(text: $search, placement: .sidebar, prompt: "Search settings")
            .frame(minWidth: 215)  // the column width modifier is ignored in a hosted split view
            .toolbar(removing: .sidebarToggle)
        } detail: {
            page
                .id(selection.page)  // each page opens scrolled to its top
                .navigationTitle(selection.page.title)
        }
        .frame(width: Self.size.width)
        .frame(minHeight: 460, idealHeight: Self.size.height)
    }

    @ViewBuilder private var page: some View {
        switch selection.page {
        case .about: AboutSettings(updater: updater)
        case .general: GeneralPage(preferences: preferences, notchKey: notchKey, clipboardKey: clipboardKey)
        case .appearance: AppearancePage(preferences: preferences, previewAnimation: previewAnimation)
        case .displays: DisplaysPage(preferences: preferences)
        case .activities: ActivitiesPage(preferences: preferences)
        case .feature(let feature):
            FeaturePage(feature: feature, preferences: preferences, settings: featureSettings(feature))
        }
    }
}

extension SettingsSelection.Page {
    var title: String {
        switch self {
        case .about: "About"
        case .general: "General"
        case .appearance: "Appearance"
        case .displays: "Displays"
        case .activities: "Live Activities"
        case .feature(let feature): feature.title
        }
    }

    /// Its icon: a white symbol on a color, after the Apple app or System Settings pane it's closest to.
    fileprivate var icon: (symbol: String, color: Color) {
        switch self {
        case .about: ("info.circle", .gray)
        case .general: ("gearshape", .gray)
        case .appearance: ("paintbrush", .indigo)
        case .displays: ("display", .blue)
        case .activities: ("bell.badge", .red)
        case .feature(let feature):
            switch feature {
            case .media: ("play", .pink)
            case .sound: (feature.symbol, .red)
            case .shelf: (feature.symbol, .blue)
            case .clipboard: (feature.symbol, .teal)
            case .calendar: (feature.symbol, .red)
            case .tasks: (feature.symbol, .orange)
            case .notes: (feature.symbol, .yellow)
            case .shortcuts: (feature.symbol, .indigo)
            case .timer: (feature.symbol, .orange)
            case .network: ("arrow.up.arrow.down", .blue)
            case .mirror: (feature.symbol, .green)
            case .prompter: (feature.symbol, .cyan)
            case .home: (feature.symbol, .indigo)
            case .usage: (feature.symbol, .purple)
            case .agents: (feature.symbol, .gray)
            }
        }
    }

    /// One line under its name at the top of the page.
    fileprivate var summary: String {
        switch self {
        case .about: "The app, its version, and where to find help."
        case .general: "Launch at login, keyboard shortcuts, and starting over."
        case .appearance: "How the open notch looks, and how it opens and closes."
        case .displays: "Which displays get a notch, and what the ones without one show."
        case .activities: "What the closed notch shows for a moment when something changes."
        case .feature(let feature):
            switch feature {
            case .media: "What's playing in any app, with artwork, controls, and a waveform."
            case .sound: "Your speakers and microphone, and every app's volume on its own fader."
            case .shelf: "Files you drop on the notch, at hand to drag out, preview, or share."
            case .clipboard: "A searchable history of what you copy, with favorites that stay."
            case .calendar: "Today's events, with a Join button and a countdown for calls."
            case .tasks: "Your Reminders, synced to your iPhone through iCloud."
            case .notes: "Markdown notes that save as you type."
            case .shortcuts: "The shortcuts you make in the Shortcuts app, a click away."
            case .timer: "Timers, a stopwatch with laps, and Keep Awake."
            case .network: "Your download and upload speed, and how much you've used."
            case .mirror: "Your camera, on only while its tab is open."
            case .prompter: "A script under the camera that follows your voice or scrolls on its own."
            case .home: "Music, today, and your script at a glance, as cards that open their tabs."
            case .usage: "How much of each AI coding plan you've used."
            case .agents: "When Claude Code or Codex needs you or finishes, in the closed notch."
            }
        }
    }
}

/// A white symbol on a colored rounded square, the way System Settings marks its panes.
private struct SettingsIcon: View {
    let page: SettingsSelection.Page
    var size: CGFloat = 20

    var body: some View {
        Image(systemName: page.icon.symbol)
            .symbolVariant(.fill)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(page.icon.color.gradient, in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// ILoveNotch itself, at the top of the sidebar where System Settings puts your account: it opens
/// About.
private struct AppRow: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 36, height: 36)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("ILoveNotch").font(.headline)
                Text("Version \(Updater.version)").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

/// A page in the sidebar: its icon and name, and "Off" for a tab that's turned off.
private struct SidebarRow: View {
    let page: SettingsSelection.Page
    var off = false

    var body: some View {
        HStack {
            Label {
                Text(page.title)
            } icon: {
                SettingsIcon(page: page)
            }
            Spacer(minLength: 4)
            if off { Text("Off").foregroundStyle(.secondary) }
        }
    }
}

/// A page as System Settings lays one out: its icon, name, and what it's for, with the tab's
/// switch when it's a tab, then its settings in groups.
private struct SettingsPage<Content: View>: View {
    let page: SettingsSelection.Page
    var isOn: Binding<Bool>?
    @ViewBuilder let content: Content

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    SettingsIcon(page: page, size: 38)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(page.title).font(.headline)
                        Text(page.summary).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    if let isOn {
                        Toggle(page.title, isOn: isOn).labelsHidden().toggleStyle(.switch)
                    }
                }
                .padding(.vertical, 2)
            }
            content
        }
        .formStyle(.grouped)
    }
}

/// A tab's page: its switch, then its own settings while it's on.
private struct FeaturePage: View {
    let feature: FeatureID
    let preferences: NotchPreferences
    let settings: AnyView?

    var body: some View {
        // A closure, not a method reference: see GeneralPage.
        let isOn = Binding(get: { preferences.isEnabled(feature) }, set: { preferences.setEnabled(feature, $0) })
        SettingsPage(page: .feature(feature), isOn: isOn) {
            if preferences.isEnabled(feature), let settings { settings }
        }
    }
}

private struct GeneralPage: View {
    @Bindable var preferences: NotchPreferences
    let notchKey: HotKey
    let clipboardKey: HotKey
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var confirmsReset = false

    var body: some View {
        SettingsPage(page: .general) {
            Section {
                // A closure, not a method reference: converting the method to Binding's isolated
                // setter type crashes the Swift 6.3 compiler in IRGen.
                Toggle("Launch at login", isOn: Binding(get: { launchAtLogin }, set: { setLaunchAtLogin($0) }))
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
            }
            Section("Keyboard Shortcuts") {
                LabeledContent {
                    ShortcutRecorder(shortcut: $preferences.notchShortcut, hotKey: notchKey)
                } label: {
                    Text("Open the notch")
                    shortcutNote(
                        notchKey, preferences.notchShortcut,
                        "From any app, on the display under the pointer. Press it again or Escape to close.")
                }
                if preferences.isEnabled(.clipboard) {
                    LabeledContent {
                        ShortcutRecorder(shortcut: $preferences.clipboardShortcut, hotKey: clipboardKey)
                    } label: {
                        Text("Search the clipboard")
                        shortcutNote(
                            clipboardKey, preferences.clipboardShortcut,
                            "Opens the Clipboard tab ready to type; Return copies the first match.")
                    }
                }
            }
            Section {
                LabeledContent {
                    Button("Reset\u{2026}", role: .destructive) { confirmsReset = true }
                } label: {
                    Text("Reset to defaults")
                    Text("Tabs, their order, shortcuts, appearance, and displays. Your notes, shelf, and history stay.")
                }
                .confirmationDialog("Reset ILoveNotch's settings?", isPresented: $confirmsReset) {
                    Button("Reset to Defaults", role: .destructive) { preferences.reset() }
                } message: {
                    Text("Every tab comes back in its first place, with the original shortcuts and look.")
                }
            }
        }
    }

    /// What a shortcut does, or that another app already has it.
    private func shortcutNote(_ hotKey: HotKey, _ shortcut: KeyShortcut?, _ explanation: String) -> Text {
        hotKey.isAvailable
            ? Text(explanation)
            : Text("Another app already uses \(shortcut?.display ?? "it"). Record another.").foregroundStyle(.red)
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

private struct StudioControls: View {
    @Bindable var preferences: NotchPreferences
    let preview: () -> Void

    var body: some View {
        let id = preferences.themeID
        let look = Themes.theme(id).styled(
            accent: preferences.themeAccents[id], glow: preferences.themeGlows[id],
            corner: preferences.cornerAdjustment, scale: preferences.readingScale)
            .usingStudio(font: preferences.studioFont, symbols: preferences.studioSymbols,
                         material: preferences.studioMaterial)
        Section("Appearance Studio") {
            Button("Use Midnight with Home and everyday tabs") {
                preferences.themeID = "midnight"
                preferences.setEnabled(.home, true)
                preferences.arrangeFavorites([.home, .media, .shelf, .calendar, .notes])
                preferences.resizeExpanded(to: CGSize(width: 520, height: 320))
                preferences.tabLabels = "names"
                preview()
            }
            HStack(spacing: 14) {
                ThemePreview(theme: look).frame(width: 146)
                VStack(alignment: .leading, spacing: 5) {
                    Text(look.name).font(.headline)
                    Text("\(Int(preferences.expandedSize.width)) × \(Int(preferences.expandedSize.height)) pt")
                        .monospacedDigit().foregroundStyle(.secondary)
                    Button("Preview on display", action: preview)
                }
            }
            LabeledContent("Panel size") {
                Menu("Choose size") {
                    Button("Compact · 440 × 260") { preferences.resizeExpanded(to: CGSize(width: 440, height: 260)) }
                    Button("Standard · 520 × 320") { preferences.resizeExpanded(to: CGSize(width: 520, height: 320)) }
                    Button("Spacious · 620 × 380") { preferences.resizeExpanded(to: CGSize(width: 620, height: 380)) }
                    Button("Wide · 720 × 420") { preferences.resizeExpanded(to: CGSize(width: 720, height: 420)) }
                }
            }
            Picker("Tab labels", selection: $preferences.tabLabels) {
                Text("Theme").tag("theme")
                Text("Icons").tag("icons")
                Text("Names when they fit").tag("names")
            }
            Picker("Typeface", selection: $preferences.studioFont) {
                Text("Theme").tag("theme")
                Text("System").tag("default")
                Text("Rounded").tag("rounded")
                Text("Serif").tag("serif")
                Text("Monospaced").tag("monospaced")
            }
            Picker("Icon family", selection: $preferences.studioSymbols) {
                Text("Theme").tag("theme")
                Text("SF Symbols").tag("island")
                Text("Tabler").tag("black")
                Text("Lucide").tag("glass")
            }
            Picker("Material", selection: $preferences.studioMaterial) {
                Text("Theme").tag("theme")
                Text("Solid").tag("solid")
                if #available(macOS 26, *) { Text("Liquid Glass · dark themes").tag("glass") }
            }
            Picker("Text size", selection: $preferences.readingScale) {
                Text("100%").tag(1.0)
                Text("105%").tag(1.05)
                Text("110%").tag(1.1)
                Text("115%").tag(1.15)
            }
            Slider(value: $preferences.cornerAdjustment, in: -8...8, step: 1) {
                Text("Lower corners · \(Int(look.radii.notchBottom)) pt")
            }
            Toggle("Open on hover", isOn: $preferences.hoverEnabled)
            if preferences.hoverEnabled {
                Picker("Open delay", selection: $preferences.hoverDelay) {
                    ForEach([50, 100, 200, 350, 500, 800], id: \.self) { ms in
                        Text("\(ms) ms").tag(ms)
                    }
                }
                Toggle("Compact player when hovering Media", isOn: $preferences.quickView)
            }
            Picker("Close delay", selection: $preferences.closeDelay) {
                ForEach([100, 250, 400, 600, 1000, 1500], id: \.self) { ms in
                    Text("\(ms) ms").tag(ms)
                }
            }
            Picker("Preferred live activity", selection: $preferences.activityPriority) {
                Text("Automatic").tag("auto")
                ForEach(preferences.tabs, id: \.self) { tab in Text(tab.title).tag(tab.rawValue) }
                Text("Hide ongoing activities").tag("hidden")
            }
            Button("Reset layout and text") {
                preferences.resizeExpanded(to: NotchPreferences.defaultExpandedSize)
                preferences.studioFont = "theme"
                preferences.studioMaterial = "theme"
                preferences.studioSymbols = "theme"
                preferences.cornerAdjustment = 0
                preferences.readingScale = 1
                preferences.tabLabels = "theme"
                preferences.quickView = false
            }
        }
    }
}

private struct AppearancePage: View {
    @Bindable var preferences: NotchPreferences
    let previewAnimation: () -> Void
    @AppStorage(NotchPreferences.launcherStyleKey) private var launcherStyle = "theme"
    @State private var previousRow: (order: [FeatureID], hidden: Set<FeatureID>)?

    private func arrange(_ ids: [FeatureID]) {
        previousRow = (preferences.tabOrder, preferences.drawerOnly)
        preferences.arrangeFavorites(ids)
    }

    var body: some View {
        SettingsPage(page: .appearance) {
            Section {
                HStack {
                    Menu("Arrange tabs") {
                        Button("Everyday") { arrange([.home, .media, .shelf, .calendar, .notes]) }
                        Button("Focus") { arrange([.home, .timer, .tasks, .notes, .media]) }
                        Button("Developer") { arrange([.agents, .usage, .network, .clipboard, .shelf]) }
                        Button("Meetings") { arrange([.calendar, .notes, .prompter, .mirror, .timer]) }
                    }
                    if let row = previousRow {
                        Button("Restore previous row") {
                            preferences.restoreTabs(order: row.order, hidden: row.hidden)
                            previousRow = nil
                        }
                    }
                }
                Text(preferences.rowTabs.map { $0.title }.joined(separator: "  ·  "))
                    .font(.callout).foregroundStyle(.secondary)
            } header: {
                Text("Favourite tabs")
            } footer: {
                Text("Only enabled tools appear. Other apps stay in All Apps. Restore is available until you leave this page.")
            }
            StudioControls(preferences: preferences, preview: previewAnimation)
            Section("All Apps") {
                Picker("Icon style", selection: $launcherStyle) {
                    Text("Theme").tag("theme")
                    Text("Colour").tag("colour")
                    Text("Minimal").tag("minimal")
                }
                .pickerStyle(.segmented)
            }
            Section("Theme") {
                ThemePicker(themeID: $preferences.themeID, glassAvailable: Self.glassAvailable, accents: preferences.themeAccents)
                    // Shows the new look right away, the way Preview shows an animation.
                    .onChange(of: preferences.themeID) { previewAnimation() }
            }
            Section {
                let theme = Themes.theme(preferences.themeID)
                LabeledContent("Current theme", value: theme.name)
                ColorPicker("Custom accent", selection: Binding(
                    get: {
                        theme.styled(accent: preferences.themeAccents[theme.id], glow: nil,
                                     corner: 0, scale: 1).colors.accent.color
                    },
                    set: { color in
                        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
                        let bytes = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].map {
                            min(255, max(0, Int(($0 * 255).rounded())))
                        }
                        let value = String(format: "custom:#%02X%02X%02X", bytes[0], bytes[1], bytes[2])
                        preferences.setAccent(value, for: theme.id)
                    }), supportsOpacity: false)
                if preferences.themeAccents[theme.id] != nil {
                    Button("Reset accent") { preferences.setAccent(nil, for: theme.id) }
                }
                if let choices = theme.accentChoices, !choices.isEmpty {
                    LabeledContent("Accent") {
                        AccentPicker(
                            choices: choices,
                            picked: preferences.themeAccents[theme.id] ?? theme.colors.accent.text
                        ) {
                            preferences.setAccent($0, for: theme.id)
                            previewAnimation()
                        }
                    }
                }
                if let glow = theme.surface.glow {
                    LabeledContent("Glow") {
                        Slider(
                            value: Binding(
                                get: { preferences.themeGlows[theme.id] ?? glow.strength },
                                set: { preferences.setGlow($0, for: theme.id) }),
                            in: 0...1
                        )
                        .frame(width: 160)
                        .accessibilityLabel("Glow strength")
                    }
                }
            } footer: {
                if let themeNote { Text(themeNote).foregroundStyle(.secondary) }
            }
            Section {
                LabeledContent {
                    HStack {
                        Picker("Open and close", selection: $preferences.animationStyle) {
                            ForEach(NotchAnimationStyle.allCases) { Text($0.title).tag($0) }
                        }
                        .labelsHidden()
                        .fixedSize()
                        Button("Preview", action: previewAnimation)
                    }
                } label: {
                    Text("Open and close")
                    Text(preferences.animationStyle.summary)
                }
                LabeledContent {
                    HStack {
                        Text("\(Int(preferences.expandedSize.width)) × \(Int(preferences.expandedSize.height))")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Button("Reset") { preferences.resizeExpanded(to: NotchPreferences.defaultExpandedSize) }
                            .disabled(preferences.expandedSize == NotchPreferences.defaultExpandedSize)
                    }
                } label: {
                    Text("Open notch size")
                    Text("Drag the open notch's bottom-right corner to make it smaller or larger.")
                }
            }
        }
    }

    /// Liquid Glass came with macOS 26.
    private static var glassAvailable: Bool {
        if #available(macOS 26, *) { true } else { false }
    }

    /// About glass, while a glass theme is chosen or can't be.
    private var themeNote: String? {
        let hasGlass = Themes.all.contains { $0.surface.kind == .glass }
        guard Self.glassAvailable else { return hasGlass ? "Glass needs macOS 26 or later." : nil }
        guard Themes.theme(preferences.themeID).surface.kind == .glass else { return nil }
        let note =
            "Glass shows your desktop through the open notch, the way macOS draws Control Center. Closed, the notch "
            + "stays black to hide in the camera housing."
        let accessibility = NSWorkspace.shared
        let solid =
            accessibility.accessibilityDisplayShouldReduceTransparency
            || accessibility.accessibilityDisplayShouldIncreaseContrast
        return solid ? note + " Reduce Transparency and Increase Contrast keep it black." : note
    }
}

/// Every bundled theme as a small open notch in its own look over a wallpaper, across the page,
/// picked the way System Settings picks a wallpaper. A new file in NotchTheme's Themes/ shows up here.
private struct ThemePicker: View {
    @Binding var themeID: String
    let glassAvailable: Bool
    let accents: [String: String]

    var body: some View {
        let chosen = Themes.theme(themeID).id
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 14)], spacing: 14) {
            ForEach(Themes.all) { option in
                let selected = option.id == chosen
                Button {
                    themeID = option.id
                } label: {
                    VStack(spacing: 6) {
                        ThemePreview(theme: option.styled(accent: accents[option.id], glow: nil, corner: 0, scale: 1))
                            .overlay {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(
                                        selected ? Color.accentColor : .primary.opacity(0.12),
                                        lineWidth: selected ? 2.5 : 1)
                            }
                        HStack(spacing: 4) {
                            if selected {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                            }
                            Text(option.name)
                        }
                        .font(.callout.weight(selected ? .semibold : .regular))
                        .foregroundStyle(selected ? .primary : .secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(option.surface.kind == .glass && !glassAvailable)
                .accessibilityLabel(option.name)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.vertical, 6)
    }
}

/// A theme in miniature, drawn by the theme itself: its notch over a wallpaper, with four tabs in its
/// icons (the first chosen, in its selection style), a track title in its display face, a seek line
/// in its accent, and a play button on its controls.
private struct ThemePreview: View {
    let theme: Theme

    var body: some View {
        let notch = UnevenRoundedRectangle(bottomLeadingRadius: 14, bottomTrailingRadius: 14, style: .continuous)
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [AboutSettings.peach, AboutSettings.coral, .indigo], startPoint: .topLeading,
                endPoint: .bottomTrailing)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 3) {
                    ForEach([FeatureID.media, .shelf, .calendar, .timer], id: \.self) { tab in
                        ThemeIcon(tab, size: 11)
                            .padding(3)
                            .themeSelectionInk(tab == .media)
                            .background {
                                if tab == .media { SelectionMark() }
                            }
                    }
                }
                Text("Midnight City")
                    .themeFont(.display, size: 11, weight: .semibold)
                    .foregroundStyle(.themeInk)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    ZStack(alignment: .leading) {
                        Capsule().fill(.themeInk.opacity(0.2))
                        Capsule().fill(.themeAccent).frame(width: 30)
                    }
                    .frame(height: 3)
                    ThemeSymbol("play.fill")
                        .themeFont(.body, size: 8)
                        .foregroundStyle(.themeInk)
                        .frame(width: 20, height: 14)
                        .themePlatter(0.14, in: Capsule())
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 10)
            .frame(width: 116, alignment: .leading)
            .background { surface(notch) }
            .clipShape(notch)
            .environment(\.theme, theme)
            .environment(\.colorScheme, theme.appearance.colorScheme)
        }
        .frame(height: 86)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder private func surface(_ notch: some Shape) -> some View {
        if theme.surface.kind == .glass {
            notch.fill(.white.opacity(0.28)).overlay(notch.stroke(.white.opacity(0.7), lineWidth: 0.75))
        } else {
            notch.fill(theme.surface.color.color)
        }
    }
}

/// A theme's accents as swatches, the picked one ringed.
private struct AccentPicker: View {
    let choices: [ThemeColor]
    let picked: String?
    let pick: (String?) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Array(choices.enumerated()), id: \.offset) { index, choice in
                let selected = choice.text == picked
                Button {
                    pick(choice.text)
                } label: {
                    Circle()
                        .fill(choice.color)
                        .frame(width: 20, height: 20)
                        .padding(3)
                        .overlay(Circle().strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Accent \(index + 1) of \(choices.count)")
                .accessibilityAddTraits(selected ? .isSelected : [])
                .help(choice.text ?? "System accent")
            }
        }
    }
}

/// Where the notch shows: every display or just one, and what a display without a notch gets.
private struct DisplaysPage: View {
    @Bindable var preferences: NotchPreferences
    @State private var screens = NSScreen.screens.filter { !$0.hasNotch }

    var body: some View {
        SettingsPage(page: .displays) {
            Section {
                Toggle(isOn: $preferences.showOnAllDisplays) {
                    Text("Show on all displays")
                    Text("Otherwise ILoveNotch uses the built-in display's notch, or the main display.")
                }
            }
            Section {
                ForEach(screens, id: \.uuid) { screen in
                    Picker(
                        screen.localizedName,
                        selection: Binding(
                            get: { preferences.notchlessStyle(for: screen.uuid) },
                            set: { preferences.setNotchlessStyle($0, for: screen.uuid) })
                    ) {
                        ForEach(NotchlessStyle.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Picker("Theme on \(screen.localizedName)", selection: Binding(
                        get: { preferences.displayThemes[screen.uuid] ?? "" },
                        set: { preferences.displayThemes[screen.uuid] = $0.isEmpty ? nil : $0 }
                    )) {
                        Text("Use main theme").tag("")
                        ForEach(Themes.all) { theme in
                            Text(theme.name).tag(theme.id)
                        }
                    }
                }
                if screens.isEmpty {
                    Text("None connected").foregroundStyle(.secondary)
                }
            } header: {
                Text("Displays Without a Notch")
            } footer: {
                Text(
                    "Each gets a notch as tall as its menu bar and as wide as a MacBook's, or a floating pill"
                        + "\(screens.isEmpty ? ", which you can pick here when one is connected" : "")."
                )
                .foregroundStyle(.secondary)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) {
            _ in screens = NSScreen.screens.filter { !$0.hasNotch }
        }
    }
}

/// Live activities that belong to no tab: volume, battery, and accessories.
private struct ActivitiesPage: View {
    @Bindable var preferences: NotchPreferences
    @State private var trusted = VolumeKeyTap.isTrusted

    var body: some View {
        SettingsPage(page: .activities) {
            Section("Volume") {
                Toggle("Show volume changes", isOn: $preferences.showsVolume)
                #if !APP_STORE  // the App Sandbox allows neither the volume-key tap nor the accessory monitor
                    // A closure, not a method reference: see GeneralPage.
                    let replaces = Binding(
                        get: { preferences.replacesVolumeDisplay }, set: { setReplacesVolumeDisplay($0) })
                    Toggle(isOn: replaces) {
                        Text("Replace the macOS volume display")
                        Text("Catches the volume keys so the change shows in the notch. Needs Accessibility access.")
                    }
                    .disabled(!preferences.showsVolume)
                    if preferences.replacesVolumeDisplay, !trusted {
                        LabeledContent("Accessibility") {
                            Button("Open Accessibility Settings") {
                                NSWorkspace.shared.open(.privacySettings("Privacy_Accessibility"))
                            }
                        }
                    }
                #endif
            }
            Section("Battery") {
                Toggle("Show charging and battery", isOn: $preferences.showsBattery)
                #if !APP_STORE
                    Toggle(isOn: $preferences.showsAccessoryBattery) {
                        Text("Show a Bluetooth accessory's battery when it connects")
                        Text("Experimental: Apple keyboards, mice, and trackpads.")
                    }
                #endif
            }
        }
        .onAppear { trusted = VolumeKeyTap.isTrusted }
    }

    private func setReplacesVolumeDisplay(_ replaces: Bool) {
        preferences.replacesVolumeDisplay = replaces
        trusted = VolumeKeyTap.isTrusted
        if replaces, !trusted { VolumeKeyTap.requestTrust() }
    }
}

/// Click, then press the new shortcut; Escape cancels and Delete clears it. The shortcut stops
/// working while recording, so pressing the current one records it rather than opening the notch.
private struct ShortcutRecorder: View {
    @Binding var shortcut: KeyShortcut?
    let hotKey: HotKey
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 6) {
            Button(monitor != nil ? "Press the shortcut…" : shortcut?.display ?? "Record Shortcut") {
                monitor == nil ? record() : stop()
            }
            .help(monitor != nil ? "Escape cancels, Delete clears" : "Click, then press a new shortcut")
            if shortcut != nil, monitor == nil {
                Button("Clear") { shortcut = nil }
            }
        }
        .onDisappear(perform: stop)
    }

    private func record() {
        hotKey.isPaused = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated {
                let plain = event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift])
                switch Int(event.keyCode) {
                case kVK_Escape where plain:
                    stop()
                case kVK_Delete where plain, kVK_ForwardDelete where plain:
                    shortcut = nil
                    stop()
                default:
                    guard let recorded = KeyShortcut(event: event) else {
                        NSSound.beep()  // needs Command, Option, or Control
                        return
                    }
                    shortcut = recorded
                    stop()
                }
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        hotKey.isPaused = false
    }
}

/// The app, its version and updates, then asks for a star and for help, in the icon's coral and peach.
private struct AboutSettings: View {
    let updater: Updater

    static let coral = Color(red: 0.93, green: 0.30, blue: 0.24)
    static let peach = Color(red: 0.95, green: 0.50, blue: 0.22)

    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 72, height: 72)
                .background {
                    Circle()
                        .fill(LinearGradient(colors: [Self.coral, Self.peach], startPoint: .top, endPoint: .bottom))
                        .blur(radius: 26)
                        .opacity(0.45)
                }
                .accessibilityHidden(true)
            VStack(spacing: 4) {
                (Text("I") + Text("Love").foregroundStyle(Self.coral) + Text("Notch"))
                    .font(.system(.title, design: .rounded).bold())
                Text("Version \(Updater.version)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
            }
            #if !APP_STORE  // the App Store updates its edition
                if updater.sourceDirectory != nil {
                    Button(
                        updater.state == .updating ? "Updating…" : "Update ILoveNotch", action: updater.updateFromSource
                    )
                    .disabled(updater.state == .updating)
                    if updater.state == .failed {
                        Button("The update failed. Show Log", action: updater.showLog).buttonStyle(.link)
                    }
                    Text("Rebuilds from this Mac's checkout and relaunches.").font(.caption).foregroundStyle(.secondary)
                } else {
                    Button("Check for Updates…", action: updater.checkForUpdates)
                }
            #endif
            AboutCard(url: Links.repository, glow: Self.coral) {
                HStack(spacing: 12) {
                    Image(systemName: "star.fill").font(.title)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Star ILoveNotch on GitHub").font(.headline)
                        Text("A star is how other Mac users find it.").font(.callout).opacity(0.9)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right").font(.callout.bold())
                }
                .foregroundStyle(.white)
                .padding(14)
                .background(
                    LinearGradient(colors: [Self.coral, Self.peach], startPoint: .leading, endPoint: .trailing),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            HStack(spacing: 10) {
                AboutTile(
                    title: "Contribute", detail: "Good first issues", symbol: "chevron.left.forwardslash.chevron.right",
                    tint: .blue, url: Links.contributing)
                AboutTile(
                    title: "Report a Bug", detail: "Or ask for a feature", symbol: "ladybug.fill", tint: .orange,
                    url: Links.newIssue)
                #if !APP_STORE  // the App Store takes no outside payments (3.1.1)
                    AboutTile(
                        title: "Sponsor", detail: "Fuel the next one", symbol: "heart.fill", tint: .pink,
                        url: Links.sponsor)
                #endif
            }
            Spacer(minLength: 0)
            VStack(spacing: 4) {
                Text("MIT licensed. Local-first: no accounts, no telemetry.").foregroundStyle(.secondary)
                HStack(spacing: 14) {
                    Link("Privacy", destination: Links.privacy)
                    Link("Acknowledgements", destination: Links.acknowledgements)
                }
            }
            .font(.caption)
        }
        .padding()
        .frame(maxWidth: .infinity)
    }
}

/// One of the About tab's links: a card that lifts its glow under the pointer.
private struct AboutCard<Content: View>: View {
    let url: URL
    let glow: Color
    @ViewBuilder let content: Content
    @State private var hovering = false

    var body: some View {
        Link(destination: url) { content }
            .buttonStyle(.plain)
            .compositingGroup()  // one shadow for the card, not one per label
            .shadow(color: glow.opacity(hovering ? 0.45 : 0.15), radius: hovering ? 10 : 4, y: 2)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.15), value: hovering)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isLink)
    }
}

private struct AboutTile: View {
    let title: String
    let detail: String
    let symbol: String
    let tint: Color
    let url: URL

    var body: some View {
        AboutCard(url: url, glow: tint) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(tint)
                    .frame(width: 34, height: 34)
                    .background(tint.opacity(0.15), in: Circle())
                Text(title).font(.callout.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(tint.opacity(0.25)))
        }
    }
}
