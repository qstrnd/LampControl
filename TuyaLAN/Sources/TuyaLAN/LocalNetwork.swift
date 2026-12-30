import Foundation

/// The IPv4 network that this device is connected to over Wi-Fi.
public struct LocalNetwork: Equatable, Sendable {
    let address: UInt32
    let mask: UInt32

    /// Larger networks are searched only in the /24 part around this device.
    private static let maximumHostCount = 1022

    init(address: UInt32, mask: UInt32) {
        self.address = address
        self.mask = mask
    }

    /// All addresses another device could have.
    public var hosts: [String] {
        let mask = ~mask <= UInt32(Self.maximumHostCount) + 1 ? mask : 0xffff_ff00
        let first = address & mask, last = first | ~mask
        guard last - first >= 2 else { return [] }
        return (first + 1..<last).filter { $0 != address }.map(Self.text)
    }

    /// Nil without a Wi-Fi (or, on a Mac, Ethernet) connection.
    public static func current() -> LocalNetwork? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        let candidates = sequence(first: list, next: { $0?.pointee.ifa_next }).compactMap { item -> (String, LocalNetwork)? in
            guard let interface = item?.pointee, interface.ifa_flags & UInt32(IFF_UP) != 0,
                  let address = ipv4(interface.ifa_addr), let mask = ipv4(interface.ifa_netmask),
                  address >> 16 != 0xa9fe else { return nil }  // 169.254.x.x: no real network
            let name = String(cString: interface.ifa_name)
            return name.hasPrefix("en") ? (name, LocalNetwork(address: address, mask: mask)) : nil
        }
        return candidates.min { $0.0 < $1.0 }?.1
    }

    private static func ipv4(_ pointer: UnsafeMutablePointer<sockaddr>?) -> UInt32? {
        guard let pointer, pointer.pointee.sa_family == sa_family_t(AF_INET) else { return nil }
        return pointer.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
            UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
        }
    }

    private static func text(_ address: UInt32) -> String {
        [24, 16, 8, 0].map { String(address >> $0 & 0xff) }.joined(separator: ".")
    }
}
