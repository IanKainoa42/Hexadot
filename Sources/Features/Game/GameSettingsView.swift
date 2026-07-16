import SwiftUI

struct GameSettingsView: View {
    let store: GameStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft: GameSettings

    init(store: GameStore) {
        self.store = store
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

                Section("Seats") {
                    ForEach(0..<draft.players, id: \.self) { player in
                        Toggle(isOn: aiBinding(for: player)) {
                            Label {
                                Text(PlayerTheme.all[player].name)
                            } icon: {
                                Circle().fill(PlayerTheme.all[player].color).frame(width: 10, height: 10)
                            }
                        }
                    }
                    Text("On means AI. Off means a local human seat.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("New Game")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start") {
                        store.newGame(settings: draft)
                        dismiss()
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
}
#Preview {
    GameSettingsView(store: GameStore())
}
