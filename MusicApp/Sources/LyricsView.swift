import SwiftUI

struct LyricsCardView: View {
    let lines: [LyricLine]
    @ObservedObject var playback: PlaybackClock
    let onSeek: (Double) -> Void
    let onOpenFullScreen: () -> Void

    private var isTimed: Bool {
        LyricsTiming.isTimed(lines)
    }

    private var currentIndex: Int? {
        LyricsTiming.currentIndex(in: lines, at: playback.currentTime)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Letra")
                    .font(.headline)
                    .foregroundStyle(.white)
                Spacer()
                Button(action: onOpenFullScreen) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Abrir letra a pantalla completa")
            }

            if isTimed {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                                Button {
                                    if let time = line.time {
                                        onSeek(time)
                                    }
                                } label: {
                                    Text(line.text)
                                        .font(index == currentIndex ? .title3.bold() : .subheadline)
                                        .foregroundStyle(index == currentIndex ? Color.white : Color.white.opacity(0.45))
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .id(line.id)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .frame(height: 210)
                    .onChange(of: currentIndex) { newIndex in
                        guard let newIndex = newIndex, lines.indices.contains(newIndex) else { return }
                        withAnimation(.easeInOut(duration: 0.25)) {
                            proxy.scrollTo(lines[newIndex].id, anchor: .center)
                        }
                    }
                }
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(lines) { line in
                            Text(line.text)
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.8))
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(height: 210)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.10))
        )
    }
}

struct LyricsView: View {
    let lines: [LyricLine]
    let title: String
    let artist: String
    let artworkColor: Color?
    @ObservedObject var playback: PlaybackClock
    let onSeek: (Double) -> Void
    @Environment(\.dismiss) private var dismiss

    private var isTimed: Bool {
        LyricsTiming.isTimed(lines)
    }

    private var currentIndex: Int? {
        LyricsTiming.currentIndex(in: lines, at: playback.currentTime)
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    artworkColor ?? Color.appBackground,
                    Color.appBackground,
                    Color.black
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                header

                if isTimed {
                    timedContent
                } else {
                    plainContent
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack {
            Text(title)
                .font(.headline)
                .foregroundStyle(.white)
                .lineLimit(1)
            Spacer(minLength: 8)
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Cerrar letra")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var timedContent: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(artist)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.6))

                    ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                        Button {
                            if let time = line.time {
                                onSeek(time)
                            }
                        } label: {
                            Text(line.text)
                                .font(index == currentIndex ? .title2.bold() : .title3)
                                .foregroundStyle(index == currentIndex ? Color.white : Color.white.opacity(0.35))
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(line.id)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 120)
            }
            .onAppear {
                guard let currentIndex = currentIndex, lines.indices.contains(currentIndex) else { return }
                DispatchQueue.main.async {
                    proxy.scrollTo(lines[currentIndex].id, anchor: .center)
                }
            }
            .onChange(of: currentIndex) { newIndex in
                guard let newIndex = newIndex, lines.indices.contains(newIndex) else { return }
                withAnimation(.easeInOut(duration: 0.25)) {
                    proxy.scrollTo(lines[newIndex].id, anchor: .center)
                }
            }
        }
    }

    private var plainContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(artist)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.6))
                ForEach(lines) { line in
                    Text(line.text)
                        .font(.title3.weight(.medium))
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
    }
}
