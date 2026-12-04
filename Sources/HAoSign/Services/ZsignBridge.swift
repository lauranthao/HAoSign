import Foundation
import Zsign
import ZsignC

/// Thin bridge over the zsign package's public API.
///
/// The signing code itself lives in the zsign dependency (MIT). This file
/// only adapts its callback-style API to Swift async and translates its
/// results into plain-language errors. No signing logic is re-implemented
/// here, and no code is copied from any reference app.
enum ZsignBridge {
    enum BridgeError: LocalizedError {
        /// zsign reported failure without further detail.
        case signFailed
        /// The bundle is still unsigned after zsign said it succeeded.
        case stillUnsigned
        /// The certificate check could not run (bad password, bad files).
        case certCheckFailed(String)
        /// Apple's OCSP responder says the certificate is revoked.
        case certificateRevoked

        var errorDescription: String? {
            switch self {
            case .signFailed:
                "签名失败：证书或描述文件可能不对，或者这个 IPA 本身有问题。换个证书再试一次。"
            case .stillUnsigned:
                "签名跑完了，但应用还是没签上名。请换个证书或描述文件再试。"
            case .certCheckFailed(let detail):
                "证书检查失败：\(detail)"
            case .certificateRevoked:
                "这个证书已经被苹果吊销了，签出来的应用装不上。换一个有效的证书。"
            }
        }
    }

    /// Whether the .p12 password is right. Runs the same check the
    /// signing library itself uses, after its one-time OpenSSL warm-up.
    static func checkP12Password(p12Path: String, password: String, provisionPath: String) -> Bool {
        // Warm-up: parsing the profile once makes the p12 check reliable.
        // NOTE: the C functions take NSString * in the header, but Swift's
        // Clang importer maps NSString * parameters of free C functions to
        // String — so pass plain Strings, not NSString (Bitrise #5 failed
        // on `as NSString` here: "cannot convert value of type 'NSString'
        // to expected argument type 'String'").
        password_check_fix(provisionPath)
        return p12_password_check(p12Path, password)
    }

    /// Ask Apple's OCSP responder whether the certificate is still good.
    /// Returns `.good` / `.revoked` / `.unknown` — `.unknown` means the
    /// check itself failed (usually no network), not that the cert is bad.
    enum CertStatus {
        case good(expiration: Date?)
        case revoked(expiration: Date?)
        case unknown(message: String)
    }

    static func checkRevocation(
        provisionPath: String,
        p12Path: String,
        password: String
    ) async -> CertStatus {
        await withCheckedContinuation { continuation in
            Zsign.checkRevokage(
                provisionPath: provisionPath,
                p12Path: p12Path,
                p12Password: password
            ) { status, expirationDate, error in
                switch status {
                case 0:
                    continuation.resume(returning: .good(expiration: expirationDate))
                case 1:
                    continuation.resume(returning: .revoked(expiration: expirationDate))
                default:
                    continuation.resume(returning: .unknown(
                        message: error ?? "证书检查没有返回结果。"
                    ))
                }
            }
        }
    }

    /// Sign the app bundle at `appPath` in place.
    /// - Parameters:
    ///   - customIdentifier: bundle ID to write, or "" to keep the original.
    ///   - customName: display name to write, or "" to keep the original.
    ///   - customVersion: version to write, or "" to keep the original.
    static func sign(
        appPath: String,
        provisionPath: String,
        p12Path: String,
        p12Password: String,
        entitlementsPath: String,
        customIdentifier: String = "",
        customName: String = "",
        customVersion: String = ""
    ) async throws {
        let ok = await Task.detached(priority: .userInitiated) {
            Zsign.sign(
                appPath: appPath,
                provisionPath: provisionPath,
                p12Path: p12Path,
                p12Password: p12Password,
                entitlementsPath: entitlementsPath,
                customIdentifier: customIdentifier,
                customName: customName,
                customVersion: customVersion,
                adhoc: false,
                removeProvision: false
            )
        }.value
        guard ok else {
            throw BridgeError.signFailed
        }
    }

    /// Whether the executable at `executablePath` carries a valid
    /// signature right now.
    static func isSigned(executablePath: String) -> Bool {
        Zsign.checkSigned(appExecutable: executablePath)
    }
}
