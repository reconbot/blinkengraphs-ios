import Foundation
import Testing
@testable import Lookups

@Suite struct WebReplyTests {
    /// Fed whole, and a byte at a time, which must come to the same.
    private func reply(_ text: String, limit: Int = 1000, bodiless: Bool = false, closed: Bool = false) throws -> WebReply {
        var whole = WebReply(limit: limit, bodiless: bodiless), slow = whole
        try whole.append(Array(text.utf8))
        for byte in text.utf8 { try slow.append([byte]) }
        if closed { try whole.close(); try slow.close() }
        #expect(whole.body == slow.body && whole.status == slow.status && whole.headers == slow.headers)
        #expect(whole.isComplete == slow.isComplete && whole.isCut == slow.isCut)
        return whole
    }

    @Test func readsABodyWithALength() throws {
        let r = try reply("HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: 5\r\n\r\nhellomore")
        #expect(r.status == 200 && r.headers["content-type"] == "text/html" && r.body == Array("hello".utf8) && r.isComplete)
    }

    @Test func readsAChunkedBody() throws {
        let r = try reply("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5;x=y\r\nhello\r\nA\r\n, 0\r\n\r\nyou\r\n0\r\nTrailer: 1\r\n\r\n")
        #expect(String(decoding: r.body, as: UTF8.self) == "hello, 0\r\n\r\nyou" && r.isComplete)
    }

    @Test func readsUntilTheServerCloses() throws {
        #expect(try reply("HTTP/1.0 200 OK\n\nhello", closed: true).body == Array("hello".utf8))
        #expect(try !reply("HTTP/1.0 200 OK\n\nhello").isComplete)
    }

    @Test func aHeadReplyHasNoBody() throws {
        #expect(try reply("HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\n", bodiless: true).isComplete)
        #expect(try reply("HTTP/1.1 304 Not Modified\r\nContent-Length: 5\r\n\r\n").isComplete)
    }

    @Test func anInterimReplyIsSkipped() throws {
        let r = try reply("HTTP/1.1 103 Early Hints\r\nLink: a\r\n\r\nHTTP/1.1 204 No Content\r\nServer: b\r\n\r\n")
        #expect(r.status == 204 && r.headers == ["server": "b"])
    }

    @Test func repeatedHeadersAreJoined() throws {
        let r = try reply("HTTP/1.1 204 No\r\nVia: a\r\nVia: b\r\nSet-Cookie: one=1; Path=/, x\r\nSet-Cookie: two=2\r\n\r\n")
        #expect(r.headers["via"] == "a, b" && r.cookies == ["one", "two"])
    }

    @Test func aLongBodyIsCut() throws {
        for framing in ["Content-Length: 9223372036854775807\r\n\r\n", "\r\n", "Transfer-Encoding: chunked\r\n\r\n7fffffffffffffff\r\n"] {
            let r = try reply("HTTP/1.1 200 OK\r\n" + framing + String(repeating: "x", count: 2000))
            #expect(r.body.count == 1000 && r.isCut && r.isComplete)
        }
    }

    @Test func whatIsNotHTTPIsRefused() {
        for text in ["SSH-2.0-x\r\n\r\n", "HTTP/1.1\r\n\r\n", "HTTP/1.1 -5 OK\r\n\r\n", "\r\n\r\n", "HTTP/1.1 200 OK\r\nContent-Length: -1\r\n\r\n",
                     "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n-1\r\n", "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n8000000000000000\r\n"] {
            #expect(throws: WebReply.Malformed.self) { try reply(text) }
        }
        #expect(throws: WebReply.Malformed.self) { try reply("HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nhi", closed: true) }
    }

    @Test func headersEnd() {
        let line = Array("X-A: \(String(repeating: "a", count: 6000))\r\n".utf8)
        for endless in [line, Array(repeating: 97, count: 6000), Array("HTTP/1.1 100 Continue\r\n\r\n".utf8)] {
            var r = WebReply(limit: 1000), read = 0
            #expect(throws: WebReply.Malformed.self) {
                try r.append(Array("HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 200 OK\r\n".utf8).prefix(endless.count == 25 ? 25 : 100))
                while read < 1 << 20 { try r.append(endless); read += endless.count }
            }
        }
    }
}
