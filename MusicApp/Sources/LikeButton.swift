import SwiftUI

struct LikeButton: View {
    @EnvironmentObject private var theme: ThemeStore
    let track: Track
    var iconSize: CGFloat = 20
    var width: CGFloat = 36
    var height: CGFloat = 44
    @ObservedObject private var taste = TasteStore.shared

    var body: some View {
        let liked = taste.isLiked(track.id)
        Button {
            taste.toggleLike(track)
        } label: {
            Image(systemName: liked ? "heart.fill" : "heart")
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(liked ? theme.accent.color : Color.white.opacity(0.85))
                .frame(width: width, height: height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(liked ? "Quitar me gusta" : "Me gusta")
    }
}
