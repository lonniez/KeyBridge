import Foundation
import Darwin
import SystemConfiguration

/// 局域网地址候选信息
public struct NetworkAddressInfo: Sendable, Equatable {
    public let interfaceName: String
    public let ipAddress: String
    public let isPrimaryWiFiOrEthernet: Bool

    public init(interfaceName: String, ipAddress: String, isPrimaryWiFiOrEthernet: Bool) {
        self.interfaceName = interfaceName
        self.ipAddress = ipAddress
        self.isPrimaryWiFiOrEthernet = isPrimaryWiFiOrEthernet
    }
}

public enum NetworkUtils {
    /// 获取本机适合给同局域网 iPhone 访问的 IPv4 地址列表（优先物理 Wi-Fi/以太网，排除 VPN/虚拟网卡）
    public static func localIPv4Addresses() -> [NetworkAddressInfo] {
        var results: [NetworkAddressInfo] = []
        var ifaddrPointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPointer) == 0, let firstAddr = ifaddrPointer else {
            return []
        }
        defer { freeifaddrs(ifaddrPointer) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            defer { ptr = current.pointee.ifa_next }

            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isRunning = (flags & IFF_RUNNING) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            guard isUp, isRunning, !isLoopback, let addr = current.pointee.ifa_addr else {
                continue
            }
            guard addr.pointee.sa_family == UInt8(AF_INET) else {
                continue
            }

            let ifName = String(cString: current.pointee.ifa_name)
            // 排除常见虚拟/隧道/点对点网卡（VPN、代理 utun、AirDrop awdl、桥接等）
            let excludedPrefixes = ["lo", "utun", "awdl", "llw", "bridge", "anpi", "ap", "gif", "stf", "ipsec", "ppp"]
            if excludedPrefixes.contains(where: { ifName.hasPrefix($0) }) {
                continue
            }

            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let result = getnameinfo(
                addr,
                socklen_t(addr.pointee.sa_len),
                &hostname,
                socklen_t(hostname.count),
                nil,
                0,
                NI_NUMERICHOST
            )
            guard result == 0 else { continue }
            let ipBytes = hostname.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
            let ip = String(decoding: ipBytes, as: UTF8.self)
            // 排除 link-local 169.254.x.x 及代理常见 Fake-IP 网段
            if ip.hasPrefix("169.254.") || ip.hasPrefix("198.18.") || ip.hasPrefix("198.19.") {
                continue
            }

            let isPrimary = ifName == "en0" || ifName == "en1"
            results.append(NetworkAddressInfo(
                interfaceName: ifName,
                ipAddress: ip,
                isPrimaryWiFiOrEthernet: isPrimary
            ))
        }

        return sortAddresses(results)
    }

    /// 严格弱序排序函数（公开以便测试多 IP 同网卡场景）
    public static func sortAddresses(_ items: [NetworkAddressInfo]) -> [NetworkAddressInfo] {
        items.sorted { lhs, rhs in
            if lhs.interfaceName != rhs.interfaceName {
                if lhs.interfaceName == "en0" { return true }
                if rhs.interfaceName == "en0" { return false }
                if lhs.isPrimaryWiFiOrEthernet != rhs.isPrimaryWiFiOrEthernet {
                    return lhs.isPrimaryWiFiOrEthernet
                }
                return lhs.interfaceName < rhs.interfaceName
            }
            return lhs.ipAddress < rhs.ipAddress
        }
    }

    /// 获取最推荐的局域网 IPv4 地址
    public static func primaryLocalIPv4() -> String? {
        localIPv4Addresses().first?.ipAddress
    }

    /// 获取本机 Bonjour 局域网主机名（例如 "My-MacBook.local"）
    public static func bonjourHostName() -> String {
        if let localName = SCDynamicStoreCopyLocalHostName(nil) as String?, !localName.isEmpty {
            return "\(localName).local"
        }
        let host = ProcessInfo.processInfo.hostName
        if host.hasSuffix(".local") {
            return host
        }
        return "\(host).local"
    }

    /// 获取可读的 Mac 计算机名称（例如 "My MacBook Pro"），不调用已弃用的 Host.current()
    public static func computerDisplayName() -> String {
        if let name = SCDynamicStoreCopyComputerName(nil, nil) as String?, !name.isEmpty {
            return name
        }
        let host = ProcessInfo.processInfo.hostName
        return host.replacingOccurrences(of: ".local", with: "").isEmpty ? "Mac" : host.replacingOccurrences(of: ".local", with: "")
    }

    /// 生成 6 位易读安全配对码（32 字符字母数字表，避开易混淆的 0/O/1/I/L）
    public static func generatePairingToken(length: Int = 6) -> String {
        let alphabet = Array("23456789ABCDEFGHJKLMNPQRSTUVWXYZ")
        var rng = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in alphabet.randomElement(using: &rng)! })
    }
}
