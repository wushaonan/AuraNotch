import Foundation
import AppKit

public struct AIAssistantService: Sendable {
    public static let actionFenceLanguage = "auranotch-action"

    private static let systemPrompt = """
    You are AuraNotch, a concise, structured macOS productivity assistant living inside the MacBook Notch.
    Respond in the same language as the user (Chinese or English).

    When—and ONLY when—the user explicitly asks to break down tasks into todos, save a summary to their scratchpad/notes, or start a Pomodoro focus timer, append a single fenced JSON block at the very end of your response using the exact language tag `auranotch-action`:
    ```auranotch-action
    {"actionType":"createTodos","title":"Add 3 tasks to Todo board","payloadText":"1. First task\\n2. Second task\\n3. Third task"}
    ```
    Valid `actionType` values:
    - `"createTodos"`: `payloadText` contains newline-separated actionable todo items tailored to the user's request.
    - `"appendQuickNote"`: `payloadText` contains the concise note text to append to the scratchpad.
    - `"startPomodoro"`: `payloadText` contains the focus duration in minutes as an integer string (e.g. `"25"`).
    Never output an `auranotch-action` block for ordinary questions.
    """

    private static let actionProposalRegex = try? NSRegularExpression(
        pattern: #"```auranotch-action\s*\n([\s\S]*?)\s*```"#,
        options: []
    )
    public static let maxImageFileSizeBytes: Int64 = 25 * 1024 * 1024
    public static let maxAttachedImagesCount = 4

    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public static func validatedCompletionsURL(from baseURL: String) -> URL? {
        let trimmed = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let fullURLString = trimmed.hasSuffix("/chat/completions") ? trimmed : "\(trimmed)/chat/completions"
        guard let url = URL(string: fullURLString),
              let scheme = url.scheme?.lowercased(),
              let host = url.host?.lowercased(),
              !host.isEmpty else {
            return nil
        }
        if scheme == "https" {
            return url
        }
        if scheme == "http" && (host == "localhost" || host == "127.0.0.1" || host == "::1") {
            return url
        }
        return nil
    }

    /// Resizes and JPEG-encodes a local image file into a standard OpenAI Vision `data:image/jpeg;base64,...` URI.
    public static func encodeImageAsDataURL(
        atPath path: String,
        maxDimension: CGFloat = 1280,
        compressionFactor: CGFloat = 0.78
    ) -> String? {
        guard FileManager.default.fileExists(atPath: path) else {
            return nil
        }
        if let attrs = try? FileManager.default.attributesOfItem(atPath: path),
           let fileSize = (attrs[.size] as? NSNumber)?.int64Value,
           fileSize > maxImageFileSizeBytes {
            return nil
        }
        guard let imageData = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let sourceRep = NSBitmapImageRep(data: imageData) else {
            return nil
        }

        let srcW = CGFloat(sourceRep.pixelsWide)
        let srcH = CGFloat(sourceRep.pixelsHigh)
        guard srcW > 0, srcH > 0 else { return nil }

        let scale = min(1.0, maxDimension / max(srcW, srcH))
        let targetW = max(1, Int((srcW * scale).rounded()))
        let targetH = max(1, Int((srcH * scale).rounded()))

        let outputRep: NSBitmapImageRep
        if scale < 1.0,
           let cgImage = sourceRep.cgImage,
           let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
           let cgContext = CGContext(
               data: nil,
               width: targetW,
               height: targetH,
               bitsPerComponent: 8,
               bytesPerRow: 0,
               space: colorSpace,
               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
           ) {
            cgContext.interpolationQuality = .high
            cgContext.draw(cgImage, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
            if let resizedCG = cgContext.makeImage() {
                outputRep = NSBitmapImageRep(cgImage: resizedCG)
            } else {
                outputRep = sourceRep
            }
        } else {
            outputRep = sourceRep
        }

        guard let jpegData = outputRep.representation(
            using: .jpeg,
            properties: [.compressionFactor: compressionFactor]
        ) else {
            return nil
        }

        return "data:image/jpeg;base64,\(jpegData.base64EncodedString())"
    }

    /// Builds an OpenAI-compatible Chat Completions request body with multi-turn context,
    /// genuine base64 Vision `image_url` blocks, and SSE streaming flag.
    public static func buildRequestPayload(
        prompt: String,
        attachedImagePaths: [String],
        history: [AIChatMessage],
        modelIdentifier: String,
        stream: Bool = true,
        maxHistoryMessages: Int = 10
    ) -> [String: Any] {
        var messages: [[String: Any]] = [
            ["role": "system", "content": systemPrompt]
        ]

        let recentHistory = history
            .filter { ($0.role == .user || $0.role == .assistant) && !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .suffix(maxHistoryMessages)

        for msg in recentHistory {
            messages.append([
                "role": msg.role.rawValue,
                "content": msg.content
            ])
        }

        let encodedImages = attachedImagePaths.prefix(maxAttachedImagesCount).compactMap { encodeImageAsDataURL(atPath: $0) }
        if !encodedImages.isEmpty {
            var contentParts: [[String: Any]] = [
                ["type": "text", "text": prompt]
            ]
            for dataURL in encodedImages {
                contentParts.append([
                    "type": "image_url",
                    "image_url": ["url": dataURL]
                ])
            }
            messages.append([
                "role": "user",
                "content": contentParts
            ])
        } else {
            messages.append([
                "role": "user",
                "content": prompt
            ])
        }

        return [
            "model": modelIdentifier,
            "messages": messages,
            "temperature": 0.7,
            "stream": stream
        ]
    }

    /// Parses a single Server-Sent Events (`data: ...`) line and extracts the incremental text delta.
    public static func parseSSEDeltaLine(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("data:") else { return nil }
        let payload = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
        guard !payload.isEmpty, payload != "[DONE]",
              let data = payload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let delta = first["delta"] as? [String: Any] else {
            return nil
        }
        if let content = delta["content"] as? String, !content.isEmpty {
            return content
        }
        if let reasoning = delta["reasoning_content"] as? String, !reasoning.isEmpty {
            return reasoning
        }
        return nil
    }

    /// Extracts a model-emitted structured ```auranotch-action``` proposal block,
    /// stripping the raw JSON fence from the user-visible message text.
    public static func extractAgentProposal(from rawReply: String) -> (cleanedContent: String, proposal: AIAgentActionProposal?) {
        guard let regex = actionProposalRegex,
              let match = regex.firstMatch(in: rawReply, options: [], range: NSRange(rawReply.startIndex..., in: rawReply)),
              let fullRange = Range(match.range, in: rawReply),
              let jsonRange = Range(match.range(at: 1), in: rawReply) else {
            return (rawReply.trimmingCharacters(in: .whitespacesAndNewlines), nil)
        }

        let jsonString = String(rawReply[jsonRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        var cleaned = rawReply
        cleaned.removeSubrange(fullRange)
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let data = jsonString.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawType = obj["actionType"] as? String,
              let payloadText = obj["payloadText"] as? String,
              !payloadText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return (cleaned, nil)
        }

        let actionType: AIAgentActionProposal.AgentActionType?
        switch rawType.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "createTodos", AIAgentActionProposal.AgentActionType.createTodos.rawValue:
            actionType = .createTodos
        case "appendQuickNote", AIAgentActionProposal.AgentActionType.appendQuickNote.rawValue:
            actionType = .appendQuickNote
        case "startPomodoro", AIAgentActionProposal.AgentActionType.startPomodoro.rawValue:
            actionType = .startPomodoro
        default:
            actionType = nil
        }

        guard let resolvedType = actionType else {
            return (cleaned, nil)
        }

        let defaultTitle: String
        switch resolvedType {
        case .createTodos: defaultTitle = "AI Agent 提议：写入待办清单"
        case .appendQuickNote: defaultTitle = "AI Agent 提议：保存到临时速记"
        case .startPomodoro: defaultTitle = "AI Agent 提议：启动专注番茄钟"
        }
        let title = (obj["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let proposal = AIAgentActionProposal(
            actionType: resolvedType,
            title: (title?.isEmpty == false) ? title! : defaultTitle,
            payloadText: payloadText.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        return (cleaned, proposal)
    }

    /// Strips any in-progress ```auranotch-action``` fence during live streaming so raw JSON doesn't flash in the bubble.
    public static func visibleStreamingText(from accumulated: String) -> String {
        if let fenceRange = accumulated.range(of: "```\(actionFenceLanguage)") {
            return String(accumulated[..<fenceRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return accumulated
    }

    /// Streams an OpenAI-compatible response with multi-turn context, real Vision image encoding,
    /// and model-driven structured action proposals. Never fabricates canned answers when unconfigured.
    public func streamReply(
        prompt: String,
        attachedImagePaths: [String],
        history: [AIChatMessage],
        model: AIModelPreset,
        customBaseURL: String,
        customModelName: String,
        apiKey: String,
        onDelta: @MainActor @Sendable @escaping (String) -> Void
    ) async -> AIChatMessage {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let activeBadge = model == .customOpenAI
            ? (customModelName.isEmpty ? "Custom-AI" : customModelName)
            : model.displayName

        guard !trimmedKey.isEmpty else {
            let notice = """
            尚未配置 API Key，暂无法发起云端推理。

            请打开 **AuraNotch 主控制台 → AI 智能协作** 填入您的 API Key（将通过 **macOS 钥匙串 Keychain** 安全加密存储，不会明文写入配置文件），即可启用多轮对话、实时流式输出与图片视觉分析。
            """
            return AIChatMessage(
                role: .assistant,
                content: notice,
                modelBadge: "\(activeBadge) · 未配置"
            )
        }

        let baseURL = (model == .customOpenAI ? customBaseURL : model.defaultBaseURL)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let modelIdentifier = model == .customOpenAI ? customModelName : model.rawValue

        guard let url = Self.validatedCompletionsURL(from: baseURL) else {
            return AIChatMessage(
                role: .assistant,
                content: "⚠️ API Base URL 无效或不安全：`\(baseURL)`。仅支持 `https://`（本地调试允许 `http://localhost` / `127.0.0.1`）。",
                modelBadge: "\(activeBadge) · 配置错误"
            )
        }

        let payload = Self.buildRequestPayload(
            prompt: prompt,
            attachedImagePaths: attachedImagePaths,
            history: history,
            modelIdentifier: modelIdentifier,
            stream: true
        )

        guard let bodyData = try? JSONSerialization.data(withJSONObject: payload) else {
            return AIChatMessage(
                role: .assistant,
                content: "⚠️ 请求体序列化失败，请检查输入内容或图片附件。",
                modelBadge: "\(activeBadge) · 错误"
            )
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 60.0
        request.httpBody = bodyData

        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse else {
                return AIChatMessage(
                    role: .assistant,
                    content: "⚠️ 未收到有效的 HTTP 响应，请检查网络连接。",
                    modelBadge: "\(activeBadge) · 网络异常"
                )
            }

            if !(200...299).contains(http.statusCode) {
                var errorSnippet = ""
                for try await line in bytes.lines {
                    errorSnippet += line
                    if errorSnippet.count > 300 { break }
                }
                let detail = errorSnippet.isEmpty ? "请检查 API Key、模型名称与额度。" : "\n```\n\(errorSnippet.prefix(240))\n```"
                return AIChatMessage(
                    role: .assistant,
                    content: "⚠️ 模型接口返回 **HTTP \(http.statusCode)**。\(detail)",
                    modelBadge: "\(activeBadge) · 请求失败"
                )
            }

            var accumulated = ""
            var nonSSEBuffer = ""
            var sawSSE = false

            for try await line in bytes.lines {
                if let delta = Self.parseSSEDeltaLine(line) {
                    sawSSE = true
                    accumulated += delta
                    let visible = Self.visibleStreamingText(from: accumulated)
                    if !visible.isEmpty {
                        await onDelta(visible)
                    }
                } else if !sawSSE {
                    nonSSEBuffer += line
                }
            }

            // Fallback for OpenAI-compatible gateways that return non-streamed JSON even when stream=true
            if !sawSSE, !nonSSEBuffer.isEmpty,
               let data = nonSSEBuffer.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let choices = json["choices"] as? [[String: Any]],
               let first = choices.first,
               let message = first["message"] as? [String: Any],
               let content = message["content"] as? String {
                accumulated = content
            }

            let trimmedFull = accumulated.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedFull.isEmpty else {
                return AIChatMessage(
                    role: .assistant,
                    content: "⚠️ 模型返回了空响应，请稍后重试或切换模型。",
                    modelBadge: "\(activeBadge) · 空响应"
                )
            }

            let (cleanedContent, proposal) = Self.extractAgentProposal(from: trimmedFull)
            let finalText = cleanedContent.isEmpty ? (proposal?.title ?? trimmedFull) : cleanedContent
            return AIChatMessage(
                role: .assistant,
                content: finalText,
                modelBadge: activeBadge,
                attachedImagePaths: [],
                agentActionProposal: proposal
            )
        } catch {
            return AIChatMessage(
                role: .assistant,
                content: "⚠️ 请求失败：\(error.localizedDescription)",
                modelBadge: "\(activeBadge) · 连接错误"
            )
        }
    }

    public func generateReply(
        prompt: String,
        attachedImagePaths: [String],
        history: [AIChatMessage] = [],
        model: AIModelPreset,
        customBaseURL: String,
        customModelName: String,
        apiKey: String
    ) async -> AIChatMessage {
        await streamReply(
            prompt: prompt,
            attachedImagePaths: attachedImagePaths,
            history: history,
            model: model,
            customBaseURL: customBaseURL,
            customModelName: customModelName,
            apiKey: apiKey,
            onDelta: { _ in }
        )
    }

    // MARK: - Local OpenCode CLI Bridge

    public struct OpenCodeStreamEvent: Equatable, Sendable {
        public let sessionId: String?
        public let textDelta: String?
        public let errorMessage: String?

        public init(sessionId: String? = nil, textDelta: String? = nil, errorMessage: String? = nil) {
            self.sessionId = sessionId
            self.textDelta = textDelta
            self.errorMessage = errorMessage
        }
    }

    /// Auto-detects the `opencode` binary across custom config, PATH, nvm, Homebrew, and user local bin folders.
    public static func resolveOpenCodeExecutable(customPath: String = "") -> String? {
        let fm = FileManager.default
        let trimmedCustom = customPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCustom.isEmpty {
            let expanded = (trimmedCustom as NSString).expandingTildeInPath
            if fm.isExecutableFile(atPath: expanded) {
                return expanded
            }
        }

        let envPath = ProcessInfo.processInfo.environment["PATH"] ?? ""
        for dir in envPath.split(separator: ":") {
            let candidate = "\(dir)/opencode"
            if fm.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }

        let home = fm.homeDirectoryForCurrentUser.path
        var candidates: [String] = [
            "/opt/homebrew/bin/opencode",
            "/usr/local/bin/opencode",
            "\(home)/.local/bin/opencode",
            "\(home)/.opencode/bin/opencode"
        ]

        // Scan ~/.nvm/versions/node/*/bin/opencode (newest version first)
        let nvmRoot = "\(home)/.nvm/versions/node"
        if let versions = try? fm.contentsOfDirectory(atPath: nvmRoot) {
            for ver in versions.sorted().reversed() {
                candidates.insert("\(nvmRoot)/\(ver)/bin/opencode", at: 0)
            }
        }

        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    /// Parses the line-delimited output of `opencode models` into deduplicated `provider/model` identifiers.
    public static func parseOpenCodeModelsOutput(_ raw: String) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for line in raw.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  !trimmed.contains(" "),
                  trimmed.contains("/"),
                  !trimmed.hasPrefix("http") else {
                continue
            }
            if seen.insert(trimmed).inserted {
                result.append(trimmed)
            }
        }
        return result
    }

    /// Queries the local `opencode models` CLI command asynchronously and returns available `provider/model` IDs.
    public func fetchOpenCodeModels(customPath: String = "") async -> [String] {
        guard ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] == nil,
              let execPath = Self.resolveOpenCodeExecutable(customPath: customPath) else {
            return []
        }

        return await Task.detached(priority: .userInitiated) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: execPath)
            proc.arguments = ["models"]

            var env = ProcessInfo.processInfo.environment
            let binDir = URL(fileURLWithPath: execPath).deletingLastPathComponent().path
            let existingPath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
            env["PATH"] = [binDir, "/opt/homebrew/bin", "/usr/local/bin", existingPath].joined(separator: ":")
            proc.environment = env

            let outPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = FileHandle.nullDevice

            do {
                try proc.run()
                // Drain stdout BEFORE waitUntilExit() so >64KB output never deadlocks on POSIX pipe buffer
                let data = outPipe.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()
                guard proc.terminationStatus == 0 else { return [] }
                guard let text = String(data: data, encoding: .utf8) else { return [] }
                return Self.parseOpenCodeModelsOutput(text)
            } catch {
                return []
            }
        }.value
    }

    /// Parses a single NDJSON line emitted by `opencode run --format json`.
    public static func parseOpenCodeJSONLine(_ line: String) -> OpenCodeStreamEvent? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{"),
              let data = trimmed.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let sessionId = json["sessionID"] as? String
        let eventType = (json["type"] as? String) ?? ""

        if eventType == "text",
           let part = json["part"] as? [String: Any],
           let text = part["text"] as? String,
           !text.isEmpty {
            return OpenCodeStreamEvent(sessionId: sessionId, textDelta: text)
        }

        if eventType == "error" {
            let msg = (json["error"] as? String)
                ?? ((json["error"] as? [String: Any])?["message"] as? String)
                ?? ((json["part"] as? [String: Any])?["text"] as? String)
                ?? "OpenCode 执行出错"
            return OpenCodeStreamEvent(sessionId: sessionId, errorMessage: msg)
        }

        if let sessionId, !sessionId.isEmpty {
            return OpenCodeStreamEvent(sessionId: sessionId)
        }
        return nil
    }

    /// Streams a reply from the local `opencode` CLI (`opencode run --format json`), reusing session context and forwarding file attachments.
    public func streamOpenCodeReply(
        prompt: String,
        attachedFilePaths: [String],
        config: OpenCodeConfig,
        existingSessionId: String?,
        onSessionId: @MainActor @Sendable @escaping (String) -> Void,
        onDelta: @MainActor @Sendable @escaping (String) -> Void
    ) async -> AIChatMessage {
        let modelSuffix = config.modelOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        let activeBadge = modelSuffix.isEmpty ? "OpenCode" : "OpenCode · \(modelSuffix)"

        if ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil {
            return AIChatMessage(
                role: .assistant,
                content: "⚠️ 当前运行在 Mac App Store 沙盒环境，无法直接调用本机 `opencode` 命令行。请使用开源直装版 `/Applications/AuraNotch.app` 或切换为云端 API 模型。",
                modelBadge: "OpenCode · 沙盒受限"
            )
        }

        guard let execPath = Self.resolveOpenCodeExecutable(customPath: config.executablePath) else {
            return AIChatMessage(
                role: .assistant,
                content: "⚠️ 未检测到本机 `opencode` 可执行文件。\n\n请在 **AuraNotch 主控制台 → AI 智能协作 → OpenCode 配置** 中手动填写 `opencode` 路径（终端运行 `which opencode` 可查看）。",
                modelBadge: "OpenCode · 未找到"
            )
        }

        var args: [String] = ["run", "--format", "json"]
        if config.persistSession, let sid = existingSessionId, !sid.isEmpty {
            args.append(contentsOf: ["--session", sid])
        } else if !config.persistSession {
            args.append("--archived")
        }
        if !modelSuffix.isEmpty {
            args.append(contentsOf: ["--model", modelSuffix])
        }
        let agent = config.agentName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !agent.isEmpty {
            args.append(contentsOf: ["--agent", agent])
        }
        if config.autoApprove {
            args.append("--auto")
        }
        for path in attachedFilePaths.prefix(Self.maxAttachedImagesCount) {
            if FileManager.default.fileExists(atPath: path) {
                args.append(contentsOf: ["-f", path])
            }
        }
        args.append("--")
        args.append(prompt)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: execPath)
        proc.arguments = args

        let trimmedDir = config.workingDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
        let workDir = trimmedDir.isEmpty
            ? FileManager.default.homeDirectoryForCurrentUser.path
            : (trimmedDir as NSString).expandingTildeInPath
        if FileManager.default.fileExists(atPath: workDir) {
            proc.currentDirectoryURL = URL(fileURLWithPath: workDir)
        }

        var env = ProcessInfo.processInfo.environment
        let binDir = URL(fileURLWithPath: execPath).deletingLastPathComponent().path
        let existingPath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        let extraPaths = [binDir, "/opt/homebrew/bin", "/usr/local/bin", existingPath]
        env["PATH"] = extraPaths.joined(separator: ":")
        proc.environment = env

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        proc.standardOutput = stdoutPipe
        proc.standardError = stderrPipe

        do {
            try proc.run()
        } catch {
            return AIChatMessage(
                role: .assistant,
                content: "⚠️ 启动 OpenCode 失败：\(error.localizedDescription)",
                modelBadge: "OpenCode · 启动失败"
            )
        }

        // Drain stderr concurrently so >64KB stderr output can never deadlock the subprocess
        let stderrDrainTask = Task.detached(priority: .utility) { () -> String in
            let data = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }

        final class ProcessBox: @unchecked Sendable {
            let process: Process
            init(_ process: Process) { self.process = process }
        }
        let procBox = ProcessBox(proc)

        return await withTaskCancellationHandler {
            var accumulated = ""
            var rawFallbackLines: [String] = []
            var sawJSON = false
            var lastError: String?

            do {
                for try await line in stdoutPipe.fileHandleForReading.bytes.lines {
                    if Task.isCancelled { break }
                    if let event = Self.parseOpenCodeJSONLine(line) {
                        sawJSON = true
                        if let sid = event.sessionId, !sid.isEmpty {
                            await onSessionId(sid)
                        }
                        if let err = event.errorMessage, !err.isEmpty {
                            lastError = err
                        }
                        if let text = event.textDelta, !text.isEmpty {
                            if !accumulated.isEmpty && !accumulated.hasSuffix("\n") && !text.hasPrefix("\n") {
                                accumulated += "\n"
                            }
                            accumulated += text
                            let visible = Self.visibleStreamingText(from: accumulated)
                            if !visible.isEmpty {
                                await onDelta(visible)
                            }
                        }
                    } else if !sawJSON {
                        let cleaned = line.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !cleaned.isEmpty {
                            rawFallbackLines.append(cleaned)
                        }
                    }
                }
            } catch {
                // Stream ended or cancelled
            }

            if procBox.process.isRunning {
                await Task.detached(priority: .utility) {
                    procBox.process.waitUntilExit()
                }.value
            }

            if Task.isCancelled {
                stderrDrainTask.cancel()
                return AIChatMessage(
                    role: .assistant,
                    content: accumulated.isEmpty ? "已取消本次 OpenCode 请求。" : accumulated,
                    modelBadge: "\(activeBadge) · 已取消"
                )
            }

            if let err = lastError {
                stderrDrainTask.cancel()
                return AIChatMessage(
                    role: .assistant,
                    content: "⚠️ OpenCode 返回错误：\(err)",
                    modelBadge: "\(activeBadge) · 错误"
                )
            }

            if accumulated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !rawFallbackLines.isEmpty {
                accumulated = rawFallbackLines.joined(separator: "\n")
            }

            let trimmedFull = accumulated.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedFull.isEmpty {
                let errStr = await stderrDrainTask.value
                let detail = errStr.isEmpty ? "退出码 \(procBox.process.terminationStatus)" : String(errStr.prefix(260))
                return AIChatMessage(
                    role: .assistant,
                    content: "⚠️ OpenCode 未返回文本输出：\(detail)",
                    modelBadge: "\(activeBadge) · 空响应"
                )
            }

            stderrDrainTask.cancel()
            let (cleanedContent, proposal) = Self.extractAgentProposal(from: trimmedFull)
            let finalText = cleanedContent.isEmpty ? (proposal?.title ?? trimmedFull) : cleanedContent
            return AIChatMessage(
                role: .assistant,
                content: finalText,
                modelBadge: activeBadge,
                attachedImagePaths: [],
                agentActionProposal: proposal
            )
        } onCancel: {
            if procBox.process.isRunning {
                procBox.process.terminate()
            }
        }
    }
}
