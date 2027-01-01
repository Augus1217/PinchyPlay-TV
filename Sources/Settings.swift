// Settings and signing in.

import CoreImage.CIFilterBuiltins
import SwiftUI

struct SettingsPage: View {
    @State private var account = Account.shared
    @State private var profiles = Profiles.shared
    @State private var watching = Watching.shared
    @State private var theme = ThemeStore.shared
    @State private var updates = Updates.shared
    @State private var sponsor = Sponsor.shared
    @State private var keepsWatched = Watched.isKept
    @AppStorage("crabDances") private var crabDances = true
    @AppStorage("newestFirst") private var newestFirst = true
    @Environment(\.palette) private var palette

    private static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 48) {
                Heading(words: "Settings")
                ProfilesGroup()
                // Nobody signs in there.
                if !profiles.current.isAnonymous { group("YouTube account") {
                    if account.isSignedIn {
                        Button { account.signOut() } label: { Row(name: "Sign out", words: "This Apple TV forgets the account.") }
                        switcher("Watch history", "Videos you watch go into your YouTube history and shape your recommendations.", $account.keepsHistory)
                    } else {
                        Button { Stage.shared.isSigningIn = true } label: {
                            Row(name: "Sign in", words: "With a code on your phone. PinchyPlay never sees your password.")
                        }
                        switcher("Remember videos here", "The last 30, for recommendations without an account.", $keepsWatched)
                    }
                } }
                group("Watching") {
                    switcher("Go on where you stopped", "Also after watching in YouTube's own app, with an account.", $watching.goesOn)
                    switcher("Play the next video", "When one is over.", $watching.autoplays)
                    choice("Quality", "The tallest picture that is loaded.", $watching.height, Watching.heights) { $0 == 0 ? "Automatic" : "\($0)p" }
                    if !watching.hidesShorts {
                        choice("Quality of Shorts", "The tallest picture that is loaded.", $watching.shortsHeight, Watching.heights) { $0 == 0 ? "Automatic" : "\($0)p" }
                    }
                    switcher(
                        "Quick quality",
                        "Automatic quality starts as sharp as your internet allowed last time, and gets sharper at once when the internet gets faster. Turned off, the player chooses alone. Counts from the next video on.",
                        $watching.leadsQuality
                    )
                    choice("Captions", "Turned on by themselves when a video has them.", $watching.captions, [""] + Watching.languages) {
                        $0.isEmpty ? "Off" : Watching.name(ofLanguage: $0)
                    }
                    choice("Spoken language", "Some videos have several.", $watching.voice, ["original", "phone"] + Watching.languages) {
                        $0 == "original" ? "Original" : $0 == "phone" ? "Like this Apple TV" : Watching.name(ofLanguage: $0)
                    }
                    switcher("Hide Shorts", "Leaves them out of every list.", $watching.hidesShorts)
                    switcher("Newest subscriptions first", "Turned off, YouTube decides the order.", $newestFirst)
                }
                group("SponsorBlock") {
                    switcher("SponsorBlock", "Jumps over parts that other viewers have marked.", $sponsor.isOn)
                    if sponsor.isOn {
                        ForEach(Sponsor.kinds) { kind in
                            choice(kind.name, kind.words, Binding(get: { sponsor.way(of: kind.id) }, set: { sponsor.set($0, for: kind.id) }), Sponsor.Way.allCases.filter { $0 != .show }) { $0.name }
                        }
                    }
                }
                group("Look") {
                    choice("Color", theme.isAlwaysBlack ? "Always black, day and night. The other colors can be light, too." : "Or the color of the video you watch.", $theme.color, theme.choices.map(\.id).filter { $0 != "custom" }) { id in
                        theme.choices.first { $0.id == id }?.name ?? id
                    }
                    if !theme.isAlwaysBlack {
                        choice("Light or dark", "", $theme.mode, ThemeStore.Mode.allCases) {
                            switch $0 {
                            case .system: "Like this Apple TV"
                            case .light: "Light"
                            case .dark: "Dark"
                            }
                        }
                        if theme.mode != .light { switcher("Black", "Real black instead of dark grey.", $theme.isBlack) }
                    }
                    choice("Movement", "How lively things move.", $theme.movement, ThemeStore.Movement.allCases) { $0.rawValue.capitalized }
                    if theme.movement != .off { switcher("Dancing crab", "Next to the name on Home.", $crabDances) }
                }
                group("Updates") {
                    Button { Task { await updates.check() } } label: { Row(name: "Look for a new version", words: "Only of this app, at github.com/TrapNewz/PinchyPlay-TV.", value: updates.words) }
                    switcher("Tell me about new versions", "Looks once a day and says so once.", $updates.tells)
                }
                group("Help") {
                    Button { Stage.shared.report = .bug } label: { Row(name: "Report a bug", words: "Something doesn't work") }
                    Button { Stage.shared.report = .idea } label: { Row(name: "Request a feature", words: "Something you wish for") }
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("PinchyPlay TV \(Self.version)").font(.google(27, .semibold)).foregroundStyle(palette[.onSurface])
                    Text("Free and open source: github.com/TrapNewz/PinchyPlay-TV\nUnofficial, not connected to YouTube or Google.\nSponsorBlock: sponsor.ajay.app, CC BY-NC-SA 4.0")
                        .font(.google(23))
                        .foregroundStyle(palette[.onSurfaceVariant])
                }
            }
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 60)
        }
        .scrollClipDisabled()
        .background { palette[.surface].ignoresSafeArea() }
        .onChange(of: keepsWatched) {
            Watched.isKept = keepsWatched
            guard !keepsWatched, !account.isSignedIn else { return }
            // What was made from those videos goes with them.
            HomeStore.forgetSaved()
            HomeStore.shared.load()
            Task { await Pictures.shared.forget() }
        }
    }

    private func group(_ title: String, @ViewBuilder _ rows: () -> some View) -> some View { SettingsGroup(title: title, rows: rows) }

    private func switcher(_ name: String, _ words: String, _ value: Binding<Bool>) -> some View {
        Button { withAnimation(Motion.spatialFast) { value.wrappedValue.toggle() } } label: {
            Row(name: name, words: words, value: value.wrappedValue ? "On" : "Off")
        }
        .accessibilityAddTraits(.isToggle)
    }

    private func choice<Value: Hashable>(
        _ name: String, _ words: String, _ value: Binding<Value>, _ all: [Value], _ title: @escaping (Value) -> String
    ) -> some View {
        Menu {
            Picker(said(name), selection: value) { ForEach(all, id: \.self) { Text(said(title($0))).tag($0) } }
        } label: {
            Row(name: name, words: words, value: title(value.wrappedValue))
        }
        .menuStyle(.button)
    }
}

struct SettingsGroup<Rows: View>: View {
    var title: String
    @ViewBuilder var rows: Rows
    @Environment(\.palette) private var palette

    init(title: String, @ViewBuilder rows: () -> Rows) { (self.title, self.rows) = (title, rows()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(said(title)).font(.google(25, .semibold)).foregroundStyle(palette[.primary]).padding(.leading, 34).accessibilityAddTraits(.isHeader)
            rows.buttonStyle(RowStyle())
        }
        .focusSection()
    }
}

struct Row: View {
    var name: String
    var words: String
    var value: String?
    @Environment(\.isFocused) private var isFocused
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 30) {
            VStack(alignment: .leading, spacing: 4) {
                Text(said(name)).font(.google(30, .semibold)).foregroundStyle(palette[isFocused ? .onPrimary : .onSurface])
                if !words.isEmpty {
                    Text(said(words)).font(.google(23)).foregroundStyle(isFocused ? palette[.onPrimary].opacity(0.8) : palette[.onSurfaceVariant])
                }
            }
            Spacer()
            if let value { Text(said(value)).font(.google(27, .medium)).foregroundStyle(palette[isFocused ? .onPrimary : .primary]).contentTransition(.opacity) }
        }
        .multilineTextAlignment(.leading)
    }
}

struct RowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Shape(configuration: configuration) }

    private struct Shape: View {
        var configuration: ButtonStyleConfiguration
        @Environment(\.isFocused) private var isFocused
        @Environment(\.palette) private var palette

        var body: some View {
            configuration.label
                .padding(.horizontal, 34)
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity, minHeight: 92)
                .background(palette[isFocused ? .primary : .surfaceContainer], in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                .scaleEffect(Motion.isOff ? 1 : configuration.isPressed ? 0.98 : isFocused ? 1.025 : 1)
                .animation(Motion.spatialFast, value: isFocused)
                .animation(Motion.spatialFast, value: configuration.isPressed)
        }
    }
}

// MARK: Signing in

struct SignInCard: View {
    @State private var profiles = Profiles.shared
    @Environment(\.palette) private var palette
    /// The button on it is white in black and white, so the card can't be.
    private var tones: (words: Tone, ground: Tone) {
        ThemeStore.shared.isAlwaysBlack ? (.onSecondaryContainer, .secondaryContainer) : (.onPrimaryContainer, .primaryContainer)
    }

    var body: some View { if profiles.current.isAnonymous { AnonymousCard() } else { card } }

    private var card: some View {
        HStack(spacing: 40) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Your own YouTube").font(.google(36, .bold)).foregroundStyle(palette[tones.words])
                Text("Sign in for your recommendations, subscriptions, likes and history.")
                    .font(.google(26))
                    .foregroundStyle(palette[tones.words].opacity(0.85))
            }
            Spacer()
            Button("Sign in") { Stage.shared.isSigningIn = true }.buttonStyle(Pill(isStrong: true))
        }
        .padding(44)
        .background(palette[tones.ground], in: RoundedRectangle(cornerRadius: 36, style: .continuous))
        .focusSection()
    }
}

/// Google's code, to type in on a phone.
struct SignInPage: View {
    @State private var account = Account.shared
    @State private var stage = Stage.shared
    @Environment(\.palette) private var palette

    var body: some View {
        ZStack {
            palette[.surface].ignoresSafeArea()
            VStack(spacing: 50) {
                switch account.state {
                case .code(let code): show(code)
                case .failed(let problem): Trouble(words: problem) { account.signIn() }
                default: ProgressView().scaleEffect(1.6)
                }
                Button("Cancel") { stage.isSigningIn = false }.buttonStyle(Pill())
            }
        }
        .task { account.signIn() }
    }

    private func show(_ code: SignInCode) -> some View {
        HStack(spacing: 90) {
            if let picture = Self.picture(of: code.address) {
                Image(uiImage: picture)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 380, height: 380)
                    .padding(28)
                    .background(.white, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 26) {
                Text("Sign in with your phone").font(.google(50, .bold)).foregroundStyle(palette[.onSurface])
                Text("1. Scan the picture, or open \(Self.short(code.address))\n2. Type in this code:").font(.google(30)).foregroundStyle(palette[.onSurfaceVariant])
                Text(code.user).font(.google(84, .bold).monospaced()).foregroundStyle(palette[.primary])
                Text("This page goes away by itself when it worked. Google asks for your password, PinchyPlay never sees it.")
                    .font(.google(25))
                    .foregroundStyle(palette[.onSurfaceVariant])
            }
            .frame(maxWidth: 820, alignment: .leading)
        }
    }

    /// "google.com/device" is easier to type from a television.
    private static func short(_ address: String) -> String {
        address.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "www.", with: "")
    }

    static func picture(of address: String) -> UIImage? {
        let maker = CIFilter.qrCodeGenerator()
        maker.message = Data((address.contains("://") ? address : "https://\(address)").utf8)
        guard let image = maker.outputImage, let drawn = CIContext().createCGImage(image, from: image.extent) else { return nil }
        return UIImage(cgImage: drawn)
    }
}
