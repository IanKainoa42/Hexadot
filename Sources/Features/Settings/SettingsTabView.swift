import SwiftUI

/// Persistent app-wide defaults: board rules, pace, sound, and legal links.
/// These apply to every future New Game (local or online) — an in-progress game
/// is unaffected, since `GameSettings` is captured by value at New Game time.
struct SettingsTabView: View {
    let preferences: AppPreferencesStore
    @AppStorage(SoundManager.enabledKey) private var soundEnabled = true
    @AppStorage(MusicManager.enabledKey) private var musicEnabled = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Board", selection: Binding(
                        get: { preferences.boardSize },
                        set: { preferences.boardSize = $0 }
                    )) {
                        ForEach(BoardSize.allCases) { size in Text(size.title).tag(size) }
                    }
                    Picker("Terrain", selection: Binding(
                        get: { preferences.terrain },
                        set: { preferences.terrain = $0 }
                    )) {
                        ForEach(TerrainMode.allCases) { terrain in Text(terrain.title).tag(terrain) }
                    }
                } header: {
                    Text("Match Rules")
                } footer: {
                    Text("Applies to your next new game. Games already in progress are unaffected.")
                }

                Section("Pace") {
                    Picker("Turn memory", selection: Binding(
                        get: { preferences.turnMemory },
                        set: { preferences.turnMemory = $0 }
                    )) {
                        ForEach(TurnMemory.allCases) { memory in Text(memory.title).tag(memory) }
                    }
                    Toggle("Show best Seed hint", isOn: Binding(
                        get: { preferences.hintsEnabled },
                        set: { preferences.hintsEnabled = $0 }
                    ))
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
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.large)
            .onChange(of: soundEnabled) { _, newValue in
                SoundManager.shared.isEnabled = newValue
            }
            .onChange(of: musicEnabled) { _, newValue in
                MusicManager.shared.isEnabled = newValue
            }
        }
    }
}

#Preview {
    SettingsTabView(preferences: AppPreferencesStore())
        .preferredColorScheme(.dark)
}
