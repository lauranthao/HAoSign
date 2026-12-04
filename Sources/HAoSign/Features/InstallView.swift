import SwiftUI
import UniformTypeIdentifiers

/// After a successful sign: install the signed IPA on this phone, or
/// export it to Files and install it with TrollStore.
struct InstallView: View {
    @StateObject private var session = InstallSession()

    let signedIPAURL: URL
    let bundleID: String
    let name: String
    let version: String

    @State private var showingExporter = false
    @State private var showingShareSheet = false

    var body: some View {
        NavigationStack {
            List {
                Section("安装到手机") {
                    Text("通过本机安装服务安装。安装时不要切出 HAoSign，也不要锁屏，服务停了安装就会断。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    switch session.state {
                    case .idle:
                        Button("安装到手机") {
                            session.start(
                                ipaURL: signedIPAURL,
                                bundleID: bundleID,
                                name: name,
                                version: version
                            )
                        }
                    case .installing(let port):
                        HStack {
                            ProgressView()
                            Text("正在安装（本机端口 \(port)）……")
                        }
                        Button("停止安装服务", role: .destructive) {
                            session.stop()
                        }
                    case .failed(let message):
                        Text(message)
                            .foregroundStyle(.red)
                        Button("再试一次") {
                            session.start(
                                ipaURL: signedIPAURL,
                                bundleID: bundleID,
                                name: name,
                                version: version
                            )
                        }
                    }
                    if case .failed = session.state {
                        Text("如果一直装不上，改用下面的导出方式，用 TrollStore 安装。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("导出（TrollStore）") {
                    Button("导出到“文件”") {
                        showingExporter = true
                    }
                    Button("分享…") {
                        showingShareSheet = true
                    }
                    Text("导出后，在“文件”里点开 IPA，选 TrollStore 打开安装。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("安装")
            .navigationBarTitleDisplayMode(.inline)
            .fileExporter(
                isPresented: $showingExporter,
                document: SingleFileDocument(url: signedIPAURL),
                contentType: UTType("com.apple.itunes.ipa") ?? .data,
                defaultFilename: signedIPAURL.lastPathComponent
            ) { _ in }
            .sheet(isPresented: $showingShareSheet) {
                ShareSheet(items: [signedIPAURL])
            }
            .onDisappear {
                session.stop()
            }
        }
    }
}

/// File wrapper so .fileExporter can export one existing file.
private struct SingleFileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }

    let url: URL

    init(url: URL) {
        self.url = url
    }

    init(configuration: ReadConfiguration) throws {
        throw CocoaError(.fileReadUnknown)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try FileWrapper(url: url)
    }
}
