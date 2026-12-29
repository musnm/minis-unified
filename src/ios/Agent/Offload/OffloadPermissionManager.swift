import Foundation
import SwiftUI
import Darwin

// MARK: - Types

/// One approval decision for a command / action category.
///
/// [T-permission-v2] `followGlobal` and `askEveryTime` were added on top of the
/// original three levels. `followGlobal` (-1) is the "no explicit choice" state
/// used by the per-command privacy rows: storing it is the same as removing the
/// key, and it means the global approval mode decides. `askEveryTime` (3) is
/// appended, so every value a previous build wrote (0/1/2) keeps its meaning and
/// no migration is required.
enum OffloadPermissionLevel: Int, CaseIterable {
    case followGlobal = -1
    case bypass = 0
    case askOnce = 1
    case notAllowed = 2
    case askEveryTime = 3

    /// Wording used by the per-command privacy picker (unchanged from 1.x).
    var displayName: String {
        switch self {
        case .followGlobal: return AppLocalized("Follow Global")
        case .bypass: return AppLocalized("Always Allow")
        case .askOnce: return AppLocalized("Ask Once per Session")
        case .notAllowed: return AppLocalized("Never Allow")
        case .askEveryTime: return AppLocalized("Ask Every Time")
        }
    }

    /// How restrictive this level is, for picking the strictest of several
    /// commands contained in one shell line (`sh -c 'apple-photos … ; rm -rf /'`).
    var severity: Int {
        switch self {
        case .bypass: return 0
        case .askOnce: return 1
        case .askEveryTime: return 2
        case .notAllowed: return 3
        case .followGlobal: return -1
        }
    }

    static func strictest(_ levels: [OffloadPermissionLevel]) -> OffloadPermissionLevel? {
        levels.max(by: { $0.severity < $1.severity })
    }

    /// Declaration order is by raw value, but the pickers read better as
    /// follow → allow → ask once → ask every time → never.
    static var allCases: [OffloadPermissionLevel] {
        [.followGlobal, .bypass, .askOnce, .askEveryTime, .notAllowed]
    }
}

/// Global approval mode (Settings → Permissions → Approval Mode).
enum AgentPermissionMode: Int, CaseIterable, Identifiable {
    /// Risk based. Low runs, medium asks once per session, high asks every time.
    case auto = 0
    /// Everything above low asks every time.
    case manual = 1
    /// Never ask — except for `.blocked` risk, which can never be blanket-allowed.
    case allowAll = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .auto: return AppLocalized("Automatic")
        case .manual: return AppLocalized("Manual")
        case .allowAll: return AppLocalized("Allow All")
        }
    }

    var subtitle: String {
        switch self {
        case .auto: return AppLocalized("Risk-based; low-risk actions run immediately")
        case .manual: return AppLocalized("Ask every time except for low-risk actions")
        case .allowAll: return AppLocalized("Never ask")
        }
    }

    /// UserDefaults value under `agent.permission.mode` (same key as Android).
    static let storageKey = "agent.permission.mode"
}

/// What an action can do to the user's device or data.
enum ToolRisk: Int, Comparable, CaseIterable {
    case low = 0
    case medium = 1
    case high = 2
    /// Jailbreak-only capabilities (host system writes, injecting other
    /// processes). Never bypassed, not even by Allow All, and "Always Allow"
    /// is not offered for it.
    case blocked = 3

    static func < (lhs: ToolRisk, rhs: ToolRisk) -> Bool { lhs.rawValue < rhs.rawValue }

    var title: String {
        switch self {
        case .low: return AppLocalized("Low risk")
        case .medium: return AppLocalized("Medium risk")
        case .high: return AppLocalized("High risk")
        case .blocked: return AppLocalized("Blocked")
        }
    }

    /// Badge colours from the spec: grey / blue / orange / red.
    var badgeColor: Color {
        switch self {
        case .low: return .gray
        case .medium: return .blue
        case .high: return .orange
        case .blocked: return .red
        }
    }
}

/// A row in Settings → Permissions → Action Categories, and the unit a session
/// grant or a "始终允许此类" decision is remembered against.
enum PermissionCategory: String, CaseIterable, Identifiable {
    case shell = "shell"
    case fileWrite = "file_write"
    case browser = "browser"
    case subagent = "subagent"
    case memoryWrite = "memory_write"
    case applePrivacy = "apple_privacy"
    case hostFSRead = "host_fs_read"
    case hostFSWrite = "host_fs_write"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .shell: return AppLocalized("Shell Commands")
        case .fileWrite: return AppLocalized("File Writes")
        case .browser: return AppLocalized("Browser Actions")
        case .subagent: return AppLocalized("Sub Agents")
        case .memoryWrite: return AppLocalized("Memory Writes")
        case .applePrivacy: return AppLocalized("Privacy Data")
        case .hostFSRead: return AppLocalized("System File Reads (jailbreak)")
        case .hostFSWrite: return AppLocalized("System File Writes (jailbreak)")
        }
    }

    /// `agent.permission.override.<rawValue>` — identical to the Android keys so
    /// a synced setting lands on both platforms.
    var storageKey: String { "agent.permission.override.\(rawValue)" }

    /// Only offered on a jailbroken device.
    var isJailbreakOnly: Bool { self == .hostFSRead || self == .hostFSWrite }

    /// Absent override normally means "follow global". Host system writes are
    /// the exception: they default to "ask every time" so a stale build or a
    /// cleared preference can never silently widen them.
    var defaultOverride: OffloadPermissionLevel? {
        self == .hostFSWrite ? .askEveryTime : nil
    }
}

/// What the user tapped in the permission sheet.
enum PermissionResponse {
    case allowOnce
    case allowSession
    case alwaysAllow
    case deny
}

/// Why a shell command was escalated. Kept as data (not a formatted string) so
/// tests can assert the reason and the UI can localise it.
enum ShellRiskReason: String, CaseIterable {
    case recursiveDelete
    case pipeToShell
    case diskWrite
    case formatFilesystem
    case unsafePermissions
    case systemPathWrite
    case processControl
    case powerControl
    case rootExecution
    case configWrite
    case scheduledWork
    case crossSession
    case outsideSandbox
    case indirectExecution

    var title: String {
        switch self {
        case .recursiveDelete: return AppLocalized("Recursive delete")
        case .pipeToShell: return AppLocalized("Pipes a download into a shell")
        case .diskWrite: return AppLocalized("Raw disk write")
        case .formatFilesystem: return AppLocalized("Formats a filesystem")
        case .unsafePermissions: return AppLocalized("Makes files world-writable")
        case .systemPathWrite: return AppLocalized("Writes outside the sandbox")
        case .processControl: return AppLocalized("Kills processes")
        case .powerControl: return AppLocalized("Powers the device off or reboots it")
        case .rootExecution: return AppLocalized("Runs as root")
        case .configWrite: return AppLocalized("Changes app configuration")
        case .scheduledWork: return AppLocalized("Schedules work to run later")
        case .crossSession: return AppLocalized("Drives another chat session")
        case .outsideSandbox: return AppLocalized("Writes outside /var/minis")
        case .indirectExecution: return AppLocalized("Runs a command it cannot fully inspect")
        }
    }

    var risk: ToolRisk {
        switch self {
        case .systemPathWrite: return .blocked
        case .indirectExecution, .rootExecution: return .high
        default: return .high
        }
    }
}

// MARK: - Permission Request / Decision

enum PermissionResult {
    case allowed
    case denied(String)
}

struct PermissionRequest: Identifiable {
    let id: String
    let commandName: String
    let displayLabel: String
    let description: String
    /// The full shell command string, e.g. "apple-healthkit query --type steps"
    let fullCommand: String
    /// [T-permission-v2] Everything the sheet needs to explain the decision.
    let risk: ToolRisk
    let summary: String
    let details: [String]
    let category: PermissionCategory?
    /// Blocked risk and unknown tools do not offer "always allow".
    let allowsAlways: Bool
    let continuation: CheckedContinuation<PermissionResponse, Never>

    /// Parse the command arguments into displayable key-value pairs.
    /// Handles patterns like: `command subcommand --key value --flag`.
    ///
    /// Only the FIRST shell command's tokens are surfaced — anything past a
    /// pipe / chain operator (`&&`, `||`, `;`, `|`) or a redirect (`>`,
    /// `>>`, `<`) belongs to a separate process or is plumbing the user
    /// shouldn't have to skim through to grant a permission. Without this
    /// gate the previous parser dumped the redirect target, the chained
    /// `python3 -c "..."` blob, and every word inside the quoted python
    /// snippet as `arg` rows, pushing the Allow / Deny buttons below the
    /// sheet's bottom edge.
    var parsedArguments: [(key: String, value: String)] {
        let parts = Self.firstCommandTokens(fullCommand)
        guard parts.count > 1 else { return [] }

        var result: [(key: String, value: String)] = []
        // First non-command token is the subcommand
        var idx = 1
        if idx < parts.count && !parts[idx].hasPrefix("-") {
            result.append((key: "Action", value: parts[idx]))
            idx += 1
        }
        while idx < parts.count {
            let token = parts[idx]
            if token.hasPrefix("--") || token.hasPrefix("-") {
                let key = token.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
                if idx + 1 < parts.count && !parts[idx + 1].hasPrefix("-") {
                    result.append((key: key, value: parts[idx + 1]))
                    idx += 2
                } else {
                    result.append((key: key, value: "true"))
                    idx += 1
                }
            } else {
                result.append((key: "arg", value: token))
                idx += 1
            }
        }
        return result
    }

    /// Whitespace-split the command but stop at the first shell separator so
    /// only the head command's tokens are returned. This is permissive about
    /// quoting (we don't try to honour `'...'` / `"..."` boundaries) — good
    /// enough for the permission-row preview where we just want to suppress
    /// the long tail past `&&`, redirects, etc. that confused users.
    private static let shellSeparators: Set<String> = [
        "&&", "||", ";", "|", ">", ">>", "<", "<<", "&",
    ]

    private static func firstCommandTokens(_ command: String) -> [String] {
        let raw = command.split(separator: " ").map(String.init)
        var head: [String] = []
        for token in raw {
            if shellSeparators.contains(token) { break }
            head.append(token)
        }
        return head
    }
}

/// Result of evaluating one tool call against the permission policy.
struct PermissionDecision {
    let allowed: Bool
    /// Model-facing explanation when denied (empty when allowed).
    let message: String
    /// Short line for the tool card.
    let uiMessage: String
    let risk: ToolRisk
    let category: PermissionCategory?

    static func allow(risk: ToolRisk, category: PermissionCategory?) -> PermissionDecision {
        PermissionDecision(allowed: true, message: "", uiMessage: "", risk: risk, category: category)
    }
}

/// Everything the policy needs to know about WHERE a call is running. Kept
/// separate from the tool arguments so tests can drive the matrix directly.
struct PermissionRunContext {
    /// Session bucket for "ask once per session" grants. For a sub agent this is
    /// the PARENT session id, so it inherits what the user already approved.
    let sessionId: String
    /// True for a `subagent_task` child run.
    let isSubAgent: Bool
    /// False for anything the user cannot answer right now: a programmatic
    /// prompt (scheduled job, Shortcut, CLI), a background run, or a sub agent.
    let canReachUser: Bool

    static func interactive(sessionId: String?) -> PermissionRunContext {
        PermissionRunContext(sessionId: normalizedSessionId(sessionId),
                             isSubAgent: false,
                             canReachUser: true)
    }

    static func normalizedSessionId(_ sessionId: String?) -> String {
        let trimmed = sessionId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? OFFLOAD_GLOBAL_SESSION_ID : trimmed
    }
}

// MARK: - Command Definitions

enum OffloadCommandCategory: String, CaseIterable {
    case privacy = "Privacy"
    case media = "Media"
    case system = "System"
}

struct OffloadCommandInfo {
    let name: String
    let displayLabel: String
    let description: String
    let category: OffloadCommandCategory
    /// Only privacy-sensitive commands appear in Settings
    let showInSettings: Bool
}

// MARK: - Risk classification

/// One classified tool call: what it can touch, how risky that is, and the
/// concrete evidence shown in the prompt.
enum ToolCallClassificationPlaceholder { } // temporary marker
