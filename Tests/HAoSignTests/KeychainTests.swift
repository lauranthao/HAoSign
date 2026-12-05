import Security
import XCTest
@testable import HAoSign

final class KeychainTests: XCTestCase {
    override func setUpWithError() throws {
        // The simulator test host on an unsigned CI build has no keychain
        // entitlement, so every SecItem call fails with
        // errSecMissingEntitlement (-34018). That is the environment, not
        // the code: a signed app has keychain access. Probe once and skip
        // instead of failing the build for it.
        let probe = "test.haosign.probe.\(UUID().uuidString)"
        do {
            try Keychain.save("probe", account: probe)
            try Keychain.delete(account: probe)
        } catch {
            if isMissingEntitlement(error) {
                throw XCTSkip("钥匙串不可用：测试宿主没有钥匙串权限（-34018），未签名模拟器构建上的正常情况。")
            }
            throw error
        }
    }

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

private func isMissingEntitlement(_ error: Error) -> Bool {
    guard let keychainError = error as? Keychain.KeychainError else { return false }
    switch keychainError {
    case .saveFailed(let status), .loadFailed(let status), .deleteFailed(let status):
        return status == errSecMissingEntitlement
    case .unexpectedData:
        return false
    }
}
