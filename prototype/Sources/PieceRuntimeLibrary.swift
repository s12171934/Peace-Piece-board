import Darwin

final class PieceRuntimeLibrary {
    private typealias Version = @convention(c) () -> UInt32
    private typealias Identifier = @convention(c) () -> UnsafePointer<CChar>?
    typealias Start = @convention(c) (UnsafePointer<CChar>) -> UInt64
    typealias Stop = @convention(c) (UInt64) -> Void

    private let handle: UnsafeMutableRawPointer

    init?(path: String, pieceID: String) {
        // Objective-C classes and pending callbacks can outlive a session.
        guard let handle = dlopen(path, RTLD_NOW | RTLD_LOCAL | RTLD_NODELETE) else { return nil }
        guard let version = dlsym(handle, "peace_piece_runtime_version"),
              unsafeBitCast(version, to: Version.self)() == 1,
              let identifier = dlsym(handle, "peace_piece_runtime_id"),
              let id = unsafeBitCast(identifier, to: Identifier.self)(),
              String(validatingCString: id) == pieceID else {
            dlclose(handle)
            return nil
        }
        self.handle = handle
    }

    func symbol(_ name: String) -> UnsafeMutableRawPointer? {
        dlsym(handle, "peace_piece_runtime_\(name)")
    }

    deinit { dlclose(handle) }
}
