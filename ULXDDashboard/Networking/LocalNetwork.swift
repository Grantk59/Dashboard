import Foundation
import Darwin

/// The phone's IPv4 address and subnet on Wi-Fi (or wired ethernet adapter).
struct LocalSubnet: Equatable {
    let address: UInt32   // host byte order
    let netmask: UInt32

    var addressString: String { Self.string(address) }
    var cidr: Int { netmask.nonzeroBitCount }
    var description: String { "\(Self.string(address & netmask))/\(cidr)" }

    /// Every host address in the subnet except our own, network and broadcast.
    /// Large subnets are clamped to the /22 around our own address (1022 hosts) to keep scans fast.
    func hostAddresses() -> [String] {
        let mask = cidr < 22 ? UInt32(0xFFFF_FC00) : netmask
        let network = address & mask
        let broadcast = network | ~mask
        guard broadcast > network + 1 else { return [] }
        return ((network + 1)..<broadcast)
            .filter { $0 != address }
            .map(Self.string)
    }

    static func string(_ a: UInt32) -> String {
        "\(a >> 24 & 0xFF).\(a >> 16 & 0xFF).\(a >> 8 & 0xFF).\(a & 0xFF)"
    }

    /// Finds the first private IPv4 interface, preferring Wi-Fi (en0).
    static func current() -> LocalSubnet? {
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr else { return nil }
        defer { freeifaddrs(ifaddrPtr) }

        var candidates: [(name: String, subnet: LocalSubnet)] = []
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let ifa = ptr.pointee
            let flags = Int32(ifa.ifa_flags)
            guard let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
                  let mask = ifa.ifa_netmask,
                  flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }

            let name = String(cString: ifa.ifa_name)
            // en* = Wi-Fi / USB ethernet. Skip cellular (pdp_ip*), VPN (utun*), etc.
            guard name.hasPrefix("en") else { continue }

            let ip = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            let nm = mask.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            // Skip link-local 169.254.x.x unless that's all there is (ULX-D falls back to it with no DHCP).
            candidates.append((name, LocalSubnet(address: ip, netmask: nm)))
        }

        func isLinkLocal(_ s: LocalSubnet) -> Bool { s.address >> 16 == 0xA9FE }
        return candidates.first(where: { $0.name == "en0" && !isLinkLocal($0.subnet) })?.subnet
            ?? candidates.first(where: { !isLinkLocal($0.subnet) })?.subnet
            ?? candidates.first?.subnet
    }
}
