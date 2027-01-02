import SwiftUI

/// Settings → Permissions.
///
/// [T-permission-v2] Rebuilt around the three-part model from the spec:
///   1. a global **approval mode** (Automatic / Manual / Allow All),
///   2. per-**action category** overrides (shell, file writes, browser, …),
///   3. the existing per-command **privacy** rows for `apple-*`,
/// plus a read-only device-capabilities block that only appears on a
/// jailbroken device.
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
            Section("后台") {
                NavigationLink {
                    EnhancedBackgroundSettingsView()
                } label: {
                    Label("后台", systemImage: "location.circle.fill")
                }
            }
            #endif

            Section {
                Toggle("允许 minis-config", isOn: $configGate.enabled)
            } header: {
                Text("配置工具")
            } footer: {
                Text("关闭后，Agent 不能通过 minis-config 读取或修改设置；日志中的配置变更记录仍可查看。Agent 会收到 permission_denied，并可通过深层链接引导你手动操作。")
            }

            approvalModeSection
            actionCategorySection

            Section("Apple 命令") {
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
                Text("开启后，你手动修正的语音转写、接受或拒绝的 AI 修正，以及常用词会保存在设备本地数据库，用于改进后续语音纠错。数据不会上传；默认关闭，已有数据会保留到你主动清除。")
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

            if device.isJailbroken || device.isTrollStore {
                deviceCapabilitiesSection
            }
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
        .onAppear { device.probe() }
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

    // MARK: - Section 4: live device capability report

    private var deviceCapabilitiesSection: some View {
        Group {
            Section {
                capabilityRow("JIT 加速", value: device.jitCapabilityStatus)
                capabilityRow("系统文件探测", value: device.systemFileAccessStatus)
                capabilityRow("Root persona 探测", value: device.rootExecutionStatus)
                capabilityRow("签名权限声明", value: device.signatureEntitlementSummary)
            } header: {
                Text("设备检测能力")
            } footer: {
                Text("这里仅显示当前进程探测到的设备能力。探测结果不会授予宿主文件权限，也不会决定终端实际使用的执行模式。")
            }
            Section {
                capabilityRow("终端执行模式", value: device.currentExecutionModeStatus)
                capabilityRow("宿主访问授权", value: device.effectiveHostAccessStatus)
                capabilityRow("系统文件实际放行", value: device.effectiveSystemFileAccessStatus)
                NavigationLink(value: SettingsDestination.terminalSettings) {
                    Label("调整终端执行模式", systemImage: "terminal")
                }
                NavigationLink(value: SettingsDestination.hostAccess) {
                    Label("调整宿主访问范围", systemImage: "folder.badge.gearshape")
                }
                Button { device.probe() } label: {
                    Label(AppLocalized("Probe Again"), systemImage: "arrow.clockwise")
                }
            } header: {
                Text("当前生效权限")
            } footer: {
                Text("当前生效权限由终端执行模式和宿主访问范围共同决定。未选择设备环境时，设备 Root 不会参与 App 或 iSH 命令执行。")
            }
        }
    }

    private func capabilityRow(_ title: String, value: String) -> some View {
        HStack(alignment: .top) {
            Text(title)
            Spacer(minLength: 12)
            Text(value)
                .multilineTextAlignment(.trailing)
                .foregroundColor(.secondary)
        }
    }

    /// Only commands explicitly marked as configurable privacy permissions
    /// belong in Settings. Media/system Apple tools stay registered and usable;
    /// they simply do not appear as independent user permissions.
    private var settingsCommands: [OffloadCommandInfo] {
        OffloadPermissionManager.allCommands.filter { $0.showInSettings && $0.category == .privacy }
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
            if command.category == .privacy {
                Picker("", selection: $level) {
                    ForEach(OffloadPermissionLevel.allCases, id: \.self) { lvl in
                        Text(AppLocalized(String.LocalizationValue(lvl.displayName))).tag(lvl)
                    }
                }
                .pickerStyle(.menu)
                .onChange(of: level) { newValue in
                    manager.setPermissionLevel(newValue, for: command.name)
                }
            } else {
                Text(AppLocalized("Always Allowed"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
