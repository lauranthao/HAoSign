import XCTest
@testable import HAoSign

final class AppBundleInfoTests: XCTestCase {
    private func makeAppDir(
        bundleID: String = "com.example.myapp",
        displayName: String = "My App",
        version: String = "2.0",
        executable: String = "MyApp",
        withIcons: Bool = true
    ) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("Test-\(UUID().uuidString).app", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var plist: [String: Any] = [
            "CFBundleIdentifier": bundleID,
            "CFBundleDisplayName": displayName,
            "CFBundleShortVersionString": version,
            "CFBundleExecutable": executable,
        ]
        if withIcons {
            plist["CFBundleIcons"] = [
                "CFBundlePrimaryIcon": [
                    "CFBundleIconFiles": ["AppIcon60x60"],
                ],
            ]
            // Existence is what matters for the icon lookup.
            FileManager.default.createFile(
                atPath: dir.appendingPathComponent("AppIcon60x60@2x.png").path,
                contents: Data([0x89, 0x50])
            )
            FileManager.default.createFile(
                atPath: dir.appendingPathComponent("AppIcon60x60@3x.png").path,
                contents: Data([0x89, 0x50])
            )
        }
        let plistData = try PropertyListSerialization.data(
            fromPropertyList: plist, format: .xml, options: .zero
        )
        try plistData.write(to: dir.appendingPathComponent("Info.plist"))
        return dir
    }

    func testReadsMetadataAndPicksLargestIcon() throws {
        let appDir = try makeAppDir()
        defer { try? FileManager.default.removeItem(at: appDir) }
        let info = try AppBundleInfo.read(from: appDir)
        XCTAssertEqual(info.displayName, "My App")
        XCTAssertEqual(info.bundleID, "com.example.myapp")
        XCTAssertEqual(info.version, "2.0")
        XCTAssertEqual(info.executableName, "MyApp")
        XCTAssertEqual(info.iconFileName, "AppIcon60x60@3x.png")
    }

    func testFallsBackToBundleName() throws {
        let appDir = try makeAppDir(displayName: "My App")
        defer { try? FileManager.default.removeItem(at: appDir) }
        // Remove the display name; the bundle name is the fallback.
        let plistURL = appDir.appendingPathComponent("Info.plist")
        var plist = try PropertyListSerialization.propertyList(
            from: Data(contentsOf: plistURL), options: [], format: nil
        ) as! [String: Any]
        plist.removeValue(forKey: "CFBundleDisplayName")
        plist["CFBundleName"] = "MyAppBundle"
        try PropertyListSerialization.data(
            fromPropertyList: plist, format: .xml, options: .zero
        ).write(to: plistURL)
        let info = try AppBundleInfo.read(from: appDir)
        XCTAssertEqual(info.displayName, "MyAppBundle")
    }

    func testNoIconWhenBundleHasNone() throws {
        let appDir = try makeAppDir(withIcons: false)
        defer { try? FileManager.default.removeItem(at: appDir) }
        let info = try AppBundleInfo.read(from: appDir)
        XCTAssertNil(info.iconFileName)
    }

    func testMissingInfoPlistThrows() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("Empty-\(UUID().uuidString).app", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertThrowsError(try AppBundleInfo.read(from: dir)) { error in
            XCTAssertTrue(error is AppBundleInfo.BundleInfoError)
        }
    }

    func testMissingBundleIDThrows() throws {
        let appDir = try makeAppDir()
        defer { try? FileManager.default.removeItem(at: appDir) }
        let plistURL = appDir.appendingPathComponent("Info.plist")
        var plist = try PropertyListSerialization.propertyList(
            from: Data(contentsOf: plistURL), options: [], format: nil
        ) as! [String: Any]
        plist.removeValue(forKey: "CFBundleIdentifier")
        try PropertyListSerialization.data(
            fromPropertyList: plist, format: .xml, options: .zero
        ).write(to: plistURL)
        XCTAssertThrowsError(try AppBundleInfo.read(from: appDir))
    }
}
