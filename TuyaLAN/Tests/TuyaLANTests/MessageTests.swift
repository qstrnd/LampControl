import Foundation
import Testing
@testable import TuyaLAN

struct MessageTests {
    let vectors = Vectors.shared

    @Test func queryMatchesTinyTuya() throws {
        let request = try vectors.request("query")
        #expect(Command.query == request.command)
        #expect(Message.query == request.payload.data)
    }

    @Test("Control payloads match TinyTuya", arguments: Vectors.shared.requests.filter { $0.dps != nil })
    func control(request: Vectors.Request) throws {
        let points = try #require(request.dps)
        #expect(Command.control == request.command)
        #expect(try Message.control(points, timestamp: vectors.timestamp) == request.payload.data)
    }

    @Test("Replies decode to the same values as in TinyTuya", arguments: Vectors.shared.replies)
    func reply(reply: Vectors.Reply) throws {
        let frame = try Frame(decoding: reply.frame.data, key: vectors.symmetricKey)
        let (code, body) = try Message.splitReturnCode(frame.payload)
        #expect(frame.command == reply.command)
        #expect(code == reply.returnCode)
        if let expected = reply.dps {
            #expect(try Message.dataPoints(from: body) == expected)
        } else {
            #expect(throws: TuyaError.unexpectedPayload) { try Message.dataPoints(from: body) }
        }
    }

    @Test func skipsValuesOfUnknownTypes() throws {
        let body = Data(#"{"dps":{"20":true,"98":null,"99":[1]}}"#.utf8)
        #expect(try Message.dataPoints(from: body) == ["20": .bool(true)])
    }

    @Test func rejectsPayloadWithoutReturnCode() {
        #expect(throws: TuyaError.unexpectedPayload) { try Message.splitReturnCode(Data([0, 0, 0])) }
    }
}
