import Foundation
import Zip

/// The signing pipeline, written for HAoSign.
///
/// Steps: unzip the IPA → find the .app → strip the old signature →
/// write the merged entitlements → sign with zsign → verify the result →
/// zip a signed IPA. Every failure is a plain-language error, never a
/// crash and never silent.
enum SigningService {
    enum Step: String {
        case preparing = "正在准备"
        case extracting = "正在解开 IPA"
        case cleaning = "正在清理旧签名"
        case entitlements = "正在生成权限文件"
        case signing = "正在签名"
        case verifying = "正在检查签名"
        case packaging = "正在打包 IPA"
        case done = "签名完成"
    }

    struct Progress {
        let step: Step
        /// 0.0 ... 1.0, for the progress bar.
        let fraction: Double
    }

    enum SigningError: LocalizedError {
        case ipaMissing
        case unzipFailed
        case noAppBundle
        case multipleAppBundles
        case noExecutable
        case stillUnsigned
        case zipFailed
        case ioError(String)

        var errorDescription: String? {
            switch self {
            case .ipaMissing:
                "找不到这个 IPA 文件，它可能已经被删了。请重新导入。"
            case .unzipFailed:
                "这个 IPA 解不开，可能文件损坏了。"
            case .noAppBundle:
                "这个 IPA 里没有找到应用包（Payload/*.app），可能不是一个完整的应用包。"
            case .multipleAppBundles:
                "这个 IPA 里有多个应用包，HAoSign 只支持一次签一个应用。"
            case .noExecutable:
                "这个应用包里没有找到可执行文件，签不了名。"
            case .stillUnsigned:
                "签名跑完了，但应用还是没签上名。请换个证书或描述文件再试。"
            case .zipFailed:
                "打包签好的 IPA 失败了，请重试。"
            case .ioError(let detail):
                "文件操作失败：\(detail)"
            }
        }
    }

    /// Sign `app` with the given certificate files, optionally under a new
    /// bundle ID and display name. Returns the signed IPA file.
    ///
    /// All inputs are plain values (paths, password, parsed profile) so
    /// the pipeline can run on a background task without touching the
    /// main-actor stores. The caller resolves them first.
    /// - Parameter progress: called on the main actor with each step.
    static func sign(
        app: ImportedApp,
        ipaURL: URL,
        profile: ProvisioningProfile,
        p12Path: String,
        provisionPath: String,
        password: String,
        newBundleID: String?,
        newDisplayName: String?,
        progress: @escaping @MainActor (Progress) -> Void
    ) async throws -> URL {
        func report(_ step: Step, _ fraction: Double) async {
            await progress(Progress(step: step, fraction: fraction))
        }
        await report(.preparing, 0.02)

        let fileManager = FileManager.default
        let sourceIPA = ipaURL
        guard fileManager.fileExists(atPath: sourceIPA.path) else {
            throw SigningError.ipaMissing
        }
        let bundleID = (newBundleID ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let targetBundleID = bundleID.isEmpty ? app.bundleID : bundleID
        let displayName = (newDisplayName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let targetName = displayName.isEmpty ? "" : displayName

        let workDir = fileManager.temporaryDirectory
            .appendingPathComponent("HAoSignSigning-\(UUID().uuidString)", isDirectory: true)
        try? fileManager.removeItem(at: workDir)
        defer { try? fileManager.removeItem(at: workDir) }
        do {
            try fileManager.createDirectory(at: workDir, withIntermediateDirectories: true)
        } catch {
            throw SigningError.ioError(error.localizedDescription)
        }

        // 1. Unzip.
        await report(.extracting, 0.10)
        do {
            try Zip.unzipFile(sourceIPA, destination: workDir, overwrite: true, password: nil, progress: nil)
        } catch {
            throw SigningError.unzipFailed
        }
        let payloadDir = workDir.appendingPathComponent("Payload", isDirectory: true)
        let appDirs: [URL]
        do {
            appDirs = try fileManager.contentsOfDirectory(
                at: payloadDir, includingPropertiesForKeys: nil
            ).filter { $0.pathExtension == "app" }
        } catch {
            throw SigningError.noAppBundle
        }
        guard let appDir = appDirs.first else {
            throw SigningError.noAppBundle
        }
        guard appDirs.count == 1 else {
            throw SigningError.multipleAppBundles
        }
        let info = try AppBundleInfo.read(from: appDir)
        guard let executableName = info.executableName else {
            throw SigningError.noExecutable
        }
        let executablePath = appDir.appendingPathComponent(executableName).path

        // 2. Strip the old signature and anything tied to the old signer.
        await report(.cleaning, 0.30)
        for name in ["_CodeSignature", "embedded.mobileprovision", "SignedByEsign", "Watch"] {
            try? fileManager.removeItem(at: appDir.appendingPathComponent(name))
        }
        // Extensions carry their own embedded profiles; they are re-signed
        // under the main bundle's profile by zsign, so the stale ones go.
        if let plugins = try? fileManager.contentsOfDirectory(
            at: appDir.appendingPathComponent("PlugIns"), includingPropertiesForKeys: nil
        ) {
            for appex in plugins where appex.pathExtension == "appex" {
                try? fileManager.removeItem(
                    at: appex.appendingPathComponent("embedded.mobileprovision")
                )
                try? fileManager.removeItem(
                    at: appex.appendingPathComponent("_CodeSignature")
                )
            }
        }

        // 3. Merged entitlements from the profile.
        await report(.entitlements, 0.45)
        let entitlements = try EntitlementsBuilder.signingEntitlements(
            from: profile, bundleID: targetBundleID
        )
        let entitlementsURL = workDir.appendingPathComponent("signing.entitlements")
        do {
            try EntitlementsBuilder.write(entitlements, to: entitlementsURL)
        } catch {
            throw SigningError.ioError(error.localizedDescription)
        }

        // 4. Sign with zsign (blocking C++ call, runs off the main actor).
        await report(.signing, 0.55)
        try await ZsignBridge.sign(
            appPath: appDir.path,
            provisionPath: provisionPath,
            p12Path: p12Path,
            p12Password: password,
            entitlementsPath: entitlementsURL.path,
            customIdentifier: targetBundleID == app.bundleID ? "" : targetBundleID,
            customName: targetName
        )

        // 5. Verify the result before telling the user it worked.
        await report(.verifying, 0.85)
        guard ZsignBridge.isSigned(executablePath: executablePath) else {
            throw SigningError.stillUnsigned
        }

        // 6. Zip Payload/ back into a signed IPA.
        await report(.packaging, 0.92)
        let signedDir = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Signed", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try fileManager.createDirectory(at: signedDir, withIntermediateDirectories: true)
        } catch {
            throw SigningError.ioError(error.localizedDescription)
        }
        let signedIPA = signedDir.appendingPathComponent("\(app.displayName)-signed.ipa")
        do {
            try Zip.zipFiles(paths: [payloadDir], zipFilePath: signedIPA, password: nil, progress: nil)
        } catch {
            throw SigningError.zipFailed
        }
        await report(.done, 1.0)
        return signedIPA
    }
}
