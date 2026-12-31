import XCTest
@testable import Tabbit

final class InferenceContinuationFilterTests: XCTestCase {
    /// Feeds pieces until the filter stops, then flushes. Returns the suggestion and whether it stopped by itself.
    private func run(_ pieces: [String], maxWords: Int = 6, suffix: String = "") -> (text: String, stoppedEarly: Bool) {
        var filter = ContinuationFilter(maxWords: maxWords, suffix: suffix)
        var text = ""
        for piece in pieces {
            let output = filter.feed(piece)
            text += output.text
            if output.isFinished { return (text, true) }
        }
        text += filter.finish().text
        return (text, false)
    }

    func testStopsAtWordLimitWithoutTrailingSpace() {
        let result = run([" look", " into", " this", " and", " get", " back", " to", " you"], maxWords: 6)
        XCTAssertEqual(result.text, " look into this and get back")
        XCTAssertTrue(result.stoppedEarly)
    }

    func testCompletingAPartialWordCountsAsAWord() {
        let result = run(["ve", " the", " meeting"], maxWords: 2)
        XCTAssertEqual(result.text, "ve the")
    }

    func testStopsAtNewline() {
        let result = run([" Best", " regards", ",\n", "Alex"])
        XCTAssertEqual(result.text, " Best regards,")
        XCTAssertTrue(result.stoppedEarly)
    }

    func testLeadingNewlineGivesNoSuggestion() {
        XCTAssertEqual(run(["\n", "Hello"]).text, "")
    }

    func testStopsAfterSentenceEnd() {
        let result = run([" Thursday", "?", " Let", " me"])
        XCTAssertEqual(result.text, " Thursday?")
        XCTAssertTrue(result.stoppedEarly)
    }

    func testFinalPeriodIsHeldUntilTheNextPiece() {
        var filter = ContinuationFilter(maxWords: 6)
        XCTAssertEqual(filter.feed(" version 3").text, " version", "\"3\" may still grow")
        let afterPeriod = filter.feed(".")
        XCTAssertEqual(afterPeriod.text, "")
        XCTAssertFalse(afterPeriod.isFinished)
        XCTAssertEqual(filter.feed("5 is out").text, " 3.5 is", "a decimal point, not a sentence end")
        XCTAssertEqual(filter.finish().text, " out")
    }

    func testPeriodAtTheEndOfGenerationIsKept() {
        XCTAssertEqual(run([" out", " of", " town", "."]).text, " out of town.")
    }

    func testASentenceEndBeforeAnyWordGivesNothing() {
        // "..." ends the suggestion, and punctuation alone is no suggestion.
        for pieces in [["...", " and", " then"], ["!", " See", " you", " soon."]] {
            let result = run(pieces)
            XCTAssertEqual(result.text, "")
            XCTAssertTrue(result.stoppedEarly)
        }
    }

    func testDoesNotRepeatTheSuffix() {
        let result = run([" meeting", " to", " Friday", " afternoon"], suffix: "to Friday?")
        XCTAssertEqual(result.text, " meeting")
        XCTAssertTrue(result.stoppedEarly)
    }

    func testSuffixPrefixIsHeldThenReleasedWhenItDiverges() {
        var filter = ContinuationFilter(maxWords: 6, suffix: "to Friday")
        XCTAssertEqual(filter.feed(" meeting").text, "", "Only whole words are shown")
        XCTAssertEqual(filter.feed(" to").text, " meeting", "\"to\" could be the start of the suffix")
        XCTAssertEqual(filter.feed(" discuss").text, " to")
        XCTAssertEqual(filter.finish().text, " discuss")
    }

    func testTrailingWhitespaceIsNeverShown() {
        var filter = ContinuationFilter(maxWords: 6)
        XCTAssertEqual(filter.feed(" hello").text, "")
        XCTAssertEqual(filter.feed(" ").text, " hello")
        XCTAssertEqual(filter.finish().text, "")
    }

    func testNeverShowsHalfAWord() {
        var filter = ContinuationFilter(maxWords: 6)
        XCTAssertEqual(filter.feed(" Th").text, "")
        XCTAssertEqual(filter.feed("anks").text, "")
        XCTAssertEqual(filter.feed(" for").text, " Thanks")
        XCTAssertEqual(filter.finish(), .init(text: " for", isFinished: true))
    }

    func testFeedingAfterFinishDoesNothing() {
        var filter = ContinuationFilter(maxWords: 1)
        _ = filter.feed(" one two")
        XCTAssertTrue(filter.isFinished)
        XCTAssertEqual(filter.feed(" three"), ContinuationFilter.Output(text: "", isFinished: true))
        XCTAssertEqual(filter.emittedText, " one")
    }

    // MARK: - Confidence and content (`ContinuationFilter(request:)`)

    private func request(_ prefix: String, suffix: String = "", maxWords: Int = 4, context: String? = nil,
                         language: WritingLanguage? = nil) -> CompletionRequest {
        var request = CompletionRequest(prefix: prefix, suffix: suffix, context: context, vocabulary: [], maxWords: maxWords,
                                        appName: "Mail", writerName: "Alex")
        request.language = language
        return request
    }

    private func score(_ p: Float, margin: Float? = nil) -> TokenScore {
        TokenScore(p: p, margin: margin ?? p)
    }

    /// Feeds scored pieces (llama.cpp style) until the filter stops, then ends the text.
    private func scored(_ pieces: [(String, Float)], _ request: CompletionRequest, healing: String = "",
                        endOfText: Bool = true, thresholds: SuggestionPolicy.Thresholds = .default) -> String {
        var filter = ContinuationFilter(request: request, healing: healing, thresholds: thresholds, scored: true)
        var text = ""
        for (piece, p) in pieces {
            let output = filter.feed(piece, score: score(p))
            text += output.text
            if output.isFinished { return text }
        }
        return text + filter.finish(endOfText: endOfText).text
    }

    /// Feeds unscored pieces (servers, Apple Intelligence).
    private func unscored(_ pieces: [String], _ request: CompletionRequest) -> String {
        var filter = ContinuationFilter(request: request)
        var text = ""
        for piece in pieces {
            let output = filter.feed(piece)
            text += output.text
            if output.isFinished { return text }
        }
        return text + filter.finish().text
    }

    func testScoredWordsAreReleasedWholeOnceTheNextOneStarts() {
        var filter = ContinuationFilter(request: request("Could you send me the "), scored: true)
        XCTAssertEqual(filter.feed("pre", score: score(0.9)).text, "")
        XCTAssertEqual(filter.feed("sentation", score: score(0.9)).text, "")
        XCTAssertEqual(filter.feed(" today", score: score(0.9)).text, "presentation")
        XCTAssertEqual(filter.finish().text, " today")
    }

    func testAnUnsureFirstWordGivesNothing() {
        let after = request("I think we should ")
        XCTAssertEqual(scored([("probably", 0.6), (" go", 0.95)], after), "", "below the 0.65 needed after a space")
        XCTAssertEqual(scored([("probably", 0.7), (" go", 0.95)], after), "probably go")
        // The start of a sentence needs more, and allows fewer words.
        let start = request("Thanks for the update. ")
        XCTAssertEqual(scored([("I", 0.9), ("'ll", 0.85), (" check", 0.95)], start), "", "0.77 is not enough to start a sentence")
        XCTAssertEqual(scored([("I", 0.95), ("'ll", 0.95), (" check", 0.95)], start), "I'll check")
    }

    func testCutsBeforeAnUnsureLaterWord() {
        let r = request("I will ")
        XCTAssertEqual(scored([("send", 0.9), (" you", 0.3), (" the", 0.9), (" file", 0.9)], r), "send")
        XCTAssertEqual(scored([("send", 0.9), (" you", 0.9), (" the", 0.9), (" file", 0.2)], r), "send you", "the cut does not end on \"the\"")
    }

    func testALongerSuggestionLengthLooksPastOneUnsureWord() {
        // Only "try" is unsure.
        let phrase: [(String, Float)] = [("you", 0.95), (" can", 0.95), (" try", 0.5), (" it", 0.95), (" out", 0.95), (" together", 0.95)]
        XCTAssertEqual(scored(phrase, request("I think ", maxWords: 4)), "you can")
        XCTAssertEqual(scored(phrase, request("I think ", maxWords: 8)), "you can try it out together")
        XCTAssertEqual(scored(phrase, request("I think ", maxWords: 10)), "you can try it out together")
    }

    func testALongerSuggestionEndsOnTheLastWordThePhraseIsSureAt() {
        let tail: [(String, Float)] = [("send", 0.95), (" you", 0.95), (" everything", 0.2), (" green", 0.2), (" maybe", 0.2), (" file", 1)]
        for length in 5...10 {
            XCTAssertEqual(scored(tail, request("I will ", maxWords: length)), "send you", "length \(length)")
        }
        let dangling: [(String, Float)] = [("send", 0.95), (" the", 0.95), (" green", 0.1), (" maybe", 0.1), (" file", 0.1)]
        XCTAssertEqual(scored(dangling, request("I will ", maxWords: 10)), "send", "the cut does not end on \"the\"")
    }

    func testAnUnsureWordIsHeldBackUntilThePhraseIsSureAgain() {
        var filter = ContinuationFilter(request: request("I will ", maxWords: 8), scored: true)
        _ = filter.feed("send", score: score(0.95))
        XCTAssertEqual(filter.feed(" you", score: score(0.5)).text, "send")
        XCTAssertEqual(filter.feed(" the", score: score(0.95)).text, "", "\"you\" is unsure")
        XCTAssertEqual(filter.feed(" printed", score: score(0.95)).text, "", "not sure again until \"printed\" is complete")
        XCTAssertEqual(filter.feed(" handouts", score: score(0.95)).text, " you the printed")
    }

    func testABaseModelSuggestionEndsWhereTheRestGetsUnlikely() {
        var thresholds = SuggestionPolicy.Thresholds.base
        thresholds.afterSpace = 0.5
        thresholds.restChance = 0.2
        let phrase: [(String, Float)] = [("use", 0.5), (" it", 0.6), (" every", 0.6), (" morning", 0.6), (" outside", 0.6)]
        for length in [4, 6, 9] {
            XCTAssertEqual(scored(phrase, request("You can ", maxWords: length), thresholds: thresholds), "use it every morning",
                           "0.6³ is above 0.2, 0.6⁴ is not; the first word doesn't count (length \(length))")
        }
        XCTAssertEqual(scored(phrase, request("You can ", maxWords: 10), thresholds: thresholds), "use it every morning outside",
                       "finishing the sentence allows more")
        XCTAssertEqual(scored([("use", 0.49), (" it", 1)], request("You can "), thresholds: thresholds), "")
    }

    func testABaseModelMayGoOnAfterAMark() {
        for prefix in ["It works again, ", "Thanks for the update. "] {
            XCTAssertEqual(scored([("but", 0.4), (" not", 0.9), (" yet", 0.9)], request(prefix), thresholds: .base), "but not yet")
            XCTAssertEqual(scored([("but", 0.3), (" not", 0.9), (" yet", 0.9)], request(prefix), thresholds: .base), "", "a guess")
        }
    }

    func testALongerSuggestionLengthAllowsATieForALaterWord() {
        // "the entire" + "sentence" or "thought": as likely as each other.
        func shown(_ length: Int) -> String {
            var filter = ContinuationFilter(request: request("It completes the ", maxWords: length), scored: true)
            var text = filter.feed("entire", score: score(0.95)).text
            text += filter.feed(" sentence", score: score(0.48, margin: 0)).text
            text += filter.feed(".", score: score(0.95)).text
            return text + filter.finish().text
        }
        XCTAssertEqual(shown(4), "entire")
        XCTAssertEqual(shown(10), "entire sentence.")
    }

    func testTheTopSuggestionLengthFinishesTheSentence() {
        // 13 words and 84 characters, some of them unsure.
        let sentence: [(String, Float)] = [
            ("proactive", 0.88), (" and", 0.7), (" schedule", 0.7), (" a", 0.9), (" dedicated", 0.45), (" training", 1), (" session", 1),
            (" for", 0.6), (" the", 0.85), (" support", 0.97), (" team", 0.97), (" next", 0.52), (" week", 1), (".", 1), (" It", 0.4),
        ]
        let prefix = "To reduce the risk, we need to be more "
        XCTAssertEqual(scored(sentence, request(prefix, maxWords: 4)), "proactive")
        XCTAssertEqual(scored(sentence, request(prefix, maxWords: 10)),
                       "proactive and schedule a dedicated training session for the support team next week.")
        XCTAssertEqual(scored([("proactive", 0.88), (" and", 0.05), (" bold", 0.05), (".", 0.9), (" It", 0.4)], request(prefix, maxWords: 10)),
                       "proactive", "not when the model is guessing")
        XCTAssertEqual(scored([("I'll", 0.95), (" send", 0.6), (" you", 0.8), (" the", 0.8), (" file.", 0.8), (" It", 0.4)],
                              request("Thanks for the update. ", maxWords: 10)), "I'll send you the file.", "also at the start of a sentence")
        let endless = (0..<40).map { (" word" + String(UnicodeScalar(97 + UInt8($0 % 26))), Float(0.9)) }
        XCTAssertLessThanOrEqual(scored(endless, request("It is about", maxWords: 10)).split(separator: " ").count, 20)
    }

    func testALongerSuggestionLengthHasRoomForItsWords() {
        // 58 characters: over the 48 that go with short suggestions.
        let words = ["schedule", " dedicated", " training", " sessions", " together", " afterwards", " please"].map { ($0, Float(0.95)) }
        XCTAssertEqual(scored(words, request("I think we should ", maxWords: 8)),
                       "schedule dedicated training sessions together afterwards please")
        XCTAssertEqual(scored(words, request("I think we should ", maxWords: 4)), "schedule dedicated training sessions")
    }

    func testALongerReplyMayUseTheWordsOfTheMessage() {
        let context = "Could you bring the printed handouts to the workshop in the big room on the first floor?"
        func reply(_ text: String, _ length: Int) -> String {
            scored(text.split(separator: " ").enumerated().map { (($0 == 0 ? "" : " ") + $1, Float(0.95)) },
                   request("Yes, I will ", maxWords: length, context: context))
        }
        XCTAssertEqual(reply("bring the printed handouts to you", 4), "bring the printed")
        XCTAssertEqual(reply("bring the printed handouts to you", 8), "bring the printed handouts to you")
        XCTAssertEqual(reply("bring the printed handouts to the workshop in the big", 10), "bring the printed handouts to the workshop", "not the whole message")
    }

    func testALongerSuggestionLengthKeepsTheOtherRules() {
        for length in 1...10 {
            XCTAssertEqual(scored([("probably", 0.6), (" go", 0.95)], request("I think we should ", maxWords: length)), "",
                           "the first word needs 0.65 at length \(length)")
            XCTAssertEqual(scored([("send", 0.9), (" 4500", 0.95), (" files", 0.95)], request("I will ", maxWords: length)), "send",
                           "a made-up number at length \(length)")
            XCTAssertEqual(scored([("send", 0.9), (" you", 0.6), (" it", 0.9)], request("I will ", suffix: " tomorrow", maxWords: length)),
                           "send", "text after the caret at length \(length)")
        }
        XCTAssertEqual(unscored(["send", " you", " all", " the", " files"], request("I will ", maxWords: 10)), "send you all")
    }

    func testAClauseMarkAfterTwoWordsNeedsASureNextWord() {
        let r = request("That works for me, ")
        XCTAssertEqual(scored([("thanks", 0.95), (" again,", 0.95), (" see", 0.7), (" you", 0.95)], r), "thanks again,")
        XCTAssertEqual(scored([("thanks", 0.95), (" again,", 0.95), (" see", 0.9), (" you", 0.95)], r), "thanks again, see you")
    }

    func testHealingPiecesCountTowardsTheFirstWord() {
        let r = request("Let me know if you have any quest")
        // The forced " quest" comes back as "" with its score; together with "ions" the first word is 0.25 < 0.5.
        XCTAssertEqual(scored([("", 0.5), ("ions", 0.5), (".", 0.99)], r, healing: " quest"), "")
        XCTAssertEqual(scored([("", 0.9), ("ions", 0.9), (".", 0.99)], r, healing: " quest"), "ions.")
    }

    func testTheModelStartingANewWordAfterATypedWordIsJudgedLikeAfterASpace() {
        let r = request("I will")
        XCTAssertEqual(scored([(" send", 0.6), (" it", 0.95)], r), "", "0.6 would finish a word, but not start one")
        XCTAssertEqual(scored([("ing", 0.6)], r), "ing")
    }

    func testASentenceEndIsAlwaysTheEnd() {
        XCTAssertEqual(scored([("!", 0.99), (" See", 0.99), (" you", 0.99)], request("Thanks so much, see you tomorrow")), "")
        XCTAssertEqual(scored([("tomorrow.", 0.99), (" Bye", 0.99)], request("See you ")), "tomorrow.")
    }

    func testACutSuggestionDoesNotEndOnAFunctionWord() {
        XCTAssertEqual(scored([("send", 0.9), (" you", 0.9), (" the", 0.9), (" report", 0.9)], request("I will ", maxWords: 3)),
                       "send you", "the word limit cut after \"the\"")
        XCTAssertEqual(scored([("send", 0.9), (" you", 0.9), (" the", 0.9)], request("I will ", maxWords: 4), endOfText: true),
                       "send you the", "the model itself stopped there")
        XCTAssertEqual(scored([("the", 0.9), (" xylophone", 0.1)], request("I will play ")), "", "nothing left after trimming")
        XCTAssertEqual(unscored(["ice", " from", " Monday"], request("I'll be out of the off")), "ice", "\"from\" dangles once the weekday goes")
    }

    func testAtMostFortyEightCharacters() {
        let pieces = [("internationalization", Float(0.99)), (" standardization", 0.99), (" implementation", 0.99)]
        XCTAssertEqual(scored(pieces, request("We need ")), "internationalization standardization")
    }

    func testFewerWordsAtTheStartOfASentenceAndMidLine() {
        let words = [("we", Float(0.99)), (" can", 0.99), (" meet", 0.99), (" there", 0.99), (" today", 0.99)]
        XCTAssertEqual(scored(words, request("Sounds good. ", maxWords: 6)), "we can meet")
        XCTAssertEqual(scored(words, request("I think ", suffix: "before the launch.", maxWords: 6)), "we can meet there")
    }

    func testWithoutScoresOnlyTheRulesApply() {
        XCTAssertEqual(unscored(["send", " you", " the", " report", " today"], request("I will ")), "send you",
                       "at most three words, and not ending on \"the\"")
        XCTAssertEqual(unscored(["I", "'ll", " check"], request("Thanks for the update. ")), "", "no guessing at a sentence start")
        XCTAssertEqual(unscored(["meet", " on", " Friday", " at", " 10"], request("Can we ")), "meet", "Friday is made up here")
        XCTAssertEqual(unscored(["[Recipient", " Name],"], request("Dear ")), "")
    }

    func testTheUsersOwnEmailGetsThrough() {
        var own = request("You can write to me at ")
        own.ownFacts = ["alex.muster@example.com", "+41 79 123 45 67"]
        XCTAssertEqual(unscored(["alex.muster@example.com."], own), "alex.muster@example.com.")
        XCTAssertNotEqual(unscored(["alex.muster@example.com."], request("You can write to me at ")),
                          "alex.muster@example.com.", "without the fact it is a made-up address")
        XCTAssertNotEqual(unscored(["bob@example.org."], own), "bob@example.org.", "someone else's still is")
    }
}

/// The fix round: unsure punctuation after a sure word, a finished typed word is no dangling word, and a sure
/// function word keeps the word after it.
extension InferenceContinuationFilterTests {
    func testASureWordIsShownWithoutTheUnsurePunctuationAfterIt() {
        let r = request("Thank you for your consid")
        XCTAssertEqual(scored([("eration", 1.0), (".", 0.48)], r), "eration", "was nothing: 1.00 × 0.48 < 0.50")
        XCTAssertEqual(scored([("eration", 1.0), (".", 0.6)], r), "eration.", "sure enough punctuation stays")
        XCTAssertEqual(scored([("eration", 0.4), (".", 0.99)], r), "", "an unsure word is still nothing")
        XCTAssertEqual(scored([("send", 0.95), (" it", 0.95), (",", 0.5), (" then", 0.99)], request("I will ")), "send it",
                       "a later word too, and the suggestion ends there")
    }

    func testAFinishedTypedWordIsNeverTrimmedAsDangling() {
        XCTAssertEqual(scored([("or", 0.9), (" your", 0.3)], request("Thank you f")), "or")
        XCTAssertEqual(scored([("on", 0.9), (" in", 0.3)], request("Let me know if you have any questi")), "on")
        XCTAssertEqual(scored([("for", 0.9), (" your", 0.3)], request("Thank you ")), "", "a new \"for\" still dangles")
    }

    func testASureFunctionWordLetsASomewhatSureWordFollow() {
        let r = request("Can we move ")
        XCTAssertEqual(scored([("the", 0.95), (" meeting", 0.6), (" to", 0.3)], r), "the meeting", "was nothing")
        XCTAssertEqual(scored([("the", 0.95), (" meeting", 0.5), (" to", 0.95)], r), "", "below 0.55 it still goes")
        XCTAssertEqual(scored([("meet", 0.95), (" him", 0.6)], request("We can ")), "meet", "only after a dangling word")
        XCTAssertEqual(scored([("the", 0.95), (" new", 0.95), (" meeting", 0.6)], r), "the new", "only for the second word")
    }
}

extension InferenceContinuationFilterTests {
    func testAWordIsShownAsSoonAsOnlyItsPunctuationIsComing() {
        var filter = ContinuationFilter(request: request("Thank you for your consid"), scored: true)
        XCTAssertEqual(filter.feed("eration", score: score(0.99)).text, "")
        XCTAssertEqual(filter.feed(".", score: score(0.9)).text, "eration", "the letters are final")
        XCTAssertEqual(filter.feed(" Best", score: score(0.9)).text, ".")
        XCTAssertTrue(filter.isFinished)

        var unsure = ContinuationFilter(request: request("Thank you for your consid"), scored: true)
        XCTAssertEqual(unsure.feed("eration", score: score(0.99)).text, "")
        XCTAssertEqual(unsure.feed(".", score: score(0.3)).text, "eration")
        XCTAssertEqual(unsure.feed(" Best", score: score(0.9)), ContinuationFilter.Output(text: "", isFinished: true))

        var number = ContinuationFilter(request: request("We grew by "), scored: true)
        XCTAssertEqual(number.feed("3", score: score(0.99)).text, "")
        XCTAssertEqual(number.feed(".", score: score(0.99)).text, "", "\"3.\" may still become \"3.5\"")
    }
}
