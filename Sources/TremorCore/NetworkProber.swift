import Darwin
import Foundation

/// Ultra-lightweight native Darwin socket prober (non-privileged ICMP datagram + TCP connect fallback).
public final class NetworkProber: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.tremor.prober", qos: .utility)
    private let processIdentifier = UInt16(truncatingIfNeeded: ProcessInfo.processInfo.processIdentifier)

    private var dnsCache: [String: (addr: in_addr, expiresAt: Date)] = [:]
    private var icmpFailureStreak: Int = 0
    private var icmpPermDenied: Bool = false
    private var preferTCPInAuto: Bool = false
    private var nextAutoRecheckCount: Int = 0

    public init() {}

    public func resetAutoFallback() {
        queue.async {
            self.icmpFailureStreak = 0
            self.icmpPermDenied = false
            self.preferTCPInAuto = false
            self.nextAutoRecheckCount = 0
            self.dnsCache.removeAll()
        }
    }

    public func probe(
        host: String,
        mode: ProbeMode,
        timeoutMs: Int,
        sequence: UInt16,
        pathSatisfied: Bool = true
    ) async -> ProbeSample {
        await withCheckedContinuation { continuation in
            queue.async {
                let sample = self.performProbeSync(
                    host: host,
                    mode: mode,
                    timeoutMs: max(150, timeoutMs),
                    sequence: sequence,
                    pathSatisfied: pathSatisfied
                )
                continuation.resume(returning: sample)
            }
        }
    }

    private func performProbeSync(
        host: String,
        mode: ProbeMode,
        timeoutMs: Int,
        sequence: UInt16,
        pathSatisfied: Bool
    ) -> ProbeSample {
        let now = Date()
        let (cleanHost, explicitPort) = splitHostAndPort(host)

        guard pathSatisfied else {
            let method: ProbeMethod = (mode == .tcp || preferTCPInAuto) ? .tcp : .icmp
            return ProbeSample(timestamp: now, rttMs: nil, sequence: sequence, method: method)
        }

        guard let addr = resolveIPv4(cleanHost) else {
            let method: ProbeMethod = (mode == .tcp || preferTCPInAuto) ? .tcp : .icmp
            return ProbeSample(timestamp: now, rttMs: nil, sequence: sequence, method: method)
        }

        let tcpPort = explicitPort ?? 443

        switch mode {
        case .icmp:
            let res = probeICMP(address: addr, sequence: sequence, timeoutMs: timeoutMs)
            return ProbeSample(
                timestamp: now,
                rttMs: res.rttMs,
                sequence: sequence,
                method: .icmp,
                bytesSent: res.bytesSent,
                bytesReceived: res.bytesReceived
            )

        case .tcp:
            let res = probeTCP(address: addr, port: tcpPort, timeoutMs: timeoutMs)
            return ProbeSample(
                timestamp: now,
                rttMs: res.rttMs,
                sequence: sequence,
                method: .tcp,
                bytesSent: res.bytesSent,
                bytesReceived: res.bytesReceived
            )

        case .auto:
            var sentAccum: UInt64 = 0
            var recvAccum: UInt64 = 0

            if preferTCPInAuto && !icmpPermDenied {
                nextAutoRecheckCount += 1
                if nextAutoRecheckCount >= 30 {
                    nextAutoRecheckCount = 0
                    let icmpTest = probeICMP(address: addr, sequence: sequence, timeoutMs: min(timeoutMs, 700))
                    sentAccum &+= icmpTest.bytesSent
                    recvAccum &+= icmpTest.bytesReceived
                    if let rtt = icmpTest.rttMs {
                        preferTCPInAuto = false
                        icmpFailureStreak = 0
                        return ProbeSample(
                            timestamp: now,
                            rttMs: rtt,
                            sequence: sequence,
                            method: .icmp,
                            bytesSent: sentAccum,
                            bytesReceived: recvAccum
                        )
                    }
                }
            }

            if !preferTCPInAuto && !icmpPermDenied {
                let icmpResult = probeICMP(address: addr, sequence: sequence, timeoutMs: timeoutMs)
                sentAccum &+= icmpResult.bytesSent
                recvAccum &+= icmpResult.bytesReceived

                if let rtt = icmpResult.rttMs {
                    icmpFailureStreak = 0
                    return ProbeSample(
                        timestamp: now,
                        rttMs: rtt,
                        sequence: sequence,
                        method: .icmp,
                        bytesSent: sentAccum,
                        bytesReceived: recvAccum
                    )
                }

                if icmpResult.permissionDenied {
                    icmpPermDenied = true
                    preferTCPInAuto = true
                } else {
                    icmpFailureStreak += 1
                    if icmpFailureStreak >= 3 {
                        // Try TCP once; if TCP reaches the host when ICMP is blocked by Wi-Fi/hotspot, adopt TCP.
                        let tcpRes = probeTCP(address: addr, port: tcpPort, timeoutMs: timeoutMs)
                        sentAccum &+= tcpRes.bytesSent
                        recvAccum &+= tcpRes.bytesReceived
                        if let tcpRtt = tcpRes.rttMs {
                            preferTCPInAuto = true
                            icmpFailureStreak = 0
                            return ProbeSample(
                                timestamp: now,
                                rttMs: tcpRtt,
                                sequence: sequence,
                                method: .tcp,
                                bytesSent: sentAccum,
                                bytesReceived: recvAccum
                            )
                        }
                    }
                }

                if !preferTCPInAuto {
                    return ProbeSample(
                        timestamp: now,
                        rttMs: nil,
                        sequence: sequence,
                        method: .icmp,
                        bytesSent: sentAccum,
                        bytesReceived: recvAccum
                    )
                }
            }

            let tcpRes = probeTCP(address: addr, port: tcpPort, timeoutMs: timeoutMs)
            sentAccum &+= tcpRes.bytesSent
            recvAccum &+= tcpRes.bytesReceived
            return ProbeSample(
                timestamp: now,
                rttMs: tcpRes.rttMs,
                sequence: sequence,
                method: .tcp,
                bytesSent: sentAccum,
                bytesReceived: recvAccum
            )
        }
    }

    private func splitHostAndPort(_ input: String) -> (host: String, port: UInt16?) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ("1.1.1.1", nil) }

        if let colonIndex = trimmed.lastIndex(of: ":"),
           trimmed[..<colonIndex].contains(":") == false {
            let hostPart = String(trimmed[..<colonIndex])
            let portPart = String(trimmed[trimmed.index(after: colonIndex)...])
            if let port = UInt16(portPart), port > 0, !hostPart.isEmpty {
                return (hostPart, port)
            }
        }
        return (trimmed, nil)
    }

    private func resolveIPv4(_ host: String) -> in_addr? {
        var directAddr = in_addr()
        if inet_pton(AF_INET, host, &directAddr) == 1 {
            return directAddr
        }

        let now = Date()
        if let cached = dnsCache[host], cached.expiresAt > now {
            return cached.addr
        }

        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_STREAM

        var resultPtr: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(host, nil, &hints, &resultPtr)
        guard status == 0, let first = resultPtr else {
            return dnsCache[host]?.addr
        }
        defer { freeaddrinfo(first) }

        var ptr: UnsafeMutablePointer<addrinfo>? = first
        while let current = ptr {
            if current.pointee.ai_family == AF_INET,
               let sockaddrPtr = current.pointee.ai_addr {
                let sinPtr = UnsafeRawPointer(sockaddrPtr).assumingMemoryBound(to: sockaddr_in.self)
                let resolved = sinPtr.pointee.sin_addr
                dnsCache[host] = (resolved, now.addingTimeInterval(300))
                return resolved
            }
            ptr = current.pointee.ai_next
        }

        return nil
    }

    private func probeICMP(
        address: in_addr,
        sequence: UInt16,
        timeoutMs: Int
    ) -> (rttMs: Double?, permissionDenied: Bool, bytesSent: UInt64, bytesReceived: UInt64) {
        let fd = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP)
        if fd < 0 {
            let err = errno
            return (nil, err == EPERM || err == EACCES, 0, 0)
        }
        defer { Darwin.close(fd) }

        configureSocket(fd)

        var dest = sockaddr_in()
        dest.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        dest.sin_family = sa_family_t(AF_INET)
        dest.sin_port = 0
        dest.sin_addr = address

        let nonce = UInt32.random(in: 1...UInt32.max)
        let packet = ICMPPacket.buildEchoRequest(
            identifier: processIdentifier,
            sequence: sequence,
            nonce: nonce,
            timestampTag: UInt32(truncatingIfNeeded: clock_gettime_nsec_np(CLOCK_UPTIME_RAW))
        )

        let startNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        let sentBytes = packet.withUnsafeBytes { rawBuf -> Int in
            guard let base = rawBuf.baseAddress else { return -1 }
            return withUnsafePointer(to: &dest) { destPtr in
                destPtr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                    Darwin.sendto(fd, base, packet.count, 0, saPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }

        if sentBytes < 0 {
            let err = errno
            return (nil, err == EPERM || err == EACCES, 0, 0)
        }

        // IP-layer wire size: 20-byte IPv4 header + 20-byte ICMP payload.
        let txWireBytes = UInt64(20 + sentBytes)
        let deadlineNs = startNs + UInt64(timeoutMs) * 1_000_000
        var recvBuffer = [UInt8](repeating: 0, count: 512)

        while true {
            let nowNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            if nowNs >= deadlineNs {
                return (nil, false, txWireBytes, 0)
            }
            let remainingMs = max(1, Int((deadlineNs - nowNs) / 1_000_000))

            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let pollRc = Darwin.poll(&pfd, 1, Int32(remainingMs))
            if pollRc <= 0 {
                if pollRc < 0 && errno == EINTR {
                    continue
                }
                return (nil, false, txWireBytes, 0)
            }

            let readBytes = recvBuffer.withUnsafeMutableBytes { bufPtr -> Int in
                guard let base = bufPtr.baseAddress else { return -1 }
                return Darwin.recvfrom(fd, base, bufPtr.count, 0, nil, nil)
            }

            if readBytes < 0 {
                if errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR {
                    continue
                }
                return (nil, false, txWireBytes, 0)
            }

            let replyData = Data(recvBuffer[0..<readBytes])
            if let parsed = ICMPPacket.parseEchoReply(replyData, expectedNonce: nonce),
               parsed.sequence == sequence {
                let endNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
                let rttMs = Double(endNs - startNs) / 1_000_000.0
                let hasIPv4Header = ((replyData.first ?? 0) >> 4) == 4
                let rxWireBytes = UInt64(readBytes) + (hasIPv4Header ? 0 : 20)
                return (rttMs, false, txWireBytes, rxWireBytes)
            }
        }
    }

    private func probeTCP(
        address: in_addr,
        port: UInt16,
        timeoutMs: Int
    ) -> (rttMs: Double?, bytesSent: UInt64, bytesReceived: UInt64) {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard fd >= 0 else { return (nil, 0, 0) }
        defer { Darwin.close(fd) }

        configureSocket(fd)

        var dest = sockaddr_in()
        dest.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        dest.sin_family = sa_family_t(AF_INET)
        dest.sin_port = port.bigEndian
        dest.sin_addr = address

        let startNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        let connectRc = withUnsafePointer(to: &dest) { destPtr in
            destPtr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                Darwin.connect(fd, saPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }

        if connectRc == 0 {
            let endNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            return (Double(endNs - startNs) / 1_000_000.0, 164, 112)
        }

        guard errno == EINPROGRESS else {
            return (nil, 0, 0)
        }

        var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
        let pollRc = Darwin.poll(&pfd, 1, Int32(timeoutMs))
        guard pollRc > 0 else {
            return (nil, 60, 0)
        }

        var soError: Int32 = 0
        var len = socklen_t(MemoryLayout<Int32>.size)
        let optRc = getsockopt(fd, SOL_SOCKET, SO_ERROR, &soError, &len)
        guard optRc == 0, soError == 0 else {
            return (nil, 60, 0)
        }

        let endNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        return (Double(endNs - startNs) / 1_000_000.0, 164, 112)
    }

    private func configureSocket(_ fd: Int32) {
        let flags = fcntl(fd, F_GETFL, 0)
        if flags >= 0 {
            _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        }
        var noSigPipe: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
    }
}
