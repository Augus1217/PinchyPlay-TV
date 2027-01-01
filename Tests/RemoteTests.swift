// Walks through the app with the buttons of the remote and takes pictures on the way.
// YouTube refuses videos to data centers, so the player shows Apple's test video here.

import XCTest

@MainActor
final class RemoteTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws { continueAfterFailure = true }

    private func start(_ arguments: String...) {
        // Xcode waits until nothing moves, and the crab never stops.
        var all = arguments.contains("-crabDances") ? arguments : arguments + ["-crabDances", "NO"]
        // Profiles stay between two starts, and each walk begins with only the first one.
        if let place = all.firstIndex(of: "-keepsProfiles") { all.remove(at: place) } else { all += ["-freshProfiles", "YES"] }
        app.launchArguments = all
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
        for _ in 0..<20 where !shorts.hasFocus { press(.down) }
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
        for _ in 0..<26 where !isChosen() {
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
        // YouTube's answer once came while the player was still coming up, and the app was gone.
        // Now it knows the answer already and is even quicker.
        for turn in 1...5 {
            Thread.sleep(forTimeInterval: 1)
            press(.select)
            XCTAssertTrue(close.waitForExistence(timeout: 25), "No words the \(turn). time")
            press(.menu)
            XCTAssertTrue(close.waitForNonExistence(timeout: 5), "The words don't go away the \(turn). time")
        }
        XCTAssertEqual(app.state, .runningForeground)
    }

    // MARK: Profiles

    private func button(_ start: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    /// Goes along a row, or down a page, until this button is chosen.
    private func go(to words: String, _ way: XCUIRemote.Button, back: XCUIRemote.Button? = nil, _ most: Int = 10) {
        let aim = button(words)
        XCTAssertTrue(aim.waitForExistence(timeout: 15), "There is no \(words)")
        var seen = [chosen.label]
        func move(_ way: XCUIRemote.Button) {
            press(way)
            seen.append(chosen.label)
        }
        for _ in 0..<most where !aim.hasFocus { move(way) }
        if let back { for _ in 0..<most * 2 where !aim.hasFocus { move(back) } }
        XCTAssertTrue(aim.hasFocus, "The remote doesn't get to \(words). It went to: \(seen.joined(separator: " | "))")
    }

    /// Home of a profile. The round button says whose it is.
    private func isHome(of name: String) {
        XCTAssertTrue(button("Change profile, \(name) is open").waitForExistence(timeout: 30), "It isn't the home of \(name)")
        Thread.sleep(forTimeInterval: 1.5)
    }

    /// With the round button on Home. The bar with the tabs is chosen before.
    private func change(to name: String) {
        press(.down)
        go(to: "Change profile", .right, back: .left, 4)
        press(.select)
        XCTAssertTrue(thing("Who's watching?").waitForExistence(timeout: 10), "Nobody asks who is watching")
        Thread.sleep(forTimeInterval: 1)
        go(to: name, .right, back: .left, 5)
        press(.select)
        isHome(of: name)
    }

    private func makeProfile() {
        press(.down)
        go(to: "New profile", .right)
        press(.select)
        XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 10), "The page for a new profile doesn't open")
        picture("profile-new")
        go(to: "Save", .down, back: .left, 5)
        press(.select)
        isHome(of: "Profile 2")
    }

    func testProfiles() {
        start("-mode", "dark", "-tab", "settings")
        XCTAssertTrue(app.buttons["Me"].waitForExistence(timeout: 20), "There is no first profile")
        picture("profiles-settings")
        makeProfile()
        picture("profile-home", after: 6)
        press(.down)
        go(to: "Change profile", .right, back: .left, 4)
        picture("profile-button")
        press(.select)
        XCTAssertTrue(thing("Who's watching?").waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1)
        picture("profiles-choose")
        XCTAssertTrue(app.buttons["Profile 2"].hasFocus, "It starts at \(chosen.label) and not at the open profile")
        // The menu button only closes it.
        press(.menu)
        XCTAssertTrue(thing("Who's watching?").waitForNonExistence(timeout: 5), "The menu button doesn't close it")
        isHome(of: "Profile 2")
        press(.up, 2)
        change(to: "Me")
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// What someone searches for there is gone, and what was there before is still there.
    func testAnonymous() {
        start("-mode", "dark", "-searches", "only mine")
        XCTAssertTrue(app.buttons["Music"].waitForExistence(timeout: 30))
        change(to: "Anonymous")
        XCTAssertTrue(thing("You are anonymous").waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Sign in"].exists, "Somebody could sign in there")
        picture("anonymous-home", after: 6)
        press(.right)
        XCTAssertFalse(app.buttons["only mine"].waitForExistence(timeout: 3), "It shows what another profile searched for")
        press(.down)
        press(.select)
        press(.right, 3)
        press(.select)
        Thread.sleep(forTimeInterval: 6)
        let words = app.searchFields.firstMatch.value as? String ?? ""
        picture("anonymous-search")
        for _ in 0..<6 where !chosen.label.contains("views") { press(.down) }
        press(.select)
        _ = app.buttons["Close"].waitForExistence(timeout: 25)
        press(.menu)
        press(.menu)
        start("-mode", "dark", "-keepsProfiles", "-tab", "settings", "-searches", "only mine")
        go(to: "Leave the anonymous profile", .down, 4)
        picture("anonymous-settings")
        XCTAssertFalse(app.buttons["Sign in"].exists)
        press(.select)
        isHome(of: "Me")
        press(.right)
        XCTAssertTrue(app.buttons["only mine"].waitForExistence(timeout: 10), "The old searches are gone")
        XCTAssertGreaterThan(words.count, 0, "Nothing was searched for")
        XCTAssertFalse(app.buttons[words].exists, "The search of the anonymous profile was kept")
        picture("anonymous-left")
    }

    /// Asks when it starts, and not when somebody comes back to it.
    func testAskAtStart() {
        start("-mode", "dark", "-tab", "settings")
        // A row with a menu doesn't say its words while it has the focus. But it is where they are.
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'When PinchyPlay starts'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "There is no choice for the start")
        func isChosen() -> Bool { chosen.frame.insetBy(dx: -10, dy: -10).contains(CGPoint(x: row.frame.midX, y: row.frame.midY)) }
        for _ in 0..<6 where !isChosen() { press(.down) }
        XCTAssertTrue(isChosen(), "The remote doesn't get to the choice for the start")
        press(.select)
        let ask = thing("Ask which profile")
        XCTAssertTrue(ask.waitForExistence(timeout: 5), "There is nothing to choose for the start")
        picture("start-menu", after: 1)
        // The other one is chosen, and this one is above it.
        press(.up)
        press(.select)
        press(.down)
        XCTAssertTrue(thing("Ask which profile").exists || row.label.contains("Ask which profile"), "It didn't take the choice, but says \(row.label)")
        picture("start-chosen")
        start("-mode", "dark", "-keepsProfiles")
        XCTAssertTrue(thing("Who's watching?").waitForExistence(timeout: 20), "It doesn't ask")
        XCTAssertFalse(app.buttons["Music"].exists, "Something is loaded before the answer")
        XCTAssertTrue(app.buttons["Me"].hasFocus, "It starts at \(chosen.label)")
        picture("start-asks")
        press(.right)
        press(.select)
        isHome(of: "Anonymous")
        XCUIRemote.shared.press(.home)
        Thread.sleep(forTimeInterval: 3)
        app.activate()
        isHome(of: "Anonymous")
        XCTAssertFalse(thing("Who's watching?").exists, "It asks although it was only left for a moment")
        // The last one also when that was the anonymous one, and empty again.
        start("-mode", "dark", "-keepsProfiles", "-profileStart", "last")
        isHome(of: "Anonymous")
        XCTAssertFalse(thing("Who's watching?").exists)
    }

    func testRemoveProfile() {
        start("-mode", "light", "-tab", "settings")
        XCTAssertTrue(app.buttons["Me"].waitForExistence(timeout: 20))
        makeProfile()
        start("-mode", "light", "-keepsProfiles", "-tab", "settings")
        press(.down)
        go(to: "Change this profile", .down, 3)
        press(.select)
        XCTAssertTrue(app.buttons["Remove"].waitForExistence(timeout: 10))
        press(.down, 2)
        go(to: "Remove", .right)
        picture("profile-change")
        press(.select)
        XCTAssertTrue(thing("Remove Profile 2?").waitForExistence(timeout: 5), "It doesn't ask first")
        picture("profile-remove", after: 1)
        XCTAssertEqual(chosen.label, "Cancel", "A second press by mistake would remove it")
        press(.right)
        XCTAssertEqual(chosen.label, "Remove")
        press(.select)
        isHome(of: "Me")
        press(.down)
        go(to: "Change profile", .right, back: .left, 4)
        press(.select)
        XCTAssertTrue(app.buttons["Anonymous"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Profile 2"].exists, "The profile is still there")
    }

    /// A video goes on in the corner. It ends, and its place stays with whoever watched it.
    func testProfileWithVideo() {
        start("-mode", "dark", "-demo", "YES", "-corner", "YES")
        // Home is behind the player from the start.
        for _ in 0..<60 where !app.buttons["Music"].exists || !app.buttons["Music"].isHittable { Thread.sleep(forTimeInterval: 1) }
        XCTAssertTrue(app.buttons["Music"].isHittable, "The video doesn't go to the corner")
        Thread.sleep(forTimeInterval: 2)
        // Its length and how far it was watched come before the title.
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS 'A video to look at the player with'")).firstMatch
        // Wherever the player left the focus
        press(.up, 4)
        change(to: "Anonymous")
        XCTAssertFalse(card.waitForExistence(timeout: 4), "It shows what another profile watched")
        picture("video-anonymous")
        change(to: "Me")
        XCTAssertTrue(card.waitForExistence(timeout: 10), "The place in the video is gone")
        picture("video-back", after: 2)
    }
}
