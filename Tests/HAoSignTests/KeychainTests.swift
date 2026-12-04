import XCTest
@testable import HAoSign

final class KeychainTests: XCTestCase {
    func testSaveLoadDeleteRoundTrip() throws {
        let account = "test.haosign.\(UUID().uuidString)"
        try Keychain.save("s3cr3t-p4ss", account: account)
        XCTAssertEqual(try Keychain.load(account: account), "s3cr3t-p4ss")
        // Saving again replaces the old value.
        try Keychain.save("n3w-p4ss", account: account)
        XCTAssertEqual(try Keychain.load(account: account), "n3w-p4ss")
        try Keychain.delete(account: account)
        XCTAssertNil(try Keychain.load(account: account))
        // Deleting twice is fine.
        XCTAssertNoThrow(try Keychain.delete(account: account))
    }

    func testLoadMissingAccountReturnsNil() throws {
        XCTAssertNil(try Keychain.load(account: "test.haosign.missing.\(UUID().uuidString)"))
    }
}
