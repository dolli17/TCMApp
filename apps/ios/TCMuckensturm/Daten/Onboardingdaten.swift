/**
 * Was der Onboarding-Assistent von Supabase liest und schreibt
 *
 * Wie daten/Onboardingdaten.kt der Android-App: Die Schritte, ihre Pflicht
 * und ihren Stand liefert mein_onboarding() (fuer die gewaehlte Person; ein
 * Elternteil richtet so auch das Konto seines Kindes ein). Die Werte der
 * Formulare kommen aus mein_profil, meine_zustimmungen und meine_merkmale.
 * Gespeichert wird je Schritt: onboarding_stammdaten_speichern,
 * rechtstexte_zustimmen, person_aendern (Notfallkontakt, Tennis),
 * mandat_erteilen (ohne Kopf), merkmal_setzen und zuletzt
 * onboarding_abschliessen (docs/native/app-api.md, "Onboarding").
 *
 * Optionale Parameter fehlen, statt null zu sein (Grundsaetze in app-api.md).
 */

import Foundation
import Supabase

// MARK: - Modell

/// Eine Zeile aus meine_zustimmungen.
struct Zustimmung: Decodable, Equatable, Sendable {
    let code: String
    var titel: String?
    var fassung: Int?
    var offen: Bool = true
    var zugestimmtAm: String?

    enum CodingKeys: String, CodingKey {
        case code, titel, fassung, offen
        case zugestimmtAm = "zugestimmt_am"
    }

    init(code: String, titel: String?, fassung: Int? = nil, offen: Bool = true, zugestimmtAm: String? = nil) {
        self.code = code
        self.titel = titel
        self.fassung = fassung
        self.offen = offen
        self.zugestimmtAm = zugestimmtAm
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try c.decode(String.self, forKey: .code)
        titel = try? c.decodeIfPresent(String.self, forKey: .titel)
        fassung = try? c.decodeIfPresent(Int.self, forKey: .fassung)
        offen = ((try? c.decodeIfPresent(Bool.self, forKey: .offen)) ?? nil) ?? true
        zugestimmtAm = try? c.decodeIfPresent(String.self, forKey: .zugestimmtAm)
    }
}

/// Eine Einwilligung (Merkmal ja/nein) fuer den Schritt Einwilligungen.
struct Einwilligung: Equatable, Sendable {
    let code: String
    let name: String
    let beschreibung: String?
    let gesetzt: Bool
    let darfIch: Bool
}

/// Alles, was der Assistent zeigt, in einem Zug gelesen.
struct OnboardingZustand: Equatable, Sendable {
    var onboarding: MeinOnboarding
    var profil: MeinProfil
    var dokumente: [Zustimmung] = []
    var merkmale: [Einwilligung] = []
    /// Die Werte des Merkmals mailbenachrichtigung; leer, wenn es das Merkmal nicht gibt.
    var mailOptionen: [MerkmalZeile.Option] = []
    /// Das Onboarding gilt einer vertretenen Person, nicht der angemeldeten.
    var fuerAndere = false

    var abgeschlossenAm: String? { onboarding.abgeschlossenAm }
    var minderjaehrig: Bool { onboarding.minderjaehrig }

    /// Die Schritte der Datenbank, die die App kennt, in ihrer Reihenfolge.
    var schritte: [OnboardingSchritt] { onboarding.schritte.filter { $0.key != nil } }

    func schritt(_ key: OnboardingSchrittKey) -> OnboardingSchritt? { schritte.first { $0.key == key } }

    func erledigt(_ key: OnboardingSchrittKey) -> Bool { schritt(key)?.erledigt == true }

    var naechsterPflichtschritt: OnboardingSchrittKey? {
        schritte.first { $0.pflicht && !$0.erledigt && !Self.nachAbschluss.contains($0.key!) }?.key
    }

    var mandat: MandatVorschau? { onboarding.mandatVorschau }

    /// Gewaehlte Mail-Vorliebe; ohne Wahl gilt in der Datenbank "wichtige".
    var mail: String? { onboarding.mailbenachrichtigung }

    /// Erst nach dem Abschluss, freiwillig (NACH_ABSCHLUSS im Web).
    static let nachAbschluss: Set<OnboardingSchrittKey> = [.einwilligungen, .tennis, .einstellungen]

    /// Code des Merkmals fuer die E-Mail-Benachrichtigungen.
    static let mailMerkmal = "mailbenachrichtigung"
}

/// Ergebnis von onboarding_abschliessen; fehlt noch etwas, nennt die Meldung es.
struct Abschluss: Equatable, Sendable {
    let ergebnis: Ergebnis
}

// MARK: - Laden und Speichern

struct Onboardingdaten: Sendable {
    let rpc: Rpc
    /// Die Kennung der angemeldeten Person, um "fuer andere" zu erkennen.
    var eigenePersonId: String?

    init(_ rpc: Rpc, eigenePersonId: String? = nil) {
        self.rpc = rpc
        self.eigenePersonId = eigenePersonId
    }

    init(client: SupabaseClient) { self.rpc = Rpc(client: client) }

    private var konto: Kontodaten { Kontodaten(rpc) }

    private func schreiben(_ erfolg: String, _ name: String, _ p: RpcParameter = [:]) async -> Ergebnis {
        if let fehler = await rpc.schreiben(name, p) { return .fehler(fehler) }
        return .erfolg(erfolg)
    }

    /// Alles fuer den Assistenten in einem Zug; nil ohne Person (Thekengeraet). Wirft eine Meldung.
    func laden() async throws -> OnboardingZustand? {
        let onboarding = Onboarding.meinOnboardingLesen(try await rpc.json("mein_onboarding"))
        if onboarding.personId.isEmpty { return nil }
        async let profil = konto.profil()
        async let zustimmungen: [Zustimmung] = rpc.liste("meine_zustimmungen")
        async let merkmale = konto.merkmale()
        let zeilen = try await merkmale
        var gesehen = Set<String>()
        let einwilligungen = zeilen
            .filter { $0.einwilligung == true && $0.wertart == "ja_nein" }
            .filter { gesehen.insert($0.code).inserted }
            .map { Einwilligung(code: $0.code, name: $0.name ?? $0.code, beschreibung: $0.beschreibung, gesetzt: $0.gesetztAm != nil, darfIch: $0.darfIch == true) }
        return OnboardingZustand(
            onboarding: onboarding,
            profil: try await profil,
            dokumente: try await zustimmungen,
            merkmale: einwilligungen,
            mailOptionen: zeilen.first { $0.code == OnboardingZustand.mailMerkmal }?.optionen ?? [],
            fuerAndere: eigenePersonId != nil && onboarding.personId != eigenePersonId
        )
    }

    private static func objekt(_ werte: [String: String]) -> AnyJSON {
        .object(werte.mapValues { v in
            let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? .null : .string(t)
        })
    }

    /**
     * Stammdaten speichern und bestaetigen (onboarding_stammdaten_speichern).
     * Auch unveraendert geht der Aufruf raus: er setzt den Schritt erledigt.
     * `werte` mit den Feldnamen der Datenbank, das Geburtsdatum als JJJJ-MM-TT.
     */
    func speichereStammdaten(_ werte: [String: String]) async -> Ergebnis {
        if let f = Profil.pruefen(werte.mapValues { Optional($0) }) { return .fehler(f.meldung, feld: f.feld) }
        return await schreiben("Deine Daten sind gespeichert.", "onboarding_stammdaten_speichern", ["p_daten": Self.objekt(werte)])
    }

    /// Stimmt der jeweils gueltigen Fassung der genannten Texte zu.
    func akzeptiereDokumente(_ codes: [String]) async -> Ergebnis {
        if codes.isEmpty { return .erfolg("") }
        return await schreiben("Zustimmung gespeichert.", "rechtstexte_zustimmen", ["p_codes": .array(codes.map { .string($0) })])
    }

    /// Notfallkontakt (person_aendern). Name und Telefon beide oder keins, wie in der Datenbank.
    func speichereNotfallkontakt(name: String, telefon: String, beziehung: String) async -> Ergebnis {
        let werte = ["notfall_name": name, "notfall_telefon": telefon, "notfall_beziehung": beziehung]
        if let f = Profil.pruefen(werte.mapValues { Optional($0) }) { return .fehler(f.meldung, feld: f.feld) }
        return await schreiben("Notfallkontakt gespeichert.", "person_aendern", ["p_aenderung": Self.objekt(werte)])
    }

    /**
     * Erteilt das SEPA-Mandat (mandat_erteilen). Laeuft ohne Kopf: es gilt
     * immer fuer das angemeldete Konto, fuer Kinder zahlt der Elternteil.
     */
    func erteileMandat(iban: String, kontoinhaber: String, bestaetigt: Bool) async -> Ergebnis {
        if !bestaetigt { return .fehler("Bitte bestätige das Mandat ausdrücklich.") }
        if !Iban.istGueltig(iban) { return .fehler("Diese IBAN ist nicht gültig. Bitte die Ziffern prüfen.") }
        return await schreiben("Das Mandat ist erteilt.", "mandat_erteilen", [
            "p_iban": .string(Iban.normalisiert(iban)),
            "p_inhaber": .string(kontoinhaber.trimmingCharacters(in: .whitespacesAndNewlines)),
            "p_zustimmung": .bool(true),
        ])
    }

    /// LK und nuLiga-ID, wie im Konto.
    func speichereTennis(lk: String, nuligaId: String) async -> Ergebnis {
        await konto.speichereTennis(lk: lk, nuligaId: nuligaId)
    }

    /// Ein Merkmal setzen (Einwilligungen, Mail-Vorliebe), wie im Konto.
    func setzeMerkmal(code: String, option: String? = nil, text: String? = nil) async -> Ergebnis {
        await konto.setzeMerkmal(code: code, option: option, text: text)
    }

    func entferneMerkmal(code: String, option: String? = nil) async -> Ergebnis {
        await konto.entferneMerkmal(code: code, option: option)
    }

    /// Schaltet das Konto frei. Fehlt noch etwas, nennt die Meldung der Datenbank es.
    func schliesseAb() async -> Abschluss {
        Abschluss(ergebnis: await schreiben("Dein Konto ist freigeschaltet.", "onboarding_abschliessen"))
    }
}
