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

    func releaseTemporaryText(key: String) {
        lock.lock()
        temporaryTexts.removeValue(forKey: key)
        lock.unlock()
    }

    // 清空全部临时文本缓存；模型对象由 ModelManager 卸载时释放。
    func clearTemporaryCache() {
        lock.lock()
        temporaryTexts.removeAll()
        lock.unlock()
    }

    @objc private func handleLowMemory(_ notification: Notification) {
        clearTemporaryCache()
    }
}
