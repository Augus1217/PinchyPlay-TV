// Walks through the app with the buttons of the remote and takes pictures on the way.
// YouTube refuses videos to data centers, so the player shows Apple's test video here.

import XCTest

@MainActor
final class RemoteTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws { continueAfterFailure = true }

    private func start(_ arguments: String...) {
        // Xcode waits until nothing moves, and the crab never stops.
        app.launchArguments = arguments.contains("-crabDances") ? arguments : arguments + ["-crabDances", "NO"]
        app.launch()
    }

    private func press(_ button: XCUIRemote.Button, _ times: Int = 1) {
        for _ in 0..<times {
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.45)
        }
    }

    private func picture(_ name: String, after seconds: Double = 1) {
        Thread.sleep(forTimeInterval: seconds)
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// What the remote would press now.
    private var chosen: XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
    }

    /// Anything with these words, whatever kind of thing tvOS makes of it.
    private func thing(_ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", words)).firstMatch
    }

    /// Down until a video is chosen. "Continue watching" is there or not.
    private func goToVideo() {
        for _ in 0..<8 where !chosen.label.contains("views") { press(.down) }
        XCTAssertTrue(chosen.label.contains("views"), "The remote doesn't get to a video, but to \(chosen.label)")
    }

    func testHome() {
        start("-mode", "dark")
        XCTAssertTrue(app.buttons["Music"].waitForExistence(timeout: 30))
        picture("home", after: 8)
        press(.down, 2)
        picture("home-topics")
        press(.down)
        picture("home-card")
        press(.right, 2)
        press(.down, 2)
        picture("home-further")
        press(.up, 6)
        picture("home-back-up")
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// It dances, and the remote still gets everywhere.
    func testCrab() {
        start("-mode", "dark", "-crabDances", "YES")
        picture("crab-1", after: 12)
        picture("crab-2", after: 0.7)
        press(.right)
        picture("crab-search", after: 3)
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testTabs() {
        start("-mode", "light", "-color", "green")
        XCTAssertTrue(app.buttons["Music"].waitForExistence(timeout: 30))
        press(.right)
        picture("tab-search", after: 3)
        press(.right)
        picture("tab-subscriptions", after: 2)
        press(.right)
        picture("tab-library", after: 2)
        press(.right)
        picture("tab-settings", after: 2)
        press(.down, 3)
        picture("settings-row")
    }

    func testSettings() {
        start("-mode", "dark", "-tab", "settings")
        // For iOS a button that can be on or off is a switch.
        let shorts = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Hide Shorts'")).firstMatch
        XCTAssertTrue(shorts.waitForExistence(timeout: 20))
        for _ in 0..<14 where !shorts.hasFocus { press(.down) }
        XCTAssertTrue(shorts.hasFocus, "The remote doesn't get to Hide Shorts")
        picture("settings-shorts")
        let before = shorts.label
        press(.select)
        XCTAssertNotEqual(shorts.label, before, "Hide Shorts doesn't switch")
        press(.select)
        press(.down, 1)
        press(.select)
        picture("settings-menu", after: 1.5)
        press(.menu)
        press(.down, 4)
        picture("settings-end")
    }

    /// The most colorful spot of the screen (0 is grey), and its darkest and brightest one.
    private func look() -> (color: Int, dark: Int, bright: Int) {
        let (width, height) = (480, 270)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let image = XCUIScreen.main.screenshot().image.cgImage, let canvas = CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return (255, 255, 0) }
        canvas.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        var found = (color: 0, dark: 255, bright: 0)
        for at in stride(from: 0, to: pixels.count, by: 4) {
            let spot = pixels[at..<at + 3].map(Int.init)
            found = (max(found.color, spot.max()! - spot.min()!), min(found.dark, spot.min()!), max(found.bright, spot.max()!))
        }
        return found
    }

    /// Black also when everything else is light, and without any color.
    func testBlackAndWhite() {
        start("-mode", "light", "-color", "mono", "-tab", "settings")
        let color = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Always black'")).firstMatch
        XCTAssertTrue(color.waitForExistence(timeout: 20), "The settings don't say that it is always black")
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Light or dark'")).firstMatch.exists)
        press(.down, 3)
        picture("mono-settings")
        let seen = look()
        print("Black and white looks like \(seen)")
        XCTAssertLessThanOrEqual(seen.color, 6, "There is color in it")
        XCTAssertLessThanOrEqual(seen.dark, 3, "It isn't black")
        XCTAssertGreaterThanOrEqual(seen.bright, 250, "The chosen row isn't white")
        start("-mode", "light", "-color", "mono")
        XCTAssertTrue(app.buttons["Music"].waitForExistence(timeout: 30))
        press(.down, 2)
        picture("mono-home", after: 8)
        start("-mode", "light", "-color", "mono", "-tab", "library")
        XCTAssertTrue(app.buttons["Sign in"].waitForExistence(timeout: 20))
        picture("mono-library")
        press(.down, 2)
        // A white button, and the ring around it says that it is chosen.
        picture("mono-library-chosen")
    }

    func testReport() {
        start("-mode", "dark", "-tab", "settings")
        let bug = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Report a bug'")).firstMatch
        XCTAssertTrue(bug.waitForExistence(timeout: 20))
        for _ in 0..<40 where !bug.hasFocus { press(.down) }
        XCTAssertTrue(bug.hasFocus, "The remote doesn't get to Report a bug")
        press(.select)
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 10), "The page to report a bug doesn't open")
        picture("report")
        press(.menu)
        XCTAssertTrue(bug.waitForExistence(timeout: 10), "The page to report a bug doesn't close")
    }

    func testSignIn() {
        start("-mode", "dark", "-tab", "library")
        XCTAssertTrue(app.buttons["Sign in"].waitForExistence(timeout: 20))
        press(.down, 2)
        press(.select)
        let cancel = app.buttons["Cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 10), "The page to sign in doesn't open")
        picture("sign-in", after: 8)
        press(.menu)
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 5), "The page to sign in doesn't close")
        picture("sign-in-closed", after: 1)
    }

    func testSearch() {
        start("-mode", "dark", "-tab", "search")
        press(.down)
        picture("search-keyboard", after: 3)
        press(.select)
        press(.right, 3)
        press(.select)
        picture("search-results", after: 7)
    }

    /// The menu button leads out of the player, however deep someone is.
    private func leavePlayer() {
        let home = app.buttons["Music"]
        XCTAssertFalse(home.isHittable, "The player never opened")
        for _ in 0..<8 where !home.exists || !home.isHittable {
            press(.menu)
            Thread.sleep(forTimeInterval: 0.8)
        }
        XCTAssertTrue(home.exists && home.isHittable, "The player doesn't close")
    }

    func testVideo() {
        start("-mode", "dark", "-demo", "YES")
        picture("player", after: 14)
        press(.select)
        picture("player-controls")
        press(.up)
        picture("player-menus")
        for number in 1...4 {
            press(.select)
            picture("player-menu-\(number)", after: 0.6)
            press(.menu)
            press(.right)
        }
        press(.menu)
        picture("player-plain", after: 1)
        leavePlayer()
        picture("player-closed", after: 1)
    }

    func testVideoInfo() {
        start("-mode", "dark", "-demo", "YES")
        Thread.sleep(forTimeInterval: 12)
        press(.down)
        picture("player-info")
        press(.right)
        picture("player-chapters")
        press(.right)
        picture("player-more")
        press(.down)
        picture("player-more-card")
        // YouTube doesn't know this one, so it ends in words and not in the old picture.
        press(.select)
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 20), "The chosen video doesn't open")
        picture("player-more-chosen")
        leavePlayer()
    }

    func testLightPlayer() {
        start("-mode", "light", "-demo", "YES")
        Thread.sleep(forTimeInterval: 12)
        press(.down)
        press(.right, 2)
        picture("player-more-light")
        leavePlayer()
    }

    /// A long press offers the channel, and the menu button leads back to the same card.
    func testChannel() {
        start("-mode", "dark", "-hidesShorts", "YES")
        XCTAssertTrue(app.buttons["Music"].waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 8)
        goToVideo()
        picture("shorts-hidden")
        XCUIRemote.shared.press(.select, forDuration: 1.5)
        let channel = thing("Go to channel")
        XCTAssertTrue(channel.waitForExistence(timeout: 5), "A long press offers nothing")
        picture("long-press")
        // The second of two
        press(.down)
        press(.select)
        picture("channel-loading", after: 0.5)
        picture("channel", after: 6)
        press(.down, 2)
        picture("channel-further")
        XCTAssertFalse(app.buttons["Music"].isHittable, "The channel doesn't open")
        for _ in 0..<4 where !app.buttons["Music"].isHittable { press(.menu) }
        picture("channel-back", after: 1.5)
        XCTAssertTrue(app.buttons["Music"].exists, "The menu button leads out of the app")
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// The channels someone is subscribed to stand above the videos.
    func testChannels() {
        start("-mode", "dark", "-black", "YES", "-tab", "subscriptions", "-account", "YES")
        let channel = app.buttons["NASA"]
        XCTAssertTrue(channel.waitForExistence(timeout: 40), "There is no row of channels")
        picture("channels", after: 6)
        press(.down)
        press(.right)
        picture("channels-chosen")
        press(.select)
        picture("channels-open", after: 6)
        XCTAssertFalse(channel.isHittable, "The channel doesn't open")
        for _ in 0..<4 where !channel.isHittable { press(.menu) }
        XCTAssertTrue(channel.isHittable, "There is no way back to the channels")
    }

    func testLibrary() {
        start("-mode", "dark", "-tab", "library", "-account", "YES")
        let playlists = app.buttons["Playlists"]
        XCTAssertTrue(playlists.waitForExistence(timeout: 20), "The library has no playlists")
        press(.down)
        press(.right)
        press(.select)
        picture("library", after: 2)
        XCTAssertTrue(app.buttons["Watch later"].exists)
        XCTAssertTrue(app.buttons["Liked videos"].exists)
    }

    func testSponsorBlock() {
        start("-mode", "dark", "-tab", "settings", "-sponsorBlock", "YES")
        let kind = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Paid advertising'")).firstMatch
        XCTAssertTrue(kind.waitForExistence(timeout: 20), "There is nothing to choose for SponsorBlock")
        // A row with a menu doesn't say its words while it has the focus. But it is where they are.
        func isChosen() -> Bool { chosen.frame.insetBy(dx: -10, dy: -10).contains(CGPoint(x: kind.frame.midX, y: kind.frame.midY)) }
        var way: [String] = []
        for _ in 0..<20 where !isChosen() {
            press(.down)
            way.append("\(chosen.label) \(chosen.frame)")
        }
        picture("sponsorblock-chosen")
        XCTAssertTrue(isChosen(), "The remote doesn't get to the kinds at \(kind.frame). It went to: \(way.joined(separator: " | "))")
        press(.select)
        picture("sponsorblock")
    }

    func testFrench() {
        start("-mode", "dark", "-tab", "settings", "-AppleLanguages", "(fr)")
        let words = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Lire la vidéo suivante'")).firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 20), "The settings are not in French")
        picture("french")
    }

    /// A video YouTube refuses here has to end in words and a way out, not in a black screen.
    func testRefusedVideo() {
        start("-mode", "dark")
        XCTAssertTrue(app.buttons["Music"].waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 8)
        goToVideo()
        picture("video-card")
        press(.select)
        picture("video-opening", after: 0.3)
        let close = app.buttons["Close"]
        XCTAssertTrue(close.waitForExistence(timeout: 25), "There are no words and no way out")
        picture("video-after")
        press(.menu)
        XCTAssertTrue(close.waitForNonExistence(timeout: 5), "The words don't go away")
        picture("video-closed")
        XCTAssertEqual(app.state, .runningForeground)
    }
}
