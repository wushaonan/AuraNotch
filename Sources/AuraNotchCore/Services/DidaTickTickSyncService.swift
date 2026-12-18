import Foundation
import Network

public enum DidaSyncError: LocalizedError, Sendable {
    case missingAccessToken
    case missingOAuthCredentials
    case invalidURL
    case httpError(statusCode: Int, message: String)
    case decodingFailed

    public var errorDescription: String? {
        switch self {
        case .missingAccessToken:
            return "尚未配置滴答清单 Access Token"
        case .missingOAuthCredentials:
            return "请先填写 Client ID 与 Client Secret"
        case .invalidURL:
            return "滴答清单接口地址无效"
        case .httpError(let code, let message):
            if code == 401 {
                return "滴答清单认证失败 (HTTP 401)，请检查或重新获取 Token"
            }
            return "滴答清单请求失败 (HTTP \(code))\(message.isEmpty ? "" : "：\(message)")"
        case .decodingFailed:
            return "滴答清单响应解析失败"
        }
    }
}

public struct DidaSyncResult: Sendable {
    public let projects: [DidaProject]
    public let remoteTodos: [TodoItem]
    public let failedProjectIds: Set<String>

    public init(projects: [DidaProject], remoteTodos: [TodoItem], failedProjectIds: Set<String> = []) {
        self.projects = projects
        self.remoteTodos = remoteTodos
        self.failedProjectIds = failedProjectIds
    }
}

/// Official Dida365 / TickTick Open API v1 bidirectional sync service (zero third-party dependencies).
public struct DidaTickTickSyncService: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    // MARK: - OAuth2 Helpers

    public static func buildOAuthAuthorizeURL(
        region: DidaRegion,
        clientId: String,
        state: String
    ) -> URL? {
        let trimmedClientId = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedClientId.isEmpty else { return nil }
        var comps = URLComponents(string: region.oauthAuthorizeURL)
        comps?.queryItems = [
            URLQueryItem(name: "client_id", value: trimmedClientId),
            URLQueryItem(name: "scope", value: "tasks:write tasks:read"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "redirect_uri", value: DidaSyncConfig.oauthRedirectURI),
            URLQueryItem(name: "response_type", value: "code")
        ]
        return comps?.url
    }

    public func exchangeOAuthCode(
        region: DidaRegion,
        clientId: String,
        clientSecret: String,
        code: String
    ) async throws -> String {
        let cid = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = clientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cid.isEmpty, !secret.isEmpty else {
            throw DidaSyncError.missingOAuthCredentials
        }
        guard let url = URL(string: region.oauthTokenURL) else {
            throw DidaSyncError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15.0
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let basicRaw = "\(cid):\(secret)"
        if let basicData = basicRaw.data(using: .utf8) {
            request.setValue("Basic \(basicData.base64EncodedString())", forHTTPHeaderField: "Authorization")
        }

        var bodyComps = URLComponents()
        bodyComps.queryItems = [
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "grant_type", value: "authorization_code"),
            URLQueryItem(name: "scope", value: "tasks:write tasks:read"),
            URLQueryItem(name: "redirect_uri", value: DidaSyncConfig.oauthRedirectURI)
        ]
        request.httpBody = bodyComps.percentEncodedQuery?.data(using: .utf8)

        let (data, response) = try await session.data(for: request)
        try Self.validateHTTPResponse(response, data: data)

        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = obj["access_token"] as? String,
              !token.isEmpty else {
            throw DidaSyncError.decodingFailed
        }
        return token
    }

    // MARK: - Open API v1 Pull

    public func fetchProjects(region: DidaRegion, accessToken: String) async throws -> [DidaProject] {
        let token = accessToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw DidaSyncError.missingAccessToken }
        guard let url = URL(string: "\(region.apiBaseURL)/project") else {
            throw DidaSyncError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 12.0
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: request)
        try Self.validateHTTPResponse(response, data: data)

        guard let decoded = try? JSONDecoder().decode([DidaProject].self, from: data) else {
            throw DidaSyncError.decodingFailed
        }
        return decoded.filter { !$0.closed && !$0.id.isEmpty }
    }

    public func syncAll(
        config: DidaSyncConfig,
        accessToken: String
    ) async throws -> DidaSyncResult {
        let token = accessToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw DidaSyncError.missingAccessToken }

        let projects = try await fetchProjects(region: config.region, accessToken: token)
        let projectNameById = Dictionary(projects.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })

        var targetProjectIds: [String]
        if config.selectedProjectIds.isEmpty {
            targetProjectIds = projects.map(\.id)
        } else {
            let selectedSet = Set(config.selectedProjectIds)
            targetProjectIds = projects.map(\.id).filter { selectedSet.contains($0) }
        }
        if config.includeInbox && !targetProjectIds.contains("inbox") {
            targetProjectIds.insert("inbox", at: 0)
        }

        var collected: [TodoItem] = []
        var seenTaskIds = Set<String>()
        var failedProjectIds = Set<String>()

        for projectId in targetProjectIds {
            do {
                let tasks = try await fetchProjectTasks(
                    region: config.region,
                    accessToken: token,
                    projectId: projectId,
                    projectName: projectId == "inbox" ? "收集箱" : (projectNameById[projectId] ?? "滴答清单")
                )
                for task in tasks {
                    if let extId = task.externalTaskId, seenTaskIds.insert(extId).inserted {
                        collected.append(task)
                    }
                }
            } catch {
                failedProjectIds.insert(projectId)
            }
        }

        if !targetProjectIds.isEmpty && failedProjectIds.count == targetProjectIds.count {
            throw DidaSyncError.httpError(statusCode: 0, message: "所有清单拉取失败，请检查网络连接")
        }

        return DidaSyncResult(projects: projects, remoteTodos: collected, failedProjectIds: failedProjectIds)
    }

    private func fetchProjectTasks(
        region: DidaRegion,
        accessToken: String,
        projectId: String,
        projectName: String
    ) async throws -> [TodoItem] {
        guard let encodedId = projectId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "\(region.apiBaseURL)/project/\(encodedId)/data") else {
            throw DidaSyncError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 12.0
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: request)
        try Self.validateHTTPResponse(response, data: data)

        return Self.parseProjectDataJSON(data: data, fallbackProjectId: projectId, projectName: projectName)
    }

    // MARK: - Open API v1 Push (Create / Complete / Delete)

    public func createTask(
        region: DidaRegion,
        accessToken: String,
        todo: TodoItem,
        projectId: String
    ) async throws -> (taskId: String, projectId: String) {
        let token = accessToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw DidaSyncError.missingAccessToken }
        guard let url = URL(string: "\(region.apiBaseURL)/task") else {
            throw DidaSyncError.invalidURL
        }

        var body: [String: Any] = [
            "title": todo.title,
            "content": todo.notes,
            "priority": Self.didaPriority(from: todo.priority),
            "dueDate": Self.formatDidaDate(todo.dueDate),
            "timeZone": TimeZone.current.identifier
        ]
        let trimmedProject = projectId.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedProject.isEmpty && trimmedProject != "inbox" {
            body["projectId"] = trimmedProject
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 12.0
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        try Self.validateHTTPResponse(response, data: data)

        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let taskId = obj["id"] as? String, !taskId.isEmpty else {
            throw DidaSyncError.decodingFailed
        }
        let resolvedProjectId = (obj["projectId"] as? String) ?? (trimmedProject.isEmpty ? "inbox" : trimmedProject)
        return (taskId, resolvedProjectId)
    }

    public func completeTask(
        region: DidaRegion,
        accessToken: String,
        projectId: String,
        taskId: String
    ) async throws {
        let token = accessToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw DidaSyncError.missingAccessToken }
        let trimmedProj = projectId.trimmingCharacters(in: .whitespacesAndNewlines)
        let primaryProj = trimmedProj.isEmpty ? "inbox" : trimmedProj

        // Build ordered candidate project IDs (e.g. actual `inbox1013...` first, then `"inbox"` fallback)
        var projectCandidates = [primaryProj]
        if primaryProj.hasPrefix("inbox") && primaryProj != "inbox" {
            projectCandidates.append("inbox")
        }

        var lastError: Error?
        for candidateProj in projectCandidates {
            guard let encodedProj = candidateProj.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                  let encodedTask = taskId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                  let url = URL(string: "\(region.apiBaseURL)/project/\(encodedProj)/task/\(encodedTask)/complete") else {
                continue
            }
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.timeoutInterval = 12.0
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            // Do NOT send `Content-Type: application/json` with an empty body (some API gateways reject 0-byte JSON)
            do {
                let (data, response) = try await session.data(for: request)
                try Self.validateHTTPResponse(response, data: data)
                return
            } catch {
                // On HTTP 401 unauthorized, fail immediately without pointless fallback requests
                if case DidaSyncError.httpError(let code, _) = error, code == 401 {
                    throw error
                }
                lastError = error
            }
        }

        // Fallback to official Dida365 / TickTick batch complete endpoint (`POST /open/v1/task/completeTasks`)
        if let batchURL = URL(string: "\(region.apiBaseURL)/task/completeTasks") {
            var body: [String: Any] = ["taskIds": [taskId]]
            if !primaryProj.isEmpty && primaryProj != "inbox" {
                body["projectId"] = primaryProj
            }
            var request = URLRequest(url: batchURL)
            request.httpMethod = "POST"
            request.timeoutInterval = 12.0
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            do {
                let (data, response) = try await session.data(for: request)
                try Self.validateHTTPResponse(response, data: data)
                return
            } catch {
                if lastError == nil {
                    lastError = error
                }
            }
        }

        throw lastError ?? DidaSyncError.invalidURL
    }

    public func deleteTask(
        region: DidaRegion,
        accessToken: String,
        projectId: String,
        taskId: String
    ) async throws {
        let token = accessToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw DidaSyncError.missingAccessToken }
        guard let encodedProj = projectId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let encodedTask = taskId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "\(region.apiBaseURL)/project/\(encodedProj)/task/\(encodedTask)") else {
            throw DidaSyncError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        request.timeoutInterval = 12.0
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: request)
        try Self.validateHTTPResponse(response, data: data)
    }

    // MARK: - Pure Mapping & Merge Helpers

    public static func parseProjectDataJSON(
        data: Data,
        fallbackProjectId: String,
        projectName: String
    ) -> [TodoItem] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tasks = root["tasks"] as? [[String: Any]] else {
            return []
        }

        var result: [TodoItem] = []
        for raw in tasks {
            guard let taskId = raw["id"] as? String, !taskId.isEmpty,
                  let title = raw["title"] as? String,
                  !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                continue
            }
            // Dida/TickTick status: 0 = normal (incomplete), 2 = completed, -1 = won't do / abandoned
            let rawStatus = (raw["status"] as? Int) ?? 0
            if rawStatus != 0 { continue }

            let projectId = (raw["projectId"] as? String) ?? fallbackProjectId
            let notes = (raw["content"] as? String) ?? (raw["desc"] as? String) ?? ""
            let rawPriority = (raw["priority"] as? Int) ?? 0
            let explicitDue = parseDidaDate(raw["dueDate"] as? String) ?? parseDidaDate(raw["startDate"] as? String)
            let dueDate = explicitDue ?? Date()
            let rawRepeat = (raw["repeatFlag"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let repeatFlag = (rawRepeat?.isEmpty == false) ? rawRepeat : nil

            result.append(
                TodoItem(
                    title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                    notes: notes,
                    categoryTag: projectName,
                    priority: priorityFromDida(rawPriority),
                    status: .backlog,
                    dueDate: dueDate,
                    externalSource: .dida365,
                    externalTaskId: taskId,
                    externalProjectId: projectId,
                    externalRepeatFlag: repeatFlag,
                    hasExplicitDueDate: explicitDue != nil
                )
            )
        }
        return result
    }

    /// Merges remote Dida365 tasks into local todos:
    /// - Preserves all pure local todos untouched.
    /// - Updates existing Dida todos in place, keeping local `id`, `completedPomodoros`, `estimatedPomodoros`, and `.inProgress` status.
    /// - Never reverts a locally completed non-recurring Dida task back to `.backlog` on subsequent days.
    /// - For recurring Dida tasks (`repeatFlag != nil`), keeps `.completed` until the server actually advances `dueDate`
    ///   past the completed occurrence AND that new cycle date has arrived (`<= todayStart`).
    /// - Retains recently completed Dida tasks in local history even after they leave the remote incomplete list.
    public static func mergeRemoteTasks(
        _ remoteTodos: [TodoItem],
        into localTodos: [TodoItem],
        failedProjectIds: Set<String> = [],
        pendingCompletionIds: Set<String> = [],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [TodoItem] {
        // Use uniquingKeysWith so concurrent addTodo + sync races can never fatalError on duplicate externalTaskId
        let existingDidaByExtId: [String: TodoItem] = Dictionary(
            localTodos.compactMap { item in
                guard item.isFromDida, let extId = item.externalTaskId else { return nil }
                return (extId, item)
            },
            uniquingKeysWith: { first, second in
                // Prefer completed or higher-progress local record when deduplicating
                if first.status == .completed { return first }
                if second.status == .completed { return second }
                return first.completedPomodoros >= second.completedPomodoros ? first : second
            }
        )

        let todayStart = calendar.startOfDay(for: now)
        var remoteIds = Set<String>()
        var mergedDida: [TodoItem] = []
        for remote in remoteTodos {
            if let extId = remote.externalTaskId {
                guard remoteIds.insert(extId).inserted else { continue }
                if let existing = existingDidaByExtId[extId] {
                    let previousDueDate = existing.dueDate
                    var updated = existing
                    updated.title = remote.title
                    updated.notes = remote.notes
                    updated.categoryTag = remote.categoryTag
                    updated.priority = remote.priority
                    updated.externalProjectId = remote.externalProjectId
                    updated.externalRepeatFlag = remote.externalRepeatFlag ?? existing.externalRepeatFlag
                    updated.hasExplicitDueDate = remote.hasExplicitDueDate
                    if remote.hasExplicitDueDate {
                        updated.dueDate = remote.dueDate
                    }

                    if updated.status == .completed {
                        let isPendingWriteback = pendingCompletionIds.contains(extId)
                        let isRecurring = (updated.externalRepeatFlag?.isEmpty == false)
                        if !isPendingWriteback && isRecurring && remote.hasExplicitDueDate {
                            let completedToday = updated.completedAt.map { calendar.isDate($0, inSameDayAs: now) } ?? false
                            let baselineDue = existing.completedForDueDate ?? previousDueDate
                            let cycleAdvanced = remote.dueDate.timeIntervalSince(baselineDue) > 60
                            let nextCycleArrived = calendar.startOfDay(for: remote.dueDate) <= todayStart
                            if !completedToday && cycleAdvanced && nextCycleArrived {
                                updated.status = .backlog
                                updated.completedAt = nil
                                updated.completedForDueDate = nil
                            }
                        }
                        // Non-recurring tasks, pending completions, and future recurring cycles stay `.completed`.
                    }
                    mergedDida.append(updated)
                    continue
                }
            }
            mergedDida.append(remote)
        }

        // Preserve locally completed Dida tasks (cap to recent 300 to avoid unbounded growth)
        // AND preserve existing local Dida tasks belonging to projects that failed transiently during this sync.
        var seenRetainedIds = Set<String>()
        let retainedCompletedDida = localTodos.filter { item in
            guard item.isFromDida,
                  item.status == .completed,
                  let extId = item.externalTaskId,
                  !remoteIds.contains(extId),
                  seenRetainedIds.insert(extId).inserted else {
                return false
            }
            return true
        }.prefix(300)

        let preservedFailedProjectDida = localTodos.filter { item in
            guard item.isFromDida,
                  item.status != .completed,
                  let extId = item.externalTaskId,
                  !remoteIds.contains(extId),
                  let projId = item.externalProjectId,
                  failedProjectIds.contains(projId),
                  seenRetainedIds.insert(extId).inserted else {
                return false
            }
            return true
        }

        let pureLocal = localTodos.filter { !$0.isFromDida }
        return mergedDida + Array(preservedFailedProjectDida) + Array(retainedCompletedDida) + pureLocal
    }

    public static func priorityFromDida(_ raw: Int) -> TodoPriority {
        switch raw {
        case 5: return .urgent
        case 3: return .high
        case 1: return .medium
        default: return .low
        }
    }

    public static func didaPriority(from priority: TodoPriority) -> Int {
        switch priority {
        case .urgent: return 5
        case .high: return 3
        case .medium: return 1
        case .low: return 0
        }
    }

    public static func parseDidaDate(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let isoWithFrac = ISO8601DateFormatter()
        isoWithFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = isoWithFrac.date(from: raw) { return d }

        let isoPlain = ISO8601DateFormatter()
        isoPlain.formatOptions = [.withInternetDateTime]
        if let d = isoPlain.date(from: raw) { return d }

        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSZ"
        if let d = df.date(from: raw) { return d }

        df.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZ"
        return df.date(from: raw)
    }

    public static func formatDidaDate(_ date: Date) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.dateFormat = "yyyy-MM-dd'T'HH:mm:ss+0000"
        return df.string(from: date)
    }

    private static func validateHTTPResponse(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw DidaSyncError.httpError(statusCode: -1, message: "无效响应")
        }
        guard (200...299).contains(http.statusCode) else {
            let msg = String(data: data, encoding: .utf8)?.prefix(160).description ?? ""
            throw DidaSyncError.httpError(statusCode: http.statusCode, message: msg)
        }
    }
}

/// Lightweight one-shot localhost HTTP loopback listener (`http://127.0.0.1:18765/callback`)
/// so Dida365 / TickTick OAuth2 works reliably without requiring custom URL schemes in the developer console.
public final class DidaOAuthLoopbackServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.auranotch.dida.oauth.loopback")
    private var listener: NWListener?
    private var timeoutWorkItem: DispatchWorkItem?
    private var finished = false

    public init() {}

    deinit {
        timeoutWorkItem?.cancel()
        listener?.cancel()
    }

    public func start(
        port: UInt16 = DidaSyncConfig.oauthLoopbackPort,
        onCallback: @Sendable @escaping (_ code: String, _ state: String?) -> Void,
        onError: @Sendable @escaping (_ message: String) -> Void
    ) {
        queue.async { [weak self] in
            guard let self else { return }
            self.stopOnQueue()
            self.finished = false

            guard let nwPort = NWEndpoint.Port(rawValue: port) else {
                onError("本地回调端口无效")
                return
            }

            do {
                let params = NWParameters.tcp
                params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: nwPort)
                let nwListener = try NWListener(using: params)
                self.listener = nwListener

                nwListener.stateUpdateHandler = { [weak self] state in
                    if case .failed(let err) = state {
                        self?.stopOnQueue()
                        onError("本地授权回调监听启动失败：\(err.localizedDescription)")
                    }
                }

                nwListener.newConnectionHandler = { [weak self] connection in
                    self?.handle(connection: connection, onCallback: onCallback)
                }

                nwListener.start(queue: self.queue)

                // Auto-stop after 5 minutes if user abandons browser login (cancelled on restart)
                let work = DispatchWorkItem { [weak self] in
                    guard let self, !self.finished else { return }
                    self.stopOnQueue()
                }
                self.timeoutWorkItem = work
                self.queue.asyncAfter(deadline: .now() + 300, execute: work)
            } catch {
                onError("无法启动本地回环监听 (127.0.0.1:\(port))：\(error.localizedDescription)")
            }
        }
    }

    public func stop() {
        queue.async { [weak self] in
            self?.stopOnQueue()
        }
    }

    private func stopOnQueue() {
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil
        listener?.cancel()
        listener = nil
    }

    private func handle(
        connection: NWConnection,
        onCallback: @Sendable @escaping (_ code: String, _ state: String?) -> Void
    ) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, _ in
            guard let self else {
                connection.cancel()
                return
            }
            let rawText = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let parsed = Self.parseHTTPRequestLine(rawText)

            let html: String
            if let parsed, !parsed.code.isEmpty {
                html = """
                <!doctype html><html><head><meta charset="utf-8"><title>AuraNotch 授权成功</title>
                <style>body{font-family:-apple-system,BlinkMacSystemFont,sans-serif;background:#0f172a;color:#f8fafc;display:flex;align-items:center;justify-content:center;height:100vh;margin:0}
                .card{background:#1e293b;padding:32px 40px;border-radius:16px;text-align:center;box-shadow:0 20px 50px rgba(0,0,0,.4)}
                h2{color:#38bdf8;margin:0 0 10px}p{color:#cbd5e1;margin:0}</style></head>
                <body><div class="card"><h2>✅ 滴答清单授权成功</h2><p>Token 正在加密写入 AuraNotch，可关闭此标签页。</p></div></body></html>
                """
                self.sendHTTPResponse(connection: connection, status: "200 OK", body: html)
                if !self.finished {
                    self.finished = true
                    self.stop()
                    onCallback(parsed.code, parsed.state)
                }
            } else {
                html = "<!doctype html><html><meta charset='utf-8'><body><h3>未收到有效授权码，请重试。</h3></body></html>"
                self.sendHTTPResponse(connection: connection, status: "400 Bad Request", body: html)
            }
        }
    }

    private func sendHTTPResponse(connection: NWConnection, status: String, body: String) {
        let bodyData = Data(body.utf8)
        let header = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(bodyData.count)\r\nConnection: close\r\n\r\n"
        var payload = Data(header.utf8)
        payload.append(bodyData)
        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    public static func parseHTTPRequestLine(_ rawHTTP: String) -> (code: String, state: String?)? {
        guard let firstLine = rawHTTP.components(separatedBy: "\r\n").first else { return nil }
        let parts = firstLine.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        let pathAndQuery = String(parts[1])
        guard let comps = URLComponents(string: "http://127.0.0.1\(pathAndQuery)") else { return nil }
        var code: String?
        var state: String?
        for item in comps.queryItems ?? [] {
            if item.name == "code" { code = item.value }
            if item.name == "state" { state = item.value }
        }
        guard let validCode = code?.trimmingCharacters(in: .whitespacesAndNewlines), !validCode.isEmpty else {
            return nil
        }
        return (validCode, state)
    }
}
