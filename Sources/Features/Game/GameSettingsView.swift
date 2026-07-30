import SwiftUI

struct GameSettingsView: View {
    let store: GameStore
    let isFullGameUnlocked: Bool
    /// Configures a Game Center match rather than a local one: the seat count picks how
    /// many humans the matchmaker waits for, so AI seats and Turn Memory are meaningless
    /// and hidden. Board, capture, and terrain are the rules both sides play by; they ride
    /// in `OnlineMatchSnapshot`. Speed, hints, and sound stay personal.
    let isOnline: Bool
    let onStart: (GameSettings) -> Bool
    let onUnlock: () -> Void
    let onInvite: ((GameSettings) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var draft: GameSettings
    @AppStorage(SoundManager.enabledKey) private var soundEnabled = true
    @AppStorage(MusicManager.enabledKey) private var musicEnabled = true

    init(
        store: GameStore,
        isFullGameUnlocked: Bool,
        isOnline: Bool = false,
        onStart: @escaping (GameSettings) -> Bool,
        onUnlock: @escaping () -> Void,
        onInvite: ((GameSettings) -> Void)? = nil
    ) {
        self.store = store
        self.isFullGameUnlocked = isFullGameUnlocked
        self.isOnline = isOnline
        self.onStart = onStart
        self.onUnlock = onUnlock
        self.onInvite = onInvite
        _draft = State(initialValue: store.settings)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Match") {
                    Picker(isOnline ? "Humans" : "Players", selection: $draft.players) {
                        Text("2").tag(2)
                        Text("3").tag(3)
                        Text("4").tag(4)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("player-count-picker")
                    .onChange(of: draft.players) { _, players in
                        while draft.aiSeats.count < players { draft.aiSeats.append(true) }
                    }
                    if isOnline {
                        Text("The matchmaker waits for exactly this many players.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        seatSetup
                    }
                    Picker("Board", selection: $draft.boardSize) {
                        ForEach(BoardSize.allCases) { size in Text(size.title).tag(size) }
                    }
                    Picker("Terrain", selection: $draft.terrain) {
                        ForEach(TerrainMode.allCases) { terrain in Text(terrain.title).tag(terrain) }
                    }
                }

                Section("Pace") {
                    if !isOnline {
                        // Online turns can be hours apart, so a countdown that skips your
                        // turn makes no sense — startOnlineMatch forces it off regardless.
                        Picker("Turn memory", selection: $draft.turnMemory) {
                            ForEach(TurnMemory.allCases) { memory in Text(memory.title).tag(memory) }
                        }
                    }
                    Toggle("Show best Seed hint", isOn: $draft.hintsEnabled)
                }

                Section("Sound") {
                    Toggle("Sound effects", isOn: $soundEnabled)
                    Toggle("Music", isOn: $musicEnabled)
                }

                Section("About") {
                    Link("Terms of Use (EULA)", destination: AppLinks.termsOfUse)
                    Link("Privacy Policy", destination: AppLinks.privacyPolicy)
                }
            }
            .navigationTitle(isOnline ? "Online Match" : "Create Game")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: soundEnabled) { _, newValue in
                SoundManager.shared.isEnabled = newValue
            }
            .onChange(of: musicEnabled) { _, newValue in
                MusicManager.shared.isEnabled = newValue
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isOnline ? "Find Match" : "Start") {
                        if !isOnline { enforceFreeSeats() }
                        if onStart(draft) { dismiss() }
                    }
                    .fontWeight(.bold)
                }
            }
        }
    }

    @ViewBuilder
    private var seatSetup: some View {
        Text("PLAYER SEATS")
            .font(.caption.weight(.bold))
            .foregroundStyle(.secondary)

        ForEach(0..<draft.players, id: \.self) { player in
            if player == 0 {
                HStack {
                    seatLabel(player)
                    Spacer()
                    Text("YOU")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                }
            } else if !isFullGameUnlocked {
                Button(action: onUnlock) {
                    HStack {
                        seatLabel(player)
                        Spacer()
                        Label("AI · Human locked", systemImage: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("seat-\(player)-ai-control")
            } else {
                HStack {
                    seatLabel(player)
                    Spacer()
                    Picker("\(PlayerTheme.all[player].name) seat", selection: aiBinding(for: player)) {
                        Text("Human").tag(false)
                        Text("AI").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 160)
                    .accessibilityIdentifier("seat-\(player)-ai-control")
                }
            }
        }

        if humanOpponentSeats.isEmpty {
            Text("Turn off AI for an opponent to invite someone through Game Center.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if allOpponentsAreHuman {
            Button {
                guard isFullGameUnlocked else {
                    onUnlock()
                    return
                }
                onInvite?(onlineDraft)
            } label: {
                Label(inviteTitle, systemImage: "person.crop.circle.badge.plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(PlayerTheme.all[0].color)
            .disabled(onInvite == nil)
            .accessibilityIdentifier("invite-game-center")

            Text("Opens Game Center to invite friends or match with human opponents.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            Label(
                "Game Center games use human seats only. Turn AI off for every opponent to invite.",
                systemImage: "info.circle"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private var humanOpponentSeats: [Int] {
        (1..<draft.players).filter {
            !draft.aiSeats.indices.contains($0) || !draft.aiSeats[$0]
        }
    }

    private var allOpponentsAreHuman: Bool {
        humanOpponentSeats.count == max(0, draft.players - 1)
    }

    private var inviteTitle: String {
        draft.players == 2 ? "Invite Human via Game Center" : "Invite \(draft.players - 1) Humans via Game Center"
    }

    private var onlineDraft: GameSettings {
        var settings = draft
        settings.aiSeats = Array(repeating: false, count: settings.players)
        settings.turnMemory = .off
        return settings
    }

    private func aiBinding(for player: Int) -> Binding<Bool> {
        Binding(
            get: {
                draft.aiSeats.indices.contains(player) ? draft.aiSeats[player] : false
            },
            set: { value in
                while draft.aiSeats.count <= player { draft.aiSeats.append(false) }
                draft.aiSeats[player] = value
            }
        )
    }

    private func enforceFreeSeats() {
        guard !isFullGameUnlocked else { return }
        while draft.aiSeats.count < draft.players { draft.aiSeats.append(true) }
        for player in 1..<draft.players { draft.aiSeats[player] = true }
    }

    private func seatLabel(_ player: Int) -> some View {
        Label {
            Text(PlayerTheme.all[player].name)
        } icon: {
            Circle().fill(PlayerTheme.all[player].color).frame(width: 10, height: 10)
        }
    }
}
#Preview {
    GameSettingsView(
        store: GameStore(),
        isFullGameUnlocked: false,
        onStart: { _ in true },
        onUnlock: {}
    )
}
