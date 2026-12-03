import Foundation
@testable import CoveKit

/// A fake `colima` shell script in a temp dir. Records argv (one line per call) to `argvLog`.
final class FakeColima {
    let dir: URL
    let script: URL
    let argvLog: URL
    var path: String { script.path }

    init(listOutput: String = "", statusJSON: String = "{}") throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("fake-colima-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        script = dir.appendingPathComponent("colima")
        argvLog = dir.appendingPathComponent("argv.log")
        try listOutput.write(to: dir.appendingPathComponent("list.out"), atomically: true, encoding: .utf8)
        try statusJSON.write(to: dir.appendingPathComponent("status.json"), atomically: true, encoding: .utf8)
        let body = """
        #!/bin/sh
        echo "$@" >> "\(argvLog.path)"
        case "$1" in
          list) cat "\(dir.path)/list.out" ;;
          status)
            if [ "$2" = "stopped" ]; then echo "FATA colima is not running" >&2; exit 1; fi
            cat "\(dir.path)/status.json" ;;
          start)
            echo "starting colima" >&2; sleep 0.05
            printf 'par' >&2; sleep 0.05; printf 'tial line\\n' >&2; sleep 0.05
            echo "from stdout"; sleep 0.05
            echo "done step" >&2
            if [ "$2" = "bad" ]; then echo "boom: cannot start" >&2; exit 3; fi
            exit 0 ;;
          stop|restart|delete) exit 0 ;;
          slow) sleep 10 ;;
        esac
        """
        try body.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    }

    deinit { try? FileManager.default.removeItem(at: dir) }

    func calls() -> [String] {
        ((try? String(contentsOf: argvLog, encoding: .utf8)) ?? "")
            .split(separator: "\n").map(String.init)
    }
}
