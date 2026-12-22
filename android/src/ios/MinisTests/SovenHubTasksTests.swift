import XCTest
@testable import Minis

/// The bookkeeping behind `stop {call | conversation}` on the iPhone (docs/hub.md): the run a
/// `stop` ends is the one the task frame opened, or the sender's run in the named conversation,
/// and never another device's. The Android twin is HubTasksTest.
@MainActor
final class SovenHubTasksTests: XCTestCase {

    override func setUp() {
        super.setUp()
        SovenHubTasks.running = [:]
    }

    override func tearDown() {
        SovenHubTasks.running = [:]
        super.tearDown()
    }

    func testPromptCarriesTheAskingDevicesLanguage() {
        // A device's Muse gets the context and, with `language`, the language to answer in.
        let fromPhone = SovenHubTasks.prompt(text: "weather tomorrow", senderName: "Pixel", senderKind: "phone", language: "zh-Hans")
        XCTAssertTrue(fromPhone.contains("Pixel"))
        XCTAssertTrue(fromPhone.contains("tagged zh-Hans"))
        XCTAssertTrue(fromPhone.hasSuffix("\n\nweather tomorrow"))
        // Without the tag the model goes by the text; nothing is said about a language tag.
        let untagged = SovenHubTasks.prompt(text: "weather tomorrow", senderName: "Pixel", senderKind: "computer", language: nil)
        XCTAssertFalse(untagged.contains("tagged"))
        XCTAssertEqual(SovenHubTasks.prompt(text: "weather tomorrow", senderName: "Pixel", senderKind: "computer", language: "  "), untagged, "blank counts as absent")
        // A web console speaks for the person: no context line, the tag still counts.
        let fromWeb = SovenHubTasks.prompt(text: "weather tomorrow", senderName: "web", senderKind: "web", language: "fr")
        XCTAssertEqual(fromWeb, "Answer in the language tagged fr; the device that asked shows its screens in it.\n\nweather tomorrow")
        XCTAssertEqual(SovenHubTasks.prompt(text: "weather tomorrow", senderName: "web", senderKind: "web", language: nil), "weather tomorrow")
        // An overlong tag is cut, so a stray value cannot pad the prompt.
        XCTAssertTrue(SovenHubTasks.prompt(text: "x", senderName: "web", senderKind: "web", language: String(repeating: "a", count: 80)).contains("tagged " + String(repeating: "a", count: 20) + ";"))
    }

    func testConversationKeyIsTheNamedOneOrOnePerDevice() {
        XCTAssertEqual(SovenHubTasks.conversationKey(senderId: "mac", conversation: nil), "from-mac")
        XCTAssertEqual(SovenHubTasks.conversationKey(senderId: "mac", conversation: "  "), "from-mac")
        XCTAssertEqual(SovenHubTasks.conversationKey(senderId: "", conversation: nil), "from-unknown")
        XCTAssertEqual(SovenHubTasks.conversationKey(senderId: "mac", conversation: "t-1"), "t-1")
    }

    func testStopByCallFindsTheRunTheFrameOpened() {
        SovenHubTasks.running["c1"] = .init(senderId: "mac", conversation: "from-mac")
        XCTAssertEqual(SovenHubTasks.find(senderId: "mac", callId: "c1", conversation: nil), "c1")
        XCTAssertNil(SovenHubTasks.find(senderId: "mac", callId: "c9", conversation: "elsewhere"))
        XCTAssertNil(SovenHubTasks.find(senderId: "mac", callId: "c9", conversation: nil))
        XCTAssertNil(SovenHubTasks.find(senderId: "mac", callId: "c9", conversation: "from-mac"))
        XCTAssertFalse(SovenHubTasks.stop(args: ["call": "c9"], from: ["id": "mac"]))
        XCTAssertEqual(SovenHubTasks.running["c1"]?.stopped, false)
    }

    func testStopByConversationDefaultsToTheSendersOwn() {
        SovenHubTasks.running["c1"] = .init(senderId: "mac", conversation: "from-mac")
        SovenHubTasks.running["c2"] = .init(senderId: "mac", conversation: "t-1")
        XCTAssertEqual(SovenHubTasks.find(senderId: "mac", callId: nil, conversation: nil), "c1")
        XCTAssertEqual(SovenHubTasks.find(senderId: "mac", callId: "", conversation: "t-1"), "c2")
        XCTAssertNil(SovenHubTasks.find(senderId: "mac", callId: nil, conversation: "t-2"))
    }

    func testAnotherDeviceCannotStopIt() {
        SovenHubTasks.running["c1"] = .init(senderId: "mac", conversation: "t-1")
        XCTAssertNil(SovenHubTasks.find(senderId: "pc", callId: "c1", conversation: nil))
        XCTAssertNil(SovenHubTasks.find(senderId: "pc", callId: nil, conversation: "t-1"))
        XCTAssertFalse(SovenHubTasks.stop(args: ["call": "c1"], from: ["id": "pc"]))
        XCTAssertEqual(SovenHubTasks.running["c1"]?.stopped, false)
    }

    func testStopMarksTheRunSoTheTaskAnswersCancelled() {
        SovenHubTasks.running["c1"] = .init(senderId: "mac", conversation: "from-mac")
        XCTAssertTrue(SovenHubTasks.stop(args: [:], from: ["id": "mac"]))
        XCTAssertEqual(SovenHubTasks.running["c1"]?.stopped, true)
        XCTAssertFalse(SovenHubTasks.stop(args: ["conversation": "none"], from: ["id": "mac"]))
    }
}
