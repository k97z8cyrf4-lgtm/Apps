import XCTest

final class RouteGuardTests: XCTestCase {
    private func decide(
        _ path: String, locked: Bool = false, from previous: String? = nil, recent: Set<String> = []
    ) -> RouteGuard.Decision {
        RouteGuard.decide(
            url(path), isLocked: locked, previous: previous.map(url), recentlyRedirected: recent
        )
    }

    private func url(_ text: String) -> URL {
        URL(string: text.hasPrefix("/") ? RouteGuard.origin + text : text)!
    }

    func testFeedShowsOnlyFollowedAccounts() {
        XCTAssertEqual(decide("/"), .redirect(path: "/?variant=following", key: "home"))
        XCTAssertEqual(decide("/?variant=following"), .allow)
        XCTAssertEqual(decide("/", recent: ["home"]), .allow, "sonst Endlosschleife")
    }

    func testReelsFeedIsBlocked() {
        for path in ["/reels/", "/reels", "/reels/audio/123/"] {
            XCTAssertEqual(decide(path), .redirect(path: "/?variant=following", key: "home"), path)
        }
    }

    func testSingleReelOpensAsPost() {
        for path in ["/reel/Ab_1-x/", "/reels/Ab_1-x/", "/some.name/reel/Ab_1-x/"] {
            XCTAssertEqual(decide(path), .redirect(path: "/p/Ab_1-x/", key: "Ab_1-x"), path)
        }
        XCTAssertEqual(decide("/reel/A/", recent: ["A"]), .allow, "sonst Endlosschleife")
    }

    func testSwipingToNextReelGoesBack() {
        let back = RouteGuard.Decision.redirect(path: "/p/A/", key: "A")
        XCTAssertEqual(decide("/reel/B/", from: "/reel/A/"), back)
        XCTAssertEqual(decide("/reels/B/", from: "/reel/A/", recent: ["A", "B"]), back)
        XCTAssertEqual(
            decide("/reel/B/", from: "/direct/t/1/"), .redirect(path: "/p/B/", key: "B"),
            "aus einer Nachricht heraus ist es ein bewusster Tipp"
        )
    }

    func testReelIDCannotInjectScript() {
        XCTAssertNil(RouteGuard.reelID(url("/reel/a')%3Balert(1)/")))
    }

    func testExploreIsBlockedButSearchWorks() {
        let search = RouteGuard.Decision.redirect(path: "/explore/search/", key: "search")
        for path in ["/explore/", "/explore/tags/berlin/", "/explore/people/", "/explore/locations/1/"] {
            XCTAssertEqual(decide(path), search, path)
        }
        XCTAssertEqual(decide("/explore/search/"), .allow)
        XCTAssertEqual(decide("/explore/search/keyword/?q=a"), .allow)
        XCTAssertEqual(decide("/explore/", recent: ["search"]), .allow)
        XCTAssertEqual(decide("/explore/tags/berlin/", recent: ["search"]), search)
    }

    func testNormalPagesAreAllowed() {
        for path in ["/some.name/", "/some.name/reels/", "/p/A/", "/stories/some.name/1/",
                     "/direct/inbox/", "/accounts/login/", "/create/select/", "/notifications/"] {
            XCTAssertEqual(decide(path), .allow, path)
        }
    }

    func testLockedKeepsOnlyMessagesAndLogin() {
        for path in ["/direct/inbox/", "/direct/t/123/", "/accounts/login/", "/accounts/login/two_factor/",
                     "/challenge/1/", "/accounts/onetap/"] {
            XCTAssertEqual(decide(path, locked: true), .allow, path)
        }
        for path in ["/", "/?variant=following", "/reels/", "/reel/A/", "/p/A/", "/explore/search/",
                     "/some.name/", "/stories/some.name/1/", "/accounts/edit/", "https://www.facebook.com/"] {
            XCTAssertEqual(decide(path, locked: true), .locked, path)
        }
    }

    func testForeignPagesLeaveTheApp() {
        for link in ["https://example.com/", "https://l.instagram.com/?u=x", "https://notinstagram.com/",
                     "https://instagram.com.evil.example/", "mailto:a@example.com"] {
            XCTAssertEqual(decide(link), .external, link)
        }
        XCTAssertEqual(decide("instagram://user?username=a"), .ignore)
        XCTAssertEqual(decide("itms-apps://itunes.apple.com/app/id1"), .ignore)
    }

    func testWhatCountsTowardLimit() {
        for path in ["/", "/some.name/", "/stories/some.name/1/", "/p/A/", "/explore/search/"] {
            XCTAssertTrue(RouteGuard.countsTowardLimit(url(path)), path)
        }
        for path in ["/direct/inbox/", "/direct/t/1/", "/accounts/login/"] {
            XCTAssertFalse(RouteGuard.countsTowardLimit(url(path)), path)
        }
        XCTAssertFalse(RouteGuard.countsTowardLimit(nil))
    }

    func testProfilePath() {
        XCTAssertTrue(RouteGuard.isProfilePath("/some.name_1/"))
        for path in ["/", "//evil.example/", "/a/b/", "/a?x/", "a/", "/a/\n"] {
            XCTAssertFalse(RouteGuard.isProfilePath(path), path)
        }
    }
}
