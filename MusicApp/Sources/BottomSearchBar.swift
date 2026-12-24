import SwiftUI

/// Barra de búsqueda inferior reutilizable. En las pestañas queda sobre la
/// barra de pestañas, sube con el teclado y avisa cuando está enfocada para
/// ocultar el mini reproductor mientras se escribe.
struct BottomSearchBar: View {
    @EnvironmentObject private var theme: ThemeStore
    @Binding var text: String
    var placeholder: String = "Buscar canciones"
    var onFocusChange: (Bool) -> Void = { _ in }

    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            searchField

            if focused {
                Button("Cancelar") {
                    cancelSearch()
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(theme.accent.color)
                .buttonStyle(.plain)
                .accessibilityLabel("Cancelar búsqueda")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.appBackground)
        .onChange(of: focused) { value in
            onFocusChange(value)
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField(placeholder, text: $text)
                .foregroundStyle(.white)
                .tint(theme.accent.color)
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
                .fill(Color.appSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.appLine, lineWidth: 1)
        )
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func cancelSearch() {
        text = ""
        focused = false
        onFocusChange(false)
    }
}

/// Barra de búsqueda superior para las pantallas que buscan en la PC.
/// Mantiene el botón «Cancelar» y el teclado se cierra al desplazar la lista.
struct TopSearchBar: View {
    @EnvironmentObject private var theme: ThemeStore
    @Binding var text: String
    var placeholder: String = "Buscar canciones"
    var onFocusChange: (Bool) -> Void = { _ in }

    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            searchField

            if focused || !text.isEmpty {
                Button("Cancelar") {
                    cancelSearch()
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(theme.accent.color)
                .buttonStyle(.plain)
                .accessibilityLabel("Cancelar búsqueda")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.appBackground)
        .onChange(of: focused) { value in
            onFocusChange(value)
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField(placeholder, text: $text)
                .foregroundStyle(.white)
                .tint(theme.accent.color)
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
                .fill(Color.appSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.appLine, lineWidth: 1)
        )
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func cancelSearch() {
        text = ""
        focused = false
        onFocusChange(false)
    }
}
