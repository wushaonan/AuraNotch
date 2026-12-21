import SwiftUI
import AuraNotchCore

public struct FloatingAICapsuleView: View {
    @ObservedObject public var store: AuraNotchStore
    @State private var queryText: String = ""
    @FocusState private var isInputFocused: Bool

    public init(store: AuraNotchStore) {
        self.store = store
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color(hex: "#38BDF8"), Color(hex: "#A855F7")],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 28, height: 28)
                    Image(systemName: "sparkles")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                }

                TextField("向 \(store.settings.selectedAIModel.displayName) 提问、拆解待办或总结文本…", text: $queryText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.white)
                    .focused($isInputFocused)
                    .onSubmit {
                        submitQuery()
                    }
                    .onAppear {
                        DispatchQueue.main.async {
                            isInputFocused = true
                        }
                    }
                    .onExitCommand {
                        store.isFloatingAICapsuleVisible = false
                    }

                Menu {
                    ForEach(AIModelPreset.allCases) { model in
                        Button(model.displayName) {
                            store.settings.selectedAIModel = model
                        }
                    }
                } label: {
                    Text(store.settings.selectedAIModel.displayName)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color(hex: store.settings.selectedAIModel.badgeColorHex))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(Color.white.opacity(0.10))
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
                        Text(store.settings.openCode.modelOverride.isEmpty
                             ? "默认模型"
                             : String(store.settings.openCode.modelOverride.split(separator: "/").last ?? Substring(store.settings.openCode.modelOverride)))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.9))
                            .lineLimit(1)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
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

                Button {
                    submitQuery()
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(Color(hex: "#38BDF8"))
                }
                .buttonStyle(.plain)

                Button {
                    store.isFloatingAICapsuleVisible = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.white.opacity(0.5))
                }
                .buttonStyle(.plain)
            }

            if let latestReply = store.aiMessages.last(where: { $0.role == .assistant }) {
                Divider().background(Color.white.opacity(0.12))
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        if store.isAIGenerating {
                            ProgressView()
                                .controlSize(.mini)
                        }
                        Text(latestReply.modelBadge)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color(hex: "#38BDF8"))
                        Spacer()
                        if store.isAIGenerating {
                            Button("停止") {
                                store.cancelAIGeneration()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color(hex: "#EF4444"))
                        }
                        Button("在刘海岛内展开完整会话 →") {
                            store.activeNotchTab = .aiChat
                            store.expandIsland()
                            store.isFloatingAICapsuleVisible = false
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                    }
                    Text(LocalizedStringKey(latestReply.content))
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.88))
                        .lineLimit(3)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            ZStack {
                VisualEffectBlurView(material: .hudWindow, blendingMode: .behindWindow)
                Color.black.opacity(0.84)
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color(hex: "#38BDF8").opacity(0.6), Color(hex: "#A855F7").opacity(0.4)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.2
                    )
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        )
        .shadow(color: .black.opacity(0.45), radius: 14, x: 0, y: 6)
        .padding(14)
    }

    private func submitQuery() {
        let trimmed = queryText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.sendAIMessage(trimmed)
        queryText = ""
    }
}
