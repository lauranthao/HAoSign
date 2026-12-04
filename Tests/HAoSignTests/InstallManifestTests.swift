import XCTest
@testable import HAoSign

final class InstallManifestTests: XCTestCase {
    func testManifestURLCarriesAllParameters() {
        let ipaURL = URL(string: "http://127.0.0.1:4567/app.ipa")!
        let manifest = InstallManifest.manifestURL(
            bundleID: "com.example.myapp",
            name: "My App",
            version: "2.0",
            ipaURL: ipaURL
        )
        XCTAssertNotNil(manifest)
        let components = URLComponents(url: manifest!, resolvingAgainstBaseURL: false)
        XCTAssertEqual(components?.host, "api.palera.in")
        XCTAssertEqual(components?.path, "/genPlist")
        let query = Dictionary(
            uniqueKeysWithValues: (components?.queryItems ?? []).map { ($0.name, $0.value ?? "") }
        )
        XCTAssertEqual(query["bundleid"], "com.example.myapp")
        XCTAssertEqual(query["name"], "My App")
        XCTAssertEqual(query["version"], "2.0")
        XCTAssertEqual(query["fetchurl"], "http://127.0.0.1:4567/app.ipa")
    }

    func testItmsServicesURLRoundTrips() {
        let ipaURL = URL(string: "http://127.0.0.1:4567/app.ipa")!
        let manifest = InstallManifest.manifestURL(
            bundleID: "com.example.myapp",
            name: "My App",
            version: "2.0",
            ipaURL: ipaURL
        )!
        let itms = InstallManifest.itmsServicesURL(manifestURL: manifest)
        XCTAssertNotNil(itms)
        XCTAssertTrue(itms!.absoluteString.hasPrefix(
            "itms-services://?action=download-manifest&url="
        ))
        // The manifest URL must not appear literally inside the itms URL:
        // it has to survive as one encoded query value.
        XCTAssertFalse(itms!.absoluteString.contains("api.palera.in"))
        // Decode twice: once for the itms-services query, once for the
        // manifest URL's own encoding. Must land back on the manifest URL.
        let encoded = itms!.absoluteString
            .replacingOccurrences(of: "itms-services://?action=download-manifest&url=", with: "")
        let once = encoded.removingPercentEncoding
        let twice = once?.removingPercentEncoding
        XCTAssertEqual(twice, manifest.absoluteString)
    }
}
