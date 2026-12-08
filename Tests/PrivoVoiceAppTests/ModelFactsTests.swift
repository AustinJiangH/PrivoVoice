// The plain-words wording for model facts (the single-pass audio limit).

import XCTest
@testable import PrivoVoiceApp

final class ModelFactsTests: XCTestCase {

    func testDurationText() {
        XCTAssertEqual(ModelFacts.durationText(seconds: 30), "30 s")
        XCTAssertEqual(ModelFacts.durationText(seconds: 35), "35 s")
        XCTAssertEqual(ModelFacts.durationText(seconds: 60), "1 min")
        XCTAssertEqual(ModelFacts.durationText(seconds: 90), "1 min 30 s")
        XCTAssertEqual(ModelFacts.durationText(seconds: 1440), "24 min")
        XCTAssertEqual(ModelFacts.durationText(seconds: 3600), "1 h")
        XCTAssertEqual(ModelFacts.durationText(seconds: 5400), "1 h 30 min")
        XCTAssertEqual(ModelFacts.durationText(seconds: 30.7), "31 s")
    }

    func testAudioLimitWording() {
        XCTAssertEqual(ModelFacts.audioLimitText(maxAudioSeconds: 35), "Up to 35 s per pass")
        XCTAssertEqual(ModelFacts.audioLimitText(maxAudioSeconds: 1440), "Up to 24 min per pass")
        XCTAssertEqual(ModelFacts.audioLimitText(maxAudioSeconds: nil), "No length limit")
        XCTAssertEqual(ModelFacts.audioLimitHelp(maxAudioSeconds: 30),
                       "Longer dictation is split automatically; nothing is cut off.")
        XCTAssertTrue(ModelFacts.audioLimitHelp(maxAudioSeconds: nil).contains("as long as you like"))
    }
}
