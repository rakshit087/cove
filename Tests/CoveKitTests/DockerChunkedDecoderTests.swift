import Foundation
import Testing
@testable import CoveKit

@Suite struct DockerChunkedDecoderTests {
    @Test func decodesSingleRead() throws {
        var d = ChunkedDecoder()
        let out = try d.feed(Data("5\r\nhello\r\n6\r\n world\r\n0\r\n\r\n".utf8))
        #expect(String(decoding: out, as: UTF8.self) == "hello world")
        #expect(d.isFinished)
    }

    @Test func decodesWhenSplitAtEveryByte() throws {
        let raw = Array("1a;ext=1\r\nabcdefghijklmnopqrstuvwxyz\r\n3\r\nabc\r\n0\r\nX-Trailer: 1\r\n\r\n".utf8)
        var d = ChunkedDecoder()
        var out = Data()
        for b in raw { out.append(try d.feed(Data([b]))) }
        #expect(String(decoding: out, as: UTF8.self) == "abcdefghijklmnopqrstuvwxyzabc")
        #expect(d.isFinished)
    }

    @Test func notFinishedUntilTerminator() throws {
        var d = ChunkedDecoder()
        _ = try d.feed(Data("3\r\nabc\r\n".utf8))
        #expect(!d.isFinished)
        _ = try d.feed(Data("0\r\n".utf8))
        #expect(!d.isFinished)
        _ = try d.feed(Data("\r\n".utf8))
        #expect(d.isFinished)
    }

    @Test func rejectsBadSize() {
        var d = ChunkedDecoder()
        #expect(throws: HTTPParseError.self) { _ = try d.feed(Data("zz\r\n".utf8)) }
    }

    @Test func rejectsMissingCRLFAfterData() {
        var d = ChunkedDecoder()
        #expect(throws: HTTPParseError.self) { _ = try d.feed(Data("3\r\nabcXX".utf8)) }
    }
}
