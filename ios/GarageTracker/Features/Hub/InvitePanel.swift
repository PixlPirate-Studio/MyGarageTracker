import SwiftUI
import UIKit

/// The invite you hand someone: a code to type, a QR code to scan, and a
/// link to send. Works the same for iCloud families and your own server.
struct InvitePanel: View {
    @Environment(AppModel.self) private var app
    let invite: Invite
    var onWatch: (() -> Void)? = nil
    var onDone: () -> Void
    @State private var copied = false

    private var first: String {
        let n = invite.name.split(separator: " ").first.map(String.init) ?? invite.name
        return n.isEmpty || n == "them" ? "them" : n
    }
    private var titleName: String { first == "them" ? "your person" : first }
    private var hasCode: Bool { !invite.code.isEmpty && !invite.code.hasPrefix("https://") }
    private var isServerInvite: Bool { invite.link == nil && !invite.code.hasPrefix("https://") }
    private var groupName: String { invite.groupName ?? "the family" }
    private var hours: Int { max(1, invite.expiresIn / 3600) }

    var body: some View {
        VStack(spacing: 14) {
            header
            if hasCode { codeCard }
            if let link = app.inviteLink(invite) { qrCard(link) }
            howToCard
            if let link = app.shareLink(invite) { shareButton(link) }
            if let onWatch { InviteWatchCard(action: onWatch) }
            Button("Done", action: onDone)
                .font(.rounded(15, .semibold))
                .foregroundStyle(Color.navy)
                .padding(.vertical, 6)
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            Image(systemName: "person.2.badge.plus.fill")
                .font(.system(size: 26, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Color.brand)
                .frame(width: 64, height: 64)
                .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            Text("Invite \(titleName)")
                .font(.rounded(26, .bold))
                .multilineTextAlignment(.center)
            Text("Send this so \(first) can join \(groupName), see everyone on the map and share where they are.")
                .font(.rounded(14))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }

    private var codeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(AddPersonFlow.pretty(invite.code))
                    .font(.system(size: 30, weight: .bold, design: .monospaced))
                    .tracking(2)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .foregroundStyle(Color.navy)
                    .textSelection(.enabled)
                    .accessibilityLabel("Code \(invite.code.map(String.init).joined(separator: " "))")
                Spacer(minLength: 8)
                Button {
                    UIPasteboard.general.string = AddPersonFlow.pretty(invite.code)
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    withAnimation { copied = true }
                    Task { try? await Task.sleep(for: .seconds(2)); withAnimation { copied = false } }
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.rounded(13, .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.hubBackground, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            Label(isServerInvite ? "Single use · Expires in \(hours) hours" : "Code works for \(hours) hours · the link keeps working",
                  systemImage: "timer")
                .font(.rounded(12, .semibold))
                .foregroundStyle(Color.brand)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.brand.opacity(0.1), in: Capsule())
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func qrCard(_ link: URL) -> some View {
        VStack(spacing: 10) {
            if let qr = QRCode.image(for: link.absoluteString, correction: "H") {
                ZStack {
                    Image(uiImage: qr)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                    Image("AppIconImage")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 38, height: 38)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .padding(4)
                        .background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityHidden(true)
                }
                .frame(width: 170, height: 170)
                .padding(12)
                .background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: .black.opacity(0.06), radius: 6, y: 2)
                .accessibilityLabel("QR code to join")
            }
            Text("Together? \(first.capitalized) can scan this with their iPhone's Camera.")
                .font(.rounded(12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var howToCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("HOW TO JOIN").font(.rounded(11, .bold)).foregroundStyle(.secondary)
            step("iphone", "Get GarageTracker", "Install the free app on \(first == "them" ? "their" : first + "'s") iPhone.")
            step("link", "Tap the link or scan", hasCode
                 ? "Open your invite, scan the QR code, or tap \"Have an invite code?\" and enter \(AddPersonFlow.pretty(invite.code))."
                 : "Open the invite you send, or scan the QR code.")
            step("checkmark.circle.fill", "That's it", "\(first.capitalized) shows up on your map once they share their location.")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func step(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.brand)
                .frame(width: 30, height: 30)
                .background(Color.brand.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.rounded(15, .semibold))
                Text(text).font(.rounded(13)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }

    private func shareButton(_ link: URL) -> some View {
        let code = hasCode ? " Or enter code \(AddPersonFlow.pretty(invite.code)) in the app." : ""
        return ShareLink(
            item: link,
            subject: Text("Join \(groupName) on GarageTracker"),
            message: Text("Join \(groupName) on GarageTracker so we can see each other on the map. Install the free app, then tap this link.\(code)"),
            preview: SharePreview("Join \(groupName) on GarageTracker", image: Image("AppIconImage"))
        ) {
            Label("Share invite", systemImage: "square.and.arrow.up")
        }
        .buttonStyle(.pill(.brand))
    }
}

/// "No iPhone? Use an Apple Watch."
struct InviteWatchCard: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "applewatch.radiowaves.left.and.right")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(Color.brand.gradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text("No iPhone? Use an Apple Watch").font(.rounded(15, .bold)).foregroundStyle(.primary)
                    Text("Great for kids and grandparents. A cellular Apple Watch shares where they are on its own.")
                        .font(.rounded(12)).foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(.tertiary)
            }
            .padding(13)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.brand.opacity(0.3), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
