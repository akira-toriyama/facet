import Foundation
import Testing

/// t-2d89: macOS 26 offers one-time-code AutoFill on every text field of an
/// app that has not opted out. Its popup (SafariPlatformSupport's
/// `SPRoundedWindow`) opened under the tag editor's field a few seconds after
/// typing began, took key, and swallowed the next click — measured in the
/// capsule `facet-edit` gate. The opt-out is one Info.plist key, so nothing in
/// the code would notice it going missing; this pins it in both bundles
/// `package.sh` can build.
struct AutoFillOptOutTests {

    private static let key = "NSAutoFillRequiresTextContentTypeForOneTimeCodeOnMac"

    private static func plist(_ name: String) throws -> [String: Any] {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // Tests/FacetViewTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // <repo root>
        let data = try Data(contentsOf: repoRoot.appendingPathComponent(name))
        let any = try PropertyListSerialization.propertyList(from: data, format: nil)
        return try #require(any as? [String: Any], "\(name) is not a dictionary")
    }

    @Test(arguments: ["Info.plist", "Info.plist.dev"])
    func bundleOptsOutOfOneTimeCodeAutoFill(_ name: String) throws {
        let value = try Self.plist(name)[Self.key] as? Bool
        #expect(value == true, "\(name) must set \(Self.key) to true")
    }
}
