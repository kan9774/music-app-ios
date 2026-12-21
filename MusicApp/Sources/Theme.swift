import SwiftUI

extension Color {
    /// Fondo casi negro (#0E0E0E).
    static let appBackground = Color(red: 14.0 / 255.0, green: 14.0 / 255.0, blue: 14.0 / 255.0)
    static let appBackgroundDark = Color(red: 14.0 / 255.0, green: 14.0 / 255.0, blue: 14.0 / 255.0)
    /// Acento verde (#09E35A).
    static let appAccent = Color(red: 9.0 / 255.0, green: 227.0 / 255.0, blue: 90.0 / 255.0)
    /// Bordes y separadores neutros (sin azul ni rojo).
    static let appLine = Color.white.opacity(0.14)
    static let appError = Color(red: 248.0 / 255.0, green: 113.0 / 255.0, blue: 113.0 / 255.0)
}

struct AppBackground: View {
    var body: some View {
        Color.appBackground
            .ignoresSafeArea()
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.appBackgroundDark)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color.appAccent.opacity(configuration.isPressed ? 0.75 : 1.0))
            .cornerRadius(12)
    }
}

struct CompactButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.appBackgroundDark)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.appAccent.opacity(configuration.isPressed ? 0.75 : 1.0))
            .cornerRadius(10)
    }
}

struct AppTextFieldModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color.white.opacity(0.06))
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
