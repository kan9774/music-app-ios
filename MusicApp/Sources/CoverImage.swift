import SwiftUI

struct CoverImage: View {
    let track: Track
    let pixelSize: Int
    let displaySize: CGFloat
    let configuration: ServerConfiguration

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Rectangle()
                .fill(Color.black.opacity(0.25))
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: max(14, displaySize * 0.32), weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: displaySize, height: displaySize)
        .clipped()
        .task(id: "\(track.id)-\(track.revision ?? 0)-\(pixelSize)") {
            image = await CoverCache.shared.image(for: track, size: pixelSize, configuration: configuration)
        }
    }
}
