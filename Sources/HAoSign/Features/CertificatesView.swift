import SwiftUI
import UniformTypeIdentifiers

struct CertificatesView: View {
    @ObservedObject private var store = CertificateStore.shared
    @EnvironmentObject private var router: IncomingFileRouter
    @State private var showingImport = false
    @State private var importP12URL: URL?
    @State private var importProvisionURL: URL?

    var body: some View {
        NavigationStack {
            Group {
                if store.certificates.isEmpty {
                    PlaceholderView(
                        systemImage: "key.fill",
                        title: "还没有证书",
                        message: "在这里导入 .p12 证书和描述文件，之后签名就用它。证书只存在手机本地。"
                    )
                } else {
                    List {
                        ForEach(store.certificates) { certificate in
                            CertificateRow(
                                certificate: certificate,
                                isDefault: store.defaultCertificateID == certificate.id,
                                onSetDefault: { store.setDefault(certificate) },
                                onDelete: { store.delete(certificate) }
                            )
                        }
                    }
                }
            }
            .navigationTitle("证书")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        importP12URL = nil
                        importProvisionURL = nil
                        showingImport = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("导入证书")
                }
            }
            .sheet(isPresented: $showingImport) {
                ImportCertificateSheet(
                    p12URL: $importP12URL,
                    provisionURL: $importProvisionURL
                )
            }
            .onChange(of: router.pending) { pending in
                switch pending {
                case .p12(let url):
                    importP12URL = url
                    showingImport = true
                    router.consume()
                case .mobileprovision(let url):
                    importProvisionURL = url
                    showingImport = true
                    router.consume()
                default:
                    break
                }
            }
        }
    }
}

private struct CertificateRow: View {
    let certificate: Certificate
    let isDefault: Bool
    let onSetDefault: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(certificate.name)
                    .font(.headline)
                if isDefault {
                    Text("默认")
                        .font(.caption)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.15))
                        .clipShape(Capsule())
                }
                Spacer()
                Text(expiryText)
                    .font(.caption)
                    .foregroundStyle(certificate.isExpired ? .red : .secondary)
            }
            if let teamName = certificate.teamName {
                Text(teamName)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Text("Team ID：\(certificate.teamID)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .swipeActions {
            if !isDefault {
                Button("设为默认", action: onSetDefault)
                    .tint(.blue)
            }
            Button("删除", role: .destructive, action: onDelete)
        }
    }

    private var expiryText: String {
        if certificate.isExpired {
            return "已过期"
        }
        let days = certificate.daysLeft
        if days == 0 { return "今天过期" }
        if days == 1 { return "明天过期" }
        return "剩余 \(days) 天"
    }
}

/// Import sheet: pick a .p12 and a .mobileprovision, type the password,
/// validate, and save. Either file may already be pre-selected when the
/// user opened it from outside the app.
private struct ImportCertificateSheet: View {
    @ObservedObject private var store = CertificateStore.shared
    @Environment(\.dismiss) private var dismiss

    @Binding var p12URL: URL?
    @Binding var provisionURL: URL?

    @State private var password = ""
    @State private var pickingP12 = false
    @State private var pickingProvision = false
    @State private var isImporting = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("证书文件") {
                    FilePickRow(
                        title: ".p12 证书",
                        fileName: p12URL?.lastPathComponent,
                        onPick: { pickingP12 = true }
                    )
                    FilePickRow(
                        title: "描述文件",
                        fileName: provisionURL?.lastPathComponent,
                        onPick: { pickingProvision = true }
                    )
                }
                Section("证书密码") {
                    SecureField("输入 .p12 的密码", text: $password)
                        .textContentType(.password)
                    Text("密码只用来校验和签名，存在手机钥匙串里，不会上传。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    }
                }
                Section {
                    Button {
                        importCertificate()
                    } label: {
                        if isImporting {
                            ProgressView()
                        } else {
                            Text("导入证书")
                        }
                    }
                    .disabled(p12URL == nil || provisionURL == nil || password.isEmpty || isImporting)
                }
            }
            .navigationTitle("导入证书")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .fileImporter(
                isPresented: $pickingP12,
                allowedContentTypes: [UTType("com.rsa.pkcs-12") ?? .data],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result {
                    p12URL = urls.first
                }
            }
            .fileImporter(
                isPresented: $pickingProvision,
                allowedContentTypes: [UTType("com.apple.mobileprovision") ?? .data],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result {
                    provisionURL = urls.first
                }
            }
        }
    }

    private func importCertificate() {
        guard let p12URL, let provisionURL else { return }
        isImporting = true
        errorMessage = nil
        // Import is quick local work; the password check runs synchronously.
        do {
            _ = try store.importCertificate(
                p12URL: p12URL, provisionURL: provisionURL, password: password
            )
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
        isImporting = false
    }
}

private struct FilePickRow: View {
    let title: String
    let fileName: String?
    let onPick: () -> Void

    var body: some View {
        Button(action: onPick) {
            HStack {
                Text(title)
                Spacer()
                if let fileName {
                    Text(fileName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text("选择文件")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
