import SwiftUI

extension Color {
    static let appBackground = Color(red: 4.0 / 255.0, green: 1.0 / 255.0, blue: 69.0 / 255.0)
    static let appBackgroundDark = Color(red: 1.0 / 255.0, green: 0.0, blue: 28.0 / 255.0)
    static let appAccent = Color(red: 9.0 / 255.0, green: 227.0 / 255.0, blue: 90.0 / 255.0)
    static let appLine = Color(red: 219.0 / 255.0, green: 23.0 / 255.0, blue: 0.0)
    static let appError = Color(red: 248.0 / 255.0, green: 113.0 / 255.0, blue: 113.0 / 255.0)
}

struct AppBackground: View {
    var body: some View {
        LinearGradient(
            colors: [Color.appBackground, Color.appBackgroundDark],
            startPoint: .top,
            endPoint: .bottom
        )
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
            .background(Color.black.opacity(0.25))
            .foregroundStyle(Color.white)
            .cornerRadius(10)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.appLine.opacity(0.9), lineWidth: 1)
            )
    }
}

extension View {
    func appTextFieldStyle() -> some View {
        modifier(AppTextFieldModifier())
    }
}
