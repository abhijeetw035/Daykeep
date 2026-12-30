import DaykeepDomain
import AppKit
import SwiftUI

// The parts of popovers, windows and Settings: soft groups of rows, like System Settings.

private struct RowHeightKey: EnvironmentKey { static let defaultValue: CGFloat = 38 }
private struct RowFillKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// 38 in popovers and windows, 44 in Settings.
    var rowHeight: CGFloat { get { self[RowHeightKey.self] } set { self[RowHeightKey.self] = newValue } }
    /// Settings has a darker window in dark, so its groups are darker too.
    var inSettings: Bool { get { self[RowFillKey.self] } set { self[RowFillKey.self] = newValue } }
}

extension View {
    /// For everything in a popover. The colour reaches under the arrow.
    func popoverSurface(width: CGFloat? = nil, padding: CGFloat = 14) -> some View {
        font(.system(size: 14)).foregroundStyle(Palette.ink).tint(Palette.accent).environment(\.cardColor, .white).padding(padding).frame(width: width).background { Palette.window.padding(-40) }
    }
    /// For a window over the page: New label, Brain dump, a template.
    func windowSurface(width: CGFloat, padding: CGFloat = 20) -> some View {
        font(.system(size: 14)).foregroundStyle(Palette.ink).tint(Palette.accent).environment(\.cardColor, .white).padding(padding).frame(width: width).background(Palette.window)
    }
}

/// Rows on one soft background, with a hairline between them.
struct RowGroup<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.inSettings) private var settings
    var body: some View {
        // Each row draws a line on top. Moving the group up a little hides the first.
        VStack(alignment: .leading, spacing: 0) { content }.padding(.horizontal, 12).padding(.top, -1).frame(maxWidth: .infinity, alignment: .leading).clipped()
            .background(settings ? Palette.settingsGroup : Palette.group, in: .rect(cornerRadius: 9)).overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(Palette.hairline, lineWidth: 0.5) }
    }
}

/// A name on the left, with a few words about it if needed, and a control on the right.
struct GroupRow<Control: View>: View {
    let title: String, note: String
    @ViewBuilder let control: Control
    @Environment(\.rowHeight) private var height
    init(_ title: String, _ note: String = "", @ViewBuilder control: () -> Control) { self.title = title; self.note = note; self.control = control() }

    var body: some View {
        HStack(spacing: 14) {
            if !title.isEmpty || !note.isEmpty {
                VStack(alignment: .leading, spacing: 1) {
                    if !title.isEmpty { Text(title) }
                    if !note.isEmpty { Text(note).font(.system(size: 13)).foregroundStyle(Palette.soft).fixedSize(horizontal: false, vertical: true) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            control
        }.padding(.vertical, 6).modifier(RowLine(height: height))
    }
}

/// Anything else that takes a row of its own in a group.
struct RowLine: ViewModifier {
    var height: CGFloat = 38
    func body(content: Content) -> some View { content.frame(maxWidth: .infinity, minHeight: height, alignment: .leading).padding(.top, 1).overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 0.5) } }
}

struct GroupSwitch: View {
    let title: String, note: String
    @Binding var isOn: Bool
    init(_ title: String, _ note: String = "", isOn: Binding<Bool>) { self.title = title; self.note = note; _isOn = isOn }
    var body: some View { GroupRow(title, note) { Toggle(title, isOn: $isOn).toggleStyle(.switch).controlSize(.small).labelsHidden() } }
}

/// A pop-up button that is only text with two small arrows.
struct PopUp<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(value: Value, name: String)]
    var body: some View {
        Menu { Picker(title, selection: $selection) { ForEach(options, id: \.value) { Text($0.name).tag($0.value) } }.pickerStyle(.inline).labelsHidden() } label: {
            Text("\(options.first { $0.value == selection }?.name ?? "") \(Text(Image(systemName: "chevron.up.chevron.down")).font(.system(size: 10)).foregroundStyle(Palette.soft))").lineLimit(1)
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel(title).accessibilityValue(options.first { $0.value == selection }?.name ?? "")
    }
}

extension View {
    /// The soft background behind a time, a shortcut or a small field.
    func softField(_ width: CGFloat? = nil) -> some View { padding(.horizontal, 9).frame(minHeight: 24).frame(width: width).background(Palette.control, in: .rect(cornerRadius: 6)) }
}

/// Buttons in popovers and windows, the size macOS uses.
struct PanelButton: ButtonStyle {
    enum Kind { case plain, main, delete, link, danger }
    var kind = Kind.plain
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let bare = kind == .link || kind == .danger
        configuration.label.lineLimit(1).font(.system(size: 14, weight: kind == .main || kind == .delete ? .medium : .regular))
            .foregroundStyle(kind == .main ? Palette.onMain : kind == .delete ? Palette.white : kind == .danger ? Palette.danger : Palette.ink)
            .padding(.horizontal, bare ? 2 : 13).frame(minHeight: 26).background(kind == .main ? Palette.main : kind == .delete ? Palette.deleteButton : bare ? .clear : Palette.control, in: .rect(cornerRadius: 7))
            .opacity(enabled ? 1 : 0.45).contentShape(.rect).modifier(Press(down: configuration.isPressed))
    }
}

/// The Mac's own date and time field, without its box, on the soft background.
struct DateField: View {
    let title: String
    @Binding var date: Date
    /// Leave the day out for things that happen at a time.
    var timeOnly = false
    var body: some View { BareDatePicker(title: title, date: $date, timeOnly: timeOnly).fixedSize().softField() }
}

private struct BareDatePicker: NSViewRepresentable {
    let title: String
    @Binding var date: Date
    let timeOnly: Bool

    func makeNSView(context: Context) -> NSDatePicker {
        let p = NSDatePicker()
        p.datePickerStyle = .textField; p.isBezeled = false; p.isBordered = false; p.drawsBackground = false; p.focusRingType = .none
        p.datePickerElements = timeOnly ? .hourMinute : [.yearMonthDay, .hourMinute]; p.font = .monospacedDigitSystemFont(ofSize: 14, weight: .regular)
        p.target = context.coordinator; p.action = #selector(Coordinator.changed(_:)); p.setAccessibilityLabel(title); p.dateValue = date
        return p
    }
    func updateNSView(_ p: NSDatePicker, context: Context) { context.coordinator.set = { date = $0 }; if p.dateValue != date { p.dateValue = date } }
    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor final class Coordinator: NSObject {
        var set: (Date) -> Void = { _ in }
        @objc func changed(_ p: NSDatePicker) { set(p.dateValue) }
    }
}

/// A clock time with no date.
struct TimeField: View {
    let title: String
    @Binding var time: TimeOfDay
    private static let day = LocalDate(year: 2026, month: 1, day: 1)!
    var body: some View { DateField(title: title, date: Binding { Self.day.at(time) } set: { time = TimeOfDay($0) }, timeOnly: true) }
}
