import SwiftUI
import XCTest
@testable import Promptly

final class AppearanceModeTests: XCTestCase {
    private func freshPrefs() -> (name: String, prefs: Prefs) {
        let name = "promptly.tests.\(UUID().uuidString)"
        return (name, Prefs(defaults: UserDefaults(suiteName: name)!))
    }

    func testSystemIsTheDefaultAndFollowsThePhone() {
        let store = freshPrefs()
        XCTAssertEqual(store.prefs.appearance, .system)
        XCTAssertNil(AppearanceMode.system.colorScheme)
        XCTAssertEqual(AppearanceMode.system.interfaceStyle, .unspecified)
        UserDefaults().removePersistentDomain(forName: store.name)
    }

    func testLightAndDarkPinTheColorScheme() {
        XCTAssertEqual(AppearanceMode.light.colorScheme, .light)
        XCTAssertEqual(AppearanceMode.dark.colorScheme, .dark)
        XCTAssertEqual(AppearanceMode.light.interfaceStyle, .light)
        XCTAssertEqual(AppearanceMode.dark.interfaceStyle, .dark)
        XCTAssertEqual(AppearanceMode.allCases.map(\.label), ["System", "Light", "Dark"])
    }

    func testAppearancePersistsAndUnknownValuesFallBackToSystem() {
        let store = freshPrefs()
        store.prefs.appearance = .dark
        XCTAssertEqual(Prefs(defaults: store.prefs.defaults).appearance, .dark)
        store.prefs.appearance = .light
        XCTAssertEqual(Prefs(defaults: store.prefs.defaults).appearance, .light)
        store.prefs.defaults.set("sepia", forKey: "appearance")
        XCTAssertEqual(Prefs(defaults: store.prefs.defaults).appearance, .system)
        UserDefaults().removePersistentDomain(forName: store.name)
    }
}
