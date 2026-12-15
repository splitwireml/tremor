import Foundation

public struct ParsedEchoReply: Sendable, Equatable {
    public let identifier: UInt16
    public let sequence: UInt16
    public let nonce: UInt32
    public let ttl: UInt8?

    public init(identifier: UInt16, sequence: UInt16, nonce: UInt32, ttl: UInt8?) {
        self.identifier = identifier
        self.sequence = sequence
        self.nonce = nonce
        self.ttl = ttl
    }
}

/// Minimal 20-byte ICMP Echo packet encoder/decoder with Darwin IPv4 header stripping.
public enum ICMPPacket {
    private static let echoRequestType: UInt8 = 8
    private static let echoReplyType: UInt8 = 0
    private static let magic: (UInt8, UInt8, UInt8, UInt8) = (0x54, 0x52, 0x4D, 0x52) // "TRMR"

    /// Computes RFC 1071 16-bit one's complement checksum.
    public static func internetChecksum(_ data: Data) -> UInt16 {
        var sum: UInt32 = 0
        var idx = data.startIndex

        while idx < data.endIndex - 1 {
            let high = UInt32(data[idx]) << 8
            let low = UInt32(data[data.index(after: idx)])
            sum &+= (high | low)
            idx = data.index(idx, offsetBy: 2)
        }

        if idx < data.endIndex {
            sum &+= UInt32(data[idx]) << 8
        }

        while (sum >> 16) != 0 {
            sum = (sum & 0xFFFF) &+ (sum >> 16)
        }

        return ~UInt16(sum & 0xFFFF)
    }

    /// Builds a 20-byte ICMP Echo Request: 8-byte header + 4-byte "TRMR" magic + 4-byte nonce + 4-byte timestamp tag.
    public static func buildEchoRequest(
        identifier: UInt16,
        sequence: UInt16,
        nonce: UInt32,
        timestampTag: UInt32 = 0
    ) -> Data {
        var packet = Data(count: 20)
        packet[0] = echoRequestType
        packet[1] = 0 // code
        packet[2] = 0 // checksum hi
        packet[3] = 0 // checksum lo
        packet[4] = UInt8((identifier >> 8) & 0xFF)
        packet[5] = UInt8(identifier & 0xFF)
        packet[6] = UInt8((sequence >> 8) & 0xFF)
        packet[7] = UInt8(sequence & 0xFF)

        packet[8] = magic.0
        packet[9] = magic.1
        packet[10] = magic.2
        packet[11] = magic.3

        packet[12] = UInt8((nonce >> 24) & 0xFF)
        packet[13] = UInt8((nonce >> 16) & 0xFF)
        packet[14] = UInt8((nonce >> 8) & 0xFF)
        packet[15] = UInt8(nonce & 0xFF)

        packet[16] = UInt8((timestampTag >> 24) & 0xFF)
        packet[17] = UInt8((timestampTag >> 16) & 0xFF)
        packet[18] = UInt8((timestampTag >> 8) & 0xFF)
        packet[19] = UInt8(timestampTag & 0xFF)

        let checksum = internetChecksum(packet)
        packet[2] = UInt8((checksum >> 8) & 0xFF)
        packet[3] = UInt8(checksum & 0xFF)

        return packet
    }

    /// Parses an ICMP Echo Reply, stripping the IPv4 header when returned by Darwin `SOCK_DGRAM` `IPPROTO_ICMP` sockets.
    public static func parseEchoReply(_ data: Data, expectedNonce: UInt32? = nil) -> ParsedEchoReply? {
        guard !data.isEmpty else { return nil }

        let baseIndex = data.startIndex
        let firstByte = data[baseIndex]
        let version = firstByte >> 4

        var icmpOffset = 0
        var ttl: UInt8?

        if version == 4 {
            let ihl = Int(firstByte & 0x0F) * 4
            guard ihl >= 20, data.count >= ihl + 16 else {
                return nil
            }
            icmpOffset = ihl
            ttl = data[data.index(baseIndex, offsetBy: 8)]
        } else {
            guard data.count >= 16 else {
                return nil
            }
        }

        let icmp = data[data.index(baseIndex, offsetBy: icmpOffset)..<data.endIndex]
        let start = icmp.startIndex

        let type = icmp[start]
        let code = icmp[icmp.index(start, offsetBy: 1)]
        guard type == echoReplyType, code == 0 else {
            return nil
        }

        // Verify Tremor payload magic ("TRMR") so unrelated system ICMP traffic is ignored.
        guard icmp[icmp.index(start, offsetBy: 8)] == magic.0,
              icmp[icmp.index(start, offsetBy: 9)] == magic.1,
              icmp[icmp.index(start, offsetBy: 10)] == magic.2,
              icmp[icmp.index(start, offsetBy: 11)] == magic.3 else {
            return nil
        }

        // Read bytes one at a time: a single long shift-and-or expression times out
        // the Swift type checker on CI ("unable to type-check this expression").
        func byte(_ offset: Int) -> UInt8 {
            icmp[icmp.index(start, offsetBy: offset)]
        }
        func uint16(at offset: Int) -> UInt16 {
            let high = UInt16(byte(offset))
            let low = UInt16(byte(offset + 1))
            return (high << 8) | low
        }
        let identifier: UInt16 = uint16(at: 4)
        let sequence: UInt16 = uint16(at: 6)
        let nonceHigh = UInt32(uint16(at: 12))
        let nonceLow = UInt32(uint16(at: 14))
        let nonce: UInt32 = (nonceHigh << 16) | nonceLow

        if let expectedNonce, nonce != expectedNonce {
            return nil
        }

        return ParsedEchoReply(
            identifier: identifier,
            sequence: sequence,
            nonce: nonce,
            ttl: ttl
        )
    }
}
