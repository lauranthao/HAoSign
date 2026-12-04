import SwiftUI

/// Sign one imported app: pick a certificate, optionally rename the app
/// or change its bundle ID, watch the progress, then install or export.
struct SignView: View {
    @ObservedObject private var library = AppLibrary.shared
    @ObservedObject private var certStore = CertificateStore.shared

    let app: ImportedApp

    @State private var selectedCertificate: Certificate?
    @State private var bundleID: String
    @State private var displayName: String
    @State private var isSigning = false
    @State private var progress = SigningService.Progress(step: .preparing, fraction: 0)
    @State private var signedIPAURL: URL?
    @State private var errorMessage: String?
    @State private var showingInstall = false

    init(app: ImportedApp) {
        self.app = app
        _bundleID = State(initialValue: app.bundleID)
        _displayName = State(initialValue: app.displayName)
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    AppIconImage(url: library.iconURL(for: app))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.displayName)
                            .font(.headline)
                        Text(app.bundleID)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if !app.version.isEmpty {
                            Text("版本 \(app.version)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section("证书") {
                if certStore.certificates.isEmpty {
                    Text("还没有证书。先去“证书”页导入 .p12 和描述文件。")
                        .foregroundStyle(.secondary)
                } else {
                    Picker("签名证书", selection: $selectedCertificate) {
                        ForEach(certStore.certificates) { certificate in
                            Text(certificateLabel(certificate))
                                .tag(Optional(certificate))
                        }
                    }
                    if let selectedCertificate, selectedCertificate.isExpired {
                        Text("这个描述文件已经过期了，签出来的应用装不上。")
                            .foregroundStyle(.red)
                    }
                }
            }

            Section("改名改包名（可选）") {
                TextField("包名", text: $bundleID)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("显示名", text: $displayName)
            }

            if isSigning {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(progress.step.rawValue)
                            Spacer()
                            Text("\(Int(progress.fraction * 100))%")
                                .foregroundStyle(.secondary)
                        }
                        ProgressView(value: progress.fraction)
                    }
                }
            }

            if let errorMessage {
                Section {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                }
            }

            Section {
                Button {
                    sign()
                } label: {
                    if isSigning {
                        ProgressView()
                    } else {
                        Text("签名")
                    }
                }
                .disabled(isSigning || selectedCertificate == nil)
            } footer: {
                Text("签名在手机上完成，不上传任何文件。包名要和描述文件对应，通配符描述文件可以签任意包名。")
            }
        }
        .navigationTitle("签名")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if selectedCertificate == nil {
                selectedCertificate = certStore.defaultCertificate
            }
        }
        .sheet(isPresented: $showingInstall) {
            if let signedIPAURL {
                InstallView(
                    signedIPAURL: signedIPAURL,
                    bundleID: bundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? app.bundleID : bundleID.trimmingCharacters(in: .whitespacesAndNewlines),
                    name: displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? app.displayName : displayName.trimmingCharacters(in: .whitespacesAndNewlines),
                    version: app.version
                )
            }
        }
    }

    private func certificateLabel(_ certificate: Certificate) -> String {
        var label = certificate.name
        if !certificate.teamID.isEmpty {
            label += "（\(certificate.teamID)）"
        }
        if certificate.isExpired {
            label += " — 已过期"
        }
        return label
    }

    private func sign() {
        guard let certificate = selectedCertificate else { return }
        // Resolve everything the pipeline needs while still on the main
        // actor; the pipeline itself runs on a background task and only
        // receives plain values.
        guard let password = certStore.password(for: certificate), !password.isEmpty else {
            errorMessage = "这个证书的密码找不到了，请删除证书后重新导入。"
            return
        }
        let profile: ProvisioningProfile
        do {
            profile = try ProvisioningProfile.parse(
                data: Data(contentsOf: certStore.provisionURL(for: certificate))
            )
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        let ipaURL = library.ipaURL(for: app)
        let p12Path = certStore.p12URL(for: certificate).path
        let provisionPath = certStore.provisionURL(for: certificate).path
        let targetBundleID = bundleID
        let targetDisplayName = displayName

        isSigning = true
        errorMessage = nil
        signedIPAURL = nil
        progress = SigningService.Progress(step: .preparing, fraction: 0)
        Task.detached {
            do {
                let url = try await SigningService.sign(
                    app: app,
                    ipaURL: ipaURL,
                    profile: profile,
                    p12Path: p12Path,
                    provisionPath: provisionPath,
                    password: password,
                    newBundleID: targetBundleID,
                    newDisplayName: targetDisplayName,
                    progress: { step in
                        progress = step
                    }
                )
                await MainActor.run {
                    signedIPAURL = url
                    isSigning = false
                    showingInstall = true
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    isSigning = false
                }
            }
        }
    }
}
