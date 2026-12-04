import XCTest
@testable import HAoSign

final class ProvisioningProfileTests: XCTestCase {
    /// A synthetic .mobileprovision: CMS junk around a real plist, the
    /// same shape as a genuine profile file.
    private func makeProfileData(
        name: String = "HAoSign Development",
        uuid: String = "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE",
        teamID: String = "TEAM123456",
        entitlements: [String: Any] = [
            "application-identifier": "TEAM123456.*",
            "keychain-access-groups": ["TEAM123456.*"],
            "get-task-allow": true,
        ],
        expiration: Date = Date(timeIntervalSinceNow: 300 * 86400)
    ) throws -> Data {
        let plist: [String: Any] = [
            "Name": name,
            "UUID": uuid,
            "TeamIdentifier": [teamID],
            "TeamName": "Hao Studio",
            "AppIDName": "HAoSign App ID",
            "Entitlements": entitlements,
            "ExpirationDate": expiration,
        ]
        let plistData = try PropertyListSerialization.data(
            fromPropertyList: plist, format: .xml, options: .zero
        )
        var data = Data("CMSBLOBGARBAGE".utf8)
        data.append(plistData)
        data.append(Data("TRAILINGGARBAGE".utf8))
        return data
    }

    func testParsesWrappedPlist() throws {
        let profile = try ProvisioningProfile.parse(data: try makeProfileData())
        XCTAssertEqual(profile.name, "HAoSign Development")
        XCTAssertEqual(profile.uuid, "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")
        XCTAssertEqual(profile.teamID, "TEAM123456")
        XCTAssertEqual(profile.teamName, "Hao Studio")
        XCTAssertEqual(profile.appIDName, "HAoSign App ID")
        XCTAssertEqual(profile.applicationIdentifier, "TEAM123456.*")
        XCTAssertFalse(profile.isExpired)
    }

    func testExpiredProfileReportsExpired() throws {
        let profile = try ProvisioningProfile.parse(
            data: try makeProfileData(expiration: Date(timeIntervalSinceNow: -86400))
        )
        XCTAssertTrue(profile.isExpired)
    }

    func testNoPlistThrows() {
        XCTAssertThrowsError(
            try ProvisioningProfile.parse(data: Data("just some text".utf8))
        ) { error in
            XCTAssertTrue(error is ProvisioningProfile.ProfileError)
        }
    }

    func testMissingNameThrows() throws {
        var plist: [String: Any] = [
            "UUID": "x",
            "Entitlements": [:],
            "ExpirationDate": Date(),
        ]
        let plistData = try PropertyListSerialization.data(
            fromPropertyList: plist, format: .xml, options: .zero
        )
        XCTAssertThrowsError(try ProvisioningProfile.parse(data: plistData))
        plist["Name"] = "Test"
        let fixed = try PropertyListSerialization.data(
            fromPropertyList: plist, format: .xml, options: .zero
        )
        XCTAssertNoThrow(try ProvisioningProfile.parse(data: fixed))
    }
}
