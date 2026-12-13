import Foundation
import WebKit

struct TranslationFrameContext {
    let isMainFrame: Bool
    let frameURL: String
    let frameName: String
}

// 宿主侧翻译控制器：管理开关、请求号、逐帧缓存、批量并发、重试和 JS 回填/还原。
final class TranslationController: NSObject, WKScriptMessageHandler {
    private weak var webView: WKWebView?
    private let service: TranslationService

    private var requestID = 0
    private var enabled = false
    private var targetLang = "zh-CN"
    private var cache: [String: String] = [:]
    private var pendingAfterCurrent = false
    private var activeTasks: [UUID: Task<Void, Never>] = [:]

    private var isTranslating = false {
        didSet {
            onTranslatingChange?(isTranslating)
        }
    }
    private var isTranslated = false {
        didSet {
            onTranslatedChange?(isTranslated)
        }
    }

    var onTranslatingChange: ((Bool) -> Void)?
    var onTranslatedChange: ((Bool) -> Void)?

    private let batchSize = 12
    private let maxConcurrentBatches = 3

    init(service: TranslationService) {
        self.service = service
    }

    func attach(webView: WKWebView) {
        self.webView = webView
        webView.configuration.userContentController.add(
            self,
            name: TranslationUserScript.messageName
        )
    }

    func detach() {
        webView?.configuration.userContentController.removeScriptMessageHandler(
            forName: TranslationUserScript.messageName
        )
        webView = nil
    }

    // 普通导航完成：保留 Swift 开关，作废旧页面缓存和旧请求。
    func handlePageFinished(enabled: Bool, targetLang: String) {
        resetForNavigation()
        self.enabled = enabled
        self.targetLang = targetLang
        requestID += 1
        let currentRequestID = requestID
        configureJS(requestID: currentRequestID)
        if enabled {
            scanCurrentPage()
        }
    }

    func setEnabled(_ enabled: Bool, targetLang: String) {
        self.enabled = enabled
        self.targetLang = targetLang
        requestID += 1
        let currentRequestID = requestID
        cache.removeAll()
        configureJS(requestID: currentRequestID)

        if enabled {
            scanCurrentPage()
        } else {
            evaluateRestore()
            setTranslationState(translating: false, translated: false)
        }
    }

    func scanCurrentPage() {
        guard enabled else {
            return
        }
        evaluateJavaScript("window.LocalAITranslation && window.LocalAITranslation.scan()")
    }

    func resetForNavigation() {
        requestID += 1
        cache.removeAll()
        pendingAfterCurrent = false
        for task in activeTasks.values {
            task.cancel()
        }
        activeTasks.removeAll()
        setTranslationState(translating: false, translated: false)
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard message.name == TranslationUserScript.messageName else {
            return
        }
        guard let body = message.body as? [String: Any] else {
            return
        }
        guard let type = body["type"] as? String, type == "scan" else {
            return
        }
        guard enabled else {
            return
        }

        let frameURL = message.frameInfo.request.url?.absoluteString ?? ""
        let frameIsMainFrame = message.frameInfo.isMainFrame
        let frameName = (body["frame"] as? [String: Any])?["name"] as? String ?? ""
        let context = TranslationFrameContext(
            isMainFrame: frameIsMainFrame,
            frameURL: frameURL,
            frameName: frameName
        )

        let shouldTranslate = body["shouldTranslate"] as? Bool ?? true
        guard shouldTranslate else {
            setTranslationState(translating: false, translated: false)
            return
        }
        guard let items = body["items"] as? [[String: Any]] else {
            setTranslationState(translating: false, translated: false)
            return
        }

        if isTranslating {
            pendingAfterCurrent = true
            return
        }
        processItems(items, context: context)
    }

    private func processItems(_ items: [[String: Any]], context: TranslationFrameContext) {
        var uncachedOriginalByHash: [String: String] = [:]
        var cachedTranslations: [String: String] = [:]
        var hasCandidate = false

        for item in items {
            guard let hash = item["hash"] as? String, !hash.isEmpty else {
                continue
            }
            guard let original = item["original"] as? String, !original.isEmpty else {
                continue
            }
            hasCandidate = true

            let cacheKey = cacheKey(frameURL: context.frameURL, hash: hash)
            if let cached = cache[cacheKey] {
                cachedTranslations[hash] = cached
            } else {
                uncachedOriginalByHash[hash] = original
            }
        }

        guard hasCandidate else {
            setTranslationState(translating: false, translated: false)
            return
        }

        if uncachedOriginalByHash.isEmpty {
            applyTranslations(cachedTranslations, requestID: requestID)
            setTranslationState(translating: false, translated: !cachedTranslations.isEmpty)
            return
        }

        let taskID = UUID()
        let currentRequestID = requestID
        setTranslationState(translating: true, translated: false)

        let task = Task { [weak self] in
            guard let self = self else {
                return
            }
            let translations = await self.translateUncached(
                uncachedOriginalByHash,
                context: context,
                requestID: currentRequestID
            )
            guard self.requestID == currentRequestID else {
                return
            }
            var merged = cachedTranslations
            merged.merge(translations) { _, new in new }
            self.applyTranslations(merged, requestID: currentRequestID)
            self.setTranslationState(translating: false, translated: !merged.isEmpty)

            if self.pendingAfterCurrent {
                self.pendingAfterCurrent = false
                self.scanCurrentPage()
            }
            self.activeTasks.removeValue(forKey: taskID)
        }
        activeTasks[taskID] = task
    }

    private func translateUncached(
        _ originalByHash: [String: String],
        context: TranslationFrameContext,
        requestID: Int
    ) async -> [String: String] {
        let entries = Array(originalByHash)
        let chunks = strideEntries(entries, size: batchSize)
        let semaphore = DispatchSemaphore(value: maxConcurrentBatches)
        let resultQueue = DispatchQueue(label: "local-ai-translation-cache")
        var results: [String: String] = [:]

        await withTaskGroup(of: Void.self) { group in
            for chunk in chunks {
                group.addTask { [weak self] in
                    guard let self = self else {
                        return
                    }
                    semaphore.wait()
                    defer {
                        semaphore.signal()
                    }
                    guard self.requestID == requestID else {
                        return
                    }

                    let originals = chunk.map { entry in
                        return entry.value
                    }
                    do {
                        let translated = try await self.translateChunkWithRetry(originals)
                        for index in 0..<chunk.count {
                            guard index < translated.count else {
                                continue
                            }
                            let hash = chunk[index].key
                            let cacheKey = self.cacheKey(frameURL: context.frameURL, hash: hash)
                            let text = translated[index]
                            resultQueue.sync {
                                self.cache[cacheKey] = text
                                results[hash] = text
                            }
                        }
                    } catch {
                        // 单批失败时保留原文，不阻塞其他批次。
                    }
                }
            }
        }

        return results
    }

    private func translateChunkWithRetry(_ texts: [String]) async throws -> [String] {
        do {
            return try await service.translate(texts, targetLang: targetLang)
        } catch {
            return try await service.translate(texts, targetLang: targetLang)
        }
    }

    private func applyTranslations(_ translations: [String: String], requestID: Int) {
        guard !translations.isEmpty else {
            return
        }
        let translationItems = translations.map { item in
            return ["hash": item.key, "text": item.value]
        }
        let payload: [String: Any] = [
            "type": "apply",
            "requestID": requestID,
            "translations": translationItems
        ]
        evaluatePayload(payload) { _ in }
    }

    private func configureJS(requestID: Int) {
        let payload: [String: Any] = [
            "type": "configure",
            "enabled": enabled,
            "targetLang": targetLang,
            "requestID": requestID
        ]
        evaluatePayload(payload) { _ in }
    }

    private func evaluateRestore() {
        evaluateJavaScript("window.LocalAITranslation && window.LocalAITranslation.restore()")
    }

    private func cacheKey(frameURL: String, hash: String) -> String {
        return frameURL + "#" + hash
    }

    private func strideEntries(_ entries: [Dictionary<String, String>.Element], size: Int) -> [[Dictionary<String, String>.Element]] {
        var chunks: [[Dictionary<String, String>.Element]] = []
        var start = 0
        while start < entries.count {
            let end = min(start + size, entries.count)
            chunks.append(Array(entries[start..<end]))
            start = end
        }
        return chunks
    }

    private func setTranslationState(translating: Bool, translated: Bool) {
        isTranslating = translating
        isTranslated = translated
    }

    private func evaluatePayload(_ payload: [String: Any], completion: @escaping (Any?) -> Void) {
        guard let webView = webView else {
            completion(nil)
            return
        }
        guard JSONSerialization.isValidJSONObject(payload) else {
            completion(nil)
            return
        }
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: []),
              let json = String(data: data, encoding: .utf8) else {
            completion(nil)
            return
        }
        let method = (payload["type"] as? String) == "apply" ? "apply" : "configure"
        let script = "window.LocalAITranslation && window.LocalAITranslation.\(method)(\(json))"
        webView.evaluateJavaScript(script) { result, _ in
            completion(result)
        }
    }

    private func evaluateJavaScript(_ script: String) {
        webView?.evaluateJavaScript(script, completionHandler: nil)
    }
}
