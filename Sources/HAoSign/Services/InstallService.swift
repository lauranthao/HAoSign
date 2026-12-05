import Foundation
import Network
import UIKit

/// The OTA install manifest, built through the public manifest generator.
///
/// The generator (api.palera.in/genPlist) takes the app's bundle ID, name,
/// version and the URL where the IPA can be downloaded, and returns a
/// manifest plist on the fly. iOS fetches that manifest over HTTPS, then
/// downloads the IPA from the URL inside it — which is the local server
/// below, running on this phone.
enum InstallManifest {
    /// The manifest URL for an IPA served at `ipaURL`.
    static func manifestURL(
        bundleID: String,
        name: String,
        version: String,
        ipaURL: URL
    ) -> URL? {
        var components = URLComponents(string: "https://api.palera.in/genPlist")
        components?.queryItems = [
            URLQueryItem(name: "bundleid", value: bundleID),
            URLQueryItem(name: "name", value: name),
            URLQueryItem(name: "version", value: version),
            URLQueryItem(name: "fetchurl", value: ipaURL.absoluteString),
        ]
        return components?.url
    }

    /// The itms-services URL that makes iOS install from `manifestURL`.
    /// The manifest URL is encoded twice: once for its own query string,
    /// once so it survives as a single value inside the itms-services URL.
    static func itmsServicesURL(manifestURL: URL) -> URL? {
        let once = manifestURL.absoluteString
            .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let twice = once
            .addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        return URL(string: "itms-services://?action=download-manifest&url=\(twice)")
    }
}

/// A tiny HTTP server that serves one IPA file on the loopback interface.
///
/// No TLS, no entitlements: it only answers GET for the file it was given.
/// The phone fetches the IPA from itself at http://127.0.0.1:<port>/…,
/// which is why the server has to stay running until the install finishes.
final class LocalInstallServer {
    private let fileURL: URL
    private let fileName: String
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.haostudio.sign.install-server")
    private(set) var port: Int = 0

    var isRunning: Bool { listener != nil }

    /// The URL the device itself uses to download the file.
    var downloadURL: URL? {
        guard port > 0 else { return nil }
        var components = URLComponents()
        components.scheme = "http"
        components.host = "127.0.0.1"
        components.port = port
        components.path = "/" + fileName
        return components.url
    }

    init(fileURL: URL) {
        self.fileURL = fileURL
        self.fileName = fileURL.lastPathComponent
    }

    func start() throws {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        let listener = try NWListener(using: parameters, on: .any)
        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }
        listener.stateUpdateHandler = { [weak self] state in
            if case .ready = state {
                self?.port = Int(listener.port?.rawValue ?? 0)
            }
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    func stop() {
        listener?.cancel()
        listener = nil
        port = 0
    }

    // MARK: - Connection handling

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }
            if let data, let request = String(data: data, encoding: .utf8) {
                // Request line: "GET /<file> HTTP/1.1". The path arrives
                // percent-encoded (file names can contain spaces), so
                // decode it before comparing.
                let requestLine = request.components(separatedBy: "\r\n").first ?? ""
                let parts = requestLine.split(separator: " ")
                if parts.count >= 2, parts[0] == "GET" {
                    let rawPath = String(parts[1])
                    let path = rawPath.removingPercentEncoding ?? rawPath
                    if path == "/\(self.fileName)" {
                        self.sendFile(on: connection)
                        return
                    }
                }
                self.sendNotFound(on: connection)
            } else if error == nil, !isComplete {
                // Not the request we serve: answer 404 and close.
                self.sendNotFound(on: connection)
            } else {
                connection.cancel()
            }
        }
    }

    private func sendNotFound(on connection: NWConnection) {
        let body = "Not found"
        let response = "HTTP/1.1 404 Not Found\r\nContent-Type: text/plain\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
        connection.send(content: response.data(using: .utf8), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func sendFile(on connection: NWConnection) {
        guard
            let handle = try? FileHandle(forReadingFrom: fileURL),
            let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
            let size = attributes[.size] as? NSNumber
        else {
            sendNotFound(on: connection)
            return
        }
        let headers = "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Length: \(size.intValue)\r\nConnection: close\r\n\r\n"
        connection.send(content: headers.data(using: .utf8), completion: .contentProcessed { [weak self] _ in
            self?.sendChunks(handle: handle, on: connection)
        })
    }

    private func sendChunks(handle: FileHandle, on connection: NWConnection) {
        queue.async { [weak self] in
            guard let self else {
                try? handle.close()
                connection.cancel()
                return
            }
            do {
                guard let chunk = try handle.read(upToCount: 64 * 1024), !chunk.isEmpty else {
                    try? handle.close()
                    connection.cancel()
                    return
                }
                connection.send(content: chunk, completion: .contentProcessed { _ in
                    self.sendChunks(handle: handle, on: connection)
                })
            } catch {
                try? handle.close()
                connection.cancel()
            }
        }
    }
}

/// One server-install attempt: starts the local server, builds the
/// itms-services link, and hands both to the UI. The view keeps this
/// object alive (and the server running) until the user stops it.
@MainActor
final class InstallSession: ObservableObject {
    enum State: Equatable {
        case idle
        /// The server is up and iOS was asked to install.
        case installing(port: Int)
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var itmsURL: URL?

    private var server: LocalInstallServer?

    enum InstallError: LocalizedError {
        case serverFailed(String)
        case manifestFailed
        case cannotOpenInstaller

        var errorDescription: String? {
            switch self {
            case .serverFailed(let detail):
                "启动安装服务失败：\(detail)"
            case .manifestFailed:
                "生成安装清单失败，请检查网络后重试。"
            case .cannotOpenInstaller:
                "打不开系统安装，请重试，或者改用导出到 TrollStore 安装。"
            }
        }
    }

    /// Start serving `ipaURL` and ask iOS to install it.
    func start(ipaURL: URL, bundleID: String, name: String, version: String) {
        stop()
        let server = LocalInstallServer(fileURL: ipaURL)
        do {
            try server.start()
        } catch {
            state = .failed(InstallError.serverFailed(error.localizedDescription).localizedDescription)
            return
        }
        // The listener picks its port asynchronously; wait briefly for it.
        Task {
            for _ in 0..<50 {
                if let downloadURL = server.downloadURL,
                   let manifest = InstallManifest.manifestURL(
                    bundleID: bundleID, name: name, version: version, ipaURL: downloadURL
                   ),
                   let itms = InstallManifest.itmsServicesURL(manifestURL: manifest) {
                    self.server = server
                    self.itmsURL = itms
                    self.state = .installing(port: server.port)
                    let opened = await UIApplication.shared.open(itms)
                    if !opened {
                        server.stop()
                        self.server = nil
                        self.itmsURL = nil
                        self.state = .failed(
                            InstallError.cannotOpenInstaller.localizedDescription
                        )
                    }
                    return
                }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            server.stop()
            self.state = .failed(InstallError.serverFailed("没能拿到本地端口。").localizedDescription)
        }
    }

    func stop() {
        server?.stop()
        server = nil
        itmsURL = nil
        state = .idle
    }
}
