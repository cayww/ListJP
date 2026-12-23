import Foundation
import Network

/// 在 App 启动时主动触发一次本地网络访问，让系统尽早弹出「允许访问本地网络」授权框。
///
/// iOS 没有公开的本地网络权限请求 API（不同于相机/相册），弹窗只能由一次真实的
/// 本地网络出站连接触发。这里向常见网关地址发起轻量 TCP 探测：只要流量发往本地
/// 网段，系统就会弹出授权框，无论连接是否成功。
///
/// 音频直链走公网 Gitee，本探测仅用于尽早弹出授权框，探测失败不影响任何功能。
final class LocalNetworkAuthorizer {
    static let shared = LocalNetworkAuthorizer()

    private let requestedKey = "didTriggerLocalNetworkPrompt"
    private var probes: [NWConnection] = []

    /// 每个安装周期只触发一次，避免每次启动重复探测。
    func promptIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: requestedKey) else { return }
        UserDefaults.standard.set(true, forKey: requestedKey)
        probeLocalNetwork()
    }

    private func probeLocalNetwork() {
        let targets: [(String, UInt16)] = [
            ("192.168.1.1", 80),
            ("192.168.0.1", 80),
            ("10.0.0.1", 80),
        ]
        for (host, port) in targets {
            guard let nwPort = NWEndpoint.Port(rawValue: port) else { continue }
            let connection = NWConnection(
                to: .hostPort(host: .init(host), port: nwPort),
                using: .tcp
            )
            probes.append(connection)
            connection.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready, .failed, .cancelled:
                    connection.stateUpdateHandler = nil
                    connection.cancel()
                    self?.probes.removeAll { $0 === connection }
                default:
                    break
                }
            }
            connection.start(queue: .global(qos: .utility))
        }
    }
}
