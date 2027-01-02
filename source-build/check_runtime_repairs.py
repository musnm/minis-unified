#!/usr/bin/env python3
"""Static checks for the unified Pro + ModKit source tree."""
from pathlib import Path
import ast
import json
import re
import sys

root = Path(sys.argv[1])
ios = root / "src/ios"
modkit = root / "vendor/modkit"
dest = ios / "iSH/Terminal/ModKit"

for source in (root / "source-build").glob("*.py"):
    ast.parse(source.read_text(), filename=str(source))

assert (modkit / "build/ModKitAppCatalog.m").is_file()
for source in (modkit / "build").glob("*.py"):
    ast.parse(source.read_text(), filename=str(source))

settings = (ios / "Views/Settings/SettingsSheet.swift").read_text()
tools = (ios / "Views/Settings/ToolsSettingsView.swift").read_text()
assert settings.count('Section("扩展功能")') == 1
assert settings.count('ModKitPersonaView()') == 1
assert settings.count('MMKHostAccessSettingsView(') == 1
assert settings.count('MMKAnalysisSettingsView(') == 1
assert 'captureProxy' not in settings

assert "ProJITCanExecute" in tools
assert "jitDebuggerAttached" in tools
assert "jitRegionInstalled" in tools

for folder in [ios, modkit / "features"]:
    for source in folder.rglob("*.swift"):
        text = source.read_text()
        assert "MMKProxySettingsView" not in text and "MITMProxy" not in text, source

for f in [dest / "0_HostAccessManager.swift", modkit / "features/03-host-access/reconstruction/Sources/HostAccessKit/HostAccessManager.swift"]:
    text = f.read_text()
    assert "detectedJailbreakRoot" in text and "setJailbreakRoot" in text and "/var/containers/Bundle/Application" in text
for f in [dest / "3_AnalysisViews.swift", modkit / "features/05-reverse-toolchain/reconstruction/Sources/ReverseAnalysisKit/AnalysisViews.swift"]:
    text = f.read_text()
    assert "Task.detached" in text and "枚举失败" in text and "ProgressView()" in text
for f in [dest / "8_PersonaViews.swift", modkit / "features/07-persona-injection/reconstruction/PersonaViews.swift"]:
    text = f.read_text()
    assert "editing = nil" in text and "self.id = value.id" in text
assert (dest / "ModKitAppCatalog.m").read_text().count("ModKitAppCatalog") > 0
assert (modkit / "features/05-reverse-toolchain/reconstruction/Sources/ReverseAnalysisKit/AppCatalog.swift").exists()
assert "g_jit_region_installed" in (ios / "iSH/ISHKernel.m").read_text()
tools = (ios / "Views/Settings/ToolsSettingsView.swift").read_text()
for mode in ["source", "jit", "optimized"]:
    assert f".tag(LinuxAcceleration.{mode})" in tools
assert "static let defaultMode = automatic" not in tools
assert "Stepper(value: $jitRegionMB" in tools
assert "DeviceEnvironmentInfo.shared" not in (ios / "Agent/Offload/OffloadPermissionManager.swift").read_text()
jit_source = (ios / "iSH/ISHKernel.m").read_text()
assert "ish_cs_debugged" in jit_source
assert "setJITTrapServicerExpected" in jit_source
assert "jitRegionClaimed" in jit_source
assert tools.count('Label("上下文窗口", systemImage: "text.alignleft")') == 1
assert "modKitAutoContextEnabled" not in (ios / "Agent/Chat/AIChatViewModel+Compaction.swift").read_text()
assert "modKitAutoContextEnabled" not in (ios / "Agent/Chat/AIChatViewModel+Offloading.swift").read_text()

# Artifacts must be a working chain: visible page, explicit model marker,
# successful write/edit recording, and a source file included by the synced
# ContentView group. A page-only stub is not sufficient.
artifacts = ios / "Views/ContentView/ArtifactsGallery.swift"
assert artifacts.is_file()
artifact_text = artifacts.read_text()
assert "final class ArtifactStore" in artifact_text
assert "struct ArtifactsGalleryView" in artifact_text
assert "artifacts.json" in artifact_text
catalog = json.loads((ios / "Localizable.xcstrings").read_text())["strings"]
# Every literal gallery label must resolve in English and Simplified Chinese.
for key in set(re.findall(r'(?:AppLocalized|LKey)\("([^"\\]*)"', artifact_text)):
    if "\\(" in key:
        continue
    for language in ["en", "zh-Hans"]:
        unit = catalog[key]["localizations"][language]["stringUnit"]
        assert unit["state"] == "translated" and unit["value"], (key, language)
for key in ["Edited %@", "All Types"]:
    assert key in catalog
    for language in ["en", "zh-Hans"]:
        unit = catalog[key]["localizations"][language]["stringUnit"]
        assert unit["state"] == "translated" and unit["value"], (key, language)
assert 'String(format: AppLocalized("Edited %@")' in artifact_text
for page_name in ["DevicePackagesView.swift", "DeviceStatusView.swift", "GitWorkspaceView.swift", "MarketplaceView.swift"]:
    page = (ios / "Views/ContentView/Sheets" / page_name).read_text()
    for source_key in set(re.findall(r'AppLocalized\("([^"\\]*)"', page)):
        key = re.sub(r"\\+\([^)]*\)", "%@", source_key)
        assert key in catalog, (page_name, key)
        for language in ["en", "zh-Hans"]:
            unit = catalog[key]["localizations"][language]["stringUnit"]
            assert unit["state"] == "translated" and unit["value"], (page_name, key, language)
assert "case artifacts" in settings or "case artifacts" in (ios / "Views/ContentView/ContentView.swift").read_text()
# The Pro runtime section routes every screenshot destination to a real view.
for label, destination in [
    ("Device Terminal", "SettingsDestination.deviceTerminal"),
    ("Device Status", "SettingsDestination.deviceStatus"),
    ("Marketplace", "SettingsDestination.marketplace"),
    ("Git Workspace", "SettingsDestination.gitWorkspace"),
    ("Packages", "SettingsDestination.packages"),
    ("Device Files", "SettingsDestination.deviceFiles"),
    ("System Changes", "SettingsDestination.systemChanges"),
]:
    assert label in tools and destination in tools, (label, destination)
assert "struct DeviceShellConsoleView" in tools
assert "struct SystemChangesView" in tools
assert "case deviceTerminal" in settings and "DeviceShellConsoleView()" in settings
assert "case deviceStatus" in settings and "DeviceStatusView()" in settings
assert "case marketplace" in settings and "MarketplaceView()" in settings
assert "case gitWorkspace" in settings and "GitWorkspaceView(embedsNavigation: false)" in settings
assert "case packages" in settings and "DevicePackagesView()" in settings
assert "case deviceFiles" in settings and "FileBrowserView.deviceRoot()" in settings
assert "case systemChanges" in settings and "SystemChangesView()" in settings
assert "SystemWriteBackupEntry" in (ios / "Agent/Chat/AIChatViewModel+FileTools.swift").read_text()
assert "static func deviceRoot()" in (ios / "Views/Rootfs/FileBrowserView.swift").read_text()
assert "var isSandboxed: Bool" in (ios / "Agent/Chat/AIChatViewModel+ISHCommand.swift").read_text()
for source in [
    ios / "Agent/Chat/AIChatViewModel+ToolDefinitions.swift",
    ios / "Agent/Chat/AIChatViewModel+ConcurrentTools.swift",
    ios / "Agent/Chat/AIChatViewModel+SystemPrompt.swift",
]:
    text = source.read_text()
    assert "artifact" in text.lower(), source
assert "recordArtifact(argsJson: argsJson)" in (ios / "Agent/Chat/AIChatViewModel+ConcurrentTools.swift").read_text()

# Permission rows, live host grants, current-process identity/signature, and navigation destinations stay in sync.
permission_manager = (ios / "Agent/Offload/OffloadPermissionManager.swift").read_text()
assert "final class PermissionDeviceCapabilities" in permission_manager
assert "FileManager.default" in permission_manager
assert "isJailbroken" in permission_manager
assert "DeviceRootExecution.probe()" in permission_manager
assert "jitAvailable" in permission_manager
assert "host.permission(for: accessPath)" in permission_manager
assert 'host.permission(for: "/")' in permission_manager
assert "inspectCurrentProcessEntitlements" in permission_manager
permission_view = (ios / "Views/Settings/OffloadPermissionSettingsView.swift").read_text()
assert "filter { $0.showInSettings && $0.category == .privacy }" in permission_view
assert 'Text("当前生效权限")' in permission_view
assert 'NavigationLink(value: SettingsDestination.hostAccess)' not in permission_view
assert "effectiveSystemFileAccessStatus" in permission_manager
assert "currentExecutionModeStatus" in permission_manager
assert "signatureEntitlementSummary" in permission_view
assert '“部分提速”是兼容状态，不是更新失败。' in (ios / "Views/Rootfs/AOJITSettingsView.swift").read_text()
assert '当前文件不在此镜像的兼容范围内' in (ios / "Views/Rootfs/AOJITSettingsView.swift").read_text()
assert 'case .notInstalled, .mismatch: return true' in (ios / "Views/Rootfs/AOJITSettingsView.swift").read_text()
assert 'case .notInstalled, .mismatch, .family: return true' not in (ios / "Views/Rootfs/AOJITSettingsView.swift").read_text()
assert 'let report = ISHKernel.aojitStatusReport()' in (ios / "Views/Rootfs/AOJITSettingsView.swift").read_text()
assert 'self.states = result' in (ios / "Views/Rootfs/AOJITSettingsView.swift").read_text()
assert '"Read-only"' not in permission_view
settings = (ios / "Views/Settings/SettingsSheet.swift").read_text()
assert 'AppLocalized("Soul")' in settings and 'Text("思维")' in settings
assert "NavigationLink(value: SettingsDestination.skills)" in settings
assert "NavigationLink(value: SettingsDestination.soul)" in settings
assert 'Button {\n                        navPath.append(SettingsDestination.skills)' not in settings
assert 'Button {\n                        navPath.append(SettingsDestination.soul)' not in settings
assert settings.count('Image(systemName: "sparkles")') == 1
assert 'Image(systemName: "lightbulb.fill")' in settings
assert "enum SettingsDestination: Hashable" in settings
assert "case terminalSettings" in settings and "case deviceTerminal" in settings
assert "MMKTerminalSettingsView(settings: ModKitRuntime.terminal)" in settings
assert "struct DeviceShellConsoleView" in tools
tools = (ios / "Views/Settings/ToolsSettingsView.swift").read_text()
assert "await refreshJITState()" in tools
assert "ProJITCanExecute()" in tools
assert "Task.detached(priority: .utility) { DeviceShellExecutor.shellPath }" in tools
assert "DeviceRootExecution.isEnabled" in tools
gate = ios / "iSH/Terminal/ModKit/ModKitContextGate.swift"
assert not gate.exists()
for f in [dest / "ModKitAnalysisRuntime.swift", modkit / "features/05-reverse-toolchain/src/ReverseTools.swift", modkit / "toolchain/setup_rootfs.sh"]:
    text = f.read_text()
    assert "pdg;q" in text and "r2 -L" not in text and "r2 -qc 'Lc'" not in text
print("PASS: unified source contracts, single settings entries, removed proxy, Artifacts and Pro device-feature routes, localization, JIT status and Python syntax")
