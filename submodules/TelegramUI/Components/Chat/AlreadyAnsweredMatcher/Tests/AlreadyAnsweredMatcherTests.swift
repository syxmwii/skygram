import XCTest
@testable import AlreadyAnsweredMatcher

final class AlreadyAnsweredMatcherTests: XCTestCase {
    private let now: Int32 = 1_800_000_000

    private func candidate(_ id: Int, _ text: String, replyTo: Int? = nil, pinned: Bool = false, admin: Bool = false, service: Bool = false, blocked: Bool = false, reactions: Int = 0, age: Int32? = nil) -> AlreadyAnsweredCandidate<Int> {
        return AlreadyAnsweredCandidate(
            id: id,
            text: text,
            timestamp: self.now - (age ?? Int32(1000 - id)),
            replyToId: replyTo,
            isPinned: pinned,
            isFromAdmin: admin,
            isService: service,
            isFromBlockedPeer: blocked,
            reactionCount: reactions
        )
    }

    // The demo chat ("Christmas at Marta's"): Max (the owner) and patso are the admins, #38 is pinned.
    private var demoChat: [AlreadyAnsweredCandidate<Int>] {
        let max = true
        return [
            candidate(1, "Okay team, it's official — Christmas Eve is at my place this year! 🎄"),
            candidate(2, "YES. Finally a proper Christmas", admin: max),
            candidate(3, "Amazing!! Your flat is the coziest"),
            candidate(4, "I'm in 🙌 Need help with anything?", admin: true),
            candidate(5, "Loads 😅 I'll make a list"),
            candidate(6, "What should I bring?", admin: max),
            candidate(7, "Drinks! Wine, cider, maybe something non-alcoholic too", replyTo: 6),
            candidate(8, "On it 🍷", replyTo: 7, admin: max),
            candidate(9, "Are we doing gifts this year?"),
            candidate(10, "Of course! Same as last year", replyTo: 9),
            candidate(11, "What's the Secret Santa budget?", admin: true),
            candidate(12, "Let's keep it €30 max", replyTo: 11, admin: max),
            candidate(13, "Who's drawing names?"),
            candidate(14, "I'll use the app and send everyone their person tonight", replyTo: 13),
            candidate(15, "Got mine 👀 This is going to be fun", admin: true),
            candidate(16, "Same haha"),
            candidate(17, "Should we do a dress code? Ugly sweaters?", admin: max),
            candidate(18, "Ugly sweaters are mandatory 😂", replyTo: 17),
            candidate(19, "I literally own three"),
            candidate(20, "I'll have to buy one, any good shops in town?", admin: true),
            candidate(21, "Primark has a whole wall of them", replyTo: 20),
            candidate(22, "What time should we come on the 24th?"),
            candidate(23, "Come around 5pm, dinner is at 7", replyTo: 22),
            candidate(24, "Perfect 👌", replyTo: 23),
            candidate(25, "Is anyone staying over?", admin: max),
            candidate(26, "Sofa and air mattress are free, first come first served", replyTo: 25),
            candidate(27, "Dibs on the sofa 😄", admin: true),
            candidate(28, "Noooo", admin: max),
            candidate(29, "Menu idea: turkey, roast potatoes, gravy and my mum's red cabbage"),
            candidate(30, "Sounds incredible", admin: true),
            candidate(31, "Should I bring anything for dinner?"),
            candidate(32, "Dessert would be amazing! Maybe your gingerbread?", replyTo: 31),
            candidate(33, "Gingerbread it is 🍪", replyTo: 32),
            candidate(34, "Can we decorate the tree together?", admin: max),
            candidate(35, "That's the plan, I'm getting it on Saturday", replyTo: 34),
            candidate(36, "I can help carry it, I'll be free after 2", admin: true),
            candidate(37, "Lifesaver, thank you!", replyTo: 36),
            candidate(38, "Bring list: Max – drinks, Mark – dessert, patso – salad & bread, me – turkey and sides", pinned: true),
            candidate(39, "Salad and bread, noted 🥗", admin: true),
            candidate(40, "Making a Christmas playlist, send me songs", admin: max),
            candidate(41, "Add Mariah, it's the law", replyTo: 40),
            candidate(42, "Obviously", replyTo: 41, admin: max),
            candidate(43, "Board games after dinner?", admin: true),
            candidate(44, "I have Codenames and Dixit", replyTo: 43),
            candidate(45, "What was the Secret Santa budget again?"),
            candidate(46, "€30, and no socks this year 😂", replyTo: 45),
            candidate(47, "Socks are a great gift and I won't hear otherwise", admin: max),
            candidate(48, "Can't wait, it's going to be the best Christmas"),
            candidate(49, "Love you all ❤️ Only 3 weeks to go!"),
            candidate(50, "🎅🎄", admin: true),
        ]
    }

    private func answerIds(_ draft: String, _ candidates: [AlreadyAnsweredCandidate<Int>]) -> [Int] {
        return AlreadyAnsweredMatcher.findAnswers(draft: draft, candidates: candidates, now: self.now).map(\.id)
    }

    // MARK: - Question detection

    func testQuestionDetectionByQuestionMark() {
        XCTAssertTrue(AlreadyAnsweredMatcher.isQuestion("Meeting tomorrow?"))
        XCTAssertFalse(AlreadyAnsweredMatcher.isQuestion("Meeting tomorrow."))
    }

    func testQuestionDetectionByFirstWord() {
        XCTAssertTrue(AlreadyAnsweredMatcher.isQuestion("Коли збори"))
        XCTAssertFalse(AlreadyAnsweredMatcher.isQuestion("А коли збори"), "the first word is «а», not a question word")
    }

    func testQuestionWordsPerLanguage() {
        XCTAssertTrue(AlreadyAnsweredMatcher.isQuestion("коли збори"))
        XCTAssertTrue(AlreadyAnsweredMatcher.isQuestion("когда встреча"))
        XCTAssertTrue(AlreadyAnsweredMatcher.isQuestion("when is the meeting"))
        XCTAssertTrue(AlreadyAnsweredMatcher.isQuestion("kiedy jest spotkanie"))
        XCTAssertFalse(AlreadyAnsweredMatcher.isQuestion("the meeting is at five"))
    }

    func testAnswerThatAlsoAsks() {
        XCTAssertFalse(AlreadyAnsweredMatcher.isOnlyQuestions("Dessert would be amazing! Maybe your gingerbread?"))
        XCTAssertTrue(AlreadyAnsweredMatcher.isOnlyQuestions("Which entrance? The north one?"))
        XCTAssertFalse(AlreadyAnsweredMatcher.isOnlyQuestions("At the station"))
    }

    func testDraftQualification() {
        XCTAssertFalse(AlreadyAnsweredMatcher.draftQualifies("When?"), "shorter than 6 characters")
        XCTAssertFalse(AlreadyAnsweredMatcher.draftQualifies("/start what?"), "a bot command")
        XCTAssertFalse(AlreadyAnsweredMatcher.draftQualifies("See you at five"))
        XCTAssertTrue(AlreadyAnsweredMatcher.draftQualifies("Where do we meet"))
    }

    // MARK: - Demo questions

    func testDemoArrivalTimeHasOneAnswer() {
        XCTAssertEqual(answerIds("What time should we arrive on the 24th?", demoChat), [23])
    }

    func testDemoSecretSantaBudgetHasTwoAnswers() {
        // #12 is from an admin (Max), so it ranks first.
        XCTAssertEqual(answerIds("What's the budget for Secret Santa?", demoChat), [12, 46])
    }

    func testDemoWhatToBringHasThreeAnswers() {
        // The pinned list first; #7 and #32 each have one reply, so the more recent one comes next.
        XCTAssertEqual(answerIds("What should I bring?", demoChat), [38, 32, 7])
    }

    func testDemoReactionsLiftAnAnswer() {
        var chat = demoChat
        chat[6].reactionCount = 1
        XCTAssertEqual(answerIds("What should I bring?", chat), [38, 7, 32])
    }

    func testNoTriggerWithoutQuestion() {
        XCTAssertEqual(answerIds("I'll bring the wine", demoChat), [])
    }

    // MARK: - Similarity

    func testSimilarityThreshold() {
        let chat = [
            candidate(1, "When does the train to Lviv leave?"),
            candidate(2, "At 9:40 from platform 3", replyTo: 1),
            candidate(3, "When does the concert start?"),
            candidate(4, "At 8", replyTo: 3),
        ]
        XCTAssertEqual(answerIds("When does the Lviv train leave?", chat), [2])
        XCTAssertEqual(answerIds("When does the bus leave?", chat), [], "one shared stem out of four is below 0.5")
    }

    func testUkrainianQuestion() {
        let chat = [
            candidate(1, "Коли збори?"),
            candidate(2, "У п'ятницю о 18:00", replyTo: 1),
        ]
        XCTAssertEqual(answerIds("А коли збори?", chat), [2])
    }

    // MARK: - Exclusions

    func testExclusions() {
        let chat = [
            candidate(1, "Where do we meet?"),
            candidate(2, "At the station", replyTo: 1, blocked: true),
            candidate(3, "", replyTo: 1),
            candidate(4, "Pinned a message", replyTo: 1, service: true),
            candidate(5, "Which entrance?", replyTo: 1),
            candidate(6, "Main hall", replyTo: 1, age: 15 * 24 * 60 * 60),
            candidate(7, "Near the clock", replyTo: 1),
        ]
        XCTAssertEqual(answerIds("Where do we meet?", chat), [7])
    }

    func testAdminAndPinnedNeedContainment() {
        let chat = [
            candidate(1, "Meeting point: the station, main hall", pinned: true),
            candidate(2, "The station is closed on Sunday", admin: true),
            candidate(3, "Remember the tickets", admin: true),
        ]
        XCTAssertEqual(answerIds("Where is the meeting point?", chat), [1])
    }

    // MARK: - Ranking and cap

    func testRankingOrder() {
        let chat = [
            candidate(1, "Where do we meet?"),
            candidate(2, "At the station", replyTo: 1, age: 10),
            candidate(3, "Near the clock", replyTo: 1, reactions: 3, age: 500),
            candidate(4, "By the entrance", replyTo: 1, admin: true, age: 600),
            candidate(5, "We meet by the fountain", pinned: true, age: 700),
        ]
        XCTAssertEqual(answerIds("Where do we meet?", chat), [5, 4, 3, 2])
    }

    func testCapAtFiveAnswers() {
        var chat = [candidate(1, "Where do we meet?")]
        for i in 2 ... 9 {
            chat.append(candidate(i, "Answer \(i)", replyTo: 1))
        }
        let ids = answerIds("Where do we meet?", chat)
        XCTAssertEqual(ids.count, 5)
        XCTAssertEqual(ids, [9, 8, 7, 6, 5])
    }
}
