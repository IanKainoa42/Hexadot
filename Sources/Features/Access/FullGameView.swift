import SwiftUI

struct FullGameView: View {
    let access: GameAccessStore
    let onUnlocked: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    Image(systemName: "hexagon.fill")
                        .font(.system(size: 58, weight: .black))
                        .foregroundStyle(PlayerTheme.all[0].color)
                        .shadow(color: PlayerTheme.all[0].color.opacity(0.7), radius: 18)

                    VStack(spacing: 8) {
                        Text("UNLOCK FULL GAME")
                            .font(.title2.bold())
                        Text("Play without limits and bring every challenger to the board.")
                            .multilineTextAlignment(.center)
                            .foregroundStyle(AppTheme.muted)
                    }

                    VStack(alignment: .leading, spacing: 14) {
                        feature("Unlimited games every day", icon: "infinity")
                        feature("Two to four local human players", icon: "person.3.fill")
                        feature("Game Center matches with up to four humans", icon: "globe.americas.fill")
                        feature("One purchase — no subscription", icon: "checkmark.seal.fill")
                    }
                    .padding(18)
                    .panelStyle()

                    if access.isUnlocked {
                        Label("FULL GAME UNLOCKED", systemImage: "checkmark.seal.fill")
                            .font(.headline)
                            .foregroundStyle(PlayerTheme.all[2].color)

                        Button {
                            onUnlocked()
                            dismiss()
                        } label: {
                            Text("Continue Playing")
                                .fontWeight(.bold)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .tint(PlayerTheme.all[2].color)
                        .foregroundStyle(.black)
                    } else {
                        Button {
                            Task {
                                if await access.purchase() {
                                    onUnlocked()
                                    dismiss()
                                }
                            }
                        } label: {
                            HStack {
                                if access.isPurchasing { ProgressView().tint(.black) }
                                Text("Unlock for \(access.priceText)")
                                    .fontWeight(.bold)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .tint(PlayerTheme.all[0].color)
                        .foregroundStyle(.black)
                        .disabled(access.isPurchasing || access.isRestoring)

                        Button {
                            Task {
                                if await access.restorePurchases() {
                                    onUnlocked()
                                    dismiss()
                                }
                            }
                        } label: {
                            HStack {
                                if access.isRestoring { ProgressView() }
                                Text(access.isRestoring ? "Restoring…" : "Restore Purchases")
                            }
                        }
                        .disabled(access.isPurchasing || access.isRestoring)
                    }

                    if let error = access.errorMessage {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(PlayerTheme.all[1].color)
                            .multilineTextAlignment(.center)
                    }

                    VStack(spacing: 10) {
                        Text(access.isUnlocked
                             ? "Your one-time Full Game purchase is active on this device."
                             : "Full Game is a one-time purchase of \(access.priceText). It is not a subscription — nothing renews and nothing is billed again.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.muted)
                            .multilineTextAlignment(.center)

                        HStack(spacing: 18) {
                            Link("Terms of Use (EULA)", destination: AppLinks.termsOfUse)
                            Link("Privacy Policy", destination: AppLinks.privacyPolicy)
                        }
                        .font(.caption.weight(.semibold))
                    }
                    .padding(.top, 4)
                }
                .padding(24)
            }
            .background(AppTheme.backgroundGradient.ignoresSafeArea())
            .navigationTitle("Full Game")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Not Now") { dismiss() }
                }
            }
        }
    }

    private func feature(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(AppTheme.ink)
    }
}
