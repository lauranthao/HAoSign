import Foundation

/// A signing certificate: one .p12 + one .mobileprovision, stored only on
/// this phone under Documents/Certificates/<id>/.
///
/// The .p12 password lives in the Keychain, never in the metadata file.
struct Certificate: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    /// Profile display name.
    var name: String
    var teamID: String
    var teamName: String?
    var appIDName: String?
    var expirationDate: Date
    var addedAt: Date

    var isExpired: Bool { expirationDate < Date() }

    /// Days until the profile expires (negative when expired).
    var daysLeft: Int {
        Int(expirationDate.timeIntervalSinceNow / 86400)
    }
}

/// Owns the on-disk certificate library and the default-certificate choice.
@MainActor
final class CertificateStore: ObservableObject {
    @Published private(set) var certificates: [Certificate] = []
    /// The certificate signing uses when the user does not pick one.
    @Published var defaultCertificateID: UUID?

    static let shared = CertificateStore()

    private let fileManager = FileManager.default
    private let defaultsKey = "HAoSign.defaultCertificateID"

    var defaultCertificate: Certificate? {
        certificates.first { $0.id == defaultCertificateID }
            ?? certificates.first
    }

    var libraryURL: URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Certificates", isDirectory: true)
    }

    private init() {
        if let idString = UserDefaults.standard.string(forKey: defaultsKey) {
            defaultCertificateID = UUID(uuidString: idString)
        }
        load()
    }

    // MARK: - Persistence

    func load() {
        certificates = []
        guard let dirs = try? fileManager.contentsOfDirectory(
            at: libraryURL, includingPropertiesForKeys: nil
        ) else { return }
        for dir in dirs {
            let metaURL = dir.appendingPathComponent("metadata.json")
            guard
                let data = try? Data(contentsOf: metaURL),
                let cert = try? JSONDecoder().decode(Certificate.self, from: data)
            else { continue }
            certificates.append(cert)
        }
        certificates.sort { $0.addedAt > $1.addedAt }
        if let def = defaultCertificateID,
           !certificates.contains(where: { $0.id == def }) {
            defaultCertificateID = certificates.first?.id
            saveDefault()
        }
    }

    private func saveDefault() {
        if let id = defaultCertificateID {
            UserDefaults.standard.set(id.uuidString, forKey: defaultsKey)
        } else {
            UserDefaults.standard.removeObject(forKey: defaultsKey)
        }
    }

    func setDefault(_ certificate: Certificate) {
        defaultCertificateID = certificate.id
        saveDefault()
    }

    // MARK: - Import

    enum ImportError: LocalizedError {
        case passwordWrong
        case profileExpired
        case unreadableFile(String)
        case saveFailed(String)

        var errorDescription: String? {
            switch self {
            case .passwordWrong:
                "证书密码不对。请确认 .p12 文件的密码再试一次。"
            case .profileExpired:
                "这个描述文件已经过期了，签出来的应用装不上。换一个没过期的描述文件。"
            case .unreadableFile(let what):
                "读不到\(what)，请重新选择文件。"
            case .saveFailed(let detail):
                "保存证书失败：\(detail)"
            }
        }
    }

    /// Validate and store a .p12 + .mobileprovision pair.
    /// - Returns: the stored certificate.
    func importCertificate(
        p12URL: URL,
        provisionURL: URL,
        password: String
    ) throws -> Certificate {
        // Files picked from the Files app (and files opened from another
        // app) arrive as security-scoped URLs: reading them without
        // claiming access fails on device. The IPA import already does
        // this; the certificate import missed it, so a certificate stored
        // outside the app could never be read.
        let p12Scope = p12URL.startAccessingSecurityScopedResource()
        defer { if p12Scope { p12URL.stopAccessingSecurityScopedResource() } }
        let provisionScope = provisionURL.startAccessingSecurityScopedResource()
        defer { if provisionScope { provisionURL.stopAccessingSecurityScopedResource() } }
        let p12Data: Data
        let provisionData: Data
        do {
            p12Data = try Data(contentsOf: p12URL)
        } catch {
            throw ImportError.unreadableFile(".p12 证书文件")
        }
        do {
            provisionData = try Data(contentsOf: provisionURL)
        } catch {
            throw ImportError.unreadableFile("描述文件")
        }
        let profile = try ProvisioningProfile.parse(data: provisionData)
        guard !profile.isExpired else {
            throw ImportError.profileExpired
        }

        let id = UUID()
        let dir = libraryURL.appendingPathComponent(id.uuidString, isDirectory: true)
        do {
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            try p12Data.write(to: dir.appendingPathComponent("cert.p12"), options: .atomic)
            try provisionData.write(
                to: dir.appendingPathComponent("profile.mobileprovision"), options: .atomic
            )
        } catch {
            try? fileManager.removeItem(at: dir)
            throw ImportError.saveFailed(error.localizedDescription)
        }

        // Password check needs the files at their stored paths (the check
        // reads them through the signing library).
        let storedP12 = dir.appendingPathComponent("cert.p12").path
        let storedProfile = dir.appendingPathComponent("profile.mobileprovision").path
        guard ZsignBridge.checkP12Password(
            p12Path: storedP12, password: password, provisionPath: storedProfile
        ) else {
            try? fileManager.removeItem(at: dir)
            throw ImportError.passwordWrong
        }

        let certificate = Certificate(
            id: id,
            name: profile.name,
            teamID: profile.teamID,
            teamName: profile.teamName,
            appIDName: profile.appIDName,
            expirationDate: profile.expirationDate,
            addedAt: Date()
        )
        do {
            try Keychain.save(password, account: keychainAccount(for: id))
            let meta = try JSONEncoder().encode(certificate)
            try meta.write(
                to: dir.appendingPathComponent("metadata.json"), options: .atomic
            )
        } catch {
            try? fileManager.removeItem(at: dir)
            try? Keychain.delete(account: keychainAccount(for: id))
            throw ImportError.saveFailed(error.localizedDescription)
        }
        certificates.insert(certificate, at: 0)
        if defaultCertificateID == nil {
            defaultCertificateID = id
            saveDefault()
        }
        return certificate
    }

    // MARK: - Delete / lookup

    func delete(_ certificate: Certificate) {
        let dir = libraryURL.appendingPathComponent(certificate.id.uuidString)
        try? fileManager.removeItem(at: dir)
        try? Keychain.delete(account: keychainAccount(for: certificate.id))
        certificates.removeAll { $0.id == certificate.id }
        if defaultCertificateID == certificate.id {
            defaultCertificateID = certificates.first?.id
            saveDefault()
        }
    }

    func p12URL(for certificate: Certificate) -> URL {
        libraryURL
            .appendingPathComponent(certificate.id.uuidString)
            .appendingPathComponent("cert.p12")
    }

    func provisionURL(for certificate: Certificate) -> URL {
        libraryURL
            .appendingPathComponent(certificate.id.uuidString)
            .appendingPathComponent("profile.mobileprovision")
    }

    func password(for certificate: Certificate) -> String? {
        try? Keychain.load(account: keychainAccount(for: certificate.id))
    }

    func keychainAccount(for id: UUID) -> String {
        "p12password.\(id.uuidString)"
    }
}
