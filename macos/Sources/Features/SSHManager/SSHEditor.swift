import SwiftUI

let sshColors: [Color] = [.secondary, .red, .orange, .yellow, .green, .blue, .purple]

struct SSHEditor: View {
    @State var profile: SSHProfile
    let groups: [String]
    let save: (SSHProfile) -> Void
    @Environment(\.dismiss) var dismiss
    @State private var port = ""

    var body: some View {
        VStack {
            Form {
                Section {
                    TextField(sshText("Name", "连接名称"), text: $profile.name)
                    TextField("Host / IP", text: $profile.host)
                    TextField("SSH Host Alias", text: $profile.alias)
                    if !profile.alias.isEmpty {
                        Toggle(sshText("Use OpenSSH settings", "继承 OpenSSH 配置"), isOn: $profile.inherit)
                    }
                    Group {
                        TextField(sshText("Port", "端口"), text: $port)
                        TextField(sshText("Username", "用户名"), text: $profile.user)
                        TextField("ProxyJump", text: $profile.jump)
                        HStack {
                            TextField(sshText("Identity file", "私钥路径"), text: $profile.key)
                            Button("…") {
                                let panel = NSOpenPanel()
                                if panel.runModal() == .OK { profile.key = panel.url?.path ?? "" }
                            }
                        }
                    }.disabled(profile.inherit && !profile.alias.isEmpty)
                    Picker(sshText("Authentication", "认证方式"), selection: $profile.auth) {
                        Text(sshText("Automatic", "自动")).tag(SSHProfile.Auth.automatic)
                        Text(sshText("Public key", "公钥")).tag(SSHProfile.Auth.key)
                        Text("SSH Agent").tag(SSHProfile.Auth.agent)
                        Text(sshText("Interactive password", "交互式密码")).tag(SSHProfile.Auth.password)
                    }
                }
                Section {
                    Picker(sshText("Group", "分组"), selection: $profile.group) {
                        Text(sshText("Ungrouped", "未分组")).tag("")
                        ForEach(groups, id: \.self) { Text($0).tag($0) }
                    }
                    TextField(sshText("Notes (no secrets)", "备注（请勿填入凭据）"), text: $profile.notes)
                    Toggle(sshText("Favorite", "收藏"), isOn: $profile.favorite)
                    HStack {
                        Text(sshText("Label", "标签"))
                        Spacer()
                        ForEach(sshColors.indices, id: \.self) { index in
                            Button {
                                profile.color = index
                            } label: {
                                Image(systemName: profile.color == index ? "checkmark.circle.fill" : "circle.fill")
                                    .foregroundStyle(sshColors[index])
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }.formStyle(.grouped)
            HStack {
                if !profile.valid {
                    Text(sshText("Check name, host, port and key path", "请检查名称、主机、端口和密钥路径")).foregroundStyle(
                        .secondary)
                }
                Spacer()
                Button(sshText("Cancel", "取消")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(sshText("Save", "保存")) {
                    save(profile)
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(!profile.valid)
            }.padding()
        }.frame(width: 500, height: 590)
            .onAppear { port = String(profile.port) }
            .onChange(of: port) { profile.port = Int($0) ?? 0 }
    }
}
