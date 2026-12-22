import XCTest
@testable import Minis

/// The pure parts of the Soven iPhone layer, pinned so they cannot drift from Android:
/// the fences the model writes, the words that change the avatar, the goal and feed blocks,
/// the scheduler's arithmetic, the region rule, the model menu and the first-run gating.
/// Android: AvatarFlowTest, GoalFlowTest, FencesTest, FirstRunSetupTest, SharedConnectorsTest.
@MainActor
final class SovenLogicTests: XCTestCase {

    // MARK: - Step visibility

    func testHiddenStepsStayOffWhenMainChatIsReset() {
        let suite = "SovenLogicTests.steps.reset.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(false, forKey: SovenSteps.key)
        defaults.set("old-main-session", forKey: SovenMainChat.key)

        // SovenMainChat.startFresh removes only its session pointer.
        defaults.removeObject(forKey: SovenMainChat.key)

        let blocks = [
            AssistantBlock(kind: .shellTool(command: "true"), content: "done"),
            AssistantBlock(kind: .text, content: "Finished"),
        ]
        let visible = SovenSteps.visibleBlocks(
            blocks,
            active: false,
            showSteps: SovenSteps.storedValue(in: defaults)
        )
        XCTAssertEqual(visible.map(\.kind), [.text])
    }

    func testHiddenStepsStayOffWhenFinishedChatIsRestoredAfterRelaunch() {
        let suite = "SovenLogicTests.steps.relaunch.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(false, forKey: SovenSteps.key)

        // A new defaults reader models a new process restoring persisted chat blocks.
        let relaunchedDefaults = UserDefaults(suiteName: suite)!
        let blocks = [
            AssistantBlock(kind: .browserTool(action: "navigate"), content: "done"),
            AssistantBlock(kind: .text, content: "Finished"),
        ]
        XCTAssertEqual(
            SovenSteps.visibleBlocks(
                blocks,
                active: false,
                showSteps: SovenSteps.storedValue(in: relaunchedDefaults)
            ).map(\.kind),
            [.text]
        )
        XCTAssertEqual(
            SovenSteps.visibleBlocks(
                blocks,
                active: true,
                showSteps: SovenSteps.storedValue(in: relaunchedDefaults)
            ).map(\.kind),
            blocks.map(\.kind),
            "the currently running turn still shows its steps"
        )
    }

    func testBlankTextSeparatorsBetweenToolStepsAreSkipped() {
        XCTAssertFalse(SovenSteps.hasVisibleText(""))
        XCTAssertFalse(SovenSteps.hasVisibleText(" \n\t\r\n "))
        XCTAssertTrue(SovenSteps.hasVisibleText(" \nHello"))

        let finishedBlocks = [
            AssistantBlock(kind: .text, content: "\n"),
            AssistantBlock(kind: .shellTool(command: "ls"), content: "ok"),
            AssistantBlock(kind: .text, content: "  \n\n  "),
            AssistantBlock(kind: .shellTool(command: "pwd"), content: "/"),
            AssistantBlock(kind: .text, content: "All done."),
            AssistantBlock(kind: .text, content: "\n"),
        ]
        XCTAssertEqual(
            SovenSteps.visibleBlocks(finishedBlocks, active: false, showSteps: true).map(\.content),
            ["ok", "/", "All done."],
            "finished chats with steps visible drop blank whitespace-only text separators"
        )
        XCTAssertEqual(
            SovenSteps.visibleBlocks(finishedBlocks, active: false, showSteps: false).map(\.content),
            ["All done."],
            "finished chats with steps hidden keep only visible text replies"
        )

        let activeWithStreamingTail = [
            AssistantBlock(kind: .text, content: "\n"),
            AssistantBlock(kind: .shellTool(command: "ls"), content: "ok"),
            AssistantBlock(kind: .text, content: ""),
        ]
        XCTAssertEqual(
            SovenSteps.visibleBlocks(activeWithStreamingTail, active: true, showSteps: true).map(\.kind),
            [.shellTool(command: "ls"), .text],
            "an active turn drops finalized blank separators while keeping its trailing streaming text slot"
        )
    }

    // MARK: - Fences

    func testFencesFindTheLastBlockAndStripIt() {
        let text = """
        Here you go.
        ```soven-goal
        {"title": "Run twice a week", "check_every_hours": 72}
        ```
        And an update later:
        ```soven-goal
        {"title": "Run three times a week"}
        ```
        Done.
        """
        XCTAssertTrue(SovenFences.contains(text))
        XCTAssertTrue(SovenFences.contains(text, kind: "goal"))
        XCTAssertFalse(SovenFences.contains(text, kind: "feed"))
        XCTAssertEqual(SovenFences.blocks("goal", in: text).count, 2)
        XCTAssertEqual(SovenFences.lastObject("goal", in: text)?["title"] as? String, "Run three times a week")
        let stripped = SovenFences.strip(text)
        XCTAssertFalse(stripped.contains("soven-goal"))
        XCTAssertTrue(stripped.contains("Here you go."))
        XCTAssertTrue(stripped.contains("Done."))
    }

    func testFencesSplitIntoPieces() {
        let text = "Before\n```soven-feed\n{\"title\":\"A\",\"body\":\"B\"}\n```\nAfter"
        let pieces = SovenFences.pieces(text)
        XCTAssertEqual(pieces.count, 3)
        XCTAssertEqual(pieces.first, .prose("Before"))
        if case .block(let kind, let json) = pieces[1] {
            XCTAssertEqual(kind, "feed")
            XCTAssertTrue(json.contains("\"title\""))
        } else {
            XCTFail("second piece should be the block")
        }
        XCTAssertEqual(pieces.last, .prose("After"))
    }

    func testFenceRoundTrip() {
        let fence = SovenFences.fence("goal-update", ["goal_id": "g1", "progress": 40])
        XCTAssertTrue(fence.hasPrefix("```soven-goal-update\n"))
        XCTAssertEqual(SovenFences.lastObject("goal-update", in: fence)?["goal_id"] as? String, "g1")
    }

    // MARK: - Day

    func testParseClock() {
        XCTAssertEqual(SovenDay.parseClock("09:30")?.hour, 9)
        XCTAssertEqual(SovenDay.parseClock("09:30")?.minute, 30)
        XCTAssertEqual(SovenDay.parseClock("7:05")?.hour, 7)
        XCTAssertNil(SovenDay.parseClock("25:00"))
        XCTAssertNil(SovenDay.parseClock("noon"))
        XCTAssertNil(SovenDay.parseClock(nil))
    }

    // MARK: - Avatar words

    func testAvatarRequestsEnglish() {
        XCTAssertEqual(SovenAvatarIntent.parseRequest("Change your avatar to a red panda"), "red panda")
        XCTAssertEqual(SovenAvatarIntent.parseRequest("please switch your look into a small robot."), "small robot")
        XCTAssertEqual(SovenAvatarIntent.parseRequest("new avatar: cyberpunk fox"), "cyberpunk fox")
        XCTAssertEqual(SovenAvatarIntent.parseRequest("become a dragon"), "dragon")
        // "become better" is not a face.
        XCTAssertNil(SovenAvatarIntent.parseRequest("become better at math"))
        XCTAssertNil(SovenAvatarIntent.parseRequest("be quiet"))
        XCTAssertNil(SovenAvatarIntent.parseRequest("What is the weather like?"))
    }

    func testAvatarRequestsChinese() {
        XCTAssertEqual(SovenAvatarIntent.parseRequest("把你的形象换成一只橘猫"), "一只橘猫")
        XCTAssertEqual(SovenAvatarIntent.parseRequest("换个头像：赛博朋克狐狸"), "赛博朋克狐狸")
        XCTAssertEqual(SovenAvatarIntent.parseRequest("变成一条小龙吧"), "一条小龙")
        XCTAssertNil(SovenAvatarIntent.parseRequest("今天天气怎么样"))
    }

    func testAvatarChoices() {
        XCTAssertEqual(SovenAvatarIntent.parseChoice("2"), .index(1))
        XCTAssertEqual(SovenAvatarIntent.parseChoice("the third one"), .index(2))
        XCTAssertEqual(SovenAvatarIntent.parseChoice("I'll take the first"), .index(0))
        XCTAssertEqual(SovenAvatarIntent.parseChoice("第二个"), .index(1))
        XCTAssertEqual(SovenAvatarIntent.parseChoice("就第四个吧"), .index(3))
        XCTAssertEqual(SovenAvatarIntent.parseChoice("右下"), .index(3))
        XCTAssertEqual(SovenAvatarIntent.parseChoice("regenerate"), .regenerate)
        XCTAssertEqual(SovenAvatarIntent.parseChoice("都不喜欢"), .regenerate)
        XCTAssertNil(SovenAvatarIntent.parseChoice("tell me more about option two"))
    }

    // MARK: - Goals

    func testGoalFromBlock() throws {
        let block: [String: Any] = [
            "title": " Learn 20 Spanish words a week ",
            "why": "trip in June",
            "category": "interests",
            "check_every_hours": 48,
            "check_time": "at 18:30",
            "steps": ["Pick a list", "", "Review on Sunday"],
            "first_check": "How did the first list go?",
        ]
        let parsed = try XCTUnwrap(SovenGoal.from(block: block))
        XCTAssertEqual(parsed.goal.title, "Learn 20 Spanish words a week")
        XCTAssertEqual(parsed.goal.category, .interests)
        XCTAssertEqual(parsed.goal.checkEveryHours, 48)
        XCTAssertEqual(parsed.goal.checkHour, 18)
        XCTAssertEqual(parsed.goal.checkMinute, 30)
        XCTAssertEqual(parsed.goal.steps.map(\.text), ["Pick a list", "Review on Sunday"])
        XCTAssertEqual(parsed.firstCheck, "How did the first list go?")
        XCTAssertNil(SovenGoal.from(block: ["title": "  "]))
    }

    func testGoalUpdateBlock() {
        let update = SovenGoal.Update(block: ["goal_id": "g1", "progress": 140, "status": "attention", "note": "slipping"])
        XCTAssertEqual(update?.goalId, "g1")
        XCTAssertEqual(update?.progress, 100)
        XCTAssertEqual(update?.status, .active)
        XCTAssertEqual(update?.note, "slipping")
        XCTAssertEqual(SovenGoal.Update(block: ["status": "done"])?.status, .done)
        XCTAssertNil(SovenGoal.Update(block: ["note": "   "]))
    }

    func testGoalCategoryFallsBackToOther() {
        XCTAssertEqual(SovenGoalCategory.from("HEALTH"), .health)
        XCTAssertEqual(SovenGoalCategory.from("whatever"), .other)
        XCTAssertEqual(SovenGoalCategory.from(nil), .other)
    }

    // MARK: - Feed

    func testFeedDraftFromBlock() {
        let draft = SovenPost.Draft(block: ["title": "Rain later", "body": "Take the umbrella.", "type": "REMINDER", "emoji": "☔️", "source": "weather; calendar"])
        XCTAssertEqual(draft?.type, "reminder")
        XCTAssertEqual(draft?.source, ["weather", "calendar"])
        XCTAssertEqual(SovenPost.Draft(block: ["title": "x", "body": "y", "type": "nonsense"])?.type, "note")
        XCTAssertNil(SovenPost.Draft(block: ["title": "x"]))
    }

    func testFrontMatterSplit() {
        let (meta, body) = SovenPost.splitFrontMatter("---\ntitle: Hello\ntype: brief\n---\nThe body\nmore")
        XCTAssertEqual(meta["title"], "Hello")
        XCTAssertEqual(meta["type"], "brief")
        XCTAssertEqual(body, "The body\nmore")
        let (none, plain) = SovenPost.splitFrontMatter("just text")
        XCTAssertTrue(none.isEmpty)
        XCTAssertEqual(plain, "just text")
    }

    // MARK: - Scheduler arithmetic

    private func date(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int, _ cal: Calendar) -> Date {
        cal.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
    }

    func testDailyRoutineNextDue() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        var routine = SovenRoutine(label: "Brief", prompt: "x", hour: 8, minute: 0)
        routine.createdAt = date(2026, 10, 1, 7, 0, cal)
        // created before 08:00 → due the same day
        XCTAssertEqual(routine.nextDue(after: date(2026, 10, 1, 7, 30, cal), calendar: cal), date(2026, 10, 1, 8, 0, cal))
        // already fired this slot → tomorrow
        routine.lastFiredAt = date(2026, 10, 1, 8, 1, cal)
        XCTAssertEqual(routine.nextDue(after: date(2026, 10, 1, 9, 0, cal), calendar: cal), date(2026, 10, 2, 8, 0, cal))
    }

    func testRoutineCreatedAfterSlotWaitsForTomorrow() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        var routine = SovenRoutine(label: "Brief", prompt: "x", hour: 8, minute: 0)
        routine.createdAt = date(2026, 10, 1, 9, 0, cal)
        XCTAssertEqual(routine.nextDue(after: date(2026, 10, 1, 9, 5, cal), calendar: cal), date(2026, 10, 2, 8, 0, cal))
    }

    func testWeekdaysRoutineSkipsTheWeekend() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        var routine = SovenRoutine(label: "Standup", prompt: "x", hour: 9, minute: 0, repeatMode: .weekdays)
        routine.createdAt = date(2026, 10, 1, 0, 0, cal)
        // 2026-10-03 is a Saturday
        XCTAssertEqual(routine.nextDue(after: date(2026, 10, 3, 10, 0, cal), calendar: cal), date(2026, 10, 5, 9, 0, cal))
    }

    func testOnceRoutineCreatedAfterItsTimeRunsTomorrow() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        var routine = SovenRoutine(label: "Call", prompt: "x", hour: 18, minute: 0, repeatMode: .once)
        routine.createdAt = date(2026, 10, 1, 19, 0, cal)
        // made at 19:00 for 18:00 → tomorrow at 18:00, not never
        XCTAssertEqual(routine.nextDue(after: date(2026, 10, 1, 19, 5, cal), calendar: cal), date(2026, 10, 2, 18, 0, cal))
        // made before its time → today; once run → spent
        routine.createdAt = date(2026, 10, 1, 15, 0, cal)
        XCTAssertEqual(routine.nextDue(after: date(2026, 10, 1, 15, 5, cal), calendar: cal), date(2026, 10, 1, 18, 0, cal))
        routine.lastFiredAt = date(2026, 10, 1, 18, 0, cal)
        XCTAssertNil(routine.nextDue(after: date(2026, 10, 1, 18, 5, cal), calendar: cal))
    }

    func testIntervalRoutineCountsFromTheLastRun() {
        let cal = Calendar(identifier: .gregorian)
        var routine = SovenRoutine(label: "Check-in", prompt: "x", hour: 9, minute: 0)
        routine.intervalHours = 6
        let fired = Date(timeIntervalSince1970: 1_800_000_000)
        routine.lastFiredAt = fired
        XCTAssertEqual(routine.nextDue(after: fired.addingTimeInterval(60), calendar: cal), fired.addingTimeInterval(6 * 3600))
    }

    // MARK: - Region (contract C5)

    func testMainlandRule() {
        XCTAssertTrue(SovenRegion.isMainland(languageCode: "zh", scriptCode: "Hans", regionCode: nil, signedInWithPhone: false, relayRegion: nil))
        XCTAssertTrue(SovenRegion.isMainland(languageCode: "zh", scriptCode: nil, regionCode: "CN", signedInWithPhone: false, relayRegion: nil))
        XCTAssertTrue(SovenRegion.isMainland(languageCode: "zh", scriptCode: nil, regionCode: nil, signedInWithPhone: false, relayRegion: nil))
        XCTAssertFalse(SovenRegion.isMainland(languageCode: "zh", scriptCode: "Hant", regionCode: "TW", signedInWithPhone: false, relayRegion: nil))
        XCTAssertFalse(SovenRegion.isMainland(languageCode: "en", scriptCode: nil, regionCode: "US", signedInWithPhone: false, relayRegion: nil))
        XCTAssertTrue(SovenRegion.isMainland(languageCode: "en", scriptCode: nil, regionCode: "US", signedInWithPhone: true, relayRegion: nil))
        XCTAssertTrue(SovenRegion.isMainland(languageCode: "en", scriptCode: nil, regionCode: "US", signedInWithPhone: false, relayRegion: "CN"))
    }

    // MARK: - Models (contract C4)

    func testRecommendedChatPrefersTheRelaysLaneThenFallsBackForOldMenus() {
        let current: [[String: Any]] = [
            [
                "id": "Qwen/Qwen3.6-27B-FP8",
                "soven": [
                    "for": ["chat", "gui"],
                    "recommended": true,
                    "recommended_for": ["chat", "gui"],
                ],
            ],
        ]
        XCTAssertEqual(SovenModelMenu.recommendedChat(current)?["id"] as? String, SovenModelMenu.defaultChatModel)
        XCTAssertEqual(SovenModelMenu.guiModel(current), SovenModelMenu.defaultGuiModel)
        let marked: [[String: Any]] = [
            ["id": "qwen3.8-flash", "for": ["chat"]],
            ["id": "qwen3.8-27b", "for": ["chat", "gui"], "soven": ["recommended": true]],
        ]
        XCTAssertEqual(SovenModelMenu.recommendedChat(marked)?["id"] as? String, "qwen3.8-27b")
        let plain: [[String: Any]] = [
            ["id": "qwen3.8-27b", "for": ["gui"]],
            ["id": "deepseek-v4.1-flash", "for": ["chat"]],
        ]
        XCTAssertEqual(SovenModelMenu.recommendedChat(plain)?["id"] as? String, "deepseek-v4.1-flash")
        let drawsOnly: [[String: Any]] = [["id": "qwen3.8-27b", "for": ["gui"]]]
        XCTAssertNil(SovenModelMenu.recommendedChat(drawsOnly))
        XCTAssertEqual(SovenModelMenu.guiModel(plain), "qwen3.8-27b")
        // the relay 0.17 shape: the lanes live under `soven`, next to its other flags
        let relay: [[String: Any]] = [
            ["id": "qwen3.8-27b", "soven": ["for": ["gui", "chat"], "recommended": true, "recommended_for": ["gui"]]],
            ["id": "deepseek-v4.1-flash", "soven": ["for": ["chat"], "recommended": true, "recommended_for": ["chat"]]],
            ["id": "qwen3.8-flash", "soven": ["for": ["chat"], "recommended": false]],
        ]
        XCTAssertEqual(SovenModelMenu.recommendedChat(relay)?["id"] as? String, "deepseek-v4.1-flash")
        XCTAssertEqual(SovenModelMenu.guiModel(relay), "qwen3.8-27b")
        XCTAssertEqual(SovenModelMenu.lanes(relay[0]), ["gui", "chat"])
    }

    func testHostedMediaRequiresTheCurrentModelAndSelfHostedRelaysMayAdvertiseOtherModels() {
        XCTAssertEqual(SovenModelMenu.defaultChatModel, "deepseek-v4.1-flash-1017")
        XCTAssertEqual(SovenModelMenu.defaultGuiModel, "qwen3.5-397b-a17b")
        XCTAssertTrue(SovenRelayMenu.allows(.image, at: SovenCloud.defaultBase, model: "musesteamer-air-image"))
        XCTAssertTrue(SovenRelayMenu.allows(.video, at: SovenCloud.defaultBase, model: "ernie-wizshot-me"))
        XCTAssertFalse(SovenRelayMenu.allows(.video, at: SovenCloud.defaultBase, model: "wan2.2-i2v-flash"))
        XCTAssertFalse(SovenRelayMenu.allows(.image, at: SovenCloud.defaultBase, model: "ernie-wizshot-me"))
        XCTAssertFalse(SovenRelayMenu.allows(.image, at: "https://cloud.soven.cn/"))
        XCTAssertFalse(SovenRelayMenu.allows(.video, at: SovenCloud.defaultBase))
        XCTAssertTrue(SovenRelayMenu.allows(.image, at: "https://relay.example/v1"))
        XCTAssertTrue(SovenRelayMenu.allows(.video, at: "https://relay.example"))
        XCTAssertTrue(SovenRelayMenu.allows(.chat, at: SovenCloud.defaultBase))
        XCTAssertTrue(SovenRelayMenu.allows(.hands, at: SovenCloud.defaultBase))
    }

    func testDeepSeekVisionRule() {
        XCTAssertEqual(SovenVision.deepSeekSees("deepseek-v4.1-flash"), true)
        XCTAssertEqual(SovenVision.deepSeekSees("deepseek/deepseek-v4.1-flash"), true)
        XCTAssertEqual(SovenVision.deepSeekSees("deepseek-v4-pro"), false)
        XCTAssertEqual(SovenVision.deepSeekSees("deepseek-chat"), false)
        XCTAssertEqual(SovenVision.deepSeekSees("deepseek-r1"), false)
        XCTAssertEqual(SovenVision.deepSeekSees("deepseek-ocr"), true)
        XCTAssertEqual(SovenVision.deepSeekSees("deepseek-vl2"), false)
        XCTAssertNil(SovenVision.deepSeekSees("qwen3.8-27b"))
        XCTAssertEqual(SovenVision.guess(id: "deepseek-chat"), .textOnly)
        XCTAssertEqual(SovenVision.guess(id: "deepseek-v4.1-flash"), .vision)
        XCTAssertEqual(SovenVision.guess(id: "qwen3.8-27b"), .vision)
        XCTAssertNil(SovenVision.guess(id: "some-unknown-model"))
    }

    func testOwnKeyPresets() {
        XCTAssertEqual(SovenOwnKeyPreset.bailian.chatModel, "deepseek-v4.1-flash")
        XCTAssertEqual(SovenOwnKeyPreset.bailian.guiModel, "qwen3.8-27b")
        XCTAssertEqual(SovenOwnKeyPreset.openrouter.chatModel, "deepseek/deepseek-v4.1-flash")
        XCTAssertEqual(SovenOwnKeyPreset.openrouter.guiModel, "qwen/qwen3.8-27b")
    }

    // MARK: - First run

    func testFirstRunNeeded() {
        // Neither a sign-in nor a key of one's own: nothing could answer, the setup comes back.
        XCTAssertTrue(SovenFirstRun.needed(signedIn: false, hasProviders: false, hasSessions: true, done: true))
        // Signed out with a key of one's own, the chat stays; so does a signed-in phone whose Cloud models are off.
        XCTAssertFalse(SovenFirstRun.needed(signedIn: false, hasProviders: true, hasSessions: true, done: true))
        XCTAssertFalse(SovenFirstRun.needed(signedIn: true, hasProviders: false, hasSessions: true, done: true))
        XCTAssertTrue(SovenFirstRun.needed(signedIn: true, hasProviders: true, hasSessions: false, done: false))
        XCTAssertFalse(SovenFirstRun.needed(signedIn: true, hasProviders: true, hasSessions: false, done: true))
        XCTAssertFalse(SovenFirstRun.needed(signedIn: true, hasProviders: true, hasSessions: true, done: false))
    }

    func testFirstRunStages() {
        XCTAssertEqual(SovenFirstRun.stage(signedIn: false, hasGroups: false, sourceChosen: false, modelsSkipped: false, fresh: false, passwordAnswered: false), .welcome)
        // Signed out with a key of one's own: past the welcome, and the account's pages (password, source) are skipped.
        XCTAssertEqual(SovenFirstRun.stage(signedIn: false, hasProviders: true, hasGroups: false, sourceChosen: false, modelsSkipped: false, fresh: false, passwordAnswered: false), .models)
        XCTAssertEqual(SovenFirstRun.stage(signedIn: false, hasProviders: true, hasGroups: true, sourceChosen: false, modelsSkipped: false, fresh: false, passwordAnswered: false), .meet)
        XCTAssertEqual(SovenFirstRun.stage(signedIn: true, hasGroups: false, sourceChosen: false, modelsSkipped: false, fresh: true, passwordAnswered: false), .password)
        XCTAssertEqual(SovenFirstRun.stage(signedIn: true, hasGroups: false, sourceChosen: false, modelsSkipped: false, fresh: true, passwordAnswered: true), .source)
        XCTAssertEqual(SovenFirstRun.stage(signedIn: true, hasGroups: false, sourceChosen: true, modelsSkipped: false, fresh: false, passwordAnswered: false), .models)
        XCTAssertEqual(SovenFirstRun.stage(signedIn: true, hasGroups: true, sourceChosen: true, modelsSkipped: false, fresh: false, passwordAnswered: false), .meet)
        XCTAssertEqual(SovenFirstRun.stage(signedIn: true, hasGroups: false, sourceChosen: true, modelsSkipped: true, fresh: false, passwordAnswered: false), .meet)
        // The phone page (notifications) sits between the model pages and Meet, as Android's Hands page does.
        XCTAssertEqual(SovenFirstRun.stage(signedIn: true, hasGroups: true, sourceChosen: true, modelsSkipped: false, fresh: false, passwordAnswered: false, notificationsSeen: false), .notifications)
        XCTAssertEqual(SovenFirstRun.stage(signedIn: true, hasGroups: false, sourceChosen: true, modelsSkipped: false, fresh: false, passwordAnswered: false, notificationsSeen: false), .models)
        // Three dots: account · phone · meet.
        XCTAssertEqual(SovenFirstRun.dot(.welcome), 0)
        XCTAssertEqual(SovenFirstRun.dot(.password), 0)
        XCTAssertEqual(SovenFirstRun.dot(.source), 0)
        XCTAssertEqual(SovenFirstRun.dot(.models), 0)
        XCTAssertEqual(SovenFirstRun.dot(.notifications), 1)
        XCTAssertEqual(SovenFirstRun.dot(.meet), 2)
    }

    // MARK: - Header status line (Android §2.2 order)

    func testStatusLinePriority() {
        XCTAssertEqual(SovenStatus.line(waiting: true, needsApproval: true, processing: true, toolName: "shell", toolTitle: "Running ls", request: "hi", studio: "Drawing", motion: "Animating 1/4…"), AppLocalized("Needs approval"))
        XCTAssertEqual(SovenStatus.line(waiting: true, processing: true, toolName: "shell", toolTitle: "Running ls", request: "hi", studio: "Drawing"), AppLocalized("Waiting for you"))
        XCTAssertEqual(SovenStatus.line(waiting: false, processing: true, toolName: "shell", toolTitle: "Running ls", request: "hi", studio: "Drawing"), "Drawing")
        XCTAssertEqual(SovenStatus.line(waiting: false, processing: true, toolName: "shell", toolTitle: "Running ls", request: "hi", studio: nil), "Running ls")
        XCTAssertEqual(SovenStatus.line(waiting: false, processing: true, toolName: "text", toolTitle: "", request: "hi", studio: nil), AppLocalized("Writing the reply"))
        XCTAssertEqual(SovenStatus.line(waiting: false, processing: true, toolName: "", toolTitle: "", request: "Plan my week", studio: nil), String(format: AppLocalized("On it: %@"), "Plan my week"))
        XCTAssertEqual(SovenStatus.line(waiting: false, processing: true, toolName: "", toolTitle: "", request: nil, studio: nil), AppLocalized("On it"))
        XCTAssertEqual(SovenStatus.line(waiting: false, processing: false, toolName: "", toolTitle: "", request: "hi", studio: nil, motion: "Animating 2/4…"), "Animating 2/4…")
        XCTAssertNil(SovenStatus.line(waiting: false, processing: false, toolName: "", toolTitle: "", request: "hi", studio: nil))
    }

    // MARK: - Appearance

    func testAvatarSizes() {
        XCTAssertEqual(SovenAvatarSize.small.points, 44)
        XCTAssertEqual(SovenAvatarSize.medium.points, 56)
        XCTAssertEqual(SovenAvatarSize.large.points, 66)
        XCTAssertEqual(SovenAvatarSize.extraLarge.points, 76)
        XCTAssertNil(SovenAvatarSize.hidden.points)
        XCTAssertEqual(SovenAvatarSize.stored(nil), .extraLarge)
        XCTAssertEqual(SovenAvatarSize.stored("junk"), .extraLarge)
        XCTAssertEqual(SovenAvatarSize.stored("small"), .small)
    }

    // MARK: - Transcript

    func testAssistantBubbleStaysBareForCodeAndTables() {
        XCTAssertFalse(SovenAssistantBubble.isBare("Here is the plan."))
        XCTAssertTrue(SovenAssistantBubble.isBare("```swift\nlet a = 1\n```"))
        XCTAssertTrue(SovenAssistantBubble.isBare("| a | b |\n|---|---|\n| 1 | 2 |"))
        XCTAssertTrue(SovenAssistantBubble.isBare("<table><tr><td>1</td></tr></table>"))
    }

    // MARK: - First conversation (naming)

    func testNamingBlockParsing() {
        let text = "What should I call you?\n```soven-naming\n{\"user_address\": \"“Li”\", \"suggest\": [\"Pip\", \"Pip\", \"'Wren'\", \"Sol\", \"Fig\"]}\n```"
        let block = SovenFirstConversation.parseBlock(text)
        XCTAssertEqual(block?.userAddress, "Li")
        XCTAssertTrue(block?.addressGiven ?? false)
        XCTAssertEqual(block?.suggestions, ["Pip", "Wren", "Sol"])
        XCTAssertNil(block?.agentName)
        XCTAssertNil(SovenFirstConversation.parseBlock("no block here"))
        XCTAssertNil(SovenFirstConversation.parseBlock(nil))
    }

    func testCleanName() {
        XCTAssertEqual(SovenFirstConversation.cleanName("「小满」。"), "小满")
        XCTAssertEqual(SovenFirstConversation.cleanName("  Juno!  "), "Juno")
        XCTAssertNil(SovenFirstConversation.cleanName("a name that is far too long to use"))
        XCTAssertNil(SovenFirstConversation.cleanName("two\nlines"))
        XCTAssertNil(SovenFirstConversation.cleanName(""))
        XCTAssertNil(SovenFirstConversation.cleanName(nil))
    }

    func testWithAddressWritesAndReplacesTheLine() {
        let fresh = SovenFirstConversation.withAddress("Li", in: "")
        XCTAssertEqual(fresh, "## About the user\n- Call them: Li\n")
        let appended = SovenFirstConversation.withAddress("Li", in: "# GLOBAL\nSome notes.\n\n")
        XCTAssertTrue(appended.hasSuffix("## About the user\n- Call them: Li\n"))
        XCTAssertTrue(appended.hasPrefix("# GLOBAL\nSome notes."))
        let replaced = SovenFirstConversation.withAddress("Wei", in: appended)
        XCTAssertTrue(replaced.contains("- Call them: Wei"))
        XCTAssertFalse(replaced.contains("- Call them: Li"))
        XCTAssertEqual(replaced.components(separatedBy: "- Call them:").count, 2)
    }

    func testPoolPickIsStableAndDistinct() {
        let a = SovenFirstConversation.poolPick(seed: "session-1", chinese: false)
        let b = SovenFirstConversation.poolPick(seed: "session-1", chinese: false)
        XCTAssertEqual(a, b)
        XCTAssertEqual(a.count, 2)
        XCTAssertNotEqual(a[0], a[1])
        let zh = SovenFirstConversation.poolPick(seed: "x", chinese: true)
        XCTAssertTrue(SovenFirstConversation.namePoolZH.contains(zh[0]))
    }

    func testRealSessionKeys() {
        XCTAssertTrue(SovenFirstConversation.isRealSession("3F2504E0-4F89-11D3-9A0C-0305E82C3301"))
        XCTAssertFalse(SovenFirstConversation.isRealSession("__new__3F2504E0-4F89-11D3-9A0C-0305E82C3301"))
        XCTAssertFalse(SovenFirstConversation.isRealSession("draft"))
    }

    // MARK: - Coding bridge

    func testCodingRunFoldsEvents() {
        var run = SovenCodingBridge.LiveRun(text: "fix the test")
        run = SovenCodingBridge.step(run, event: ["kind": "started", "run": "r1", "session_id": "s1"])
        XCTAssertEqual(run.id, "r1")
        XCTAssertEqual(run.sessionId, "s1")
        run = SovenCodingBridge.step(run, event: ["kind": "text", "text": "Looking", "partial": true])
        run = SovenCodingBridge.step(run, event: ["kind": "text", "text": " at it", "partial": true])
        XCTAssertEqual(run.current, "Looking at it")
        run = SovenCodingBridge.step(run, event: ["kind": "text", "text": "Looking at it."])
        XCTAssertEqual(run.output, "Looking at it.")
        XCTAssertEqual(run.current, "")
        run = SovenCodingBridge.step(run, event: ["kind": "tool", "text": "read_file"])
        XCTAssertEqual(run.tools, 1)
        XCTAssertEqual(run.lastTool, "read_file")
        let done = SovenCodingBridge.finish(run, reply: ["id": "r1", "status": "done", "output": "", "tools": 3])
        XCTAssertEqual(done.output, "Looking at it.")
        XCTAssertEqual(done.status, "done")
        XCTAssertEqual(done.tools, 3)
        let withOutput = SovenCodingBridge.finish(run, reply: ["output": "Final answer", "error": "boom"])
        XCTAssertEqual(withOutput.output, "Final answer")
        XCTAssertEqual(withOutput.error, "boom")
    }

    // MARK: - Shared connectors (contract C3)

    func testSharedConnectorEntriesCarryNoSecrets() {
        let now = Date().timeIntervalSince1970
        let servers = [
            MCPServerConfig(id: "github", note: nil, enabled: true, createdAt: now, updatedAt: now,
                            url: "https://api.githubcopilot.com/mcp/", headers: ["Authorization": "Bearer SECRET"], oauth: nil,
                            command: nil, args: nil, env: nil, startupTimeoutSeconds: nil),
            MCPServerConfig(id: "maps", note: "Maps", enabled: false, createdAt: now - 10, updatedAt: now,
                            url: "https://example.invalid/mcp?key=SECRET", headers: nil, oauth: nil,
                            command: nil, args: nil, env: nil, startupTimeoutSeconds: nil),
            MCPServerConfig(id: "local", note: nil, enabled: true, createdAt: now - 20, updatedAt: now,
                            url: nil, headers: nil, oauth: nil,
                            command: "npx", args: ["thing"], env: nil, startupTimeoutSeconds: nil),
        ]
        let mine = SovenSharedConnectors.mine(servers: servers, catalogue: [], device: "Li's iPhone", deviceId: "phone-abc")
        XCTAssertEqual(mine.count, 2, "a stdio command is not a service anyone else can sign in to")
        XCTAssertEqual(mine[0]["id"] as? String, "github")
        XCTAssertEqual(mine[0]["auth"] as? String, "key")
        XCTAssertEqual(mine[1]["url"] as? String, "https://example.invalid/mcp")
        XCTAssertEqual(mine[1]["auth"] as? String, "key")
        XCTAssertEqual(mine[1]["label"] as? String, "Maps")
        XCTAssertEqual(mine[1]["enabled"] as? Bool, false)
        for entry in mine {
            let keys = Set(entry.keys)
            XCTAssertEqual(keys, ["id", "label", "url", "auth", "device", "device_id", "enabled", "at"])
            for (_, value) in entry {
                XCTAssertFalse("\(value)".contains("SECRET"))
            }
        }
    }

    func testSharedConnectorParseAndStamp() {
        let raw: [[String: Any]] = [
            ["id": "slack", "label": "", "device": "Mac", "device_id": "mac-1", "enabled": true, "at": "2026-10-01T08:00:00Z"],
            ["id": "  ", "device_id": "mac-1"],
            ["id": "notion", "label": "Notion", "auth": "oauth", "device_id": "mac-2"],
        ]
        let parsed = SovenSharedConnectors.parse(raw)
        XCTAssertEqual(parsed.map(\.id), ["slack", "notion"])
        XCTAssertEqual(parsed[0].label, "slack")
        XCTAssertEqual(parsed[0].auth, "open")
        XCTAssertEqual(parsed[1].auth, "oauth")
        XCTAssertTrue(parsed[1].enabled)
        let again = SovenSharedConnectors.parse(SovenSharedConnectors.serialize(parsed))
        XCTAssertEqual(again, parsed)
        let a = SovenSharedConnectors.stamp([["id": "a", "enabled": true, "at": "1"], ["id": "b", "enabled": true, "at": "2"]])
        let b = SovenSharedConnectors.stamp([["id": "b", "enabled": true, "at": "9"], ["id": "a", "enabled": true, "at": "8"]])
        XCTAssertEqual(a, b, "order and timestamps do not count as a change")
        let c = SovenSharedConnectors.stamp([["id": "a", "enabled": false], ["id": "b", "enabled": true]])
        XCTAssertNotEqual(a, c)
    }

    // MARK: - Video generation (pure parts)

    func testVideoGenModelSiblingsAndParameters() {
        XCTAssertEqual(SovenVideoGen.model(for: "wan2.2-i2v-flash", fromImage: true), "wan2.2-i2v-flash")
        XCTAssertEqual(SovenVideoGen.model(for: "wan2.2-i2v-flash", fromImage: false), "wan2.2-t2v-plus", "Wan 2.2 has no text-to-video Flash")
        XCTAssertEqual(SovenVideoGen.model(for: "wan2.6-t2v", fromImage: true), "wan2.6-i2v")
        XCTAssertEqual(SovenVideoGen.model(for: "wan2.6-i2v", fromImage: false), "wan2.6-t2v")
        XCTAssertEqual(SovenVideoGen.model(for: "MiniMax/MiniMax-H3", fromImage: false), "MiniMax/MiniMax-H3")
        XCTAssertEqual(SovenVideoGen.model(for: "wan2.7-t2v-2026-06-12", fromImage: true), "wan2.7-i2v", "the dated snapshots differ between the two jobs")
        XCTAssertEqual(SovenVideoGen.model(for: "wan2.7-i2v-2026-04-25", fromImage: true), "wan2.7-i2v-2026-04-25")
        XCTAssertEqual(SovenVideoGen.model(for: "wan2.7-i2v", fromImage: false), "wan2.7-t2v")
        XCTAssertTrue(SovenVideoGen.knownDashScopeModels.contains("wan2.7-i2v") && SovenVideoGen.knownDashScopeModels.contains("wan2.7-t2v"))

        let wan27 = SovenVideoGen.imageToVideoBody(model: "wan2.7-i2v", ossURL: "oss://x/y.png", prompt: "p", seconds: 4)
        let media = ((wan27["input"] as? [String: Any])?["media"] as? [[String: Any]])?.first
        XCTAssertEqual(media?["type"] as? String, "first_frame")
        XCTAssertEqual(media?["url"] as? String, "oss://x/y.png")
        XCTAssertNil((wan27["input"] as? [String: Any])?["img_url"])
        XCTAssertEqual((wan27["parameters"] as? [String: Any])?["resolution"] as? String, "720P")
        XCTAssertEqual((wan27["parameters"] as? [String: Any])?["duration"] as? Int, 4)
        let wan22 = SovenVideoGen.imageToVideoBody(model: "wan2.2-i2v-flash", ossURL: "oss://x/y.png", prompt: "p", seconds: 4)
        XCTAssertEqual((wan22["input"] as? [String: Any])?["img_url"] as? String, "oss://x/y.png")
        XCTAssertEqual((wan22["parameters"] as? [String: Any])?["resolution"] as? String, "480P")
        XCTAssertNil((wan22["parameters"] as? [String: Any])?["duration"])
        let t2v27 = SovenVideoGen.textToVideoBody(model: "wan2.7-t2v", prompt: "p", seconds: 4, ratio: "21:9")
        XCTAssertEqual((t2v27["parameters"] as? [String: Any])?["ratio"] as? String, "16:9")
        XCTAssertEqual((t2v27["parameters"] as? [String: Any])?["resolution"] as? String, "720P")
        XCTAssertNil((t2v27["parameters"] as? [String: Any])?["size"])
        let t2v22 = SovenVideoGen.textToVideoBody(model: "wan2.2-t2v-plus", prompt: "p", seconds: 4, ratio: "16:9")
        XCTAssertEqual((t2v22["parameters"] as? [String: Any])?["size"] as? String, "1280*720")

        XCTAssertEqual(SovenVideoGen.wanResolution("wan2.2-i2v-flash"), "480P")
        XCTAssertEqual(SovenVideoGen.wanResolution("wan2.6-i2v"), "720P")

        XCTAssertNil(SovenVideoGen.duration(for: "wan2.2-i2v-flash", seconds: 4), "Wan 2.2 has a fixed length")
        XCTAssertEqual(SovenVideoGen.duration(for: "wan2.5-i2v-preview", seconds: 4), 5)
        XCTAssertEqual(SovenVideoGen.duration(for: "wan2.5-i2v-preview", seconds: 8), 10)
        XCTAssertEqual(SovenVideoGen.duration(for: "wan2.6-i2v", seconds: 1), 2)
        XCTAssertEqual(SovenVideoGen.duration(for: "wan2.6-i2v", seconds: 40), 15)
        XCTAssertEqual(SovenVideoGen.duration(for: "MiniMax/MiniMax-H3", seconds: 2), 4)

        XCTAssertEqual(SovenVideoGen.wanSize("16:9"), "1280*720")
        XCTAssertEqual(SovenVideoGen.wanSize("9:16"), "720*1280")
        XCTAssertEqual(SovenVideoGen.wanSize("1:1"), "960*960")
    }

    func testVideoGenHostsAndMessages() {
        XCTAssertEqual(SovenVideoGen.host(of: "https://dashscope.aliyuncs.com/compatible-mode/v1"), "https://dashscope.aliyuncs.com")
        XCTAssertEqual(SovenVideoGen.host(of: "https://dashscope.aliyuncs.com/api/v1/"), "https://dashscope.aliyuncs.com")
        XCTAssertEqual(SovenVideoGen.host(of: "https://relay.example/v1"), "https://relay.example")
        XCTAssertEqual(SovenVideoGen.host(of: "https://relay.example/"), "https://relay.example")
        XCTAssertTrue(SovenVideoGen.speaksDashScope("https://dashscope-intl.aliyuncs.com/compatible-mode/v1"))
        XCTAssertFalse(SovenVideoGen.speaksDashScope("https://api.openai.com/v1"))
        XCTAssertTrue(SovenVideoGen.looksLikeVideoModel("wan2.6-t2v"))
        XCTAssertTrue(SovenVideoGen.looksLikeVideoModel("MiniMax/MiniMax-H3"))
        XCTAssertFalse(SovenVideoGen.looksLikeVideoModel("qwen-image-3.0"))
        XCTAssertEqual(SovenVideoGen.knownDashScopeModels.first, "wan2.2-i2v-flash")

        XCTAssertTrue(SovenVideoGen.failureMessage(["code": "Arrearage", "message": "Model not activated for this account"]).contains("activate"))
        XCTAssertEqual(SovenVideoGen.failureMessage(["code": "InvalidParameter", "message": "bad size"]), "InvalidParameter: bad size")
        XCTAssertTrue(SovenVideoGen.failureMessage(["task_status": "CANCELED"]).contains("CANCELED"))
        XCTAssertTrue(SovenVideoGen.failureMessage([:]).contains("FAILED"))
        XCTAssertEqual(SovenVideoGen.apiMessage(Data("{\"message\":\"nope\"}".utf8)), "nope")
        XCTAssertEqual(SovenVideoGen.apiMessage(Data("{\"error\":{\"message\":\"clips used up\"}}".utf8)), "clips used up")
        XCTAssertEqual(SovenVideoGen.apiMessage(Data("not json".utf8)), "")
        let refused = SovenMediaWords.refused(status: 401, vendorMessage: "Invalid API-key provided.")
        XCTAssertTrue(refused.contains("401") && refused.contains("Invalid API-key provided."))
        XCTAssertFalse(SovenMediaWords.refused(status: 503, vendorMessage: "").contains(":"))

        XCTAssertNil(SovenVideoGen.frameScale(width: 768, height: 768))
        XCTAssertEqual(SovenVideoGen.frameScale(width: 2048, height: 2048), 0.5)
        XCTAssertEqual(SovenVideoGen.frameScale(width: 128, height: 128), 2)
    }

    // MARK: - Nudges policy and the star gate (contract C1)

    func testNudgePolicyParsesAndKeepsDefaults() {
        let d = SovenNudgePolicy.defaults
        XCTAssertTrue(d.enabled)
        XCTAssertEqual(d.tasks, [3, 10, 30])
        XCTAssertEqual(d.daysUsed, [7, 30])
        XCTAssertEqual(d.cooldownDays, 7)
        XCTAssertEqual(d.maxAsks, 4)
        XCTAssertEqual(SovenNudgePolicy.parse([:]), d, "an empty reply is the defaults")
        XCTAssertEqual(SovenNudgePolicy.parse(d.json), d, "round trip")

        let p = SovenNudgePolicy.parse([
            "version": 1,
            "star": [
                "enabled": false,
                "url": "javascript:alert(1)",
                "moments": ["tasks": [10, 3, 3, "x"], "days_used": [], "goal_done": false],
                "cooldown_days": -2,
                "max_asks": "2",
            ] as [String: Any],
        ])
        XCTAssertFalse(p.enabled)
        XCTAssertEqual(p.url, d.url, "only https links are taken")
        XCTAssertEqual(p.tasks, [3, 10])
        XCTAssertEqual(p.daysUsed, [])
        XCTAssertFalse(p.goalDone)
        XCTAssertTrue(p.signedIn, "a missing moment keeps its default")
        XCTAssertEqual(p.cooldownDays, 0)
        XCTAssertEqual(p.maxAsks, 2)
    }

    func testNudgePolicyReadsTheOperatorsSentence() {
        let d = SovenNudgePolicy.defaults
        XCTAssertEqual(d.text, "")
        XCTAssertEqual(d.textZh, "")
        XCTAssertNil(d.sentence(chinese: false), "without a sentence the app's own line stays")
        XCTAssertNil(d.sentence(chinese: true))

        // A cached copy from before the fields: neither key, both empty, the same policy.
        var old: [String: Any] = d.json
        var star: [String: Any] = old["star"] as? [String: Any] ?? [:]
        star.removeValue(forKey: "text")
        star.removeValue(forKey: "text_zh")
        old["star"] = star
        XCTAssertEqual(SovenNudgePolicy.parse(old), d)

        let p = SovenNudgePolicy.parse([
            "star": ["text": "  Stars help.  ", "text_zh": "\n点个 star。\t"] as [String: Any],
        ])
        XCTAssertEqual(p.text, "Stars help.", "trimmed")
        XCTAssertEqual(p.textZh, "点个 star。")
        XCTAssertEqual(SovenNudgePolicy.parse(p.json), p, "round trip through the cache")

        let odd = SovenNudgePolicy.parse(["star": ["text": 42, "text_zh": ["x"]] as [String: Any]])
        XCTAssertEqual(odd.text, "", "not a string: empty, never a crash")
        XCTAssertEqual(odd.textZh, "")
    }

    func testNudgePolicyDropsASentenceOver200Characters() {
        let ok = String(repeating: "a", count: 200)
        let tooLong = String(repeating: "a", count: 201)
        let p = SovenNudgePolicy.parse(["star": ["text": ok, "text_zh": tooLong] as [String: Any]])
        XCTAssertEqual(p.text, ok)
        XCTAssertEqual(p.textZh, "")
        let padded = String(repeating: " ", count: 10) + ok + String(repeating: " ", count: 10)
        XCTAssertEqual(SovenNudgePolicy.parse(["star": ["text": padded] as [String: Any]]).text, ok, "the limit applies after trimming")
    }

    func testNudgePolicySentenceFallsBackInOrder() {
        var both = SovenNudgePolicy.defaults
        both.text = "English line"
        both.textZh = "中文句子"
        XCTAssertEqual(both.sentence(chinese: true), "中文句子")
        XCTAssertEqual(both.sentence(chinese: false), "English line")

        var englishOnly = SovenNudgePolicy.defaults
        englishOnly.text = "English line"
        XCTAssertEqual(englishOnly.sentence(chinese: true), "English line", "Chinese without text_zh takes text")
        XCTAssertEqual(englishOnly.sentence(chinese: false), "English line")

        var chineseOnly = SovenNudgePolicy.defaults
        chineseOnly.textZh = "中文句子"
        XCTAssertEqual(chineseOnly.sentence(chinese: true), "中文句子")
        XCTAssertNil(chineseOnly.sentence(chinese: false), "another language never takes text_zh")
    }

    func testStarGate() {
        let policy = SovenNudgePolicy.defaults
        var ledger = SovenStarLedger()
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        XCTAssertTrue(SovenStarGate.due(.signedIn, ledger: ledger, policy: policy, now: now))
        XCTAssertFalse(SovenStarGate.due(.tasks(2), ledger: ledger, policy: policy, now: now), "2 is not a threshold")
        XCTAssertTrue(SovenStarGate.due(.tasks(3), ledger: ledger, policy: policy, now: now))

        ledger = SovenStarGate.marked(.tasks(3), in: ledger, now: now)
        XCTAssertEqual(ledger.asks, 1)
        XCTAssertFalse(SovenStarGate.due(.tasks(3), ledger: ledger, policy: policy, now: now), "once per threshold")
        XCTAssertFalse(SovenStarGate.due(.newLook, ledger: ledger, policy: policy, now: now.addingTimeInterval(86_400)), "cooldown")
        XCTAssertTrue(SovenStarGate.due(.newLook, ledger: ledger, policy: policy, now: now.addingTimeInterval(8 * 86_400)))
        XCTAssertTrue(SovenStarGate.due(.tasks(10), ledger: ledger, policy: policy, now: now.addingTimeInterval(8 * 86_400)), "the next threshold is its own moment")

        var capped = ledger
        capped.asks = policy.maxAsks
        XCTAssertFalse(SovenStarGate.due(.goalDone, ledger: capped, policy: policy, now: now.addingTimeInterval(30 * 86_400)), "lifetime cap")

        var starred = ledger
        starred.starred = true
        XCTAssertFalse(SovenStarGate.due(.exhausted, ledger: starred, policy: policy, now: now.addingTimeInterval(30 * 86_400)))

        // "I already starred" on the first card: nothing shown, no cooldown, every ask left, still nothing
        var done = SovenStarLedger()
        done.starred = true
        var generous = policy
        generous.cooldownDays = 0
        generous.maxAsks = 99
        let later = now.addingTimeInterval(365 * 86_400)
        for moment: SovenStarMoment in [.signedIn, .tasks(3), .newLook, .exhausted, .daysUsed(7), .goalDone] {
            XCTAssertFalse(SovenStarGate.due(moment, ledger: done, policy: generous, now: later), "\(moment.key) after I already starred")
        }

        var off = policy
        off.enabled = false
        XCTAssertFalse(SovenStarGate.due(.signedIn, ledger: SovenStarLedger(), policy: off, now: now))

        let day1 = SovenStarGate.dayOpened(SovenStarLedger(), dayKey: "2026-10-05")
        XCTAssertEqual(day1.days, 1)
        XCTAssertEqual(SovenStarGate.dayOpened(day1, dayKey: "2026-10-05").days, 1, "the same day counts once")
        XCTAssertEqual(SovenStarGate.dayOpened(day1, dayKey: "2026-10-06").days, 2)
        XCTAssertEqual(SovenStarMoment.daysUsed(7).key, "days_used.7")
        XCTAssertEqual(SovenStarMoment.tasks(30).key, "tasks.30")
    }

    // MARK: - Update check (contract C2)

    func testVersionCompare() {
        XCTAssertEqual(SovenUpdateCheck.compareVersions("1.4.0", "1.4.0"), 0)
        XCTAssertEqual(SovenUpdateCheck.compareVersions("v1.4.0", "1.4"), 0, "a missing part is 0; a leading v is ignored")
        XCTAssertEqual(SovenUpdateCheck.compareVersions("1.10.0", "1.9.9"), 1, "numbers, not strings")
        XCTAssertEqual(SovenUpdateCheck.compareVersions("1.4.0", "1.4.1"), -1)
        XCTAssertEqual(SovenUpdateCheck.compareVersions("1.4.0", "1.4.0-beta.1"), 1, "a release beats its pre-release")
        XCTAssertEqual(SovenUpdateCheck.compareVersions("1.4.0-beta.1", "1.4.0-beta.2"), -1)
        XCTAssertEqual(SovenUpdateCheck.compareVersions("1.4.0+7", "1.4.0+9"), 0, "build metadata does not count")
        XCTAssertEqual(SovenUpdateCheck.normalize(" v2.0.1\n"), "2.0.1")
    }

    func testUpdateIndexReadsTheReleasesList() {
        // The index as soven.cn/dl/index.json is written: releases newest first, each with a tag.
        let index: [String: Any] = [
            "repo": "liwei8883/soven",
            "releases": [["tag": "v1.0.0", "name": "Soven 1.0.0", "assets": [String]()], ["tag": "v0.1.41"]],
        ]
        let found = SovenUpdateCheck.parseIndex(index)
        XCTAssertEqual(found?.version, "v1.0.0", "the newest release's tag, as Android reads it")
        XCTAssertEqual(found?.page, SovenUpdateCheck.downloadPage, "a tap leads to the download page")
        XCTAssertEqual(SovenUpdateCheck.parseIndex(["releases": [["tag": ""], ["tag": "v0.9.0"]]])?.version, "v0.9.0", "an empty tag is skipped")
        XCTAssertNil(SovenUpdateCheck.parseIndex(["repo": "liwei8883/soven"]), "no releases, no answer")
        XCTAssertNil(SovenUpdateCheck.parseIndex(["releases": [[String: Any]]()]))
        // The older shapes still read.
        XCTAssertEqual(SovenUpdateCheck.parseIndex(["ios": ["version": "1.2.0", "page": "https://example.invalid/r"]]), SovenUpdateCheck.Found(version: "1.2.0", page: "https://example.invalid/r"))
        XCTAssertEqual(SovenUpdateCheck.parseIndex(["latest": "1.1.0"])?.page, SovenUpdateCheck.downloadPage)
        // GitHub's release object.
        XCTAssertEqual(SovenUpdateCheck.parseGitHubLatest(["tag_name": "v1.0.0", "html_url": "https://example.invalid/tag"]), SovenUpdateCheck.Found(version: "v1.0.0", page: "https://example.invalid/tag"))
        XCTAssertNil(SovenUpdateCheck.parseGitHubLatest(["message": "Not Found"]))
    }

    // MARK: - Voice preferences

    func testVoiceInputButtonDefaultsOffAndStaysVisibleWhileActive() {
        let suite = "SovenLogicTests.voice.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertFalse(SovenVoicePrefs.defaultShowVoiceInput)
        XCTAssertFalse(SovenVoicePrefs.storedShowVoiceInput(in: defaults))
        XCTAssertFalse(SovenVoicePrefs.shouldShowComposerMic(showButton: false, isVoiceActive: false))
        XCTAssertTrue(SovenVoicePrefs.shouldShowComposerMic(showButton: false, isVoiceActive: true))
        XCTAssertTrue(SovenVoicePrefs.shouldShowComposerMic(showButton: true, isVoiceActive: false))

        defaults.set(true, forKey: SovenVoicePrefs.showVoiceInputKey)
        XCTAssertTrue(SovenVoicePrefs.storedShowVoiceInput(in: defaults))
    }

    // MARK: - Custom API provider sync

    func testProviderSyncLoopbackAndCanonicalIdsMatchAcrossPlatforms() {
        XCTAssertTrue(SovenProviderSync.isLoopbackURL("http://localhost:11434/v1"))
        XCTAssertTrue(SovenProviderSync.isLoopbackURL("http://127.0.0.1:8080/v1"))
        XCTAssertTrue(SovenProviderSync.isLoopbackURL("http://127.0.1.1:8000/v1"))
        XCTAssertTrue(SovenProviderSync.isLoopbackURL("http://[::1]:11434/v1"))
        XCTAssertTrue(SovenProviderSync.isLoopbackURL("http://0.0.0.0:11434/v1"))
        XCTAssertTrue(SovenProviderSync.isLoopbackURL("http://ollama.localhost:11434/v1"))
        XCTAssertTrue(SovenProviderSync.isLoopbackURL(""))
        XCTAssertFalse(SovenProviderSync.isLoopbackURL("https://api.openai.com/v1"))
        XCTAssertFalse(SovenProviderSync.isLoopbackURL("https://relay.example.com/v1"))
        XCTAssertFalse(SovenProviderSync.isLoopbackURL("http://192.168.1.20:11434/v1"))

        XCTAssertEqual(
            SovenProviderSync.canonicalSyncId(
                provider: "bailian",
                protocolName: "openai",
                baseURL: "https://dashscope.aliyuncs.com/compatible-mode/v1",
                officialURLs: ["https://dashscope.aliyuncs.com/compatible-mode/v1"]
            ),
            "bailian"
        )
        XCTAssertEqual(
            SovenProviderSync.canonicalSyncId(
                provider: "gemini",
                protocolName: "gemini",
                baseURL: "https://generativelanguage.googleapis.com/v1beta/openai",
                officialURLs: ["https://generativelanguage.googleapis.com/v1beta"]
            ),
            "gemini"
        )
        let a = SovenProviderSync.canonicalSyncId(provider: "custom", protocolName: "openai", baseURL: "https://relay.example.com/v1")
        let b = SovenProviderSync.canonicalSyncId(provider: "custom", protocolName: "openai", baseURL: "https://RELAY.EXAMPLE.COM")
        XCTAssertEqual(a, b)
        XCTAssertTrue(a.hasPrefix("custom-"))
        XCTAssertEqual(a.count, 19)

        let mapped = SovenProviderSync.resolveTargetMapping(
            providerSlug: "openrouter",
            protocolName: "openai",
            baseURL: "https://openrouter.ai/api/v1",
            appendV1: true
        )
        XCTAssertEqual(mapped.providerType, .openRouter)
        XCTAssertNil(mapped.customBaseURL)

        let responses = SovenProviderSync.resolveTargetMapping(
            providerSlug: "custom",
            protocolName: "openai-responses",
            baseURL: "https://relay.example.com/v1",
            appendV1: true
        )
        XCTAssertEqual(responses.providerType, .openAIResponses)
        XCTAssertEqual(responses.customBaseURL, "https://relay.example.com/v1")
    }
}
