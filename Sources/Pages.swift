// The pages: Home, Search, everything of the account, channels and playlists.

import SwiftUI

/// A list from YouTube with something above it.
struct FeedPage<Top: View>: View {
    var list: ListModel
    /// Each video is followed by the ones behind it, as in a playlist.
    var isInOrder = false
    /// A card came onto the screen.
    var saw: (Item) -> Void = { _ in }
    var retry: () -> Void
    var more: () -> Void
    @ViewBuilder var top: Top
    @State private var watching = Watching.shared
    @Environment(\.palette) private var palette

    /// How many cards are next to each other.
    private static var columns: Int { 4 }

    /// Without Shorts, if someone doesn't want them. YouTube puts rows of Shorts and more
    /// between two or three videos: those wait for the others, so that no row has a hole.
    private var blocks: [Block] {
        var all: [Block] = []
        var waiting: [Item] = []
        // What came before the first full row. It belongs below that one.
        var held: [Block] = []
        func lay(_ count: Int) {
            guard count > 0 else { return }
            all.append(Block(title: nil, layout: .list, items: Array(waiting.prefix(count))))
            waiting.removeFirst(count)
        }
        func layRows() { lay(waiting.count - waiting.count % Self.columns) }
        for var block in list.feed.blocks {
            if watching.hidesShorts { block.items.removeAll { $0.kind == .short } }
            if block.items.isEmpty { continue }
            if block.layout == .list, block.title == nil {
                waiting += block.items
                if !held.isEmpty, waiting.count >= Self.columns {
                    lay(Self.columns)
                    all += held
                    held = []
                }
            } else {
                layRows()
                if all.isEmpty { held.append(block) } else { all.append(block) }
            }
        }
        // The last row waits for more, so that no card has to move when that comes.
        if list.feed.more == nil || list.hasStopped || !held.isEmpty { lay(waiting.count) } else { layRows() }
        all += held
        if all.isEmpty { lay(waiting.count) }
        return all
    }

    var body: some View {
        let blocks = blocks
        let last = Set(blocks.last?.items.suffix(8).map(\.id) ?? [])
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 56) {
                top
                // There is still something to see, but it is not new.
                if let problem = list.problem, !list.feed.isEmpty {
                    Text(said(problem)).font(.google(26)).foregroundStyle(palette[.onSurfaceVariant])
                }
                ForEach(Array(blocks.enumerated()), id: \.element.items.first?.id) { _, block in
                    VStack(alignment: .leading, spacing: 28) {
                        if let title = block.title { Heading(words: title) }
                        if block.layout == .shelf { Shelf(items: block.items, saw: saw) } else { grid(block.items, last) }
                    }
                }
                if let problem = list.problem {
                    Trouble(words: problem, retry: retry)
                } else if list.isLoading {
                    ProgressView().scaleEffect(1.6)
                        .frame(maxWidth: .infinity, minHeight: list.feed.isEmpty ? 400 : 120)
                        // Something has to be chosen while a page has nothing else yet.
                        .focusable(list.feed.isEmpty)
                } else if list.hasStopped {
                    Trouble(words: "The next part didn't come.", retry: more)
                } else if let next = list.feed.more {
                    // Asks by itself, also when a part had nothing in it that is shown.
                    ProgressView().scaleEffect(1.6).frame(maxWidth: .infinity, minHeight: 120).id(next).onAppear(perform: more)
                } else if blocks.isEmpty, !list.feed.isEmpty {
                    Text("There are only Shorts here, and they are hidden.")
                        .font(.google(30))
                        .foregroundStyle(palette[.onSurfaceVariant])
                        .frame(maxWidth: .infinity, minHeight: 260)
                        // Without anything to choose the remote would only lead out of the app.
                        .focusable()
                }
            }
            .padding(.bottom, 60)
        }
        .scrollClipDisabled()
        .background { palette[.surface].ignoresSafeArea() }
    }

    /// The whole list and not only this part of it: YouTube puts Shorts in between.
    private func rest(after item: Item) -> [Item] {
        guard isInOrder else { return [] }
        let all = list.feed.blocks.filter { $0.layout == .list }.flatMap(\.items).filter { !Watching.shared.hidesShorts || $0.kind != .short }
        return Array(all.drop { $0.id != item.id }.dropFirst())
    }

    private func grid(_ items: [Item], _ last: Set<String>) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(Size.card), spacing: Size.gap, alignment: .top), count: Self.columns), alignment: .leading, spacing: 56) {
            ForEach(items) { item in
                Card(item: item, rest: rest(after: item))
                    // The next part is asked for before anyone gets to the end.
                    .onAppear {
                        saw(item)
                        if last.contains(item.id) { more() }
                    }
            }
        }
        .focusSection()
    }
}

struct Heading: View {
    var words: String
    @Environment(\.palette) private var palette

    var body: some View {
        Text(said(words)).font(.google(36, .bold)).foregroundStyle(palette[.onSurface]).accessibilityAddTraits(.isHeader)
    }
}

/// Cards in one row.
struct Shelf: View {
    var items: [Item]
    var saw: (Item) -> Void = { _ in }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: Size.gap) { ForEach(items) { item in Card(item: item).onAppear { saw(item) } } }.padding(.vertical, 16)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .focusSection()
    }
}

struct Trouble: View {
    var words: String
    var retry: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 30) {
            Text(said(words)).font(.google(30)).foregroundStyle(palette[.onSurfaceVariant]).multilineTextAlignment(.center)
            Button("Try again", action: retry).buttonStyle(Pill())
        }
        .frame(maxWidth: .infinity, minHeight: 260)
        .focusSection()
    }
}

// MARK: Home

/// Next to the name. It rests while a video or another page lies over it.
private struct DancingCrab: View {
    @State private var stage = Stage.shared
    @State private var cinema = Cinema.shared
    @AppStorage("crabDances") private var dances = true
    @Environment(\.scenePhase) private var phase

    private var isPaused: Bool {
        phase != .active || stage.tab != .home || !(stage.paths[.home] ?? []).isEmpty || cinema.isOpen || stage.isSigningIn || stage.report != nil || stage.isCovered
    }

    var body: some View {
        if dances, !Motion.isOff {
            CrabDance(size: 96, isPaused: isPaused).frame(width: 96, height: 96).accessibilityHidden(true)
        } else {
            Image("Crab").resizable().scaledToFit().frame(width: 96, height: 96).accessibilityHidden(true)
        }
    }
}

struct HomePage: View {
    @State private var store = HomeStore.shared
    @State private var account = Account.shared
    @State private var places = Places.shared
    @State private var watching = Watching.shared
    @State private var profiles = Profiles.shared
    @Environment(\.palette) private var palette

    /// The Apple TV slept while a video was open. Then the list waits until that is closed.
    private static var isOverdue = false

    static func refreshIfOverdue() { if isOverdue { refreshIfOld() } }

    /// Yesterday's recommendations are of no use.
    static func refreshIfOld() {
        let store = HomeStore.shared
        guard store.asked != .distantPast, store.list.problem != nil || -store.asked.timeIntervalSinceNow > 3600 else { return }
        guard !Cinema.shared.isOpen else { return isOverdue = true }
        isOverdue = false
        store.load(keeps: true)
        Places.shared.askYouTube()
        Task {
            // The internet can come back a moment after the Apple TV.
            await store.list.wait()
            guard store.list.problem != nil else { return }
            try? await Task.sleep(for: .seconds(5))
            if store.list.problem != nil { store.load(keeps: true) }
        }
    }

    var body: some View {
        FeedPage(list: store.list, saw: { store.saw($0) }, retry: { store.load(keeps: !store.list.feed.isEmpty) }, more: { store.more() }) {
            HStack(spacing: 24) {
                DancingCrab()
                Text("PinchyPlay").font(.google(46, .bold)).foregroundStyle(palette[.onSurface])
                Spacer()
                if !account.isSignedIn, !profiles.current.isAnonymous { Button("Sign in") { Stage.shared.isSigningIn = true }.buttonStyle(Pill(isOn: true)) }
                if profiles.areSeen { OpenProfile() }
            }
            .focusSection()
            if profiles.current.isAnonymous { AnonymousCard() }
            let unfinished = places.unfinished.filter { !watching.hidesShorts || $0.kind != .short }
            if !unfinished.isEmpty {
                VStack(alignment: .leading, spacing: 28) {
                    Heading(words: "Continue watching")
                    Shelf(items: unfinished)
                }
            }
            Pills {
                if store.hasOwn { topic("For you", nil) }
                ForEach(HomeStore.topics, id: \.self) { topic($0, $0) }
            }
        }
        .task {
            store.begin()
            places.askYouTube()
        }
        .onChange(of: account.isSignedIn) {
            store.open(nil)
            store.load()
            places.askYouTube()
        }
    }

    private func topic(_ words: String, _ topic: String?) -> some View {
        Button(said(words)) { store.choose(topic) }.buttonStyle(Pill(isOn: store.topic == topic))
    }
}

// MARK: Search

struct SearchPage: View {
    @State private var list = ListModel()
    @State private var words = ""
    @State private var asked = ""
    @State private var suggestions: [String] = []
    /// The last ones of this profile, on this Apple TV only.
    @State private var searches = Searches.shared

    var body: some View {
        FeedPage(list: list, retry: { search(asked) }, more: { list.more(kind: "searchmore") }) {
            let proposals = words.isEmpty ? searches.all : suggestions
            if !proposals.isEmpty {
                Pills {
                    ForEach(proposals, id: \.self) { proposal in
                        Button(proposal) {
                            // They stay, or the chosen button would go away.
                            suggestions = proposals
                            words = proposal
                            search(proposal)
                        }
                        .buttonStyle(Pill())
                    }
                }
            }
        }
        .searchable(text: $words, prompt: "Search YouTube")
        .onSubmit(of: .search) { search(words) }
        .task(id: words) {
            guard !words.isEmpty else {
                (suggestions, asked) = ([], "")
                return list.clear()
            }
            // Wait for a short pause between two letters.
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let words = words
            // One of the proposals was pressed: they stay, or the chosen button would go away.
            guard words != asked else { return }
            // Slow suggestions must not hold up the search.
            async let new = YouTube.shared.suggestions(for: words)
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            search(words)
            let found = await new
            if !Task.isCancelled, !found.isEmpty { suggestions = found }
        }
        // Only what someone found something with is worth keeping.
        .onChange(of: Cinema.shared.isOpen) { _, isOpen in if isOpen, Stage.shared.tab == .search { remember(asked) } }
        .onChange(of: Stage.shared.paths[.search]?.count ?? 0) { old, new in if new > old { remember(asked) } }
    }

    private func search(_ query: String) {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, query != asked || list.problem != nil else { return }
        asked = query
        list.load { try await YouTube.shared.search(query) }
    }

    private func remember(_ query: String) {
        if !query.isEmpty { searches.add(query) }
    }
}

// MARK: Pages of the account

/// Subscriptions, history or the channels someone subscribed to.
struct MinePage: View {
    /// What there is to choose from, with the names of the pages in the core.
    var pages: [(id: String, name: String)]
    var title: String
    @State private var page: String
    @State private var list = ListModel()
    @State private var account = Account.shared
    /// What the list shows, and since when. Coming back to a tab must not lose the place.
    @State private var shown = ""
    @State private var since = Date.distantPast

    init(title: String, pages: [(id: String, name: String)]) {
        (self.title, self.pages) = (title, pages)
        _page = State(initialValue: pages[0].id)
    }

    @Environment(\.scenePhase) private var phase

    @AppStorage("newestFirst") private var newestFirst = true

    private var wish: String { "\(account.round) \(page) \(page == "subscriptions" && newestFirst)" }

    var body: some View {
        FeedPage(
            list: list, isInOrder: Item.isPrivate(page), retry: { load() },
            more: { [page] in list.more(kind: "minemore", account: true) { page == "playlists" ? $0.playlists : $0 } }
        ) {
            Heading(words: title)
            if !account.isSignedIn {
                SignInCard()
            } else if pages.count == 1 {
                ChannelRow()
            } else {
                Pills {
                    ForEach(pages, id: \.id) { one in
                        Button(said(one.name)) {
                            // A second press looks for something new.
                            if page == one.id { load(keeps: true) } else { page = one.id }
                        }
                        .buttonStyle(Pill(isOn: page == one.id))
                    }
                }
            }
        }
        // Also when the Apple TV wakes up with this page open.
        .task(id: "\(wish) \(phase == .active)") {
            guard account.isSignedIn else {
                shown = ""
                return list.clear()
            }
            let isSame = wish == shown
            guard !isSame || list.feed.isEmpty || list.problem != nil || -since.timeIntervalSinceNow > 3600 else { return }
            load(keeps: isSame)
            guard isSame else { return }
            // The internet can come back a moment after the Apple TV.
            await list.wait()
            guard list.problem != nil, !Task.isCancelled else { return }
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled, list.problem != nil { load(keeps: true) }
        }
    }

    private func load(keeps: Bool = false) {
        (shown, since) = (wish, Date())
        if page == "subscriptions" { Subscribed.shared.load(again: keeps) }
        let session = Account.shared.session
        list.load(keeps: keeps) { [page] in
            let key = try await session.key()
            switch page {
            case "playlists": return try await YouTube.shared.playlists(key: key)
            case _ where Item.isPrivate(page): return try await YouTube.shared.ownPlaylist(page, key: key)
            default: return try await YouTube.shared.mine(page, key: key)
            }
        }
    }
}

/// The channels someone subscribed to, with their pictures.
private struct ChannelRow: View {
    @State private var subscribed = Subscribed.shared

    var body: some View {
        // The task needs something to belong to, also before there are channels.
        VStack(spacing: 0) {
            if !subscribed.channels.isEmpty {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 30) { ForEach(subscribed.channels, id: \.self) { SmallChannel(channel: $0) } }
                        .padding(.vertical, 20)
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
                .focusSection()
            } else if subscribed.isLoading {
                // Keeps the place, or the videos below would jump under the remote.
                Color.clear.frame(height: 232)
            }
        }
        .task { subscribed.load() }
    }
}

struct ChannelPage: View {
    var channel: Channel
    @State private var list = ListModel()
    @State private var account = Account.shared
    /// Nothing until YouTube has told.
    @State private var isSubscribed: Bool?
    @Environment(\.palette) private var palette

    var body: some View {
        FeedPage(list: list, retry: { load() }, more: { list.more(kind: "browsemore") { [channel] in $0.named(channel) } }) {
            HStack(spacing: 36) {
                Avatar(channel: channel, size: 150)
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 14) {
                        Text(channel.name).font(.google(46, .bold)).foregroundStyle(palette[.onSurface])
                        if channel.verified {
                            Image(systemName: "checkmark.seal.fill").font(.system(size: 32)).foregroundStyle(palette[.primary]).accessibilityLabel("Verified")
                        }
                    }
                    if let about = list.feed.about, !about.isEmpty {
                        Text(about.joined(separator: " · ")).font(.google(27)).foregroundStyle(palette[.onSurfaceVariant])
                    }
                    if account.isSignedIn, let isSubscribed {
                        Button { subscribe(!isSubscribed) } label: {
                            Label(isSubscribed ? "Subscribed" : "Subscribe", systemImage: isSubscribed ? "checkmark" : "plus")
                        }
                        .buttonStyle(Pill(isOn: isSubscribed))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .focusSection()
        }
        .task { if list.feed.isEmpty { load() } }
        .task(id: account.isSignedIn) { await learn() }
        // The player over this page changed it.
        .onChange(of: channel.id.flatMap { Subscribed.shared.told[$0] }) { _, new in if let new { isSubscribed = new } }
    }

    private func learn() async {
        isSubscribed = nil
        guard account.isSignedIn, let id = channel.id, let key = try? await account.session.key() else { return }
        let found = await YouTube.shared.standing(nil, channel: id, key: key)
        // No answer doesn't mean no.
        if let found, !Task.isCancelled { withAnimation(Motion.effect) { isSubscribed = found.subscribed ?? false } }
    }

    private func subscribe(_ on: Bool) {
        guard let id = channel.id else { return }
        let before = isSubscribed
        isSubscribed = on
        let session = account.session
        Task {
            do {
                try await YouTube.shared.subscribe(to: id, on, key: session.key())
                guard session === account.session else { return }
                Subscribed.shared.changed(channel, isSubscribed: on)
            } catch {
                isSubscribed = before
            }
        }
    }

    private func load() {
        guard let id = channel.id else { return }
        list.load { [channel] in try await YouTube.shared.channel(id).named(channel) }
    }
}

struct PlaylistPage: View {
    var item: Item
    @State private var list = ListModel()
    @Environment(\.palette) private var palette

    var body: some View {
        FeedPage(list: list, isInOrder: true, retry: { load() }, more: { list.morePlaylist() }) {
            VStack(alignment: .leading, spacing: 10) {
                Text(item.title).font(.google(46, .bold)).foregroundStyle(palette[.onSurface]).lineLimit(2)
                Text(about.joined(separator: " · "))
                    .font(.google(27))
                    .foregroundStyle(palette[.onSurfaceVariant])
            }
        }
        .task { if list.feed.isEmpty { load() } }
    }

    /// The page itself knows more than the card did.
    private var about: [String] {
        let name = [item.channel?.name].compactMap { $0 }
        if let about = list.feed.about, !about.isEmpty { return name + about }
        return name + [item.length].compactMap { $0 }
    }

    private func load() { list.load(playlist: item.id) }
}
