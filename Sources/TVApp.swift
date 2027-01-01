// PinchyPlay for Apple TV. The Rust core, the account and the loading are the iPhone app's
// (in the folder `shared`, see project.yml), the screens are made for a remote.

import AVFoundation
import SwiftUI

@main
struct RustTubeTV: App {
    init() {
        #if DEBUG
        // Before anything asks for a profile.
        Trying.clean()
        #endif
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    }

    var body: some Scene {
        WindowGroup { Entrance().themed() }
    }
}

/// Where someone is: the tab and the pages opened in it.
@MainActor @Observable
final class Stage {
    static let shared = Stage()

    enum Tab: String { case home, search, subscriptions, library, settings }

    enum Page: Hashable {
        case channel(Channel)
        case playlist(Item)
    }

    var tab = Tab.home
    var paths: [Tab: [Page]] = [:]
    var isSigningIn = false
    /// The page that leads to GitHub on a phone.
    var report: ReportPage.Kind?
    /// "Who's watching?", asked for with the button on Home.
    var isChoosing = false
    /// The profile that is made or changed.
    var edited: ProfilePage.Edited?
    /// One of the two lies over everything.
    var isCovered: Bool { isChoosing || edited != nil }

    /// Another profile starts at the start, and not on a page the last one had open.
    func leaveProfile() {
        (tab, paths) = (.home, [:])
        (isSigningIn, report, isChoosing, edited) = (false, nil, false, nil)
    }

    func path(_ tab: Tab) -> Binding<[Page]> {
        Binding(get: { self.paths[tab] ?? [] }, set: { self.paths[tab] = $0 })
    }

    /// The channel whose page someone is on.
    var channel: Channel? {
        if case .channel(let channel) = paths[tab]?.last { channel } else { nil }
    }

    func show(_ page: Page) {
        // Behind the player nobody would see it.
        Cinema.shared.isOpen = false
        // The same channel can come with more or less about it.
        if case .channel(let new) = page, let channel, let id = new.id, id == channel.id { return }
        guard paths[tab]?.last != page else { return }
        paths[tab, default: []].append(page)
    }

    /// Opens whatever a card stands for. `rest` plays after it.
    func open(_ item: Item, then rest: [Item] = []) {
        switch item.kind {
        case .video, .short: Cinema.shared.open(item, then: rest)
        case .playlist: show(.playlist(item))
        case .channel: show(.channel(item.channel.flatMap { $0.id == nil ? nil : $0 } ?? Channel(name: item.title, id: item.id, avatar: item.thumbnail, verified: false)))
        }
    }
}

/// The colors, for a screen and for everything that opens over it.
private struct Themed: ViewModifier {
    @State private var theme = ThemeStore.shared
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let palette = theme.isDark(on: scheme) ? theme.dark : theme.light
        content
            .environment(\.palette, palette)
            .tint(palette[.primary])
            .preferredColorScheme(theme.wished)
    }
}

extension View {
    func themed() -> some View { modifier(Themed()) }
}

/// Asks who is watching, if someone wants that, and shows the app for one profile. With another
/// profile everything is built anew, so that no page keeps what the last one had on it.
private struct Entrance: View {
    @State private var profiles = Profiles.shared
    @State private var stage = Stage.shared
    @Environment(\.palette) private var palette

    var body: some View {
        ZStack {
            palette[.surface].ignoresSafeArea()
            if profiles.isAsking {
                ProfileChooser()
            } else if profiles.isChanging {
                ProgressView().scaleEffect(1.6)
            } else {
                Main().id(profiles.round)
            }
        }
        // Here and not on the pages: these stay while the app is built anew.
        .fullScreenCover(isPresented: $stage.isChoosing) { ProfileChooser().themed() }
        .fullScreenCover(item: $stage.edited) { ProfilePage($0).themed() }
    }
}

private struct Main: View {
    @State private var stage = Stage.shared
    @State private var cinema = Cinema.shared
    @State private var account = Account.shared
    @State private var updates = Updates.shared
    /// Another page covers this one, or is still on its way out.
    @State private var isCovered = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TabView(selection: $stage.tab) {
            Tab("Home", systemImage: "house.fill", value: Stage.Tab.home) { Pages(tab: .home) { HomePage() } }
            Tab("Search", systemImage: "magnifyingglass", value: Stage.Tab.search) { Pages(tab: .search) { SearchPage() } }
            Tab("Subscriptions", systemImage: "play.square.stack.fill", value: Stage.Tab.subscriptions) {
                Pages(tab: .subscriptions) { MinePage(title: "Subscriptions", pages: [("subscriptions", "Subscriptions")]) }
            }
            Tab("Library", systemImage: "clock.arrow.circlepath", value: Stage.Tab.library) {
                Pages(tab: .library) { MinePage(
                    title: "Library",
                    pages: [
                        ("history", "History"), ("playlists", "Playlists"), ("WL", "Watch later"), ("LL", "Liked videos"),
                        ("channels", "Subscribed channels"),
                    ]
                ) }
            }
            Tab("Settings", systemImage: "gearshape.fill", value: Stage.Tab.settings) { Pages(tab: .settings) { SettingsPage() } }
        }
        .fullScreenCover(isPresented: $cinema.isOpen, onDismiss: closed) { CinemaPage().themed() }
        .fullScreenCover(isPresented: $stage.isSigningIn, onDismiss: {
            account.stopSigningIn()
            isCovered = false
        }) { SignInPage().themed() }
        .fullScreenCover(item: $stage.report, onDismiss: { isCovered = false }) { ReportPage(kind: $0).themed() }
        .onChange(of: account.isSignedIn) { _, isIn in if isIn { stage.isSigningIn = false } }
        .onChange(of: cinema.isOpen || stage.isSigningIn || stage.report != nil) { _, isOver in if isOver { isCovered = true } }
        // What is open can belong to the account that is gone.
        .onChange(of: account.round) {
            stage.paths = [:]
            cinema.accountChanged()
        }
        // Never over a video: it waits until that is closed.
        .alert(
            "PinchyPlay TV \(updates.offer?.number ?? "") is here",
            isPresented: Binding(get: { updates.offer != nil && !isCovered && !stage.isCovered }, set: { if !$0 { updates.wasShown() } })
        ) {
            Button("OK") {}
            Button("Don't tell me about updates") { updates.tells = false }
        } message: {
            Text("\(updates.offer?.news ?? "")\n\ngithub.com/TrapNewz/PinchyPlay-TV")
        }
        .task(id: phase) {
            guard phase == .active else { return }
            // The first page comes first.
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { await updates.look() }
        }
        .onChange(of: phase) {
            // An Apple TV is hardly ever turned off, so the app can be open for days.
            if phase == .active { HomePage.refreshIfOld() } else if phase == .background { cinema.rest() }
        }
        #if DEBUG
        .onAppear { Trying.start() }
        #endif
    }

    private func closed() {
        cinema.wasClosed()
        // The next one can be open already.
        isCovered = cinema.isOpen || stage.isSigningIn || stage.report != nil
        HomePage.refreshIfOverdue()
    }
}

/// One tab with the pages opened in it.
private struct Pages<Start: View>: View {
    var tab: Stage.Tab
    @ViewBuilder var start: Start

    var body: some View {
        NavigationStack(path: Stage.shared.path(tab)) {
            start.navigationDestination(for: Stage.Page.self) { page in
                switch page {
                case .channel(let channel): ChannelPage(channel: channel)
                case .playlist(let item): PlaylistPage(item: item)
                }
            }
        }
    }
}

#if DEBUG
/// Lets a test open any page. Not part of the app people get.
enum Trying {
    /// `-freshProfiles YES`: only the first profile, without what earlier tests left in it.
    static func clean() {
        let saved = UserDefaults.standard
        guard saved.bool(forKey: "freshProfiles") else { return }
        for key in ["profiles", "profile", "profileBefore", "profileStart", "showsProfiles"] { saved.removeObject(forKey: key) }
        _ = Keychain.write(Data(), "Profiles")
        Drawer(id: Profile.first).empty()
        try? FileManager.default.removeItem(at: URL.own.appending(path: "profiles"))
    }

    @MainActor private static var hasStarted = false

    /// Once. With another profile the pages are built anew, and that is no start.
    @MainActor
    static func start() {
        guard !hasStarted else { return }
        hasStarted = true
        let wish = UserDefaults.standard
        if let tab = wish.string(forKey: "tab").flatMap(Stage.Tab.init) { Stage.shared.tab = tab }
        if wish.bool(forKey: "account") { Subscribed.shared.showDemo() }
        guard wish.bool(forKey: "demo") else { return }
        Cinema.shared.openDemo()
        // Places count from the 16th second on.
        guard wish.bool(forKey: "corner") else { return }
        Task {
            try? await Task.sleep(for: .seconds(22))
            Cinema.shared.goToCorner()
        }
    }
}
#endif
