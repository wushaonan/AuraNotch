import Foundation

/// Metadata for the latest published GitHub Release of AuraNotch.
public struct AppReleaseInfo: Equatable, Sendable {
    public let tagName: String
    public let version: String
    public let releaseName: String
    public let htmlURL: URL
    public let dmgDownloadURL: URL?
    public let notesSnippet: String
    public let publishedAt: String

    public init(
        tagName: String,
        version: String,
        releaseName: String,
        htmlURL: URL,
        dmgDownloadURL: URL? = nil,
        notesSnippet: String = "",
        publishedAt: String = ""
    ) {
        self.tagName = tagName
        self.version = version
        self.releaseName = releaseName
        self.htmlURL = htmlURL
        self.dmgDownloadURL = dmgDownloadURL
        self.notesSnippet = notesSnippet
        self.publishedAt = publishedAt
    }
}

/// Zero-dependency GitHub Releases update checker with strict SemVer comparison.
public struct UpdateCheckService: Sendable {
    public static let defaultLatestReleaseURL = URL(string: "https://api.github.com/repos/wushaonan/AuraNotch/releases/latest")!
    public static let defaultReleasesPageURL = URL(string: "https://github.com/wushaonan/AuraNotch/releases/latest")!
    public static let fallbackAppVersion = "1.2.2"

    public init() {}

    /// Reads the running bundle's `CFBundleShortVersionString`, falling back cleanly in SwiftPM CLI/test contexts.
    public static func currentAppVersion(bundle: Bundle = .main) -> String {
        if let shortVersion = bundle.infoDictionary?["CFBundleShortVersionString"] as? String {
            let cleaned = normalizeVersion(shortVersion)
            if !cleaned.isEmpty {
                return cleaned
            }
        }
        return fallbackAppVersion
    }

    /// Strips a leading `v`/`V` prefix and whitespace from version tags such as `v1.2.0`.
    public static func normalizeVersion(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        return trimmed
    }

    /// Returns true if `remote` represents a strictly newer semantic version than `current`.
    /// Handles `v` prefixes, differing segment counts (`1.2` vs `1.2.1`), and prerelease suffixes (`1.2.0-beta.1` < `1.2.0`).
    public static func isNewerVersion(_ remote: String, than current: String) -> Bool {
        let parsedRemote = parseSemVer(remote)
        let parsedCurrent = parseSemVer(current)
        guard !parsedRemote.numbers.isEmpty, !parsedCurrent.numbers.isEmpty else {
            return false
        }

        let maxCount = max(parsedRemote.numbers.count, parsedCurrent.numbers.count)
        for idx in 0..<maxCount {
            let r = idx < parsedRemote.numbers.count ? parsedRemote.numbers[idx] : 0
            let c = idx < parsedCurrent.numbers.count ? parsedCurrent.numbers[idx] : 0
            if r != c {
                return r > c
            }
        }

        // Same numeric tuple: a stable release is newer than a prerelease of the same version.
        if parsedCurrent.isPrerelease && !parsedRemote.isPrerelease {
            return true
        }
        return false
    }

    private static func parseSemVer(_ raw: String) -> (numbers: [Int], isPrerelease: Bool) {
        let normalized = normalizeVersion(raw)
        let withoutBuild = normalized.split(separator: "+", maxSplits: 1).first.map(String.init) ?? normalized
        let parts = withoutBuild.split(separator: "-", maxSplits: 1)
        let core = parts.first.map(String.init) ?? ""
        let isPrerelease = parts.count > 1

        let numbers = core.split(separator: ".").compactMap { Int($0) }
        guard !numbers.isEmpty, numbers.count == core.split(separator: ".").count else {
            return ([], isPrerelease)
        }
        return (numbers, isPrerelease)
    }

    /// Parses GitHub `/releases/latest` JSON payload while rejecting drafts, prereleases, and non-HTTPS URLs.
    public static func parseGitHubReleaseJSON(_ data: Data) -> AppReleaseInfo? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        if (json["draft"] as? Bool) == true || (json["prerelease"] as? Bool) == true {
            return nil
        }

        guard let tagName = (json["tag_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !tagName.isEmpty,
              let htmlURLString = json["html_url"] as? String,
              let htmlURL = URL(string: htmlURLString),
              htmlURL.scheme?.lowercased() == "https",
              let host = htmlURL.host?.lowercased(),
              host == "github.com" || host.hasSuffix(".github.com") else {
            return nil
        }

        let version = normalizeVersion(tagName)
        guard !parseSemVer(version).numbers.isEmpty else { return nil }

        let releaseName = ((json["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? "AuraNotch \(tagName)"
        let publishedAt = (json["published_at"] as? String) ?? ""
        let rawBody = (json["body"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let notesSnippet = String(rawBody.prefix(240))

        var dmgURL: URL? = nil
        if let assets = json["assets"] as? [[String: Any]] {
            for asset in assets {
                if let name = asset["name"] as? String,
                   name.lowercased().hasSuffix(".dmg"),
                   let dlStr = asset["browser_download_url"] as? String,
                   let dlURL = URL(string: dlStr),
                   dlURL.scheme?.lowercased() == "https" {
                    dmgURL = dlURL
                    break
                }
            }
        }

        return AppReleaseInfo(
            tagName: tagName,
            version: version,
            releaseName: releaseName,
            htmlURL: htmlURL,
            dmgDownloadURL: dmgURL,
            notesSnippet: notesSnippet,
            publishedAt: publishedAt
        )
    }

    public func fetchLatestRelease(endpoint: URL = UpdateCheckService.defaultLatestReleaseURL) async -> AppReleaseInfo? {
        var req = URLRequest(url: endpoint)
        req.timeoutInterval = 8.0
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("AuraNotch/\(Self.currentAppVersion()) (https://github.com/wushaonan/AuraNotch)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return nil
            }
            return Self.parseGitHubReleaseJSON(data)
        } catch {
            return nil
        }
    }
}
