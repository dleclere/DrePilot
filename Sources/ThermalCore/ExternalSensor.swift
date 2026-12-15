import Foundation
import CoreFoundation

/// Reads a temperature from a user-selected JSON file or a configured JSON endpoint.
/// All returned values are Celsius.
public struct ExternalSensor {
    private let source: Source
    private let token: String

    private enum Source {
        case file(URL)
        case endpoint(URL)
    }

    public init(source: String, token: String = "", pickedFile: URL? = nil) throws {
        guard !source.isEmpty, source.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else {
            throw ExternalSensorError.invalidSource
        }

        let candidate: URL?
        if let parsed = URL(string: source), let scheme = parsed.scheme?.lowercased() {
            if scheme == "file" {
                candidate = parsed
            } else if scheme == "https" || scheme == "http" {
                candidate = parsed
            } else {
                candidate = nil
            }
        } else {
            candidate = URL(fileURLWithPath: source)
        }

        guard let url = candidate else { throw ExternalSensorError.invalidSource }
        let selected: Source
        if url.isFileURL {
            guard token.isEmpty, url.host == nil || url.host == "" || url.host == "localhost" else {
                throw ExternalSensorError.invalidSource
            }
            // NSOpenPanel can attach sandbox access to the URL itself. Use it only
            // while the user has left the selected location unchanged.
            if let pickedFile, pickedFile.isFileURL, source == pickedFile.absoluteString {
                selected = .file(pickedFile)
            } else {
                selected = .file(url)
            }
        } else {
            guard let scheme = url.scheme?.lowercased(),
                  let host = url.host, !host.isEmpty,
                  url.user == nil, url.password == nil,
                  url.fragment == nil,
                  scheme == "https" || (scheme == "http" && Self.isLoopback(host)) else {
                throw ExternalSensorError.invalidSource
            }
            guard token.isEmpty || Self.isSafeBearer(token) else { throw ExternalSensorError.invalidSource }
            guard token.isEmpty || scheme == "https" || Self.isLoopback(host) else {
                throw ExternalSensorError.invalidSource
            }
            selected = .endpoint(url)
        }

        self.source = selected
        self.token = token
    }

    /// Fetches the selected source without following redirects or using ambient credentials.
    public func read() async throws -> Double {
        switch source {
        case .file(let url):
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let info = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                guard info.isRegularFile == true, let size = info.fileSize, size <= 1_048_576 else {
                    throw ExternalSensorError.badData
                }
                return try Self.decode(Data(contentsOf: url))
            }
            catch let error as ExternalSensorError { throw error }
            catch { throw ExternalSensorError.unavailable }
        case .endpoint(let url):
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.setValue("application/json, text/plain;q=0.8", forHTTPHeaderField: "Accept")
            if !token.isEmpty { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }

            let config = URLSessionConfiguration.ephemeral
            config.urlCache = nil
            config.httpCookieStorage = nil
            config.httpCookieAcceptPolicy = .never
            config.urlCredentialStorage = nil
            config.timeoutIntervalForRequest = 12
            config.timeoutIntervalForResource = 18
            let session = URLSession(configuration: config)
            defer { session.invalidateAndCancel() }

            do {
                let (data, response) = try await session.data(for: request, delegate: NoRedirects())
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                    throw ExternalSensorError.unavailable
                }
                return try Self.decode(data)
            } catch let error as ExternalSensorError {
                throw error
            } catch {
                throw ExternalSensorError.unavailable
            }
        }
    }

    /// Decodes simple JSON temperatures, Home Assistant sensor states, or plain text.
    public static func decode(_ data: Data, now: Date = Date()) throws -> Double {
        guard data.count <= 1_048_576 else { throw ExternalSensorError.badData }
        if let object = try? JSONSerialization.jsonObject(with: data),
           let root = object as? [String: Any] {
            let attributes = root["attributes"] as? [String: Any] ?? [:]
            let value: Any
            if let temperature = root["temperature"] {
                value = temperature
            } else if let state = root["state"] {
                value = state
            } else {
                throw ExternalSensorError.badData
            }

            let unit = (root["unit"] as? String)
                ?? (root["unit_of_measurement"] as? String)
                ?? (attributes["unit_of_measurement"] as? String)
                ?? (attributes["unit"] as? String)
            let timestamp = root["timestamp"] ?? root["last_updated"] ?? root["last_changed"]
                ?? attributes["timestamp"] ?? attributes["last_updated"] ?? attributes["last_changed"]
            if let timestamp {
                guard let date = parseDate(timestamp),
                      date <= now.addingTimeInterval(300),
                      date >= now.addingTimeInterval(-15 * 60) else {
                    throw ExternalSensorError.staleData
                }
            }
            return try celsius(value, unit: unit)
        }

        guard let text = String(data: data, encoding: .utf8),
              let value = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw ExternalSensorError.badData
        }
        return try checked(value)
    }

    private static func celsius(_ raw: Any, unit: String?) throws -> Double {
        let number: Double
        if let value = raw as? NSNumber {
            // JSON booleans bridge to NSNumber too, but are not temperatures.
            guard CFGetTypeID(value) != CFBooleanGetTypeID() else { throw ExternalSensorError.badData }
            number = value.doubleValue
        } else if let value = raw as? String, let parsed = Double(value.trimmingCharacters(in: .whitespacesAndNewlines)) {
            number = parsed
        } else {
            throw ExternalSensorError.badData
        }

        let normalized = unit?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalized {
        case nil, "", "c", "°c", "celsius":
            return try checked(number)
        case "f", "°f", "fahrenheit":
            return try checked((number - 32) * 5 / 9)
        default:
            throw ExternalSensorError.badData
        }
    }

    private static func checked(_ value: Double) throws -> Double {
        guard value.isFinite, (-100...100).contains(value) else { throw ExternalSensorError.badData }
        return value
    }

    private static func parseDate(_ raw: Any) -> Date? {
        if let number = raw as? NSNumber {
            let value = number.doubleValue
            guard value.isFinite else { return nil }
            return Date(timeIntervalSince1970: abs(value) > 100_000_000_000 ? value / 1000 : value)
        }
        guard let value = raw as? String else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }

    private static func isSafeBearer(_ value: String) -> Bool {
        !value.isEmpty && value.unicodeScalars.allSatisfy { $0.value >= 0x21 && $0.value <= 0x7e }
    }

    private static func isLoopback(_ host: String) -> Bool {
        let normalized = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if normalized == "localhost" || normalized.hasSuffix(".localhost") || normalized == "::1" { return true }
        let parts = normalized.split(separator: ".")
        guard parts.count == 4, let first = UInt8(parts[0]), first == 127,
              parts.dropFirst().allSatisfy({ UInt8($0) != nil }) else { return false }
        return true
    }
}

public enum ExternalSensorError: LocalizedError, Equatable {
    case invalidSource, unavailable, badData, staleData

    public var errorDescription: String? {
        switch self {
        case .invalidSource: return "The external temperature source is invalid."
        case .unavailable: return "The external temperature source is unavailable."
        case .badData: return "The external temperature source returned invalid data."
        case .staleData: return "The external temperature reading is stale."
        }
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
