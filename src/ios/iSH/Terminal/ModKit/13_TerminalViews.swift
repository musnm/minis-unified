import SwiftUI

@MainActor public struct MMKTerminalSettingsView: View {
    @ObservedObject private var settings: MMKTerminalSettings
    @State private var editingDirectory = false
    @State private var editingLines = false
    @State private var directory = ""
    @State private var lines = ""
    @State private var error: String?
    public init(settings: MMKTerminalSettings) { self.settings = settings }
    public var body: some View {
        Form {
            Section {
                ForEach(MMKTerminalPrivilege.allCases) { privilege in
                    Button { settings.privilege = privilege } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: settings.privilege == privilege ? "largecircle.fill.circle" : "circle")
                                .foregroundColor(settings.privilege == privilege ? .accentColor : .secondary)
                            VStack(alignment: .leading, spacing: 4) {
                                Label(privilege.label, systemImage: symbol(privilege)).foregroundColor(.primary)
                                Text(privilege.detail).font(.caption).foregroundColor(.secondary)
                            }
                        }.padding(.vertical, 4)
                    }.buttonStyle(.plain)
                }
            } header: { Text("权限档位") }
            footer: { Text("这里是终端执行模式的唯一入口。它同时决定 AI 终端和设备终端使用的运行环境；设备 Root 依赖已检测到的 Root persona 能力。") }
            Section {
                Toggle(isOn: $settings.allowAIShell) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("允许 AI 调用终端")
                        Text("开启后 AI 可通过 shell_execute 执行命令").font(.caption).foregroundColor(.secondary)
                    }
                }
            } header: { Text("AI 联动") }
            footer: { Text("AI 执行的命令使用与上方相同的权限档位。关闭后 AI 将无法执行任何 shell 命令。") }
            Section("行为") {
                Button { directory = settings.workingDirectory; editingDirectory = true } label: {
                    HStack { Text("工作目录").foregroundColor(.primary); Spacer(); Text(settings.workingDirectory).font(.system(.body,design:.monospaced)).foregroundColor(.secondary) }
                }
                Button { lines = String(settings.maxOutputLines); editingLines = true } label: {
                    HStack { Text("输出上限").foregroundColor(.primary); Spacer(); Text("\(settings.maxOutputLines) 行").foregroundColor(.secondary) }
                }
            }
            Section("当前状态") {
                Text("终端权限档位：\(settings.privilege.label)\nAI 终端调用：\(settings.allowAIShell ? "已开启" : "已关闭")\n工作目录：\(settings.workingDirectory)\n输出上限：\(settings.maxOutputLines) 行")
                    .font(.system(.caption,design:.monospaced)).foregroundColor(.secondary)
            }
            Section("说明") {
                Label("iSH 是用户态模拟环境。iSH Root 对 Alpine 根文件系统具备权限；宿主文件仍受 iOS 权限和挂载规则限制。",systemImage:"info.circle")
                    .font(.caption).foregroundColor(.secondary)
            }
        }.navigationTitle("终端")
        .sheet(isPresented:$editingDirectory) {
            VStack(spacing:20) {
                Text("工作目录").font(.headline)
                TextField("/root",text:$directory).textFieldStyle(.roundedBorder).disableAutocorrection(true)
                Button("保存") {
                    guard directory.hasPrefix("/"),!directory.contains("\0") else {error="请输入有效绝对路径";return}
                    settings.workingDirectory=directory;editingDirectory=false
                }
                if let error {Text(error).foregroundColor(.red)}
                Button("取消"){editingDirectory=false;error=nil}
            }.padding()
        }
        .sheet(isPresented:$editingLines) {
            VStack(spacing:20) {
                Text("输出上限").font(.headline)
                TextField("2000",text:$lines).textFieldStyle(.roundedBorder)
                Button("保存") {
                    guard let value=Int(lines),value>0 else {error="请输入大于零的行数";return}
                    settings.maxOutputLines=value;editingLines=false
                }
                if let error {Text(error).foregroundColor(.red)}
                Button("取消"){editingLines=false;error=nil}
            }.padding()
        }
    }
    private func symbol(_ value:MMKTerminalPrivilege)->String {
        switch value {
        case .appNative: return "person.fill"
        case .ishRoot: return "shippingbox.fill"
        case .device: return "iphone"
        case .deviceRoot: return "lock.shield.fill"
        }
    }

}
