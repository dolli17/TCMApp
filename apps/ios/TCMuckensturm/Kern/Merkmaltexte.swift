/**
 * Forderungsarten und Beschreibungen der Einwilligungen
 *
 * Portierung von CHARGE_KIND_LABEL (packages/core/src/forderungen.ts) und
 * merkmalBeschreibung (packages/core/src/merkmaltexte.ts), geprueft gegen
 * die Golden Files CHARGE_KIND_LABEL.json und merkmalBeschreibung.json.
 */

enum Forderungen {
    /// In der Reihenfolge von CHARGE_KINDS (Enum forderungsart).
    static let arten: [(String, String)] = [
        ("beitrag", "Beitrag"),
        ("schluesselpfand", "Pfand"),
        ("getraenke", "Getränke"),
        ("gastgebuehr", "Gastgebühr"),
        ("veranstaltung", "Veranstaltung"),
        ("arbeitsdienst", "Arbeitsdienst"),
        ("bankgebuehr", "Bankgebühr"),
        ("sonstiges", "Sonstiges"),
    ]

    /// Farbe der Marke (CHARGE_KIND_TON): Beitrag blau, Getraenke gold, sonst grau.
    static func ton(_ art: String) -> String {
        switch art {
        case "beitrag": "blau"
        case "getraenke": "gold"
        default: "grau"
        }
    }

    /// Unbekannte Arten zeigt die App mit ihrem Code (wie `?? f.kind` in konto.tsx).
    static func chargeKindLabel(_ kind: String) -> String? {
        arten.first { $0.0 == kind }?.1
    }
}

enum Merkmaltexte {
    enum Sicht: String, Decodable, Sendable {
        case mitglied, verwaltung
    }

    /// Die Ausgangstexte aus Seed und Migrationen, an denen ein Ersatz haengt.
    static let ausgang: [String: String] = [
        "foto":
            "Darf die Person auf Fotos der Website, in Aushängen und in der Presse erscheinen? "
            + "Bei Minderjährigen erteilt der Elternteil die Einwilligung.",
    ]

    static let ersatz: [String: [Sicht: String]] = [
        "foto": [
            .mitglied:
                "Dürfen wir dich auf Fotos der Website, in Aushängen und in der Presse zeigen? "
                + "Bei Minderjährigen willigt der Elternteil ein.",
        ],
    ]

    /// Die Beschreibung eines Merkmals in der Anrede der Sicht (U71).
    static func merkmalBeschreibung(code: String, beschreibung: String?, sicht: Sicht) -> String {
        guard let beschreibung else { return "" }
        if let neu = ersatz[code]?[sicht], let alt = ausgang[code], Profil.trim(beschreibung) == alt { return neu }
        return beschreibung
    }

    static func ohneUmlaute(_ s: String) -> String {
        var t = s
        for (von, nach) in [("ä", "ae"), ("ö", "oe"), ("ü", "ue"), ("Ä", "Ae"), ("Ö", "Oe"), ("Ü", "Ue"), ("ß", "ss")] {
            t = t.replacingOccurrences(of: von, with: nach)
        }
        return t
    }
}
