import Foundation
import AppKit

public enum ImageConvertFormat: String, CaseIterable, Identifiable, Sendable {
    case jpegCompressed = "JPEG (高压缩比 75%)"
    case pngLossless = "PNG (无损透明)"
    case tiffArchive = "TIFF (印刷归档)"

    public var id: String { rawValue }

    public var fileExtension: String {
        switch self {
        case .jpegCompressed: return "jpg"
        case .pngLossless: return "png"
        case .tiffArchive: return "tiff"
        }
    }
}

public struct FileShelfService: Sendable {
    public init() {}

    public static func makeShelfItem(from url: URL) -> FileShelfItem? {
        let fm = FileManager.default
        let path = url.path
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDir) else { return nil }

        let isDirectory = isDir.boolValue && !path.lowercased().hasSuffix(".app")
        let size: Int64
        if isDir.boolValue {
            size = computeDirectorySize(at: url, maxEntries: 500)
        } else {
            let attrs = try? fm.attributesOfItem(atPath: path)
            size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        }

        let ext: String
        if isDirectory {
            ext = "folder"
        } else if url.pathExtension.isEmpty {
            ext = "file"
        } else {
            ext = url.pathExtension.lowercased()
        }

        return FileShelfItem(
            filePath: path,
            fileName: url.lastPathComponent,
            fileExtension: ext,
            fileSizeBytes: size,
            isDirectory: isDirectory
        )
    }

    private static func computeDirectorySize(at directoryURL: URL, maxEntries: Int) -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: directoryURL,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: Int64 = 0
        var count = 0
        for case let fileURL as URL in enumerator {
            if let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
               values.isRegularFile == true,
               let fileSize = values.fileSize {
                total += Int64(fileSize)
            }
            count += 1
            if count >= maxEntries { break }
        }
        return total
    }

    /// Converts an image file in the File Shelf to a target format/compression and returns the newly created `FileShelfItem`.
    public static func convertImageItem(_ item: FileShelfItem, to format: ImageConvertFormat, outputDirectory: URL? = nil) -> FileShelfItem? {
        guard !item.isDirectory else { return nil }
        let sourceURL = URL(fileURLWithPath: item.filePath)
        guard let image = NSImage(contentsOf: sourceURL),
              let tiffData = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData) else {
            return nil
        }

        let outData: Data?
        switch format {
        case .jpegCompressed:
            outData = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.75])
        case .pngLossless:
            outData = bitmap.representation(using: .png, properties: [:])
        case .tiffArchive:
            outData = bitmap.representation(using: .tiff, properties: [:])
        }

        guard let validData = outData else { return nil }

        let targetDir = outputDirectory ?? FileManager.default.temporaryDirectory.appendingPathComponent("AuraNotchShelfConverted", isDirectory: true)
        try? FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)

        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        var destURL = targetDir.appendingPathComponent("\(baseName)_auranotch.\(format.fileExtension)")
        if FileManager.default.fileExists(atPath: destURL.path) {
            var suffix = 2
            while FileManager.default.fileExists(atPath: destURL.path) {
                destURL = targetDir.appendingPathComponent("\(baseName)_auranotch_\(suffix).\(format.fileExtension)")
                suffix += 1
            }
        }
        do {
            try validData.write(to: destURL, options: .atomic)
            return makeShelfItem(from: destURL)
        } catch {
            return nil
        }
    }

    /// Compresses multiple shelf items into a single `.zip` archive using macOS native `/usr/bin/ditto`.
    /// Preserves all files even when multiple items from different folders share the same filename.
    public static func compressItemsToZip(_ items: [FileShelfItem], outputDirectory: URL? = nil) -> FileShelfItem? {
        let validItems = items.filter { FileManager.default.fileExists(atPath: $0.filePath) }
        guard !validItems.isEmpty else { return nil }

        let fm = FileManager.default
        let stagingDir = fm.temporaryDirectory.appendingPathComponent("AuraNotchZipStaging_\(UUID().uuidString.prefix(8))", isDirectory: true)
        let targetDir = outputDirectory ?? fm.temporaryDirectory.appendingPathComponent("AuraNotchShelfArchives", isDirectory: true)

        do {
            try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: stagingDir) }
            try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)

            var usedNames = Set<String>()
            for item in validItems {
                let srcURL = URL(fileURLWithPath: item.filePath)
                let candidateName = uniqueStagingFileName(for: srcURL, usedNames: &usedNames)
                let dstURL = stagingDir.appendingPathComponent(candidateName)
                try fm.copyItem(at: srcURL, to: dstURL)
            }

            let timestamp = Int(Date().timeIntervalSince1970)
            let zipURL = targetDir.appendingPathComponent("AuraNotch_暂存归档_\(timestamp)_\(UUID().uuidString.prefix(4)).zip")

            var archiveSuccess = false
            let coordinator = NSFileCoordinator()
            var coordError: NSError?
            coordinator.coordinate(readingItemAt: stagingDir, options: .forUploading, error: &coordError) { tempZip in
                do {
                    if fm.fileExists(atPath: zipURL.path) {
                        try fm.removeItem(at: zipURL)
                    }
                    try fm.copyItem(at: tempZip, to: zipURL)
                    archiveSuccess = true
                } catch {
                    archiveSuccess = false
                }
            }

            if !archiveSuccess {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                proc.arguments = ["-c", "-k", "--sequesterRsrc", stagingDir.path, zipURL.path]
                do {
                    try proc.run()
                    proc.waitUntilExit()
                    archiveSuccess = (proc.terminationStatus == 0)
                } catch {
                    archiveSuccess = false
                }
            }

            try? fm.removeItem(at: stagingDir)

            if archiveSuccess && fm.fileExists(atPath: zipURL.path) {
                return makeShelfItem(from: zipURL)
            }
        } catch {
            try? fm.removeItem(at: stagingDir)
        }
        return nil
    }

    private static func uniqueStagingFileName(for url: URL, usedNames: inout Set<String>) -> String {
        let rawName = url.lastPathComponent
        let rawLower = rawName.lowercased()
        if !usedNames.contains(rawLower) {
            usedNames.insert(rawLower)
            return rawName
        }
        let ext = url.pathExtension
        let stem = url.deletingPathExtension().lastPathComponent
        var counter = 2
        while true {
            let candidate = ext.isEmpty ? "\(stem)_\(counter)" : "\(stem)_\(counter).\(ext)"
            let candidateLower = candidate.lowercased()
            if !usedNames.contains(candidateLower) {
                usedNames.insert(candidateLower)
                return candidate
            }
            counter += 1
        }
    }

    public struct CleanupReport: Equatable, Sendable {
        public let removedFileCount: Int
        public let freedBytes: Int64

        public var formattedFreedSize: String {
            ByteCountFormatter.string(fromByteCount: freedBytes, countStyle: .file)
        }
    }

    /// Safely cleans ONLY AuraNotch's own temporary artifacts (converted images, zip archives, orphaned staging dirs,
    /// sample card, and old corrupted JSON backups). Never touches third-party caches or active shelf items.
    public static func cleanupTemporaryArtifacts(
        olderThanDays: Int = 7,
        activeShelfPaths: Set<String> = [],
        tempDirectory: URL = FileManager.default.temporaryDirectory,
        appSupportDirectory: URL? = nil,
        now: Date = Date()
    ) -> CleanupReport {
        let fm = FileManager.default
        let cutoff = olderThanDays > 0
            ? now.addingTimeInterval(-Double(olderThanDays) * 86_400.0)
            : Date.distantFuture
        let normalizedActive = Set(activeShelfPaths.map { URL(fileURLWithPath: $0).standardizedFileURL.path })

        var removedCount = 0
        var freedBytes: Int64 = 0

        func removeIfEligible(_ url: URL) {
            let stdPath = url.standardizedFileURL.path
            guard !normalizedActive.contains(stdPath), fm.fileExists(atPath: stdPath) else { return }
            if olderThanDays > 0,
               let attrs = try? fm.attributesOfItem(atPath: stdPath),
               let modDate = attrs[.modificationDate] as? Date,
               modDate > cutoff {
                return
            }
            let size = directoryOrFileSize(at: url, fm: fm)
            if (try? fm.removeItem(at: url)) != nil {
                removedCount += 1
                freedBytes += size
            }
        }

        // 1. AuraNotch temp subfolders: converted images & zip archives
        for folderName in ["AuraNotchShelfArchives", "AuraNotchShelfConverted"] {
            let dir = tempDirectory.appendingPathComponent(folderName, isDirectory: true)
            if let children = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) {
                for child in children {
                    removeIfEligible(child)
                }
            }
        }

        // 2. Orphaned zip staging dirs, scrolling screenshot PNGs & sample card inside tempDirectory
        if let tempEntries = try? fm.contentsOfDirectory(at: tempDirectory, includingPropertiesForKeys: [.contentModificationDateKey], options: []) {
            for entry in tempEntries {
                let name = entry.lastPathComponent
                if name.hasPrefix("AuraNotchZipStaging_")
                    || name.hasPrefix("AuraNotch_ScrollShot_")
                    || name == "AuraNotch_灵感卡片.png" {
                    removeIfEligible(entry)
                }
            }
        }

        // 3. Old corrupted state backups in Application Support/AuraNotch
        if let supportDir = appSupportDirectory,
           let entries = try? fm.contentsOfDirectory(at: supportDir, includingPropertiesForKeys: [.contentModificationDateKey], options: []) {
            for entry in entries {
                let name = entry.lastPathComponent
                if name.hasPrefix("auranotch_state_v1.corrupted_") && name.hasSuffix(".json") {
                    removeIfEligible(entry)
                }
            }
        }

        return CleanupReport(removedFileCount: removedCount, freedBytes: freedBytes)
    }

    private static func directoryOrFileSize(at url: URL, fm: FileManager) -> Int64 {
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue {
            return (try? fm.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
        }
        var total: Int64 = 0
        if let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey], options: []) {
            for case let fileURL as URL in enumerator {
                if let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) {
                    total += Int64(size)
                }
            }
        }
        return total
    }
}
