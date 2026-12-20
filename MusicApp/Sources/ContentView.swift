import SwiftUI

struct ContentView: View {
    @StateObject private var player = AudioPlayerModel()
    @State private var urlString = ""

    private var buttonTitle: String {
        if case .playing = player.state {
            return "Pausar"
        }
        return "Reproducir"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Music App")
                .font(.largeTitle)
                .bold()

            TextField("URL de audio (http/https)", text: $urlString)
                .textFieldStyle(.roundedBorder)
                .keyboardType(.URL)
                .autocapitalization(.none)

            Button(buttonTitle) {
                player.toggle(urlString: urlString)
            }
            .buttonStyle(.borderedProminent)
            .frame(maxWidth: .infinity)

            statusView

            Spacer(minLength: 0)
        }
        .padding()
    }

    @ViewBuilder
    private var statusView: some View {
        switch player.state {
        case .idle:
            Text("Estado: listo").foregroundStyle(.secondary)
        case .loading:
            Text("Estado: cargando…").foregroundStyle(.secondary)
        case .playing:
            Text("Estado: reproduciendo").foregroundStyle(.green)
        case .paused:
            Text("Estado: en pausa").foregroundStyle(.orange)
        case .error(let message):
            Text("Error: \(message)")
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
