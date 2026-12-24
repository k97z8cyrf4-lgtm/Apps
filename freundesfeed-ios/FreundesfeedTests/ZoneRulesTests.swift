import XCTest
@testable import Freundesfeed

final class ZoneRulesTests: XCTestCase {
    private func classify(_ path: String, from previous: String? = nil, shared: String? = nil, host: String? = "www.instagram.com") -> ZoneResult {
        ZoneRules.classify(host: host, path: path, previousPath: previous, sharedItem: shared)
    }

    // MARK: Freie Zone

    func testDirectMessagesAreFree() {
        XCTAssertEqual(classify("/direct/inbox/").zone, .free)
        XCTAssertEqual(classify("/direct/t/123456/").zone, .free)
        XCTAssertEqual(classify("/direct/t/123456", from: "/").zone, .free)
    }

    func testReelOpenedFromThreadIsFree() {
        let result = classify("/reel/ABC123/", from: "/direct/t/42/")
        XCTAssertEqual(result, ZoneResult(zone: .free, sharedItem: "/item/ABC123/"))
    }

    func testSharedReelVariantsAndSubpagesStayFree() {
        let shared = "/item/ABC123/"
        XCTAssertEqual(classify("/reel/ABC123/comments/", from: "/reel/ABC123/", shared: shared).zone, .free)
        XCTAssertEqual(classify("/reels/ABC123/", from: "/reel/ABC123/", shared: shared).zone, .free)
        XCTAssertEqual(classify("/p/ABC123", from: "/reels/ABC123/", shared: shared).zone, .free)
        XCTAssertEqual(classify("/someone/reel/ABC123/", from: "/p/ABC123/", shared: shared).zone, .free)
    }

    func testPostAndStoryFromThreadAreFree() {
        XCTAssertEqual(classify("/p/XYZ/", from: "/direct/t/1/").zone, .free)
        let story = classify("/stories/anna/111/", from: "/direct/t/1/")
        XCTAssertEqual(story, ZoneResult(zone: .free, sharedItem: "/stories/anna/"))
        XCTAssertEqual(classify("/stories/anna/222/", from: "/stories/anna/111/", shared: story.sharedItem).zone, .free)
    }

    func testBackToSharedReelAfterDetourIsFree() {
        let shared = "/item/ABC123/"
        let detour = classify("/anna/", from: "/reel/ABC123/", shared: shared)
        XCTAssertEqual(detour.zone, .limited)
        XCTAssertEqual(classify("/reel/ABC123/", from: "/anna/", shared: detour.sharedItem).zone, .free)
    }

    func testLoginAndAccountPagesAreFree() {
        XCTAssertEqual(classify("/accounts/login/").zone, .free)
        XCTAssertEqual(classify("/accounts/onetap/").zone, .free)
        XCTAssertEqual(classify("/challenge/abc/").zone, .free)
    }

    func testOtherHostsAreFree() {
        XCTAssertEqual(classify("/", host: "l.instagram.com").zone, .free)
        XCTAssertEqual(classify("/login/", host: "www.facebook.com").zone, .free)
        XCTAssertEqual(classify("blank", host: nil).zone, .free)
    }

    // MARK: Limitierte Zone

    func testFeedReelsTabAndExploreAreLimited() {
        for path in ["/", "", "/reels/", "/reels/ABC/", "/explore/", "/explore/search/", "/anna/", "/anna/reels/"] {
            XCTAssertEqual(classify(path).zone, .limited, path)
        }
    }

    func testSwipingToNextReelIsLimited() {
        let shared = "/item/ABC123/"
        XCTAssertEqual(classify("/reels/NEXT1/", from: "/reel/ABC123/", shared: shared).zone, .limited)
    }

    func testReelsTabOpenedFromInboxIsLimited() {
        XCTAssertEqual(classify("/reels/XYZ/", from: "/direct/inbox/").zone, .limited)
        XCTAssertEqual(classify("/reels/XYZ/", from: "/direct/").zone, .limited)
    }

    func testProfileOpenedFromThreadIsLimited() {
        XCTAssertEqual(classify("/anna/", from: "/direct/t/1/").zone, .limited)
    }

    func testOtherStoriesAfterSharedStoryAreLimited() {
        XCTAssertEqual(classify("/stories/ben/333/", from: "/stories/anna/111/", shared: "/stories/anna/").zone, .limited)
    }

    // MARK: Hosts

    func testHostDecisions() {
        func decision(_ string: String) -> HostDecision { ZoneRules.hostDecision(for: URL(string: string)!) }
        XCTAssertEqual(decision("https://www.instagram.com/"), .allow)
        XCTAssertEqual(decision("https://l.instagram.com/?u=https%3A%2F%2Fexample.com"), .allow)
        XCTAssertEqual(decision("https://scontent.cdninstagram.com/v/x.mp4"), .allow)
        XCTAssertEqual(decision("https://www.facebook.com/login/"), .allow)
        XCTAssertEqual(decision("about:blank"), .allow)
        XCTAssertEqual(decision("https://example.com/"), .external)
        XCTAssertEqual(decision("https://notinstagram.com/"), .external)
        XCTAssertEqual(decision("instagram://user?username=anna"), .block)
        XCTAssertEqual(decision("itms-apps://apps.apple.com/app/id389801252"), .block)
    }

    func testItemRoot() {
        XCTAssertEqual(ZoneRules.itemRoot("/reel/A/"), "/item/A/")
        XCTAssertEqual(ZoneRules.itemRoot("/tv/A"), "/item/A/")
        XCTAssertEqual(ZoneRules.itemRoot("/stories/highlights/9/"), "/stories/highlights/9/")
        XCTAssertNil(ZoneRules.itemRoot("/reels/"))
        XCTAssertNil(ZoneRules.itemRoot("/anna/reels/"))
        XCTAssertNil(ZoneRules.itemRoot("/"))
    }

    func testPageScriptsAreBundled() {
        XCTAssertNotNil(Bundle.main.url(forResource: "nav", withExtension: "js"))
        XCTAssertNotNil(Bundle.main.url(forResource: "ui", withExtension: "js"))
    }
}
