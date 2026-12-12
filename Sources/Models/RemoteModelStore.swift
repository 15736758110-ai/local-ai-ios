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
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 12
        return URLSession(configuration: configuration)
    }()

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

    func sendChat(prompt: String, completion: @escaping (Result<String, Error>) -> Void) {
        guard let url = endpointURL else {
            completion(.failure(RemoteModelError.invalidConfiguration))
            return
        }
        let model = modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        let message = RemoteChatMessage(role: "user", content: prompt)
        let requestBody = RemoteChatRequest(model: model, messages: [message], stream: false, temperature: 0.2)

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        do {
            request.httpBody = try JSONEncoder().encode(requestBody)
        } catch {
            completion(.failure(error))
            return
        }

        session.dataTask(with: request) { data, response, error in
            if let error = error {
                completion(.failure(error))
                return
            }
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                completion(.failure(RemoteModelError.httpStatus(http.statusCode)))
                return
            }
            guard let data = data else {
                completion(.failure(RemoteModelError.emptyResponse))
                return
            }
            do {
                let decoded = try JSONDecoder().decode(RemoteChatResponse.self, from: data)
                guard let content = decoded.choices?.first?.message?.content,
                      !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    completion(.failure(RemoteModelError.emptyResponse))
                    return
                }
                completion(.success(content))
            } catch {
                completion(.failure(error))
            }
        }.resume()
    }
}

private enum RemoteModelError: Error, LocalizedError {
    case invalidConfiguration
    case emptyResponse
    case httpStatus(Int)

    var errorDescription: String? {
        switch self {
        case .invalidConfiguration:
            return "局域网模型配置不完整"
        case .emptyResponse:
            return "模型返回为空"
        case .httpStatus(let statusCode):
            return "网络请求失败，HTTP 状态码：\(statusCode)"
        }
    }
}

private struct RemoteChatRequest: Codable {
    let model: String
    let messages: [RemoteChatMessage]
    let stream: Bool
    let temperature: Double
}

private struct RemoteChatMessage: Codable {
    let role: String
    let content: String
}

private struct RemoteChatResponse: Codable {
    let choices: [RemoteChoice]?
}

private struct RemoteChoice: Codable {
    let message: RemoteMessage?
}

private struct RemoteMessage: Codable {
    let content: String?
}
