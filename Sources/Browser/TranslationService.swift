import Foundation

// 翻译服务抽象：宿主控制器只依赖该协议，不直接绑定某个在线翻译接口。
protocol TranslationService {
    func translate(_ texts: [String], targetLang: String) async throws -> [String]
}

enum TranslationError: Error {
    case invalidResponse
    case emptyResponse
    case network(Error)
}

// 默认翻译后端实现；后续替换为本地模型或其他服务时，只需另写一个协议实现。
struct GoogleTranslationService: TranslationService {
    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.waitsForConnectivity = false
        self.session = URLSession(configuration: configuration)
    }

    func translate(_ texts: [String], targetLang: String) async throws -> [String] {
        guard !texts.isEmpty else {
            return []
        }

        return try await withCheckedThrowingContinuation { continuation in
            let group = DispatchGroup()
            let resultQueue = DispatchQueue(label: "local-ai-translation-service")
            var results: [String?] = [String?](repeating: nil, count: texts.count)
            var firstError: Error?

            for index in 0..<texts.count {
                let original = texts[index]
                group.enter()

                guard let request = makeRequest(original: original, targetLang: targetLang) else {
                    resultQueue.sync {
                        if firstError == nil {
                            firstError = TranslationError.invalidResponse
                        }
                    }
                    group.leave()
                    continue
                }

                session.dataTask(with: request) { data, _, error in
                    defer {
                        group.leave()
                    }

                    resultQueue.sync {
                        if let error = error {
                            if firstError == nil {
                                firstError = TranslationError.network(error)
                            }
                            return
                        }
                        guard let data = data, let translated = Self.parseTranslationResponse(data: data) else {
                            if firstError == nil {
                                firstError = TranslationError.emptyResponse
                            }
                            return
                        }
                        results[index] = translated
                    }
                }.resume()
            }

            group.notify(queue: DispatchQueue.main) {
                if let error = firstError {
                    continuation.resume(throwing: error)
                    return
                }
                let translated = results.compactMap { item in
                    return item
                }
                continuation.resume(returning: translated)
            }
        }
    }

    private func makeRequest(original: String, targetLang: String) -> URLRequest? {
        guard var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single") else {
            return nil
        }
        components.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: targetLang),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: original)
        ]
        guard let url = components.url else {
            return nil
        }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        return request
    }

    private static func parseTranslationResponse(data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data, options: []),
              let outer = json as? [Any],
              let segments = outer.first as? [Any] else {
            return nil
        }
        let translated = segments.compactMap { segment -> String? in
            guard let item = segment as? [Any], let text = item.first as? String else {
                return nil
            }
            return text
        }.joined()
        return translated.isEmpty ? nil : translated
    }
}
