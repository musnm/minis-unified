import SwiftUI

/// Settings → Permissions.
///
/// [T-permission-v2] Rebuilt around the three-part model from the spec:
///   1. a global **approval mode** (Automatic / Manual / Allow All),
///   2. per-**action category** overrides (shell, file writes, browser, …),
///   3. the existing per-command **privacy** rows for `apple-*`,
/// plus a read-only device-capabilities block that separates environment evidence
/// and user grants from capabilities that still require a device test.
struct OffloadPermissionSettingsView: View {
    @ObservedObject private var manager = OffloadPermissionManager.shared
    @ObservedObject private var configGate = MinisConfigPermissionStore.shared
    @ObservedObject private var correctionConsent = VoiceCorrectionCollectionConsent.shared
    @ObservedObject private var device = PermissionDeviceCapabilities.shared
    @State private var showClearCorrectionConfirm = false
    @State private var correctionDataCleared = false

    var body: some View {
        PermissionsList {
            // iOS background keep-alive; the Mac keeps running in the background.
            #if os(iOS)
            Section("后台运行") {
                NavigationLink {
                    EnhancedBackgroundSettingsView()
                } label: {
                    Label("后台运行", systemImage: "location.circle.fill")
                }
            }
            #endif

            Section {
                Toggle("允许 minis-config", isOn: $configGate.enabled)
            } header: {
                Text("配置工具")
            } footer: {
                Text("关闭后，Agent 不能通过 minis-config 读取或修改设置；日志中的配置变更记录仍可查看。")
            }

            approvalModeSection
            actionCategorySection

            Section("隐私") {
                ForEach(settingsCommands, id: \.name) { cmd in
                    CommandPermissionRow(command: cmd)
                }
            }

            Section {
                Toggle(AppLocalized("Collect voice correction data",
                              comment: "Permissions: toggle for voice-correction learning data collection"),
                       isOn: $correctionConsent.isEnabled)
                Button(role: .destructive) {
                    showClearCorrectionConfirm = true
                } label: {
                    Label(LKey("Clear Collected Data",
                                 comment: "Permissions: wipe voice-correction learning data"),
                          systemImage: "trash")
                }
            } header: {
                Text("语音纠错学习")
            } footer: {
                Text("开启后，手动修正的语音转写、接受或拒绝的纠错结果以及常用词会保存在本机数据库，用于改进后续纠错；数据不会上传。")
            }
            .confirmationDialog(
                AppLocalized("Clear all collected voice correction data?",
                       comment: "Permissions: confirm wipe of correction learning data"),
                isPresented: $showClearCorrectionConfirm,
                titleVisibility: .visible) {

                Button(AppLocalized("Clear All", comment: "Confirm clearing correction data"), role: .destructive) {
                    Task {
                        if let db = VoiceCorrectionDB.shared {
                            await db.clearTable("confusion_dictionary")
                            await db.clearTable("typed_vocabulary")
                            await db.clearTable("correction_events")
                        }
                        correctionDataCleared = true
                    }

                }
                Button(AppLocalized("Cancel", comment: "Cancel"), role: .cancel) {

                }
            }
            .alert(AppLocalized("Voice correction data cleared",
                          comment: "Permissions: wipe done confirmation"),
                   isPresented: $correctionDataCleared) {

                Button(AppLocalized("OK")) {

                }
            }

            deviceCapabilitiesSection
        }
        .navigationTitle("权限")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(AppLocalized("Allow All")) {
                    // [T-permission-v2] Was "Set All Bypass": flip the global
                    // mode instead of writing bypass into every row, and leave
                    // the blocked-level categories pinned to Ask Every Time.
                    manager.allowAllActions()
                    // The minis-config master switch is a separate store from
                    // OffloadPermissionManager (different subsystem) so its
                    // own setAllBypass doesn't touch it. Flip it on here so
                    // "Allow All" really does enable everything the user can
                    // see on this screen.
                    configGate.enabled = true
                }
            }
        }
        .onAppear { probeDevice() }
        .onReceive(NotificationCenter.default.publisher(for: .deviceEnvironmentDidUpdate)) { _ in
            probeDevice()
        }
    }

    // MARK: - Section 1: approval mode

    private var approvalModeSection: some View {
        Section {
            ForEach(AgentPermissionMode.allCases) { mode in
                Button {
                    manager.setMode(mode)
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(mode.title)
                                .foregroundColor(.primary)
                            Text(mode.subtitle)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        if manager.mode == mode {
                            Image(systemName: "checkmark")
                                .font(.body.bold())
                                .foregroundColor(.accentColor)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PlainButtonStyle())
            }
        } header: {
            Text(AppLocalized("Approval Mode"))
        } footer: {
            Text(AppLocalized("Automatic asks once per session for medium-risk actions and every time for high-risk ones. Allow All never asks — except for blocked-level actions, which always require approval."))
        }
    }

    // MARK: - Section 2: action categories

    private var actionCategorySection: some View {
        Section {
            ForEach(PermissionCategory.allCases) { category in
                if !category.isJailbreakOnly || device.isJailbroken {
                    CategoryPermissionRow(category: category)
                }
            }
        } header: {
            Text(AppLocalized("Action Categories"))
        } footer: {
            Text(AppLocalized("Follow Global uses the approval mode above. An explicit choice here overrides it for that action category."))
        }
    }

    // MARK: - Section 4: device capabilities (jailbreak only)

    private var deviceCapabilitiesSection: some View {
        Section {
            capabilityRow("运行环境", device.environmentStatus, good: device.environmentStatus != "正在检测…")
            capabilityRow("越狱类型", device.jailbreakKindStatus, good: !device.jailbreakKindStatus.isEmpty && device.jailbreakKindStatus != "无")
            capabilityRow("TrollStore", device.trollStoreStatus, good: device.isTrollStore)
            capabilityRow("平台应用签名", device.platformApplicationStatus, good: device.platformApplication == true)
            capabilityRow("JIT 调试器", device.jitDebuggerAttached ? "已附加" : "未附加", good: device.jitDebuggerAttached)
            capabilityRow("JIT 加速", device.jitEnabled ? "已启用" : (device.jitAvailable ? "可执行内存可用，翻译器未安装" : "不可用"), good: device.jitEnabled)
            capabilityRow("系统文件读取", device.systemFileReadStatus, good: device.systemFileReadAvailable)
            capabilityRow("系统文件写入", device.systemFileWriteStatus, good: device.systemFileWriteAvailable)
            capabilityRow("Root 执行", device.rootExecutionStatus, good: device.rootExecutionAvailable)
            HStack {
                Text("越狱根路径")
                Spacer()
                Text(device.jailbreakRoot ?? "未检测到")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Button {
                probeDevice()
            } label: {
                Label("重新探测", systemImage: "arrow.clockwise")
            }
        } header: {
            Text("设备能力")
        } footer: {
            Text("这里显示当前安装的实际探测结果。系统文件读写还需要宿主目录授权；Root 执行只在当前进程确实以 root 身份运行时显示已验证。")
        }
    }

    private func capabilityRow(_ title: String, _ value: String, good: Bool) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .foregroundStyle(good ? .green : .secondary)
        }
    }

    private func probeDevice() {
        device.probe()
        Task.detached(priority: .utility) {
            let canExecute = ProJITCanExecute()
            let installed = ISHKernel.jitRegionInstalled()
            let debugger = ISHKernel.jitDebuggerAttached()
            await MainActor.run {
                device.updateJITProbe(canExecute: canExecute, installed: installed, debugger: debugger)
            }
        }
    }

    /// The Mac leaves out the commands it does not provide (HealthKit,
    /// HomeKit, Clipboard: PLATFORM_DIFFS M-1); on iOS every tool is listed.
    private var settingsCommands: [OffloadCommandInfo] {
        OffloadPermissionManager.allCommands.filter {
            $0.showInSettings
                && PlatformCapabilities.current.state(String($0.name.dropFirst("apple-".count))) != .unavailable
        }
    }
}

// MARK: - Rows

private struct CommandPermissionRow: View {
    let command: OffloadCommandInfo
    @ObservedObject private var manager = OffloadPermissionManager.shared

    @State private var level: OffloadPermissionLevel

    init(command: OffloadCommandInfo) {
        self.command = command
        _level = State(initialValue: OffloadPermissionManager.shared.permissionLevel(for: command.name))
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                // [T-i18n-runtime-keys] These are String values, and
                // Text(String) is shown verbatim - never looked up - so every
                // language saw the English names although the catalog has them.
                Text(AppLocalized(String.LocalizationValue(command.displayLabel)))
                Text(AppLocalized(String.LocalizationValue(command.description)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Picker("", selection: $level) {
                ForEach(OffloadPermissionLevel.allCases, id: \.self) { lvl in
                    Text(AppLocalized(String.LocalizationValue(lvl.displayName))).tag(lvl)
                }
            }
            .pickerStyle(.menu)
            .onChange(of: level) { newValue in
                manager.setPermissionLevel(newValue, for: command.name)
            }
        }
    }
}

/// iOS's List; a grouped Form on the Mac, where a List row cuts a section
/// footer to one line whatever its text asks for (SETTINGS_PARITY #24).
private struct PermissionsList<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        #if os(macOS)
        Form { content }.formStyle(.grouped)
        #else
        List { content }
        #endif
    }
}


/// One action category with a Menu on the right (spec §5.5 Section 2).
private struct CategoryPermissionRow: View {
    let category: PermissionCategory
    @ObservedObject private var manager = OffloadPermissionManager.shared
    @State private var selection: OffloadPermissionLevel

    init(category: PermissionCategory) {
        self.category = category
        _selection = State(initialValue: OffloadPermissionManager.shared.overrideLevel(for: category))
    }

    var body: some View {
        HStack {
            Text(category.title)
            Spacer()
            Menu {
                option(.followGlobal)
                Divider()
                option(.bypass)
                option(.askOnce)
                option(.askEveryTime)
                option(.notAllowed)
            } label: {
                HStack(spacing: 4) {
                    Text(selection.displayName)
                        .foregroundColor(.accentColor)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func option(_ level: OffloadPermissionLevel) -> some View {
        Button {
            selection = level
            manager.setOverride(level, for: category)
        } label: {
            if selection == level {
                Label(level.displayName, systemImage: "checkmark")
            } else {
                Text(level.displayName)
            }
        }
    }
}
