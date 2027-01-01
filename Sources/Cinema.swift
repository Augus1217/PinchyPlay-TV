// Plays videos on the television, with Apple's own player: it knows the remote, the time
// line and everything else people are used to from an Apple TV.

import AVKit
import Combine
import Observation
import SwiftUI

@MainActor @Observable
final class Cinema: NSObject, AVPlayerViewControllerDelegate {
    static let shared = Cinema()

    private(set) var item: Item?
    private(set) var page: Watch?
    private(set) var problem: String?
    /// The problem is that YouTube takes the app for a bot.
    @ObservationIgnored private var isRefused = false
    /// Nothing to see yet.
    private(set) var isWaiting = false
    var isOpen = false

    @ObservationIgnored let screen = AVPlayerViewController()
    @ObservationIgnored private let player = AVPlayer()
    @ObservationIgnored private let words = CaptionLabel()
    /// Where the captions end, above the lower edge.
    @ObservationIgnored private var floor: NSLayoutConstraint?
    @ObservationIgnored private var hasControls = false
    /// One of the tabs below the time line is open. tvOS doesn't say so, but then something
    /// small is chosen and not the whole picture.
    @ObservationIgnored private var hasTabs = false

    /// What YouTube suggests after this one. The old list stays until the new one is there.
    private(set) var suggestions: [Item] = []
    private(set) var queue: [Item] = []
    @ObservationIgnored private var seconds = 0.0
    /// Where it is jumping to. Until it is there the player still tells the old time.
    @ObservationIgnored private var aim: (from: Double, to: Double)?
    @ObservationIgnored private var length = 0.0
    @ObservationIgnored private var isLive = false
    @ObservationIgnored private var hasEnded = false
    /// Where the video should be once it is there, or nothing.
    @ObservationIgnored private var startAt: Double?
    /// To the second, because someone was watching right there. Otherwise a bit earlier is nice.
    @ObservationIgnored private var isExact = false
    /// Someone paused it, so it must not start by itself after loading again.
    @ObservationIgnored private var staysPaused = false
    /// The app stops a video itself for a moment, see `takeOver`.
    @ObservationIgnored private var isFreezing = false
    @ObservationIgnored private var opened = Date()
    /// When the video was asked for last. That is also when the player came onto the screen.
    @ObservationIgnored private var began = Date.distantPast
    @ObservationIgnored private var limit: Int?
    /// Chosen for this video, and not only the limit from the settings.
    @ObservationIgnored private var isByHand = false
    @ObservationIgnored private let sharpness = Sharpness()
    /// Nothing but that height is loaded, see `insist`.
    @ObservationIgnored private var insists = false
    @ObservationIgnored private var speed: Float = 1

    @ObservationIgnored private var loaded: Loaded?
    @ObservationIgnored private var playlists: Playlists?
    @ObservationIgnored private var ways: [Way] = []
    /// Fresh addresses, asked for because the server refused the old ones, and when that was.
    @ObservationIgnored private var renewing: (task: Task<Loaded, Error>, since: Date)?
    /// Brings a video back that broke off.
    @ObservationIgnored private var repairing: Task<Void, Never>?
    @ObservationIgnored private var recovery = Recovery()
    @ObservationIgnored private let awake = Awake()
    /// The item in the player got as far as playing.
    @ObservationIgnored private var wasReady = false
    @ObservationIgnored private var opening: Task<Void, Never>?
    @ObservationIgnored private var watching: Set<AnyCancellable> = []
    @ObservationIgnored private var watchingItem: Set<AnyCancellable> = []

    @ObservationIgnored private var captions: [Caption] = []
    @ObservationIgnored private var caption: Caption?
    @ObservationIgnored private var lines: [Line] = []
    /// The ones from the settings were shown once, or someone chose others.
    @ObservationIgnored private var hasChosenCaption = false
    @ObservationIgnored private var standing: Standing?
    @ObservationIgnored private var asking: Task<HistoryAddresses?, Never>?
    @ObservationIgnored private var history: History?
    @ObservationIgnored private var savedAt = 0.0
    /// The video goes on in the corner of the television.
    @ObservationIgnored private var isInCorner = false
    @ObservationIgnored private var offersNext = false
    /// What played since the player was opened, so that two videos don't take turns.
    @ObservationIgnored private var played: Set<String> = []
    /// The part of SponsorBlock that has a button at the moment.
    @ObservationIgnored private var shownOffer: Sponsor.Offer?

    /// The ways to play one video, best first. If one fails, the next is tried.
    private enum Way {
        /// Our own playlist from YouTube's single streams.
        case streams
        /// A playlist YouTube made, or one file with sound and a small picture.
        case address(URL)
    }

    /// What the account's history needs to know, see `report` in request.rs.
    private struct History {
        var addresses: HistoryAddresses
        var play: String
        var from: Double
        var last = Date()
    }

    private override init() {
        super.init()
        screen.player = player
        sharpness.missed = { [weak self] in self?.insist() }
        screen.delegate = self
        // The television may change to the pictures per second of the video, if that is
        // turned on in the settings of the Apple TV.
        screen.appliesPreferredDisplayCriteriaAutomatically = true
        screen.loadViewIfNeeded()
        if let area = screen.contentOverlayView {
            area.addSubview(words)
            let floor = words.bottomAnchor.constraint(equalTo: area.bottomAnchor, constant: Self.low)
            self.floor = floor
            NSLayoutConstraint.activate([
                floor,
                words.centerXAnchor.constraint(equalTo: area.centerXAnchor),
                words.widthAnchor.constraint(lessThanOrEqualTo: area.widthAnchor, multiplier: 0.72),
            ])
        }
        // Left to itself it would take the language of the Apple TV, and so a dub.
        player.appliesMediaSelectionCriteriaAutomatically = false
        NotificationCenter.default.publisher(for: AVPlayer.rateDidChangeNotification, object: player)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] message in
                guard let self else { return }
                // Also while it is still loading
                if player.rate > 0 {
                    (staysPaused, isFreezing) = (false, false)
                    return
                }
                if isFreezing { return isFreezing = false }
                guard player.currentItem?.status == .readyToPlay else { return }
                let reason = message.userInfo?[AVPlayer.rateDidChangeReasonKey] as? AVPlayer.RateDidChangeReason
                guard reason == .setRateCalled || reason == .appBackgrounded else { return }
                staysPaused = true
                // YouTube hears at once where it was, for going on with the phone.
                report(isLast: true)
            }
            .store(in: &watching)
        NotificationCenter.default.publisher(for: UIFocusSystem.didUpdateNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] message in
                guard let self, isOpen, let change = message.userInfo?[UIFocusSystem.focusUpdateContextUserInfoKey] as? UIFocusUpdateContext else { return }
                // The buttons for skipping are small, too, but don't cover the captions.
                hasTabs = screen.contextualActions.isEmpty && (change.nextFocusedItem.map { $0.frame.width < self.screen.view.bounds.width * 0.9 } ?? false)
                placeCaptions()
            }
            .store(in: &watching)
        screen.publisher(for: \.isReadyForDisplay).receive(on: DispatchQueue.main).sink { [weak self] isReady in
            guard let self, isReady, isWaiting else { return }
            withAnimation(Motion.effect) { self.isWaiting = false }
        }.store(in: &watching)
        Sponsor.shared.seek = { [weak self] time in
            guard let self, !isLive else { return }
            let end = length > 1 ? min(time, length - 0.5) : time
            head(for: end)
            player.seek(to: CMTime(seconds: end, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        }
        player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 5), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.passed(time.seconds) }
        }
    }

    // MARK: Opening and closing

    func open(_ new: Item, then rest: [Item] = [], fromStart: Bool = false) { open(new, then: rest, fromStart: fromStart, inCorner: false) }

    private func open(_ new: Item, then rest: [Item], fromStart: Bool, inCorner: Bool) {
        // Without a video the corner would close.
        leave(keepsPicture: inCorner)
        opened = Date()
        item = new
        played.insert(new.id)
        queue = rest
        startAt = fromStart ? nil : Places.shared.start(of: new)
        let height = new.kind == .short ? Watching.shared.shortsHeight : Watching.shared.height
        (limit, isByHand, insists) = (height > 0 ? height : nil, false, false)
        // In the corner the next one starts there, too.
        if !inCorner { isOpen = true }
        describe()
        makeMenus()
        askAccount(new.id, follows: !fromStart)
        Sponsor.shared.open(new.live ? nil : new.id)
        load(new)
        Task {
            guard let address = new.thumbnail, let picture = await Pictures.shared.picture(address, width: 640) else { return }
            guard item?.id == new.id else { return }
            ThemeStore.shared.follow(picture)
            describe(picture)
        }
    }

    func retry() {
        guard let item else { return }
        if startAt == nil, seconds > 0, !isLive { (startAt, isExact) = (seconds, true) }
        staysPaused = false
        stopRepairing()
        recovery = Recovery()
        let isRefused = self.isRefused
        Task {
            // As someone else, because the video servers would only refuse the same visitor again.
            // Not after a refusal as a bot: that would only be a way around it.
            let isResting = await YouTube.shared.isResting
            if !isRefused, !isResting { await YouTube.shared.changeVisitor() }
            await YouTube.shared.askAgain()
            if self.item?.id == item.id { load(item) }
        }
    }

    /// The screen is gone. In the corner the video goes on.
    func wasClosed() {
        guard !isInCorner, !isOpen else { return }
        leave()
        (item, queue, suggestions, played) = (nil, [], [], [])
        screen.customInfoViewControllers = []
        // Another video can be opened at once, and must keep its sound.
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            guard item == nil else { return }
            Task.detached(priority: .utility) { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        }
    }

    /// Another profile is opened, also while a video is in the corner. Its place and the last report
    /// still belong to the old one.
    func leaveProfile() {
        (isOpen, isInCorner) = (false, false)
        wasClosed()
    }

    private func leave(keepsPicture: Bool = false) {
        rest()
        awake.letGo()
        opening?.cancel()
        stopRepairing()
        watchingItem = []
        sharpness.stop()
        if !keepsPicture { player.replaceCurrentItem(with: nil) }
        (page, problem, isWaiting) = (nil, nil, false)
        (seconds, length, startAt, isLive, hasEnded, savedAt) = (0, 0, nil, false, false, 0)
        (loaded, playlists, ways, recovery, aim) = (nil, nil, [], Recovery(), nil)
        (captions, caption, lines, standing) = ([], nil, [], nil)
        (asking, history, offersNext, speed) = (nil, nil, false, 1)
        (isExact, staysPaused, hasChosenCaption) = (false, false, false)
        player.defaultRate = 1
        words.say(nil)
        Sponsor.shared.open(nil)
        shownOffer = nil
        screen.contextualActions = []
    }

    private func load(_ item: Item) {
        opening?.cancel()
        began = Date()
        problem = nil
        isWaiting = true
        opening = Task {
            // Both at once, and each shows up as soon as it is there.
            async let video: Void = loadVideo(item.id)
            async let page: Void = loadPage(item.id)
            _ = await (video, page)
        }
    }

    private func loadVideo(_ id: String) async {
        do {
            let new = try await YouTube.shared.player(id)
            guard !Task.isCancelled, item?.id == id else { return }
            // "Try again" stays in the language that was chosen for this video.
            play(loaded?.voice.flatMap { Loaded(new.reply, voice: $0) } ?? new)
        } catch {
            guard !Task.isCancelled, item?.id == id else { return }
            fail(error.localizedDescription, isRefused: Problem.isBot(error))
        }
    }

    private func loadPage(_ id: String) async {
        guard let page = try? await YouTube.shared.page(id), !Task.isCancelled, item?.id == id else { return }
        self.page = page
        if item?.channel?.id == nil || item?.channel?.avatar == nil { item?.channel = page.channel ?? item?.channel }
        showMore()
        markChapters()
        describe()
        makeMenus()
        learnStanding(id)
    }

    private func fail(_ words: String, isRefused: Bool = false) {
        // YouTube can say no while tvOS still moves the focus into the player. The words take its
        // place, and losing it right then ends the app.
        let wait = 1.2 + began.timeIntervalSinceNow
        if isOpen, wait > 0 {
            let mine = began
            Task {
                try? await Task.sleep(for: .seconds(wait))
                if mine == began, item != nil { fail(words, isRefused: isRefused) }
            }
            return
        }
        awake.letGo()
        self.isRefused = isRefused
        isWaiting = false
        problem = words
        closeCorner()
    }

    /// Nobody can see a message there, only a picture that stands still. Without a video it goes away.
    private func closeCorner() { if isInCorner, !isOpen { player.replaceCurrentItem(with: nil) } }

    // MARK: Playing

    private func play(_ loaded: Loaded) {
        let video = loaded.player
        self.loaded = loaded
        isLive = video.live
        if video.seconds > 0 { length = video.seconds }
        captions = video.captions
        if let old = caption {
            // New addresses, but the same captions
            let same = captions.first { $0.language == old.language && $0.automatic == old.automatic && $0.name == old.name }
            if let same, same != old { if lines.isEmpty { show(same) } else { caption = same } }
        } else if !hasChosenCaption, !Watching.shared.captions.isEmpty {
            hasChosenCaption = true
            show(track(in: Watching.shared.captions))
        }
        let others = [video.hls, video.simple].compactMap { $0.flatMap { URL(string: $0) } }.map(Way.address)
        let isOurs = !video.live && !video.video.isEmpty && video.audio != nil
        ways = (isOurs ? [.streams] : []) + others
        if recovery.avoidsStreams, isOurs, ways.count > 1 { ways.append(ways.removeFirst()) }
        let new = Playlists(loaded)
        playlists = new
        new.only = insists ? limit : nil
        let mark = ObjectIdentifier(new)
        new.refused = { Task { @MainActor in
            // An old one doesn't matter anymore.
            if Cinema.shared.playlists.map(ObjectIdentifier.init) == mark { Cinema.shared.renew() }
        } }
        makeMenus()
        tryNextWay()
    }

    private func tryNextWay() {
        guard !ways.isEmpty else { return fail("This video can't be played right now.") }
        // The video servers want to see the same agent that asked for the video.
        let options = [AVURLAssetHTTPUserAgentKey: YouTube.agent]
        let asset: AVURLAsset
        var isOurs = false
        switch ways.removeFirst() {
        case .streams:
            asset = AVURLAsset(url: URL(string: "rusttube://stream/master.m3u8")!, options: options)
            isOurs = true
            if let video = loaded?.player { playlists?.first = isByHand ? limit : Quality.first(of: video, most: wish.most)?.size }
            asset.resourceLoader.setDelegate(playlists, queue: .global(qos: .userInitiated))
        case .address(let url):
            asset = AVURLAsset(url: url, options: options)
        }
        start(AVPlayerItem(asset: asset), isOurs: isOurs)
    }

    /// More lines than the television has are of no use. Apple's player looks after that itself.
    private var wish: Sharpness.Wish {
        if isByHand { return Sharpness.Wish(chosen: limit ?? 0) }
        let screen = UIScreen.main.nativeBounds
        return Sharpness.Wish(most: limit ?? (Quality.isOurs ? Int(min(screen.width, screen.height)) : 0))
    }

    private func start(_ next: AVPlayerItem, isOurs: Bool) {
        next.audioTimePitchAlgorithm = .spectral
        speak(next)
        sharpness.follow(next, in: player, loaded?.player, isOurs: isOurs, wish: wish)
        (wasReady, aim) = (false, nil)
        watch(next)
        try? AVAudioSession.sharedInstance().setActive(true)
        if let startAt, startAt > 0 {
            next.seek(
                to: CMTime(seconds: startAt, preferredTimescale: 600),
                toleranceBefore: CMTime(seconds: isExact ? 0 : 8, preferredTimescale: 600), toleranceAfter: .zero, completionHandler: nil
            )
        }
        player.replaceCurrentItem(with: next)
        describe()
        markChapters()
        player.defaultRate = speed
        if staysPaused { player.pause() } else { player.play() }
    }

    /// A playlist YouTube made can have several languages, too.
    private func speak(_ new: AVPlayerItem) {
        guard let voice = loaded?.player.voice, !voice.language.isEmpty else { return }
        Task {
            guard let group = try? await new.asset.loadMediaSelectionGroup(for: .audible), group.options.count > 1 else { return }
            let fits = group.options.filter { main($0.extendedLanguageTag ?? "") == main(voice.language) }
            if let option = fits.first(where: { $0.extendedLanguageTag == voice.language }) ?? fits.first { new.select(option, in: group) }
        }
    }

    private func watch(_ new: AVPlayerItem) {
        watchingItem = []
        new.publisher(for: \.status).receive(on: DispatchQueue.main).sink { [weak self] status in
            guard let self, player.currentItem === new else { return }
            switch status {
            case .failed: goOn(after: new.error)
            case .readyToPlay:
                wasReady = true
                let duration = new.duration.seconds
                if duration.isFinite, duration > 0 { length = duration }
                if let place = startAt {
                    // Known at once: the history and another change of quality ask for it.
                    (startAt, seconds) = (nil, place)
                    if abs(new.currentTime().seconds - place) > (isExact ? 0.7 : 10) { jump(to: place) }
                    isExact = false
                }
                markChapters()
                startHistory()
            default: break
            }
        }.store(in: &watchingItem)
        NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: new)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.finish() }
            .store(in: &watchingItem)
        NotificationCenter.default.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification, object: new)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] message in
                self?.goOn(after: message.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)
            }
            .store(in: &watchingItem)
        for sign in Recovery.signs {
            NotificationCenter.default.publisher(for: sign, object: new).receive(on: DispatchQueue.main).sink { [weak self] _ in
                guard let self, player.currentItem === new, !isLive, Recovery.isRefused(new) else { return }
                // Known long before the loaded part has been played.
                renew()
                if wasReady, player.timeControlStatus == .waitingToPlayAtSpecifiedRate || sign == AVPlayerItem.playbackStalledNotification { takeOver(new) }
            }.store(in: &watchingItem)
        }
    }

    private func head(for place: Double, from old: Double? = nil) {
        let from = old ?? player.currentTime().seconds
        guard from.isFinite, place.isFinite else { return }
        (aim, seconds) = ((from, place), place)
    }

    private func jump(to place: Double) {
        head(for: place)
        let slack = CMTime(seconds: 0.5, preferredTimescale: 600)
        player.seek(to: CMTime(seconds: place, preferredTimescale: 600), toleranceBefore: slack, toleranceAfter: slack)
    }

    /// Nothing is left to play, and the next part was refused. Before Apple's player goes back.
    private func takeOver(_ dry: AVPlayerItem) {
        let now = dry.currentTime().seconds
        if startAt == nil, aim == nil, now.isFinite { seconds = max(seconds, now) }
        // That is no person who pauses.
        isFreezing = player.rate > 0
        player.pause()
        goOn(after: nil)
    }

    /// The server refused something. New addresses are asked for at once, while there is still
    /// something to play.
    private func renew() {
        guard let id = item?.id, problem == nil, renewing.map({ -$0.since.timeIntervalSinceNow > Recovery.patience }) ?? true else { return }
        renewing = (fresh(id, asSomeoneElse: true), Date())
    }

    private func fresh(_ id: String, asSomeoneElse: Bool) -> Task<Loaded, Error> {
        let voice = loaded?.voice
        return Task {
            if asSomeoneElse { await YouTube.shared.changeVisitor() } else { await YouTube.shared.forget(id) }
            let fresh = try await YouTube.shared.player(id)
            // Stays in the language that was chosen for this video.
            return voice.flatMap { Loaded(fresh.reply, voice: $0) } ?? fresh
        }
    }

    private func stopRepairing() {
        repairing?.cancel()
        (repairing, renewing) = (nil, nil)
    }

    /// Plays on from the same second, with new addresses or in another way.
    private func goOn(after error: Error?) {
        // One failure can be told twice.
        watchingItem = []
        // To the second: someone was watching right there.
        if startAt == nil, seconds > 0, !isLive { (startAt, isExact) = (seconds, true) }
        // Without the internet no other way helps, and the good one must not be used up. Often
        // it is back a moment later.
        let isOffline = Problem.isOffline(error)
        let isRefusal = Recovery.isRefusal(error) || renewing != nil
        // It never played, and new addresses would be just as bad.
        guard isOffline || isRefusal || wasReady, let id = item?.id else { return tryNextWay() }
        guard recovery.next(isOffline: isOffline) == .again else {
            stopRepairing()
            return fail(isOffline ? Problem.offline.localizedDescription : "This video can't be played right now.")
        }
        isWaiting = true
        // The corner can be above another app.
        awake.hold()
        let hasNewVisitor = renewing != nil
        // Old ones may be refused by now.
        let ready = renewing.flatMap { -$0.since.timeIntervalSinceNow < Recovery.patience ? $0.task : nil }
        renewing = nil
        let failed = player.currentItem
        repairing?.cancel()
        repairing = Task {
            for turn in 0..<6 {
                if isOffline || turn > 0 { try? await Task.sleep(for: .seconds(turn == 0 ? 1 : 2.5)) }
                guard !Task.isCancelled else { return }
                let task = (turn == 0 ? ready : nil) ?? fresh(id, asSomeoneElse: isRefusal && !(turn == 0 && hasNewVisitor))
                let answer = await task.result
                // Something else was chosen meanwhile, and that plays already.
                guard !Task.isCancelled, item?.id == id, player.currentItem === failed, problem == nil else { return }
                // Someone jumped in the video that broke off.
                if startAt == nil, seconds > 0, !isLive { (startAt, isExact) = (seconds, true) }
                switch answer {
                case .success(let loaded): return play(loaded)
                case .failure(let error) where Problem.isGone(error): continue
                case .failure(let error): return ways.isEmpty ? fail(error.localizedDescription, isRefused: Problem.isBot(error)) : tryNextWay()
                }
            }
            fail(Problem.offline.localizedDescription)
        }
    }

    /// Five times a second while it plays.
    private func passed(_ now: Double) {
        // Without `loaded` it is still the video before this one, in the corner.
        guard now.isFinite, startAt == nil, item != nil, loaded != nil, player.currentItem != nil else { return }
        if let aim {
            guard abs(now - aim.from) > 1 || abs(now - aim.to) < 1 else { return }
            self.aim = nil
        }
        seconds = now
        awake.letGo()
        // Someone went back after the end.
        if hasEnded, now < length - 1 { hasEnded = false }
        if isWaiting, screen.isReadyForDisplay { isWaiting = false }
        sayLine()
        if abs(now - savedAt) > 5, !isLive, length > 0, let item {
            savedAt = now
            Places.shared.keep(item, at: now, of: length, isLeaving: false)
        }
        report(isLast: false)
        Sponsor.shared.pass(now)
        let isNearEnd = !isLive && length > 60 && now > length - 15 && now < length
        guard isNearEnd != offersNext || Sponsor.shared.offer != shownOffer else { return }
        (offersNext, shownOffer) = (isNearEnd, Sponsor.shared.offer)
        makeOffers()
    }

    private func sayLine() {
        let now = seconds
        words.say(lines.last { $0.start <= now }.flatMap { now < $0.end ? $0.words : nil })
    }

    /// When a video is left or the Apple TV goes to sleep.
    func rest() {
        report(isLast: true)
        guard let item, length > 0, !isLive else { return }
        Places.shared.keep(item, at: hasEnded ? length : startAt ?? seconds, of: length, isLeaving: true)
    }

    // MARK: What comes next

    var next: Item? {
        queue.first ?? page?.next.blocks.flatMap(\.items).first { $0.kind == .video && !played.contains($0.id) }
    }

    func playNext() {
        guard let next else { return }
        open(next, then: Array(queue.dropFirst()), fromStart: false, inCorner: isInCorner && !isOpen)
    }

    /// The buttons over the video: a part to skip or to bring back, and the next video.
    private func makeOffers() {
        var offers: [UIAction] = []
        if let shownOffer {
            let name = Sponsor.shared.name(of: shownOffer.part.kind)
            let words = shownOffer.isSkipped ? String(localized: "Skipped: \(name)") : String(localized: "Skip: \(name)")
            offers.append(UIAction(title: words, image: UIImage(systemName: shownOffer.isSkipped ? "arrow.uturn.backward" : "forward.end.fill")) { _ in
                Sponsor.shared.answer()
            })
        }
        if offersNext, let next {
            offers.append(UIAction(title: String(localized: "Next: \(next.title)"), image: UIImage(systemName: "forward.end.fill")) { [weak self] _ in self?.playNext() })
        }
        screen.contextualActions = offers
    }

    private func finish() {
        hasEnded = true
        if next != nil, !queue.isEmpty || Watching.shared.autoplays {
            playNext()
        } else {
            closeCorner()
            isOpen = false
        }
    }

    // MARK: What the player shows

    private func fact(_ name: AVMetadataIdentifier, _ value: String) -> AVMetadataItem {
        let fact = AVMutableMetadataItem()
        fact.identifier = name
        fact.value = value as NSString
        // Shown in every language
        fact.extendedLanguageTag = "und"
        return fact
    }

    @ObservationIgnored private var picture: (id: String, data: Data)?

    private func describe(_ new: UIImage? = nil) {
        guard let item else { return }
        if let data = new?.jpegData(compressionQuality: 0.9) { picture = (item.id, data) }
        var facts = [fact(.commonIdentifierTitle, page?.title ?? item.title)]
        if let name = item.channel?.name { facts.append(fact(.iTunesMetadataTrackSubTitle, name)) }
        if let words = page?.description, !words.isEmpty { facts.append(fact(.commonIdentifierDescription, words)) }
        if let picture, picture.id == item.id {
            let art = AVMutableMetadataItem()
            art.identifier = .commonIdentifierArtwork
            art.value = picture.data as NSData
            art.dataType = kCMMetadataBaseDataType_JPEG as String
            art.extendedLanguageTag = "und"
            facts.append(art)
        }
        player.currentItem?.externalMetadata = facts
    }

    /// Chapters can be jumped to below the time line.
    private func markChapters() {
        guard let current = player.currentItem, let chapters = page?.chapters, chapters.count > 1, length > 0 else { return }
        let time = { (seconds: Double) in CMTime(seconds: seconds, preferredTimescale: 600) }
        let marks = chapters.indices.map { number in
            let end = number + 1 < chapters.count ? chapters[number + 1].start : length
            let start = chapters[number].start
            return AVTimedMetadataGroup(
                items: [fact(.commonIdentifierTitle, chapters[number].title)],
                timeRange: CMTimeRange(start: time(start), end: time(max(end, start + 0.1)))
            )
        }
        current.navigationMarkerGroups = [AVNavigationMarkersGroup(title: nil, timedNavigationMarkers: marks)]
    }

    /// The tab with more videos, one swipe down from the time line.
    private func showMore() {
        suggestions = (page?.next.blocks.flatMap(\.items) ?? []).filter { $0.kind == .video }
        // One is enough. A new one would take away the card that was just chosen.
        guard !suggestions.isEmpty, screen.customInfoViewControllers.isEmpty else { return }
        let more = UIHostingController(rootView: MoreVideos())
        more.title = said("More videos")
        more.preferredContentSize = CGSize(width: 0, height: 360)
        more.view.backgroundColor = .clear
        screen.customInfoViewControllers = [more]
    }

    private func makeMenus() {
        guard let item else { return }
        var menus: [UIMenuElement] = []
        if !captions.isEmpty {
            let off = UIAction(title: said("Off"), state: caption == nil ? .on : .off) { [weak self] _ in self?.choose(nil) }
            let all = captionChoices.map { one in
                UIAction(title: one.name, state: one == caption ? .on : .off) { [weak self] _ in self?.choose(one) }
            }
            menus.append(menu("Captions", caption == nil ? "captions.bubble" : "captions.bubble.fill", [off] + all))
        }
        if let voices = loaded?.player.voices, voices.count > 1 {
            menus.append(menu("Language", "waveform", voices.map { voice in
                UIAction(title: voice.name, state: voice == loaded?.player.voice ? .on : .off) { [weak self] _ in self?.choose(voice) }
            }))
        }
        if let heights = loaded?.player.video.map(\.size).reduce(into: [Int](), { if !$0.contains($1) { $0.append($1) } }), !isLive, heights.count > 1 {
            let own = UIAction(title: said("Automatic"), state: limit == nil ? .on : .off) { [weak self] _ in self?.choose(height: nil) }
            menus.append(menu("Quality", "sparkles.tv", [own] + heights.map { height in
                UIAction(title: "\(height)p", state: limit == height ? .on : .off) { [weak self] _ in self?.choose(height: height) }
            }))
        }
        if !isLive, loaded != nil {
            menus.append(menu("Speed", "gauge.with.dots.needle.67percent", Speeds.all.map { speed in
                UIAction(title: Speeds.name(speed), state: speed == self.speed ? .on : .off) { [weak self] _ in
                    self?.choose(speed: speed)
                }
            }))
        }
        if let standing {
            let isLiked = standing.opinion == "like"
            menus.append(UIAction(title: said(isLiked ? "Liked" : "Like"), image: UIImage(systemName: isLiked ? "hand.thumbsup.fill" : "hand.thumbsup")) { [weak self] _ in
                self?.think(isLiked ? "none" : "like")
            })
            if item.channel?.id != nil {
                let isOn = standing.subscribed ?? false
                menus.append(UIAction(title: said(isOn ? "Subscribed" : "Subscribe"), image: UIImage(systemName: isOn ? "bell.fill" : "bell")) { [weak self] _ in
                    self?.subscribe(!isOn)
                })
            }
        }
        screen.transportBarCustomMenuItems = menus
        var actions = [UIAction(title: said("From the start"), image: UIImage(systemName: "gobackward")) { [weak self] _ in
            guard let self else { return }
            // The account's place must not pull it back, see `follow`.
            opened = .distantPast
            if startAt != nil { (startAt, isExact) = (0, true) } else if !isLive { head(for: 0) }
            player.seek(to: .zero)
        }]
        if let channel = item.channel, channel.id != nil {
            actions.append(UIAction(title: said("Go to channel"), image: UIImage(systemName: "person.crop.circle")) { [weak self] _ in
                self?.isOpen = false
                Stage.shared.show(.channel(channel))
            })
        }
        screen.infoViewActions = actions
    }

    private func menu(_ title: String, _ icon: String, _ children: [UIMenuElement]) -> UIMenu {
        UIMenu(title: said(title), image: UIImage(systemName: icon), options: .singleSelection, children: children)
    }

    // MARK: Choices

    private func choose(speed: Float) {
        self.speed = speed
        player.defaultRate = speed
        if player.timeControlStatus != .paused { player.rate = speed }
        makeMenus()
    }

    private func choose(height: Int?) {
        guard height != limit || isByHand != (height != nil) else { return }
        (limit, isByHand) = (height, height != nil)
        // Whoever watches one Short after the other doesn't want to choose again each time.
        if item?.kind == .short { Watching.shared.shortsHeight = height ?? 0 }
        makeMenus()
        // Changes while it plays, nothing is loaded again.
        guard insists else { return sharpness.change(wish) }
        // The list of this one has nothing else.
        insists = false
        again(loaded)
    }

    /// Apple's player finds the internet too slow for the height that was chosen. Then the video starts again
    /// with nothing else to choose from, from the same second.
    private func insist() {
        // New addresses may be on their way. It is asked again after some seconds.
        guard isByHand, !insists, repairing == nil, renewing == nil else { return }
        insists = true
        again(loaded)
    }

    /// Goes on in another language, only for this video.
    private func choose(_ voice: Voice) {
        guard let loaded, voice != loaded.player.voice else { return }
        again(Loaded(loaded.reply, voice: voice.id))
    }

    /// The same video comes again, from here on.
    private func again(_ loaded: Loaded?) {
        guard let loaded else { return }
        if startAt == nil, seconds > 0 { startAt = seconds }
        isExact = true
        stopRepairing()
        play(loaded)
    }

    private func choose(_ caption: Caption?) {
        hasChosenCaption = true
        show(caption)
        makeMenus()
    }

    private func show(_ caption: Caption?) {
        self.caption = caption
        lines = []
        words.say(nil)
        guard let caption else { return }
        Task {
            let lines = await YouTube.shared.lines(caption)
            guard self.caption == caption else { return }
            self.lines = lines
            // A paused video doesn't tell the time.
            sayLine()
        }
    }

    private func main(_ language: String) -> String { language.split(separator: "-").first.map(String.init) ?? "" }

    /// Written by a person rather than by a computer.
    private func track(in language: String) -> Caption? {
        let fits = captions.filter { main($0.language) == main(language) }
        return fits.first { $0.language == language && !$0.automatic } ?? fits.first { !$0.automatic } ?? fits.first
    }

    /// The own languages and the spoken one first: some videos have fifty.
    private var captionChoices: [Caption] {
        let spoken = captions.first { $0.automatic }?.language ?? ""
        let near = Set((Locale.preferredLanguages + [spoken]).map(main).filter { !$0.isEmpty })
        return captions.filter { near.contains(main($0.language)) } + captions.filter { !near.contains(main($0.language)) }
    }

    // MARK: The account

    private func learnStanding(_ id: String) {
        guard Account.shared.isSignedIn, standing == nil else { return }
        let channel = item?.channel?.id
        let session = Account.shared.session
        Task {
            guard let key = try? await session.key() else { return }
            // Without a history YouTube doesn't get to know which video is open.
            let found = await YouTube.shared.standing(Account.shared.keepsHistory ? id : nil, channel: channel, key: key)
            guard item?.id == id, standing == nil, session === Account.shared.session else { return }
            // No answer doesn't mean no.
            guard let found else { return }
            standing = found
            makeMenus()
        }
    }

    private func change(_ new: Standing, _ work: @escaping (String) async throws -> Void) {
        let (id, before) = (item?.id, standing)
        standing = new
        makeMenus()
        let session = Account.shared.session
        Task {
            do {
                try await work(try await session.key())
            } catch {
                guard item?.id == id, session === Account.shared.session else { return }
                standing = before
                makeMenus()
            }
        }
    }

    private func think(_ opinion: String) {
        guard let id = item?.id else { return }
        change(Standing(subscribed: standing?.subscribed, opinion: opinion)) { try await YouTube.shared.like(id, opinion, key: $0) }
    }

    private func subscribe(_ on: Bool) {
        guard let channel = item?.channel?.id else { return }
        let whole = item?.channel
        let session = Account.shared.session
        change(Standing(subscribed: on, opinion: standing?.opinion)) {
            try await YouTube.shared.subscribe(to: channel, on, key: $0)
            if let whole, session === Account.shared.session { Subscribed.shared.changed(whole, isSubscribed: on) }
        }
    }

    /// Only with a history: without one YouTube doesn't get to know what is open.
    /// Someone signed in or out while a video is in the corner.
    func accountChanged() {
        (standing, history, asking) = (nil, nil, nil)
        guard let item else { return }
        makeMenus()
        guard Account.shared.isSignedIn else { return }
        askAccount(item.id, follows: false)
        if page != nil { learnStanding(item.id) }
        if wasReady { startHistory() }
    }

    private func askAccount(_ id: String, follows: Bool) {
        guard Account.shared.isSignedIn, Account.shared.keepsHistory else { return }
        let session = Account.shared.session
        let asking = Task { () -> HistoryAddresses? in
            guard let key = try? await session.key() else { return nil }
            return await YouTube.shared.historyAddresses(id, key: key)
        }
        self.asking = asking
        guard follows else { return }
        Task {
            if let place = await asking.value?.start, item?.id == id, session === Account.shared.session { follow(to: place) }
        }
    }

    /// YouTube knows to the second where the account stopped, maybe in another app.
    private func follow(to place: Double) {
        let here = max(startAt ?? 0, seconds)
        guard let item, Watching.shared.goesOn, !isLive, place > 15, abs(place - here) > 10,
              place > here || !Places.shared.isFresh(item.id), length == 0 || place < length * 0.95,
              // Later it would only be a surprise.
              -opened.timeIntervalSinceNow < 10
        else { return }
        if player.currentItem?.status == .readyToPlay, startAt == nil { jump(to: place) } else { startAt = place }
    }

    private func startHistory() {
        guard let item, history == nil else { return }
        // With an account YouTube keeps that, if it is wanted.
        if !Account.shared.isSignedIn { Watched.add(item.id) }
        guard let asking else { return }
        let play = String((0..<16).map { _ in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_".randomElement()! })
        let session = Account.shared.session
        Task {
            guard let addresses = await asking.value, let key = try? await session.key(),
                  self.item?.id == item.id, history == nil, Account.shared.keepsHistory, session === Account.shared.session
            else { return }
            history = History(addresses: addresses, play: play, from: seconds)
            await YouTube.shared.report(addresses.started, play: play, from: seconds, seconds: seconds, started: true, key: key)
        }
    }

    /// Once a minute is enough for YouTube to know where to go on.
    private func report(isLast: Bool) {
        guard let history, Account.shared.keepsHistory, isLast || -history.last.timeIntervalSinceNow > 60, seconds > 1,
              abs(seconds - history.from) > 1
        else { return }
        self.history?.last = Date()
        self.history?.from = seconds
        let seconds = seconds
        // tvOS freezes an app that was left. This asks for the moment the report needs.
        let time = UIApplication.shared.beginBackgroundTask()
        // The last report is on its way when another profile is open already.
        let session = Account.shared.session
        Task {
            if let key = try? await session.key() {
                await YouTube.shared.report(history.addresses.progress, play: history.play, from: history.from, seconds: seconds, started: false, key: key)
            }
            if time != .invalid { UIApplication.shared.endBackgroundTask(time) }
        }
    }

    // MARK: Controls

    private static let low: CGFloat = -90
    /// Above the title, the time line and the tabs.
    private static let high: CGFloat = -490

    /// The captions make room for the controls.
    nonisolated func playerViewController(
        _ controller: AVPlayerViewController, willTransitionToVisibilityOfTransportBar isVisible: Bool,
        with coordinator: any AVPlayerViewControllerAnimationCoordinator
    ) {
        MainActor.assumeIsolated {
            hasControls = isVisible
            placeCaptions()
        }
    }

    private func placeCaptions() {
        let place = hasControls || hasTabs ? Self.high : Self.low
        guard let floor, floor.constant != place else { return }
        floor.constant = place
        UIView.animate(withDuration: Motion.isOff ? 0 : 0.25) { self.screen.contentOverlayView?.layoutIfNeeded() }
    }

    // MARK: In the corner

    /// The time line, a chapter or a press on the side of the remote.
    nonisolated func playerViewController(
        _ controller: AVPlayerViewController, willResumePlaybackAfterUserNavigatedFrom oldTime: CMTime, to targetTime: CMTime
    ) {
        MainActor.assumeIsolated {
            guard !isLive, targetTime.seconds.isFinite else { return }
            // Someone chose the place: the account's one would only be a surprise now.
            opened = .distantPast
            // It broke off already and is being brought back.
            if startAt != nil { (startAt, isExact) = (targetTime.seconds, true) } else { head(for: targetTime.seconds, from: oldTime.seconds) }
        }
    }

    nonisolated func playerViewControllerShouldAutomaticallyDismissAtPictureInPictureStart(_ controller: AVPlayerViewController) -> Bool { false }

    nonisolated func playerViewControllerDidStartPictureInPicture(_ controller: AVPlayerViewController) {
        MainActor.assumeIsolated {
            isInCorner = true
            isOpen = false
        }
    }

    nonisolated func playerViewController(
        _ controller: AVPlayerViewController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler done: @escaping (Bool) -> Void
    ) {
        MainActor.assumeIsolated { if item != nil { isOpen = true } }
        done(true)
    }

    nonisolated func playerViewControllerDidStopPictureInPicture(_ controller: AVPlayerViewController) {
        MainActor.assumeIsolated {
            isInCorner = false
            if !isOpen { wasClosed() }
        }
    }

    #if DEBUG
    /// As if the video went on in the corner. A simulator has no corner.
    func goToCorner() { (isInCorner, isOpen) = (true, false) }

    /// Apple's own test video in the place of one from YouTube, which refuses videos to
    /// data centers. It takes the same way as a real one, with captions and chapters.
    func openDemo() {
        leave()
        let channel = Channel(name: "Demo channel", id: "UCdemo", avatar: nil, verified: true)
        let more = (1...8).map { number in
            Item(
                kind: .video, id: "demo\(number)", title: "Another video, number \(number)", thumbnail: nil, channel: channel,
                views: "1.4M views", age: "3 years ago", length: "12:34", live: false
            )
        }
        item = Item(
            kind: .video, id: "jNQXAC9IVRw", title: "A video to look at the player with", thumbnail: nil, channel: channel,
            views: "1.4M views", age: "3 years ago", length: "30:00", live: false
        )
        page = Watch(
            title: nil, views: nil, date: nil, likes: nil, description: "What the video is about.", channel: channel, subscribers: nil,
            next: Feed(blocks: [Block(title: nil, layout: .list, items: more)], more: nil), comments: nil,
            chapters: [Chapter(start: 0, title: "The start"), Chapter(start: 300, title: "The middle"), Chapter(start: 1200, title: "The end")]
        )
        let sizes = [1080, 720, 480].map { height in
            """
            {"itag":\(height),"url":"https://example.com/\(height)","mimeType":"video/mp4; codecs=\\"avc1.640028\\"","bitrate":\(height)000,\
            "width":\(height * 16 / 9),"height":\(height),"contentLength":"1000000",\
            "initRange":{"start":"0","end":"700"},"indexRange":{"start":"701","end":"900"}}
            """
        }
        let reply = """
            {"playabilityStatus":{"status":"OK"},"videoDetails":{"title":"Demo","lengthSeconds":"1800"},\
            "streamingData":{"adaptiveFormats":[\(sizes.joined(separator: ","))],\
            "hlsManifestUrl":"https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_16x9/bipbop_16x9_variant.m3u8"},\
            "captions":{"playerCaptionsTracklistRenderer":{"captionTracks":[\
            {"baseUrl":"https://example.com/en","languageCode":"en","name":{"simpleText":"English"}},\
            {"baseUrl":"https://example.com/fr","languageCode":"fr","name":{"simpleText":"French"}}]}}}
            """
        (isOpen, isWaiting) = (true, true)
        standing = Standing(subscribed: true, opinion: "none")
        guard let demo = Loaded(Data(reply.utf8), voice: nil) else { return fail("The demo can't be read.") }
        showMore()
        play(demo)
        caption = captions.first
        lines = [Line(start: 0, end: 1800, spoken: 1800, words: "Captions stand here,\nabove the lower edge.")]
        makeMenus()
    }
    #endif
}

/// Captions, a bit above the lower edge.
private final class CaptionLabel: UILabel {
    private let edge = UIEdgeInsets(top: 10, left: 24, bottom: 10, right: 24)

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        font = UIFont(name: "GoogleSansFlex-Regular", size: 44) ?? .systemFont(ofSize: 44, weight: .medium)
        textColor = .white
        textAlignment = .center
        numberOfLines = 0
        backgroundColor = .black.withAlphaComponent(0.72)
        layer.cornerRadius = 16
        layer.cornerCurve = .continuous
        clipsToBounds = true
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("made in code only") }

    func say(_ new: String?) {
        guard new != text else { return }
        text = new
        isHidden = new?.isEmpty ?? true
    }

    override func drawText(in rect: CGRect) { super.drawText(in: rect.inset(by: edge)) }

    override func textRect(forBounds bounds: CGRect, limitedToNumberOfLines lines: Int) -> CGRect {
        super.textRect(forBounds: bounds.inset(by: edge), limitedToNumberOfLines: lines)
            .inset(by: UIEdgeInsets(top: -edge.top, left: -edge.left, bottom: -edge.bottom, right: -edge.right))
    }
}

private struct CinemaScreen: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> AVPlayerViewController { Cinema.shared.screen }
    func updateUIViewController(_ screen: AVPlayerViewController, context: Context) {}
}

struct CinemaPage: View {
    @State private var cinema = Cinema.shared
    @Environment(\.palette) private var palette

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let problem = cinema.problem {
                VStack(spacing: 40) {
                    Image(systemName: "exclamationmark.triangle").font(.system(size: 80)).foregroundStyle(palette[.primary])
                    Text(said(problem)).font(.google(34, .medium)).foregroundStyle(.white).multilineTextAlignment(.center).frame(maxWidth: 1000)
                    HStack(spacing: 30) {
                        Button("Try again") { cinema.retry() }
                        if cinema.next != nil { Button("Play the next video") { cinema.playNext() } }
                        Button("Close") { cinema.isOpen = false }
                    }
                    .buttonStyle(Pill())
                }
            } else {
                CinemaScreen().ignoresSafeArea()
                if cinema.isWaiting { opening.allowsHitTesting(false).transition(.opacity) }
            }
        }
        .animation(Motion.effect, value: cinema.isWaiting)
    }

    private var opening: some View {
        ZStack {
            Color.black
            Picture(address: cinema.item?.thumbnail, width: 960)
                .aspectRatio(16 / 9, contentMode: .fit)
                .opacity(0.35)
            VStack(spacing: 36) {
                ProgressView().scaleEffect(1.6)
                Text(cinema.item?.title ?? "").font(.google(38, .semibold)).foregroundStyle(.white).multilineTextAlignment(.center).lineLimit(2)
            }
            .frame(maxWidth: 1200)
        }
        .ignoresSafeArea()
    }
}

/// What YouTube suggests, inside the player.
private struct MoreVideos: View {
    @State private var cinema = Cinema.shared

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 36) {
                // What was in line, from a playlist for example, still comes after it.
                ForEach(cinema.suggestions) { VideoCard(item: $0, width: 340, rest: cinema.queue) }
            }
            .padding(.vertical, 24)
        }
        .scrollClipDisabled()
        // The player is dark in light mode, too.
        .environment(\.palette, ThemeStore.shared.dark)
        .environment(\.colorScheme, .dark)
    }
}
