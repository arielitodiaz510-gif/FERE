import Foundation

// Include only in the receiving game. Call after user selection and confirmation.
enum GameProfileImport {
    enum Profile: String, Decodable { case body, head, magic }
    enum Action: String, Decodable { case select, restore }
    enum Invalid: Error { case request }
    private struct Request: Decodable {
        let version: Int
        let bundleID: String
        let action: Action
        let profile: Profile?
    }

    static func decode(_ data: Data) throws -> Profile? {
        guard data.count <= 4096, let ownID = Bundle.main.bundleIdentifier else {
            throw Invalid.request
        }
        let request = try JSONDecoder().decode(Request.self, from: data)
        guard request.version == 1, request.bundleID == ownID else { throw Invalid.request }
        switch (request.action, request.profile) {
        case (.select, .some(let profile)): return profile
        case (.restore, .none): return nil
        default: throw Invalid.request
        }
    }
}
