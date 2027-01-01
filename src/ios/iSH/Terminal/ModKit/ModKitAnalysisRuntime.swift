import Foundation

extension ModKitRuntime {
    static var analysisDelivery: MMKBinaryDelivery {
        let host=AIChatViewModel.minisSharedPersistentDir.appendingPathComponent("ModKitDelivery",isDirectory:true)
        return MMKBinaryDelivery(workspace:host,onCopy:{_ in
            Task { @MainActor in
                await ISHExecutionCoordinator.shared.registerFakefsMetadataRecursively(for:host,linuxPrefix:"/var/minis/shared/ModKitDelivery")
            }
        },displayPath:{"/var/minis/shared/ModKitDelivery/"+$0.lastPathComponent})
    }
    /// The settings page calls this from a MainActor task. Keep every blocking
    /// rootfs operation off that actor so opening the page and pressing Detect
    /// cannot freeze SwiftUI while iSH boots or installs its rootfs.
    nonisolated static func probeAnalysisTools() async throws -> String {
        let session = AIChatViewModel.activeSessionId ?? "modkit-analysis-probe"
        let worker = Task.detached(priority: .utility) {
            try await Self.performAnalysisToolsProbe(sessionId: session)
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
            Task {
                await ISHExecutionCoordinator.shared.stopCurrentCommand(sessionId: session)
            }
        }
    }

    private nonisolated static func performAnalysisToolsProbe(sessionId: String) async throws -> String {
        try Task.checkCancellation()
        if !ISHKernel.shared.isBooted {
            try RootfsManager.shared.installIfNeeded()
            let status=ISHKernel.shared.boot(withRootPath:RootfsManager.shared.rootfsPath.path)
            guard status >= 0 else {throw NSError(domain:"AnalysisTools",code:Int(status),userInfo:[NSLocalizedDescriptionKey:"沙盒启动失败（\(status)）"])}
            RootfsManager.shared.applyDefaultMountOverlay()
            MinisFsRouter.shared.installHook()
        }
        try Task.checkCancellation()
        // The first probe only answers whether the offline tools are installed.
        // Full `pdg` analysis is intentionally deferred until r2_execute; running
        // `aaa` against busybox here made the settings page appear frozen.
        let pdgVerificationCommand = "aaa;s entry0;pdg;q"
        let command="for t in r2 nm objdump readelf strings file sqlite3 python3; do command -v $t >/dev/null 2>&1 && echo \"✓ $t\" || echo \"✗ $t 缺失\"; done; r2 -v 2>/dev/null | head -1; python3 -c 'import capstone; print(\"capstone\", capstone.__version__)' 2>/dev/null; echo \"pdg 延迟验证：\($pdgVerificationCommand)\""
        let result = try await withTaskCancellationHandler {
            try await ISHExecutionCoordinator.shared.execute(
                sessionId: sessionId,
                command: command,
                timeout: 15,
                lineCallback: { _ in },
                pidCallback: { _ in }
            )
        } onCancel: {
            Task {
                await ISHExecutionCoordinator.shared.stopCurrentCommand(sessionId: sessionId)
            }
        }
        try Task.checkCancellation()
        guard result.exitCode == 0 else {
            throw NSError(domain:"AnalysisTools", code:result.exitCode,
                          userInfo:[NSLocalizedDescriptionKey:result.output])
        }
        return result.output
    }
}
