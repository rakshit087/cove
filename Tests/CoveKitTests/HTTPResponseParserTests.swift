import Foundation
import Testing
@testable import CoveKit

@Suite struct HTTPResponseParserTests {
    private func collect(_ parser: inout HTTPResponseParser, _ chunks: [String]) throws -> (HTTPResponseHead?, String, Bool) {
        var head: HTTPResponseHead?
        var body = Data()
        var ended = false
        for c in chunks {
            for e in try parser.feed(Data(c.utf8)) {
                switch e {
                case .head(let h): head = h
                case .body(let b): body.append(b)
                case .end: ended = true
                }
            }
        }
        return (head, String(decoding: body, as: UTF8.self), ended)
    }

    @Test func contentLengthBody() throws {
        var p = HTTPResponseParser()
        let (head, body, ended) = try collect(&p, ["HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 11\r\n\r\n{\"a\":", "\"bcd\"}"])
        #expect(head?.status == 200)
        #expect(head?.reason == "OK")
        #expect(head?.headers["content-type"] == "application/json")
        #expect(body == "{\"a\":\"bcd\"}")
        #expect(ended)
    }

    @Test func chunkedBodySplitAcrossReads() throws {
        var p = HTTPResponseParser()
        let (head, body, ended) = try collect(&p, [
            "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n4\r\nWi",
            "ki\r\n5\r\npedia\r\n0\r",
            "\n\r\n",
        ])
        #expect(head?.status == 200)
        #expect(body == "Wikipedia")
        #expect(ended)
    }

    @Test func headerSplitAcrossReads() throws {
        var p = HTTPResponseParser()
        let (head, body, ended) = try collect(&p, ["HTTP/1.1 404 Not", " Found\r\nContent-Len", "gth: 2\r\n\r", "\nhi"])
        #expect(head?.status == 404)
        #expect(body == "hi")
        #expect(ended)
    }

    @Test func noBodyFor204And304() throws {
        for status in [204, 304] {
            var p = HTTPResponseParser()
            let (head, body, ended) = try collect(&p, ["HTTP/1.1 \(status) X\r\nContent-Length: 5\r\n\r\n"])
            #expect(head?.status == status)
            #expect(body.isEmpty)
            #expect(ended)
        }
    }

    @Test func zeroContentLengthEnds() throws {
        var p = HTTPResponseParser()
        let (_, _, ended) = try collect(&p, ["HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n"])
        #expect(ended)
    }

    @Test func readUntilClose() throws {
        var p = HTTPResponseParser()
        let (_, body, ended) = try collect(&p, ["HTTP/1.1 200 OK\r\n\r\nabc", "def"])
        #expect(body == "abcdef")
        #expect(!ended)
        #expect(try p.finishEOF() == [.end])
    }

    @Test func truncatedBodyThrowsOnEOF() throws {
        var p = HTTPResponseParser()
        _ = try collect(&p, ["HTTP/1.1 200 OK\r\nContent-Length: 10\r\n\r\nabc"])
        #expect(throws: HTTPParseError.self) { _ = try p.finishEOF() }
    }

    @Test func malformedStatusLine() {
        var p = HTTPResponseParser()
        #expect(throws: HTTPParseError.self) { _ = try p.feed(Data("garbage\r\n\r\n".utf8)) }
    }

    @Test func skipsInterim100Continue() throws {
        var p = HTTPResponseParser()
        let (head, body, _) = try collect(&p, ["HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok"])
        #expect(head?.status == 200)
        #expect(body == "ok")
    }
}
