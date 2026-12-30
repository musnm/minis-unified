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
assert 'Section("扩展功能")' not in settings
assert settings.count('Text("开发者")') == 1
assert settings.count('Text("逆向工具")') == 1
assert settings.count('ModKitPersonaView()') == 1
assert settings.count('MMKHostAccessSettingsView(') == 1
assert settings.count('MMKAnalysisSettingsView(') == 1
assert 'captureProxy' not in settings

for name in ["ToolsSettingsView.swift", "OffloadPermissionSettingsView.swift"]:
    text = (ios / "Views/Settings" / name).read_text()
    assert "jitRegionInstalled()" in text or "jitRegionInstalled" in text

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
assert "static let defaultMode = automatic" in tools
for mode in ["automatic", "source", "jit", "optimized"]:
    assert f".tag(LinuxAcceleration.{mode})" in tools
assert "Stepper(value: $jitRegionMB" in tools
assert "DeviceEnvironmentInfo.shared" not in (ios / "Agent/Offload/OffloadPermissionManager.swift").read_text()
assert "if (atomic_load(&g_jit_region_installed)) return YES;" in (ios / "iSH/ISHKernel.m").read_text()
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
    ("Device Terminal", "DeviceShellConsoleView()"),
    ("Device Status", "DeviceStatusView()"),
    ("Marketplace", "MarketplaceView()"),
    ("Git Workspace", "GitWorkspaceView(embedsNavigation: false)"),
    ("Packages", "DevicePackagesView()"),
    ("Device Files", "FileBrowserView.deviceRoot()"),
    ("System Changes", "SystemChangesView()"),
]:
    assert label in tools and destination in tools, (label, destination)
assert "struct DeviceShellConsoleView" in tools
assert "struct SystemChangesView" in tools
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

# Root Execution must be proven by the native Root persona shell, never by
# the App process UID. The child must report both uid and gid 0.
permission_manager = (ios / "Agent/Offload/OffloadPermissionManager.swift").read_text()
assert "ModKitNativeShell.execute" in permission_manager
assert '"id -u && id -g"' in permission_manager
assert "geteuid() == 0" not in permission_manager
gate = ios / "iSH/Terminal/ModKit/ModKitContextGate.swift"
assert not gate.exists()
for f in [dest / "ModKitAnalysisRuntime.swift", modkit / "features/05-reverse-toolchain/src/ReverseTools.swift", modkit / "toolchain/setup_rootfs.sh"]:
    text = f.read_text()
    assert "pdg;q" in text and "r2 -L" not in text and "r2 -qc 'Lc'" not in text
print("PASS: unified source contracts, single settings entries, removed proxy, Artifacts and Pro device-feature routes, localization, JIT status and Python syntax")
