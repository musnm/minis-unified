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
            Section("Background") {
                NavigationLink {
                    EnhancedBackgroundSettingsView()
                } label: {
                    Label("Background", systemImage: "location.circle.fill")
                }
            }
            #endif

            Section {
                Toggle("Allow minis-config", isOn: $configGate.enabled)
            } header: {
                Text("Configuration Tool")
            } footer: {
                Text("When disabled, the agent cannot read or modify any settings via minis-config. The change history at Logs → Config Changes remains accessible. The agent will receive a permission_denied error and can guide you via deep links instead.")
            }

            approvalModeSection
            actionCategorySection

            Section("Apple Commands") {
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
                Text("Voice Correction Learning")
            } footer: {
                Text("When enabled, your manual fixes to voice transcripts (original → corrected pairs), accepted/rejected AI corrections, and frequently typed terms are stored in a local on-device database to make future voice corrections smarter. Nothing is uploaded. Default is off; existing data stays until you clear it.")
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
        .navigationTitle("Permissions")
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
        Section {
            ForEach(device.hostGrantRows, id: \.key) { row in
                capabilityRow(row.title, value: row.permission)
            }
            capabilityRow("JIT 区域", value: device.jitEnabled ? "已安装" : "未安装")
            capabilityRow("JIT 调试器", value: device.jitDebuggerAttached ? "已附加" : "未检测到")
            capabilityRow("整个文件系统宿主授权", value: device.fullDiskAccessPermission == .readWrite ? "读写授权" : device.fullDiskAccessPermission == .readOnly ? "只读授权" : "未授权")
            capabilityRow("当前探测路径", value: device.systemFileAccessStatus)
            capabilityRow("越狱/系统文件实际读取", value: device.systemFileReadAvailable ? "可读" : "不可用")
            capabilityRow("越狱/系统文件实际写入", value: device.systemFileWriteAvailable ? "可写" : "不可用")
            capabilityRow("Root 执行身份", value: device.rootExecutionStatus)
            capabilityRow("当前进程签名声明", value: device.signatureStatus)
            Button { device.probe() } label: {
                Label(AppLocalized("Probe Again"), systemImage: "arrow.clockwise")
            }
        } header: {
            Text(AppLocalized("Device Capabilities"))
        } footer: {
            Text("宿主访问授权来自“宿主访问”页；系统实际读写能力与进程签名声明分别探测。签名声明存在不代表 iOS 已允许操作，也不代表目标路径可访问。")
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
