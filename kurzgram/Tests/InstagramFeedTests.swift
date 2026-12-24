import XCTest

final class InstagramFeedTests: XCTestCase {
    private func json(_ text: String) -> [String: Any] {
        try! JSONSerialization.jsonObject(with: Data(text.utf8)) as! [String: Any]
    }

    private func media(_ id: Int, extra: String = "", following: Bool = true) -> String {
        """
        {"pk":"\(id)","code":"C\(id)","taken_at":1766500000,"media_type":1,
         "user":{"username":"lina.k","profile_pic_url":"https://cdn.example/a.jpg","friendship_status":{"following":\(following)}},
         "caption":{"text":"Hallo"},"like_count":12,"comment_count":3,"original_width":1080,"original_height":1350,
         "image_versions2":{"candidates":[{"url":"https://cdn.example/g.jpg","width":1440,"height":1800},
           {"url":"https://cdn.example/m.jpg","width":1080,"height":1350},{"url":"https://cdn.example/k.jpg","width":320,"height":400}]}\(extra)}
        """
    }

    func testReadsPost() throws {
        let page = try InstagramAPI.timeline(json("""
        {"feed_items":[{"media_or_ad":\(media(1))}],"more_available":true,"next_max_id":"abc"}
        """))
        let post = try XCTUnwrap(page.posts.first)
        XCTAssertEqual(page.cursor, "abc")
        XCTAssertEqual(post.id, "1")
        XCTAssertEqual(post.code, "C1")
        XCTAssertEqual(post.username, "lina.k")
        XCTAssertEqual(post.caption, "Hallo")
        XCTAssertEqual(post.likeCount, 12)
        XCTAssertEqual(post.media.count, 1)
        XCTAssertEqual(post.media[0].imageURL.absoluteString, "https://cdn.example/m.jpg", "kleinste scharfe Fassung")
        XCTAssertEqual(post.media[0].aspectRatio, 0.8, accuracy: 0.001)
        XCTAssertNil(post.media[0].videoURL)
    }

    func testSkipsAdsSuggestionsAndStrangers() throws {
        let page = try InstagramAPI.timeline(json("""
        {"feed_items":[
          {"media_or_ad":\(media(1, extra: ",\"ad_id\":\"99\""))},
          {"explore_story":{"media_or_ad":\(media(2))}},
          {"suggested_users":{"suggestions":[]}},
          {"media_or_ad":\(media(3, following: false))},
          {"media_or_ad":\(media(4, extra: ",\"ad_id\":null"))},
          {"media_or_ad":{"kaputt":true}}
        ],"more_available":false,"next_max_id":"abc"}
        """))
        XCTAssertEqual(page.posts.map(\.id), ["4"])
        XCTAssertNil(page.cursor)
    }

    func testReadsCarouselWithVideo() throws {
        let video = #","video_versions":[{"url":"https://cdn.example/v.mp4","width":720}]"#
        let post = try XCTUnwrap(InstagramAPI.post(json(
            media(1, extra: ",\"carousel_media\":[\(media(10)),\(media(11, extra: video))]")
        )))
        XCTAssertEqual(post.media.map(\.id), ["10", "11"])
        XCTAssertEqual(post.media[1].videoURL?.absoluteString, "https://cdn.example/v.mp4")
    }

    func testMissingFieldsAreFine() throws {
        let post = try XCTUnwrap(InstagramAPI.post(json("""
        {"pk":5,"code":"C5","user":{"username":"a"},"caption":null,
         "image_versions2":{"candidates":[{"url":"https://cdn.example/a.jpg"}]}}
        """)))
        XCTAssertEqual(post.id, "5")
        XCTAssertEqual(post.caption, "")
        XCTAssertNil(post.likeCount)
        XCTAssertEqual(post.media[0].aspectRatio, 1)
        XCTAssertNil(InstagramAPI.post(json(#"{"code":"C","user":{"username":"a"}}"#)), "ohne Bild kein Post")
    }

    func testInsecureLinksAreIgnored() {
        XCTAssertNil(InstagramAPI.mediaItem(json(
            #"{"pk":1,"image_versions2":{"candidates":[{"url":"file:///etc/passwd","width":1080}]}}"#
        )))
    }

    func testStories() {
        let tray = json("""
        {"tray":[{"id":11,"latest_reel_media":20,"seen":10,"user":{"username":"a"}},
                 {"id":"12","latest_reel_media":20,"seen":20,"user":{"username":"b"}},
                 {"id":"highlight:1","user":{"username":"c"}}]}
        """)
        XCTAssertEqual(InstagramAPI.stories(tray).map(\.username), ["a", "b"])
        XCTAssertEqual(InstagramAPI.stories(tray).map(\.hasUnseen), [true, false])

        let item = media(1)
        XCTAssertEqual(InstagramAPI.storyItems(json(#"{"reels":{"11":{"items":[\#(item)]}}}"#), reelID: "11").count, 1)
        XCTAssertEqual(InstagramAPI.storyItems(json(#"{"reels_media":[{"id":"11","items":[\#(item)]}]}"#), reelID: "11").count, 1)
        XCTAssertEqual(InstagramAPI.storyItems(json("{}"), reelID: "11").count, 0)
    }

    func testErrors() {
        func error(_ status: Int, _ body: String) -> InstagramError? {
            do { _ = try InstagramAPI.parse(status: status, body: body); return nil } catch { return error as? InstagramError }
        }
        XCTAssertNil(error(200, "{}"))
        XCTAssertEqual(error(403, #"{"message":"login_required"}"#), .notLoggedIn)
        XCTAssertEqual(error(401, #"{"message":"Please wait a few minutes before you try again.","require_login":true}"#), .notLoggedIn)
        XCTAssertEqual(error(400, #"{"message":"checkpoint_required"}"#), .warned)
        XCTAssertEqual(error(400, #"{"message":"feedback_required","spam":true}"#), .warned)
        XCTAssertEqual(error(429, "<html>"), .warned)
        XCTAssertEqual(error(200, "<html>"), .unexpected("keine Daten"))
        XCTAssertEqual(error(500, "{}"), .unexpected("Status 500"))
        XCTAssertThrowsError(try InstagramAPI.timeline([:]))
    }

    func testPathsAreEscaped() {
        XCTAssertEqual(InstagramAPI.timelinePath(cursor: nil), "/api/v1/feed/timeline/")
        XCTAssertEqual(InstagramAPI.timelinePath(cursor: "a=b&c/ü"), "/api/v1/feed/timeline/?max_id=a%3Db%26c%2F%C3%BC")
        XCTAssertEqual(InstagramAPI.storyPath(reelID: "11"), "/api/v1/feed/reels_media/?reel_ids=11")
        XCTAssertNil(InstagramAPI.storyPath(reelID: "1&x=2"))
    }

    // MARK: Seiten

    private func posts(_ range: Range<Int>) -> [Post] {
        range.map {
            Post(id: "\($0)", code: "c", username: "a", avatarURL: nil, media: [], caption: "",
                 likeCount: nil, commentCount: nil, date: nil)
        }
    }

    func testNeverShowsMoreThanTenWithoutTapping() {
        var list = FeedList()
        XCTAssertTrue(list.needsMore)
        list.append((posts(0..<8), "a"))
        XCTAssertTrue(list.needsMore)
        list.append((posts(6..<25), "b"))
        XCTAssertEqual(list.visible.map(\.id), (0..<10).map(String.init), "ohne Doppelte")
        XCTAssertFalse(list.needsMore)

        list.showMore()
        XCTAssertEqual(list.visible.count, 20)
        XCTAssertFalse(list.isFinished)
    }

    func testRetryDoesNotRaiseLimit() {
        var list = FeedList()
        list.append((posts(0..<4), "a"))
        list.showMore()
        XCTAssertEqual(list.limit, 10)
    }

    func testEndsWithoutLoop() {
        var list = FeedList()
        list.append((posts(0..<4), "a"))
        list.append(([], "a"))
        XCTAssertFalse(list.hasMore, "gleiche Stelle zweimal")
        XCTAssertTrue(list.isFinished)
    }

    func testShapeContainsNoContent() {
        let shape = JSONShape.describe(json("""
        {"feed_items":[\(media(1))],"reels":{"123456789":{"geheim":"Text von Lina"}},"next_max_id":"abc","n":5,"Lina K":1}
        """))
        XCTAssertTrue(shape.contains("like_count: Zahl"))
        XCTAssertTrue(shape.contains("next_max_id: Text"))
        for secret in ["lina", "Lina", "Hallo", "cdn", "123456789", "abc", "C1"] {
            XCTAssertFalse(shape.contains(secret), secret)
        }
    }
}
