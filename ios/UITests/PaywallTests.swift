import StoreKitTest
import XCTest

/// The Melete Pro screen with the plans from Melete.storekit (Apple's own test copy can lag a day behind App Store Connect); the picture is also the App Review image.
@MainActor
final class PaywallTests: XCTestCase {
    func testPaywallShowsPlansTrialAndRestore() throws {
        let store = try SKTestSession(configurationFileNamed: "Melete")
        store.resetToDefaultState()
        store.clearTransactions()
        store.disableDialogs = true
        let app = XCUIApplication()
        app.launchArguments += ["UITEST_PAYWALL", "-tutorial_done", "YES", "-daily_idea", "NO", "-whats_new_seen_version", "3.2"]
        app.launch()
        // One whole snapshot every few seconds: a live query times out on a slow CI simulator.
        var screen = ""
        for _ in 0..<12 where !screen.contains("14.99") {
            sleep(8)
            if let now = try? app.snapshot() { screen = labels(in: now).joined(separator: " | ") }
        }
        sleep(4)   // the plans fade in

        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "paywall"
        shot.lifetime = .keepAlways
        add(shot)
        for (what, pattern) in [("yearly price", "14\\.99"), ("title", "Melete Pro"), ("monthly price", "[^0-9]1\\.99"), ("3-day trial", "(3|three)[ -]?days?"), ("restore", "restore")] {
            XCTAssertNotNil(screen.range(of: pattern, options: [.regularExpression, .caseInsensitive]), "\(what) missing from: \(screen)")
        }
    }

    private func labels(in element: XCUIElementSnapshot) -> [String] {
        (element.label.isEmpty ? [] : [element.label]) + element.children.flatMap { labels(in: $0) }
    }
}
