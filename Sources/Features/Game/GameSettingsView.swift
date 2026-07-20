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
                Section("Match") {
                    Picker("Players", selection: $draft.players) {
                        Text("2").tag(2)
                        Text("3").tag(3)
                        Text("4").tag(4)
                    }
                    Picker("Board", selection: $draft.boardSize) {
                        ForEach(BoardSize.allCases) { size in Text(size.title).tag(size) }
                    }
                    Picker("Capture", selection: $draft.captureMode) {
                        ForEach(CaptureMode.allCases) { mode in Text(mode.title).tag(mode) }
                    }
                    Picker("Terrain", selection: $draft.terrain) {
                        ForEach(TerrainMode.allCases) { terrain in Text(terrain.title).tag(terrain) }
                    }
                }

                Section("Pace") {
                    Picker("Cascade speed", selection: $draft.speed) {
                        ForEach(GameSpeed.allCases) { speed in Text(speed.title).tag(speed) }
                    }
                    Picker("Turn memory", selection: $draft.turnMemory) {
                        ForEach(TurnMemory.allCases) { memory in Text(memory.title).tag(memory) }
                    }
                    Toggle("Show best Seed hint", isOn: $draft.hintsEnabled)
                }

                Section("Sound") {
                    Toggle("Sound effects", isOn: $soundEnabled)
                    Toggle("Music", isOn: $musicEnabled)
                }

                Section("Seats") {
                    ForEach(0..<draft.players, id: \.self) { player in
                        if player > 0, !isFullGameUnlocked {
                            Button(action: onUnlock) {
                                HStack {
                                    seatLabel(player)
                                    Spacer()
                                    Label("AI · Full Game", systemImage: "lock.fill")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                        } else {
                            Toggle(isOn: aiBinding(for: player)) {
                                seatLabel(player)
                            }
                        }
                    }
                    Text("On means AI. Off means a local human seat.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("About") {
                    Link("Terms of Use (EULA)", destination: AppLinks.termsOfUse)
                    Link("Privacy Policy", destination: AppLinks.privacyPolicy)
                }
            }
            .navigationTitle("New Game")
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
                    Button("Start") {
                        enforceFreeSeats()
                        if onStart(draft) { dismiss() }
                    }
                    .fontWeight(.bold)
                }
            }
        }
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
