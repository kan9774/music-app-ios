import SwiftUI

private enum RootAlert: Identifiable {
    case error(String)
    case confirmReplacement(ValidatedConnection)

    var id: String {
        switch self {
        case .error(let message):
            return "error-\(message)"
        case .confirmReplacement:
            return "confirm-replacement"
        }
    }
}

struct RootView: View {
    @StateObject private var session = AppSession()
    @StateObject private var theme = ThemeStore()
    @State private var activeAlert: RootAlert?

    var body: some View {
        Group {
            if let configuration = session.configuration {
                MainView(configuration: configuration, session: session)
            } else {
                ConnectionView(session: session)
            }
        }
        .environmentObject(theme)
        .preferredColorScheme(.dark)
        .tint(theme.accent.color)
        .onOpenURL { url in
            handleIncoming(url)
        }
        .alert(item: $activeAlert) { item in
            switch item {
            case .error(let message):
                return Alert(
                    title: Text("No se pudo conectar"),
                    message: Text(message),
                    dismissButton: .default(Text("OK"))
                )
            case .confirmReplacement(let validated):
                return Alert(
                    title: Text("Reemplazar conexión"),
                    message: Text("Ya hay una conexión configurada. ¿Querés reemplazarla por la de este enlace?"),
                    primaryButton: .destructive(Text("Reemplazar")) {
                        apply(validated)
                    },
                    secondaryButton: .cancel(Text("Cancelar"))
                )
            }
        }
    }

    private func handleIncoming(_ url: URL) {
        Task {
            do {
                let validated = try await session.prepareConnection(from: url)
                await MainActor.run {
                    if session.hasConnection {
                        activeAlert = .confirmReplacement(validated)
                    } else {
                        apply(validated)
                    }
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    activeAlert = .error(message)
                }
            }
        }
    }

    private func apply(_ validated: ValidatedConnection) {
        Task {
            do {
                try await session.applyConnection(validated)
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    activeAlert = .error(message)
                }
            }
        }
    }
}
