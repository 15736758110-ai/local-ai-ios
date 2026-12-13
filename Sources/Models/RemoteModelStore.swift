import Foundation
import Combine

// PS4 破解主机运行的局域网本地大模型：兼容 OpenAI Chat Completions 接口。
// 该模型与本机 Core ML 模型并列，只在用户开启并填好服务地址、模型名称后参与对话。
final class RemoteModelStore: ObservableObject {
    @Published var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: "remoteModelEnabled") }
    }
    @Published var baseURL: String {
        didSet { UserDefaults.standard.set(baseURL, forKey: "remoteModelBaseURL") }
    }
    @Published var apiKey: String {
        didSet { UserDefaults.standard.set(apiKey, forKey: "remoteModelAPIKey") }
    }
    @Published var modelName: String {
        didSet { UserDefaults.standard.set(modelName, forKey: "remoteModelName") }
    }
    @Published var isTesting: Bool = false
    @Published var lastStatus: String = ""
    @Published var lastError: String?

    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        // PS4 模型冷启动和首词生成可能慢于云端接口：单次请求等待放宽到 30 秒；长回复整体资源上限放宽到 30 分钟。
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 1800
        return URLSession(configuration: configuration)
    }()

    private var currentTask: Task<Void, Never>?

    init() {
        enabled = UserDefaults.standard.object(forKey: "remoteModelEnabled") as? Bool ?? false
        baseURL = UserDefaults.standard.string(forKey: "remoteModelBaseURL") ?? "http://192.168.11.4:8080"
        apiKey = UserDefaults.standard.string(forKey: "remoteModelAPIKey") ?? ""
        modelName = UserDefaults.standard.string(forKey: "remoteModelName") ?? "local-model"
    }

    var isConfigured: Bool {
        return !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !modelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var endpointURL: URL? {
        var trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }
        if !trimmed.contains("://") {
            trimmed = "http://" + trimmed
        }
        guard var components = URLComponents(string: trimmed),
              let host = components.host, !host.isEmpty else {
            return nil
        }
        var path = components.path
        if path.isEmpty || path == "/" {
            path = "/v1/chat/completions"
        } else if path.hasSuffix("/v1") {
            path += "/chat/completions"
        } else if !path.contains("/v1/") {
            path = "/v1" + (path.hasPrefix("/") ? path : "/" + path) + "/chat/completions"
        }
        components.path = path
        return components.url
    }

    // 页面展示用的 OpenAI 兼容根路径；实际聊天接口仍走 endpointURL。
    var compatibleBaseURL: String? {
        guard let endpoint = endpointURL,
              var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.path = "/v1"
        components.query = nil
        components.fragment = nil
        return components.url?.absoluteString
    }

    func testConnection(completion: ((Bool) -> Void)? = nil) {
        guard isConfigured else {
            lastError = "请先填写服务地址和模型名称"
            lastStatus = ""
            completion?(false)
            return
        }
        isTesting = true
        lastStatus = ""
        lastError = nil
        sendChat(prompt: "ping") { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isTesting = false
                switch result {
                case .success:
                    self.lastStatus = "连接成功"
                    self.lastError = nil
                    completion?(true)
                case .failure(let error):
                    self.lastStatus = "连接失败"
                    self.lastError = error.localizedDescription
                    completion?(false)
                }
            }
        }
    }

    // 中止当前远程请求；供对话页“停止生成”调用，未发起请求时为空操作。
    func cancelRequest() {
        currentTask?.cancel()
        currentTask = nil
    }

    func sendChat(
        prompt: String,
        onFragment: @escaping (String) -> Void = { _ in },
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        let message = RemoteChatMessage(role: "user", content: prompt)
        sendChat(messages: [message], onFragment: onFragment, completion: completion)
    }

    // OpenAI 兼容消息数组入口：系统上下文与历史对话分别携带，便于远程模型保留多轮语境。
    func sendChat(
        messages: [RemoteChatMessage],
        onFragment: @escaping (String) -> Void = { _ in },
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        guard !messages.isEmpty else {
            completion(.failure(RemoteModelError.invalidConfiguration))
            return
        }
        guard let url = endpointURL else {
            completion(.failure(RemoteModelError.invalidConfiguration))
            return
        }
        let model = modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        let requestBody = RemoteChatRequest(model: model, messages: messages, stream: true, temperature: 0.2)

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        do {
            request.httpBody = try JSONEncoder().encode(requestBody)
        } catch {
            completion(.failure(error))
            return
        }

        currentTask = Task {
            defer {
                self.currentTask = nil
            }
            do {
                let (asyncBytes, response) = try await self.session.bytes(for: request)
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    completion(.failure(RemoteModelError.httpStatus(http.statusCode)))
                    return
                }

                var collected = ""
                var reasoningCollected = ""
                var rawBody = ""
                for try await line in asyncBytes.lines {
                    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.isEmpty || trimmed == "[DONE]" || trimmed.hasPrefix(":") {
                        continue
                    }

                    if trimmed.hasPrefix("data:") {
                        let payload = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
                        if payload.isEmpty || payload == "[DONE]" {
                            continue
                        }
                        guard let data = payload.data(using: .utf8),
                              let chunk = try? JSONDecoder().decode(RemoteStreamChunk.self, from: data) else {
                            continue
                        }
                        let remoteMessage = chunk.choices?.first?.delta ?? chunk.choices?.first?.message
                        if let reasoning = remoteMessage?.reasoningContent, !reasoning.isEmpty {
                            reasoningCollected += reasoning
                        }
                        guard let piece = remoteMessage?.content, !piece.isEmpty else {
                            continue
                        }
                        collected += piece
                        onFragment(piece)
                    } else {
                        rawBody += line + "\n"
                    }
                }

                if collected.isEmpty {
                    guard !rawBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                          let data = rawBody.data(using: .utf8),
                          let decoded = try? JSONDecoder().decode(RemoteChatResponse.self, from: data),
                          let message = decoded.choices?.first?.message,
                          let content = message.content,
                          !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        completion(.failure(RemoteModelError.emptyResponse))
                        return
                    }
                    if let reasoning = message.reasoningContent, !reasoning.isEmpty {
                        reasoningCollected += reasoning
                    }
                    collected = content
                    onFragment(content)
                }

                var finalCollected = collected
                if !reasoningCollected.isEmpty {
                    finalCollected = "<think>\(reasoningCollected)\n</think>\n" + finalCollected
                }
                completion(.success(finalCollected))
            } catch {
                completion(.failure(self.mapRemoteError(error)))
            }
        }
    }

    private func mapRemoteError(_ error: Error) -> Error {
        let nsError = error as NSError
        guard nsError.domain == NSURLErrorDomain else {
            return error
        }
        switch nsError.code {
        case NSURLErrorTimedOut:
            return RemoteModelError.responseTimeout
        case NSURLErrorCannotFindHost,
             NSURLErrorCannotConnectToHost,
             NSURLErrorNetworkConnectionLost,
             NSURLErrorNotConnectedToInternet:
            return RemoteModelError.connectionFailed
        default:
            return error
        }
    }
}

private enum RemoteModelError: Error, LocalizedError {
    case invalidConfiguration
    case connectionFailed
    case responseTimeout
    case emptyResponse
    case httpStatus(Int)

    var errorDescription: String? {
        switch self {
        case .invalidConfiguration:
            return "远程模型配置不完整"
        case .connectionFailed:
            return "无法连接远程模型：请确认手机与 PS4 在同一局域网，且模型服务已经启动"
        case .responseTimeout:
            return "响应超时：模型在限定时间内未返回内容"
        case .emptyResponse:
            return "远程模型返回为空"
        case .httpStatus(let statusCode):
            return "远程模型返回错误，HTTP 状态码：\(statusCode)"
        }
    }
}

private struct RemoteChatRequest: Codable {
    let model: String
    let messages: [RemoteChatMessage]
    let stream: Bool
    let temperature: Double
}

struct RemoteChatMessage: Codable {
    let role: String
    let content: String
}

private struct RemoteChatResponse: Codable {
    let choices: [RemoteChoice]?
}

private struct RemoteChoice: Codable {
    let message: RemoteMessage?
}

private struct RemoteStreamChunk: Codable {
    let choices: [RemoteStreamChoice]?
}

private struct RemoteStreamChoice: Codable {
    let delta: RemoteMessage?
    let message: RemoteMessage?
}

private struct RemoteMessage: Codable {
    let content: String?
    let reasoningContent: String?

    private enum CodingKeys: String, CodingKey {
        case content
        case reasoningContent = "reasoning_content"
    }
}
