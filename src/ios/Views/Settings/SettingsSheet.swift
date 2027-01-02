//
//  SettingsSheet.swift
//  Minis - home screen (session list, navigation, settings entry)
//
//  The settings screen presented from the home toolbar: its navigation
//  destinations and the top-level list linking to every settings page.
//
//  Map of the ContentView files: ContentView/ContentView.swift.
//

import SwiftUI
import Combine

// MARK: - Settings Sheet

enum SettingsDestination: Hashable {
    case providers
    case helpers
    case relay
    case github
    case cloudSync
    case backup
    case biometric
    case providerDetail(instanceId: String)
    case modelGroups
    case modelGroupDetail(groupId: String)
    case usage
    case skills
    // [T-ios-assistant-header-open-soul]
    case soul
    case persona
    case hostAccess
    case analysis
    // [T-tools-master-switch]
    case tools
    case terminalSettings
    case deviceTerminal
    case deviceStatus
    case marketplace
    case gitWorkspace
    case packages
    case deviceFiles
    case systemChanges
    case modelOptimization
    case memory
    case storage
    case mountedFolders
    case sharedFolders
    case logs
    case appearance
    case background
    case about
    case permissions
    case environments
    // [T-net-ios-phase2]
    case network
    // [T-ios-network-section]
    case tailscale
    case proxies
    case proxyDetail(proxyId: String)
    case containerDns
    // [T-mcp-oauth-deeplink]
    case mcpIntegrations
    case mcpServerDetail(serverId: String)
}

struct SettingsSheet: View {
    @Binding var showTerminal: Bool
    @AppStorage("appearanceMode") private var appearanceMode: Int = 0
    @Environment(\.dismiss) private var dismiss
    private var deepLink: DeepLinkCoordinator { DeepLinkCoordinator.shared }
    @State private var navPath: [SettingsDestination] = []
    @State private var showFeedbackDialog = false
    @ObservedObject private var hostWriteApproval = ModKitHostWriteApproval.shared

    var body: some View {
        NavigationStack(path: $navPath) {
            List {
                Section {
                    NavigationLink(value: SettingsDestination.providers) {
                        settingsRow("Manage Providers", symbol: providerSettingsSymbol, color: .orange)
                    }
                    .accessibilityIdentifier("settings.row.providers")

                    NavigationLink(value: SettingsDestination.relay) {
                        settingsRow("中转站与额度", symbol: "creditcard", color: .green)
                    }
                    .accessibilityIdentifier("settings.row.relay")

                    NavigationLink(value: SettingsDestination.modelGroups) {
                        settingsRow("Model Groups", symbol: "gearshape.circle.fill", color: .indigo)
                    }
                    .accessibilityIdentifier("settings.row.modelGroups")

                    NavigationLink(value: SettingsDestination.usage) {
                        settingsRow("Token Usage", symbol: "chart.line.uptrend.xyaxis.circle.fill", color: .blue)
                    }
                    .accessibilityIdentifier("settings.row.usage")
                } header: {
                    Text(AppLocalized("LLM Providers"))
                } footer: {
                    Text("配置 AI 服务商、模型分组、API 密钥和 OAuth；模型分组可用于故障回退或负载均衡。")
                }

                Section("外观") {
                    NavigationLink(value: SettingsDestination.appearance) {
                        Label {
                            Text(AppLocalized("Appearance"))
                        } icon: {
                            Image(systemName: "paintbrush.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(.white)
                                .frame(width: 21, height: 21)
                                .background(.indigo, in: Circle())
                        }
                    }
                    .accessibilityIdentifier("settings.row.appearance")
                }

                Section("Agent 运行时") {
                    // [T-tools-granular-switches] First row: per-tool switches.
                    NavigationLink(value: SettingsDestination.tools) {
                        Label {
                            Text(AppLocalized("Agent Tools"))
                        } icon: {
                            Image(systemName: "wrench.and.screwdriver.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(.white)
                                .frame(width: 21, height: 21)
                                .background(.indigo, in: Circle())
                        }
                    }
                    .accessibilityIdentifier("settings.row.tools")
                    // [T-sub-agents-v1] Directly under Agent Tools: the two pages
                    // are the tool surface (which tools exist) and the delegation
                    // surface (who runs a delegated task), so they read as a pair.
                    NavigationLink(value: SettingsDestination.helpers) {
                        Label {
                            Text(AppLocalized("Sub Agents"))
                        } icon: {
                            // [T-agent-icon] Same violet and glyph the agent block
                            // and tool sheet use in chat, so the settings row reads
                            // as the same feature. `glyph` is the bare figure pair
                            // meant for a caller that already draws the disc — the
                            // wider person.2.wave.2 reached the edge of the 21pt
                            // circle at this section's icon size.
                            Image(systemName: HelperAccent.glyph)
                                .font(.system(size: 9))
                                .foregroundStyle(.white)
                                .frame(width: 21, height: 21)
                                .background(HelperAccent.color, in: Circle())
                        }
                    }
                    .accessibilityIdentifier("settings.row.helpers")
                    Button {
                        navPath.append(SettingsDestination.skills)
                    } label: {
                        Label {
                            Text(AppLocalized("Skills"))
                        } icon: {
                            Image(systemName: "puzzlepiece.extension")
                                .font(.system(size: 9))
                                .foregroundStyle(.white)
                                .frame(width: 21, height: 21)
                                .background(.blue, in: Circle())
                        }
                    }
                    .buttonStyle(.plain)
                    .contentShape(Rectangle())
                    .accessibilityIdentifier("settings.row.skills")
                    Button {
                        navPath.append(SettingsDestination.soul)
                    } label: {
                        Label {
                            Text(AppLocalized("Soul"))
                        } icon: {
                            Image(systemName: "sparkles")
                                .font(.system(size: 11))
                                .foregroundStyle(.white)
                                .frame(width: 21, height: 21)
                                .background(.pink, in: Circle())
                        }
                    }
                    .buttonStyle(.plain)
                    .contentShape(Rectangle())
                    .accessibilityIdentifier("settings.row.soul")
                    NavigationLink(value: SettingsDestination.persona) {
                        Label {
                            Text("思维")
                        } icon: {
                            Image(systemName: "lightbulb.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(.white)
                                .frame(width: 21, height: 21)
                                .background(.orange, in: Circle())
                        }
                    }
                    .accessibilityIdentifier("settings.row.persona")
                    NavigationLink(value: SettingsDestination.memory) {
                        Label {
                            Text(AppLocalized("Memory"))
                        } icon: {
                            Image(systemName: "brain.head.profile")
                                .font(.system(size: 9))
                                .foregroundStyle(.white)
                                .frame(width: 21, height: 21)
                                .background(.purple, in: Circle())
                        }
                    }
                    .accessibilityIdentifier("settings.row.memory")
                    NavigationLink(value: SettingsDestination.mcpIntegrations) {
                        Label {
                            Text(AppLocalized("MCP Integrations"))
                        } icon: {
                            Image(systemName: "square.stack.3d.up")
                                .font(.system(size: 9))
                                .foregroundStyle(.white)
                                .frame(width: 21, height: 21)
                                .background(.teal, in: Circle())
                        }
                    }
                    .accessibilityIdentifier("settings.row.mcpIntegrations")
                    NavigationLink(value: SettingsDestination.github) {
                        settingsRow("GitHub 连接", symbol: "chevron.left.forwardslash.chevron.right", color: .black)
                    }
                    .accessibilityIdentifier("settings.row.github")
                    NavigationLink(value: SettingsDestination.environments) {
                        Label {
                            Text(AppLocalized("Environment Variables"))
                        } icon: {
                            Image(systemName: "terminal")
                                .font(.system(size: 9))
                                .foregroundStyle(.white)
                                .frame(width: 21, height: 21)
                                .background(.green, in: Circle())
                        }
                    }
                    .accessibilityIdentifier("settings.row.environments")
                }

                Section("扩展功能") {
                    NavigationLink(value: SettingsDestination.hostAccess) {
                        settingsRow("宿主访问", symbol: "folder.badge.gearshape", color: .teal)
                    }
                    .accessibilityIdentifier("settings.row.hostAccess")
                    NavigationLink(value: SettingsDestination.analysis) {
                        settingsRow("逆向分析与目标 App", symbol: "doc.text.magnifyingglass", color: .purple)
                    }
                    .accessibilityIdentifier("settings.row.analysis")
                }

                Section("存储") {
                    NavigationLink(value: SettingsDestination.storage) {
                        Label {
                            Text(AppLocalized("Storage"))
                        } icon: {
                            Image(systemName: "archivebox")
                                .font(.system(size: 9))
                                .foregroundStyle(.white)
                                .frame(width: 21, height: 21)
                                .background(.blue, in: Circle())
                        }
                    }
                    .accessibilityIdentifier("settings.row.storage")
                    NavigationLink(value: SettingsDestination.sharedFolders) {
                        Label {
                            Text(AppLocalized("Shared Folders"))
                        } icon: {
                            Image(systemName: "folder.fill.badge.person.crop")
                                .font(.system(size: 9))
                                .foregroundStyle(.white)
                                .frame(width: 21, height: 21)
                                .background(.green, in: Circle())
                        }
                    }
                    .accessibilityIdentifier("settings.row.sharedFolders")
                    NavigationLink(value: SettingsDestination.mountedFolders) {
                        Label {
                            // [FIX-261024-07] Red dot while a mount needs its
                            // folder re-selected (new device / restored backup).
                            HStack {
                                Text(AppLocalized("Mount External Folders"))
                                Spacer()
                                MountReauthorizationDot()
                            }
                        } icon: {
                            Image(systemName: "externaldrive.badge.plus")
                                .font(.system(size: 9))
                                .foregroundStyle(.white)
                                .frame(width: 21, height: 21)
                                .background(.orange, in: Circle())
                        }
                    }
                    .accessibilityIdentifier("settings.row.mountedFolders")
                    if #available(iOS 17.0, *) {
                        NavigationLink(value: SettingsDestination.cloudSync) {
                            Label {
                                Text(AppLocalized("iCloud Sync"))
                            } icon: {
                                Image(systemName: "icloud")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.white)
                                    .frame(width: 21, height: 21)
                                    .background(.cyan, in: Circle())
                            }
                        }
                        .accessibilityIdentifier("settings.row.cloudSync")
                    }
                    NavigationLink(value: SettingsDestination.backup) {
                        Label {
                            // Not just "Backup": this screen is both halves of
                            // the feature, and on a new device restore is the
                            // only one the user is looking for.
                            Text(AppLocalized("Backup & Restore"))
                        } icon: {
                            // arrow.triangle.2.circlepath reads as a round trip
                            // rather than a one-way export.
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 9))
                                .foregroundStyle(.white)
                                .frame(width: 21, height: 21)
                                .background(.indigo, in: Circle())
                        }
                    }
                    .accessibilityIdentifier("settings.row.backup")
                }

                Section("网络") {
                    NavigationLink(value: SettingsDestination.network) {
                        settingsRow("Network Routing", symbol: "network", color: .indigo)
                    }
                    .accessibilityIdentifier("settings.row.network")
                    NavigationLink(value: SettingsDestination.proxies) {
                        settingsRow("Proxies", symbol: "arrow.triangle.branch", color: .orange)
                    }
                    .accessibilityIdentifier("settings.row.proxies")
                    NavigationLink(value: SettingsDestination.tailscale) {
                        settingsRow("Tailscale", symbol: "point.3.connected.trianglepath.dotted", color: .blue)
                    }
                    .accessibilityIdentifier("settings.row.tailscale")
                    NavigationLink(value: SettingsDestination.containerDns) {
                        settingsRow("Shell Container DNS", symbol: "server.rack", color: .teal)
                    }
                    .accessibilityIdentifier("settings.row.containerDns")
                    // [FEAT-261019-10] minis-bonjour on/off (default on).
                    LocalDiscoveryToggle()
                }

                Section("权限") {
                    NavigationLink(value: SettingsDestination.permissions) {
                        Label {
                            Text(AppLocalized("Permissions"))
                        } icon: {
                            Image(systemName: "lock.shield")
                                .font(.system(size: 9))
                                .foregroundStyle(.white)
                                .frame(width: 21, height: 21)
                                .background(.red, in: Circle())
                        }
                    }
                    .accessibilityIdentifier("settings.row.permissions")
                    if BiometricAuth.isAvailable {
                        NavigationLink(value: SettingsDestination.biometric) {
                            Label {
                                Text("\(BiometricAuth.biometryDisplayName) 保护")
                            } icon: {
                                // Match SF Symbol to the device's actual sensor — Touch ID
                                // devices showed a Face ID glyph here before.
                                Image(systemName: BiometricAuth.biometryIconName)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.white)
                                    .frame(width: 21, height: 21)
                                    .background(.teal, in: Circle())
                            }
                        }
                        .accessibilityIdentifier("settings.row.biometric")
                    }
                }

                Section("日志") {
                    NavigationLink(value: SettingsDestination.logs) {
                        Label {
                            Text(AppLocalized("Logs"))
                        } icon: {
                            Image(systemName: "doc.text")
                                .font(.system(size: 9))
                                .foregroundStyle(.white)
                                .frame(width: 21, height: 21)
                                .background(.gray, in: Circle())
                        }
                    }
                    .accessibilityIdentifier("settings.row.logs")
                }

                Section("关于") {
                    NavigationLink(value: SettingsDestination.about) {
                        Label {
                            Text(AppLocalized("About Minis"))
                        } icon: {
                            Image(systemName: "info")
                                .font(.system(size: 9))
                                .foregroundStyle(.white)
                                .frame(width: 21, height: 21)
                                .background(.indigo, in: Circle())
                        }
                    }
                    .accessibilityIdentifier("settings.row.about")
                    Link(destination: URL(string: "https://openminis.github.io/privacy-policy.html")!) {
                        Label {
                            Text(AppLocalized("Privacy Policy"))
                        } icon: {
                            Image(systemName: "hand.raised")
                                .font(.system(size: 9))
                                .foregroundStyle(.white)
                                .frame(width: 21, height: 21)
                                .background(.teal, in: Circle())
                        }
                    }
                    Button {
                        showFeedbackDialog = true
                    } label: {
                        Label {
                            Text(AppLocalized("Feedback"))
                        } icon: {
                            Image(systemName: "bubble.left.and.bubble.right.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(.white)
                                .frame(width: 21, height: 21)
                                .background(.indigo, in: Circle())
                        }
                    }
                    .foregroundStyle(.primary)
                    .confirmationDialog("反馈问题", isPresented: $showFeedbackDialog, titleVisibility: .visible) {
                        Button("报告 GitHub 问题") {
                            if let url = Self.makeBugReportURL() { UIApplication.shared.open(url) }
                        }
                        Button("Telegram 反馈") {
                            if let url = URL(string: "https://t.me/+2NzhOJuzRyI1YmM1") { UIApplication.shared.open(url) }
                        }
                        Button("邮件反馈") {
                            if let url = Self.makeFeedbackEmailURL() { UIApplication.shared.open(url) }
                        }
                        Button("取消", role: .cancel) {}
                    }
                }

            }
            .accessibilityIdentifier("settings.root")
            .navigationTitle(AppLocalized("Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppLocalized("Done")) { dismiss() }
                }
            }
            .navigationDestination(for: SettingsDestination.self) { dest in
                switch dest {
                case .helpers:
                    HelperSettingsView()
                case .relay:
                    MMKRelaySettingsView()
                case .github:
                    MMKGitHubSettingsView(service: ModKitRuntime.github)
                case .cloudSync:
                    if #available(iOS 17.0, *) { CloudSyncSettingsV2View() }
                case .backup:
                    BackupAndRestoreView()
                case .biometric:
                    FaceIDProtectionSettingsView()
                case .providers:
                    ProviderInstancesView()
                case .providerDetail(let id):
                    ProviderInstanceDetailView(instanceId: id)
                case .modelGroups:
                    ModelGroupsView()
                case .modelGroupDetail(let id):
                    ModelGroupDetailView(groupId: id)
                case .usage:
                    UsageStatsView()
                case .skills:
                    SkillsManagementView()
                case .soul:
                    SoulSettingsView()
                case .persona:
                    ModKitPersonaView()
                case .hostAccess:
                    MMKHostAccessSettingsView(manager: ModKitRuntime.host)
                case .analysis:
                    MMKAnalysisSettingsView(
                        settings: ModKitRuntime.analysis,
                        probe: { try await ModKitRuntime.probeAnalysisTools() },
                        targets: { AnyView(MMKTargetAppsView(catalog: ModKitInstalledCatalog(), delivery: ModKitRuntime.analysisDelivery)) }
                    )
                case .tools:
                    ToolsSettingsView()
                case .terminalSettings:
                    MMKTerminalSettingsView(settings: ModKitRuntime.terminal)
                case .deviceTerminal:
                    DeviceShellConsoleView()
                case .deviceStatus:
                    DeviceStatusView()
                case .marketplace:
                    MarketplaceView()
                case .gitWorkspace:
                    GitWorkspaceView(embedsNavigation: false)
                case .packages:
                    DevicePackagesView()
                case .deviceFiles:
                    FileBrowserView.deviceRoot()
                case .systemChanges:
                    SystemChangesView()
                case .modelOptimization:
                    ModelOptimizationSettingsView()
                case .memory:
                    MemoryManagementView()
                case .storage:
                    StorageManagementView()
                case .mountedFolders:
                    MountedFoldersSettingsView()
                case .sharedFolders:
                    SharedFoldersSettingsView()
                case .logs:
                    // Pull a one-shot tab hint from the deep link router
                    // (e.g. `?tab=config-audit`). LogManagementView clears
                    // its local state independently; the published value
                    // here is consumed once and reset to nil.
                    LogManagementView(initialTab: deepLink.pendingLogsTab ?? "logs")
                        .onAppear { deepLink.pendingLogsTab = nil }
                case .appearance:
                    AppearanceSettingsView()
                case .background:
                    EnhancedBackgroundSettingsView()
                case .about:
                    AboutView()
                case .environments:
                    EnvironmentVariablesView()
                case .network:
                    NetworkSettingsView(page: .routing)
                case .tailscale:
                    NetworkSettingsView(page: .tailscale)
                case .proxies:
                    NetworkSettingsView(page: .proxies)
                case .proxyDetail(let proxyId):
                    NetworkSettingsView(page: .proxies, initialEditProxyId: proxyId)
                case .containerDns:
                    ContainerDnsSettingsView()
                case .permissions:
                    OffloadPermissionSettingsView()
                // [T-mcp-oauth-deeplink] Detail = the list view told to open
                // the server's edit sheet on appear; a deleted/unknown server
                // just lands on the list (no crash, sensible fallback).
                case .mcpIntegrations:
                    MCPIntegrationsView()
                case .mcpServerDetail(let serverId):
                    MCPIntegrationsView(initialEditServerId: serverId)
                }
            }
            .onAppear {
                applyPendingDeepLink()
                // Legacy flags — kept so older call sites keep working.
                if deepLink.showEnvironmentVariables {
                    navPath.append(SettingsDestination.environments)
                    deepLink.showEnvironmentVariables = false
                }
                if deepLink.showPermissions {
                    navPath.append(SettingsDestination.permissions)
                    deepLink.showPermissions = false
                }
                // Restore the user's location after a language-change rebuild.
                // AppearanceSettingsView's language picker writes this flag
                // right before flipping `appLanguage`, knowing the root
                // `.id(appLanguage)` will tear the whole tree down. ContentView
                // re-opens the sheet on re-mount; here we push back to the
                // destination so the user lands where they were, now rendered
                // in the new language.
                if let dest = UserDefaults.standard.string(forKey: "pendingSettingsReopen") {
                    UserDefaults.standard.removeObject(forKey: "pendingSettingsReopen")
                    switch dest {
                    case "appearance":
                        navPath.append(SettingsDestination.appearance)
                    default:
                        break
                    }
                }
            }
            // Observe only navigation requests, not every coordinator write.
            // @Published emits before storage changes; deliver after that write
            // so applyPendingDeepLink reads the new target, outside layout.
            .onReceive(DeepLinkCoordinator.shared.$pendingSettingsTarget
                .dropFirst().receive(on: DispatchQueue.main)) { _ in
                applyPendingDeepLink()
            }
        }
        // [FEAT-261105-11] Mirrored in Arabic / Persian; a no-op otherwise.
        .alert("宿主文件修改确认", isPresented: Binding(
            get: { hostWriteApproval.pending != nil },
            set: { if !$0 { hostWriteApproval.resolve(false) } }
        )) {
            Button("取消", role: .cancel) { hostWriteApproval.resolve(false) }
            Button("允许本次", role: .destructive) { hostWriteApproval.resolve(true) }
        } message: { Text(hostWriteApproval.pending ?? "") }
        .settingsLayoutDirection()
        .preferredColorScheme(appearanceMode == 1 ? .light : appearanceMode == 2 ? .dark : nil)
        .appFontScale()
    }

    private var providerSettingsSymbol: String {
        if #available(iOS 26.0, *) { return "key.circle.fill" }
        return "lock.circle.fill"
    }

    /// A settings row: a title and a white symbol in a coloured circle, like
    /// every other row on this page.
    private func settingsRow(_ title: String, symbol: String, color: Color) -> some View {
        Label {
            Text(AppLocalized(String.LocalizationValue(title)))
        } icon: {
            Image(systemName: symbol)
                .font(.system(size: 9))
                .foregroundStyle(.white)
                .frame(width: 21, height: 21)
                .background(color, in: Circle())
        }
    }

    /// Translate `DeepLinkCoordinator.pendingSettingsTarget` into a
    /// NavigationStack push and clear the pending value. Called from
    /// `onAppear` (cold-start deep link) and `onChange` (deep link
    /// arriving while the sheet is already open).
    ///
    /// `.environments` keeps its existing prefill semantics — the
    /// environments view consumes `pendingEnvVarCreate` separately on
    /// appear, so we only have to navigate here.
    private func applyPendingDeepLink() {
        guard let target = deepLink.pendingSettingsTarget else { return }
        // Reset path so deep links are predictable: a deep link always
        // lands on the requested destination as the only stack entry,
        // not on top of whatever the user was browsing earlier.
        navPath = []
        switch target {
        case .home:
            break // already at Settings root
        case .providers:
            navPath.append(SettingsDestination.providers)
        case .providerDetail(let id):
            navPath.append(SettingsDestination.providers)
            navPath.append(SettingsDestination.providerDetail(instanceId: id))
        case .modelGroups:
            navPath.append(SettingsDestination.modelGroups)
        case .modelGroupDetail(let id):
            navPath.append(SettingsDestination.modelGroups)
            navPath.append(SettingsDestination.modelGroupDetail(groupId: id))
        case .usage:
            navPath.append(SettingsDestination.usage)
        case .skills:
            navPath.append(SettingsDestination.skills)
        case .soul:
            navPath.append(SettingsDestination.soul)
        case .tools:
            navPath.append(SettingsDestination.tools)
        case .modelOptimization:
            navPath.append(SettingsDestination.modelOptimization)
        case .memory:
            navPath.append(SettingsDestination.memory)
        case .storage:
            navPath.append(SettingsDestination.storage)
        case .mountedFolders:
            navPath.append(SettingsDestination.mountedFolders)
        case .sharedFolders:
            navPath.append(SettingsDestination.sharedFolders)
        case .logs:
            navPath.append(SettingsDestination.logs)
        case .appearance:
            navPath.append(SettingsDestination.appearance)
        case .background:
            navPath.append(SettingsDestination.background)
        case .about:
            navPath.append(SettingsDestination.about)
        case .permissions:
            navPath.append(SettingsDestination.permissions)
        case .environments:
            navPath.append(SettingsDestination.environments)
        case .network:
            navPath.append(SettingsDestination.network)
        case .tailscale:
            navPath.append(SettingsDestination.tailscale)
        case .proxies:
            navPath.append(SettingsDestination.proxies)
        case .proxyDetail(let id):
            navPath.append(SettingsDestination.proxyDetail(proxyId: id))
        case .containerDns:
            navPath.append(SettingsDestination.containerDns)
        case .mcpIntegrations:
            navPath.append(SettingsDestination.mcpIntegrations)
        case .mcpServerDetail(let id):
            navPath.append(SettingsDestination.mcpServerDetail(serverId: id))
        }
        deepLink.pendingSettingsTarget = nil
    }

    /// Compose the feedback mailto URL with a prefilled body that includes
    /// app version, iOS version, and a machine identifier, plus a prompt
    /// asking the user to attach a screenshot manually (mailto:// can't
    /// auto-attach). Using URLComponents so the subject and body go through
    /// proper URL encoding without hand-rolling addingPercentEncoding calls.
    fileprivate static func makeFeedbackEmailURL() -> URL? {
        let bundle = Bundle.main
        let appVersion = bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = bundle.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        let iosVersion = UIDevice.current.systemVersion
        let device = machineIdentifier()

        let body = """
        Please describe your feedback:


        ---
        App Version: \(appVersion) (\(build))
        iOS Version: \(iosVersion)
        Device: \(device)

        Screenshot (optional): Please attach a screenshot if relevant.
        """

        var components = URLComponents()
        components.scheme = "mailto"
        components.path = "dev@openminis.app"
        components.queryItems = [
            URLQueryItem(name: "subject", value: "Minis Feedback"),
            URLQueryItem(name: "body", value: body),
        ]
        return components.url
    }

    /// Build the GitHub Issue URL with a bilingual bug-report template
    /// pre-filled with platform / OS / app / device info. SwiftUI `Link`
    /// hands the URL to UIApplication.shared.open, which routes to Safari.
    fileprivate static func makeBugReportURL() -> URL? {
        let bundle = Bundle.main
        let appVersion = bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = bundle.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        let iosVersion = UIDevice.current.systemVersion
        let device = machineIdentifier()

        let body = """
        ## 📝 Problem Summary

        <!-- Briefly describe the issue you encountered -->


        ## 📱 Basic Information

        | Field | Value |
        |-------|-------|
        | Platform | iOS |
        | OS Version | iOS \(iosVersion) |
        | Minis Version | \(appVersion) (build \(build)) |
        | Device Model | \(device) |

        ## 🔁 Steps to Reproduce

        1.
        2.
        3.

        ## ❌ Error Details

        ```
        paste error here
        ```

        ## ✅ Expected Behavior



        ## 🗂️ Additional Information

        """

        var components = URLComponents(string: "https://github.com/OpenMinis/OpenMinis/issues/new")
        components?.queryItems = [
            URLQueryItem(name: "template", value: "bug_report.md"),
            URLQueryItem(name: "title", value: "[Bug] "),
            URLQueryItem(name: "body", value: body),
        ]
        return components?.url
    }

    /// Returns the hardware model identifier, e.g. "iPhone16,2".
    /// `UIDevice.current.model` returns the generic "iPhone" / "iPad" and
    /// isn't useful in a bug report, so we fall back to utsname.
    private static func machineIdentifier() -> String {
        var sys = utsname()
        uname(&sys)
        let id = withUnsafePointer(to: &sys.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(_SYS_NAMELEN)) {
                String(cString: $0)
            }
        }
        return id.isEmpty ? UIDevice.current.model : id
    }
}

#Preview {
    ContentView()
}
