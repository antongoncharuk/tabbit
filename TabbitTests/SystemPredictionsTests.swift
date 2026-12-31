import XCTest
@testable import Tabbit

/// Runs on a value in memory: the tests never touch the Mac's own keyboard setting.
@MainActor
final class SystemPredictionsTests: XCTestCase {
    private final class Fake {
        var value: Bool?
    }

    private func make(_ value: Bool?) -> (SystemPredictions, Fake) {
        let fake = Fake()
        fake.value = value
        return (SystemPredictions(store: .init(read: { fake.value }, write: { fake.value = $0 })), fake)
    }

    func testOnUnlessTheMacSaysOff() {
        XCTAssertFalse(make(nil).0.areOff, "macOS has them on by default")
        XCTAssertFalse(make(true).0.areOff)
        XCTAssertTrue(make(false).0.areOff)
    }

    func testTurningOffAndBackGivesMacOSItsDefault() {
        let (predictions, fake) = make(nil)
        predictions.setOff(true)
        XCTAssertEqual(fake.value, false)
        XCTAssertTrue(predictions.areOff)
        predictions.setOff(false)
        XCTAssertNil(fake.value)
        XCTAssertFalse(predictions.areOff)
    }

    func testNoticesAChangeMadeInSystemSettings() {
        let (predictions, fake) = make(nil)
        fake.value = false
        predictions.refresh()
        XCTAssertTrue(predictions.areOff)
    }

    func testTheTourChangesItOnlyWhenAsked() throws {
        let (predictions, fake) = make(nil)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "SystemPredictionsTests-\(UUID().uuidString)"))
        let model = OnboardingModel.forApp(preferences: Preferences(defaults: defaults), keys: .defaults,
                                           systemPredictions: predictions)
        model.go(to: .personalize)
        XCTAssertNil(fake.value)
        XCTAssertFalse(model.systemPredictionsOff)
        model.toggleSystemPredictions()
        XCTAssertEqual(fake.value, false)
        XCTAssertTrue(model.systemPredictionsOff)
        model.toggleSystemPredictions()
        XCTAssertNil(fake.value)
    }

    func testAReviewRenderKeepsItToItself() {
        let model = OnboardingModel(step: .personalize, keys: .defaults, isSnapshot: true)
        model.toggleSystemPredictions()
        XCTAssertTrue(model.systemPredictionsOff)
        XCTAssertNil(model.systemPredictions)
    }

    func testSettingsSearchFindsIt() {
        for query in ["predictive", "inline predictions", "grey suggestions"] {
            XCTAssertTrue(SettingsSearchIndex.search(query).contains { $0.title == SystemPredictionsCopy.title }, query)
        }
    }
}
