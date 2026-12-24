import SwiftUI

struct ActivityView: View {
    @EnvironmentObject private var theme: ThemeStore
    @ObservedObject private var taste = TasteStore.shared

    private var entries: [TrackTaste] {
        taste.activityEntries
    }

    var body: some View {
        ZStack {
            AppBackground()

            if entries.isEmpty {
                Text("Todavía no hay actividad registrada.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(.top, 32)
            } else {
                List {
                    Section("Resumen") {
                        LabeledContent("Me gusta", value: "\(taste.likedCount)")
                        LabeledContent("Reproducciones", value: "\(taste.totalPlayCount)")
                        LabeledContent("Salteos", value: "\(taste.totalSkipCount)")
                    }

                    Section("Temas") {
                        ForEach(entries) { entry in
                            activityRow(entry)
                                .listRowBackground(Color.clear)
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
        }
        .navigationTitle("Mi actividad")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.appBackground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }

    private func activityRow(_ entry: TrackTaste) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(entry.title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if entry.isLiked {
                    Image(systemName: "heart.fill")
                        .font(.caption)
                        .foregroundStyle(theme.accent.color)
                }
            }

            if let artist = entry.artist, !artist.isEmpty {
                Text(artist)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Text("Escuchado: \(entry.playCount) · Salteado: \(entry.skipCount)")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.85))
                .monospacedDigit()

            if let details = metadataText(entry) {
                Text(details)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            if let date = entry.lastActivityAt {
                Text("Última actividad: \(date.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func metadataText(_ entry: TrackTaste) -> String? {
        let parts = [entry.album, entry.genre].compactMap { value -> String? in
            guard let value = value, !value.isEmpty else { return nil }
            return value
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
