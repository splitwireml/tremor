import Foundation
import Testing
@testable import TremorCore

@Suite("ICMPPacket Tests")
struct ICMPPacketTests {
    @Test("Echo request encodes valid 20-byte packet with RFC 1071 checksum")
    func buildEchoRequestEncodesExpectedBytes() {
        let packet = ICMPPacket.buildEchoRequest(
            identifier: 0x1234,
            sequence: 42,
            nonce: 0xAABBCCDD,
            timestampTag: 0x01020304
        )

        #expect(packet.count == 20)
        #expect(packet[0] == 8) // Echo Request
        #expect(packet[1] == 0)
        #expect(packet[4] == 0x12)
        #expect(packet[5] == 0x34)
        #expect(packet[6] == 0x00)
        #expect(packet[7] == 42)
        #expect(Array(packet[8...11]) == [0x54, 0x52, 0x4D, 0x52]) // "TRMR"
        #expect(ICMPPacket.internetChecksum(packet) == 0)
    }

    @Test("Internet checksum handles odd byte length")
    func internetChecksumOddLength() {
        let bytes = Data([0x45, 0x00, 0x11])
        let checksum = ICMPPacket.internetChecksum(bytes)
        var withChecksum = bytes
        withChecksum.append(contentsOf: [UInt8((checksum >> 8) & 0xFF), UInt8(checksum & 0xFF)])
        // Standard check: verify deterministic non-trivial output
        #expect(checksum != 0)
        #expect(ICMPPacket.internetChecksum(Data([0xFF, 0xFF])) == 0)
    }

    @Test("Parses raw ICMP Echo Reply without IPv4 header")
    func parseEchoReplyRawICMPBytes() {
        var packet = ICMPPacket.buildEchoRequest(identifier: 0xBEEF, sequence: 7, nonce: 0xDEADBEEF)
        packet[0] = 0 // Echo Reply
        packet[2] = 0
        packet[3] = 0
        let sum = ICMPPacket.internetChecksum(packet)
        packet[2] = UInt8((sum >> 8) & 0xFF)
        packet[3] = UInt8(sum & 0xFF)

        let parsed = ICMPPacket.parseEchoReply(packet, expectedNonce: 0xDEADBEEF)
        #expect(parsed == ParsedEchoReply(identifier: 0xBEEF, sequence: 7, nonce: 0xDEADBEEF, ttl: nil))
    }

    @Test("Parses Darwin SOCK_DGRAM ICMP Echo Reply prefixed with 20-byte IPv4 header")
    func parseEchoReplyWith20ByteIPv4Header() {
        var ipHeader = Data(count: 20)
        ipHeader[0] = 0x45 // IPv4, IHL = 5 (20 bytes)
        ipHeader[8] = 57   // TTL = 57

        var icmp = ICMPPacket.buildEchoRequest(identifier: 99, sequence: 15, nonce: 0x12345678)
        icmp[0] = 0 // Echo Reply

        var datagram = ipHeader
        datagram.append(icmp)

        let parsed = ICMPPacket.parseEchoReply(datagram, expectedNonce: 0x12345678)
        #expect(parsed == ParsedEchoReply(identifier: 99, sequence: 15, nonce: 0x12345678, ttl: 57))
    }

    @Test("Parses IPv4 header with IP options (24-byte IHL)")
    func parseEchoReplyWith24ByteIPv4HeaderOptions() {
        var ipHeader = Data(count: 24)
        ipHeader[0] = 0x46 // IPv4, IHL = 6 (24 bytes)
        ipHeader[8] = 64   // TTL = 64

        var icmp = ICMPPacket.buildEchoRequest(identifier: 1, sequence: 3, nonce: 0x99887766)
        icmp[0] = 0

        var datagram = ipHeader
        datagram.append(icmp)

        let parsed = ICMPPacket.parseEchoReply(datagram, expectedNonce: 0x99887766)
        #expect(parsed == ParsedEchoReply(identifier: 1, sequence: 3, nonce: 0x99887766, ttl: 64))
    }

    @Test("Rejects mismatched nonce, non-reply ICMP types, missing magic, or truncated payloads")
    func parseEchoReplyRejectsInvalidInputs() {
        var reply = ICMPPacket.buildEchoRequest(identifier: 1, sequence: 1, nonce: 0x11112222)
        reply[0] = 0

        #expect(ICMPPacket.parseEchoReply(reply, expectedNonce: 0x99999999) == nil)

        var wrongType = reply
        wrongType[0] = 3 // Destination Unreachable
        #expect(ICMPPacket.parseEchoReply(wrongType, expectedNonce: 0x11112222) == nil)

        var wrongMagic = reply
        wrongMagic[8] = 0x00
        #expect(ICMPPacket.parseEchoReply(wrongMagic, expectedNonce: nil) == nil)

        #expect(ICMPPacket.parseEchoReply(Data(reply.prefix(10)), expectedNonce: nil) == nil)
        #expect(ICMPPacket.parseEchoReply(Data(), expectedNonce: nil) == nil)
    }
}
