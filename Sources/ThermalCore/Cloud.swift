import Foundation
import CryptoKit

public typealias Object = [String: Any]

public enum CloudError: LocalizedError, Equatable {
    case credentials, session, unavailable, limited, badData, rejected(Int), network, incompatible, changed, notConfirmed
    case loginRedirect(Int), loginStatus(Int), loginDeclined(Int), loginData
    public var errorDescription: String? {
        switch self {
        case .loginRedirect(let status): return "Couldn’t follow Dreo’s sign-in redirect (HTTP \(status)). Try the other sign-in region."
        case .loginStatus(let status): return "Dreo sign-in returned HTTP \(status). Try again later or check the sign-in region."
        case .loginDeclined(let code): return "Dreo declined sign-in (code \(code)). Check your sign-in in Dreo Home."
        case .loginData: return "Dreo returned an unexpected sign-in response. Try the other region."
        case .credentials: return "Dreo couldn’t sign you in. Check the email and password you use in Dreo Home."
        case .session: return "Your Dreo session expired. Sign in again."
        case .unavailable: return "Dreo’s service is unavailable. Try again later."
        case .limited: return "Dreo asked us to slow down. Wait a minute before refreshing."
        case .badData: return "Dreo returned an unfamiliar device response. Refresh to try again."
        case .rejected(403): return "Dreo denied access. Check your account and sign in again if needed."
        case .rejected(let code): return "Dreo declined the request (code \(code)). Check the heater in Dreo Home."
        case .network: return "Can’t reach Dreo. Check your internet connection and refresh."
        case .incompatible: return "This control is unavailable with the current heater settings."
        case .changed: return "The heater state changed. Check the latest reading before trying again."
        case .notConfirmed: return "Dreo hasn’t confirmed the change. Check the heater before trying again."
        }
    }
}

public struct Session {
    public let raw: String
    let bearer: String
    public let region: String
    public init(_ raw: String) throws {
        let components = raw.split(separator: ":", omittingEmptySubsequences: false)
        guard let value = components.first, !value.isEmpty, components.count <= 2,
              raw.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else { throw CloudError.badData }
        self.raw = raw
        bearer = String(value)
        region = components.count == 2 ? components[1].uppercased() : "NA"
        guard ["NA", "US", "EU"].contains(region) else { throw CloudError.badData }
    }
}

public protocol Transport {
    func send(_ request: URLRequest) async throws -> (Data, Int)
}

final class HTTPS: NSObject, URLSessionTaskDelegate {
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 18
        return URLSession(configuration: config)
    }()
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
    func load(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request, delegate: self)
        guard let http = response as? HTTPURLResponse else { throw CloudError.network }
        return (data, http)
    }
}

/// The digest required by Dreo is password-equivalent. Only keep this in RAM,
/// for one explicitly opted-in connection. Never serialize it or put it in Session.
public struct RenewalLogin: CustomStringConvertible, CustomReflectable {
    let email: String
    let digest: String
    let route: LoginRoute
    public var description: String { "<private>" }
    public var customMirror: Mirror { Mirror(self, children: [:]) }

    public init(email: String, password: String, route: LoginRoute) {
        self.email = email
        self.route = route
        digest = Insecure.MD5.hash(data: Data(password.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

public protocol HeaterService {
    func renew(_ login: RenewalLogin) async throws -> Session
    func login(email: String, password: String, route: LoginRoute) async throws -> Session
    func heaters(_ session: Session) async throws -> [Heater]
    func read(_ device: Heater, _ session: Session) async throws -> Reading
    func write(_ change: Change, to device: Heater, session: Session) async throws
}

public extension HeaterService {
    func renew(_ login: RenewalLogin) async throws -> Session { throw CloudError.session }
}

public struct Cloud: HeaterService {
    let transport: Transport
    public init(transport: Transport? = nil) { self.transport = transport ?? DreoHTTP(load: HTTPS().load) }

    private func request(_ path: String, _ session: Session? = nil, v2: Bool = false,
                         serial: String? = nil, route: LoginRoute = .automatic, body: Object? = nil) async throws -> Any {
        let host = session?.region == "EU" ? LoginRoute.euHost : route.host
        var url = URLComponents()
        url.scheme = "https"
        url.host = host
        url.path = "/api/" + (v2 ? "v2/" : "") + path
        var query = [URLQueryItem(name: "timestamp", value: String(Int(Date().timeIntervalSince1970 * 1000))),
                     URLQueryItem(name: v2 ? "dreover" : "pydreover", value: "1.0.0")]
        if let serial { query.append(.init(name: "deviceSn", value: serial)) }
        url.queryItems = query
        guard let endpoint = url.url else { throw CloudError.badData }
        var req = URLRequest(url: endpoint)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("openapi/1.0.0", forHTTPHeaderField: "UA")
        if let session { req.setValue("Bearer " + session.bearer, forHTTPHeaderField: "Authorization") }
        if let body {
            req.httpMethod = "POST"
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let result: (Data, Int)
        do { result = try await transport.send(req) }
        catch let error as CloudError { throw error }
        catch { throw CloudError.network }
        let (data, status) = result
        if session == nil && status != 200 {
            switch status {
            case 300...399: throw CloudError.loginRedirect(status)
            case 401: throw CloudError.credentials
            case 429: throw CloudError.limited
            default: throw CloudError.loginStatus(status)
            }
        }
        switch status {
        case 401: throw CloudError.session
        case 403: throw CloudError.rejected(403)
        case 429: throw CloudError.limited
        case 404, 410: throw CloudError.rejected(status)
        case 200: break
        default: throw CloudError.unavailable
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? Object,
              let code = json["code"] as? Int else { throw session == nil ? CloudError.loginData : CloudError.badData }
        if code == 401 || code == 100021 { throw session == nil ? CloudError.credentials : CloudError.session }
        if code == 403 { throw session == nil ? CloudError.credentials : CloudError.rejected(403) }
        if code == 429 { throw CloudError.limited }
        guard code == 0 else { throw session == nil ? CloudError.loginDeclined(code) : CloudError.rejected(code) }
        return json["data"] ?? NSNull()
    }

    public func login(email: String, password: String, route: LoginRoute = .automatic) async throws -> Session {
        try await renew(RenewalLogin(email: email, password: password, route: route))
    }

    public func renew(_ login: RenewalLogin) async throws -> Session {
        let route = login.route
        let result = try await request("oauth/login", route: route, body: [
            "client_id": OpenAPI.clientID, "client_secret": OpenAPI.clientSecret,
            "grant_type": "openapi", "scope": "all", "email": login.email, "password": login.digest])
        guard let obj = result as? Object, let token = (obj["access_token"] ?? obj["token"]) as? String
        else { throw CloudError.loginData }
        // A server-supplied region always wins. Preserve the route for untagged
        // European tokens when they are restored from Keychain.
        do { return try Session(route == .europe && !token.contains(":") ? token + ":EU" : token) }
        catch { throw CloudError.loginData }
    }

    public func heaters(_ session: Session) async throws -> [Heater] {
        // Match the heater-specific Home Assistant integration. Only try v2
        // during discovery if the older list endpoint has been retired.
        var v2 = false
        let payload: Any
        do { payload = try await request("device/list", session) }
        catch CloudError.rejected(let code) where [404, 410].contains(code) {
            v2 = true
            payload = try await request("device/list", session, v2: true)
        }
        let wrapper = payload as? Object
        guard let items = payload as? [Object] ?? ["devices", "deviceList", "list", "items", "records"]
            .compactMap({ wrapper?[$0] as? [Object] }).first else { throw CloudError.badData }
        var unique = Set<String>()
        let devices = items.compactMap { Heater($0, v2: v2) }.filter { unique.insert($0.id).inserted }
        return devices.sorted { ($0.isAtom ? 0 : 1, $0.name, $0.id) < ($1.isAtom ? 0 : 1, $1.name, $1.id) }
    }

    public func read(_ device: Heater, _ session: Session) async throws -> Reading {
        let response = try await request("device/state", session, v2: device.v2, serial: device.id)
        guard let obj = response as? Object else { throw CloudError.badData }
        return try Reading(obj, device: device)
    }

    public func write(_ change: Change, to device: Heater, session: Session) async throws {
        guard change.id == device.id else { throw CloudError.changed }
        let response = try await request("device/control", session, v2: device.v2,
                                         body: ["devicesn": device.id, "desired": change.fields])
        if (response as? Object)?["accepted"] as? Bool == false || response as? Bool == false {
            throw CloudError.notConfirmed
        }
    }
}
