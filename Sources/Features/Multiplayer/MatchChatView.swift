import GameKit
import SwiftUI

struct MatchChatView: View {
    let gameCenter: GameCenterService
    let matchID: String
    let matchTitle: String

    @State private var draft = ""
    @State private var isSending = false
    @State private var sendError: String?
    @FocusState private var isComposerFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if messages.isEmpty {
                ContentUnavailableView(
                    "No messages yet",
                    systemImage: "bubble.left.and.bubble.right",
                    description: Text("Say hello or talk strategy. Messages stay with this game.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(messages) { message in
                                ChatBubble(message: message, isMine: isMine(message))
                                    .id(message.id)
                            }
                        }
                        .padding(14)
                    }
                    .onAppear { scrollToBottom(proxy) }
                    .onChange(of: messages.count) { scrollToBottom(proxy) }
                }
            }

            composer
        }
        .background(AppTheme.backgroundGradient.ignoresSafeArea())
        .navigationTitle(matchTitle)
        .navigationBarTitleDisplayMode(.inline)
        .alert("Message not sent", isPresented: Binding(
            get: { sendError != nil },
            set: { if !$0 { sendError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(sendError ?? "")
        }
    }

    private var messages: [OnlineChatMessage] {
        gameCenter.chatMessages(for: matchID)
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Message", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.plain)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(AppTheme.panelRaised, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .focused($isComposerFocused)
                .accessibilityIdentifier("match-chat-field")

            Button(action: send) {
                Image(systemName: "arrow.up")
                    .font(.body.bold())
                    .frame(width: 40, height: 40)
                    .background(PlayerTheme.all[0].color, in: Circle())
                    .foregroundStyle(AppTheme.background)
            }
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSending)
            .accessibilityLabel("Send message")
        }
        .padding(12)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) { Divider().opacity(0.25) }
    }

    private func isMine(_ message: OnlineChatMessage) -> Bool {
        message.senderID == GKLocalPlayer.local.gamePlayerID || message.senderName == "You"
    }

    private func send() {
        let text = draft
        draft = ""
        isSending = true
        Task {
            do {
                try await gameCenter.sendChatMessage(text, in: matchID)
            } catch {
                draft = text
                sendError = error.localizedDescription
            }
            isSending = false
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        guard let last = messages.last else { return }
        withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(last.id, anchor: .bottom) }
    }
}

private struct ChatBubble: View {
    let message: OnlineChatMessage
    let isMine: Bool

    var body: some View {
        HStack {
            if isMine { Spacer(minLength: 48) }
            VStack(alignment: isMine ? .trailing : .leading, spacing: 4) {
                Text(isMine ? "You" : message.senderName)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(AppTheme.muted)
                Text(message.body)
                    .font(.body)
                    .foregroundStyle(AppTheme.ink)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 9)
                    .background(
                        isMine ? PlayerTheme.all[0].color.opacity(0.24) : AppTheme.panelRaised,
                        in: RoundedRectangle(cornerRadius: 15, style: .continuous)
                    )
                Text(message.sentAt, style: .time)
                    .font(.caption2)
                    .foregroundStyle(AppTheme.muted)
            }
            if !isMine { Spacer(minLength: 48) }
        }
        .accessibilityElement(children: .combine)
    }
}
