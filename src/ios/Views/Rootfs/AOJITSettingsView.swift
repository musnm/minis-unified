//
//  AOJITSettingsView.swift
//  MinisApp
//
//  [T-ios-aojit] AOJIT: ahead-of-time compiled JIT translations for the Shell
//  Container. The ARM64 JIT's translations of a few guest programs were
//  recorded and assembled into the app (deps/aot, libish_aot.a); with the
//  switch on, the kernel runs that native code instead of emulating those
//  programs instruction by instruction. On by default.
//

import SwiftUI

@MainActor
final class AOJITSettingsModel: ObservableObject {
    @Published var enabled: Bool = ISHKernel.isAOJITEnabled()
    @Published var states: [String: AOJITModuleState] = [:]
    @Published var runtime = AOJITRuntimeStatus(report: "")
    @Published var fixing: String?
    @Published var fixError: String?
    @Published var fixNotice: String?

    func setEnabled(_ on: Bool) {
        ISHKernel.setAOJITEnabled(on)
        enabled = on
        if on { refresh() }
    }

    func refresh() {
        for image in AOJITImage.catalog { states[image.id] = .checking }
        Task.detached(priority: .userInitiated) {
            let result = Dictionary(uniqueKeysWithValues: AOJITImage.catalog.map { ($0.id, AOJITModuleProbe.state(for: $0)) })
            await MainActor.run {
                self.states = result
            }

            // The runtime coverage report is additional detail. Publish the
            // independent module/build match first so rows do not remain on
            // “Checking” if jit_describe is slow or unavailable.
            let report = ISHKernel.aojitStatusReport()
            await MainActor.run {
                self.runtime = AOJITRuntimeStatus(report: report)
            }
        }
    }

    /// Start the Shell Container on demand. Rootfs Management can be opened
    /// before the terminal has ever been used, so an install action must not
    /// silently stop at `isBooted == false`.
    private nonisolated static func ensureShellContainerBooted() throws {
        if ISHKernel.isShellRuntimeDisabledForDiagnostics() {
            throw NSError(domain: "AOJIT", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Shell Container 已被诊断设置关闭"])
        }
        if ISHKernel.shared.isBooted { return }
        try RootfsManager.shared.installIfNeeded()
        let status = ISHKernel.shared.boot(withRootPath: RootfsManager.shared.rootfsPath.path)
        guard status >= 0 else {
            throw NSError(domain: "AOJIT", code: Int(status),
                          userInfo: [NSLocalizedDescriptionKey: "Shell Container 启动失败（\(status)）"])
        }
        RootfsManager.shared.applyDefaultMountOverlay()
        NetworkMountActivator.activateAll()
        MinisFsRouter.shared.installHook()
    }

    /// Update the current compatible package with apk, then re-check.
    /// The recorded AOJIT build is a matching reference, not an install pin.
    func fix(_ image: AOJITImage) {
        guard image.installPackageName != nil, fixing == nil else { return }
        fixing = image.id
        fixError = nil
        fixNotice = nil
        Task.detached(priority: .userInitiated) {
            var output = ""
            var exitCode = -1
            do {
                try Self.ensureShellContainerBooted()
                let result = ISHShellExecutor.executeCommandSync(
                    image.installCommand + " 2>&1", timeout: 900, lineCallback: nil)
                output = result.output
                exitCode = Int(result.exitCode)
            } catch {
                output = error.localizedDescription
            }
            let tail = output.split(separator: "\n").suffix(8).joined(separator: "\n")
            await MainActor.run {
                self.fixing = nil
                if exitCode == 0 {
                    self.fixNotice = "已安装 \(image.installPackageName ?? image.build.package) 当前仓库版本。下方徽标会说明它是否匹配 AOJIT 镜像；“部分提速”是兼容状态，不是更新失败。"
                } else {
                    self.fixError = "AOJIT 更新失败：\n\(tail.isEmpty ? "没有返回错误信息" : tail)"
                }
                self.refresh()
            }
        }
    }

    /// [T-aojit-restore] Plan B: put a core package (musl, busybox) back to
    /// the build bundled with the app. Only offered when the installed build
    /// matches none of the recorded images, and only called from the warning
    /// alert (AOJITSettingsSection). The work is done in the guest by
    /// AOJITRestore/restore.sh; see its header for the safety steps.
    func restore(_ image: AOJITImage) {
        guard !image.restorePackages.isEmpty, fixing == nil else { return }
        guard let bundled = Bundle.main.url(forResource: "AOJITRestore", withExtension: nil) else {
            fixError = AppLocalized("The bundled packages are missing from this build of the app.")
            return
        }
        fixing = image.id
        fixError = nil
        fixNotice = nil
        let target = image.build.package
        let packages = image.restorePackages.joined(separator: " ")
        Task.detached(priority: .userInitiated) {
            let stage = "/var/cache/minis-aojit/bundled"
            var code: Int32 = -1
            var output = ""
            do {
                try Self.ensureShellContainerBooted()
                try RootfsManager.shared.stageFiles(from: bundled, toLinuxDir: stage)
                // rm from inside the guest so meta.db drops the staged files too.
                let result = ISHShellExecutor.executeCommandSync(
                    "sh \(stage)/restore.sh \(stage) \(packages) 2>&1; rc=$?; rm -rf \(stage); exit $rc",
                    timeout: 900, lineCallback: nil)
                code = result.exitCode
                output = result.output
            } catch {
                output = error.localizedDescription
            }
            let tail = output.split(separator: "\n").suffix(3).joined(separator: "\n")
            await MainActor.run {
                self.fixing = nil
                switch code {
                case 0: self.fixNotice = AppLocalized("Restored \(target). Commands started from now on use AOJIT.")
                case 1: self.fixNotice = AppLocalized("\(target) is already installed.")
                case 11: self.fixError = AppLocalized("Nothing was changed: the installed build could not be downloaded as a rollback (offline, or the repository has another build). Try again online.")
                case 12: self.fixError = AppLocalized("Nothing was changed: the dry run would also change other packages.\n\(tail)")
                case 13: self.fixError = AppLocalized("The install failed and was rolled back to the previous build. Nothing else was changed.\n\(tail)")
                case 14: self.fixError = AppLocalized("The install and the rollback both failed. The previous packages are kept: run “apk add /var/cache/minis-aojit/rollback/*.apk” in the terminal.\n\(tail)")
                default: self.fixError = AppLocalized("Restoring \(target) failed: \(tail)")
                }
                self.refresh()
            }
        }
    }
}

/// Section shown in Rootfs Management (the Shell Container screen).
struct AOJITSettingsSection: View {
    @StateObject private var model = AOJITSettingsModel()
    /// The core module whose restore is waiting for the user to confirm it.
    @State private var pendingRestore: AOJITImage?

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { model.enabled }, set: { model.setEnabled($0) })) {
                Label("AOJIT Optimization", systemImage: "bolt.horizontal.circle")
            }
            if model.enabled {
                ForEach(AOJITImage.catalog) { image in
                    row(image)
                }
                if let error = model.fixError {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
                if let notice = model.fixNotice {
                    Text(notice).font(.caption).foregroundStyle(.green)
                }
            }
        } header: {
            Text("AOJIT")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Runs JIT code recorded and compiled ahead of time for the libraries below, instead of emulating them instruction by instruction. Shell pipelines typically run 2–4× faster. Applies to commands started after switching.")
                // [T-aojit-family]
                Text("Each library has one image, recorded from the build listed: that build runs at full speed. Other versions of the same library still run the code that did not change from the image and emulate the rest, so they get part of the gain.")
                if !model.enabled {
                    Text("Covers: \(AOJITImage.catalog.map(\.name).joined(separator: ", "))")
                }
            }
        }
        .onAppear { if model.enabled { model.refresh() } }
        // Package updates run directly from the row. They use the current
        // repository package and show progress/error in this section.
        // [T-aojit-restore] Plan B for a core package: a warning, not a plain
        // confirmation. The destructive button is the only way to start it.
        .alert(
            pendingRestore.map { AppLocalized("Restore \($0.build.package)?") } ?? "",
            isPresented: Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }),
            presenting: pendingRestore
        ) { image in
            Button("Restore", role: .destructive) { model.restore(image) }
            Button("Cancel", role: .cancel) {}
        } message: { image in
            Text(image.coreRole ?? "") + Text(verbatim: "\n\n")
                + Text("This is a core system package: if it breaks, no program in the Shell Container can start. Minis first downloads the installed build for a rollback and does a dry run, stops without changing anything if other packages would be affected, and rolls back if the install fails. Back up files you cannot lose before continuing. The next apk upgrade may replace the restored build again.")
        }
    }

    @ViewBuilder
    private func row(_ image: AOJITImage) -> some View {
        let state = model.states[image.id] ?? .checking
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: image.name).font(.subheadline.weight(.semibold))
                Spacer()
                stateBadge(image)
            }
            Text(image.binaries).font(.caption.monospaced()).foregroundStyle(.secondary)
            Text(image.affects).font(.caption).foregroundStyle(.secondary)
            Text("Image recorded from \(image.build.package)").font(.caption2).foregroundStyle(.tertiary)
            // [T-aojit-family] What the installed file gets from the image.
            switch state {
            case .matched:
                Text("Full speed: this is the recorded build.").font(.caption2).foregroundStyle(.secondary)
            case .family(let file):
                Text("当前版本 \(file) 可复用 AOJIT 镜像中未改变的代码，其余部分由模拟器执行，因此显示“部分提速”。这是可运行的兼容状态，不是待更新；仓库当前版本也不保证与镜像记录版本完全一致。")
                    .font(.caption2).foregroundStyle(.secondary)
            case .mismatch:
                Text("当前文件不在此镜像的兼容范围内，这个库暂不使用 AOJIT，但命令仍可正常运行。下面的安装操作只尝试安装仓库当前包，不保证会匹配镜像版本。")
                    .font(.caption2).foregroundStyle(.secondary)
            case .notInstalled:
                Text("Shell Container 中未找到此模块。安装操作会尝试安装仓库当前包；若仓库没有可用版本，会显示 apk 的实际错误。")
                    .font(.caption2).foregroundStyle(.secondary)
            default:
                EmptyView()
            }
            if let c = model.runtime.coverage(for: image), c.blocks > 0 {
                Text("AOT coverage: \(Self.percent(c.hits, of: c.blocks)) of \(c.blocks) blocks").font(.caption2).foregroundStyle(.tertiary)
                if c.moved > 0 {
                    Text("\(c.moved) of them reused from another version by content").font(.caption2).foregroundStyle(.tertiary)
                }
            }
            // Plan B only when the installed file is not in the family at all.
            if !image.restorePackages.isEmpty, Self.canRestoreBundled(state) {
                Text("You can put back the build bundled with Minis for full image matching.")
                    .font(.caption2).foregroundStyle(.secondary)
                Button(role: .destructive) {
                    pendingRestore = image
                } label: {
                    if model.fixing == image.id {
                        HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Restoring…") }
                    } else {
                        Text("Restore bundled \(image.build.package)")
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(model.fixing != nil)
            }
            if image.apkSpec != nil, needsFix(image) {
                Button {
                    model.fix(image)
                } label: {
                    if model.fixing == image.id {
                        HStack(spacing: 6) { ProgressView().controlSize(.small); Text("正在更新…") }
                    } else if case .notInstalled = state {
                        Text("安装当前仓库版本：\(image.installPackageName ?? image.build.package)")
                    } else {
                        Text("尝试安装当前仓库版本：\(image.installPackageName ?? image.build.package)")
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(model.fixing != nil)
            }
        }
        .padding(.vertical, 2)
    }

    /// "87%", never "100%" unless every block hit, never "0%" if any did.
    static func percent(_ part: Int, of whole: Int) -> String {
        guard whole > 0 else { return "0%" }
        var p = Int((Double(part) / Double(whole) * 100).rounded())
        if part < whole { p = min(p, 99) }
        if part > 0 { p = max(p, 1) }
        return "\(p)%"
    }

    private static func canRestoreBundled(_ state: AOJITModuleState) -> Bool {
        switch state {
        case .mismatch, .family: return true
        default: return false
        }
    }

    private func needsFix(_ image: AOJITImage) -> Bool {
        switch model.states[image.id] {
        case .notInstalled, .mismatch: return true
        default: return false
        }
    }

    @ViewBuilder
    private func stateBadge(_ image: AOJITImage) -> some View {
        if model.runtime.rejected.contains(image.recordedPath) {
            badge("Rejected", color: .red)
        } else {
            switch model.states[image.id] ?? .checking {
            case .checking: ProgressView().controlSize(.mini)
            case .matched: badge("Ready", color: .green)
            case .family: badge("Partial", color: .blue)
            case .notInstalled: badge("Not installed", color: .secondary)
            case .mismatch: badge("No image", color: .orange)
            }
        }
    }

    private func badge(_ text: LocalizedStringKey, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.12)))
    }
}
