import XCTest
@testable import HAoSign

final class EntitlementsTests: XCTestCase {
    private func profile(
        applicationIdentifier: String,
        teamID: String = "TEAM123456"
    ) -> ProvisioningProfile {
        ProvisioningProfile(
            name: "Test",
            uuid: "uuid",
            teamIdentifiers: [teamID],
            teamName: nil,
            appIDName: nil,
            entitlements: [
                "application-identifier": applicationIdentifier,
                "keychain-access-groups": ["TEAM123456.*", "TEAM123456.shared"],
                "get-task-allow": true,
                "com.apple.developer.team-identifier": teamID,
            ],
            expirationDate: Date(timeIntervalSinceNow: 86400)
        )
    }

    func testWildcardApplicationIdentifierRewritten() throws {
        let entitlements = try EntitlementsBuilder.signingEntitlements(
            from: profile(applicationIdentifier: "TEAM123456.*"),
            bundleID: "com.example.myapp"
        )
        XCTAssertEqual(
            entitlements["application-identifier"] as? String,
            "TEAM123456.com.example.myapp"
        )
    }

    func testExplicitMatchingIdentifierPassesThrough() throws {
        let entitlements = try EntitlementsBuilder.signingEntitlements(
            from: profile(applicationIdentifier: "TEAM123456.com.example.app"),
            bundleID: "com.example.app"
        )
        XCTAssertEqual(
            entitlements["application-identifier"] as? String,
            "TEAM123456.com.example.app"
        )
    }

    func testExplicitMismatchedIdentifierThrows() {
        XCTAssertThrowsError(
            try EntitlementsBuilder.signingEntitlements(
                from: profile(applicationIdentifier: "TEAM123456.com.example.app"),
                bundleID: "com.other.app"
            )
        ) { error in
            guard
                case EntitlementsBuilder.EntitlementsError.profileDoesNotCoverBundleID(
                    let profileID, let bundleID
                ) = error
            else {
                return XCTFail("wrong error: \(error)")
            }
            XCTAssertEqual(profileID, "com.example.app")
            XCTAssertEqual(bundleID, "com.other.app")
            XCTAssertFalse(error.localizedDescription.isEmpty)
        }
    }

    func testKeychainGroupsRewritten() throws {
        let entitlements = try EntitlementsBuilder.signingEntitlements(
            from: profile(applicationIdentifier: "TEAM123456.*"),
            bundleID: "com.example.myapp"
        )
        XCTAssertEqual(
            entitlements["keychain-access-groups"] as? [String],
            ["TEAM123456.com.example.myapp", "TEAM123456.shared"]
        )
    }

    func testUnrelatedEntitlementsPassThrough() throws {
        let entitlements = try EntitlementsBuilder.signingEntitlements(
            from: profile(applicationIdentifier: "TEAM123456.*"),
            bundleID: "com.example.myapp"
        )
        XCTAssertEqual(entitlements["get-task-allow"] as? Bool, true)
        XCTAssertEqual(
            entitlements["com.apple.developer.team-identifier"] as? String,
            "TEAM123456"
        )
    }

    func testEntitlementsWriteRoundTrip() throws {
        let entitlements = try EntitlementsBuilder.signingEntitlements(
            from: profile(applicationIdentifier: "TEAM123456.*"),
            bundleID: "com.example.myapp"
        )
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-\(UUID().uuidString).entitlements")
        defer { try? FileManager.default.removeItem(at: url) }
        try EntitlementsBuilder.write(entitlements, to: url)
        let readBack = try PropertyListSerialization.propertyList(
            from: Data(contentsOf: url), options: [], format: nil
        ) as? [String: Any]
        XCTAssertEqual(
            readBack?["application-identifier"] as? String,
            "TEAM123456.com.example.myapp"
        )
    }
}
