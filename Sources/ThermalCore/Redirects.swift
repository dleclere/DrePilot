import Foundation

public enum LoginRoute: String, CaseIterable {
    case automatic = "Automatic"
    case europe = "Europe (UK / EU)"

    static let usHost = "open-api-us.dreo-tech.com"
    static let euHost = "open-api-eu.dreo-tech.com"

    var host: String { self == .europe ? Self.euHost : Self.usHost }

    static func allowed(_ url: URL) -> Bool {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: true),
              parts.scheme?.lowercased() == "https", let host = parts.host?.lowercased(),
              [usHost, euHost].contains(host), parts.user == nil, parts.password == nil,
              parts.port == nil || parts.port == 443 else { return false }
        return true
    }
}

// URLSession's built-in redirect handling is off. Only an initial OAuth login
// can start this flow, and each subsequent request is a fresh, bodyless GET.
struct DreoHTTP: Transport {
    typealias Load = (URLRequest) async throws -> (Data, HTTPURLResponse)
    let load: Load

    func send(_ initial: URLRequest) async throws -> (Data, Int) {
        let login = initial.httpMethod == "POST" && initial.url?.path == "/api/oauth/login" &&
            initial.url.map(LoginRoute.allowed) == true &&
            initial.value(forHTTPHeaderField: "Authorization") == nil
        var request = initial
        for hop in 0...3 {
            let (data, response) = try await load(request)
            let status = response.statusCode
            guard login, (300...399).contains(status) else { return (data, status) }
            guard hop < 3, [301, 302, 303].contains(status),
                  let location = response.value(forHTTPHeaderField: "Location"), !location.isEmpty,
                  let next = URL(string: location, relativeTo: request.url)?.absoluteURL,
                  LoginRoute.allowed(next) else { throw CloudError.loginRedirect(status) }
            // Preserve Dreo's URL and query as issued. Never forward a password,
            // digest, bearer token, cookies or other headers from the first request.
            request = URLRequest(url: next, cachePolicy: .reloadIgnoringLocalCacheData)
            request.httpMethod = "GET"
            request.setValue("openapi/1.0.0", forHTTPHeaderField: "UA")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
        }
        throw CloudError.loginRedirect(302)
    }
}
