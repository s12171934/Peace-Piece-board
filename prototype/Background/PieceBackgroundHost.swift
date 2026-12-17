import CoreFoundation
import Darwin
import Foundation

@main
struct PieceBackgroundHost {
    static func main() {
        let arguments = CommandLine.arguments
        guard arguments.count == 4 else { exit(EXIT_FAILURE) }
        let id = arguments[1]
        let path = arguments[2]
        let dataDirectory = arguments[3]

        signal(SIGTERM, SIG_IGN)
        let termination = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        termination.setEventHandler { CFRunLoopStop(CFRunLoopGetMain()) }
        termination.activate()
        defer { termination.cancel() }

        guard let library = PieceRuntimeLibrary(path: path, pieceID: id),
              let startSymbol = library.symbol("background_start"),
              let stopSymbol = library.symbol("background_stop") else {
            NSLog("백그라운드 실행 인터페이스를 읽을 수 없습니다. %@", id)
            exit(EXIT_FAILURE)
        }
        let start = unsafeBitCast(startSymbol, to: PieceRuntimeLibrary.Start.self)
        let stop = unsafeBitCast(stopSymbol, to: PieceRuntimeLibrary.Stop.self)
        let session = dataDirectory.withCString(start)
        guard session != 0 else {
            NSLog("피스의 백그라운드 작업을 시작할 수 없습니다. %@", id)
            exit(EXIT_FAILURE)
        }

        // A piece may only use worker threads and never add a main run loop source.
        RunLoop.main.add(Port(), forMode: .default)
        CFRunLoopRun()
        withExtendedLifetime(library) { stop(session) }
    }
}
