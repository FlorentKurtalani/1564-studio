import Foundation

public enum UpdateCheckResult: Equatable, Sendable {
    case upToDate(currentVersion: String)
    case updateAvailable(version: String, releaseNotes: String, downloadURL: URL, releasePageURL: URL)
    case failed(String)
}

/// Zero-dependency, privacy-first GitHub Releases update checker.
/// Never initiates automatic or background network requests; only runs when explicitly triggered by the user.
public enum UpdateChecker {
    public static let githubRepo = "florentkurtalani/1564-studio"

    public static var latestReleaseEndpoint: URL {
        URL(string: "https://api.github.com/repos/\(githubRepo)/releases/latest")!
    }

    public static var currentAppVersion: String {
        if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
           !version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return cleanVersionString(version)
        }
        return "3.1.0"
    }

    public static func cleanVersionString(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        return trimmed
    }

    public static func parseVersion(_ raw: String) -> [Int]? {
        let stripped = cleanVersionString(raw)
        guard !stripped.isEmpty else { return nil }
        let core = stripped
            .split(whereSeparator: { $0 == "-" || $0 == "+" })
            .first
            .map(String.init) ?? ""
        guard !core.isEmpty else { return nil }
        let parts = core.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return nil }
        var numbers: [Int] = []
        numbers.reserveCapacity(parts.count)
        for part in parts {
            guard !part.isEmpty, part.allSatisfy(\.isASCII), part.allSatisfy(\.isNumber),
                  let value = Int(part), value >= 0 else {
                return nil
            }
            numbers.append(value)
        }
        return numbers
    }

    public static func isNewer(remote: String, current: String) -> Bool {
        guard let remoteParts = parseVersion(remote),
              let currentParts = parseVersion(current) else {
            return false
        }
        let count = max(remoteParts.count, currentParts.count)
        for index in 0..<count {
            let r = index < remoteParts.count ? remoteParts[index] : 0
            let c = index < currentParts.count ? currentParts[index] : 0
            if r != c {
                return r > c
            }
        }
        return false
    }

    private struct GitHubReleasePayload: Decodable {
        struct Asset: Decodable {
            let name: String
            let browserDownloadURL: String

            enum CodingKeys: String, CodingKey {
                case name
                case browserDownloadURL = "browser_download_url"
            }
        }

        let tagName: String
        let body: String?
        let htmlURL: String
        let assets: [Asset]?

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case body
            case htmlURL = "html_url"
            case assets
        }
    }

    private static func safeHTTPSURL(_ raw: String) -> URL? {
        guard let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "https",
              url.host != nil else {
            return nil
        }
        return url
    }

    public static func parseReleaseResponse(
        data: Data,
        currentVersion: String,
        language: AppLanguage = .current
    ) -> UpdateCheckResult {
        guard let payload = try? JSONDecoder().decode(GitHubReleasePayload.self, from: data),
              parseVersion(payload.tagName) != nil,
              let releasePageURL = safeHTTPSURL(payload.htmlURL) else {
            return .failed(AppStrings.updateOfflineMessage(language))
        }

        let cleanCurrent = cleanVersionString(currentVersion)
        let cleanRemote = cleanVersionString(payload.tagName)

        guard isNewer(remote: payload.tagName, current: currentVersion) else {
            return .upToDate(currentVersion: cleanCurrent)
        }

        let assets = payload.assets ?? []
        let dmgURL = assets.first(where: { $0.name.lowercased().hasSuffix(".dmg") })
            .flatMap { safeHTTPSURL($0.browserDownloadURL) }
        let zipURL = assets.first(where: { $0.name.lowercased().hasSuffix(".zip") })
            .flatMap { safeHTTPSURL($0.browserDownloadURL) }
        let downloadURL = dmgURL ?? zipURL ?? releasePageURL

        let trimmedNotes = (payload.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return .updateAvailable(
            version: cleanRemote,
            releaseNotes: trimmedNotes,
            downloadURL: downloadURL,
            releasePageURL: releasePageURL
        )
    }

    public static func checkForUpdates(
        currentVersion: String = currentAppVersion,
        language: AppLanguage = .current,
        session: URLSession = .shared,
        completion: @escaping @Sendable (UpdateCheckResult) -> Void
    ) {
        var request = URLRequest(
            url: latestReleaseEndpoint,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 10
        )
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("1564-Studio/\(cleanVersionString(currentVersion))", forHTTPHeaderField: "User-Agent")

        let task = session.dataTask(with: request) { data, response, error in
            let result: UpdateCheckResult
            if error != nil {
                result = .failed(AppStrings.updateOfflineMessage(language))
            } else if let http = response as? HTTPURLResponse {
                if http.statusCode == 200, let data {
                    result = parseReleaseResponse(data: data, currentVersion: currentVersion, language: language)
                } else if http.statusCode == 404 {
                    result = .failed(AppStrings.updateNoReleaseMessage(language))
                } else {
                    result = .failed(AppStrings.updateOfflineMessage(language))
                }
            } else {
                result = .failed(AppStrings.updateOfflineMessage(language))
            }
            DispatchQueue.main.async {
                completion(result)
            }
        }
        task.resume()
    }
}
