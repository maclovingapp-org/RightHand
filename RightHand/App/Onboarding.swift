import AppKit
import FinderSync
import MaclovingOnboarding
import RightHandCore
import SwiftUI

/// RightHand's first-run onboarding, built from the shared Macloving template in its native look. Three pages: what it does, turning on the Finder extension (with live status),
/// and starting at login.
@MainActor
enum OnboardingContent {
    /// The template's own native look: system font, system colours and the person's accent colour.
    static var style: OnboardingStyle { .native }

    @OnboardingBuilder
    static func pages(model: AppModel) -> [OnboardingPage] {
        OnboardingPage.welcome(
            title: "Welcome to RightHand",
            message: "RightHand adds the commands Finder’s right-click menu is missing.",
            items: [
                OnboardingItem(symbol: "doc.badge.plus", title: "New files and paths", detail: "Make a file from a template, or copy a path in the form you need."),
                OnboardingItem(symbol: "folder", title: "Move, copy and open", detail: "Send items to favourite folders, or open a folder in Terminal or your editor."),
                OnboardingItem(symbol: "hammer", title: "Your own tools", detail: "Add scripts and Shortcuts, and arrange the menu as you like."),
            ]
        )
        OnboardingPage.permission(extensionPermission, title: "Turn on the Finder extension")
        OnboardingPage.choices(
            title: "Start at login",
            message: "RightHand does the work behind the menu. Starting at login makes the first command of the day instant. It uses no power while idle.",
            symbol: OnboardingSymbol("power"),
            toggles: [
                OnboardingToggle("Open RightHand at login", detail: "You can change this in RightHand › General.",
                                 isOn: Binding(get: { model.opensAtLogin }, set: { model.setOpensAtLogin($0) })),
            ]
        )
        OnboardingPage.done(
            title: "Right-click in Finder",
            message: "Right-click a file, a folder or the empty space in a window to see RightHand’s commands.",
            items: [
                OnboardingItem(symbol: "slider.horizontal.3", title: "Arrange the menu", detail: "Open RightHand to reorder, hide or group commands."),
                OnboardingItem(symbol: "icloud.slash", title: "Not in iCloud Drive", detail: "Finder doesn’t show extension menus in synced folders."),
            ],
            finishTitle: "Open RightHand"
        )
    }

    /// The Finder extension as a permission page: one sentence on why, the button to System Settings, and the
    /// live on or off status.
    static var extensionPermission: OnboardingPermission {
        OnboardingPermission(
            id: "finder-extension",
            name: "Finder extension",
            symbol: OnboardingSymbol("contextualmenu.and.cursorarrow"),
            reason: "Finder shows RightHand’s commands only once its extension is on.",
            instructions: "In \(ExtensionSettingsPath.text), switch on RightHand.",
            settingsURL: URL(string: "x-apple.systempreferences:com.apple.ExtensionsPreferences")!,
            isGranted: { FIFinderSyncController.isExtensionEnabled }
        )
    }
}
