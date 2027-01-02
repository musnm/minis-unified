import Foundation
extension ModKitRuntime {
    static func quoteShell(_ value:String)->String { "'"+value.replacingOccurrences(of:"'",with:"'\\''")+"'" }
    static func limitTerminalLines(_ output:String)->String {
        let lines=output.split(separator:"\n",omittingEmptySubsequences:false)
        let limit=max(1,terminal.maxOutputLines)
        guard lines.count>limit else{return output}
        return "…（输出已截断）…\n"+lines.suffix(limit).joined(separator:"\n")
    }
    static func nativeWorkingDirectory()->String {
        let path=terminal.workingDirectory
        // /root is an iSH convention. A native rootless iOS shell uses
        // /var/root instead, and restored settings can point at a directory
        // that no longer exists. Resolve both cases before spawning.
        if path=="/root" || !FileManager.default.fileExists(atPath:path) {
            return DeviceShellExecutor.workingDirectory
        }
        return path
    }

    static func shellWorkingDirectory()->String {
        switch terminal.privilege {
        case .appNative, .ishRoot:
            return terminal.workingDirectory
        case .device, .deviceRoot:
            return DeviceShellExecutor.workingDirectory
        }
    }
}
extension AIChatViewModel {
    @MainActor func modKitNativeCommand(_ command:String,timeout:TimeInterval?,directory:String? = nil,root:Bool? = nil) async -> (output:String,code:Int) {
        let settings = ModKitRuntime.terminal
        let workingDirectory = directory ?? (settings.privilege == .device || settings.privilege == .deviceRoot
            ? DeviceShellExecutor.workingDirectory
            : ModKitRuntime.nativeWorkingDirectory())
        let runAsRoot = root ?? (settings.privilege == .deviceRoot)
        return await withCheckedContinuation { continuation in
            ModKitNativeShell.execute(command,directory:workingDirectory,
                root:runAsRoot,timeout:timeout ?? 900) { result in
                let output=[result["stdout"] as? String ?? "",result["stderr"] as? String ?? "",result["error"] as? String ?? ""].filter{!$0.isEmpty}.joined(separator:"\n")
                continuation.resume(returning:(output,(result["exitCode"] as? NSNumber)?.intValue ?? -1))
            }
        }
    }
    @MainActor func modKitExecuteShell(_ command:String,timeout:TimeInterval,lineCallback:@escaping(String)->Void,partialCallback:@escaping(String)->Void = {_ in}) async throws -> CommandResult {
        let settings=ModKitRuntime.terminal
        guard settings.allowAIShell else {throw NSError(domain:"ModKitTerminal",code:1,userInfo:[NSLocalizedDescriptionKey:"AI 终端调用已关闭"])}
        guard settings.workingDirectory.hasPrefix("/"),!settings.workingDirectory.contains("\0") else {throw NSError(domain:"ModKitTerminal",code:2,userInfo:[NSLocalizedDescriptionKey:"工作目录不是有效绝对路径"])}
        switch settings.privilege {
        case .appNative:
            let result=await modKitNativeCommand(command,timeout:timeout,directory:ModKitRuntime.nativeWorkingDirectory(),root:false)
            let output=ModKitRuntime.limitTerminalLines(result.output)
            lineCallback(output)
            return CommandResult(output:output,exitCode:result.code)
        case .device, .deviceRoot:
            let result=await modKitNativeCommand(command,timeout:timeout,directory:DeviceShellExecutor.workingDirectory,root:settings.privilege == .deviceRoot)
            let rootUnavailable=settings.privilege == .deviceRoot && (result.code == -1 || (result.code == 252 && result.output.contains("MODKIT_ROOT_IDENTITY_UNAVAILABLE")))
            if !rootUnavailable {
                let output=ModKitRuntime.limitTerminalLines(result.output)
                lineCallback(output)
                return CommandResult(output:output,exitCode:result.code)
            }
            let message="设备 Root 不可用；设备环境 Root 不会自动改用 iSH Root。请切换到 iSH Root 后再执行。"
            lineCallback(message)
            return CommandResult(output:message,exitCode:result.code)
        case .ishRoot:
            break
        }
        // iSH Root uses the guest shell only. Host grants are not applied to
        // the command route unless the user explicitly mounts them in iSH.
        let workingDirectory=ModKitRuntime.shellWorkingDirectory()
        let script="cd "+ModKitRuntime.quoteShell(workingDirectory)+" 2>/dev/null || cd /root 2>/dev/null || cd / 2>/dev/null || true\n"+command
        let result=try await executeCommand(script,timeout:timeout,lineCallback:lineCallback,partialCallback:partialCallback)
        return CommandResult(output:ModKitRuntime.limitTerminalLines(result.output),exitCode:result.exitCode)
    }
}
