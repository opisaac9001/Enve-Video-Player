import Foundation

nonisolated struct EmbyDiscoveredServer: Identifiable, Sendable {
    let name: String
    let address: String
    let id: String?
}

// Emby LAN discovery: broadcasts "who is EmbyServer?" on UDP 7359 and collects
// the JSON replies ({Address, Id, Name}). Plain BSD sockets — no entitlement
// needed, only the local-network privacy prompt.
final class EmbyDiscoveryService {
    func discover(timeout: TimeInterval = 3) async -> [EmbyDiscoveredServer] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: Self.broadcast(timeout: timeout))
            }
        }
    }

    private nonisolated static func broadcast(timeout: TimeInterval) -> [EmbyDiscoveredServer] {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return [] }
        defer { close(fd) }

        var enable: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &enable, socklen_t(MemoryLayout<Int32>.size))
        var tv = timeval(tv_sec: 0, tv_usec: 500_000)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(UInt16(7359).bigEndian)
        addr.sin_addr = in_addr(s_addr: in_addr_t(0xFFFFFFFF)) // 255.255.255.255

        let message = Array("who is EmbyServer?".utf8)
        let sent = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                sendto(fd, message, message.count, 0, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard sent == message.count else { return [] }

        var found: [String: EmbyDiscoveredServer] = [:]
        var order: [String] = []
        var buffer = [UInt8](repeating: 0, count: 4096)
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let received = recv(fd, &buffer, buffer.count, 0)
            guard received > 0, let server = decode(Data(buffer[0..<received])) else { continue }
            if found[server.address] == nil { order.append(server.address) }
            found[server.address] = server
        }
        return order.compactMap { found[$0] }
    }

    private nonisolated static func decode(_ data: Data) -> EmbyDiscoveredServer? {
        struct Reply: Decodable {
            let Address: String?
            let Id: String?
            let Name: String?
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data),
              var address = reply.Address else { return nil }
        while address.hasSuffix("/") { address.removeLast() }
        return EmbyDiscoveredServer(name: reply.Name ?? "Emby Server", address: address, id: reply.Id)
    }
}
