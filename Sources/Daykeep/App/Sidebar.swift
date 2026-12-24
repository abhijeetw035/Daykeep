import DaykeepDomain
import DaykeepServices
import SwiftUI

/// Pages, labels, then Archive, Trash and three small icons. Only icons in a narrow window.
struct Sidebar: View {
    let narrow: Bool
    @Environment(DaykeepStore.self) private var store
    @Environment(Navigator.self) private var nav
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if !narrow { Text("Daykeep").font(Heading.app).padding(.horizontal, 14).accessibilityAddTraits(.isHeader) }
            VStack(spacing: 2) {
                row("Board", "square.grid.2x2", .board); row("Week", "calendar", .week); row("Scheduled", "bell", .scheduled); row("Review", "checkmark", .review)
            }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(store.labels) { l in
                        SidebarRow(title: l.title, narrow: narrow, selected: nav.page == .label(l.id) && !nav.searching) { Dot(color: Palette.labelDot(l.color), size: 12) } action: { nav.show(.label(l.id)) }
                            .contextMenu { Button("Edit Label…") { nav.sheet = .label(l) }; Button("Delete Label", role: .destructive) { store.deleteLabel(l.id) } }
                            .dropDestination(for: String.self) { ids, _ in let ids = ids.compactMap(UUID.init(uuidString:)); ids.forEach { store.moveToLane($0, l.id) }; return !ids.isEmpty }
                    }
                    SidebarRow(title: "New label", narrow: narrow, soft: true) { Image(systemName: "plus") } action: { nav.sheet = .label(.new) }
                }
            }.scrollBounceBehavior(.basedOnSize).scrollIndicators(.never)
            VStack(spacing: 0) {
                row("Archive", "archivebox", .archive, soft: true); row("Trash", "trash", .trash, soft: true)
                let tools = narrow ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 4))
                tools {
                    AppearanceMenu().menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).labelStyle(.iconOnly).foregroundStyle(Palette.soft).modifier(IconSpot()).help("Theme")
                    IconButton(title: "Help", icon: "questionmark.circle") { openWindow(id: "help") }
                    SettingsLink { Label("Settings", systemImage: "slider.horizontal.3") }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Palette.soft).modifier(IconSpot()).help("Settings (⌘,)")
                }.font(.system(size: 15)).padding(.horizontal, narrow ? 0 : 6).padding(.top, 4).frame(maxWidth: .infinity, alignment: narrow ? .center : .leading)
            }
        }
        // Window buttons sit in the space above the name.
        .padding(EdgeInsets(top: narrow ? 44 : 42, leading: narrow ? 8 : 12, bottom: 16, trailing: narrow ? 8 : 12)).frame(width: narrow ? 72 : 204).frame(maxHeight: .infinity, alignment: .top)
        .background(Palette.sidebar).accessibilityElement(children: .contain).accessibilityLabel("Sidebar")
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
            }.foregroundStyle(soft && !selected ? Palette.soft : Palette.ink).padding(.horizontal, narrow ? 0 : 14).frame(maxWidth: .infinity, minHeight: 44)
                .background(selected ? Palette.selected : hovering ? Palette.hover : .clear, in: .capsule).contentShape(.capsule)
        }.buttonStyle(.plain).onHover { hovering = $0 }.help(narrow ? title : "").accessibilityLabel(title).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct AppearanceMenu: View {
    @Environment(DaykeepStore.self) private var store
    var body: some View {
        Menu {
            Picker("Theme", selection: store.setting(\.theme)) { ForEach(AppSettings.Theme.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.inline).labelsHidden()
        } label: { Label("Theme", systemImage: "circle.lefthalf.filled") }
    }
}

extension AppSettings.Theme { var title: String { self == .system ? "Same as Mac" : rawValue.capitalized } }
