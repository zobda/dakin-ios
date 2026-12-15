// Copyright © 2026 Dakin. GPLv3, based on Session by the Session Technology Foundation.
//
// Talks to the Dakin server (server/ in this repository). Every request is signed with the
// account's Session Ed25519 key (during sign-up, the key being created), so the server knows
// the caller without passwords or tokens.

import Foundation
import CryptoKit
import CommonCrypto
import SessionMessagingKit
import SessionUtilitiesKit

enum DakinAPI {
    /// Short codes from the server; the app shows its own wording for each
    struct Failure: Error {
        let code: String
    }

    struct Offer: Decodable {
        let numbers: [String]
        let email: String
        let domain: String
        let price: Int?
    }

    struct Check: Decodable {
        let available: Bool
        let domain: String?
    }

    struct Owned: Decodable {
        let number: String?
        let email: String?
        let domain: String?
    }

    struct Login: Decodable {
        let box: String
        let number: String
        let email: String?
        let domain: String?
    }

    struct Lookup: Decodable {
        let sessionId: String
    }

    private struct Empty: Decodable {}

    /// Set in Info.plist (`DakinAPIBaseURL`)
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

    static func me(using dependencies: Dependencies) async throws -> Owned {
        try await send("GET", "/v1/me", using: dependencies)
    }

    static func sendPhoneCode(_ phone: String, using dependencies: Dependencies) async throws {
        let _: Empty = try await send("POST", "/v1/phone/send", ["phone": phone], using: dependencies)
    }

    static func verifyPhoneCode(_ code: String, using dependencies: Dependencies) async throws {
        let _: Empty = try await send("POST", "/v1/phone/verify", ["code": code], using: dependencies)
    }

    static func offer(hint: String, using dependencies: Dependencies) async throws -> Offer {
        try await send("POST", "/v1/numbers/offer", ["hint": hint], using: dependencies)
    }

    static func checkNumber(_ number: String, using dependencies: Dependencies) async throws -> Bool {
        let result: Check = try await send("GET", "/v1/numbers/check?number=\(number)", using: dependencies)
        return result.available
    }

    /// Whether the address is free, and the domain it goes with
    static func checkEmailWithDomain(_ address: String, using dependencies: Dependencies) async throws -> (Bool, String) {
        let result: Check = try await send("GET", "/v1/emails/check?address=\(address)", using: dependencies)
        return (result.available, result.domain ?? "")
    }

    /// Part one: test payments only. The price is worked out on the server.
    static func purchase(plan: String, number: String, email: String, using dependencies: Dependencies) async throws -> Owned {
        let body: [String: Any] = ["plan": plan, "number": number, "email": email, "payment": ["kind": "test"]]
        return try await send("POST", "/v1/purchase", body, using: dependencies)
    }

    static func setPin(_ sealed: SealedPin, using dependencies: Dependencies) async throws {
        let _: Empty = try await send("POST", "/v1/pin", ["verifier": sealed.verifier, "box": sealed.box], using: dependencies)
    }

    static func login(number: String, pin: String, using dependencies: Dependencies) async throws -> (seed: Data, login: Login) {
        let keys: PinKeys = PinKeys(pin: pin, number: number)
        let result: Login = try await send("POST", "/v1/login", ["number": number, "verifier": keys.verifier], using: dependencies)

        guard
            let combined: Data = Data(base64Encoded: result.box),
            let box: AES.GCM.SealedBox = try? AES.GCM.SealedBox(combined: combined),
            let seed: Data = try? AES.GCM.open(box, using: keys.key)
        else { throw Failure(code: "failed") }

        return (seed, result)
    }

    static func sendRecoveryCode(number: String, using dependencies: Dependencies) async throws {
        let _: Empty = try await send("POST", "/v1/recover/send", ["number": number], using: dependencies)
    }

    static func verifyRecoveryCode(number: String, code: String, using dependencies: Dependencies) async throws {
        let _: Empty = try await send("POST", "/v1/recover/verify", ["number": number, "code": code], using: dependencies)
    }

    static func completeRecovery(number: String, sealed: SealedPin, using dependencies: Dependencies) async throws -> Owned {
        let body: [String: Any] = ["number": number, "verifier": sealed.verifier, "box": sealed.box]
        return try await send("POST", "/v1/recover/complete", body, using: dependencies)
    }

    static func lookup(_ number: String, using dependencies: Dependencies) async throws -> Lookup {
        try await send("GET", "/v1/lookup?number=\(number)", using: dependencies)
    }

    // MARK: - Sign-in code (PIN)

    /// The PIN never leaves the phone. It is stretched into a verifier (sent, and kept only as an HMAC on
    /// the server) and a key that seals the account's seed, so a new phone can restore it with the PIN.
    struct PinKeys {
        let verifier: String
        let key: SymmetricKey

        init(pin: String, number: String) {
            let salt: [UInt8] = Array("dakin-pin-v1:\(number)".utf8)  // stringlint:ignore
            let password: [CChar] = Array(pin.utf8CString.dropLast())
            var derived: [UInt8] = [UInt8](repeating: 0, count: 64)
            _ = CCKeyDerivationPBKDF(
                CCPBKDFAlgorithm(kCCPBKDF2),
                password, password.count,
                salt, salt.count,
                CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                310_000,
                &derived, derived.count
            )
            verifier = Array(derived.prefix(32)).toHexString()
            key = SymmetricKey(data: Data(derived.suffix(32)))
        }
    }

    struct SealedPin {
        let verifier: String
        let box: String

        init?(pin: String, number: String, seed: Data) {
            let keys: PinKeys = PinKeys(pin: pin, number: number)
            guard seed.count == 16, let combined: Data = try? AES.GCM.seal(seed, using: keys.key).combined else {
                return nil
            }

            verifier = keys.verifier
            box = combined.base64EncodedString()
        }
    }

    // MARK: - Signing

    /// The account's key, or during sign-up the key being created
    private static func secretKey(using dependencies: Dependencies) async -> [UInt8] {
        let key: [UInt8] = dependencies[cache: .general].ed25519SecretKey
        guard key.count != 64 else { return key }

        return await dependencies[singleton: .onboarding].ed25519KeyPair.secretKey
    }

    private static func send<T: Decodable>(
        _ method: String,
        _ pathAndQuery: String,
        _ json: [String: Any]? = nil,
        using dependencies: Dependencies
    ) async throws -> T {
        let secretKey: [UInt8] = await secretKey(using: dependencies)
        let body: Data = try json.map { try JSONSerialization.data(withJSONObject: $0) } ?? Data()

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
            let object: [String: Any]? = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            throw Failure(code: (object?["error"] as? String) ?? "failed")
        }

        return try JSONDecoder().decode(T.self, from: data)
    }
}

// MARK: - DakinNumberStore

/// The account's number and email, kept per account so a second account later gets its own
enum DakinNumberStore {
    private static func key(_ name: String, using dependencies: Dependencies) -> String {
        "dakin\(name)-\(dependencies[cache: .general].sessionId.hexString)"  // stringlint:ignore
    }

    /// Saved before the account exists (during sign-up), then moved under the account's key
    private static var pending: (number: String, email: String?)?

    static func number(using dependencies: Dependencies) -> String? {
        movePendingIfNeeded(using: dependencies)
        return UserDefaults.standard.string(forKey: key("Number", using: dependencies))
    }

    static func email(using dependencies: Dependencies) -> String? {
        movePendingIfNeeded(using: dependencies)
        return UserDefaults.standard.string(forKey: key("Email", using: dependencies))
    }

    static func set(number: String, email: String?, using dependencies: Dependencies) {
        guard dependencies[cache: .general].userExists else {
            pending = (number, email)
            return
        }

        UserDefaults.standard.set(number, forKey: key("Number", using: dependencies))
        UserDefaults.standard.set(email, forKey: key("Email", using: dependencies))
    }

    static func set(owned: DakinAPI.Owned, using dependencies: Dependencies) {
        guard let number: String = owned.number else { return }

        set(number: number, email: owned.email.map { "\($0)@\(owned.domain ?? "")" }, using: dependencies)
    }

    private static func movePendingIfNeeded(using dependencies: Dependencies) {
        guard let pending: (number: String, email: String?) = pending, dependencies[cache: .general].userExists else {
            return
        }

        self.pending = nil
        set(number: pending.number, email: pending.email, using: dependencies)
    }

    /// What the member shares and shows: the number once they have one, otherwise the Session ID
    static func shareableId(using dependencies: Dependencies) -> String {
        number(using: dependencies) ?? dependencies[cache: .general].sessionId.hexString
    }

    /// Asks the server for this account's number and email if this phone lacks them
    static func refresh(using dependencies: Dependencies) async -> String? {
        if let number: String = number(using: dependencies) { return number }
        guard DakinAPI.baseURL != nil, let owned: DakinAPI.Owned = try? await DakinAPI.me(using: dependencies) else {
            return nil
        }

        set(owned: owned, using: dependencies)
        return owned.number
    }
}
