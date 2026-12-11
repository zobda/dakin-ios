// Copyright © 2026 Dakin. GPLv3, based on Session by the Session Technology Foundation.
//
// Talks to the Dakin server (server/ in this repository). Every request is signed with the
// account's Session Ed25519 key, so the server knows the caller without passwords or tokens.

import Foundation
import CryptoKit
import SessionUtilitiesKit

enum DakinAPI {
    /// Short codes from the server; the app shows its own wording for each
    struct Failure: Error {
        let code: String
    }

    struct Offer: Decodable {
        let numbers: [String]
        let price: Int?
    }

    struct Check: Decodable {
        let number: String
        let available: Bool
    }

    struct Claimed: Decodable {
        let number: String
    }

    struct Me: Decodable {
        let number: String?
    }

    struct Lookup: Decodable {
        let sessionId: String
    }

    /// Set in Info.plist (`DakinAPIBaseURL`) once the server is deployed
    static var baseURL: URL? {
        guard
            let value: String = Bundle.main.object(forInfoDictionaryKey: "DakinAPIBaseURL") as? String,
            !value.isEmpty
        else { return nil }

        return URL(string: value)
    }

    static func isNumber(_ text: String) -> Bool {
        text.count == 6 && text.first != "0" && text.allSatisfy { $0.isASCII && $0.isNumber }
    }

    // MARK: - Routes

    static func me(using dependencies: Dependencies) async throws -> Me {
        try await send("GET", "/v1/me", using: dependencies)
    }

    static func offer(using dependencies: Dependencies) async throws -> Offer {
        try await send("POST", "/v1/numbers/offer", using: dependencies)
    }

    static func check(_ number: String, using dependencies: Dependencies) async throws -> Check {
        try await send("GET", "/v1/numbers/check?number=\(number)", using: dependencies)
    }

    static func claim(_ number: String, special: Bool, using dependencies: Dependencies) async throws -> Claimed {
        let body: [String: String] = ["number": number, "kind": (special ? "special" : "random")]

        return try await send("POST", "/v1/numbers/claim", body: try JSONEncoder().encode(body), using: dependencies)
    }

    static func lookup(_ number: String, using dependencies: Dependencies) async throws -> Lookup {
        try await send("GET", "/v1/lookup?number=\(number)", using: dependencies)
    }

    // MARK: - Signing

    private static func send<T: Decodable>(
        _ method: String,
        _ pathAndQuery: String,
        body: Data = Data(),
        using dependencies: Dependencies
    ) async throws -> T {
        let secretKey: [UInt8] = dependencies[cache: .general].ed25519SecretKey

        guard
            let baseURL: URL = baseURL,
            let url: URL = URL(string: pathAndQuery, relativeTo: baseURL),
            secretKey.count == 64
        else { throw Failure(code: "failed") }

        let time: String = "\(Int(Date().timeIntervalSince1970))"
        let bodyHash: String = SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined()
        let message: [UInt8] = Array("\(method)\n\(pathAndQuery)\n\(time)\n\(bodyHash)".utf8)

        guard
            case .standard(let signature) = try dependencies[singleton: .crypto].tryGenerate(
                .signature(message: message, ed25519SecretKey: secretKey)
            )
        else { throw Failure(code: "failed") }

        var request: URLRequest = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue(Array(secretKey.suffix(32)).toHexString(), forHTTPHeaderField: "X-Dakin-Key")
        request.setValue(time, forHTTPHeaderField: "X-Dakin-Time")
        request.setValue(signature.toHexString(), forHTTPHeaderField: "X-Dakin-Signature")

        if method != "GET" {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let (data, response): (Data, URLResponse) = try await URLSession.shared.data(for: request)
        let status: Int = ((response as? HTTPURLResponse)?.statusCode ?? 0)

        guard (200..<300).contains(status) else {
            let code: String = ((try? JSONDecoder().decode([String: String].self, from: data))?["error"] ?? "failed")
            throw Failure(code: code)
        }

        return try JSONDecoder().decode(T.self, from: data)
    }
}
