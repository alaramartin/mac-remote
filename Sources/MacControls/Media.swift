import Foundation

public enum MediaCommand: String, Codable, CaseIterable, Sendable {
    case play, pause, toggle, next, previous

    var code: Int32 {
        switch self {
        case .play: 0
        case .pause: 1
        case .toggle: 2
        case .next: 4
        case .previous: 5
        }
    }
}

public enum Media {
    public static func send(_ cmd: MediaCommand) throws {
        typealias Fn = @convention(c) (Int32, CFDictionary?) -> Bool
        guard let send = privateSymbol(Frameworks.mediaRemote, "MRMediaRemoteSendCommand", as: Fn.self)
        else { throw ControlError("media controls not available") }
        _ = send(cmd.code, nil)
    }
}
