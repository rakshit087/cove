import Foundation
import Testing
@testable import CoveKit

@Suite struct DockerNDJSONSplitterTests {
    private func strings(_ d: [Data]) -> [String] { d.map { String(decoding: $0, as: UTF8.self) } }

    @Test func splitsMultipleLines() {
        var s = NDJSONSplitter()
        #expect(strings(s.feed(Data("{\"a\":1}\n{\"b\":2}\r\n".utf8))) == ["{\"a\":1}", "{\"b\":2}"])
    }

    @Test func buffersPartialLine() {
        var s = NDJSONSplitter()
        #expect(s.feed(Data("{\"a\":".utf8)).isEmpty)
        #expect(strings(s.feed(Data("1}\n{\"b".utf8))) == ["{\"a\":1}"])
        #expect(strings(s.feed(Data("\":2}\n".utf8))) == ["{\"b\":2}"])
    }

    @Test func skipsBlankLinesAndFlushesTail() {
        var s = NDJSONSplitter()
        #expect(strings(s.feed(Data("\n\n{\"a\":1}\n\n{\"tail\":true}".utf8))) == ["{\"a\":1}"])
        #expect(strings(s.finish()) == ["{\"tail\":true}"])
        #expect(s.finish().isEmpty)
    }
}
