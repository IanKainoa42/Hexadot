import SwiftUI

struct GameSettingsView: View {
    let store: GameStore
    let isFullGameUnlocked: Bool
    let onStart: (GameSettings) -> Bool
    let onUnlock: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft: GameSettings
    @AppStorage(SoundManager.enabledKey) private var soundEnabled = true
    @AppStorage(MusicManager.enabledKey) private var musicEnabled = true

    init(
        store: GameStore,
        isFullGameUnlocked: Bool,
        onStart: @escaping (GameSettings) -> Bool,
        onUnlock: @escaping () -> Void
    ) {
        self.store = store
        self.isFullGameUnlocked = isFullGameUnlocked
        self.onStart = onStart
        self.onUnlock = onUnlock
        _draft = State(initialValue: store.settings)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Everyone plays on this device")
                                .font(.headline)
                            Text("Pass the device between local people. Computers take their own turns.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "iphone.gen3.radiowaves.left.and.right")
                            .foregroundStyle(PlayerTheme.all[0].color)
                    }
                }

                Section {
                    seatSetup
                } header: {
                    Text("Local Players")
                } footer: {
                    Text("Tap a player type to replace a local person with a computer, or a computer with a local person.")
                }

                Section("Match Rules") {
                    Picker("Board", selection: $draft.boardSize) {
                        ForEach(BoardSize.allCases) { size in Text(size.title).tag(size) }
                    }
                    Picker("Terrain", selection: $draft.terrain) {
                        ForEach(TerrainMode.allCases) { terrain in Text(terrain.title).tag(terrain) }
                    }
                }

                Section("Pace") {
                    Picker("Turn memory", selection: $draft.turnMemory) {
                        ForEach(TurnMemory.allCases) { memory in Text(memory.title).tag(memory) }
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
            .navigationTitle("Local Game")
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
                    Button("Start Local Game") {
                        enforceFreeSeats()
                        if onStart(draft) { dismiss() }
                    }
                    .fontWeight(.bold)
                }
            }
        }
    }

    @ViewBuilder
    private var seatSetup: some View {
        ForEach(0..<draft.players, id: \.self) { player in
            HStack(spacing: 12) {
                seatLabel(player)
                Spacer(minLength: 8)
                if player == 0 {
                    Label("Local Person · You", systemImage: "person.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                } else if !isFullGameUnlocked {
                    Button(action: onUnlock) {
                        Label("Computer (AI)", systemImage: "lock.fill")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.borderless)
                    .accessibilityHint("Unlock Full Game to change this seat to a local person.")
                    .accessibilityIdentifier("seat-\(player)-type-control")
                } else {
                    Picker("\(seatName(player)) type", selection: aiBinding(for: player)) {
                        Label("Local Person", systemImage: "person.fill").tag(false)
                        Label("Computer (AI)", systemImage: "cpu").tag(true)
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .accessibilityLabel("\(seatName(player)) player type")
                    .accessibilityValue(aiBinding(for: player).wrappedValue ? "Computer (AI)" : "Local Person")
                    .accessibilityIdentifier("seat-\(player)-type-control")
                }
            }
        }

        HStack(spacing: 16) {
            if draft.players < PlayerTheme.all.count {
                Button {
                    addPlayer(isAI: false)
                } label: {
                    Label(
                        "Add Person",
                        systemImage: isFullGameUnlocked ? "person.badge.plus" : "lock.fill"
                    )
                }
                .accessibilityIdentifier("add-local-person")

                Button {
                    addPlayer(isAI: true)
                } label: {
                    Label("Add AI", systemImage: "cpu")
                }
                .accessibilityIdentifier("add-local-ai")
            }

            if draft.players > 2 {
                Button(role: .destructive) {
                    removeLastPlayer()
                } label: {
                    Label("Remove \(seatName(draft.players - 1))", systemImage: "person.badge.minus")
                }
                .accessibilityIdentifier("remove-local-player")
            }
        }
        .buttonStyle(.borderless)
    }

    private func aiBinding(for player: Int) -> Binding<Bool> {
        Binding(
            get: {
                draft.aiSeats.indices.contains(player) ? draft.aiSeats[player] : false
            },
            set: { value in
                var updated = draft
                while updated.aiSeats.count <= player { updated.aiSeats.append(false) }
                updated.aiSeats[player] = value
                draft = updated
            }
        )
    }

    private func enforceFreeSeats() {
        guard !isFullGameUnlocked else { return }
        while draft.aiSeats.count < draft.players { draft.aiSeats.append(true) }
        for player in 1..<draft.players { draft.aiSeats[player] = true }
    }

    private func addPlayer(isAI: Bool) {
        guard draft.players < PlayerTheme.all.count else { return }
        if !isAI, !isFullGameUnlocked {
            onUnlock()
            return
        }
        var updated = draft
        let newPlayer = updated.players
        while updated.aiSeats.count <= newPlayer { updated.aiSeats.append(true) }
        updated.aiSeats[newPlayer] = isAI
        updated.players += 1
        draft = updated
    }

    private func removeLastPlayer() {
        guard draft.players > 2 else { return }
        var updated = draft
        updated.players -= 1
        if updated.aiSeats.count > updated.players {
            updated.aiSeats.removeSubrange(updated.players...)
        }
        draft = updated
    }

    private func seatName(_ player: Int) -> String {
        "Player \(player + 1)"
    }

    private func seatLabel(_ player: Int) -> some View {
        HStack(spacing: 9) {
            Circle()
                .fill(PlayerTheme.all[player].color)
                .frame(width: 11, height: 11)
            VStack(alignment: .leading, spacing: 1) {
                Text(seatName(player))
                    .font(.subheadline.weight(.semibold))
                Text(PlayerTheme.all[player].name)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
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
