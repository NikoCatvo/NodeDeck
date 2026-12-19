import Foundation

enum NodeDeckError: LocalizedError {
    case notConfigured
    case badURL
    case api(String)
    case transport(String)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "尚未配置接口地址或令牌"
        case .badURL:
            return "接口地址格式不正确"
        case .api(let message):
            return message
        case .transport(let message):
            return message
        case .decoding(let message):
            return "数据解析失败：\(message)"
        }
    }
}

enum APIClient {
    private static func makeSession(request: TimeInterval, resource: TimeInterval) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = request
        config.timeoutIntervalForResource = resource
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.httpAdditionalHeaders = ["Accept": "application/json"]
        return URLSession(configuration: config)
    }

    /// 轮询 / 查询：25 秒足够，超时尽快回落显示缓存数据。
    private static let sharedSession = makeSession(request: 25, resource: 40)
    /// 启停操作：服务端可能要等维护页生效 + 清 CDN + 停容器（如博客 stop 约 35 秒），
    /// 给足 110 秒，避免服务端已成功而 App 端先超时报失败。
    private static let actionSession = makeSession(request: 110, resource: 120)

    private static func friendlyTransport(_ error: Error) -> NodeDeckError {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .timedOut: return .transport("连接超时，节点可能响应缓慢或网络不通")
            case .cannotFindHost: return .transport("域名无法解析，请检查接口地址")
            case .cannotConnectToHost: return .transport("无法连接到服务器端口")
            case .notConnectedToInternet: return .transport("当前设备网络不可用")
            case .networkConnectionLost: return .transport("网络连接中断")
            case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate:
                return .transport("TLS 证书校验失败")
            case .appTransportSecurityRequiresSecureConnection:
                return .transport("系统阻止了明文 HTTP 连接")
            case .cancelled: return .transport("请求已取消")
            default: return .transport("网络错误（\(urlError.code.rawValue)）")
            }
        }
        return .transport(error.localizedDescription)
    }

    private static func send<T: Codable>(_ type: T.Type, server: ServerConfig, path: String, method: String = "GET", body: [String: String]? = nil, slow: Bool = false) async throws -> T {
        guard let url = server.url(path) else { throw NodeDeckError.badURL }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(server.token, forHTTPHeaderField: "X-ND-Token")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await (slow ? actionSession : sharedSession).data(for: request)
        } catch {
            throw friendlyTransport(error)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase

        if let envelope = try? decoder.decode(Envelope<T>.self, from: data) {
            if envelope.ok, let payload = envelope.data {
                return payload
            }
            if let err = envelope.error {
                throw NodeDeckError.api(err.message)
            }
        }
        if let envelope = try? decoder.decode(Envelope<APIErrorPayload>.self, from: data), let err = envelope.error {
            throw NodeDeckError.api(err.message)
        }
        if status == 401 { throw NodeDeckError.api("访问令牌无效（401）") }
        if status == 429 { throw NodeDeckError.api("鉴权失败次数过多，已临时锁定（429）") }
        if status == 404 { throw NodeDeckError.api("接口不存在（404），请检查地址与 Agent 版本") }
        throw NodeDeckError.decoding("HTTP \(status)")
    }

    static func overview(server: ServerConfig) async throws -> NodeOverview {
        try await send(NodeOverview.self, server: server, path: "/api/v1/overview")
    }

    static func services(server: ServerConfig) async throws -> ServicesPayload {
        try await send(ServicesPayload.self, server: server, path: "/api/v1/services")
    }

    static func action(server: ServerConfig, serviceID: String, action: String) async throws -> ActionPayload {
        let encoded = serviceID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? serviceID
        return try await send(ActionPayload.self, server: server, path: "/api/v1/services/\(encoded)/action", method: "POST", body: ["action": action], slow: true)
    }

    static func logs(server: ServerConfig, serviceID: String, lines: Int = 160) async throws -> LogsPayload {
        let encoded = serviceID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? serviceID
        return try await send(LogsPayload.self, server: server, path: "/api/v1/services/\(encoded)/logs?lines=\(lines)")
    }

    static func health(server: ServerConfig) async throws -> HealthPayload {
        guard let url = server.url("/api/v1/health") else { throw NodeDeckError.badURL }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await sharedSession.data(for: request)
        } catch {
            throw friendlyTransport(error)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard status == 200, let envelope = try? decoder.decode(Envelope<HealthPayload>.self, from: data), let payload = envelope.data else {
            throw NodeDeckError.api("健康检查失败（HTTP \(status)）")
        }
        return payload
    }
}
