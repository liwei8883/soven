import XCTest
@testable import Minis

/// Where a model call sits, as the phone tells the relay (relay 0.31): the run kind armed for a
/// session until its turn ends, the turn and step counted per call, the headers and the fields an
/// own-key turn repeats, and the shape the events are kept to before they travel. The Android
/// twins are ProvenanceTest and ClientEventsTest.
final class SovenProvenanceTests: XCTestCase {

    override func setUp() {
        super.setUp()
        SovenProvenance.reset()
        SovenClientEvents.reset()
    }

    private func user(_ text: String) -> AgentMessage { AgentMessage(role: .user, parts: [.text(text)]) }
    private func assistant(_ text: String) -> AgentMessage { AgentMessage(role: .assistant, parts: [.text(text)]) }
    private func toolResult() -> AgentMessage { AgentMessage(role: .user, parts: [.toolResult(id: "c1", name: "bash", content: "ok", isError: false)]) }

    func testTurnAndStepAreCountedFromTheRequestWithoutASession() {
        let messages = [user("hi"), assistant("call"), toolResult(), assistant("again"), toolResult()]
        XCTAssertEqual(SovenProvenance.turnOf(messages), 1, "a tool result is not a turn of the person's")
        XCTAssertEqual(SovenProvenance.stepOf(messages), 3)
        let f = SovenProvenance.fields(session: nil, turns: 0, conversation: "minis-x", messages: messages)
        XCTAssertEqual(f, SovenProvenance.Fields(run: "person", turn: 1, step: 3))
        XCTAssertEqual(f.headers, ["X-Soven-Run": "person", "X-Soven-Turn": "1", "X-Soven-Step": "3", "X-Soven-Platform": "ios"])
    }

    func testASessionCountsItsOwnStepsAndTheChatsTurnWins() {
        let m = [user("hi")]
        let a = SovenProvenance.fields(session: "s1", turns: 7, conversation: "minis-c", messages: m)
        let b = SovenProvenance.fields(session: "s1", turns: 7, conversation: "minis-c", messages: m)
        XCTAssertEqual(a.turn, 7, "the chat's count, not the request's (older rows may be compacted away)")
        XCTAssertEqual(a.step, 1)
        XCTAssertEqual(b.step, 2)
        // the next turn starts counting from one again
        let c = SovenProvenance.fields(session: "s1", turns: 8, conversation: "minis-c", messages: m)
        XCTAssertEqual(c.turn, 8)
        XCTAssertEqual(c.step, 1)
        XCTAssertEqual(SovenProvenance.turnNo(session: "s1"), 8)
        XCTAssertEqual(SovenProvenance.conversationOf(session: "s1"), "minis-c")
        XCTAssertEqual(SovenProvenance.sessionOf(conversation: "minis-c"), "s1")
    }

    func testTheArmedRunLastsUntilTheTurnEnds() {
        SovenProvenance.arm(session: "s2", run: SovenProvenance.runSchedule)
        XCTAssertEqual(SovenProvenance.runOf(session: "s2"), "schedule")
        let f = SovenProvenance.fields(session: "s2", turns: 1, conversation: "minis-d", messages: [user("x")])
        XCTAssertEqual(f.run, "schedule")
        SovenProvenance.turnEnded(session: "s2")
        XCTAssertEqual(SovenProvenance.runOf(session: "s2"), "person")
        XCTAssertEqual(SovenProvenance.fields(session: "s2", turns: 2, conversation: "minis-d", messages: [user("x")]).step, 1)
        // a word the relay would not take is not armed
        SovenProvenance.arm(session: "s2", run: "Not A Run")
        XCTAssertEqual(SovenProvenance.runOf(session: "s2"), "person")
    }

    func testTheRelaysIdAndAnOwnTurnsIdNameTheTurn() {
        _ = SovenProvenance.fields(session: "s3", turns: 1, conversation: "minis-e", messages: [user("x")])
        SovenProvenance.noteResponse(conversation: "minis-e", requestId: " req-12:ab ")
        XCTAssertEqual(SovenProvenance.turnRef(session: "s3"), SovenProvenance.TurnRef(id: "req-12:ab", own: false))
        SovenProvenance.noteResponse(conversation: "minis-e", requestId: "has space") // not an id
        XCTAssertEqual(SovenProvenance.turnRef(session: "s3")?.id, "req-12:ab")
        SovenProvenance.noteOwnTurn(session: "s3", id: "own-1")
        XCTAssertEqual(SovenProvenance.turnRef(session: "s3"), SovenProvenance.TurnRef(id: "own-1", own: true))
    }

    func testTheFieldsGoIntoAnOwnTurn() {
        var turn: [String: Any] = ["id": "t"]
        SovenProvenance.Fields(run: "feed", turn: 3, step: 2).into(&turn)
        XCTAssertEqual(turn["run"] as? String, "feed")
        XCTAssertEqual(turn["turn"] as? Int, 3)
        XCTAssertEqual(turn["step"] as? Int, 2)
        XCTAssertEqual(turn["platform"] as? String, "ios")
        var bare: [String: Any] = [:]
        SovenProvenance.Fields(run: "person", turn: 0, step: 0).into(&bare)
        XCTAssertNil(bare["turn"])
        XCTAssertNil(bare["step"])
    }

    // MARK: Events

    func testAnEventKeepsCodesAndDropsProse() throws {
        let e = try XCTUnwrap(SovenClientEvents.event(
            kind: "turn.feedback",
            data: ["vote": "down", "reason": "wrong", "turn_no": 4, "ok": true, "note": "this is prose, with a comma", "Bad-Key": "x", "nothing": nil],
            turn: SovenProvenance.TurnRef(id: "own-9", own: true),
            conversation: "minis-f",
            now: Date(timeIntervalSince1970: 1_700_000_000)
        ))
        XCTAssertEqual(e["kind"] as? String, "turn.feedback")
        XCTAssertEqual(e["ts"] as? Int, 1_700_000_000)
        XCTAssertEqual(e["turn"] as? String, "own-9")
        XCTAssertEqual(e["source"] as? String, "own")
        XCTAssertEqual(e["conversation"] as? String, "minis-f")
        let data = try XCTUnwrap(e["data"] as? [String: Any])
        XCTAssertEqual(data["vote"] as? String, "down")
        XCTAssertEqual(data["turn_no"] as? Int, 4)
        XCTAssertEqual(data["ok"] as? Bool, true)
        XCTAssertNil(data["note"], "prose is left out, never cut")
        XCTAssertNil(data["Bad-Key"])
        XCTAssertNil(data["nothing"])
        XCTAssertNil(SovenClientEvents.event(kind: "Turn.Feedback", data: [:]), "a kind the relay would drop is not sent at all")
        XCTAssertNil(SovenClientEvents.event(kind: "a.b.c.d.e", data: [:]))
        XCTAssertNotNil(SovenClientEvents.event(kind: "hands.step", data: [:]))
    }

    func testBatchesGoToTheSenderWhenEnabled() async {
        final class Box: @unchecked Sendable { var batches: [[[String: Any]]] = [] }
        let box = Box()
        SovenClientEvents.enabled = { true }
        SovenClientEvents.sender = { events in box.batches.append(events) }
        for i in 0..<(SovenClientEvents.batch + 5) {
            SovenClientEvents.add(kind: "turn.ended", data: ["ended": "aborted", "turn_no": i])
        }
        XCTAssertEqual(SovenClientEvents.pending, SovenClientEvents.batch + 5)
        await SovenClientEvents.drainNow()
        XCTAssertEqual(box.batches.count, 2, "a hundred at most per request")
        XCTAssertEqual(box.batches[0].count, SovenClientEvents.batch)
        XCTAssertEqual(box.batches[1].count, 5)
        XCTAssertEqual(SovenClientEvents.pending, 0)
        XCTAssertEqual(SovenClientEvents.sent, 2)
    }

    func testNothingGoesWithoutAnAccount() async {
        final class Box: @unchecked Sendable { var sent = 0 }
        let box = Box()
        SovenClientEvents.enabled = { false }
        SovenClientEvents.sender = { _ in box.sent += 1 }
        SovenClientEvents.add(kind: "turn.ended", data: ["ended": "error"])
        await SovenClientEvents.drainNow()
        XCTAssertEqual(box.sent, 0)
        XCTAssertEqual(SovenClientEvents.pending, 0, "dropped, not hoarded")
        XCTAssertEqual(SovenClientEvents.dropped, 1)
    }

    @MainActor
    func testTheGatesTwoEventsFollowTheSetting() async {
        // the record hears what upstream's permission check decided, as codes; never the command's arguments
        let bypass = await SovenGateEvents.events(command: "apple-healthkit", level: .bypass, asked: false, allowed: true, waited: 0)
        XCTAssertEqual(bypass.count, 1)
        XCTAssertEqual(bypass[0].kind, "sentinel.decision")
        XCTAssertEqual(bypass[0].data["decision"] as? String, "allow")
        XCTAssertEqual(bypass[0].data["by"] as? String, "policy")
        XCTAssertEqual(bypass[0].data["class"] as? String, "privacy")
        XCTAssertEqual(bypass[0].data["risk"] as? String, "sensitive")
        let denied = await SovenGateEvents.events(command: "apple-speak", level: .notAllowed, asked: false, allowed: false, waited: 0)
        XCTAssertEqual(denied[0].data["decision"] as? String, "deny")
        XCTAssertEqual(denied[0].data["risk"] as? String, "moderate")
        let granted = await SovenGateEvents.events(command: "apple-photos", level: .askOnce, asked: false, allowed: true, waited: 0)
        XCTAssertEqual(granted.count, 1)
        XCTAssertEqual(granted[0].data["by"] as? String, "grant")
        let asked = await SovenGateEvents.events(command: "apple-photos", level: .askOnce, asked: true, allowed: true, waited: 4.2)
        XCTAssertEqual(asked.count, 2)
        XCTAssertEqual(asked[0].data["decision"] as? String, "ask")
        XCTAssertEqual(asked[1].kind, "approval.result")
        XCTAssertEqual(asked[1].data["allow"] as? Bool, true)
        XCTAssertEqual(asked[1].data["by"] as? String, "person")
        XCTAssertEqual(asked[1].data["scope"] as? String, "conversation")
        XCTAssertEqual(asked[1].data["waited_s"] as? Int, 4)
        let timedOut = await SovenGateEvents.events(command: "apple-photos", level: .askOnce, asked: true, allowed: false, waited: 30)
        XCTAssertEqual(timedOut[1].data["by"] as? String, "timeout")
        XCTAssertNil(timedOut[1].data["scope"] ?? nil)
    }
}
