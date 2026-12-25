// SPDX-License-Identifier: MIT
import AppKit
import NotchCore
import NotchFeatures
import NotchSurface
import NotchTheme
import UniformTypeIdentifiers

/// The menu bar fallback: always reachable, even when the notch is hidden or misbehaving. The menu
/// is rebuilt each time it opens, so it shows the running version and the updater's state. Its
/// items carry symbols, as the system's own menus do.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let updater: Updater
    private let openSettings: (SettingsSelection.Page?) -> Void

    private let preferences: NotchPreferences
    private let home: HomeFeature
    private let coordinator: PanelCoordinator

    init(
        updater: Updater, preferences: NotchPreferences, home: HomeFeature, coordinator: PanelCoordinator,
        openSettings: @escaping (SettingsSelection.Page?) -> Void
    ) {
        self.preferences = preferences
        self.home = home
        self.coordinator = coordinator
        self.updater = updater
        self.openSettings = openSettings
        super.init()
        statusItem.button?.image = NSImage(
            systemSymbolName: "rectangle.topthird.inset.filled", accessibilityDescription: "ILoveNotch")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(.sectionHeader(title: "ILoveNotch \(Updater.version)"))
        let isOpen = coordinator.presentations.contains { $0.openTab != nil }
        menu.addItem(menuItem(isOpen ? "Close Notch" : "Open Notch", symbol: "rectangle.topthird.inset.filled",
                              #selector(togglePanel)))
        let pinItem = menuItem("Keep Open", symbol: "pin", #selector(togglePin))
        pinItem.state = coordinator.presentations.contains { $0.isPinned } ? .on : .off
        menu.addItem(pinItem)
        let apps = submenu("Open App", symbol: "square.grid.2x2", in: menu)
        for feature in preferences.tabs {
            let item = menuItem(feature.title, symbol: feature.symbol, #selector(openTab(_:)))
            item.representedObject = feature.rawValue
            apps.addItem(item)
        }
        menu.addItem(.separator())
        let workspace = submenu("Workspaces", symbol: "rectangle.3.group", in: menu)
        for name in stored.keys.sorted() {
            let item = menuItem(name, symbol: "square.stack", #selector(loadLayout(_:)))
            item.representedObject = name
            workspace.addItem(item)
        }
        if !stored.isEmpty { workspace.addItem(.separator()) }
        workspace.addItem(menuItem("Save Workspace…", symbol: "plus", #selector(saveLayout)))
        workspace.addItem(menuItem("Export Current…", symbol: "square.and.arrow.up", #selector(exportLayout)))
        workspace.addItem(menuItem("Import Workspace…", symbol: "square.and.arrow.down", #selector(importLayout)))
        let looks = submenu("Theme", symbol: "paintpalette", in: menu)
        for theme in Themes.all {
            let item = menuItem(theme.name, symbol: "circle.lefthalf.filled", #selector(pickLook(_:)))
            item.representedObject = theme.id
            item.state = preferences.themeID == theme.id ? .on : .off
            if #unavailable(macOS 26) {
                if theme.surface.kind == .glass { continue }
            }
            looks.addItem(item)
        }
        let displays = menuItem("Show on All Displays", symbol: "display.2", #selector(toggleDisplays))
        displays.state = preferences.showOnAllDisplays ? .on : .off
        menu.addItem(displays)
        menu.addItem(.separator())
        menu.addItem(menuItem("Settings…", symbol: "gearshape", #selector(showSettings), key: ","))
        menu.addItem(menuItem("Appearance…", symbol: "paintbrush", #selector(openAppearancePage)))
        menu.addItem(menuItem("Displays…", symbol: "display", #selector(openDisplaysPage)))
        menu.addItem(menuItem("Activities…", symbol: "bell", #selector(openActivitiesPage)))
        menu.addItem(.separator())
        if Bundle.main.bundleIdentifier != "cafe.opennotch.app.designpreview" {
            for item in updateItems() { menu.addItem(item) }
            menu.addItem(.separator())
        }
        menu.addItem(menuItem("About ILoveNotch", symbol: "info.circle", #selector(showAbout)))
        #if !APP_STORE  // the App Store tells its edition's story itself, and takes no outside payments (3.1.1)
            menu.addItem(
                menuItem("What's New in \(Updater.shortVersion)", symbol: "sparkles", #selector(showReleaseNotes)))
            menu.addItem(menuItem("Sponsor ILoveNotch…", symbol: "heart", #selector(sponsor)))
        #endif
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit ILoveNotch", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        quit.image = NSImage(systemSymbolName: "power", accessibilityDescription: nil)
        menu.addItem(quit)
    }

    private func submenu(_ title: String, symbol: String, in parent: NSMenu) -> NSMenu {
        let item = menuItem(title, symbol: symbol, nil)
        let child = NSMenu(title: title)
        item.submenu = child
        parent.addItem(item)
        return child
    }

    @objc private func togglePanel() { coordinator.toggleNotch() }
    @objc private func togglePin() {
        if !coordinator.presentations.contains(where: { $0.openTab != nil }) { coordinator.toggleNotch() }
        coordinator.setPinned(!coordinator.presentations.contains { $0.isPinned })
    }

    @objc private func toggleDisplays() { preferences.showOnAllDisplays.toggle() }

    @objc private func openTab(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String, let feature = FeatureID(rawValue: key),
              preferences.tabs.contains(feature) else { return }
        coordinator.open(feature)
        coordinator.pin(feature)
    }

    @objc private func pickLook(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        preferences.themeID = id
        coordinator.previewAnimation()
    }

    // Only visual preferences and identifiers. No notes, file URLs or permission switches.
    private struct Layout: Codable {
        let version: Int
        let theme: String
        let accent: String?
        let glow: Double?
        let font: String
        let symbols: String
        let material: String
        let icons: String
        let list: Bool
        let labels: String
        let width: Double
        let height: Double
        let scale: Double
        let corners: Double
        let motion: String
        let hover: Bool?
        let openDelay: Int?
        let closeDelay: Int?
        let quick: Bool
        let priority: String
        let row: [String]
        let tiles: [String]
        let sizes: [String: String]
    }

    private let storage = UserDefaults.standard
    private let workspaceKey = "studio.workspaces.v1"
    private var stored: [String: Layout] {
        guard let data = storage.data(forKey: workspaceKey) else { return [:] }
        return (try? JSONDecoder().decode([String: Layout].self, from: data)) ?? [:]
    }

    private var current: Layout {
        let p = preferences
        return Layout(
            version: 1, theme: p.themeID, accent: p.themeAccents[p.themeID], glow: p.themeGlows[p.themeID],
            font: p.studioFont, symbols: p.studioSymbols, material: p.studioMaterial,
            icons: storage.string(forKey: NotchPreferences.launcherStyleKey) ?? "theme",
            list: storage.bool(forKey: "launcher.list"), labels: p.tabLabels,
            width: p.expandedSize.width, height: p.expandedSize.height, scale: p.readingScale,
            corners: p.cornerAdjustment, motion: p.animationStyle.rawValue,
            hover: p.hoverEnabled, openDelay: p.hoverDelay, closeDelay: p.closeDelay, quick: p.quickView,
            priority: p.activityPriority, row: p.rowTabs.map(\.rawValue),
            tiles: home.tiles.map(\.rawValue), sizes: home.tileSizes)
    }

    private func apply(_ layout: Layout) {
        guard layout.version == 1, let look = Themes.all.first(where: { $0.id == layout.theme }),
              ["theme", "default", "rounded", "serif", "monospaced"].contains(layout.font),
              ["theme", "black", "island", "glass"].contains(layout.symbols),
              ["theme", "solid", "glass"].contains(layout.material),
              ["theme", "colour", "minimal"].contains(layout.icons),
              ["theme", "names", "icons"].contains(layout.labels),
              let motion = NotchAnimationStyle(rawValue: layout.motion),
              [1.0, 1.05, 1.1, 1.15].contains(layout.scale),
              (-8...8).contains(layout.corners),
              layout.sizes.values.allSatisfy({ ["automatic", "wide", "large", "full"].contains($0) })
        else { message("This workspace needs a different theme or version of ILoveNotch."); return }
        if #unavailable(macOS 26) {
            if look.surface.kind == .glass { message("Glass requires macOS 26."); return }
        }
        let p = preferences
        p.studioFont = layout.font
        p.studioSymbols = layout.symbols
        p.studioMaterial = layout.material
        p.themeID = look.id
        p.setAccent(layout.accent, for: look.id)
        if let glow = layout.glow ?? look.surface.glow?.strength { p.setGlow(glow, for: look.id) }
        p.tabLabels = layout.labels
        p.readingScale = layout.scale
        p.cornerAdjustment = layout.corners
        p.animationStyle = motion
        p.hoverEnabled = layout.hover ?? true
        p.hoverDelay = layout.openDelay ?? 100
        p.closeDelay = layout.closeDelay ?? 250
        p.quickView = layout.quick
        p.activityPriority = layout.priority
        p.resizeExpanded(to: CGSize(width: layout.width, height: layout.height))
        p.arrangeFavorites(layout.row.compactMap(FeatureID.init(rawValue:)))
        home.applyLayout(layout.tiles, sizes: layout.sizes)
        storage.set(layout.icons, forKey: NotchPreferences.launcherStyleKey)
        storage.set(layout.list, forKey: "launcher.list")
        coordinator.previewAnimation()
    }

    @objc private func loadLayout(_ sender: NSMenuItem) {
        if let key = sender.representedObject as? String, let layout = stored[key] { apply(layout) }
    }

    @objc private func saveLayout() {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Save workspace"
        alert.informativeText = "Save your current theme, layout, motion, tabs and Home cards."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 270, height: 24))
        field.placeholderString = "Workspace name"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 48 else { message("Use a name with 1 to 48 characters."); return }
        var all = stored
        if all[name] != nil {
            let confirm = NSAlert()
            confirm.messageText = "Replace workspace “\(name)”?"
            confirm.addButton(withTitle: "Replace")
            confirm.addButton(withTitle: "Cancel")
            guard confirm.runModal() == .alertFirstButtonReturn else { return }
        }
        all[name] = current
        do { storage.set(try JSONEncoder().encode(all), forKey: workspaceKey) }
        catch { message(error.localizedDescription) }
    }

    @objc private func exportLayout() {
        NSApp.activate()
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "ILoveNotch-workspace.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(current).write(to: url, options: .atomic)
        } catch { message(error.localizedDescription) }
    }

    @objc private func importLayout() {
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.message = "Apply a workspace. Save your current layout first if you want to switch back."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            guard data.count <= 65536 else { message("Workspace files must be under 64 KB."); return }
            apply(try JSONDecoder().decode(Layout.self, from: data))
        } catch { message(error.localizedDescription) }
    }

    private func message(_ text: String) {
        let alert = NSAlert()
        alert.messageText = text
        alert.runModal()
    }

    private func updateItems() -> [NSMenuItem] {
        #if APP_STORE
            return []  // the App Store updates this edition
        #else
            let symbol = "arrow.triangle.2.circlepath"
            guard updater.sourceDirectory != nil else {
                return [menuItem("Check for Updates…", symbol: symbol, #selector(checkForUpdates))]
            }
            switch updater.state {
            case .idle:
                return [menuItem("Update ILoveNotch", symbol: symbol, #selector(update))]
            case .updating:
                let item = menuItem("Updating ILoveNotch…", symbol: symbol, nil)
                item.isEnabled = false
                return [item]
            case .failed:
                return [
                    menuItem("Update Failed: Show Log", symbol: "exclamationmark.triangle", #selector(showLog)),
                    menuItem("Try Updating Again", symbol: symbol, #selector(update)),
                ]
            }
        #endif
    }

    private func menuItem(_ title: String, symbol: String, _ action: Selector?, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        return item
    }

    @objc private func showSettings() { openSettings(nil) }
    @objc private func openAppearancePage() { openSettings(.appearance) }
    @objc private func openDisplaysPage() { openSettings(.displays) }
    @objc private func openActivitiesPage() { openSettings(.activities) }
    @objc private func showAbout() { openSettings(.about) }
    @objc private func showReleaseNotes() { NSWorkspace.shared.open(Links.releaseNotes(Updater.shortVersion)) }
    @objc private func sponsor() { NSWorkspace.shared.open(Links.sponsor) }
    @objc private func update() { updater.updateFromSource() }
    @objc private func showLog() { updater.showLog() }
    @objc private func checkForUpdates() { updater.checkForUpdates() }
}

enum Links {
    static let repository = URL(string: "https://github.com/niyamvora/ILoveNotch")!
    static let releases = URL(string: "https://github.com/niyamvora/ILoveNotch/releases")!
    static let sponsor = URL(string: "https://github.com/sponsors/niyamvora")!
    static let contributing = URL(string: "https://github.com/niyamvora/ILoveNotch/blob/main/CONTRIBUTING.md")!
    static let newIssue = URL(string: "https://github.com/niyamvora/ILoveNotch/issues/new/choose")!
    static let privacy = URL(string: "https://github.com/niyamvora/ILoveNotch/blob/main/PRIVACY.md")!
    /// Rendered on GitHub; the direct download also carries a copy in its Resources.
    static let acknowledgements = URL(
        string: "https://github.com/niyamvora/ILoveNotch/blob/main/THIRD_PARTY_NOTICES.md")!

    /// A release's page, with its notes and download.
    static func releaseNotes(_ version: String) -> URL { releases.appending(path: "tag/v\(version)") }
}
