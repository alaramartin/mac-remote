import Foundation

/// Looks up a C function in a system framework that has no public headers.
func privateSymbol<T>(_ framework: String, _ name: String, as type: T.Type) -> T? {
    guard let handle = dlopen(framework, RTLD_NOW), let sym = dlsym(handle, name) else { return nil }
    return unsafeBitCast(sym, to: type)
}

/// Loads a private Objective-C framework so its classes can be found with NSClassFromString.
func loadPrivateFramework(_ path: String) {
    _ = dlopen(path, RTLD_NOW)
}

enum Frameworks {
    static let displayServices = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
    static let coreBrightness = "/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness"
    static let ioBluetooth = "/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth"
    static let login = "/System/Library/PrivateFrameworks/login.framework/login"
    static let skyLight = "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"
    static let mediaRemote = "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote"
}

public struct ControlError: Error, CustomStringConvertible {
    public let description: String
    init(_ description: String) { self.description = description }
}

/// Runs a program and returns its exit status and output.
@discardableResult
func run(_ path: String, _ args: [String]) throws -> (status: Int32, output: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = pipe
    try p.run()
    p.waitUntilExit()
    let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    return (p.terminationStatus, out.trimmingCharacters(in: .whitespacesAndNewlines))
}
