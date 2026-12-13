import Foundation
import Darwin
import UIKit

// 内存预算配置：按设备物理内存选择低端 / 中端 / 高端档；模型、上下文、检索页数、缓存和历史轮次都有硬上限。
struct MemoryBudgetProfile: Identifiable {
    let id: String
    let displayName: String
    let maxLocalModelBytes: Int64
    let contextTokens: Int
    let webViewInstanceCount: Int
    let cacheLimitBytes: Int64
    let searchPageCount: Int
    let snippetCharacterLimit: Int
    let pageCharacterLimit: Int
    let webContextCharacterLimit: Int
    let historyMessageLimit: Int
    let maxNewTokens: Int
    let threadCount: Int
}

enum MemoryBudget {
    // 低端档：4GB 及以下设备优先保证不被 Jetsam 杀掉；只允许单模型、单 WebView、小上下文和小缓存。
    static let low = MemoryBudgetProfile(
        id: "low",
        displayName: "低端",
        maxLocalModelBytes: 1_536 * 1024 * 1024,
        contextTokens: 2048,
        webViewInstanceCount: 1,
        cacheLimitBytes: 10 * 1024 * 1024,
        searchPageCount: 3,
        snippetCharacterLimit: 200,
        pageCharacterLimit: 20_000,
        webContextCharacterLimit: 4_000,
        historyMessageLimit: 8,
        maxNewTokens: 128,
        threadCount: 2
    )

    static let medium = MemoryBudgetProfile(
        id: "medium",
        displayName: "中端",
        maxLocalModelBytes: 2_560 * 1024 * 1024,
        contextTokens: 3072,
        webViewInstanceCount: 1,
        cacheLimitBytes: 20 * 1024 * 1024,
        searchPageCount: 5,
        snippetCharacterLimit: 300,
        pageCharacterLimit: 20_000,
        webContextCharacterLimit: 8_000,
        historyMessageLimit: 12,
        maxNewTokens: 192,
        threadCount: 3
    )

    static let high = MemoryBudgetProfile(
        id: "high",
        displayName: "高端",
        maxLocalModelBytes: 4_096 * 1024 * 1024,
        contextTokens: 4096,
        webViewInstanceCount: 1,
        cacheLimitBytes: 32 * 1024 * 1024,
        searchPageCount: 8,
        snippetCharacterLimit: 400,
        pageCharacterLimit: 20_000,
        webContextCharacterLimit: 12_000,
        historyMessageLimit: 16,
        maxNewTokens: 256,
        threadCount: 4
    )

    static var current: MemoryBudgetProfile {
        let totalMemory = ProcessInfo.processInfo.physicalMemory
        if totalMemory < 4_294_967_296 {
            return low
        }
        if totalMemory < 6_442_450_944 {
            return medium
        }
        return high
    }

    // 系统可分配内存；模型加载前先判断预算，避免低内存时再加载大模型。
    static var availableMemoryBytes: Int64 {
        return Int64(os_proc_available_memory())
    }

    static func canKeepLocalModel(requiredBytes: Int64) -> Bool {
        let margin: Int64 = 512 * 1024 * 1024
        return availableMemoryBytes > requiredBytes + margin
    }

    static func trim(_ text: String, limit: Int) -> String {
        let safeLimit = max(0, limit)
        guard text.count > safeLimit else {
            return text
        }
        return String(text.prefix(safeLimit))
    }

    static func compactWhitespace(_ text: String) -> String {
        var result = text.replacingOccurrences(of: "\r\n", with: "\n")
        result = result.replacingOccurrences(of: "\r", with: "\n")
        result = result.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        let lines = result.components(separatedBy: "\n").map { line in
            return line.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var seen = Set<String>()
        var compacted: [String] = []
        for line in lines {
            guard !line.isEmpty else {
                continue
            }
            guard !seen.contains(line) else {
                continue
            }
            seen.insert(line)
            compacted.append(line)
        }
        return compacted.joined(separator: "\n")
    }
}
