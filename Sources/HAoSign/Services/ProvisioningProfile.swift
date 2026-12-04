import Foundation

/// A parsed .mobileprovision file.
///
/// A provisioning profile is a CMS-signed blob wrapping an XML plist.
/// We do not verify the CMS signature here — the profile only becomes
/// trusted when iOS accepts it at install time — we just unwrap the plist
/// by scanning for its boundaries, which is the same technique every
/// on-device signer uses.
///
/// `@unchecked Sendable`: a parsed profile is immutable and only ever
/// read after creation, so it is safe to hand to the background signing
/// task. (The `entitlements` dictionary is `[String: Any]`, which cannot
/// prove Sendable by itself.)
struct ProvisioningProfile: @unchecked Sendable {
    /// Profile display name, e.g. "HAoSign Development".
    let name: String
    /// Profile UUID.
    let uuid: String
    /// Team identifiers, first one is the signing team.
    let teamIdentifiers: [String]
    /// Human-readable team name, if the profile carries one.
    let teamName: String?
    /// Name of the App ID this profile was created for.
    let appIDName: String?
    /// The entitlements the profile grants.
    let entitlements: [String: Any]
    /// When the profile stops working.
    let expirationDate: Date
    /// The full application-identifier the profile covers,
    /// e.g. "TEAMID.com.example.*" or "TEAMID.com.example.app".
    var applicationIdentifier: String? {
        entitlements["application-identifier"] as? String
    }
    /// The team that owns this profile.
    var teamID: String {
        teamIdentifiers.first ?? ""
    }

    var isExpired: Bool {
        expirationDate < Date()
    }

    enum ProfileError: LocalizedError {
        case noPlistFound
        case invalidPlist
        case missingField(String)

        var errorDescription: String? {
            switch self {
            case .noPlistFound: "这个描述文件打不开：里面没有找到配置信息。"
            case .invalidPlist: "这个描述文件损坏了，读不出配置信息。"
            case .missingField(let field): "这个描述文件缺了必要信息：\(field)。"
            }
        }
    }

    /// Parse a .mobileprovision file from raw data.
    static func parse(data: Data) throws -> ProvisioningProfile {
        guard
            let plistStart = data.range(of: Data("<?xml".utf8)),
            let plistEnd = data.range(of: Data("</plist>".utf8))
        else {
            throw ProfileError.noPlistFound
        }
        let plistData = data[plistStart.lowerBound..<plistEnd.upperBound]
        let plist: Any
        do {
            plist = try PropertyListSerialization.propertyList(
                from: plistData, options: [], format: nil
            )
        } catch {
            throw ProfileError.invalidPlist
        }
        guard let dict = plist as? [String: Any] else {
            throw ProfileError.invalidPlist
        }
        guard let name = dict["Name"] as? String else {
            throw ProfileError.missingField("Name")
        }
        guard let uuid = dict["UUID"] as? String else {
            throw ProfileError.missingField("UUID")
        }
        guard let expirationDate = dict["ExpirationDate"] as? Date else {
            throw ProfileError.missingField("ExpirationDate")
        }
        guard let entitlements = dict["Entitlements"] as? [String: Any] else {
            throw ProfileError.missingField("Entitlements")
        }
        let teamIdentifiers = dict["TeamIdentifier"] as? [String] ?? []
        return ProvisioningProfile(
            name: name,
            uuid: uuid,
            teamIdentifiers: teamIdentifiers,
            teamName: dict["TeamName"] as? String,
            appIDName: dict["AppIDName"] as? String,
            entitlements: entitlements,
            expirationDate: expirationDate
        )
    }
}
