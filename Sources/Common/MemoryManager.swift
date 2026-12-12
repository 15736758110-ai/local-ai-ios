import Foundation
import UIKit

// 内存释放策略：模型、网页文本、文件内容、缓存与临时文件用完即释放；
// 收到系统低内存警告时优先清空非活跃缓存。
final class MemoryManager {
    static let shared = MemoryManager()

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

    func clearTemporaryCache() {
        lock.lock()
        temporaryTexts.removeAll()
        lock.unlock()
    }

    var cachedTextCount: Int {
        lock.lock()
        let count = temporaryTexts.count
        lock.unlock()
        return count
    }

    @objc private func handleLowMemory(_ notification: Notification) {
        clearTemporaryCache()
    }
}
