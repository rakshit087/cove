import Foundation
import Testing
@testable import CoveKit

@Suite struct DockerLogDemuxerTests {
    private func frame(_ stream: UInt8, _ text: String) -> Data {
        let payload = Array(text.utf8)
        var d = Data([stream, 0, 0, 0])
        let n = UInt32(payload.count).bigEndian
        withUnsafeBytes(of: n) { d.append(contentsOf: $0) }
        d.append(contentsOf: payload)
        return d
    }

    @Test func stdoutAndStderrFrames() {
        var dm = DockerLogDemuxer()
        var data = frame(1, "out line\n")
        data.append(frame(2, "err line\r\n"))
        let lines = dm.feed(data)
        #expect(lines == [LogLine(stream: .stdout, text: "out line"), LogLine(stream: .stderr, text: "err line")])
    }

    @Test func frameSplitAtEveryByte() {
        var dm = DockerLogDemuxer()
        var data = frame(1, "alpha\nbeta\n")
        data.append(frame(2, "oops\n"))
        var lines: [LogLine] = []
        for b in data { lines += dm.feed(Data([b])) }
        #expect(lines == [
            LogLine(stream: .stdout, text: "alpha"),
            LogLine(stream: .stdout, text: "beta"),
            LogLine(stream: .stderr, text: "oops"),
        ])
    }

    @Test func partialLineAcrossFrames() {
        var dm = DockerLogDemuxer()
        var lines = dm.feed(frame(1, "hel"))
        #expect(lines.isEmpty)
        lines = dm.feed(frame(2, "E1\n"))
        #expect(lines == [LogLine(stream: .stderr, text: "E1")])
        lines = dm.feed(frame(1, "lo\nnext"))
        #expect(lines == [LogLine(stream: .stdout, text: "hello")])
        #expect(dm.finish() == [LogLine(stream: .stdout, text: "next")])
    }

    @Test func emptyFrameIsSkipped() {
        var dm = DockerLogDemuxer()
        var data = frame(1, "")
        data.append(frame(1, "x\n"))
        #expect(dm.feed(data) == [LogLine(stream: .stdout, text: "x")])
    }

    @Test func ttyRawBytes() {
        var dm = DockerLogDemuxer()
        var lines = dm.feed(Data("hello wor".utf8))
        #expect(lines.isEmpty)
        lines = dm.feed(Data("ld\r\nsecond\r\n".utf8))
        #expect(lines == [LogLine(stream: .stdout, text: "hello world"), LogLine(stream: .stdout, text: "second")])
    }

    @Test func shortRawInputFlushedOnFinish() {
        var dm = DockerLogDemuxer()
        #expect(dm.feed(Data("ab".utf8)).isEmpty)
        #expect(dm.finish() == [LogLine(stream: .stdout, text: "ab")])
    }

    @Test func largeFrameSplitMidPayload() {
        var dm = DockerLogDemuxer()
        let text = String(repeating: "x", count: 70_000) + "\n"
        let data = frame(1, text)
        var lines = dm.feed(data.prefix(30_000))
        lines += dm.feed(data.dropFirst(30_000))
        #expect(lines.count == 1)
        #expect(lines.first?.text.count == 70_000)
    }
}
