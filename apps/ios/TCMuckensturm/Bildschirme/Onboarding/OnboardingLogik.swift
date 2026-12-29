/**
 * Ansichtslogik des Onboardings als reine Funktionen
 *
 * Wie bildschirme/onboarding/OnboardingLogik.kt der Android-App. Welche
 * Schritte es gibt und welche Pflicht sind, sagt mein_onboarding(); hier
 * stehen nur Texte, die Feldpruefung fuer die Anzeige am Feld (die Datenbank
 * prueft selbst) und die Datumswandlung (isoZuDeutsch, deutschZuIso).
 */

import Foundation

enum OnboardingLogik {
    static let kicker = "Konto einrichten"
    static let freigeschaltetTitel = "Dein Konto ist freigeschaltet."
    static let eingerichtet = "Dein Konto ist eingerichtet."
    static let freigeschaltetText = "Du kannst direkt zum Start oder jetzt noch Angaben ergänzen."

    /// Ein freiwilliger Schritt als Karte auf der Seite "freigeschaltet".
    struct Freiwillig: Equatable {
        let key: OnboardingSchrittKey
        let titel: String
        let unterzeile: String
        let symbol: String
    }

    /**
     * Der letzte Schritt vor den freiwilligen (Einwilligungen, Tennis,
     * Benachrichtigungen): nach ihm schaltet onboarding_abschliessen frei.
     * -1, wenn es keinen gibt.
     */
    static func letzterVorAbschluss(_ schritte: [OnboardingSchritt]) -> Int {
        schritte.lastIndex { s in s.key.map { !OnboardingZustand.nachAbschluss.contains($0) } ?? true } ?? -1
    }

    /// Die Schritte nach der Freischaltung, mit einer Zeile, worum es geht.
    static func freiwillige(_ z: OnboardingZustand) -> [Freiwillig] {
        let schritte = z.schritte
        let grenze = letzterVorAbschluss(schritte)
        return schritte.dropFirst(grenze + 1).compactMap { s in
            guard let key = s.key else { return nil }
            switch key {
            case .einwilligungen:
                let namen = z.merkmale.map(\.name)
                return Freiwillig(key: key, titel: s.titel, unterzeile: namen.isEmpty ? "Freiwillige Angaben" : namen.joined(separator: ", "), symbol: "checkmark")
            case .tennis:
                return Freiwillig(key: key, titel: s.titel, unterzeile: "LK und nuLiga-ID", symbol: "tennis.racket")
            case .einstellungen:
                return Freiwillig(key: key, titel: s.titel, unterzeile: "E-Mails und Mitteilungen", symbol: "bell")
            default:
                return Freiwillig(key: key, titel: s.titel, unterzeile: "", symbol: "circle")
            }
        }
    }

    /// Was unter dem Titel steht - je Schritt ein Satz, warum es ihn gibt.
    static func einleitung(_ key: OnboardingSchrittKey) -> String {
        switch key {
        case .passwort:
            "Lege ein Passwort für dein Konto fest."
        case .stammdaten:
            "Bitte prüfe deine Angaben und korrigiere, was nicht stimmt. Geburtsdatum und Geschlecht kannst du nur jetzt selbst ändern, später über den Vorstand."
        case .rechtliches:
            "Satzung und Beitragsordnung gelten für alle Mitglieder. Wir speichern, welcher Fassung du wann zugestimmt hast."
        case .notfallkontakt:
            "Wen sollen wir anrufen, wenn auf der Anlage etwas passiert? Freiwillig – du kannst den Schritt überspringen."
        case .mandat:
            "Der Verein zieht Beiträge per Lastschrift ein. Dafür brauchen wir ein SEPA-Mandat."
        case .einwilligungen:
            "Freiwillig. Nichts ist vorausgewählt, und du kannst alles später im Konto ändern."
        case .tennis:
            "Freiwillig. LK und nuLiga-ID helfen bei der Suche nach Mitspielern."
        case .einstellungen:
            "Freiwillig. Wie wir dich über deine Buchungen informieren – auch das kannst du später im Konto ändern."
        }
    }

    struct Fortschritt {
        let freiwillig: Bool
        let position: Int
        let anzahl: Int

        var titel: String {
            "\(freiwillig ? "Freiwillige Angaben" : OnboardingLogik.kicker) · Schritt \(position) von \(anzahl)"
        }

        var anteil: Double? { anzahl > 1 ? Double(position) / Double(anzahl) : nil }
    }

    /// Die Freischaltung schließt den ersten Abschnitt ab. Die folgenden Fragen sind freiwillig.
    static func fortschritt(_ schritte: [OnboardingSchritt], index: Int) -> Fortschritt {
        let grenze = letzterVorAbschluss(schritte) + 1
        if index < grenze {
            return Fortschritt(freiwillig: false, position: index + 1, anzahl: grenze)
        }
        return Fortschritt(freiwillig: true, position: index - grenze + 1, anzahl: schritte.count - grenze)
    }

    /**
     * Wo der Assistent steht: der gewaehlte Schritt, sonst der erste offene
     * Pflichtschritt, sonst der letzte vor der Freischaltung. Faellt der
     * gewaehlte weg (etwa der Notfallkontakt nach einem neuen Geburtsdatum),
     * der erste. Ohne Schritte die Stammdaten.
     */
    static func aktuell(gewaehlt: OnboardingSchrittKey?, zustand: OnboardingZustand) -> (key: OnboardingSchrittKey, index: Int) {
        let schritte = zustand.schritte
        let grenze = letzterVorAbschluss(schritte)
        let key = gewaehlt ?? zustand.naechsterPflichtschritt ?? (grenze >= 0 ? schritte[grenze].key : nil)
        let index = max(0, schritte.firstIndex { $0.key == key } ?? 0)
        return (index < schritte.count ? schritte[index].key ?? .stammdaten : .stammdaten, index)
    }

    /// Nach der Freischaltung fuehrt kein Weg zurueck in die Pflicht: die RPCs dort lehnen dann ab.
    static func ersterErreichbarer(_ schritte: [OnboardingSchritt], freigeschaltet: Bool) -> Int {
        guard freigeschaltet else { return 0 }
        return max(0, letzterVorAbschluss(schritte) + 1)
    }

    // MARK: - Passwort

    /// Das Passwort blieb ohne Antwort, und niemand weiss, ob es schon gilt.
    static let passwortOffen = "Keine Antwort erhalten. Dein Passwort gilt vielleicht schon. Beim nächsten Versuch sieht die App zuerst nach."
    /// Es ist eins gesetzt, aber nicht sicher das zuletzt eingegebene.
    static let passwortInzwischen = "Es ist schon ein Passwort gesetzt, vielleicht das davor eingegebene. Ändern kannst du es später im Konto."

    // MARK: - Rechtliches

    /// Satzung und Beitragsordnung werden akzeptiert, die Datenschutzerklaerung zur Kenntnis genommen.
    static func zustimmungstext(code: String, titel: String) -> String {
        code == "datenschutz" ? "Ich habe die \(titel) zur Kenntnis genommen." : "Ich akzeptiere die \(titel)."
    }

    /// Die Seite im Web zu einem Rechtstext; nil, wenn es keine gibt (wie RECHTSTEXT_PFAD im Web).
    static func rechtstextPfad(_ code: String) -> String? {
        ["satzung": "/satzung", "beitragsordnung": "/beitragsordnung", "datenschutz": "/datenschutz"][code]
    }

    static func fassung(_ d: Zustimmung) -> String {
        "Fassung \(d.fassung.map(String.init) ?? "–")\(d.offen ? "" : " · bereits zugestimmt")"
    }

    static let alleZustimmen = "Bitte stimme allen Texten zu."

    // MARK: - Stammdaten

    /// Die Werte des Enums geschlecht mit ihrer Bezeichnung.
    static let geschlechter: [(wert: String, label: String)] = [
        ("weiblich", "weiblich"), ("maennlich", "männlich"), ("divers", "divers"),
    ]

    private static let kontaktFehlt = Profil.Fehler(feld: "telefon", meldung: "Bitte Telefon oder Mobil angeben.")

    static func restfehler(_ fehler: Profil.Fehler?, geaendert: String, wert: String) -> Profil.Fehler? {
        if fehler == kontaktFehlt, geaendert == "telefon" || geaendert == "mobil" {
            return Profil.trim(wert).isEmpty ? fehler : nil
        }
        return fehler?.feld == geaendert ? nil : fehler
    }

    /// Die Felder von onboarding_stammdaten_speichern.
    static let stammdatenFelder = ["vorname", "nachname", "titel", "geburtsdatum", "geschlecht", "strasse", "plz", "ort", "telefon", "mobil"]

    /// Die Werte fuer das Formular, Schluessel = Feld von person_aendern; das Geburtsdatum als TT.MM.JJJJ.
    static func stammdatenWerte(_ p: MeinProfil) -> [String: String] {
        var w: [String: String] = [:]
        for feld in stammdatenFelder {
            let wert = (p.felder[feld] ?? nil) ?? ""
            w[feld] = feld == "geburtsdatum" ? isoZuDeutsch(wert) : wert
        }
        return w
    }

    enum Pruefung: Equatable, Sendable {
        /// Mit dem Geburtsdatum als JJJJ-MM-TT
        case ok(String)
        case fehler(Profil.Fehler)
    }

    /**
     * Dieselben Pflichten wie private.fehlende_stammdaten, aber mit dem Feld,
     * das fehlt. Die Datenbank meldet nur, was fehlt.
     */
    static func pruefeStammdaten(_ w: [String: String], heute: String = Zeit.berlinDay(Date())) -> Pruefung {
        let leer = { (feld: String) in Profil.trim(w[feld] ?? "").isEmpty }
        let fehlt = { (feld: String, meldung: String) in Pruefung.fehler(.init(feld: feld, meldung: meldung)) }
        if leer("vorname") { return fehlt("vorname", "Vorname fehlt.") }
        if leer("nachname") { return fehlt("nachname", "Nachname fehlt.") }

        guard let geburtstag = deutschZuIso(w["geburtsdatum"] ?? "") else {
            return fehlt("geburtsdatum", "Bitte das Geburtsdatum als TT.MM.JJJJ angeben.")
        }
        // deutschZuIso liest "85" als 2085 - bei einem Geburtsdatum nie gemeint.
        if geburtstag > heute {
            return fehlt("geburtsdatum", "Das Geburtsdatum liegt in der Zukunft. Bitte das Jahr vierstellig angeben.")
        }
        if geburtstag < "1900-01-01" { return fehlt("geburtsdatum", "Bitte ein gültiges Geburtsdatum angeben.") }
        if leer("geschlecht") { return fehlt("geschlecht", "Bitte das Geschlecht wählen.") }

        if leer("strasse") { return fehlt("strasse", "Straße fehlt.") }
        if leer("plz") { return fehlt("plz", "Postleitzahl fehlt.") }
        if leer("ort") { return fehlt("ort", "Ort fehlt.") }
        if leer("telefon") && leer("mobil") { return .fehler(kontaktFehlt) }
        return .ok(geburtstag)
    }

    // MARK: - Notfallkontakt

    static func notfall(_ p: MeinProfil) -> (name: String, telefon: String, beziehung: String) {
        (p.notfallName ?? "", p.notfallTelefon ?? "", p.notfallBeziehung ?? "")
    }

    // MARK: - Mandat

    /**
     * Die Lastschrift laesst sich nicht einrichten: kein Mandatstext, moeglich =
     * false oder gar keine Vorschau (Teil 21, W10; Entscheidung von Lucas,
     * 10.12.2026). Der fruehere Satz zu den Glaeubigerdaten entfaellt.
     */
    static let mandatFehlt = "Die Lastschrift ist noch nicht eingerichtet. Bitte wende dich an den Vorstand."
    /// Der Auftrag blieb ohne Antwort, und niemand weiss, ob er ankam.
    static let mandatOffen =
        "Keine Antwort erhalten. Dein Mandat ist vielleicht schon erteilt. Beim nächsten Versuch sieht die App zuerst nach."
    /// Es steht eins da, aber nicht sicher dieses.
    static let mandatInzwischen = "Es liegt schon ein Mandat vor, vielleicht mit anderen Angaben. Prüfe sie später im Konto."

    /// Was der Schritt Mandat zeigt.
    enum MandatSchritt: Equatable {
        /// Ein Mandat liegt vor; weiter geht es ohne Eingabe.
        case liegtVor
        /// Hinweis mandatFehlt, der Knopf ist gesperrt.
        case gesperrt
        /// Das Formular mit dem Mandatstext.
        case formular(mandatstext: String)
    }

    /// Den Schritt mandat haben alle: Jede Person zahlt selbst (TCM-129).
    static func mandatSchritt(erledigt: Bool, vorschau m: MandatVorschau?) -> MandatSchritt {
        if erledigt { return .liegtVor }
        guard m?.moeglich == true, let text = mandatstext(m) else { return .gesperrt }
        return .formular(mandatstext: text)
    }

    /// Der Text aus mandat_vorschau; nil, wenn er fehlt (dann der Hinweis und ein gesperrter Knopf).
    static func mandatstext(_ m: MandatVorschau?) -> String? {
        guard let t = m?.mandatstext?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }

    // MARK: - Einwilligungen und Einstellungen

    /// Beim Nachsehen stand anderes zur Wahl als auf dem Bildschirm. Gesendet ist nichts.
    static let auswahlInzwischen = Ergebnis.fehler("Die Auswahl hat sich inzwischen geändert. Bitte sieh sie dir noch einmal an.")

    /// Was zu einer Einwilligung zu lesen ist; nil, wenn der Verein sie nicht abfragt.
    static func gefragt(_ code: String, in z: OnboardingZustand) -> [String?]? {
        z.merkmale.first { $0.code == code }.map { [$0.name, $0.beschreibung] }
    }

    /// Die Vorgabe von private.mail_vorliebe, wenn nichts gesetzt ist.
    static let mailVorgabe = "wichtige"

    /// Auch eine Wahl, die nicht mehr angeboten wird: Fuer den Versand gilt sie weiter.
    static func mailWert(_ gespeichert: String?) -> String { gespeichert ?? mailVorgabe }

    /// Gespeichert wird, wenn sich etwas geaendert hat oder noch gar nichts gesetzt ist.
    static func mailSpeichern(gewaehlt: String, gespeichert: String?) -> Bool {
        gespeichert == nil || gewaehlt != gespeichert
    }

    // MARK: - Datum

    /// 2026-09-29 -> 29.09.2026; ohne Wert leer.
    static func isoZuDeutsch(_ iso: String?) -> String {
        guard let iso, !iso.isEmpty else { return "" }
        let teile = iso.prefix(10).split(separator: "-", omittingEmptySubsequences: false)
        guard teile.count == 3, teile.allSatisfy({ !$0.isEmpty }) else { return iso }
        return "\(teile[2]).\(teile[1]).\(teile[0])"
    }

    /// 29.09.2026 (auch 29.9.26) -> 2026-09-29. Ungueltiges gibt nil.
    static func deutschZuIso(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.range(of: "^[0-9]{4}-[0-9]{2}-[0-9]{2}$", options: .regularExpression) != nil { return t }
        guard t.range(of: "^[0-9]{1,2}\\.[0-9]{1,2}\\.([0-9]{2}|[0-9]{4})$", options: .regularExpression) != nil else { return nil }
        let teile = t.split(separator: ".").compactMap { Int($0) }
        guard teile.count == 3 else { return nil }
        let jahrText = t.split(separator: ".")[2]
        let jahr = jahrText.count == 2 ? 2000 + teile[2] : teile[2]
        let (tag, monat) = (teile[0], teile[1])
        let k = DateComponents(year: jahr, month: monat, day: tag)
        guard let d = Zeit.utc.date(from: k) else { return nil }
        let z = Zeit.utc.dateComponents([.year, .month, .day], from: d)
        guard z.month == monat, z.day == tag else { return nil }
        return String(format: "%04d-%02d-%02d", jahr, monat, tag)
    }

    /// Fuer den Datumswaehler: TT.MM.JJJJ <-> Tag in Berlin.
    static func datum(ausDeutsch text: String) -> Date? {
        guard let iso = deutschZuIso(text) else { return nil }
        let teile = iso.split(separator: "-").compactMap { Int($0) }
        let k = DateComponents(year: teile[0], month: teile[1], day: teile[2], hour: 12)
        return Zeit.berlin.date(from: k)
    }

    static func deutsch(_ datum: Date) -> String {
        isoZuDeutsch(Zeit.berlinDay(datum))
    }
}
