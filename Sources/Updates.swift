// Looks whether there is a newer version of this app, and only of this one: the iPhone app
// has a list of its own. The answer comes from the releases of PinchyPlay-TV.

import Observation
import SwiftUI

@MainActor @Observable
final class Updates {
    static let shared = Updates()

    struct Version: Equatable {
        var number: String
        var news: String
    }

    enum State: Equatable {
        case unknown, asking, newest, failed
        case there(Version)
    }

    private(set) var state = State.unknown
    /// What the note is about, while there is one.
    private(set) var offer: Version?
    /// Look once a day, and say so when there is something new.
    var tells = UserDefaults.standard.object(forKey: "tellsUpdates") as? Bool ?? true {
        didSet { UserDefaults.standard.set(tells, forKey: "tellsUpdates") }
    }

    static let mine = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    nonisolated private static let releases = URL(string: "https://api.github.com/repos/TrapNewz/PinchyPlay-TV/releases?per_page=10")!

    var words: String {
        switch state {
        case .unknown: Self.mine
        case .asking: "…"
        case .newest: String(localized: "This is the newest")
        case .failed: String(localized: "No answer")
        case .there(let version): String(localized: "\(version.number) is there")
        }
    }

    func check() async {
        guard state != .asking else { return }
        state = .asking
        switch await Self.ask() {
        case nil: state = .failed
        case let answer?: state = Self.isNewer(answer) ? .there(answer) : .newest
        }
    }

    /// Each version is offered once. After that it can be found in the settings.
    func look() async {
        let saved = UserDefaults.standard
        let last = saved.double(forKey: "lookedForUpdates")
        let now = Date.now.timeIntervalSince1970
        // A clock that was set back must not stop it for good.
        guard tells, offer == nil, now - last > 86400 || last > now, let answer = await Self.ask() else { return }
        saved.set(now, forKey: "lookedForUpdates")
        guard tells, Self.isNewer(answer), saved.string(forKey: "offeredUpdate") != answer.number else { return }
        state = .there(answer)
        offer = answer
    }

    func wasShown() {
        guard let offer else { return }
        UserDefaults.standard.set(offer.number, forKey: "offeredUpdate")
        self.offer = nil
    }

    /// By numbers, so that 0.1.10 is newer than 0.1.9.
    private static func isNewer(_ version: Version) -> Bool { version.number.compare(mine, options: .numeric) == .orderedDescending }

    /// Without cookies and without anything kept, like everything else in the app.
    nonisolated private static func ask() async -> Version? {
        struct Release: Decodable {
            struct File: Decodable { var name: String }
            var tag_name: String
            var draft: Bool
            var body: String?
            var assets: [File]
        }
        let setup = URLSessionConfiguration.ephemeral
        setup.httpShouldSetCookies = false
        setup.urlCache = nil
        setup.timeoutIntervalForRequest = 15
        let session = URLSession(configuration: setup)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, reply) = try? await session.data(from: releases), (reply as? HTTPURLResponse)?.statusCode == 200,
              let all = try? JSONDecoder().decode([Release].self, from: data)
        else { return nil }
        // Only a version with the app in it, and never one that is not out yet.
        let ready = all.filter { !$0.draft && $0.tag_name.hasPrefix("v") && $0.assets.contains { $0.name.hasSuffix(".ipa") } }
        guard let newest = ready.max(by: { $0.tag_name.compare($1.tag_name, options: .numeric) == .orderedAscending }) else { return nil }
        // Only the lines about what is new. The rest of the page is about installing.
        let news = (newest.body ?? "").split(whereSeparator: \.isNewline).filter { $0.hasPrefix("- ") }.prefix(6)
        return Version(number: String(newest.tag_name.dropFirst()), news: news.joined(separator: "\n"))
    }
}
