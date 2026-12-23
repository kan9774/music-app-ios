import Foundation

/// Catálogo propio de Explorar: géneros y subgéneros con los que se arma la
/// consulta de `GET /api/v1/search?mode=explore`. No viene del servidor.
enum ExploreCatalog {
    static let genres: [ExploreGenre] = [
        ExploreGenre(
            id: "rioplatense",
            name: "Rioplatense",
            subgenres: [
                ExploreSubgenre(id: "rock-uruguayo", name: "Rock uruguayo", searchTerm: "rock uruguayo"),
                ExploreSubgenre(id: "candombe", name: "Candombe", searchTerm: "candombe"),
                ExploreSubgenre(id: "murga", name: "Murga", searchTerm: "murga"),
                ExploreSubgenre(id: "cumbia", name: "Cumbia", searchTerm: "cumbia"),
                ExploreSubgenre(id: "tango", name: "Tango", searchTerm: "tango")
            ],
            showsLanguageFilter: false
        ),
        ExploreGenre(
            id: "rock",
            name: "Rock",
            subgenres: [
                ExploreSubgenre(id: "rock-clasico", name: "Clásico", searchTerm: "rock clásico"),
                ExploreSubgenre(id: "rock-alternativo", name: "Alternativo", searchTerm: "rock alternativo"),
                ExploreSubgenre(id: "rock-punk", name: "Punk", searchTerm: "punk rock"),
                ExploreSubgenre(id: "rock-metal", name: "Metal", searchTerm: "heavy metal"),
                ExploreSubgenre(id: "rock-progresivo", name: "Progresivo", searchTerm: "rock progresivo")
            ],
            showsLanguageFilter: true
        ),
        ExploreGenre(
            id: "pop",
            name: "Pop",
            subgenres: [
                ExploreSubgenre(id: "pop-actual", name: "Actual", searchTerm: "pop actual"),
                ExploreSubgenre(id: "pop-clasicos", name: "Clásicos", searchTerm: "pop clásico"),
                ExploreSubgenre(id: "pop-indie", name: "Indie", searchTerm: "indie pop"),
                ExploreSubgenre(id: "pop-baladas", name: "Baladas", searchTerm: "baladas pop")
            ],
            showsLanguageFilter: true
        ),
        ExploreGenre(
            id: "latina",
            name: "Latina",
            subgenres: [
                ExploreSubgenre(id: "salsa", name: "Salsa", searchTerm: "salsa"),
                ExploreSubgenre(id: "bachata", name: "Bachata", searchTerm: "bachata"),
                ExploreSubgenre(id: "reggaeton", name: "Reggaetón", searchTerm: "reggaetón"),
                ExploreSubgenre(id: "merengue", name: "Merengue", searchTerm: "merengue"),
                ExploreSubgenre(id: "bolero", name: "Bolero", searchTerm: "bolero")
            ],
            showsLanguageFilter: true
        ),
        ExploreGenre(
            id: "electronica",
            name: "Electrónica",
            subgenres: [
                ExploreSubgenre(id: "house", name: "House", searchTerm: "música house"),
                ExploreSubgenre(id: "techno", name: "Techno", searchTerm: "techno"),
                ExploreSubgenre(id: "trance", name: "Trance", searchTerm: "trance"),
                ExploreSubgenre(id: "dance", name: "Dance", searchTerm: "música dance")
            ],
            showsLanguageFilter: true
        ),
        ExploreGenre(
            id: "urbana",
            name: "Urbana",
            subgenres: [
                ExploreSubgenre(id: "rap", name: "Rap", searchTerm: "rap"),
                ExploreSubgenre(id: "hip-hop", name: "Hip hop", searchTerm: "hip hop"),
                ExploreSubgenre(id: "trap", name: "Trap", searchTerm: "trap"),
                ExploreSubgenre(id: "freestyle", name: "Freestyle", searchTerm: "freestyle rap")
            ],
            showsLanguageFilter: true
        ),
        ExploreGenre(
            id: "folclore",
            name: "Folclore",
            subgenres: [
                ExploreSubgenre(id: "zamba", name: "Zamba", searchTerm: "zamba"),
                ExploreSubgenre(id: "chacarera", name: "Chacarera", searchTerm: "chacarera"),
                ExploreSubgenre(id: "milonga", name: "Milonga", searchTerm: "milonga"),
                ExploreSubgenre(id: "chamame", name: "Chamamé", searchTerm: "chamamé")
            ],
            showsLanguageFilter: false
        ),
        ExploreGenre(
            id: "jazz-y-blues",
            name: "Jazz y blues",
            subgenres: [
                ExploreSubgenre(id: "jazz", name: "Jazz", searchTerm: "jazz"),
                ExploreSubgenre(id: "blues", name: "Blues", searchTerm: "blues"),
                ExploreSubgenre(id: "soul", name: "Soul", searchTerm: "soul"),
                ExploreSubgenre(id: "funk", name: "Funk", searchTerm: "funk")
            ],
            showsLanguageFilter: true
        )
    ]

    static func query(
        for subgenre: ExploreSubgenre,
        language: ExploreLanguage,
        in genre: ExploreGenre
    ) -> String {
        var components = [subgenre.searchTerm]
        if genre.showsLanguageFilter, let suffix = language.querySuffix {
            components.append(suffix)
        }
        return components.joined(separator: " ")
    }
}

struct ExploreGenre: Identifiable, Equatable {
    let id: String
    let name: String
    let subgenres: [ExploreSubgenre]
    let showsLanguageFilter: Bool
}

struct ExploreSubgenre: Identifiable, Equatable {
    let id: String
    let name: String
    /// Incluye el género cuando el nombre del subgénero por sí solo es ambiguo
    /// (por ejemplo «rock clásico»).
    let searchTerm: String
}

enum ExploreLanguage: String, CaseIterable, Identifiable {
    case all = "Todos"
    case spanish = "Español"
    case english = "Inglés"

    var id: String { rawValue }

    var querySuffix: String? {
        switch self {
        case .all:
            return nil
        case .spanish:
            return "en español"
        case .english:
            return "en inglés"
        }
    }
}
