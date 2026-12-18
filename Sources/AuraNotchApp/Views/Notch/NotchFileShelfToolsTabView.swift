import SwiftUI
import AppKit
import UniformTypeIdentifiers
import AuraNotchCore

public struct NotchFileShelfToolsTabView: View {
    private enum ShelfSubTab: String, CaseIterable {
        case files = "文件暂存"
        case clipboard = "剪贴板历史"
    }

    @ObservedObject public var store: AuraNotchStore
    @State private var isDropTargeted: Bool = false
    @State private var isAirDropTargeted: Bool = false
    @State private var activeSubTab: ShelfSubTab = .files
    @State private var clipboardSearch: String = ""
    @State private var selectedPhotoThemeIndex: Int = 0

    private let photoMoments: [(title: String, subtitle: String, gradient: [Color], symbol: String)] = [
        ("雪山极光之夜", "重温美好时刻 · 保持热爱奔赴山海", [Color(hex: "#0EA5E9"), Color(hex: "#6366F1")], "mountain.2.fill"),
        ("秋日金杏步道", "在忙碌间隙，给心灵留一片旷野", [Color(hex: "#F59E0B"), Color(hex: "#EA580C")], "leaf.fill"),
        ("赛博海湾晚霞", "每一段专注时光，都值得被温柔铭记", [Color(hex: "#EC4899"), Color(hex: "#8B5CF6")], "sun.horizon.fill")
    ]

    public init(store: AuraNotchStore) {
        self.store = store
    }

    public var body: some View {
        if store.isCameraMirrorActive {
            CameraMirrorOverlayView {
                store.isCameraMirrorActive = false
            }
        } else {
            HStack(spacing: 12) {
                // Left: File Shelf / Clipboard History switcher
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        ForEach(ShelfSubTab.allCases, id: \.self) { tab in
                            Button {
                                activeSubTab = tab
                            } label: {
                                Text(tab == .files ? "文件暂存 (\(store.fileShelfItems.count))" : "剪贴板 (\(store.clipboardHistory.count))")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(activeSubTab == tab ? .white : .white.opacity(0.6))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 3.5)
                                    .background(
                                        Capsule().fill(activeSubTab == tab ? Color(hex: "#38BDF8").opacity(0.32) : Color.white.opacity(0.08))
                                    )
                            }
                            .buttonStyle(.plain)
                        }

                        if let banner = store.shelfStatusBanner {
                            Text(banner)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(Color(hex: "#10B981"))
                                .lineLimit(1)
                        }

                        Spacer()
                    }

                    if activeSubTab == .files {
                        fileShelfContainer
                    } else {
                        clipboardHistoryContainer
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Right: Utility Mini-Pod (AirDrop Dropzone + Camera Mirror + Photo Memory Frame)
                utilityPodContainer
                    .frame(width: 215)
            }
        }
    }

    private var fileShelfContainer: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Label("拖拽文件暂存 · 转换 · 归档", systemImage: "tray.and.arrow.down.fill")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))

                Spacer()

                Button("添加文件") {
                    openFilePickerForShelf()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.white.opacity(0.12)))

                Button("打包 ZIP") {
                    store.archiveShelfToZip()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color(hex: "#6366F1").opacity(0.65)))
                .disabled(store.fileShelfItems.isEmpty)

                if !store.fileShelfItems.isEmpty {
                    Button {
                        store.clearFileShelf()
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color(hex: "#EF4444"))
                    }
                    .buttonStyle(.plain)
                    .help("清空暂存箱")
                }
            }

            if store.fileShelfItems.isEmpty {
                // Empty dropzone state
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            isDropTargeted ? Color(hex: "#38BDF8") : Color.white.opacity(0.18),
                            style: StrokeStyle(lineWidth: 1.4, dash: [5, 4])
                        )
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(isDropTargeted ? Color(hex: "#38BDF8").opacity(0.14) : Color.black.opacity(0.28))
                        )

                    VStack(spacing: 6) {
                        Image(systemName: "arrow.down.doc.fill")
                            .font(.system(size: 24))
                            .foregroundStyle(Color(hex: "#38BDF8"))
                        Text("拖拽任意文档、图片或压缩包到此区域暂存中转")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.88))
                        HStack(spacing: 8) {
                            Text("支持拖出至任意应用 · 隔空投送 · 图片格式转换与压缩")
                                .font(.system(size: 9.5))
                                .foregroundStyle(.white.opacity(0.52))
                            Button("生成示例图片测试转换") {
                                createSampleImageInShelf()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(Color(hex: "#38BDF8"))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(Capsule().fill(Color(hex: "#38BDF8").opacity(0.16)))
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(store.fileShelfItems) { item in
                            shelfItemRow(item)
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.8)
                )
        )
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDroppedProviders(providers)
            return true
        }
    }

    private func shelfItemRow(_ item: FileShelfItem) -> some View {
        HStack(spacing: 8) {
            Image(nsImage: WorkspaceIconCache.shared.icon(forFile: item.filePath))
                .resizable()
                .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.fileName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                Text("\(item.isDirectory ? "文件夹" : item.fileExtension.uppercased()) · \(item.formattedSize)")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.white.opacity(0.55))
            }

            Spacer()

            if item.isImage {
                Menu {
                    ForEach(ImageConvertFormat.allCases) { fmt in
                        Button("转换为 \(fmt.rawValue)") {
                            store.convertShelfImage(item, to: fmt)
                        }
                    }
                } label: {
                    Text("格式转换/压缩")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(Color(hex: "#10B981"))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(Color(hex: "#10B981").opacity(0.18)))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            Button {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.filePath)])
            } label: {
                Image(systemName: "folder")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.75))
            }
            .buttonStyle(.plain)
            .help("在访达中显示")

            Button {
                NSWorkspace.shared.open(URL(fileURLWithPath: item.filePath))
            } label: {
                Image(systemName: "eye")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.75))
            }
            .buttonStyle(.plain)
            .help("打开预览")

            Button {
                store.sendFilesViaAirDrop(urls: [URL(fileURLWithPath: item.filePath)])
            } label: {
                Image(systemName: "airplayaudio")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(hex: "#38BDF8"))
            }
            .buttonStyle(.plain)
            .help("通过 AirDrop 隔空投送此文件")

            Button {
                store.removeShelfItem(item.id)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.45))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))
        .onDrag {
            NSItemProvider(object: URL(fileURLWithPath: item.filePath) as NSURL)
        }
    }

    private var utilityPodContainer: some View {
        let moment = photoMoments[selectedPhotoThemeIndex % photoMoments.count]

        return VStack(spacing: 8) {
            // 0. Native AirDrop Drop Zone
            Button {
                let urls = store.fileShelfItems.map { URL(fileURLWithPath: $0.filePath) }
                if urls.isEmpty {
                    openFilePickerForAirDrop()
                } else {
                    store.sendFilesViaAirDrop(urls: urls)
                }
            } label: {
                HStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(Color(hex: "#38BDF8").opacity(isAirDropTargeted ? 0.45 : 0.22))
                            .frame(width: 28, height: 28)
                        Image(systemName: "dot.radiowaves.left.and.right")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Color(hex: "#38BDF8"))
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(isAirDropTargeted ? "松手立即 AirDrop 投送" : "AirDrop 隔空投送")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                        Text(store.fileShelfItems.isEmpty ? "点击选文件投送，或直接拖入" : "点击投送暂存箱 (\(store.fileShelfItems.count) 项) 或拖入")
                            .font(.system(size: 9))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    Spacer()
                }
                .padding(7)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(isAirDropTargeted ? Color(hex: "#38BDF8").opacity(0.22) : Color.white.opacity(0.07))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(isAirDropTargeted ? Color(hex: "#38BDF8") : Color.white.opacity(0.08), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        )
                )
            }
            .buttonStyle(.plain)
            .onDrop(of: [.fileURL], isTargeted: $isAirDropTargeted) { providers in
                handleAirDropProviders(providers)
                return true
            }

            // 1. Camera Vanity Mirror Trigger Button
            Button {
                store.isCameraMirrorActive = true
            } label: {
                HStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(Color(hex: "#EC4899").opacity(0.25))
                            .frame(width: 30, height: 30)
                        Image(systemName: "camera.aperture")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Color(hex: "#EC4899"))
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text("前置摄像头美妆镜")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                        Text("环形柔光补光 · 一键开启")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white.opacity(0.45))
                }
                .padding(8)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(0.07))
                )
            }
            .buttonStyle(.plain)

            // 2. Photo Memory Frame ("可随时浏览照片，重温美好时刻")
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: moment.gradient,
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                Image(systemName: moment.symbol)
                    .font(.system(size: 46))
                    .foregroundStyle(.white.opacity(0.22))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(10)

                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("📸 灵动相册 · \(moment.title)")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.white)
                        Spacer()
                        Button {
                            selectedPhotoThemeIndex = (selectedPhotoThemeIndex + 1) % photoMoments.count
                        } label: {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white.opacity(0.85))
                        }
                        .buttonStyle(.plain)
                        .help("切换相册回忆卡片")
                    }
                    Text(moment.subtitle)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1)
                }
                .padding(9)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var clipboardHistoryContainer: some View {
        let query = clipboardSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = store.clipboardHistory.filter { item in
            query.isEmpty || item.text.lowercased().contains(query)
        }

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                TextField("搜索剪贴板历史…", text: $clipboardSearch)
                    .textFieldStyle(.plain)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.08)))

                if !store.clipboardHistory.isEmpty {
                    Button("清空") {
                        store.clearClipboardHistory()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color(hex: "#EF4444"))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(Capsule().fill(Color(hex: "#EF4444").opacity(0.16)))
                    .help("清空未置顶记录（保留置顶项）")
                }
            }

            if filtered.isEmpty {
                VStack(spacing: 4) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 20))
                        .foregroundStyle(Color(hex: "#38BDF8").opacity(0.75))
                    Text(query.isEmpty ? "复制文字后自动记录（自动跳过密码管理器）" : "未找到匹配的剪贴板记录")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(filtered) { item in
                            HStack(spacing: 6) {
                                Button {
                                    store.copyClipboardItem(item)
                                } label: {
                                    Text(item.text.replacingOccurrences(of: "\n", with: " "))
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.92))
                                        .lineLimit(1)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                                .help("点击复制纯文本")

                                Button {
                                    store.togglePinClipboardItem(item.id)
                                } label: {
                                    Image(systemName: item.isPinned ? "pin.fill" : "pin")
                                        .font(.system(size: 10))
                                        .foregroundStyle(item.isPinned ? Color(hex: "#F59E0B") : .white.opacity(0.45))
                                }
                                .buttonStyle(.plain)
                                .help(item.isPinned ? "取消置顶" : "置顶保留")

                                Button {
                                    store.sendClipboardItemToAI(item)
                                } label: {
                                    Image(systemName: "sparkles")
                                        .font(.system(size: 10))
                                        .foregroundStyle(Color(hex: "#A855F7"))
                                }
                                .buttonStyle(.plain)
                                .help("发给 AI 协作处理")

                                Button {
                                    store.deleteClipboardItem(item.id)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundStyle(.white.opacity(0.4))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(item.isPinned ? 0.09 : 0.05)))
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.8)
                )
        )
    }

    private func handleAirDropProviders(_ providers: [NSItemProvider]) {
        guard !providers.isEmpty else { return }
        let group = DispatchGroup()
        let collector = AirDropURLCollector()
        for provider in providers {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                var resolvedURL: URL?
                if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                    resolvedURL = url
                } else if let url = item as? URL {
                    resolvedURL = url
                }
                if let validURL = resolvedURL {
                    collector.append(validURL)
                }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            let urls = collector.allURLs()
            if !urls.isEmpty {
                Task { @MainActor in
                    store.sendFilesViaAirDrop(urls: urls)
                }
            }
        }
    }

    private func openFilePickerForAirDrop() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.prompt = "AirDrop 投送"
        panel.message = "选择要通过 AirDrop 隔空投送的文件或文件夹"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            store.sendFilesViaAirDrop(urls: panel.urls)
        }
    }

    private func openFilePickerForShelf() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            store.addFilesToShelf(urls: panel.urls)
        }
    }

    private func handleDroppedProviders(_ providers: [NSItemProvider]) {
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
                        store.addFilesToShelf(urls: [validURL])
                    }
                }
            }
        }
    }

    private func createSampleImageInShelf() {
        let size = NSSize(width: 320, height: 200)
        let img = NSImage(size: size)
        img.lockFocus()
        NSColor.systemIndigo.setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: size)).fill()
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.boldSystemFont(ofSize: 22),
            .foregroundColor: NSColor.white
        ]
        ("AuraNotch Sample Card" as NSString).draw(at: NSPoint(x: 45, y: 90), withAttributes: attrs)
        img.unlockFocus()

        if let tiff = img.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("AuraNotch_灵感卡片.png")
            try? png.write(to: tempURL)
            store.addFilesToShelf(urls: [tempURL])
        }
    }
}

private final class AirDropURLCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var urls: [URL] = []

    func append(_ url: URL) {
        lock.lock()
        urls.append(url)
        lock.unlock()
    }

    func allURLs() -> [URL] {
        lock.lock()
        defer { lock.unlock() }
        return urls
    }
}
