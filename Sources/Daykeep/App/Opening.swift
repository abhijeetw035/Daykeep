import AppKit
import DaykeepDomain
import DaykeepServices
import SwiftUI

/// Small things kept outside the data, because they are needed before it has been read. `nil` in tests and in a run on a separate folder.
@MainActor enum Saved {
    static let defaults: UserDefaults? = AppPaths.isOverridden || Bundle.main.bundleIdentifier?.hasPrefix("com.daykeep.") != true ? nil : .standard

    /// The look, so the first frame is right. The real setting is in the data, and wins if the two differ.
    static func keep(_ theme: AppSettings.Theme, _ dark: AppSettings.DarkTheme) {
        if defaults?.string(forKey: "lookTheme") != theme.rawValue { defaults?.set(theme.rawValue, forKey: "lookTheme") }
        if defaults?.string(forKey: "lookDark") != dark.rawValue { defaults?.set(dark.rawValue, forKey: "lookDark") }
    }
    static func applyLook() {
        if let t = defaults?.string(forKey: "lookTheme").flatMap(AppSettings.Theme.init(rawValue:)), t != .system { NSApp.appearance = NSAppearance(named: t == .dark ? .darkAqua : .aqua) }
        if let d = defaults?.string(forKey: "lookDark").flatMap(AppSettings.DarkTheme.init(rawValue:)) { DarkChoice.shared.theme = d }
    }

    /// How tall the Standup card was, so its place can be kept while it is worked out.
    static var standupHeight: CGFloat { get { CGFloat(defaults?.double(forKey: "standupHeight") ?? 0) } set { if abs(newValue - standupHeight) > 1 { defaults?.set(Double(newValue), forKey: "standupHeight") } } }
}

/// How Daykeep opens. Sunrise plays once, on the very first launch without any data. Every other launch is Quick.
/// Neither holds anything up: keys and clicks work from the first moment, and end it.
@MainActor @Observable final class Opening {
    static let shared = Opening()
    enum Kind { case none, quick, sunrise, fade }

    private(set) var kind = Kind.none
    /// The page is where it belongs, or on its way there.
    private(set) var arrived = true
    /// Nothing is moving any more.
    private(set) var settled = true
    private(set) var logoShown = false
    private(set) var sunUp = false
    private(set) var logoGone = false
    @ObservationIgnored private var began = false
    @ObservationIgnored private var ended = false
    @ObservationIgnored private var steps: Task<Void, Never>?
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var typed: [NSEvent] = []
    @ObservationIgnored private var delivering = false

    var showsLogo: Bool { kind == .sunrise && !settled }

    /// Decides what plays, before the data is opened: that would create the file.
    func plan(_ paths: AppPaths, atLogin: Bool, _ nav: Navigator) {
        kind = Self.choose(isNew: paths.isNew, atLogin: atLogin, reduced: Ticking.reduced, asked: Self.asked, claim: Self.claimSunrise)
        guard kind != .none else { return }
        arrived = false; settled = false
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] e in
            nonisolated(unsafe) let event = e // monitors are called on the main thread
            nonisolated(unsafe) var out: NSEvent? = e
            MainActor.assumeIsolated { if let self { out = self.handle(event, nav) } }
            return out
        }
    }

    static func choose(isNew: Bool, atLogin: Bool, reduced: Bool, asked: Bool, claim: () -> Bool) -> Kind {
        if atLogin { return .none }
        if reduced { return .fade }
        return asked || isNew && claim() ? .sunrise : .quick
    }

    /// `-showSunrise YES`, only in development builds. It saves nothing.
    private static var asked: Bool {
        #if DEBUG || DAYKEEP_TEST
        UserDefaults.standard.bool(forKey: "showSunrise")
        #else
        false
        #endif
    }

    /// Says that Sunrise has been shown, before it starts. If that can't be read or saved, it doesn't play.
    private static func claimSunrise() -> Bool {
        guard let d = Saved.defaults else { return true }
        guard d.object(forKey: "sunriseShown") == nil else { return false }
        d.set(true, forKey: "sunriseShown")
        return d.synchronize() && d.bool(forKey: "sunriseShown")
    }

    /// The page has been made. It starts to move once it has been drawn in its first place.
    func begin(_ nav: Navigator) {
        guard !began else { return }
        began = true
        guard kind != .none, !settled else { return }
        steps = Task { [weak self] in
            guard let self else { return }
            func wait(_ s: Double) async -> Bool { try? await Task.sleep(for: .seconds(s)); return !Task.isCancelled }
            if kind == .sunrise {
                withAnimation(.easeOut(duration: 0.16)) { logoShown = true }
                withAnimation(.timingCurve(0.2, 0.9, 0.25, 1, duration: 0.52).delay(0.12)) { sunUp = true }
                guard await wait(0.76) else { return }
                withAnimation(.easeIn(duration: 0.2)) { logoGone = true }
                guard await wait(0.04) else { return }
                arrived = true
                guard await wait(0.44) else { return }
                nav.compose()
            } else {
                arrived = true
                guard await wait(0.27) else { return }
            }
            end(); stopWatching()
        }
    }

    /// Everything in its place, now.
    private func end() {
        steps?.cancel(); steps = nil; ended = true
        var t = Transaction(animation: nil); t.disablesAnimations = true
        withTransaction(t) { arrived = true; settled = true }
    }

    private func stopWatching() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }

    /// A click or key ends the opening and still does its job. Typing goes into the add field.
    private func handle(_ e: NSEvent, _ nav: Navigator) -> NSEvent? {
        guard let w = e.window ?? NSApp.windows.first(where: MainWindow.isMain), MainWindow.isMain(w) else { return e }
        if !ended { end() }
        guard e.type == .keyDown, e.modifierFlags.isDisjoint(with: [.command, .control]) else { if !delivering { stopWatching() }; return e }
        // Once one letter is on its way, everything typed after it follows in order.
        if !delivering { guard Self.isText(e), !(w.firstResponder is NSTextView) else { stopWatching(); return e } }
        typed.append(e)
        if !delivering { delivering = true; Task { await self.deliver(w, nav) } }
        return nil
    }

    private func deliver(_ w: NSWindow, _ nav: Navigator) async {
        for _ in 0..<500 where !began { try? await Task.sleep(for: .milliseconds(10)) }
        nav.compose()
        for _ in 0..<100 where !(w.firstResponder is NSTextView) { try? await Task.sleep(for: .milliseconds(10)) }
        // One at a time: the field takes in each letter before the next one comes.
        while !typed.isEmpty { w.sendEvent(typed.removeFirst()); try? await Task.sleep(for: .milliseconds(4)) }
        delivering = false; stopWatching()
    }

    static func isText(_ e: NSEvent) -> Bool { e.characters?.unicodeScalars.first.map { $0.value >= 0x20 && $0.value != 0x7F && !(0xF700...0xF8FF).contains($0.value) } ?? true } // no characters: the first half of an accent

    // MARK: How each part comes in

    /// Today first and almost at once. Everything is still within 0.3 seconds.
    func fade(_ order: Int?) -> Animation {
        switch kind {
        case .none, .fade: .easeOut(duration: 0.2)
        case .sunrise: .timingCurve(0.32, 0.72, 0, 1, duration: 0.3).delay(delay(order))
        case .quick: order == 0 ? .easeOut(duration: 0.08) : .timingCurve(0.32, 0.72, 0, 1, duration: 0.2).delay(delay(order))
        }
    }
    func move(_ order: Int?) -> Animation { .timingCurve(0.32, 0.72, 0, 1, duration: kind == .sunrise ? 0.3 : 0.2).delay(delay(order)) }
    /// Only the first few cards wait for each other. The rest are out of sight.
    private func delay(_ order: Int?) -> Double { Double(min(order ?? 0, kind == .sunrise ? 3 : 4)) * (kind == .sunrise ? 0.03 : 0.015) }
    var rise: CGFloat { kind == .sunrise ? 18 : kind == .quick ? 12 : 0 }

    /// The app was started by macOS at login, not by you.
    static var startedAtLogin: Bool {
        NSAppleEventManager.shared().currentAppleEvent.map { $0.eventID == kAEOpenApplication && $0.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem } ?? false
    }
}

private struct Enters: ViewModifier {
    /// Its turn. Without one, it fades in where it is.
    let order: Int?
    func body(content: Content) -> some View {
        let o = Opening.shared
        // The last hundredth of a percent is what lets a key or click end the animation at once: a new value, without one.
        content.opacity(o.settled ? 1 : o.arrived ? 0.9999 : 0).animation(o.fade(order), value: o.arrived && !o.settled)
            .offset(y: o.settled || order == nil ? 0 : o.arrived ? 0.001 : o.rise).animation(o.move(order), value: o.arrived && !o.settled)
    }
}

extension View {
    /// Comes in when Daykeep opens. Does nothing afterwards.
    func enters(_ order: Int? = nil) -> some View { modifier(Enters(order: order)) }
}

/// The logo in its three original layers, with the sun coming up out of the pocket.
struct SunriseLogo: View {
    private static let size: CGFloat = 220
    private static let layers: [NSImage] = ["1-background", "2-sun", "3-pocket"].compactMap { n in Self.folder.flatMap { NSImage(contentsOf: $0.appending(path: "\(n).svg")) } }
    /// In the app, or in the source folder when run from tests.
    private static var folder: URL? {
        if let inApp = Bundle.main.url(forResource: "Logo", withExtension: nil) { return inApp }
        #if DEBUG
        return URL(filePath: #filePath).appending(path: "../../../../Resources/Logo").standardizedFileURL
        #else
        return nil
        #endif
    }

    var body: some View {
        let o = Opening.shared
        if Self.layers.count == 3 {
            ZStack {
                layer(0)
                layer(1).offset(y: o.sunUp ? 0 : Self.size * 0.45)
                layer(2)
            }
            .frame(width: Self.size, height: Self.size).clipShape(.rect(cornerRadius: Self.size * 0.225, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 5, y: 3).compositingGroup() // fades as one picture, or the sun would show through the pocket
            .scaleEffect(o.logoGone ? 1.06 : o.logoShown ? 1 : 0.94).opacity(o.logoShown && !o.logoGone ? 1 : 0)
            .accessibilityHidden(true)
        }
    }

    private func layer(_ i: Int) -> some View { Image(nsImage: Self.layers[i]).resizable().frame(width: Self.size, height: Self.size) }
}

/// Before the data is there: only the window's own colour. If it takes unusually long, a sign that something is happening.
struct PlainWindow: View {
    @State private var slow = false
    var body: some View {
        Palette.background.overlay { if slow { ProgressView() } }.ignoresSafeArea().frame(minWidth: 700, minHeight: 500).daykeepText()
            .task { try? await Task.sleep(for: .seconds(1.5)); if !Task.isCancelled { slow = true } }
    }
}

/// The data is there but can't be read. Nothing is changed until you choose.
struct UnreadableData: View {
    let problem: DataStore.Unreadable
    @Environment(AppContainer.self) private var container

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "externaldrive.badge.exclamationmark").font(.system(size: 38)).foregroundStyle(Palette.soft).accessibilityHidden(true)
            Text("Daykeep can’t read your tasks").font(Heading.page).accessibilityAddTraits(.isHeader)
            Text("The file with your tasks is still there, and Daykeep has not changed it. \(problem.reason)").foregroundStyle(Palette.soft).multilineTextAlignment(.center)
            HStack(spacing: 10) {
                Button("Show the file") { NSWorkspace.shared.activateFileViewerSelecting([problem.file]) }.buttonStyle(BoxButton())
                Button("Try again") { Task { await container.tryAgain() } }.buttonStyle(BoxButton())
                if let b = problem.backup { Button("Use the backup from \(DayFormat.day(LocalDate(b.saved), today: LocalDate(Date())))") { Task { await container.tryAgain(recovering: true) } }.buttonStyle(BoxButton(kind: .main)) }
                else { Button("Start with an empty Board") { Task { await container.tryAgain(recovering: true) } }.buttonStyle(BoxButton()) }
            }.fixedSize().padding(.top, 6)
            Text(problem.backup == nil ? "No backup was found. If you start empty, the old file is kept next to the new one." : "If you use the backup, the old file is kept next to it.").note().multilineTextAlignment(.center)
        }.frame(maxWidth: 520).padding(40).frame(minWidth: 700, maxWidth: .infinity, minHeight: 500, maxHeight: .infinity).background(Palette.background).ignoresSafeArea().daykeepText()
    }
}
