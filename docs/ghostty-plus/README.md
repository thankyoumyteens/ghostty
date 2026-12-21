# Ghostty Plus

基于 Ghostty 1.4.1-dev（基线 `5707cac28`）的个人 macOS 构建。使用原生终端、标签、分屏和系统 OpenSSH。Quick Terminal 沿用上游布局。

## 使用

- 默认启动时恢复主窗口大小和位置，左侧显示 SSH 服务器，右侧显示连接提示，不创建本地终端。双击服务器或搜索后按回车，首次连接直接在右侧打开，后续连接在新标签页打开。需要本地 Shell 时点“本地终端”或按 ⌘N。已有窗口恢复、指定启动命令和 `initial-window = false` 仍按原有配置处理。

- ⌥⌘S 切换侧边栏，拖动右沿调整宽度。⌥⌘K 打开快速连接，⌘K 保持清屏。可在系统设置 → 键盘 → 键盘快捷键 → App 快捷键中选中 Ghostty Plus，按 SSH 菜单中的实际标题修改快捷键。
- 点击底部加号新建服务器或分组。路径 `Team/Dev` 表示两级分组。右键可复制、编辑、收藏、移动、复制命令和地址。拖放到同级项进行排序，拖放到组标题移动服务器。删除父组时可将全部后代服务器移到未分组。
- 搜索支持名称、域名、IP、别名、用户、分组和备注。使用上下键和回车，或双击新开标签页。右键可选择窗口、向右或向下分屏。通过 SSH 菜单重新连接上次服务器，会新开标签页。最近列表记录启动尝试，包含失败的连接。
- 从 SSH 管理器打开的连接断开后（包括远端执行 `exit`），按回车或任意输入键在原位置重连。等待时用 ⌘W 关闭。手动输入和复制的 SSH 命令保持原有行为。
- SSH 管理器每次连接和重连时，在同一会话内通过远端 `infocmp xterm-ghostty` 检查终端描述。可用时保留 `xterm-ghostty`，缺少描述或检测工具时使用 `xterm-256color`。检测适用于提供 `sh` 和登录 Shell 的交互式服务器。自定义 TERM、RemoteCommand 和无终端会话沿用原配置。手动执行的 SSH 命令不经过检测。
- 使用别名时默认以当前 OpenSSH 配置为准。取消继承后才显式传入端口、用户、跳板和密钥路径。别名优先于 Host。密钥栏只填绝对路径或以 `~/` 开头的路径。密码只在终端中由 OpenSSH 交互询问。不要在名称、备注、分组、地址或其他普通字段填写凭据。
- 齿轮菜单可预览 OpenSSH、Tabby 和 JSON，勾选后才会导入。默认按 ID 或目标、端口和用户组合跳过重复项，选择覆盖会替换匹配的记录。导入不会发起连接。使用导出保存 JSON 快照。
- 导入 Tabby 时，如果名称与 OpenSSH 的 Host 别名一致，且地址、端口、用户名和密钥路径都匹配，连接会自动使用该别名并继承保活等设置。匹配失败或无法读取配置时保留原来的直连方式。已有直连记录可在编辑器的 SSH Host Alias 中填入对应别名并开启继承。

## 构建、验证和安装

本机使用 Apple Silicon、macOS 27.3、Xcode 27.0、Zig 0.17.0 和 gettext。安装完整 Xcode，确保 `xcode-select -p` 指向其 Developer 目录，运行 `xcodebuild -downloadComponent MetalToolchain` 安装缺失的 Metal 工具。Zig 版本以 `build.zig.zon` 为准。Homebrew 可安装 gettext、nushell、swiftlint。Tabby 导入需要系统 Ruby 和 Psych。首次构建需要下载 Zig 依赖及 Xcode 锁定的 Sparkle 包。

```sh
scripts/test-ssh.sh
scripts/build-local.sh
scripts/install-local.sh
open '/Applications/Ghostty Plus.app'
```

可选 `scripts/test-ssh.sh --local` 只读解析本机两个来源，只输出数量。普通测试使用隔离的临时文件。核心为 ReleaseFast 原生架构，App 通过 `macos/build.nu --native --configuration ReleaseLocal` 本地签名。安装前正常退出已安装的定制版。安装脚本只替换指定的 Plus 包，先验证暂存副本，再备份旧版，失败时回退。上次版本的 Previous.zip 在 Plus 数据目录的 Backups 子目录中。安装验证成功后，脚本会将重复的构建产物及解压的旧版移入废纸篓。再次安装前请重新构建。请勿覆盖官方应用。

## 数据与架构

- 配置位于 `~/Library/Application Support/com.walter.ghostty/config.ghostty`。macOS 的 XDG 子目录使用 `ghostty-plus`。保留 `auto-update = off`。偏好与窗口恢复由独立应用标识管理。
- 同目录下 `SSH/profiles.json` 为版本 1 的 Codable 数据，含服务器、分组、收藏和最近记录。串行后台写入，文件权限 0600。写入前备份上一个有效版本至 `profiles.json.bak`。损坏时尝试读取备份，下次保存前保留损坏文件。未知版本拒绝写入。恢复时先退出应用并保留整个 SSH 目录副本。
- `macos/Sources/Features/SSHManager` 下的 SSHLibrary 管理模型、分组、搜索和命令参数，SSHStore 负责持久化，SSHSidebar、SSHEditor 与 SSHImportView 提供 UI，SSHImport 解析配置，SSHIntegration 负责菜单和原有 TerminalController 接入。Ghostty 的嵌入接口只接收 shell 字符串，参数校验后逐项单引号转义。macOS 核心已添加 exec，不能重复添加。
- `src/build_config.zig` 和 `src/config/file_load.zig` 仅隔离 macOS 路径。Xcode 工程与 Info.plist 设置产品、服务、UTI 和本地构建标志。无新增 URL Scheme。IntentPermission、NSPasteboard+Extension 和 SurfaceView+Transferable 分离跨应用标识。图标沿用上游图层，调整背景配色。应用保留图标设置，不再打包 Dock 图标扩展。安装前会检查扩展文件和注册项。
- AppDelegate 注册菜单并在退出时等待写入完成。GHOSTTY_PLUS 构建不启动 Sparkle，隐藏手动更新菜单，忽略检查更新动作并移除官方公钥。上游更新 UI 仍引用 Sparkle 类型，所以框架仍打包。MainMenu.xib 调整产品名，TerminalController 只在原有内容外加入 SSHWorkspace。build.nu 新增可选原生架构参数。

## 同步

保留本地 main 基线，在 codex/ghostty-plus 开发。origin 指向个人 Fork，upstream 指向官方 HTTPS 地址。先保存并提交本地改动，运行 `scripts/update-upstream.sh`。脚本只查询稳定版 vX.Y.Z，在独立 worktree 和 codex/sync-* 分支进行未提交的合并，打印 Zig 版本差异并执行测试及构建。冲突时在输出的目录中处理，失败不会安装或推送。验证通过后在该目录审查并提交，再将分支合回个人开发分支，重新构建安装。当前开发基线可能已包含最新稳定标签。

## 边界和规划

OpenSSH 预览递归展开常规 Include，列出具体别名，将 Host、HostName、User、Port、IdentityFile、ProxyJump 交给隔离的 ssh -G 解析。复杂带空格的 Include、Match、通配符独立生成的主机及额外 IdentityFile 不完整展示。实际连接由系统 OpenSSH 读取原配置。Tabby 支持当前本机 YAML 的 SSH profiles、组和第一条密钥路径，不迁移脚本、转发、算法及凭据。预览使用本机 Ruby 安全加载 YAML 并只返回白名单字段，不访问密码库。JSON 是可读文本，请私密保管。

后续在连接服务层设计 Keychain 交互、隧道、KeepAlive 和重连策略，再评估 SFTP、会话恢复、同步与独立更新。当前不保存或回填密码，不自动探测服务器。

## 验收与复测

运行 `/usr/bin/python3 scripts/benchmark-local.py "/path/to/Ghostty.app" "/Applications/Ghostty Plus.app"`，两款应用应先正常退出。脚本顺序交替启动各三次，关闭默认配置和窗口恢复，子进程为相同的系统 Python。使用启动到子进程就绪的墙钟耗时。第 4 秒和第 14 秒读取应用主进程 CPU 累计时间，按差值换算一个逻辑核的百分比，取第 14 秒 RSS。每轮再做 100 次 ANSI 光标位置查询，报告终端往返延迟。这个指标不含键盘、输入法和屏幕刷新，不能用来推断按键到显示的延迟。

手工检查覆盖浅色和深色、隐藏和调整侧栏、重启恢复、收藏、增删改查、二级分组及拖入、删除分组保留服务器、两个本机导入预览和取消、双击新标签、快速连接回车、新窗口与右分屏。仅用回环地址的关闭端口观察 SSH 的错误和进程退出，不需要服务器凭据。尚需在受信任的环境中验证成功登录、跳板机与密钥选择、持续会话关闭、全屏恢复、向下分屏和长列表跨屏拖动。未进行长期泄漏测试、系统级权限回归或真实版本升级回滚演练。

最终安装版与临时目录中的原版交替运行各三次，见 [原始记录](benchmark.csv)。启动中位数分别为 240.4 和 237.5 ms。Plus 安装后的首次启动为 2388.2 ms，其后为 240.4 和 216.1 ms，不能据此推断冷启动开销。两者空闲 CPU 中位数均为 0.4%。Plus 的 RSS 中位数为 127.94 MiB，原版为 118.64 MiB。每轮 PTY 响应中位数再取中位数分别为 0.0537 和 0.0412 ms。实测使用空服务器列表，侧边栏开启。修复了焦点被收藏按钮获取的问题，已验证首次窗口和新标签页直接输入，以及关闭快速连接面板后的焦点恢复。
