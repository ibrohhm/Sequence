import SwiftUI

/// The "From Slack" strip above a note linked to a Slack thread (mockup frame 18).
struct SlackNoteBar: View {
    @EnvironmentObject var model: AppModel
    let info: SlackNoteInfo

    var body: some View {
        HStack(spacing: 10) {
            Text("#").font(.system(size: 15, weight: .semibold)).foregroundStyle(model.theme.subtitleText)
            VStack(alignment: .leading, spacing: 2) {
                Text(headline).font(.system(size: 12, weight: .semibold)).foregroundStyle(model.theme.strongText).lineLimit(1)
                if let new = info.newReplies, new > 0 {
                    Text("since you last opened this note").font(.system(size: 11)).foregroundStyle(model.theme.subtitleText)
                }
            }
            Spacer(minLength: 0)
            if let new = info.newReplies, new > 0 {
                Text("\(new) new").font(.system(size: 11, weight: .medium)).foregroundStyle(model.theme.attentionText)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 5).fill(model.theme.attentionFill))
            }
            Button {
                if let url = URL(string: info.permalink) { NSWorkspace.shared.open(url) }
            } label: {
                Text("Open thread ↗").font(.system(size: 12, weight: .medium)).foregroundStyle(model.theme.strongText)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 7).stroke(model.theme.outlineStroke))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 9).fill(model.theme.cardBackground))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(model.theme.cardBorder))
        .frame(maxWidth: 720)
        .padding(.horizontal, 24).padding(.top, 16)
    }

    private var headline: String {
        var parts = ["From Slack"]
        if let channel = info.channel { parts.append(channel) }
        if let number = info.number { parts.append("Task #\(number)") }
        return parts.joined(separator: "  ·  ")
    }
}
