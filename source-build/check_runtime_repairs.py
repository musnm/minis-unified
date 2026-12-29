#!/usr/bin/env python3
"""Static checks for the unified Pro + ModKit source tree."""
from pathlib import Path
import ast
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
gate = ios / "iSH/Terminal/ModKit/ModKitContextGate.swift"
assert not gate.exists()
for f in [dest / "ModKitAnalysisRuntime.swift", modkit / "features/05-reverse-toolchain/src/ReverseTools.swift", modkit / "toolchain/setup_rootfs.sh"]:
    text = f.read_text()
    assert "pdg;q" in text and "r2 -L" not in text and "r2 -qc 'Lc'" not in text
print("PASS: unified source contracts, single settings entries, removed proxy, JIT status and Python syntax")
