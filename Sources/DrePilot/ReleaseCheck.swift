#if SWIFT_PACKAGE
import Foundation

/// Three canonical numeric components, optionally prefixed with "v" for a release tag.
struct ReleaseVersion: Comparable, Equatable {
    let major: UInt32
    let minor: UInt32
    let patch: UInt32

    init?(_ value: String, tag: Bool = false) {
        guard value.utf8.count <= 40 else { return nil }
        let number = tag && value.hasPrefix("v") ? String(value.dropFirst()) : value
        let parts = number.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        let numbers = parts.compactMap { part -> UInt32? in
            guard !part.isEmpty, part.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }),
                  part.count == 1 || part.first != "0" else { return nil }
            return UInt32(part)
        }
        guard numbers.count == 3 else { return nil }
        major = numbers[0]
        minor = numbers[1]
        patch = numbers[2]
    }

    var description: String { "\(major).\(minor).\(patch)" }

    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }
}

enum ReleaseCheck {
    static let endpoint = URL(string: "https://api.github.com/repos/dleclere/DrePilot/releases/latest")!
    static let maximumBytes = 65_536

    enum Result: Equatable {
        case available(ReleaseVersion, URL)
        case current(ReleaseVersion)
    }

    enum Failure: Error {
        case invalidVersion, invalidResponse
    }

    private struct Release: Decodable {
        let tag_name: String
        let draft: Bool
        let prerelease: Bool
    }

    static func evaluate(_ data: Data, current: String) throws -> Result {
        guard data.count <= maximumBytes else { throw Failure.invalidResponse }
        guard let installed = ReleaseVersion(current) else { throw Failure.invalidVersion }
        let release = try JSONDecoder().decode(Release.self, from: data)
        guard !release.draft, !release.prerelease, release.tag_name.hasPrefix("v"),
              let latest = ReleaseVersion(release.tag_name, tag: true) else {
            throw Failure.invalidResponse
        }
        if latest > installed {
            // Construct the destination exclusively from the validated numeric version.
            let url = URL(string: "https://github.com/dleclere/DrePilot/releases/tag/v\(latest.description)")!
            return .available(latest, url)
        }
        return .current(installed)
    }

    static func check(current: String) async throws -> Result {
        guard ReleaseVersion(current) != nil else { throw Failure.invalidVersion }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        let session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "GET"
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url == endpoint, response.expectedContentLength <= Int64(maximumBytes) else {
            throw Failure.invalidResponse
        }
        var data = Data()
        for try await byte in bytes {
            guard data.count < maximumBytes else { throw Failure.invalidResponse }
            data.append(byte)
        }
        return try evaluate(data, current: current)
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}
#endif
