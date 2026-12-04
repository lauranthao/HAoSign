import Foundation

/// Metadata read from an unzipped .app bundle: name, bundle ID, version,
/// executable name, and the best icon file found in the bundle.
///
/// Note: apps whose icons live only in Assets.car have no loose icon PNGs;
/// those report `iconFileName == nil` and the UI shows a placeholder.
struct AppBundleInfo {
    let displayName: String
    let bundleID: String
    let version: String
    let executableName: String?
    /// File name of the largest AppIcon PNG inside the bundle, if any.
    let iconFileName: String?

    enum BundleInfoError: LocalizedError {
        case noInfoPlist
        case invalidInfoPlist
        case missingBundleID

        var errorDescription: String? {
            switch self {
            case .noInfoPlist: "这个 IPA 里找不到应用的 Info.plist，可能不是一个完整的应用包。"
            case .invalidInfoPlist: "这个 IPA 的 Info.plist 损坏了，读不出来。"
            case .missingBundleID: "这个 IPA 的 Info.plist 里没有包名（CFBundleIdentifier）。"
            }
        }
    }

    /// Read metadata from an unzipped .app directory.
    static func read(from appURL: URL) throws -> AppBundleInfo {
        let plistURL = appURL.appendingPathComponent("Info.plist")
        guard FileManager.default.fileExists(atPath: plistURL.path) else {
            throw BundleInfoError.noInfoPlist
        }
        let data: Data
        do {
            data = try Data(contentsOf: plistURL)
        } catch {
            throw BundleInfoError.invalidInfoPlist
        }
        guard
            let plist = try? PropertyListSerialization.propertyList(
                from: data, options: [], format: nil
            ),
            let dict = plist as? [String: Any]
        else {
            throw BundleInfoError.invalidInfoPlist
        }
        guard let bundleID = dict["CFBundleIdentifier"] as? String,
              !bundleID.isEmpty else {
            throw BundleInfoError.missingBundleID
        }
        let displayName =
            (dict["CFBundleDisplayName"] as? String)
            ?? (dict["CFBundleName"] as? String)
            ?? bundleID
        let version =
            (dict["CFBundleShortVersionString"] as? String)
            ?? (dict["CFBundleVersion"] as? String)
            ?? ""
        return AppBundleInfo(
            displayName: displayName,
            bundleID: bundleID,
            version: version,
            executableName: dict["CFBundleExecutable"] as? String,
            iconFileName: bestIconFile(in: appURL, plist: dict)
        )
    }

    /// Pick the icon file to show: prefer the names listed in
    /// CFBundleIcons (largest scale first), fall back to the biggest
    /// AppIcon PNG in the bundle.
    private static func bestIconFile(in appURL: URL, plist: [String: Any]) -> String? {
        let fileManager = FileManager.default
        var candidates: [String] = []

        if
            let icons = plist["CFBundleIcons"] as? [String: Any],
            let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
            let files = primary["CFBundleIconFiles"] as? [String]
        {
            // Icon file entries are base names ("AppIcon60x60"); the real
            // files carry scale suffixes ("AppIcon60x60@3x.png").
            for base in files {
                for scale in ["@3x.png", "@2x.png", ".png"] {
                    candidates.append(base + scale)
                }
            }
        }

        for candidate in candidates {
            if fileManager.fileExists(atPath: appURL.appendingPathComponent(candidate).path) {
                return candidate
            }
        }

        // Fallback: the largest AppIcon PNG in the bundle root.
        guard
            let contents = try? fileManager.contentsOfDirectory(
                at: appURL, includingPropertiesForKeys: [.fileSizeKey]
            )
        else { return nil }
        let icons = contents.filter {
            $0.lastPathComponent.hasPrefix("AppIcon")
                && $0.pathExtension.lowercased() == "png"
        }
        return icons.max(by: { a, b in
            let aSize = (try? a.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            let bSize = (try? b.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return aSize < bSize
        })?.lastPathComponent
    }
}
