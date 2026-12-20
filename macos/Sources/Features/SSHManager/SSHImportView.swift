import SwiftUI

struct SSHPreview: Identifiable {
    let id = UUID()
    let data: SSHLibrary
}
struct SSHImportView: View {
    let preview: SSHPreview
    @ObservedObject private var store = SSHStore.shared
    @Environment(\.dismiss) var dismiss
    @State private var selected = Set<UUID>()
    @State private var replace = false
    var body: some View {
        let rows = preview.data.profiles
        let existing = Set(store.library.profiles.map(\.fingerprint))
        VStack(alignment: .leading, spacing: 12) {
            Text(sshText("Review Import", "导入预览")).font(.title2)
            Text(
                sshText(
                    "Skipped where applicable: passwords, scripts, forwarding, extra keys, Match rules and invalid entries. Aliases use live OpenSSH settings.",
                    "适用时跳过密码、脚本、转发、额外密钥、Match 规则及无效条目。别名连接时使用实际 OpenSSH 配置。")
            ).font(.callout).foregroundStyle(.secondary)
            HStack {
                Button(sshText("All", "全选")) { selected = Set(rows.map(\.id)) }
                Button(sshText("None", "全不选")) { selected = [] }
                Spacer()
                Text("\(selected.count) / \(rows.count)")
            }
            List(rows) { p in
                Toggle(
                    isOn: Binding(
                        get: { selected.contains(p.id) },
                        set: { if $0 { selected.insert(p.id) } else { selected.remove(p.id) } })
                ) {
                    VStack(alignment: .leading) {
                        Text(
                            p.name + (existing.contains(p.fingerprint) ? sshText(" · Duplicate", " · 重复") : ""))
                        Text("\(p.address):\(p.port)   \(p.group)   \(p.key)").font(.caption).foregroundStyle(
                            .secondary)
                    }
                }
            }
            Toggle(sshText("Replace duplicates (otherwise skip)", "覆盖重复项（默认跳过）"), isOn: $replace)
            HStack {
                Spacer()
                Button(sshText("Cancel", "取消")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(sshText("Import", "导入")) {
                    store.change { $0.merge(preview.data, selected: selected, replace: replace) }
                    dismiss()
                }.disabled(selected.isEmpty && preview.data.groups.isEmpty)
            }
        }.padding(20).frame(width: 570, height: 480).onAppear { selected = Set(rows.map(\.id)) }
    }
}
