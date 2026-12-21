import SwiftUI

struct RootView: View {
    @StateObject private var session = AppSession()

    var body: some View {
        Group {
            if let configuration = session.configuration {
                LibraryView(configuration: configuration, session: session)
            } else {
                ConnectionView(session: session)
            }
        }
        .preferredColorScheme(.dark)
        .tint(Color.appAccent)
    }
}
