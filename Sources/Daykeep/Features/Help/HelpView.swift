import SwiftUI

/// One help page, read from a Markdown file in the app.
struct HelpTopic: Identifiable, Equatable {
    enum Block: Equatable { case heading(String), text(String), bullet(String), row([String]) }
    let id: String, title: String, blocks: [Block]

    init?(id: String, markdown: String) {
        var blocks: [Block] = [], title: String?
        for line in markdown.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }) where !line.isEmpty {
            if line.hasPrefix("## ") { blocks.append(.heading(String(line.dropFirst(3)))) }
            else if line.hasPrefix("# ") { title = String(line.dropFirst(2)) }
            else if line.hasPrefix("- ") { blocks.append(.bullet(String(line.dropFirst(2)))) }
            else if line.hasPrefix("|") {
                let cells = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
                if !cells.allSatisfy({ $0.allSatisfy { $0 == "-" } }) { blocks.append(.row(cells)) }
            } else { blocks.append(.text(line)) }
        }
        guard let title else { return nil }
        self.id = id; self.title = title; self.blocks = blocks
    }

    /// Every word typed has to be somewhere on the page.
    func matches(_ query: String) -> Bool {
        let all = ([title] + blocks.map(\.plain)).joined(separator: " ")
        return query.split(whereSeparator: \.isWhitespace).allSatisfy { all.localizedCaseInsensitiveContains($0) }
    }

    static let all: [HelpTopic] = load()

    static func load() -> [HelpTopic] {
        guard let folder, let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return [] }
        return files.filter { $0.pathExtension == "md" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap { f in (try? String(contentsOf: f, encoding: .utf8)).flatMap { HelpTopic(id: f.deletingPathExtension().lastPathComponent, markdown: $0) } }
    }

    private static var folder: URL? {
        if let inApp = Bundle.main.resourceURL?.appending(path: "Help"), FileManager.default.fileExists(atPath: inApp.path) { return inApp }
        #if DEBUG
        return URL(filePath: #filePath).appending(path: "../../../../../Resources/Help").standardizedFileURL // running without an app bundle
        #else
        return nil
        #endif
    }
}

extension HelpTopic.Block {
    var plain: String { switch self { case .heading(let s), .text(let s), .bullet(let s): s; case .row(let c): c.joined(separator: " ") } }
}

struct HelpView: View {
    var topics = HelpTopic.all
    @Environment(Navigator.self) private var nav
    @State private var query = ""

    var body: some View {
        @Bindable var nav = nav
        let found = topics.filter { $0.matches(query) }
        NavigationSplitView {
            List(found, selection: $nav.helpPage) { Text($0.title).tag($0.id) }.navigationSplitViewColumnWidth(min: 170, ideal: 200)
        } detail: {
            if let t = found.first(where: { $0.id == nav.helpPage }) ?? found.first { HelpPage(topic: t).id(t.id) } else { ContentUnavailableView.search(text: query) }
        }.searchable(text: $query, placement: .sidebar, prompt: "Search help").frame(minWidth: 640, minHeight: 420)
    }
}

struct HelpPage: View {
    let topic: HelpTopic

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 9) {
                Text(topic.title).font(Heading.settings).padding(.bottom, 4)
                ForEach(Array(topic.blocks.enumerated()), id: \.offset) { _, block in
                    switch block {
                    case .heading(let s): Text(s).font(Heading.day).padding(.top, 10)
                    case .text(let s): Text(Self.inline(s))
                    case .bullet(let s): HStack(alignment: .firstTextBaseline) { Text("•"); Text(Self.inline(s)) }
                    case .row(let cells): HStack(alignment: .firstTextBaseline) { ForEach(Array(cells.enumerated()), id: \.offset) { i, c in Text(Self.inline(c)).frame(maxWidth: i == 0 ? 230 : .infinity, alignment: .leading) } }.padding(.vertical, 2)
                    }
                }
            }.textSelection(.enabled).lineSpacing(2).padding(28).frame(maxWidth: 640, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
        }.background(Palette.background).daykeepText()
    }

    static func inline(_ s: String) -> AttributedString { (try? AttributedString(markdown: s)) ?? AttributedString(s) }
}
