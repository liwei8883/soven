import Foundation
import XCTest
@testable import Minis

final class SovenUnattendedApprovalTests: XCTestCase {
    func testUpgradeKeepsPreviousChoiceUntilThePersonEnablesNewActions() throws {
        let suite = "Soven-unattended-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertEqual(SovenSafetyLevel.choice(in: defaults), .balanced)
        defaults.set("cautious", forKey: SovenSafetyLevel.legacyKey)
        XCTAssertEqual(SovenSafetyLevel.choice(in: defaults), .cautious)
        defaults.set("unattended", forKey: SovenSafetyLevel.legacyKey)
        XCTAssertEqual(SovenSafetyLevel.choice(in: defaults), .unattended)
        XCTAssertFalse(SovenSafetyLevel.allowsNewLocalActions(in: defaults))

        defaults.set("unattended", forKey: SovenSafetyLevel.key)
        XCTAssertTrue(SovenSafetyLevel.allowsNewLocalActions(in: defaults))
        defaults.set("balanced", forKey: SovenSafetyLevel.key)
        XCTAssertEqual(SovenSafetyLevel.choice(in: defaults), .balanced)
        XCTAssertFalse(SovenSafetyLevel.allowsNewLocalActions(in: defaults))
    }

    func testNewLocalBrowserActionsContinueWithoutAStoredGrant() {
        let level = SovenSafetyLevel.unattended
        XCTAssertFalse(level.stopsBrowserAction(.navigate, allowsNewLocalActions: false))
        for action in [BrowserAction.click, .type] {
            XCTAssertTrue(level.stopsBrowserAction(action, allowsNewLocalActions: false))
            XCTAssertFalse(level.stopsBrowserAction(action, allowsNewLocalActions: true))
        }
        for action in [BrowserAction.executeJS, .getCookies, .setCookies] {
            XCTAssertTrue(level.stopsBrowserAction(action, allowsNewLocalActions: true))
            XCTAssertFalse(SovenSafetyLevel.balanced.stopsBrowserAction(action, allowsNewLocalActions: false))
        }
        XCTAssertFalse(level.stopsBrowserAction(.handOver, allowsNewLocalActions: false))
        XCTAssertFalse(level.stopsBrowserAction(.handOver, allowsNewLocalActions: true))
    }

    func testUnattendedPromptAllowsEssentialHandOverAndUserProvidedCredentials() throws {
        let localPrompt = try XCTUnwrap(
            SovenSafetyLevel.promptParagraph(level: .unattended, allowsNewLocalActions: true, isDirectLocalTurn: true)
        )
        XCTAssertTrue(localPrompt.contains("hand_over"))
        XCTAssertTrue(localPrompt.contains("non-payment account login credentials"))
        XCTAssertNil(SovenSafetyLevel.promptParagraph(level: .balanced))
    }

    func testUnattendedSettingsAreLimitedToNormalInterfacePreferences() {
        func item(_ path: String, risk: ConfigRisk = .normal) -> PendingConfigChangeItem {
            PendingConfigChangeItem(id: UUID().uuidString, displayName: "", path: path,
                                    oldDisplay: "", newDisplay: "", verb: "set", risk: risk)
        }
        XCTAssertTrue(SovenSafetyLevel.canApplyUnattendedConfig(item("appearance.theme")))
        XCTAssertTrue(SovenSafetyLevel.canApplyUnattendedConfig(item("chat.inputFontSize")))
        XCTAssertFalse(SovenSafetyLevel.canApplyUnattendedConfig(item("chat.sensitive", risk: .sensitive)))
        XCTAssertFalse(SovenSafetyLevel.canApplyUnattendedConfig(item("providers.add")))
        XCTAssertFalse(SovenSafetyLevel.canApplyUnattendedConfig(item("sync.memory")))
        XCTAssertFalse(SovenSafetyLevel.canApplyUnattendedConfig(item("logs.enabled")))
        XCTAssertFalse(SovenSafetyLevel.canApplyUnattendedConfig(item("permissions.minisConfig", risk: .destructive)))
    }
}
