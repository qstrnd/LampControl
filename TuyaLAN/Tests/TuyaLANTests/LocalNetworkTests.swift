import Testing
@testable import TuyaLAN

struct LocalNetworkTests {
    @Test func listsEveryOtherAddress() {
        let hosts = LocalNetwork(address: 0xc0a8_011f, mask: 0xffff_ff00).hosts  // 192.168.1.31/24
        #expect(hosts.count == 253)
        #expect(hosts.first == "192.168.1.1" && hosts.last == "192.168.1.254")
        #expect(!hosts.contains("192.168.1.31"))
    }

    @Test func searchesOnlyNearbyPartOfLargeNetworks() {
        let hosts = LocalNetwork(address: 0x0a01_0203, mask: 0xff00_0000).hosts  // 10.1.2.3/8
        #expect(hosts.count == 253)
        #expect(hosts.allSatisfy { $0.hasPrefix("10.1.2.") })
        #expect(LocalNetwork(address: 0x0a01_0203, mask: 0xffff_fc00).hosts.count == 1021)
    }

    @Test(arguments: [0xffff_ffff, 0xffff_fffe] as [UInt32])
    func networksWithoutOtherHosts(mask: UInt32) {
        #expect(LocalNetwork(address: 0x0a01_0203, mask: mask).hosts.isEmpty)
    }
}
