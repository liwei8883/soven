import XCTest
@testable import Minis

final class SovenCodingTimelineTests: XCTestCase {
    func testToolsGroupAboveAllRepliesWithoutMovingUserMessages() {
        let items = [
            SovenCodingItem(["id": "u1", "turn_id": "t1", "kind": "message", "role": "user"]),
            SovenCodingItem(["id": "a1", "turn_id": "t1", "kind": "message", "role": "assistant"]),
            SovenCodingItem(["id": "c1", "turn_id": "t1", "kind": "command"]),
            SovenCodingItem(["id": "p1", "turn_id": "t1", "kind": "file_change"]),
            SovenCodingItem(["id": "a2", "turn_id": "t1", "kind": "message", "role": "assistant"]),
            SovenCodingItem(["id": "u2", "turn_id": "t2", "kind": "message", "role": "user"]),
            SovenCodingItem(["id": "c2", "turn_id": "t2", "kind": "tool"]),
            SovenCodingItem(["id": "a3", "turn_id": "t2", "kind": "message", "role": "assistant"]),
        ]
        let groups = SovenCodingTurn.group(items)
        XCTAssertEqual(groups.count, 4)
        XCTAssertEqual(groups[0].messages.map(\.id), ["u1"])
        XCTAssertTrue(groups[0].tools.isEmpty)
        XCTAssertEqual(groups[1].messages.map(\.id), ["a1", "a2"])
        XCTAssertEqual(groups[1].tools.map(\.id), ["c1", "p1"])
        XCTAssertEqual(groups[2].messages.map(\.id), ["u2"])
        XCTAssertEqual(groups[3].tools.map(\.id), ["c2"])
    }

    func testToolGroupKeepsIdentityDuringStreamingAndHandlesMissingTurnIds() {
        let command = SovenCodingItem(["id": "c1", "kind": "command", "status": "running"])
        let reply = SovenCodingItem(["id": "a1", "kind": "message", "role": "assistant"])
        let user = SovenCodingItem(["id": "u2", "kind": "message", "role": "user"])
        let second = SovenCodingItem(["id": "c2", "turn_id": "t2", "kind": "tool"])
        let third = SovenCodingItem(["id": "c3", "turn_id": "t3", "kind": "tool"])
        XCTAssertEqual(SovenCodingTurn.group([command])[0].id,
                       SovenCodingTurn.group([command, reply])[0].id)
        let groups = SovenCodingTurn.group([command, reply, user, second, third])
        XCTAssertEqual(groups.map(\.id), ["c1", "u2", "c2", "c3"])
        XCTAssertTrue(SovenCodingTurn.group([]).isEmpty)
    }

    func testFileDetailTargetKeepsItsOwnReferenceAndRun() {
        let file = SovenCodingFile(path: "a.swift", reference: "p1:0", additions: 2, deletions: 1)
        let target = SovenCodingDetailTarget.file(file, runId: "r1")
        guard case let .file(selected, runId) = target else {
            return XCTFail("A file opens a diff, not execution details")
        }
        XCTAssertEqual(selected.reference, "p1:0")
        XCTAssertEqual(runId, "r1")
        XCTAssertEqual(target.id, "file|r1|p1:0")
    }

    func testContinuationTextMatchesHistoryWithoutAnExtraUserMessage() {
        let text = "Continuing an earlier chat titled 'test'.\n\nLast exchange:\nassistant: context\n\nNow: how many?"
        let run = SovenCodingBridge.LiveRun(text: text, status: "done")
        let items = [
            SovenCodingItem(["id": "u", "sequence": 1, "role": "user", "text": text]),
            SovenCodingItem(["id": "a", "sequence": 2, "role": "assistant", "text": "19"]),
        ]
        XCTAssertTrue(SovenCodingBridge.hasRecordedReply(run, in: items, before: []))
        XCTAssertFalse(SovenCodingBridge.hasRecordedReply(run, in: items, before: ["u"]))
        XCTAssertFalse(SovenCodingBridge.hasRecordedReply(
            SovenCodingBridge.LiveRun(text: "how many?", status: "done"), in: items, before: []))
        XCTAssertFalse(SovenCodingBridge.hasRecordedReply(
            SovenCodingBridge.LiveRun(text: text), in: items, before: []))
    }

    func testResumeConflictArrivesThroughOwnedRunSnapshot() {
        let run = SovenCodingBridge.LiveRun(text: "how many?", id: "r1")
        let failed = SovenCodingBridge.snapshot(run, reply: ["runs": [
            ["id": "r1", "status": "failed", "resume_conflict": [
                "process": "codex (PID 123)", "continuation": "context\nNow: how many?",
            ]],
        ]])
        XCTAssertEqual(failed.resumeConflict?.process, "codex (PID 123)")
        XCTAssertEqual(failed.resumeConflict?.continuation, "context\nNow: how many?")
        XCTAssertFalse(failed.isActive)
    }
    func testStableItemRevisionsReplace() {
        let started = SovenCodingItem(["id": "c1", "revision": 1, "status": "running"])
        let ended = SovenCodingItem(["id": "c1", "revision": 2, "status": "completed"])
        let merged = SovenCodingItem.merge([started], [ended, started])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].status, "completed")
    }

    func testLiveEventUsesSameIdentity() {
        let event: [String: Any] = ["kind": "item", "item": ["id": "c1", "revision": 1, "kind": "command"]]
        var run = SovenCodingBridge.LiveRun(text: "test")
        run = SovenCodingBridge.step(run, event: event)
        run = SovenCodingBridge.step(run, event: event)
        XCTAssertEqual(run.items.count, 1)
    }

    func testAuthorizationAndSnapshotFollowOnlyTheSentRun() {
        var run = SovenCodingBridge.LiveRun(text: "test", status: "starting")
        XCTAssertTrue(run.isActive)
        run = SovenCodingBridge.step(run, event: ["kind": "authorization"])
        XCTAssertEqual(run.status, "authorizing")
        run = SovenCodingBridge.finish(run, reply: ["id": "r1", "status": "running"])
        let other: [String: Any] = ["runs": [["id": "r2", "status": "done", "output": "other"]]]
        XCTAssertEqual(SovenCodingBridge.snapshot(run, reply: other), run)
        run = SovenCodingBridge.snapshot(run, reply: ["runs": [
            ["id": "r1", "session_id": "new-session", "status": "done", "output": "finished"],
        ]])
        XCTAssertFalse(run.isActive)
        XCTAssertEqual(run.sessionId, "new-session")
        XCTAssertEqual(run.output, "finished")
    }

    func testSnapshotReportsFailureAndStopWithoutWaitingForSend() {
        let run = SovenCodingBridge.LiveRun(text: "test", id: "r1")
        let failed = SovenCodingBridge.snapshot(run, reply: ["runs": [
            ["id": "r1", "status": "failed", "error": "quota"],
        ]])
        XCTAssertFalse(failed.isActive)
        XCTAssertEqual(failed.error, "quota")
        let stopped = SovenCodingBridge.snapshot(run, reply: ["runs": [["id": "r1", "status": "stopped"]]])
        XCTAssertFalse(stopped.isActive)
        XCTAssertEqual(stopped.status, "stopped")
    }

    func testFileChangesAppearUnderOnlyTheLastReplyOfTheirTurn() {
        let earlier = SovenCodingItem(["id": "a1", "turn_id": "t1", "role": "assistant", "kind": "message"])
        let final = SovenCodingItem(["id": "a2", "turn_id": "t1", "role": "assistant", "kind": "message"])
        let patch = SovenCodingItem(["id": "p1", "turn_id": "t1", "kind": "file_change",
                                       "files": [["path": "a.swift", "diff_reference": "p1:0"]]])
        let other = SovenCodingItem(["id": "p2", "turn_id": "t2", "kind": "file_change",
                                       "files": [["path": "b.swift"]]])
        let failed = SovenCodingItem(["id": "p3", "turn_id": "t1", "kind": "file_change",
                                        "status": "failed", "files": [["path": "c.swift"]]])
        let items = [earlier, patch, final, other, failed]
        XCTAssertTrue(SovenCodingItem.changes(after: earlier, in: items).isEmpty)
        XCTAssertEqual(SovenCodingItem.changes(after: final, in: items).map(\.id), ["p1"])
    }

    func testDiffHasOnlyRecordedLineNumbers() {
        let raw = SovenCodingDiffLine.parse("@@\n-old\n+new")
        XCTAssertNil(raw[1].old)
        XCTAssertNil(raw[2].new)
        let unified = SovenCodingDiffLine.parse("@@ -3,2 +7,2 @@\n-old\n+new\n context")
        XCTAssertEqual(unified[1].old, 3)
        XCTAssertEqual(unified[2].new, 7)
        XCTAssertEqual(unified[3].old, 4)
        XCTAssertEqual(unified[3].new, 8)
    }

    func testDiffGutterOnlyReservesSpaceForRecordedNumbers() {
        let raw = SovenCodingDiffLine.parse("@@\n-old\n+new")
        XCTAssertEqual(SovenCodingDiffLine.numberWidth(in: raw), 0)
        let numbered = SovenCodingDiffLine.parse("@@ -3,2 +7,2 @@\n-old\n+new")
        XCTAssertEqual(SovenCodingDiffLine.numberWidth(in: numbered), 20)
        let large = SovenCodingDiffLine.parse("@@ -12345,1 +12345,1 @@\n context")
        XCTAssertEqual(SovenCodingDiffLine.numberWidth(in: large), 44)
        XCTAssertFalse(SovenCodingDiffLine.parse("--- a.swift")[0].isDeletion)
        XCTAssertFalse(SovenCodingDiffLine.parse("+++ a.swift")[0].isAddition)
        XCTAssertTrue(raw[1].isDeletion)
        XCTAssertTrue(raw[2].isAddition)
    }
}
