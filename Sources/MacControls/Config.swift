import Foundation

/// Where the relay is and the Mac's token for it, in a file only this user can read.
/// (Not the Keychain: the CLI and the app are separate unsigned binaries, so Keychain access
/// would prompt on every rebuild.)
public enum RelayConfig {
    static var file: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Mac Remote/config.json")
    }

    static func load() -> [String: String]? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: String]
    }

    public static func url() -> URL? { load()?["url"].flatMap(URL.init(string:)) }
    public static func token() -> String? { load()?["token"] }

    public static func save(url: URL, token: String) throws {
        let dir = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let data = try JSONSerialization.data(withJSONObject: ["url": url.absoluteString, "token": token])
        FileManager.default.createFile(atPath: file.path, contents: data, attributes: [.posixPermissions: 0o600])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
