import Foundation

/// Builds the entitlements file handed to the signer.
///
/// The provisioning profile is the source of truth: an app can only use
/// the capabilities its profile grants. We start from the profile's
/// entitlements and rewrite the two values that depend on the app being
/// signed — the application identifier and the keychain groups — so they
/// match the new bundle ID and the profile's team.
enum EntitlementsBuilder {
    enum EntitlementsError: LocalizedError {
        /// The profile is for one explicit bundle ID and does not cover
        /// the bundle ID the user wants to sign.
        case profileDoesNotCoverBundleID(profile: String, bundleID: String)

        var errorDescription: String? {
            switch self {
            case .profileDoesNotCoverBundleID(let profile, let bundleID):
                "这个描述文件只给「\(profile)」用，签不了「\(bundleID)」。换一个通配符描述文件，或者把包名改成描述文件对应的包名。"
            }
        }
    }

    /// Entitlements for signing `bundleID` with `profile`.
    /// - Throws: `EntitlementsError.profileDoesNotCoverBundleID` when the
    ///   profile's application-identifier is explicit and does not match.
    static func signingEntitlements(
        from profile: ProvisioningProfile,
        bundleID: String
    ) throws -> [String: Any] {
        var entitlements = profile.entitlements

        // application-identifier: "TEAMID.com.example.*" covers any bundle
        // ID under the prefix; "TEAMID.com.example.app" covers only that one.
        if let appID = profile.applicationIdentifier {
            let teamPrefix = profile.teamID.isEmpty ? "" : profile.teamID + "."
            if appID.hasSuffix(".*") {
                entitlements["application-identifier"] = teamPrefix + bundleID
            } else if appID != teamPrefix + bundleID {
                throw EntitlementsError.profileDoesNotCoverBundleID(
                    profile: String(appID.dropFirst(teamPrefix.count)),
                    bundleID: bundleID
                )
            }
        }

        // keychain-access-groups: entries already carry the profile's team.
        // Only rewrite the team part if an entry somehow names another team,
        // and expand a trailing wildcard to this bundle ID.
        if let groups = entitlements["keychain-access-groups"] as? [String] {
            entitlements["keychain-access-groups"] = groups.map { group in
                rewriteKeychainGroup(group, teamID: profile.teamID, bundleID: bundleID)
            }
        }

        return entitlements
    }

    private static func rewriteKeychainGroup(
        _ group: String,
        teamID: String,
        bundleID: String
    ) -> String {
        // Form is "<TEAM>.<suffix>". Keep the suffix, fix the team.
        guard let dot = group.firstIndex(of: ".") else { return group }
        let suffix = String(group[group.index(after: dot)...])
        let rewrittenSuffix = suffix == "*" ? bundleID : suffix
        return teamID.isEmpty ? group : teamID + "." + rewrittenSuffix
    }

    /// Write an entitlements dictionary to `url` as an XML plist.
    static func write(_ entitlements: [String: Any], to url: URL) throws {
        let data = try PropertyListSerialization.data(
            fromPropertyList: entitlements, format: .xml, options: .zero
        )
        try data.write(to: url, options: .atomic)
    }
}
