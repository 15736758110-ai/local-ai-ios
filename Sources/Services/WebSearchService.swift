import Foundation

// 联网检索策略：普通知识、写作、翻译、代码问题不检索；只有实时信息或明确搜索请求才进入网页检索。
enum WebSearchPolicy {
    static func needsSearch(prompt: String) -> Bool {
        let text = prompt.lowercased()
        let keywords = [
            "搜索", "搜一下", "查一下", "查询", "最新", "今天", "今日", "现在", "当前",
            "新闻", "价格", "报价", "天气", "政策", "官网", "版本", "汇率", "股票",
            "比分", "排行", "下载地址", "电话", "地址"
        ]
        for keyword in keywords {
            if text.contains(keyword) {
                return true
            }
        }
        return false
    }
}

// 网页检索服务：先获取搜索结果摘要，再把标题、链接、摘要交给模型作为 RAG 参考上下文。
// 检索失败、页面结构变化或返回空结果时返回空数组，模型继续按本地上下文回答，不让检索阻塞对话。
final class WebSearchService {
    static let shared = WebSearchService()

    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 20
        return URLSession(configuration: configuration)
    }()

    private static let titleRegex: NSRegularExpression? = {
        let pattern = "<h2[^>]*>\\s*<a[^>]*href=\"([^\"]+)\"[^>]*>(.*?)</a>"
        return try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators])
    }()

    private static let snippetRegex: NSRegularExpression? = {
        let pattern = "<p[^>]*>(.*?)</p>"
        return try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators])
    }()

    func search(query: String, completion: @escaping ([WebSource]) -> Void) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            completion([])
            return
        }
        let cacheKey = "search:" + trimmed
        if let cachedText = TextBudgetCache.shared.cachedText(key: cacheKey),
           let cachedData = cachedText.data(using: .utf8),
           let cachedSources = try? JSONDecoder().decode([WebSource].self, from: cachedData) {
            completion(trimmedSources(cachedSources))
            return
        }
        guard var components = URLComponents(string: "https://cn.bing.com/search") else {
            completion([])
            return
        }
        components.queryItems = [
            URLQueryItem(name: "q", value: trimmed),
            URLQueryItem(name: "setlang", value: "zh-CN"),
            URLQueryItem(name: "count", value: "5")
        ]
        guard let url = components.url else {
            completion([])
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")

        let task = session.dataTask(with: request) { data, response, error in
            var sources: [WebSource] = []
            if error == nil,
               let data = data,
               let html = String(data: data, encoding: .utf8),
               let http = response as? HTTPURLResponse,
               (200...299).contains(http.statusCode) {
                sources = Self.parse(html: html)
            }
            let budgetedSources = self.trimmedSources(sources)
            if let encodedData = try? JSONEncoder().encode(budgetedSources),
               let encodedText = String(data: encodedData, encoding: .utf8) {
                TextBudgetCache.shared.store(key: cacheKey, text: encodedText)
            }
            DispatchQueue.main.async {
                completion(budgetedSources)
            }
        }
        task.resume()
    }

    private func trimmedSources(_ sources: [WebSource]) -> [WebSource] {
        let profile = MemoryBudget.current
        var seenURLs = Set<String>()
        var budgeted: [WebSource] = []
        for source in sources {
            guard budgeted.count < profile.searchPageCount else {
                break
            }
            guard !seenURLs.contains(source.urlString) else {
                continue
            }
            seenURLs.insert(source.urlString)
            var copy = source
            copy.title = MemoryBudget.trim(source.title, limit: profile.snippetCharacterLimit)
            copy.snippet = MemoryBudget.trim(source.snippet, limit: profile.snippetCharacterLimit)
            budgeted.append(copy)
        }
        return budgeted
    }

    static func parse(html: String) -> [WebSource] {
        guard let titleRegex = titleRegex, let snippetRegex = snippetRegex else {
            return []
        }
        let titleMatches = titleRegex.matches(in: html, range: NSRange(html.startIndex..., in: html))
        let snippetMatches = snippetRegex.matches(in: html, range: NSRange(html.startIndex..., in: html))
        var sources: [WebSource] = []

        for index in 0..<min(titleMatches.count, 5) {
            let titleMatch = titleMatches[index]
            guard let hrefRange = Range(titleMatch.range(at: 1), in: html),
                  let titleRange = Range(titleMatch.range(at: 2), in: html) else {
                continue
            }
            let href = normalizedURL(cleanHTML(String(html[hrefRange])))
            let title = cleanHTML(String(html[titleRange]))
            let snippet: String
            if index < snippetMatches.count, let snippetRange = Range(snippetMatches[index].range(at: 1), in: html) {
                snippet = String(cleanHTML(String(html[snippetRange])).prefix(300))
            } else {
                snippet = ""
            }
            guard !title.isEmpty, isValidHTTPURL(href) else {
                continue
            }
            sources.append(WebSource(title: title, urlString: href, snippet: snippet))
        }
        return sources
    }

    private static func normalizedURL(_ raw: String) -> String {
        if raw.hasPrefix("//") {
            return "https:" + raw
        }
        if raw.hasPrefix("http://") || raw.hasPrefix("https://") {
            return raw
        }
        return ""
    }

    private static func isValidHTTPURL(_ raw: String) -> Bool {
        guard let url = URL(string: raw),
              let scheme = url.scheme, scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else {
            return false
        }
        return true
    }

    private static func cleanHTML(_ text: String) -> String {
        var result = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let replacements: [(String, String)] = [
            ("&amp;", "&"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&quot;", "\""),
            ("&#39;", "'"),
            ("&nbsp;", " ")
        ]
        for replacement in replacements {
            result = result.replacingOccurrences(of: replacement.0, with: replacement.1)
        }
        result = result.removingPercentEncoding ?? result
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
