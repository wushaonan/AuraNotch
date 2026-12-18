import SwiftUI
import AppKit
import UniformTypeIdentifiers
import AuraNotchCore

public struct NotchAIChatTabView: View {
    @ObservedObject public var store: AuraNotchStore
    @State private var inputPrompt: String = ""
    @State private var isDropTargeted: Bool = false

    private let quickPrompts: [String] = [
        "📋 帮我拆解今日待办计划",
        "📝 提炼灵感写入临时速记",
        "🍅 开启 25 分钟深度专注",
        "🌐 将这段工作总结翻译为英文"
    ]

    public init(store: AuraNotchStore) {
        self.store = store
    }

    private var shortOpenCodeModelLabel: String {
        let raw = store.settings.openCode.modelOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return "默认模型" }
        return raw.split(separator: "/").last.map(String.init) ?? raw
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            // Header: Model Selector + Quick Prompt Chips + Clear
            HStack(spacing: 6) {
                Menu {
                    ForEach(AIModelPreset.allCases) { model in
                        Button {
                            store.settings.selectedAIModel = model
                        } label: {
                            HStack {
                                Text(model.displayName)
                                if store.settings.selectedAIModel == model {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 10))
                        Text(store.settings.selectedAIModel.displayName)
                            .font(.system(size: 10.5, weight: .bold))
                    }
                    .foregroundStyle(Color(hex: store.settings.selectedAIModel.badgeColorHex))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(
                        Capsule()
                            .fill(Color(hex: store.settings.selectedAIModel.badgeColorHex).opacity(0.18))
                    )
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                if store.settings.selectedAIModel == .openCodeCLI {
                    Menu {
                        Button {
                            store.settings.openCode.modelOverride = ""
                        } label: {
                            HStack {
                                Text("默认模型")
                                if store.settings.openCode.modelOverride.isEmpty {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                        if !store.groupedOpenCodeModels.isEmpty {
                            Divider()
                            ForEach(store.groupedOpenCodeModels, id: \.provider) { group in
                                Menu(group.provider) {
                                    ForEach(group.models, id: \.self) { modelId in
                                        Button {
                                            store.settings.openCode.modelOverride = modelId
                                        } label: {
                                            HStack {
                                                Text(modelId.split(separator: "/").dropFirst().joined(separator: "/"))
                                                if store.settings.openCode.modelOverride == modelId {
                                                    Image(systemName: "checkmark")
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        Divider()
                        Button("刷新模型列表") {
                            Task { await store.refreshOpenCodeModels() }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "cpu")
                                .font(.system(size: 9))
                            Text(shortOpenCodeModelLabel)
                                .font(.system(size: 9.5, weight: .semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(Capsule().fill(Color.white.opacity(0.12)))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .onAppear {
                        if store.availableOpenCodeModels.isEmpty {
                            Task { await store.refreshOpenCodeModels() }
                        }
                    }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(quickPrompts, id: \.self) { chip in
                            Button {
                                store.sendAIMessage(chip)
                            } label: {
                                Text(chip)
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.82))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(Color.white.opacity(0.07)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Spacer()

                Button {
                    store.isFloatingAICapsuleVisible.toggle()
                } label: {
                    Image(systemName: "pip.enter")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.7))
                }
                .buttonStyle(.plain)
                .help("开启/关闭 ⌥+1 桌面 AI 悬浮胶囊")

                Button {
                    store.clearAIHistory()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .buttonStyle(.plain)
                .help("清空对话记录")
            }

            // Conversation Scroll Area
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 7) {
                        ForEach(store.aiMessages) { msg in
                            messageBubble(msg)
                                .id(msg.id)
                        }
                        if store.isAIGenerating {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("\(store.settings.selectedAIModel.displayName) 正在思考…")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.65))
                            }
                            .padding(.horizontal, 8)
                        }
                    }
                }
                .onChange(of: store.aiMessages.count) { _, _ in
                    if let lastId = store.aiMessages.last?.id {
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(lastId, anchor: .bottom)
                        }
                    }
                }
                .onChange(of: store.aiMessages.last?.content.count ?? 0) { _, _ in
                    if let lastId = store.aiMessages.last?.id {
                        proxy.scrollTo(lastId, anchor: .bottom)
                    }
                }
            }

            // Attached image pills if any ("智能协作新增图片支持（需拖动图片到刘海区域）")
            if !store.pendingAIImageAttachments.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "photo.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Color(hex: "#38BDF8"))
                    ForEach(Array(store.pendingAIImageAttachments.enumerated()), id: \.offset) { _, path in
                        Text(URL(fileURLWithPath: path).lastPathComponent)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color(hex: "#38BDF8").opacity(0.25)))
                    }
                    Button("清除") {
                        store.pendingAIImageAttachments.removeAll()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color(hex: "#EF4444"))
                }
            }

            // High-Contrast Input Bar (Solves input occlusion complaint)
            HStack(spacing: 7) {
                Button {
                    pickImageForAI()
                } label: {
                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: 13))
                        .foregroundStyle(Color(hex: "#38BDF8"))
                }
                .buttonStyle(.plain)
                .help("添加或拖拽图片进刘海多模态提问")
                .onAppear {
                    if let draft = store.pendingAIDraftPrompt, !draft.isEmpty {
                        inputPrompt = draft
                        store.pendingAIDraftPrompt = nil
                    }
                }
                .onChange(of: store.pendingAIDraftPrompt) { _, newDraft in
                    if let draft = newDraft, !draft.isEmpty {
                        inputPrompt = draft
                        store.pendingAIDraftPrompt = nil
                    }
                }

                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.black.opacity(0.52))
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color(hex: "#A855F7").opacity(0.55), lineWidth: 1)

                    if inputPrompt.isEmpty {
                        Text("输入问题或拖拽图片至刘海（回车发送）…")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.48))
                            .padding(.horizontal, 9)
                            .allowsHitTesting(false)
                    }

                    TextField("", text: $inputPrompt)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .onSubmit {
                            sendInput()
                        }
                }
                .frame(height: 28)

                if store.isAIGenerating {
                    Button {
                        store.cancelAIGeneration()
                    } label: {
                        Image(systemName: "stop.circle.fill")
                            .font(.system(size: 21))
                            .foregroundStyle(Color(hex: "#EF4444"))
                    }
                    .buttonStyle(.plain)
                    .help("停止生成")
                } else {
                    Button {
                        sendInput()
                    } label: {
                        Image(systemName: "paperplane.circle.fill")
                            .font(.system(size: 21))
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [Color(hex: "#38BDF8"), Color(hex: "#A855F7")],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isDropTargeted ? Color(hex: "#A855F7").opacity(0.16) : Color.white.opacity(0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(isDropTargeted ? Color(hex: "#38BDF8") : Color.white.opacity(0.10), lineWidth: 0.9)
                )
        )
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleImageDrop(providers)
            return true
        }
    }

    private func messageBubble(_ msg: AIChatMessage) -> some View {
        VStack(alignment: msg.role == .user ? .trailing : .leading, spacing: 4) {
            HStack(spacing: 5) {
                if msg.role == .assistant {
                    Image(systemName: "cpu.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(Color(hex: "#38BDF8"))
                }
                Text(msg.modelBadge)
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(msg.role == .user ? Color(hex: "#A855F7") : Color(hex: "#38BDF8"))
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(msg.content, forType: .string)
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 9))
                        .foregroundStyle(.white.opacity(0.45))
                }
                .buttonStyle(.plain)
                .help("复制内容")
            }

            Text(LocalizedStringKey(msg.content))
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.94))
                .textSelection(.enabled)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(msg.role == .user ? Color(hex: "#A855F7").opacity(0.26) : Color.white.opacity(0.07))
                )

            // AI Agent Visual Approval Card ("新增AI Agent 可视化、代理审批功能")
            if let proposal = msg.agentActionProposal {
                HStack(spacing: 8) {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(hex: "#10B981"))

                    VStack(alignment: .leading, spacing: 1) {
                        Text(proposal.title)
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.white)
                        Text(proposal.actionType.rawValue)
                            .font(.system(size: 9))
                            .foregroundStyle(.white.opacity(0.6))
                    }

                    Spacer()

                    if proposal.isApproved == true {
                        Label("已审批执行", systemImage: "checkmark.seal.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color(hex: "#10B981"))
                    } else if proposal.isApproved == false {
                        Label("已忽略提案", systemImage: "xmark.circle.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white.opacity(0.45))
                    } else {
                        HStack(spacing: 6) {
                            Button("拒绝") {
                                store.rejectAgentProposal(messageId: msg.id)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.72))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(.white.opacity(0.10)))

                            Button("批准执行") {
                                store.approveAgentProposal(messageId: msg.id)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color(hex: "#10B981")))
                        }
                    }
                }
                .padding(8)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color(hex: "#10B981").opacity(0.13))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(Color(hex: "#10B981").opacity(0.35), lineWidth: 0.8)
                        )
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: msg.role == .user ? .trailing : .leading)
    }

    private func sendInput() {
        let trimmed = inputPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !store.pendingAIImageAttachments.isEmpty else { return }
        store.sendAIMessage(trimmed)
        inputPrompt = ""
    }

    private func pickImageForAI() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK {
            store.attachImagesForAI(urls: panel.urls)
        }
    }

    private func handleImageDrop(_ providers: [NSItemProvider]) {
        for provider in providers {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let resolvedURL: URL?
                if let data = item as? Data {
                    resolvedURL = URL(dataRepresentation: data, relativeTo: nil)
                } else if let url = item as? URL {
                    resolvedURL = url
                } else {
                    resolvedURL = nil
                }
                if let validURL = resolvedURL {
                    Task { @MainActor in
                        store.attachImagesForAI(urls: [validURL])
                    }
                }
            }
        }
    }
}
