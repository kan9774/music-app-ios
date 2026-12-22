import SwiftUI

/// Barra de búsqueda inferior reutilizable. En las pestañas queda sobre la
/// barra de pestañas, sube con el teclado y avisa cuando está enfocada para
/// ocultar el mini reproductor mientras se escribe.
struct BottomSearchBar: View {
    @Binding var text: String
    var placeholder: String = "Buscar canciones"
    var onFocusChange: (Bool) -> Void = { _ in }

    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField(placeholder, text: $text)
                .foregroundStyle(.white)
                .tint(Color.appAccent)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                .focused($focused)
                .submitLabel(.search)
                .onSubmit {
                    focused = false
                }
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Limpiar búsqueda")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.appLine, lineWidth: 1)
        )
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.appBackground)
        .onChange(of: focused) { value in
            onFocusChange(value)
        }
    }
}
