import SwiftUI
import UIKit
import UserNotifications

// MARK: - [T-device-shell] Runtime environment (App / Device / Hybrid)
//
// Where `shell_execute` actually runs. Stored under `agent.run.environment`.
//
//   app       iSH Linux guest — the only option on an App Store build, and the
//             default everywhere (an existing install keeps its behaviour).
//   device    The real iOS filesystem via posix_spawn. Offered ONLY when a
//             jailbreak or TrollStore marker was detected; picking it on a
//             stock device is impossible from the UI and is clamped to `app`
//             on read, so a plist restored from another device cannot make the
//             app spawn into a sandbox it cannot reach.
//   hybrid    Probe with `command -v` on the device shell first, fall back to
//             iSH when the binary does not exist there.
enum AgentRunEnvironment: String, CaseIterable, Identifiable {
    case app
    case device
    case hybrid

    /// The single storage key. Read through `current`, never directly.
    static let key = "agent.run.environment"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .app:
            return AppLocalized("App 环境", comment: "Runtime environment option: app sandbox / iSH")
        case .device:
            return AppLocalized("设备环境", comment: "Runtime environment option: real device filesystem")
        case .hybrid:
            return AppLocalized("混合", comment: "Runtime environment option: device first, iSH fallback")
        }
    }

    var detailText: String {
        switch self {
        case .app:
            return AppLocalized("命令在应用内的 Linux 环境运行，可访问 Alpine 文件系统、共享目录和已授权的挂载目录；宿主目录仍受当前应用权限限制。", comment: "Runtime environment option description: app")
        case .device:
            return "命令直接在 iOS 设备上运行，可访问越狱路径；/var/minis 下的文件仍映射到应用环境。"
        case .hybrid:
            return "优先使用设备上的命令；设备上没有对应命令时，回退到应用内 Linux 环境。"
        }
    }

    /// Host access is the gate for the real-device environment. A restored
    /// device selection becomes App environment while host access is off.
    static var hostAccessEnabled: Bool {
        UserDefaults.standard.string(forKey: "reverse.hostAccess.level") != "off"
    }

    /// Options the picker may offer on this device.
    static var availableCases: [AgentRunEnvironment] {
        guard hostAccessEnabled else { return [.app] }
        return DeviceEnvironmentInfo.current.supportsDeviceShell ? allCases : [.app]
    }

    /// Effective environment. Clamped to `.app` when the device has no
    /// jailbreak/TrollStore marker or host access is disabled.
    static var current: AgentRunEnvironment {
        // The terminal settings page is the single source of truth. Keep the
        // old environment key as a fallback for installs from before the
        // unified four-mode picker existed.
        if let privilege = UserDefaults.standard.string(forKey: "terminal.privilege") {
            switch privilege {
            case "device", "deviceRoot", "systemRoot":
                guard hostAccessEnabled, DeviceEnvironmentInfo.current.supportsDeviceShell else { return .app }
                return .device
            case "appNative", "ishRoot":
                return .app
            default:
                break
            }
        }
        let stored = UserDefaults.standard.string(forKey: key) ?? app.rawValue
        let parsed = AgentRunEnvironment(rawValue: stored) ?? .app
        guard parsed != .app else { return .app }
        guard hostAccessEnabled, DeviceEnvironmentInfo.current.supportsDeviceShell else { return .app }
        return parsed
    }

    /// True when shell_execute may reach the device at all (device or hybrid).
    static var usesDeviceShell: Bool { current != .app }

    /// True when the device filesystem is the primary namespace (device mode).
    static var isStrictlyDevice: Bool { current == .device }
}

struct ToolsSettingsView: View {
    @AppStorage(AgentToolSwitch.browser.key) private var browserEnabled: Bool = AgentToolSwitch.browser.defaultValue
    @AppStorage(LinuxAcceleration.modeKey) private var accelMode: String = LinuxAcceleration.optimized
    @AppStorage("agent.jit.regionMB") private var jitRegionMB: Int = 64
    /// [T-device-shell] `agent.run.environment` — app / device / hybrid.
    @AppStorage(AgentRunEnvironment.key) private var runEnvironment: String = AgentRunEnvironment.app.rawValue
    @State private var jitDebugger: Bool? = nil
    @State private var showJITSetup = false
    /// Executable memory without a debugger (TrollStore / jailbreak below iOS 26).
    @State private var directJITAvailable: Bool? = nil
    @State private var jitRegionInstalled: Bool? = nil
    // [T-user-ask]
    @AppStorage(UserAskSettings.enabledKey) private var userAskEnabled: Bool = UserAskSettings.defaultEnabled
    @AppStorage(UserAskSettings.timeoutMinutesKey) private var userAskTimeout: Int = UserAskSettings.defaultTimeoutMinutes
    @AppStorage(UserAskSettings.notifyInBackgroundKey) private var userAskNotify: Bool = UserAskSettings.defaultNotifyInBackground
    @State private var notificationsDenied = false
    @State private var environmentRefresh = 0
    @AppStorage("reverse.stealth.enabled") private var browserPrivacyEnabled = true
    @AppStorage(AIChatViewModel.autoCompactKey) private var autoCompact: Bool = false
    // [T-tool-loading-mode] Mirrors ToolLoadingSettings.globalMode. Deliberately
    // @State, not @AppStorage: the value is a rawValue Int and the resolver must
    // stay the single decoder for legacy/Android-written values.
    @State private var toolLoadingMode: ToolLoadingMode = ToolLoadingSettings.globalMode

    var body: some View {
        let _ = environmentRefresh
        Form {
            // Pro's Linux acceleration modes and JIT status controls.
            Section {
                Picker(selection: $accelMode) {
                    Text(AppLocalized("Source Default")).tag(LinuxAcceleration.source)
                    Text(AppLocalized("JIT Kernel")).tag(LinuxAcceleration.jit)
                    Text(AppLocalized("Optimized")).tag(LinuxAcceleration.optimized)
                } label: {
                    Text(AppLocalized("Mode"))
                }
                .pickerStyle(.inline)
                .labelsHidden()

                if accelMode == LinuxAcceleration.jit {
                    Stepper(value: $jitRegionMB, in: 16...112, step: 16) {
                        HStack {
                            Text(AppLocalized("Code Region"))
                            Spacer()
                            Text("\(jitRegionMB) MB").foregroundColor(.secondary)
                        }
                    }
                    HStack {
                        Text(AppLocalized("JIT Acceleration"))
                        Spacer()
                        Text(directJITAvailable == nil ? "—"
                             : directJITAvailable == true ? "可执行内存可用" : "不可用")
                            .foregroundColor(directJITAvailable == true ? .green : .secondary)
                    }
                    HStack {
                        Text("调试器")
                        Spacer()
                        Text(jitDebugger == nil ? "—"
                             : jitDebugger == true ? "已附加" : "未附加")
                            .foregroundColor(jitDebugger == true ? .green : .secondary)
                    }
                    HStack {
                        Text("翻译器区域")
                        Spacer()
                        Text(jitRegionInstalled == nil ? "—"
                             : jitRegionInstalled == true ? "已安装" : "未安装")
                            .foregroundColor(jitRegionInstalled == true ? .green : .secondary)
                    }
                    if jitRegionInstalled == false {
                        Text("“未安装”表示当前 iSH 翻译器还没有预留可执行代码区域。请先完成 JIT 设置，并重启 Minis 让区域重新初始化。")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button {
                        showJITSetup = true
                    } label: {
                        Label(LKey("Set Up JIT…"), systemImage: "bolt.fill")
                    }
                }
            } header: {
                Text(AppLocalized("Linux Acceleration"))
            } footer: {
                Text(accelFooter)
            }

            // The terminal page is the single control for AI terminal calls,
            // device environment and device Root. This row only reports the
            // effective mode so a second picker cannot contradict it.
            Section {
                HStack(spacing: 10) {
                    Image(systemName: terminalPrivilegeIcon)
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ModKitRuntime.terminal.privilege.label)
                        Text(ModKitRuntime.terminal.privilege.detail)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                NavigationLink(value: SettingsDestination.terminalSettings) {
                    Label("终端设置", systemImage: "terminal")
                }
                // Restored from the Pro feature patch: each destination is a
                // working page backed by the device shell, app files or live
                // network service rather than a placeholder row.
                NavigationLink(value: SettingsDestination.deviceTerminal) {
                    Label(AppLocalized("Device Terminal"), systemImage: "terminal")
                }
                NavigationLink(value: SettingsDestination.deviceStatus) {
                    Label(AppLocalized("Device Status"), systemImage: "gauge")
                }
                NavigationLink(value: SettingsDestination.marketplace) {
                    Label(AppLocalized("Marketplace"), systemImage: "bag")
                }
                NavigationLink(value: SettingsDestination.gitWorkspace) {
                    Label(AppLocalized("Git Workspace"), systemImage: "arrow.triangle.branch")
                }
                if DeviceEnvironmentInfo.current.supportsDeviceShell {
                    NavigationLink(value: SettingsDestination.packages) {
                        Label(AppLocalized("Packages"), systemImage: "shippingbox")
                    }
                }
                if DeviceEnvironmentInfo.current.supportsDeviceShell && !DeviceEnvironmentInfo.current.isSandboxed {
                    NavigationLink(value: SettingsDestination.deviceFiles) {
                        Label(AppLocalized("Device Files"), systemImage: "folder")
                    }
                }
                if environmentOptions.count > 1 {
                    NavigationLink(value: SettingsDestination.systemChanges) {
                        Label(AppLocalized("System Changes"), systemImage: "clock.arrow.circlepath")
                    }
                }
                if DeviceEnvironmentInfo.isDetectionComplete {
                    HStack {
                        Text("检测到的环境")
                        Spacer()
                        Text(DeviceEnvironmentInfo.current.shortLabel)
                            .foregroundStyle(.secondary)
                    }
                    if let root = DeviceEnvironmentInfo.current.jailbreakRoot {
                        HStack {
                            Text("越狱根路径")
                            Spacer()
                            Text(root)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }
            } header: {
                Text("运行环境")
            } footer: {
                Text("终端执行模式由“终端设置”统一控制。宿主访问关闭时，设备环境自动回落到 App 环境；设备能力检测只说明设备具备什么，不会单独授予访问权限。")
            }

            toolLoadingSection

            Section {
                toolRow(AppLocalized("Browser Use"), tool: "browser_use", icon: "globe", isOn: $browserEnabled)
                Toggle("浏览器反指纹脚本（新标签页生效）", isOn: $browserPrivacyEnabled)
            } footer: {
                Text(AppLocalized("Browse the web in the in-app browser: open pages, read them, click and type. Stable and on by default. When off, the tool is removed from every conversation — the model does not see it at all."))
            }

            // [T-model-optimization-per-model] Per-model entry point. The
            // switch itself lives in the model picker (where the model is),
            // and this row is the discoverable way to reach every model that
            // has one, plus a sentence about what it changes.
            Section {
                NavigationLink {
                    ModelOptimizationSettingsView()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "bolt.badge.automatic.fill")
                            .font(.system(size: 14))
                            .foregroundColor(.primary)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("模型优化")
                            Text("全局默认 + 按模型覆盖")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            } footer: {
                Text("DeepSeek 和 Claude 可以分别选择优化逻辑或应用默认请求路径。")
            }

            Section {
                Toggle(AppLocalized("Auto-Compact"), isOn: $autoCompact)
                NavigationLink {
                    MMKContextLimitSettingsView(settings: ModKitRuntime.context)
                } label: {
                    Label("上下文窗口", systemImage: "text.alignleft")
                }
            } header: {
                Text("上下文")
            } footer: {
                Text("接近模型上下文上限时，较早的消息会自动整理为摘要。上下文窗口可设置模型或会话上限；Pro 的自动压缩开关仍由此页控制。")
            }
            userAskSections
            // [T-sub-agents-v1] No Agents section here, and deliberately not
            // even a read-only pointer row: the switch belongs to the Sub Agents
            // page, next to the definitions it governs.
        }
        .navigationTitle(AppLocalized("Agent Tools"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // [T-tool-loading-mode] Re-read the global value: another surface
            // (minis-config, a settings reset) may have changed it while this
            // view was off screen.
            toolLoadingMode = ToolLoadingSettings.globalMode
            // Do not clamp a saved mode while the background environment probe
            // is still pending. JIT and device-shell checks run asynchronously.
            if DeviceEnvironmentInfo.isDetectionComplete,
               !DeviceEnvironmentInfo.current.supportsDeviceShell,
               runEnvironment != AgentRunEnvironment.app.rawValue {
                runEnvironment = AgentRunEnvironment.app.rawValue
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .deviceEnvironmentDidUpdate)) { _ in
            environmentRefresh += 1
        }
        .onChange(of: accelMode) { mode in
            Task { await refreshJITState(showSetupIfUnavailable: mode == LinuxAcceleration.jit) }
        }
        .sheet(isPresented: $showJITSetup) {
            JITSetupSheet(attached: $jitDebugger)
        }
        .task {
            await refreshJITState()
            let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            notificationsDenied = status == .denied
        }
    }

    @MainActor
    private func refreshJITState(showSetupIfUnavailable: Bool = false) async {
        // Try the real installer before reading the state. This matters after a
        // debugger attaches while iSH is already booted: the old guard only
        // claimed the opportunity before boot and left the region uninstalled.
        if accelMode == LinuxAcceleration.jit {
            JITBootstrap.claimIfPossible()
        }
        // The native capability checks may perform a memory self-test and take
        // a kernel lock. Keep them off the main actor so navigation stays live.
        let state = await Task.detached(priority: .utility) {
            (ProJITCanExecute(), ISHKernel.jitDebuggerAttached(), ISHKernel.jitRegionInstalled())
        }.value
        guard !Task.isCancelled else { return }
        directJITAvailable = state.0
        jitDebugger = state.1
        jitRegionInstalled = state.2
        if showSetupIfUnavailable, accelMode == LinuxAcceleration.jit, state.0 == false {
            showJITSetup = true
        }
    }

    /// The direct executable-memory test is the capability used by the JIT mode.
    private var jitReady: Bool { directJITAvailable == true }

    /// [T-device-shell] Options the picker may show on this device.
    private var environmentOptions: [AgentRunEnvironment] { AgentRunEnvironment.availableCases }

    private var terminalPrivilegeIcon: String {
        switch ModKitRuntime.terminal.privilege {
        case .appNative: return "person.fill"
        case .ishRoot: return "shippingbox.fill"
        case .device: return "iphone"
        case .deviceRoot: return "lock.shield.fill"
        }
    }

    /// Detected markers (or the reason there are none) plus what the selected
    /// mode actually does — the two things a user needs to choose safely.
    private var environmentFooter: String {
        let selected = AgentRunEnvironment.current
        return DeviceEnvironmentInfo.current.diagnosticText + "\n\n" + selected.detailText
    }

    /// [T-tool-loading-mode] Extracted from `body`: the ForEach + three-row
    /// picker is enough expression for the Swift type checker to matter inside
    /// an already-large Form.
    private var toolLoadingSection: some View {
        // [T-tool-loading-mode] What enters the context, not what is
        // approved. Sits above Browser Use because it changes the shape of
        // every tool schema, including Browser Use's own.
        Section {
            ForEach(ToolLoadingMode.allCases) { mode in
                Button {
                    toolLoadingMode = mode
                    ToolLoadingSettings.setGlobalMode(mode)
                } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(LKey(mode.titleKey))
                                .foregroundColor(.primary)
                            Text(LKey(mode.subtitleKey))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer(minLength: 8)
                        if toolLoadingMode == mode {
                            Image(systemName: "checkmark")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(Color.accentColor)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text(AppLocalized("Tool Loading"))
        } footer: {
            Text(AppLocalized("Applies to new conversations only. Each conversation keeps the mode it was created with, so changing this does not affect chats that are already running."))
        }
    }

    private var accelFooter: String {
        switch accelMode {
        case LinuxAcceleration.jit:
            return "使用 ARM64 翻译器代替 gadget 分发器。可执行内存需要已附加调试器或具备相应签名；完成 JIT 设置后请重启 Minis。翻译器区域未安装时，JIT 不能运行。"
        case LinuxAcceleration.optimized:
            // [T-opt-decouple] This footer used to advertise the request-side
            // optimisation set (byte-stable prefix, 1h tools TTL, batched image
            // eviction). Those now have their own switch under Model
            // Optimization and no longer follow this mode — saying otherwise
            // is what made "pick JIT → optimisations silently off" look
            // intentional.
            return "Linux 默认使用 gadget 分发器，不申请可执行内存，并保留实时命令进度。请求级优化在模型优化页面单独设置。"
        default:
            return "源码默认行为：不启用 JIT，也不申请可执行内存。请求级优化在模型优化页面单独设置。"
        }
    }

    // MARK: - [T-user-ask] User interaction

    @ViewBuilder
    private var userAskSections: some View {
        Section {
            toolRow(AppLocalized("User Interaction"), tool: "user_ask", icon: "questionmark.bubble", isOn: $userAskEnabled)
            if userAskEnabled {
                // [T-tools-subrow-indent] Sub-settings of the tool: their labels
                // line up with the tool's title, past the icon column. The
                // indent is on the label, so the value / switch stays at the
                // trailing edge and the row separator follows the label in.
                Picker(selection: $userAskTimeout) {
                    ForEach(UserAskSettings.timeoutChoices, id: \.self) { m in
                        Text(m == 0 ? AppLocalized("Indefinitely") : "\(m) 分钟").tag(m)
                    }
                } label: {
                    Text(AppLocalized("Wait for an answer")).padding(.leading, Self.subRowIndent)
                }
                Toggle(isOn: $userAskNotify) {
                    Text(AppLocalized("Notify when in the background")).padding(.leading, Self.subRowIndent)
                }
            }
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text(AppLocalized("Lets the assistant ask you to choose between options, or to confirm a risky action before doing it, on a card in the chat. Only in chats you are in — never for sub agents, Shortcuts or scheduled tasks. When off, the assistant decides for itself and does not take risky actions without your go-ahead."))
                if userAskEnabled && userAskNotify && notificationsDenied {
                    Text(AppLocalized("Notifications are off for Minis in iOS Settings — questions will only show when you open the app."))
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    /// toolRow's icon column (22) plus its spacing (10): where its title starts.
    static let toolIconColumn: CGFloat = 22
    static let toolIconSpacing: CGFloat = 10
    static let subRowIndent: CGFloat = toolIconColumn + toolIconSpacing

    func toolRow(_ title: String, tool: String, icon: String, iconSize: CGFloat = 14,
                 accent: Color = Color.accentColor, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: Self.toolIconSpacing) {
                Image(systemName: icon)
                    .font(.system(size: iconSize))
                    .foregroundStyle(isOn.wrappedValue ? accent : Color.secondary)
                    .frame(width: Self.toolIconColumn)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(tool).font(.caption.monospaced()).foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - Acceleration modes

/// The three Pro Linux acceleration modes.
enum LinuxAcceleration {
    static let modeKey = "agent.linux.acceleration.mode"
    static let source = "source"
    static let jit = "jit"
    static let optimized = "optimized"

    static var current: String {
        UserDefaults.standard.string(forKey: modeKey) ?? optimized
    }

    static var isJIT: Bool { current == jit }
    static var isOptimized: Bool { current == optimized }
}

/// Kept as the single read point for the prompt-prefix work, so call sites do
/// not each have to know about the acceleration mode.
///
/// [T-model-optimization-per-model] Two model families (DeepSeek and Claude)
/// get their OWN switch, stored under `agent.model.optimization.<modelID>`.
/// Resolution runs in three layers:
///
///   1. **session freeze** — `SessionInferenceConfig.optimizationMode`, written
///      once when the session is created (`freeze(for:modelID:)`) and read
///      first thereafter, so flipping the switch never changes the
///      optimisation set under a conversation that is already running;
///   2. **per-model override** — `agent.model.optimization.<modelID>`, values
///      `optimized` / `default` / `inherit` (absent = inherit);
///   3. **global default** — `agent.model.optimization.global`, values
///      `optimized` / `default` (default `optimized`).
///
/// [T-opt-decouple] Step 3 used to read `agent.linux.acceleration.mode`
/// (`source` / `jit` / `optimized`) — the key that drives the Linux engine.
/// Picking "JIT kernel" or "Source default" there therefore silently disabled
/// the request optimisations. The two concerns are now independent: nothing in
/// this type reads the acceleration key any more.
enum ModelOptimizationSettings {
    static let optimized = "optimized"
    static let compat = "default"
    /// Per-model only: "follow the global default". Absent key == inherit.
    static let inherit = "inherit"

    /// [T-opt-decouple] The optimisation switch, independent of
    /// `LinuxAcceleration.modeKey`.
    static let globalKey = "agent.model.optimization.global"

    /// Key used before `globalKey` existed. Read once and copied into
    /// `globalKey` on the first read after the upgrade, so a user who had
    /// turned optimisation off keeps that choice; `globalKey` is authoritative
    /// from then on and this key is never consulted again.
    static let legacyModeKey = "agent.model.optimization.mode"

    /// Per-model override prefix. Full key: `agent.model.optimization.<modelID>`.
    static let perModelPrefix = "agent.model.optimization."
    /// Which model the agent is currently bound to, so the request path (which
    /// has no model id in scope at some call sites) can resolve the per-model
    /// key without being rebuilt. Written by the model pickers on selection.
    static let activeModelKey = "agent.model.activeModelID"

    static func key(for modelID: String) -> String { perModelPrefix + modelID }

    /// Only DeepSeek and Claude get the per-model switch — the two families the
    /// optimisations were tuned against.
    nonisolated static func supportsPerModel(_ modelID: String) -> Bool {
        let id = modelID.lowercased()
        return id.contains("deepseek") || id.contains("claude")
    }

    /// Canonical `optimized` / `default`, or nil for anything that carries no
    /// opinion (nil, empty, `inherit`, an unknown string).
    nonisolated static func normalized(_ raw: String?) -> String? {
        guard let raw else { return nil }
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case optimized: return optimized
        case compat, "compat", "app-default", "app_default", "appdefault": return compat
        default: return nil
        }
    }

    /// Global default. `globalKey` wins; the pre-freeze `…optimization.mode`
    /// key is migrated into it on first read (the upgrade path).
    nonisolated static var globalMode: String {
        let d = UserDefaults.standard
        if let stored = normalized(d.string(forKey: globalKey)) { return stored }
        if let legacy = normalized(d.string(forKey: legacyModeKey)) {
            // One-time migration: from here on the new key answers.
            d.set(legacy, forKey: globalKey)
            return legacy
        }
        return optimized
    }

    static func setGlobalMode(_ mode: String) {
        UserDefaults.standard.set(normalized(mode) ?? optimized, forKey: globalKey)
    }

    /// The per-model override actually stored for this model, or nil when the
    /// model inherits (key absent / `inherit` / unreadable).
    nonisolated static func storedOverride(for modelID: String) -> String? {
        normalized(UserDefaults.standard.string(forKey: key(for: modelID)))
    }

    /// Effective mode for one model: per-model override first, then global.
    nonisolated static func mode(for modelID: String?) -> String {
        guard let modelID, supportsPerModel(modelID),
              let stored = storedOverride(for: modelID) else { return globalMode }
        return stored
    }

    /// `inherit` clears the per-model key so the model tracks the global mode.
    static func setMode(_ mode: String, for modelID: String) {
        if mode == inherit {
            UserDefaults.standard.removeObject(forKey: key(for: modelID))
        } else {
            UserDefaults.standard.set(normalized(mode) ?? optimized, forKey: key(for: modelID))
        }
    }

    /// What the per-model picker shows: the RAW stored choice
    /// (`optimized` / `default` / `inherit`), not the resolved mode.
    nonisolated static func pickerMode(for modelID: String) -> String {
        storedOverride(for: modelID) ?? inherit
    }

    /// The model the chat is currently using. Set by the pickers on selection.
    static var activeModelID: String? {
        get { UserDefaults.standard.string(forKey: activeModelKey) }
        set {
            if let newValue { UserDefaults.standard.set(newValue, forKey: activeModelKey) }
            else { UserDefaults.standard.removeObject(forKey: activeModelKey) }
        }
    }

    nonisolated static var isOptimized: Bool {
        isOptimized(forModel: UserDefaults.standard.string(forKey: activeModelKey))
    }

    /// Per-model resolution for call sites that DO know the model id.
    /// (`forModel:`, not `for:`, so it cannot be confused with the session
    /// overload below — both take a `String?`.)
    nonisolated static func isOptimized(forModel modelID: String?) -> Bool {
        mode(for: modelID) == optimized
    }

    // MARK: - Session freeze  [T-opt-freeze]

    /// Snapshot the resolved mode into the session's inference config.
    ///
    /// Idempotent on purpose: an already-frozen session is left alone, so
    /// re-binding a model (or a group whose default member differs) cannot
    /// move the optimisation set under a turn that already ran with the old
    /// one. Called from the session-creation path only
    /// (`AIChatViewModel.createInitialBinding`).
    @MainActor
    static func freeze(for sessionId: String, modelID: String?) {
        let store = ProviderConfigStore.shared
        var cfg = store.inferenceConfig(for: sessionId) ?? SessionInferenceConfig()
        if normalized(cfg.optimizationMode) != nil { return }
        cfg.optimizationMode = mode(for: modelID)
        store.setInferenceConfig(cfg, for: sessionId)
    }

    /// The frozen value, or nil for a session that predates the freeze (or was
    /// created outside the chat path, e.g. a child session).
    @MainActor
    static func frozenMode(for sessionId: String?) -> String? {
        guard let sessionId,
              let raw = ProviderConfigStore.shared.inferenceConfig(for: sessionId)?.optimizationMode
        else { return nil }
        return normalized(raw)
    }

    /// Carry a source session's freeze into a freshly created one (fork,
    /// duplicate). No-op when the source has no frozen value — the copy then
    /// resolves live, exactly like any other legacy session.
    @MainActor
    static func copyFreeze(from sourceSessionId: String, to newSessionId: String) {
        guard let frozen = frozenMode(for: sourceSessionId) else { return }
        let store = ProviderConfigStore.shared
        var cfg = store.inferenceConfig(for: newSessionId) ?? SessionInferenceConfig()
        if normalized(cfg.optimizationMode) != nil { return }
        cfg.optimizationMode = frozen
        store.setInferenceConfig(cfg, for: newSessionId)
    }

    /// Session-level read, the one the request path uses: the frozen value
    /// wins; a session that was never frozen (created before this existed, or
    /// created outside the chat path) falls back to the live per-model → global
    /// resolution so its behaviour is exactly what it was.
    @MainActor
    static func isOptimized(for sessionId: String?) -> Bool {
        if let frozen = frozenMode(for: sessionId) { return frozen == optimized }
        return isOptimized
    }
}

// MARK: - JIT bootstrap (ported from Husk)

/// A sideloaded iOS app cannot grant itself executable memory on iOS 26/27:
/// TXM enforces W^X and `dynamic-codesigning` only applies to platform
/// binaries. The workable route is an attached debugger, so the app asks one
/// to attach and hands it the JIT script. Ported from Husk
/// (Leviidev/Husk, GPL-2.0-or-later): docs/02-jit-substrate.md and
/// src/app/Husk/JITBootstrap.swift. The script itself is bundled at
/// Resources/husk-jit.js, unchanged.
@MainActor
enum JITBootstrap {
    static var isStikDebugInstalled: Bool {
        guard let u = URL(string: "stikjit://") else { return false }
        return UIApplication.shared.canOpenURL(u)
    }

    static var debuggerAttached: Bool {
#if targetEnvironment(simulator)
        return false
#else
        return ISHKernel.jitDebuggerAttached()
#endif
    }

    /// Claim while StikDebug is attached, before lazy iSH boot.
    static func claimIfPossible() {
#if !targetEnvironment(simulator)
        ISHKernel.setJITTrapServicerExpected(isStikDebugInstalled)
        guard LinuxAcceleration.isJIT, !ISHKernel.jitRegionClaimed() else { return }
        ISHKernel.installJITRegionIfEnabled()
#endif
    }

    /// husk-jit.js as base64url, which StikDebug's `script-data` expects.
    static func scriptBase64URL() -> String? {
        guard let url = Bundle.main.url(forResource: "husk-jit", withExtension: "js"),
              let text = try? String(contentsOf: url, encoding: .utf8),
              let data = text.data(using: .utf8) else { return nil }
        return data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Ask StikDebug to attach and run the script. iOS backgrounds us; after
    /// the attach StikDebug relaunches the app, and boot installs the region.
    @discardableResult
    static func requestStikDebugAttach() -> Bool {
        guard let bundleID = Bundle.main.bundleIdentifier else { return false }
        var url = "stikjit://enable-jit?bundle-id=\(bundleID)"
        if let script = scriptBase64URL() {
            url += "&script-data=\(script)"
        }
        guard let target = URL(string: url), UIApplication.shared.canOpenURL(target) else {
            return false
        }
        UIApplication.shared.open(target)
        return true
    }

    /// TrollStore installs can be granted JIT without a pairing file.
    @discardableResult
    static func requestTrollStoreAttach() -> Bool {
        guard let bundleID = Bundle.main.bundleIdentifier,
              let url = URL(string: "apple-magnifier://enable-jit?bundle-id=\(bundleID)") else {
            return false
        }
        UIApplication.shared.open(url)
        return true
    }
}

// MARK: - JIT setup sheet

struct JITSetupSheet: View {
    @Binding var attached: Bool?
    @Environment(\.presentationMode) private var presentationMode
    @State private var message: String?

    /// Where an uninstalled StikDebug can be fetched. Opening this is the only
    /// thing the app can do when the URL scheme is not registered: a sideloaded
    /// app cannot install another app for the user.
    private static let stikDebugDownloadURL =
        URL(string: "https://github.com/StikDebug/StikDebug/releases/latest")!

    /// "26.2", "27.0", … — shown in the sheet so the guidance below is read
    /// against the device it applies to instead of in the abstract.
    private var osVersionText: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion)"
    }

    /// iOS 26 and later refuse W^X exemption to anything but a platform binary
    /// or a process with an attached debugger. Older systems can still be
    /// granted executable memory by TrollStore / a jailbreak alone.
    private var requiresDebugger: Bool {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26
    }

    private func openStikDebugDownload() {
        UIApplication.shared.open(Self.stikDebugDownloadURL)
        message = AppLocalized("Opening the StikDebug download page. Install it, then come back and tap “Check Again”.")
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Text("系统版本")
                        Spacer()
                        Text("iOS \(osVersionText)")
                            .foregroundColor(.secondary)

                    }
                    HStack {
                        Text("调试器")
                        Spacer()
                        Text(attached == true ? "已附加" : "未附加")
                            .foregroundColor(attached == true ? Color.green : Color.secondary)
                    }
                } header: {
                    Text("当前设备")
                } footer: {
                    if requiresDebugger {
                        Text(AppLocalized("iOS 26 and later only grant executable memory to an attached debugger (StikDebug) or to a platform binary installed by TrollStore or a jailbreak. On this device, choosing JIT therefore requires the StikDebug attach below."))
                    } else {
                        Text(AppLocalized("Below iOS 26, TrollStore or a jailbreak can grant executable memory on its own — no debugger is needed. StikDebug also works if you prefer it."))
                    }
                }

                Section {
                    Button {
                        openStikDebugDownload()
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Text("1")
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .frame(width: 20, height: 20)
                                .background(JITBootstrap.isStikDebugInstalled
                                            ? Color.green.opacity(0.2) : Color.secondary.opacity(0.15),
                                            in: Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(AppLocalized("Install StikDebug (a separate app)"))
                                Text(AppLocalized("Tap to open the download page"))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            if JITBootstrap.isStikDebugInstalled {
                                Image(systemName: "checkmark").foregroundColor(.green)
                            } else {
                                Image(systemName: "arrow.up.right.square")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    step(2, AppLocalized("Import this device's pairing file into StikDebug."))
                    step(3, AppLocalized("Connect LocalDevVPN if StikDebug asks for it."))
                    step(4, AppLocalized("Tap “Attach with StikDebug” below. The app will switch away and come back."))
                } header: {
                    Text("手动设置 JIT")
                } footer: {
                    Text(AppLocalized("iOS grants executable memory only to a debugger attached to this process. There is no switch that can bypass that; StikDebug (or a TrollStore install) is the step that does it."))
                }

                Section {
                    Button {
                        if JITBootstrap.requestStikDebugAttach() {
                            message = AppLocalized("Switching to StikDebug… when it returns, this app restarts and JIT is installed at boot.")
                        } else {
                            // Not installed (or the scheme is not registered by
                            // the installed build): send the user to the
                            // download page instead of leaving a dead end.
                            openStikDebugDownload()
                            message = AppLocalized("StikDebug is not installed. The download page just opened — install it, then come back and tap “Check Again”.")
                        }
                    } label: {
                        Label("使用 StikDebug 附加", systemImage: "ant")
                    }
                    Button {
                        if JITBootstrap.requestTrollStoreAttach() {
                            message = AppLocalized("Asking TrollStore to enable JIT…")
                        } else {
                            message = AppLocalized("TrollStore is not installed.")
                        }
                    } label: {
                        Label("使用 TrollStore 启用（替代方案）", systemImage: "sparkles")
                    }
                    Button {
                        attached = JITBootstrap.debuggerAttached
                        if attached == true { JITBootstrap.claimIfPossible() }
                        message = attached == true
                            ? AppLocalized("Debugger attached — JIT will install on the next boot.")
                            : AppLocalized("No debugger is attached yet.")
                    } label: {
                        Label("重新检查", systemImage: "arrow.clockwise")
                    }
                } footer: {
                    if let message { Text(message) }
                }
            }
            .navigationTitle(LKey("JIT"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { presentationMode.wrappedValue.dismiss() }
                }
            }
            .onAppear { attached = JITBootstrap.debuggerAttached }
        }
    }

    private func step(_ n: Int, _ text: String, done: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)")
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .frame(width: 20, height: 20)
                .background(done ? Color.green.opacity(0.2) : Color.secondary.opacity(0.15), in: Circle())
            Text(text)
            Spacer()
            if done { Image(systemName: "checkmark").foregroundColor(.green) }
        }
    }
}

// MARK: - Model optimisation (per model)

/// Compact "Optimization Logic / App Default / Inherit" control for one model.
///
/// Holds its own selection state: `UserDefaults` alone does not invalidate a
/// SwiftUI body, so a bare `Binding(get:set:)` would leave the label stale
/// after the first tap. The state is the RAW stored choice (including
/// `inherit`), not the resolved mode — otherwise re-opening the menu would
/// turn "inherit" into a hard-wired per-model value on the next tap.
struct ModelOptimizationModePicker: View {
    let modelID: String
    var compact: Bool = false

    @State private var mode: String = ModelOptimizationSettings.inherit

    private var inheritLabel: String {
        // Spell out what "inherit" currently resolves to, so the row is
        // readable without opening the menu.
        let resolved = ModelOptimizationSettings.globalMode == ModelOptimizationSettings.optimized
            ? AppLocalized("Optimization Logic")
            : AppLocalized("App Default")
        return "继承（\(resolved)）"
    }

    private var label: String {
        switch mode {
        case ModelOptimizationSettings.optimized: return AppLocalized("Optimization Logic")
        case ModelOptimizationSettings.compat: return AppLocalized("App Default")
        default: return inheritLabel
        }
    }

    var body: some View {
        Picker(selection: $mode) {
            Text(inheritLabel).tag(ModelOptimizationSettings.inherit)
            Text(AppLocalized("Optimization Logic")).tag(ModelOptimizationSettings.optimized)
            Text(AppLocalized("App Default")).tag(ModelOptimizationSettings.compat)
        } label: {
            Text(label)
                .font(.system(size: compact ? 10 : 13, weight: .medium))
                .foregroundColor(.secondary)
        }
        .pickerStyle(.menu)
        .onAppear { mode = ModelOptimizationSettings.pickerMode(for: modelID) }
        .onChange(of: mode) { newValue in
            ModelOptimizationSettings.setMode(newValue, for: modelID)
            // Configuring a model is as good a signal as picking it that this
            // is the model the request path should resolve against.
            ModelOptimizationSettings.activeModelID = modelID
        }
    }
}

/// Manual native device shell console using the same executor as the agent.
struct DeviceShellConsoleView: View {
    @ObservedObject private var environmentObserver = DeviceEnvironmentObserver.shared
    @ObservedObject private var terminal = ModKitRuntime.terminal
    @State private var command = ""
    @State private var transcript = ""
    @State private var running = false
    @State private var resolvedShell: String?

    var body: some View {
        if terminal.privilege == .appNative || terminal.privilege == .ishRoot {
            VStack(spacing: 16) {
                Image(systemName: terminal.privilege == .ishRoot ? "shippingbox.fill" : "person.fill")
                    .font(.system(size: 34))
                    .foregroundColor(.secondary)
                Text("当前为\(terminal.privilege.label)，设备终端不会执行宿主命令。")
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)
                Text("请在终端设置中切换到“设备环境”或“设备环境 Root”后再使用此页面。")
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)
            }
            .padding(24)
            .navigationTitle(AppLocalized("Device Terminal"))
        } else {
            deviceShellBody
        }
    }

    private var deviceShellBody: some View {
        VStack(spacing: 0) {
            ScrollView {
                Text(transcript.isEmpty ? header : transcript)
                    .font(.system(.footnote, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .background(Color(UIColor.secondarySystemBackground))
            Divider()
            HStack(spacing: 8) {
                Text("$").font(.system(.body, design: .monospaced)).foregroundColor(.secondary)
                TextField(AppLocalized("Command"), text: $command, onCommit: run)
                    .font(.system(.body, design: .monospaced))
                    .autocorrectionDisabled(true)
                    .textInputAutocapitalization(.never)
                    .disabled(running)
                if running { ProgressView() }
                else { Button(action: run) { Image(systemName: "return") }.disabled(command.trimmingCharacters(in: .whitespaces).isEmpty) }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .navigationTitle(AppLocalized("Device Terminal"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let shell = await Task.detached(priority: .utility) { DeviceShellExecutor.shellPath }.value
            guard !Task.isCancelled else { return }
            resolvedShell = shell
        }
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(AppLocalized("Clear")) { transcript = "" } } }
    }

    private var header: String {
        guard environmentObserver.info.supportsDeviceShell else {
            return DeviceEnvironmentInfo.isDetectionComplete
                ? "未检测到越狱或 TrollStore 设备终端。"
                : "正在检测设备运行环境…"
        }
        let note = environmentObserver.info.isSandboxed
            ? "\n\n当前安装仍处于沙盒中，受保护的设备路径可能无法访问。"
            : ""
        return "设备终端：\(resolvedShell ?? "…")" + note
    }

    private func run() {
        let line = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty, !running else { return }
        let environment = environmentObserver.info
        guard environment.supportsDeviceShell else {
            let message = DeviceEnvironmentInfo.isDetectionComplete
                ? "设备终端不可用：未检测到越狱或 TrollStore 环境。"
                : "设备终端不可用：运行环境仍在检测。"
            transcript += (transcript.isEmpty ? "" : "\n") + message + "\n"
            return
        }
        command = ""
        running = true
        transcript += (transcript.isEmpty ? "" : "\n") + "$ " + line + "\n"
        let root = DeviceRootExecution.isEnabled
        let directory = DeviceShellExecutor.workingDirectory
        ModKitNativeShell.execute(line, directory: directory, root: root, timeout: 120) { result in
            let output = [result["stdout"] as? String ?? "", result["stderr"] as? String ?? "", result["error"] as? String ?? ""]
                .filter { !$0.isEmpty }.joined(separator: "\n")
            let code = (result["exitCode"] as? NSNumber)?.intValue ?? -1
            let clean = AIChatViewModel.sanitizeTerminalOutput(output)
            transcript += clean
            if code != 0 { transcript += (clean.hasSuffix("\n") || clean.isEmpty ? "" : "\n") + "[exit \(code)]\n" }
            running = false
        }
    }
}

/// Lists agent writes to real device paths and restores the saved pre-write copy.
struct SystemChangesView: View {
    @State private var entries: [SystemWriteBackupEntry] = []
    @State private var pendingRestore: SystemWriteBackupEntry?
    @State private var message: String?

    var body: some View {
        List {
            if entries.isEmpty {
                Text(AppLocalized("No system files have been changed by the agent yet."))
                    .foregroundColor(.secondary)
            } else {
                Section(footer: Text(AppLocalized("Tap a change to put the file back the way it was before it. Copies are kept in /var/minis/backups/system (the latest 500 changes). Changes made by shell commands are not recorded here."))) {
                    ForEach(entries) { entry in
                        Button { pendingRestore = entry } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(entry.path).font(.system(.footnote, design: .monospaced)).foregroundColor(.primary).lineLimit(2)
                                Text(Self.subtitle(for: entry)).font(.caption).foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
            if let message { Section { Text(message).font(.footnote) } }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(AppLocalized("System Changes"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { reload() }
        .confirmationDialog(AppLocalized("Restore this file?"),
                            isPresented: Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }),
                            titleVisibility: .visible) {
            Button(AppLocalized("Cancel"), role: .cancel) { pendingRestore = nil }
            Button(AppLocalized("Restore"), role: .destructive) {
                guard let entry = pendingRestore else { return }
                pendingRestore = nil
                DispatchQueue.global(qos: .userInitiated).async {
                    let error = SystemWriteBackup.restore(entry)
                    DispatchQueue.main.async {
                        message = error ?? AppLocalized("File restored.")
                        reload()
                    }
                }
            }
        } message: { Text(pendingRestore.map { Self.restoreMessage(for: $0) } ?? "") }
    }

    private func reload() {
        DispatchQueue.global(qos: .userInitiated).async {
            let loaded = SystemWriteBackup.entries()
            DispatchQueue.main.async { entries = loaded }
        }
    }

    private static func subtitle(for entry: SystemWriteBackupEntry) -> String {
        let date = DateFormatter.localizedString(from: entry.date, dateStyle: .short, timeStyle: .medium)
        let kind = entry.backupPath == nil ? AppLocalized("new file") : ByteCountFormatter.string(fromByteCount: entry.size, countStyle: .file)
        return "\(date) · \(entry.tool) · \(kind)"
    }

    private static func restoreMessage(for entry: SystemWriteBackupEntry) -> String {
        entry.backupPath == nil
            ? AppLocalized("\(entry.path) did not exist before this change. Restoring removes it.")
            : AppLocalized("\(entry.path) will be replaced by the copy saved before this change.")
    }
}

/// Every DeepSeek / Claude model that has a per-model switch, plus the global
/// default, in one list.
struct ModelOptimizationSettingsView: View {
    @ObservedObject private var store = ProviderConfigStore.shared
    /// Local copy so the menu label refreshes: `UserDefaults` writes do not
    /// invalidate a SwiftUI body on their own.
    @State private var globalMode: String = ModelOptimizationSettings.globalMode

    private var models: [ModelEntry] {
        store.config.modelEntries
            .filter { ModelOptimizationSettings.supportsPerModel($0.model.id) }
            .sorted {
                $0.model.displayName.localizedCaseInsensitiveCompare($1.model.displayName) == .orderedAscending
            }
    }

    var body: some View {
        List {
            // [T-opt-decouple] The global default used to be the Linux page's
            // three-mode picker. Now that the two are independent, the switch
            // that governs the request path lives here.
            Section {
                Picker(selection: $globalMode) {
                    Text(AppLocalized("Optimization Logic")).tag(ModelOptimizationSettings.optimized)
                    Text(AppLocalized("App Default")).tag(ModelOptimizationSettings.compat)
                } label: {
                    Text("全局默认模式")
                }
                .onChange(of: globalMode) { newValue in
                    ModelOptimizationSettings.setGlobalMode(newValue)
                }
            } header: {
                Text("全局")
            } footer: {
                Text("此设置适用于所有模型，除非下方为某个模型单独指定。会话会保留创建时的模式，修改默认值不会影响正在运行的对话。")
            }

            Section {
                if models.isEmpty {
                    Text(AppLocalized("No DeepSeek or Claude model yet. Add one under LLM Providers first."))
                        .foregroundColor(.secondary)
                }
                ForEach(models) { entry in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.model.displayName)
                            Text(entry.model.id)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        ModelOptimizationModePicker(modelID: entry.model.id)
                    }
                }
            } footer: {
                Text("优化逻辑会保持提示词前缀稳定，并将工具缓存时间延长到 1 小时。应用默认沿用原请求路径；JSON 键仍会排序以保证结果稳定。单模型设置优先于上方全局模式。")
            }
        }
        .navigationTitle(LKey("Model Optimization"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { globalMode = ModelOptimizationSettings.globalMode }
    }
}

