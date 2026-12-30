import AppKit
import DaykeepDomain
import DaykeepServices
import SwiftUI

/// Pages, labels, then Archive, Trash and three small icons. Only icons in a narrow window.
struct Sidebar: View {
    static func width(narrow: Bool) -> CGFloat { narrow ? 60 : 204 }
    let narrow: Bool
    @Environment(DaykeepStore.self) private var store
    @Environment(Navigator.self) private var nav
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if !narrow { Text("Daykeep").font(Heading.app).padding(.horizontal, 14).accessibilityAddTraits(.isHeader) }
            VStack(spacing: 2) {
                row("Board", "square.grid.2x2", .board); row("Week", "calendar", .week); row("Scheduled", "bell", .scheduled); row("Review", "checkmark", .review)
            }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(store.labels) { l in
                        let on = nav.page == .label(l.id) && !nav.searching
                        SidebarRow(title: l.title, narrow: narrow, selected: on) { Dot(color: on ? Palette.labelDotSelected(l.color) : Palette.labelDot(l.color), size: 12) } action: { nav.show(.label(l.id)) }
                            .contextMenu { Button("Edit label…") { nav.sheet = .label(l) }; Button("Delete label", role: .destructive) { store.deleteLabel(l.id) } }
                            .dropDestination(for: String.self) { ids, _ in let ids = ids.compactMap(UUID.init(uuidString:)); ids.forEach { store.moveToLane($0, l.id) }; return !ids.isEmpty }
                    }
                    SidebarRow(title: "New label", narrow: narrow, soft: true) { Image(systemName: "plus") } action: { nav.sheet = .label(.new) }
                }
            }.scrollBounceBehavior(.basedOnSize).scrollIndicators(.never)
            VStack(spacing: 0) {
                row("Archive", "archivebox", .archive, soft: true); row("Trash", "trash", .trash, soft: true)
                let tools = narrow ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 4))
                tools {
                    AppearanceButton()
                    HelpMenu().menuStyle(.button).buttonStyle(SpotStyle()).menuIndicator(.hidden).labelStyle(.iconOnly).foregroundStyle(Palette.soft).help("Help")
                    SettingsLink { Label("Settings", systemImage: "slider.horizontal.3") }.labelStyle(.iconOnly).buttonStyle(SpotStyle()).foregroundStyle(Palette.soft).help("Settings (⌘,)")
                }.font(.system(size: 15)).padding(.horizontal, narrow ? 0 : 6).padding(.top, 4).frame(maxWidth: .infinity, alignment: narrow ? .center : .leading)
            }
        }
        // Window buttons sit in the space above the name.
        .padding(EdgeInsets(top: narrow ? 36 : 42, leading: narrow ? 8 : 12, bottom: 16, trailing: narrow ? 8 : 12)).frame(width: Self.width(narrow: narrow)).frame(maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .topTrailing) { if !narrow { SidebarToggle().padding(.top, 2).padding(.trailing, 8) } }
        .background(SidebarGlass()).accessibilityElement(children: .contain).accessibilityLabel("Sidebar")
    }

    private func row(_ title: String, _ icon: String, _ page: Page, soft: Bool = false) -> some View {
        SidebarRow(title: title, narrow: narrow, selected: nav.page == page && !nav.searching, soft: soft) { Image(systemName: icon).font(.system(size: 16)) } action: { nav.show(page) }
    }
}

private struct SidebarRow<Icon: View>: View {
    let title: String, narrow: Bool
    var selected = false, soft = false
    @ViewBuilder let icon: Icon
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                icon.frame(width: 20, height: 20)
                if !narrow { Text(title).fontWeight(selected ? .semibold : .regular).lineLimit(1); Spacer(minLength: 0) }
            }.foregroundStyle(selected ? Palette.onSelected : soft ? Palette.soft : Palette.ink).padding(.horizontal, narrow ? 0 : 14).frame(maxWidth: .infinity, minHeight: 44)
                .background(selected ? Palette.selected : hovering ? Palette.hover : .clear, in: .capsule).contentShape(.capsule).contentShape(.focusEffect, .capsule)
        }.buttonStyle(.plain).onHover { hovering = $0 }.help(narrow ? title : "").accessibilityLabel(title).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// One click between light and dark. Dark is the theme chosen in Settings.
struct AppearanceButton: View {
    @Environment(DaykeepStore.self) private var store
    @Environment(\.colorScheme) private var scheme
    var body: some View { IconButton(title: scheme == .dark ? "Switch to light" : "Switch to dark", icon: "circle.lefthalf.filled") { store.updateSettings { [scheme] in $0.theme = scheme == .dark ? .light : .dark } } }
}

/// In the View menu at the top of the screen.
struct AppearanceMenu: View {
    @Environment(DaykeepStore.self) private var store
    var body: some View {
        Menu {
            Picker("Theme", selection: store.setting(\.theme)) { ForEach(AppSettings.Theme.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.inline).labelsHidden()
        } label: { Label("Theme", systemImage: "circle.lefthalf.filled") }
    }
}

/// The same three entries as the Help menu at the top of the screen.
struct HelpMenu: View {
    @Environment(Navigator.self) private var nav
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Menu {
            Button("Daykeep Help") { nav.helpPage = nil; openWindow(id: "help") }
            Button("Keyboard shortcuts") { nav.helpPage = "10-shortcuts"; openWindow(id: "help") }
            Button("What you can type") { nav.helpPage = "02-typing"; openWindow(id: "help") }
        } label: { Label("Help", systemImage: "questionmark.circle") }
    }
}

extension AppSettings.Theme { var title: String { self == .system ? "Same as Mac" : rawValue.capitalized } }

/// The Mac's own sidebar material with Daykeep's colour over it, so a little of the desktop shows through.
/// Solid when Reduce Transparency is on.
struct SidebarGlass: View {
    @Environment(\.accessibilityReduceTransparency) private var solid
    var body: some View { if solid { Palette.sidebar } else { ZStack { Material(); Palette.sidebar.opacity(0.72) } } }

    private struct Material: NSViewRepresentable {
        func makeNSView(context: Context) -> NSVisualEffectView {
            let v = NSVisualEffectView()
            v.material = .sidebar; v.blendingMode = .behindWindow; v.state = .followsWindowActiveState
            return v
        }
        func updateNSView(_: NSVisualEffectView, context: Context) {}
    }
}
