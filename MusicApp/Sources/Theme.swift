import SwiftUI

/// Opciones de acento de la app. El orden es el que se muestra en Ajustes.
enum AccentOption: String, CaseIterable, Identifiable {
    case coral
    case blue
    case magenta
    case green

    var id: String { rawValue }

    var title: String {
        switch self {
        case .coral: return "Coral"
        case .blue: return "Azul"
        case .magenta: return "Magenta"
        case .green: return "Verde"
        }
    }

    var color: Color {
        switch self {
        case .coral: return Color(hex: 0xFF5522)
        case .blue: return Color(hex: 0x2E83FF)
        case .magenta: return Color(hex: 0xFF007A)
        case .green: return Color(hex: 0x09E35A)
        }
    }
}

/// Fuente única de la paleta y del acento elegido.
final class ThemeStore: ObservableObject {
    static let storageKey = "app.accent.option"

    @Published var accent: AccentOption {
        didSet {
            guard accent != oldValue else { return }
            UserDefaults.standard.set(accent.rawValue, forKey: Self.storageKey)
        }
    }

    init() {
        let saved = UserDefaults.standard.string(forKey: Self.storageKey)
        accent = saved.flatMap(AccentOption.init(rawValue:)) ?? .coral
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0
        )
    }

    // Fondo y superficies.
    static let appBackground = Color(hex: 0x0D0D0D)
    static let appBackgroundDark = Color(hex: 0x0D0D0D)
    static let appSurface = Color(hex: 0x181818)
    static let appSurfaceElevated = Color(hex: 0x262626)
    /// Texto e íconos que van sobre el color de acento.
    static let appOnAccent = Color(hex: 0x0D0D0D)

    // Líneas, pistas y sombras.
    static let appLine = Color.white.opacity(0.14)
    static let appTrack = Color.white.opacity(0.22)
    static let appShadow = Color.black.opacity(0.45)
    static let appArtworkOverlay = Color.black.opacity(0.25)

    // Estados fijos, independientes del acento elegido.
    /// Verde fijo para ✓ (descargas completas).
    static let appSuccess = Color(hex: 0x09E35A)
    /// Amarillo fijo para ⚠ (advertencias).
    static let appWarning = Color(hex: 0xFFD60A)
    static let appError = Color(hex: 0xF87171)

    /// Acento por defecto; las vistas usan el acento del `ThemeStore`.
    static let appAccent = AccentOption.coral.color

    /// Degradados de las tarjetas de Explorar (colores de portada, no de acento).
    static func exploreGenreGradient(for id: String) -> [Color] {
        switch id {
        case "rioplatense":
            return [Color(hex: 0x1A709E), Color(hex: 0x082E45)]
        case "rock":
            return [Color(hex: 0x8C2629), Color(hex: 0x380F14)]
        case "pop":
            return [Color(hex: 0x9E367A), Color(hex: 0x401233)]
        case "latina":
            return [Color(hex: 0xC75C14), Color(hex: 0x4F1F08)]
        case "electronica":
            return [Color(hex: 0x3059C7), Color(hex: 0x121F52)]
        case "urbana":
            return [Color(hex: 0x4A4A57), Color(hex: 0x1A1A21)]
        case "folclore":
            return [Color(hex: 0x4D7529), Color(hex: 0x1C2E0F)]
        default:
            return [Color(hex: 0x296161), Color(hex: 0x0F2626)]
        }
    }
}

struct AppBackground: View {
    var body: some View {
        Color.appBackground
            .ignoresSafeArea()
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @EnvironmentObject private var theme: ThemeStore

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.appOnAccent)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(theme.accent.color.opacity(configuration.isPressed ? 0.75 : 1.0))
            .cornerRadius(12)
    }
}

struct CompactButtonStyle: ButtonStyle {
    @EnvironmentObject private var theme: ThemeStore

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.appOnAccent)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(theme.accent.color.opacity(configuration.isPressed ? 0.75 : 1.0))
            .cornerRadius(10)
    }
}

struct AppTextFieldModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color.appSurface)
            .foregroundStyle(Color.white)
            .cornerRadius(10)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.appLine, lineWidth: 1)
            )
    }
}

extension View {
    func appTextFieldStyle() -> some View {
        modifier(AppTextFieldModifier())
    }
}
