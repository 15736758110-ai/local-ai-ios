import Foundation

// 检索文本预算缓存：URL / 查询词到摘要文本；磁盘 JSON 带 TTL，内存只保留少量 LRU 条目。
// 不缓存完整 HTML、outerHTML 或网页正文，只保存进入模型上下文的截断摘要。
final class TextBudgetCache {
    static let shared = TextBudgetCache()

    private struct CacheEntry: Codable {
        let text: String
        let savedAt: Date
        let expiresAt: Date
    }

    private let lock = NSLock()
    private var entries: [String: CacheEntry] = [:]
    private var accessOrder: [String] = []
    private let fileURL: URL
    private let ttl: TimeInterval = 30 * 60

    private init() {
        let cacheDirectory = AppDirectories.folder("Cache")
        fileURL = cacheDirectory.appendingPathComponent("search_cache.json")
        load()
    }

    func cachedText(key: String) -> String? {
        lock.lock()
        defer {
            lock.unlock()
        }
        guard let entry = entries[key], entry.expiresAt > Date() else {
            return nil
        }
        moveToFront(key: key)
        return entry.text
    }

    func store(key: String, text: String) {
        let limited = MemoryBudget.trim(text, limit: MemoryBudget.current.webContextCharacterLimit)
        guard !limited.isEmpty else {
            return
        }
        lock.lock()
        let now = Date()
        entries[key] = CacheEntry(text: limited, savedAt: now, expiresAt: now.addingTimeInterval(ttl))
        moveToFront(key: key)
        pruneExpired()
        persistLocked()
        lock.unlock()
    }

    // 低内存时只清内存映射；磁盘缓存由下次读取的 TTL 和容量上限自然淘汰。
    func clearMemory() {
        lock.lock()
        entries.removeAll()
        accessOrder.removeAll()
        lock.unlock()
    }

    func trimMemoryCache(to count: Int) {
        let safeCount = max(0, count)
        lock.lock()
        while accessOrder.count > safeCount {
            let oldest = accessOrder.removeLast()
            entries.removeValue(forKey: oldest)
        }
        lock.unlock()
    }

    var memoryEntryCount: Int {
        lock.lock()
        defer {
            lock.unlock()
        }
        return entries.count
    }

    var cachedCharacterCount: Int {
        lock.lock()
        defer {
            lock.unlock()
        }
        var total = 0
        for entry in entries.values {
            total += entry.text.count
        }
        return total
    }

    private func moveToFront(key: String) {
        accessOrder.removeAll { item in
            return item == key
        }
        accessOrder.insert(key, at: 0)
    }

    private func pruneExpired() {
        let now = Date()
        for (key, entry) in entries where entry.expiresAt <= now {
            entries.removeValue(forKey: key)
            accessOrder.removeAll { item in
                return item == key
            }
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else {
            return
        }
        guard let decoded = try? JSONDecoder().decode([String: CacheEntry].self, from: data) else {
            return
        }
        let now = Date()
        entries = decoded.filter { _, entry in
            return entry.expiresAt > now
        }
        accessOrder = Array(entries.keys)
    }

    private func persistLocked() {
        let profile = MemoryBudget.current
        guard let data = try? JSONEncoder().encode(entries) else {
            return
        }
        if data.count <= profile.cacheLimitBytes {
            try? data.write(to: fileURL)
            return
        }
        while !entries.isEmpty, let encoded = try? JSONEncoder().encode(entries), encoded.count > profile.cacheLimitBytes {
            guard let oldest = accessOrder.last else {
                break
            }
            accessOrder.removeLast()
            entries.removeValue(forKey: oldest)
        }
        guard let finalData = try? JSONEncoder().encode(entries) else {
            return
        }
        try? finalData.write(to: fileURL)
    }
}
