import Foundation
import Network

/// Tiny localhost HTTP server that serves a PAC file.
/// Only Steam web/auth domains go through SpoofDPI; CDN downloads stay DIRECT.
final class PacServer: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "local.zapret.pac")
    private let pacBody: Data
    let port: UInt16

    var pacURL: String { "http://127.0.0.1:\(port)/proxy.pac" }

    init(proxyHost: String, proxyPort: Int, pacPort: UInt16 = 18081) throws {
        self.port = pacPort

        let pac = """
        function FindProxyForURL(url, host) {
            host = host.toLowerCase();

            // Downloads / CDN — never through the local proxy
            if (dnsDomainIs(host, ".steamcontent.com") || host === "steamcontent.com" ||
                dnsDomainIs(host, ".steamusercontent.com") ||
                dnsDomainIs(host, ".steamserver.net") || host === "steamserver.net" ||
                dnsDomainIs(host, ".steamchina.com") ||
                host === "cm.steampowered.com" || shExpMatch(host, "*.cm.steampowered.com") ||
                shExpMatch(host, "cm*.steampowered.com") ||
                shExpMatch(host, "*.steampipe.steamcontent.com") ||
                shExpMatch(host, "steampipe*.akamaized.net") ||
                shExpMatch(host, "*.steam-dns.top.comcast.net") ||
                host === "steamcdn-a.akamaihd.net" ||
                host === "st.dl.eccdnx.com" ||
                host === "st.dl.bscstorage.net" ||
                host === "st.dl.pinyuncloud.com") {
                return "DIRECT";
            }

            // Store / Community / auth — through SpoofDPI
            if (dnsDomainIs(host, ".steampowered.com") || host === "steampowered.com" ||
                dnsDomainIs(host, ".steamcommunity.com") || host === "steamcommunity.com" ||
                dnsDomainIs(host, ".steamstatic.com") || host === "steamstatic.com" ||
                dnsDomainIs(host, ".steamgames.com") ||
                dnsDomainIs(host, ".steam-chat.com") ||
                host === "steam.tv") {
                return "PROXY \(proxyHost):\(proxyPort)";
            }

            return "DIRECT";
        }
        """
        self.pacBody = Data(pac.utf8)

        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        listener = try NWListener(using: params, on: NWEndpoint.Port(rawValue: pacPort)!)
    }

    func start() {
        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }
        listener.start(queue: queue)
    }

    func stop() {
        listener.cancel()
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, _ in
            guard let self else {
                connection.cancel()
                return
            }
            // Ignore request body; always serve the PAC.
            let headers = """
            HTTP/1.1 200 OK\r
            Content-Type: application/x-ns-proxy-autoconfig\r
            Content-Length: \(self.pacBody.count)\r
            Connection: close\r
            Cache-Control: no-cache\r
            \r

            """
            var response = Data(headers.utf8)
            response.append(self.pacBody)
            connection.send(content: response, completion: .contentProcessed { _ in
                connection.cancel()
            })
            _ = data
        }
    }
}
