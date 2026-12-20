import SwiftUI
import UniformTypeIdentifiers

struct SSHSidebar: View {
    var quick = false
    var openLocal: (() -> Void)?
    private var launcher: Bool { openLocal != nil }
    let connect: (SSHProfile, SSHOpen) -> Void
    @ObservedObject private var store = SSHStore.shared
    @Environment(\.dismiss) private var dismiss
    @AppStorage("sshClosed") private var closed = Data()
    @State private var query = ""
    @State private var selected: UUID?
    @State private var editor: SSHProfile?
    @State private var deleting: SSHProfile?
    @State private var folder: String?
    @State private var folderName = ""
    @State private var removeGroup: String?
    @State private var preview: SSHPreview?
    @State private var busy = false
    @State private var targets = [SSHDropArea]()
    @GestureState private var landing: CGPoint?
    private var library: SSHLibrary { store.library }
    private var collapsed: Set<String> {
        (try? JSONDecoder().decode(Set<String>.self, from: closed)) ?? []
    }
    private var searching: Bool { quick || !query.isEmpty }
    private var matches: [SSHProfile] {
        query.isEmpty ? library.profiles : library.profiles.filter { $0.matches(query) }
    }

    var body: some View {
        let grouped = Dictionary(grouping: library.profiles, by: \.group)
        let results = matches
        VStack(spacing: 0) {
            HStack {
                SSHSearch(query: $query, quick: quick || launcher, action: keyboard)
                if quick { Button(sshText("Cancel", "取消")) { dismiss() }.keyboardShortcut(.cancelAction) }
            }.padding(10)
            if !store.message.isEmpty {
                Button(store.message) { store.message = "" }.foregroundStyle(.orange).padding(5)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if searching {
                            ForEach(results) { p in row(p).id(p.id) }
                            if results.isEmpty { Text(sshText("No matches", "没有匹配项")).padding() }
                        } else {
                            section(
                                "#favorites", sshText("Favorites", "收藏"), "star",
                                library.profiles.filter(\.favorite))
                            section(
                                "#recent", sshText("Recent", "最近连接"), "clock",
                                library.recent.compactMap { id in library.profiles.first { $0.id == id } })
                            ForEach(orderedGroups, id: \.self) { path in
                                section(
                                    path, path.components(separatedBy: "/").last ?? path, "folder",
                                    grouped[path] ?? []
                                )
                                .padding(.leading, CGFloat(min(5, path.split(separator: "/").count - 1)) * 10)
                            }
                            section(
                                "", sshText("Ungrouped", "未分组"), "tray",
                                grouped[""] ?? [])
                            if library.profiles.isEmpty && store.ready {
                                VStack(spacing: 8) {
                                    Image(systemName: "server.rack").font(.largeTitle)
                                    Text(sshText("No servers yet", "还没有服务器")).foregroundStyle(.secondary)
                                    Button(sshText("Add Server…", "添加服务器…")) { editor = SSHProfile() }
                                    importMenu
                                }.frame(maxWidth: .infinity).padding(.vertical, 28)
                            }
                        }
                    }.padding(.horizontal, 8)
                }
                .coordinateSpace(name: "sshList")
                .onPreferenceChange(SSHDropAreas.self) { targets = $0 }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 6, coordinateSpace: .named("sshList"))
                        .updating($landing) { value, location, _ in location = value.location }
                        .onEnded { value in
                            guard let source = targets.first(where: { $0.frame.contains(value.startLocation) }),
                                let target = targets.first(where: { $0.frame.contains(value.location) }),
                                source != target
                            else { return }
                            move(source, to: target)
                        }
                )
                .onChange(of: selected) { id in if let id { proxy.scrollTo(id) } }
            }
            if !quick {
                Divider()
                HStack {
                    Menu {
                        Button(sshText("New Server…", "新增服务器…")) { editor = SSHProfile() }
                        Button(sshText("New Group…", "新建分组…")) { editGroup("") }
                    } label: {
                        Image(systemName: "plus")
                    }.menuStyle(.borderlessButton).fixedSize()
                    Menu {
                        imports
                        Divider()
                        Button(sshText("Export JSON…", "导出 JSON…")) { export() }
                    } label: {
                        Image(systemName: "gearshape")
                    }.menuStyle(.borderlessButton).fixedSize()
                    if busy { ProgressView().controlSize(.small) }
                    Spacer()
                    Text("\(library.profiles.count)").foregroundStyle(.secondary).monospacedDigit()
                    if let openLocal {
                        Button(action: openLocal) {
                            Label(sshText("Local Terminal", "本地终端"), systemImage: "terminal")
                        }
                    } else {
                        Button {
                            SSHIntegration.shared.toggle()
                        } label: {
                            Image(systemName: "sidebar.left")
                        }.buttonStyle(.plain)
                    }
                }.padding(10).disabled(!store.ready || busy)
            }
        }
        .onChange(of: query) { _ in selected = matches.first?.id }
        .sheet(item: $editor) { original in
            SSHEditor(profile: original, groups: library.groups) { p in
                store.change { data in
                    if let i = data.profiles.firstIndex(where: { $0.id == p.id }) {
                        data.profiles[i] = p
                    } else {
                        data.profiles.append(p)
                    }
                }
            }
        }
        .sheet(item: $preview) { SSHImportView(preview: $0) }
        .alert(sshText("Group path", "分组路径"), isPresented: present($folder), presenting: folder) { old in
            TextField("Team/Dev", text: $folderName)
            Button(sshText("Save", "保存")) {
                let path = folderName.trimmingCharacters(in: .whitespaces)
                store.change { data in
                    guard !path.isEmpty, !path.hasPrefix("#"), !data.groups.contains(path) else {
                        throw SSHError.invalid
                    }
                    if old.isEmpty { data.ensure(path) } else { try data.moveGroup(old, to: path) }
                }
            }
            Button(sshText("Cancel", "取消"), role: .cancel) {}
        } message: { _ in
            Text(sshText("Use / for subgroups", "使用 / 创建多级分组"))
        }
        .alert(
            sshText("Delete server?", "删除服务器？"), isPresented: present($deleting), presenting: deleting
        ) { p in
            Button(sshText("Delete", "删除"), role: .destructive) {
                store.change {
                    $0.profiles.removeAll { $0.id == p.id }
                    $0.recent.removeAll { $0 == p.id }
                }
            }
            Button(sshText("Cancel", "取消"), role: .cancel) {}
        } message: {
            Text($0.name)
        }
        .alert(
            sshText("Delete group and subgroups?", "删除分组及子分组？"), isPresented: present($removeGroup),
            presenting: removeGroup
        ) { path in
            Button(sshText("Keep Servers", "保留服务器")) { store.change { try $0.moveGroup(path, to: "") } }
            Button(sshText("Delete All", "一并删除服务器"), role: .destructive) {
                store.change { try $0.moveGroup(path, to: "", deleteContents: true) }
            }
            Button(sshText("Cancel", "取消"), role: .cancel) {}
        } message: {
            Text($0)
        }
    }

    private func present<T>(_ value: Binding<T?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }

    private func keyboard(_ key: Int) {
        let list = matches
        guard !list.isEmpty else { return }
        let i = list.firstIndex { $0.id == selected }
        if key == 0 {
            guard searching || i != nil else { return }
            connect(list[i ?? 0], .tab)
        } else {
            selected = list[min(list.count - 1, max(0, (i ?? -1) + key))].id
        }
    }

    private var orderedGroups: [String] {
        let children = Dictionary(grouping: library.groups, by: SSHLibrary.parent)
        let hidden = collapsed
        func visit(_ path: String) -> [String] {
            (children[path] ?? []).flatMap { [$0] + (hidden.contains($0) ? [] : visit($0)) }
        }
        return visit("")
    }
    private func editGroup(_ path: String, child: Bool = false) {
        folderName = path + (child ? "/" : "")
        folder = child ? "" : path
    }
    private func section(_ path: String, _ name: String, _ icon: String, _ items: [SSHProfile])
        -> some View {
        let closedNow = collapsed.contains(path)
        let real = !path.isEmpty && !path.hasPrefix("#")
        return Group {
            Button {
                var paths = collapsed
                if closedNow { paths.remove(path) } else { paths.insert(path) }
                closed = (try? JSONEncoder().encode(paths)) ?? Data()
            } label: {
                HStack {
                    Image(systemName: closedNow ? "chevron.right" : "chevron.down").font(.caption2).frame(
                        width: 10)
                    Image(systemName: icon)
                    Text(name).lineLimit(1)
                    Spacer()
                    Text("\(items.count)").font(.caption.monospacedDigit())
                }.font(.callout.weight(.medium)).foregroundStyle(.secondary).padding(6).contentShape(
                    Rectangle())
            }.buttonStyle(.plain)
                .contextMenu {
                    if real {
                        Button(sshText("New Server…", "新增服务器…")) { editor = SSHProfile(group: path) }
                        Button(sshText("Add Subgroup…", "添加子分组…")) { editGroup(path, child: true) }
                        Button(sshText("Rename or Move…", "重命名或移动…")) { editGroup(path) }
                        Button(sshText("Delete…", "删除…"), role: .destructive) { removeGroup = path }
                    }
                }
                .background(dropArea(path, nil))
            if !closedNow {
                LazyVStack(spacing: 2) {
                    ForEach(items) { row($0).id(path + $0.id.uuidString) }
                }.id(path)
            }
        }
    }
    private func row(_ p: SSHProfile) -> some View {
        HStack {
            Image(systemName: p.favorite ? "star.fill" : "server.rack").foregroundStyle(
                sshColors[p.color])
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name).lineLimit(1)
                Text(p.address).lineLimit(1).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }.padding(6).background(
            selected == p.id ? Color.accentColor.opacity(0.22) : .clear,
            in: RoundedRectangle(cornerRadius: 6)
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { connect(p, .tab) }
        .onTapGesture { selected = p.id }
        .contextMenu {
            ForEach(launcher ? [.window] : SSHOpen.allCases, id: \.self) { mode in
                Button(mode.label) { connect(p, mode) }
            }
            Divider()
            Button(sshText("Edit…", "编辑…")) { editor = p }
            Button(sshText("Duplicate…", "创建副本…")) {
                var copy = p
                copy.id = UUID()
                copy.name += " 2"
                editor = copy
            }
            Button(p.favorite ? sshText("Unfavorite", "取消收藏") : sshText("Favorite", "收藏")) {
                update(p) { $0.favorite.toggle() }
            }
            Menu(sshText("Move to", "移至")) {
                ForEach([""] + library.groups, id: \.self) { path in
                    Button(path.isEmpty ? sshText("Ungrouped", "未分组") : path) {
                        update(p) { $0.group = path }
                    }
                }
            }
            Button(sshText("Copy Address", "复制地址")) { copy(p.host.isEmpty ? p.alias : p.host) }
            Button(sshText("Copy SSH Command", "复制 SSH 命令")) {
                if let cmd = try? SSHCommandBuilder.command(p) { copy(cmd) }
            }
            Divider()
            Button(sshText("Delete…", "删除…"), role: .destructive) { deleting = p }
        }
        .background(dropArea(p.group, p.id))
    }
    private func copy(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }
    private func update(_ p: SSHProfile, _ edit: (inout SSHProfile) -> Void) {
        store.change { data in
            if let i = data.profiles.firstIndex(where: { $0.id == p.id }) { edit(&data.profiles[i]) }
        }
    }
    private func dropArea(_ path: String, _ id: UUID?) -> some View {
        GeometryReader { geometry in
            let frame = geometry.frame(in: .named("sshList"))
            let highlight = landing.map(frame.contains) ?? false
            RoundedRectangle(cornerRadius: 6)
                .fill(highlight ? Color.accentColor.opacity(0.2) : .clear)
                .preference(key: SSHDropAreas.self, value: [SSHDropArea(path: path, id: id, frame: frame)])
        }
    }

    private func move(_ source: SSHDropArea, to target: SSHDropArea) {
        let path = target.path
        let before = target.id
        store.change { data in
            if source.id == nil, before == nil, let i = data.groups.firstIndex(of: source.path),
                let j = data.groups.firstIndex(of: path),
                SSHLibrary.parent(source.path) == SSHLibrary.parent(path) {
                data.groups.move(fromOffsets: [i], toOffset: j + (i < j ? 1 : 0))
            } else if let i = data.profiles.firstIndex(where: { $0.id == source.id }) {
                if path == "#favorites" {
                    data.profiles[i].favorite = true
                    return
                }
                guard !path.hasPrefix("#") else { return }
                data.profiles[i].group = path
                let j = data.profiles.firstIndex { $0.id == before } ?? data.profiles.count
                data.profiles.move(
                    fromOffsets: [i], toOffset: min(data.profiles.count, j + (i < j ? 1 : 0)))
            }
        }
    }
    private var importMenu: some View {
        Menu(sshText("Import…", "导入…")) { imports }.fixedSize().disabled(busy)
    }
    @ViewBuilder private var imports: some View {
        Button("OpenSSH (~/.ssh/config)") { load { try SSHImport.openSSH() } }
        Button("Tabby") { load { try SSHImport.tabby() } }
        Button(sshText("Import JSON…", "导入 JSON…")) {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.json]
            if panel.runModal() == .OK, let url = panel.url { load { try SSHStorage.read(url) } }
        }
    }
    private func load(_ read: @escaping () throws -> SSHLibrary) {
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = try? read()
            DispatchQueue.main.async {
                busy = false
                if let result {
                    preview = SSHPreview(data: result)
                } else {
                    store.message = sshText("Cannot import this file", "无法导入此文件")
                }
            }
        }
    }
    private func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "SSH.json"
        if panel.runModal() == .OK, let url = panel.url {
            let snapshot = library
            DispatchQueue.global(qos: .utility).async {
                do { try SSHStorage.write(snapshot, to: url) } catch {
                    DispatchQueue.main.async { store.message = sshText("Export failed", "导出失败") }
                }
            }
        }
    }
}

private struct SSHSearch: NSViewRepresentable {
    @Binding var query: String
    let quick: Bool
    let action: (Int) -> Void
    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: SSHSearch
        init(_ parent: SSHSearch) { self.parent = parent }
        func controlTextDidChange(_ obj: Notification) {
            if let field = obj.object as? NSSearchField { parent.query = field.stringValue }
        }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveDown(_:)): parent.action(1)
            case #selector(NSResponder.moveUp(_:)): parent.action(-1)
            case #selector(NSResponder.insertNewline(_:)): parent.action(0)
            default: return false
            }
            return true
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSSearchField {
        let view = NSSearchField()
        view.placeholderString = sshText("Search servers", "搜索服务器")
        view.delegate = context.coordinator
        if quick { DispatchQueue.main.async { view.window?.makeFirstResponder(view) } }
        return view
    }
    func updateNSView(_ view: NSSearchField, context: Context) {
        context.coordinator.parent = self
        if view.stringValue != query { view.stringValue = query }
    }
}

private struct SSHDropArea: Equatable {
    let path: String
    let id: UUID?
    let frame: CGRect
}

private struct SSHDropAreas: PreferenceKey {
    static let defaultValue = [SSHDropArea]()
    static func reduce(value: inout [SSHDropArea], nextValue: () -> [SSHDropArea]) {
        value.append(contentsOf: nextValue())
    }
}
