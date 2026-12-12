import Foundation
import UIKit

// 内存释放策略：模型、网页文本、文件内容、缓存与临时文件用完即释放；
// 收到系统低内存警告时优先清空非活跃缓存。
final class MemoryManager {
    static let shared = MemoryManager()

    // 可被清空的临时文本缓存（网页提取文本、文件解析文本、上下文片段）。
    private var temporaryTexts: [String: String] = [:]
    private let lock = NSLock()

    private init() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleLowMemory(_:)),
            name: UIApplication.didReceiveMemoryWarningNotification,
            object: nil
        )
    }

    func cacheTemporaryText(key: String, value: String) {
        lock.lock()
        temporaryTexts[key] = value
        lock.unlock()
    }

    func temporaryText(key: String) -> String? {
        lock.lock()
        let value = temporaryTexts[key]
        lock.unlock()
        return value
    }

    // 临时文本总字符数：供低内存排查估算文本缓存占用；不计模型对象与媒体文件本体。
    var cachedTextCharacterCount: Int {
        lock.lock()
        var total = 0
        for (_, value) in temporaryTexts {
            total += value.count
        }
        lock.unlock()
        return total
    }

    func releaseTemporaryText(key: String) {
        lock.lock()
        temporaryTexts.removeValue(forKey: key)
        lock.unlock()
    }

    // 清空全部临时文本缓存；模型对象由 ModelManager 卸载时释放。
    @discardableResult
    func clearTemporaryCache() -> Int {
        lock.lock()
        let removed = temporaryTexts.count
        temporaryTexts.removeAll()
        lock.unlock()
        return removed
    }

    // 临时文本缓存条数：供低内存排查与内存状态查看使用；不缓存模型对象本身。
    var cachedTextCount: Int {
        lock.lock()
        let count = temporaryTexts.count
        lock.unlock()
        return count
    }

    // 单条临时文本平均字符数；供缓存规模排查估算。
    var averageCachedTextLength: Int {
        let count = cachedTextCount
        guard count > 0 else {
            return 0
        }
        return cachedTextCharacterCount / count
    }

    @objc private func handleLowMemory(_ notification: Notification) {
        clearTemporaryCache()
    }
}
