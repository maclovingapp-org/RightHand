import AppKit
import Foundation
import RightHandCore
import Testing
@testable import RightHand

@Suite("Identity matches the build")
struct IdentityTests {
    @Test func hostInfoPlist() {
        let bundle = Bundle(for: AppModel.self)
        #expect(bundle.bundleIdentifier == RightHandIdentity.bundleID)
        let schemes = (bundle.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]])?.first?["CFBundleURLSchemes"] as? [String]
        #expect(schemes == [RightHandIdentity.urlScheme])
        #expect(bundle.object(forInfoDictionaryKey: "LSUIElement") as? Bool == true)
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        #expect(version?.split(separator: ".").count == 3)
    }

    /// Sparkle refuses to start with an empty key, and installed copies only accept updates signed by this one.
    @Test func sparkleKeyIsSetAndVerified() {
        let bundle = Bundle(for: AppModel.self)
        let key = bundle.object(forInfoDictionaryKey: "SUPublicEDKey") as? String
        #expect(key == "XK222K87vf5bR+Oa8PC7wTkvB7RaGaSVZOHNutFNCWI=")
        #expect(bundle.object(forInfoDictionaryKey: "SUVerifyUpdateBeforeExtraction") as? Bool == true)
    }

    @Test func extensionIsEmbeddedWithTheRightID() throws {
        let plugins = try #require(Bundle(for: AppModel.self).builtInPlugInsURL)
        let appex = plugins.appendingPathComponent("RightHandFinder.appex")
        let bundle = try #require(Bundle(url: appex))
        #expect(bundle.bundleIdentifier == RightHandIdentity.extensionBundleID)
        let ext = bundle.object(forInfoDictionaryKey: "NSExtension") as? [String: Any]
        #expect(ext?["NSExtensionPointIdentifier"] as? String == "com.apple.FinderSync")
    }

    /// Every sidebar section's symbol exists on this system.
    @Test func sectionSymbolsExist() {
        for tab in EditorState.Tab.allCases {
            #expect(NSImage(systemSymbolName: tab.symbol, accessibilityDescription: nil) != nil, "\(tab.title): \(tab.symbol)")
        }
    }
}
