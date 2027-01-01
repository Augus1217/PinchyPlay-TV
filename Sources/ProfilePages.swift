// The profiles on the television: the question at the start, the row in the settings, and the
// page that makes or changes one.

import SwiftUI

extension Profiles {
    /// Everything on the screen ends, while the old profile is still the open one.
    func leaveScreens() {
        Cinema.shared.leaveProfile()
        Stage.shared.leaveProfile()
    }

    /// The new one is there, and its screens aren't yet. They bring nothing of their own here.
    func openScreens() {}

    /// Turned off, they are still there for whoever is anonymous: that needs a way back.
    var areSeen: Bool { isShown || current.isAnonymous }
}

/// "Who's watching?", when the app starts or from the button on Home.
struct ProfileChooser: View {
    @State private var profiles = Profiles.shared
    @State private var stage = Stage.shared
    @FocusState private var chosen: String?
    @Environment(\.palette) private var palette

    private var all: [Profile] { profiles.all + [.anonymous] }

    var body: some View {
        ZStack {
            palette[.surface].ignoresSafeArea()
            VStack(spacing: 70) {
                Text("Who's watching?").font(.google(60, .bold)).foregroundStyle(palette[.onSurface]).accessibilityAddTraits(.isHeader)
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(290), spacing: 20), count: min(all.count, 5)), spacing: 60) {
                    ForEach(all) { profile in
                        ProfileButton(profile: profile, size: 210, isOpen: !profiles.isAsking && profile.id == profiles.current.id) {
                            // The one that is open already only closes this page.
                            stage.isChoosing = false
                            profiles.choose(profile)
                        }
                        .focused($chosen, equals: profile.id)
                    }
                }
                .focusSection()
            }
            .padding(.bottom, 40)
        }
        .defaultFocus($chosen, profiles.current.id)
    }
}

/// The first part of the settings.
struct ProfilesGroup: View {
    @State private var profiles = Profiles.shared
    @State private var stage = Stage.shared

    var body: some View {
        SettingsGroup(title: "Profiles") {
            if profiles.areSeen {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 24) {
                        ForEach(profiles.all + [.anonymous]) { profile in
                            ProfileButton(profile: profile, isOpen: profile.id == profiles.current.id) { profiles.choose(profile) }
                                .contextMenu { if !profile.isAnonymous { Button("Name and color", systemImage: "pencil") { edit(profile) } } }
                        }
                        if profiles.all.count < Profiles.most {
                            NewProfileButton { stage.edited = .init(profile: Profile(id: "", name: profiles.freeName, color: profiles.freeColor), isNew: true) }
                        }
                    }
                    .padding(.vertical, 24)
                    .padding(.horizontal, 12)
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
                .focusSection()
                if profiles.current.isAnonymous {
                    Button { profiles.choose(profiles.before) } label: {
                        Row(name: "Leave the anonymous profile", words: "Nothing you searched for or watched there is kept.")
                    }
                } else {
                    Button { edit(profiles.current) } label: { Row(name: "Change this profile", words: "Name, color, or remove it.") }
                }
            }
            if profiles.isShown {
                Menu {
                    Picker("When PinchyPlay starts", selection: $profiles.start) {
                        Text("Ask which profile").tag(Profiles.Start.ask)
                        Text("Use the last profile").tag(Profiles.Start.last)
                    }
                } label: {
                    Row(name: "When PinchyPlay starts", words: "Only after it was closed, not when you come back to it.", value: profiles.start == .ask ? "Ask which profile" : "Use the last profile")
                }
                .menuStyle(.button)
            }
            Button { withAnimation(Motion.spatialFast) { profiles.isShown.toggle() } } label: {
                Row(name: "Show profiles", words: "Here and on Home. Turned off, PinchyPlay doesn't ask at the start.", value: profiles.isShown ? "On" : "Off")
            }
            .accessibilityAddTraits(.isToggle)
        }
    }

    private func edit(_ profile: Profile) { stage.edited = .init(profile: profile, isNew: false) }
}

/// Stands where the sign-in would be.
struct AnonymousCard: View {
    @State private var profiles = Profiles.shared
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 40) {
            Face(profile: .anonymous, size: 110)
            VStack(alignment: .leading, spacing: 8) {
                Text("You are anonymous").font(.google(36, .bold)).foregroundStyle(palette[.onSurface])
                Text("Nobody is signed in, and nothing you search for or watch is saved here. YouTube and your network still see your connection.")
                    .font(.google(26))
                    .foregroundStyle(palette[.onSurfaceVariant])
            }
            Spacer()
            Button("Leave") { profiles.choose(profiles.before) }.buttonStyle(Pill(isStrong: true))
        }
        .padding(44)
        .background(palette[.surfaceContainer], in: RoundedRectangle(cornerRadius: 36, style: .continuous))
        .focusSection()
    }
}

/// Makes a profile, or changes its name and color.
struct ProfilePage: View {
    struct Edited: Identifiable {
        var profile: Profile
        var isNew: Bool
        var id: String { profile.id }
    }

    private let isNew: Bool
    @State private var profile: Profile
    @State private var isRemoving = false
    @State private var stage = Stage.shared
    @Environment(\.palette) private var palette

    init(_ edited: Edited) {
        isNew = edited.isNew
        _profile = State(initialValue: edited.profile)
    }

    private var name: String { profile.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ZStack {
            palette[.surface].ignoresSafeArea()
            HStack(spacing: 110) {
                Face(profile: profile, size: 360)
                VStack(alignment: .leading, spacing: 40) {
                    Text(isNew ? "New profile" : "Change profile").font(.google(50, .bold)).foregroundStyle(palette[.onSurface]).accessibilityAddTraits(.isHeader)
                    TextField("Name", text: $profile.name).frame(width: 760)
                    HStack(spacing: 28) { ForEach(Profile.colors.indices, id: \.self) { swatch($0) } }
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if isNew {
                        Text("With its own sign-in, history, searches and places in videos.").font(.google(25)).foregroundStyle(palette[.onSurfaceVariant])
                    }
                    HStack(spacing: 30) {
                        Button("Save", action: save).buttonStyle(Pill(isStrong: true)).disabled(name.isEmpty)
                        Button("Cancel") { stage.edited = nil }.buttonStyle(Pill())
                        if !isNew, Profiles.shared.canRemove(profile) { Button("Remove") { isRemoving = true }.buttonStyle(Pill()) }
                    }
                    // As wide as the colors, so that the way down leads here from each of them.
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .focusSection()
                }
                .frame(width: 860, alignment: .leading)
            }
        }
        .alert("Remove \(profile.name)?", isPresented: $isRemoving) {
            Button("Remove", role: .destructive) {
                stage.edited = nil
                Profiles.shared.remove(profile)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its sign-in and everything it saved on this Apple TV will be gone. What is in the YouTube account stays there.")
        }
    }

    private func swatch(_ color: Int) -> some View {
        Button { withAnimation(Motion.effect) { profile.color = color } } label: { Swatch(color: color, isOn: profile.color == color) }
            .buttonStyle(Bare())
            .accessibilityLabel("Color \(color + 1)")
            .accessibilityAddTraits(profile.color == color ? .isSelected : [])
    }

    private func save() {
        profile.name = name
        stage.edited = nil
        // A new one is what somebody wants to use now.
        if isNew { Profiles.shared.choose(Profiles.shared.add(name, color: profile.color)) } else { Profiles.shared.change(profile) }
    }
}

private struct Swatch: View {
    var color: Int
    var isOn: Bool
    @Environment(\.isFocused) private var isFocused
    @Environment(\.palette) private var palette

    var body: some View {
        Circle()
            .fill(Color(hex: Profile.colors[color]))
            .frame(width: 70, height: 70)
            .overlay { if isOn { Image(systemName: "checkmark").font(.system(size: 30, weight: .bold)).foregroundStyle(.white) } }
            .overlay { Circle().inset(by: -8).stroke(palette[.primary], lineWidth: 5).opacity(isFocused ? 1 : 0) }
            .scaleEffect(isFocused && !Motion.isOff ? 1.12 : 1)
            .animation(Motion.spatialFast, value: isFocused)
    }
}
