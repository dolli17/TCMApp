/**
 * Was Home zeigt, als reine Funktionen
 *
 * Texte und Auswahl wie apps/mobile/app/(tabs)/home.tsx, ohne SwiftUI -
 * damit sich jeder Satz ohne Simulator und ohne Netz pruefen laesst
 * (HomeLogikTests). Die Bildschirme setzen nur noch zusammen.
 */

import Foundation

/// Ergebnis eines Abschnitts, der fuer sich laedt: ein Wert oder ein Fehlertext.
/// Schlaegt einer fehl, steht dort der Fehler, und der Rest bleibt gefuellt.
enum Abschnitt<T> {
    case wert(T)
    case fehler(String)

    var wert: T? {
        if case let .wert(w) = self { return w }
        return nil
    }

    var fehler: String? {
        if case let .fehler(f) = self { return f }
        return nil
    }

    static func von(_ laden: () async throws -> T) async -> Abschnitt<T> {
        do {
            return .wert(try await laden())
        } catch {
            return .fehler(Meldung.aus(error).text)
        }
    }
}

extension Abschnitt: Sendable where T: Sendable {}

extension Abschnitt {
    /// Der Wert umgewandelt, der Fehler bleibt.
    func map<U>(_ f: (T) -> U) -> Abschnitt<U> {
        switch self {
        case let .wert(w): .wert(f(w))
        case let .fehler(t): .fehler(t)
        }
    }
}

/// Was "Jetzt frei" braucht - vier Quellen; fehlt eine, fehlt der Abschnitt.
struct FreiDaten: Sendable {
    let heute: String
    let plaetze: [AktiverPlatz]
    let belegung: [TagesBelegung]
    let einstellungen: Buchungsregeln?
    let dauer: Int
}

struct HomeInhalt: Sendable {
    let name: MeinName?
    let termine: Abschnitt<[MeineBuchung]>
    let frei: Abschnitt<FreiDaten>
    let offen: Abschnitt<[OffenesSpiel]>
    let events: Abschnitt<[MitgliedEvent]>
    /// Die Termine der vertretenen Personen (art = vertretung), je mit Kopf abgefragt.
    var vertreten: [VertreteneTermine] = []
}

/**
 * Was eine vertretene Person (ein Kind) vorhat: ihre Buchungen und die
 * Veranstaltungen, fuer die sie angemeldet ist. Entscheidung von Lucas
 * (10.12.2026): Die Startseite zeigt sie mit dem Namen am Termin; ein Tipp
 * wechselt den Umschalter auf diese Person. Zahler erscheinen nicht.
 */
struct VertreteneTermine: Equatable, Sendable {
    let person: IchPerson
    var buchungen: [MeineBuchung] = []
    var events: [MitgliedEvent] = []
}

/// Ein Termin einer vertretenen Person, wie er auf der Startseite steht.
/// Spielen zwei Geschwister zusammen, ist es derselbe Termin: die Kennung nimmt deshalb die Person dazu.
struct VertretenerTermin<T: Equatable & Sendable & Identifiable>: Equatable, Sendable, Identifiable {
    let person: IchPerson
    let termin: T

    var id: String { "\(person.id)|\(termin.id)" }
}

/// Eine Zeile unter "Jetzt frei".
struct FreiKarte: Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let bis: String
}

enum HomeLogik {
    // MARK: - Vertretene Personen

    /// Je vertretene Person ihr naechster Termin, nach Beginn sortiert.
    static func vertreteneBuchungen(_ je: [VertreteneTermine], jetzt: Date) -> [VertretenerTermin<MeineBuchung>] {
        je.compactMap { v in
            Startseite.upcomingBookings(v.buchungen, now: jetzt).first.map { VertretenerTermin(person: v.person, termin: $0) }
        }
        .sorted { (Zeit.datum($0.termin.beginn) ?? .distantFuture) < (Zeit.datum($1.termin.beginn) ?? .distantFuture) }
    }

    /// Veranstaltungen, fuer die eine vertretene Person angemeldet ist oder wartet; die naechsten `n`.
    static func vertreteneEvents(_ je: [VertreteneTermine], jetzt: Date, n: Int = 3) -> [VertretenerTermin<MitgliedEvent>] {
        let alle = je.flatMap { v in
            v.events
                .filter { Veranstaltungen.eventIchDabei($0) && $0.stand != "abgesagt" && !Veranstaltungen.eventVorbei($0, now: jetzt) }
                .map { VertretenerTermin(person: v.person, termin: $0) }
        }
        return Array(alle.sorted { (Zeit.datum($0.termin.beginn) ?? .distantFuture) < (Zeit.datum($1.termin.beginn) ?? .distantFuture) }.prefix(n))
    }

    /// Der Name am Termin: der Vorname der vertretenen Person.
    static func fuerText(_ p: IchPerson) -> String { "Für \(p.vorname)" }

    /// Unter dem Termin eines Kindes: was es ist und wann.
    static func vertretenLabel(_ t: VertretenerTermin<MeineBuchung>, jetzt: Date) -> String {
        "\(fuerText(t.person)): \(terminKicker(t.termin, jetzt: jetzt).tag), \(zeitSpanne(t.termin)), \(terminArt(t.termin))"
    }

    static func vertretenLabel(_ t: VertretenerTermin<MitgliedEvent>) -> String {
        let s = eventStreifen(t.termin)
        return "\(fuerText(t.person)): \(s.datum), \(s.titel)\(t.termin.meinStand == "wartend" ? ", Warteliste" : "")"
    }

    static func titel(vorname: String?) -> String {
        if let vorname, !vorname.isEmpty { return "Hallo, \(vorname)" }
        return "Hallo"
    }

    /// Unter dem Titel: "Mittwoch, 18. November · TC Muckensturm" (Berliner Zeit).
    static func datumszeile(_ jetzt: Date) -> String {
        var stil = Date.FormatStyle(date: .omitted, time: .omitted, locale: Locale(identifier: "de_DE"), timeZone: TimeZone(identifier: "Europe/Berlin")!)
        stil = stil.weekday(.wide).day().month(.wide)
        return "\(jetzt.formatted(stil)) · TC Muckensturm"
    }

    /// Klein ueber dem Gruss: "Mittwoch, 18. November" (Berliner Zeit); der Kopf setzt es in Grossbuchstaben.
    static func kopfDatum(_ jetzt: Date) -> String {
        var stil = Date.FormatStyle(date: .omitted, time: .omitted, locale: Locale(identifier: "de_DE"), timeZone: TimeZone(identifier: "Europe/Berlin")!)
        stil = stil.weekday(.wide).day().month(.wide)
        return jetzt.formatted(stil)
    }

    /// Kicker und Marker der Terminkarte: aus "Heute · in 4 Stunden" wird ("Heute", "in 4 Stunden").
    static func terminKicker(_ t: MeineBuchung, jetzt: Date) -> (tag: String, wann: String?) {
        let teile = Startseite.bookingKicker(beginn: t.beginn, ende: t.ende, now: jetzt).components(separatedBy: " · ")
        return (teile.first ?? "", teile.count > 1 ? teile.dropFirst().joined(separator: " · ") : nil)
    }

    /// "Platz 3 · mit Jonas Weber"
    static func terminOrt(_ t: MeineBuchung) -> String {
        "\(t.platzName ?? "") · \(mitText(t))"
    }

    /// "und 1 weiterer Termin" unter der Terminkarte; nil ohne weitere.
    static func weitereTermine(_ anzahl: Int) -> String? {
        anzahl > 0 ? "und \(anzahl) \(anzahl == 1 ? "weiterer Termin" : "weitere Termine")" : nil
    }

    /// Zaehler neben "Jetzt frei": "3 Plätze"
    static func freiZaehler(_ anzahl: Int) -> String {
        "\(anzahl) \(anzahl == 1 ? "Platz" : "Plätze")"
    }

    /// "17:00 – 18:00" in Berliner Zeit
    static func zeitSpanne(_ t: some Zeitraum) -> String {
        "\(Zeit.minutesToTime(Zeit.minutesOf(t.beginn))) – \(Zeit.minutesToTime(Zeit.minutesOf(t.ende)))"
    }

    /// Zeile unten auf der Terminkarte: "mit A, B", "Du hast gebucht" oder "von X".
    static func mitText(_ t: MeineBuchung) -> String {
        let mit = mitNamen(t)
        if !mit.isEmpty { return "mit \(mit.joined(separator: ", "))" }
        if t.binBucher == true { return "Du hast gebucht" }
        return "von \(t.bucherName ?? "")"
    }

    static func terminLabel(_ t: MeineBuchung, jetzt: Date) -> String {
        "Dein Termin: \(Startseite.bookingKicker(beginn: t.beginn, ende: t.ende, now: jetzt)), \(zeitSpanne(t)), \(terminOrt(t))"
    }

    static func jetztFreiKarten(_ d: FreiDaten, jetzt: Date) -> [FreiKarte] {
        let auf = Zeit.timeToMinutes(d.einstellungen?.oeffnung ?? "08:00")
        let zu = Zeit.timeToMinutes(d.einstellungen?.schluss ?? "21:00")
        return Belegung.freeCourtsNow(
            day: d.heute,
            courtIds: d.plaetze.map(\.id),
            openingMinutes: auf,
            closingMinutes: zu,
            slotMinutes: d.einstellungen?.rasterMinuten ?? 30,
            durationMinutes: d.dauer,
            occupied: d.belegung,
            leadDays: d.einstellungen?.vorlaufTage,
            now: jetzt
        ).map { f in
            FreiKarte(
                id: f.courtId,
                name: d.plaetze.first { $0.id == f.courtId }?.name ?? "",
                bis: Zeit.minutesToTime(f.untilMinute)
            )
        }
    }

    /// Hoechstens drei offene Spiele.
    static func offeneSpiele(_ liste: [OffenesSpiel]) -> [OffenesSpiel] {
        Array(liste.prefix(3))
    }

    /// "Morgen, 10:00" - der Tag aus dayTag, lesbar geschrieben.
    static func offenesSpielWann(_ o: OffenesSpiel, jetzt: Date) -> String {
        let tag = Startseite.dayTag(beginn: o.beginn, now: jetzt)
        return "\(tag.prefix(1))\(tag.dropFirst().lowercased()), \(Zeit.minutesToTime(Zeit.minutesOf(o.beginn)))"
    }

    /// "Platz 4 · Martin Keller"; beim eigenen Spiel "Platz 4 · dein Spiel".
    static func offenesSpielZeile(_ o: OffenesSpiel, eigenes: Bool = false) -> String {
        let name = (o.bucherName ?? "").trimmingCharacters(in: .whitespaces)
        return "\(o.platzName ?? "") · \(eigenes ? "dein Spiel" : name.isEmpty ? "Jemand" : name)"
    }

    /// Die Buchungen, die man selbst angelegt hat (fuer "dein Spiel").
    static func eigeneBuchungen(_ termine: [MeineBuchung]) -> Set<String> {
        Set(termine.filter { $0.binBucher == true }.map(\.belegungId))
    }

    /// Der Streifen zur naechsten Veranstaltung: "Samstag, 21. November" und der Titel.
    static func eventStreifen(_ e: MitgliedEvent) -> (datum: String, titel: String) {
        (Zeit.datum(e.beginn).map(Zeit.heuteLang) ?? "", e.titel ?? "")
    }

    /// Zahl wie in einem JavaScript-Template, aber mit deutschem Komma: 3 -> "3", 2.5 -> "2,5".
    static func jsZahl(_ d: Double) -> String {
        d == d.rounded() && abs(d) < 1e15 ? String(Int(d)) : "\(d)".replacingOccurrences(of: ".", with: ",")
    }

    // MARK: - Nachrichten und Glocke

    /// Fuer den Screenreader: "Neu: Titel. Text. vor 5 Min."
    static func nachrichtLabel(_ n: Benachrichtigung, neu: Bool, jetzt: Date) -> String {
        "\(neu ? "Neu: " : "")\(n.anzeigeTitel). \(n.text ?? ""). \(Startseite.relativeTimeLabel(n.angelegtAm, now: jetzt))"
    }

    /// Die Zahl an der Glocke: ab zehn "9+".
    static func glockenZahl(_ ungelesen: Int) -> String {
        ungelesen > 9 ? "9+" : String(ungelesen)
    }

    static func glockenLabel(_ ungelesen: Int) -> String {
        ungelesen > 0 ? "Benachrichtigungen, \(ungelesen) ungelesen" : "Benachrichtigungen"
    }

    /// "Alle als gelesen" erscheint nur, solange etwas hervorgehoben ist.
    static func zeigeAlleGelesen(_ liste: [Benachrichtigung]?, alleGesehen: Bool) -> Bool {
        !alleGesehen && (liste ?? []).contains { $0.gelesenAm == nil }
    }

    /// Wie weit ein laufender Termin ist, 0 bis 1; nil, wenn er nicht gerade laeuft.
    static func fortschritt(_ t: some Zeitraum, jetzt: Date) -> Double? {
        guard let beginn = Zeit.datum(t.beginn), let ende = Zeit.datum(t.ende),
              ende > beginn, beginn <= jetzt, jetzt < ende else { return nil }
        return jetzt.timeIntervalSince(beginn) / ende.timeIntervalSince(beginn)
    }

    /// Die Datumskachel der Terminkarte: ("NOV", "18") in Berliner Zeit.
    static func datumKachel(beginn: String) -> (monat: String, tag: String) {
        guard let d = Zeit.datum(beginn) else { return ("", "") }
        let berlin = TimeZone(identifier: "Europe/Berlin")!
        let de = Locale(identifier: "de_DE")
        let monat = d.formatted(Date.FormatStyle(locale: de, timeZone: berlin).month(.abbreviated))
            .replacingOccurrences(of: ".", with: "").uppercased()
        let tag = d.formatted(Date.FormatStyle(locale: de, timeZone: berlin).day(.twoDigits))
        return (monat, tag)
    }

    /// Zweite Zeile der Terminkarte: "Platz 3 · Einzel"; ohne Art nur der Platz.
    static func terminArt(_ t: MeineBuchung) -> String {
        [t.platzName, t.artName ?? t.titel]
            .compactMap { $0?.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    /// Die Mitspieler ohne den, der gebucht hat - dieselben wie in mitText.
    static func mitNamen(_ t: MeineBuchung) -> [String] {
        (t.spieler ?? []).compactMap { $0 }.filter { !$0.isEmpty && $0 != t.bucherName }
    }

    /// Initialen aus einem ganzen Namen: "Jonas Weber" -> "JW", "Cher" -> "C".
    static func initialen(name: String) -> String {
        let teile = name.split(separator: " ").filter { !$0.isEmpty }
        let erste = teile.first.map { String($0.prefix(1)) } ?? ""
        let letzte = teile.count > 1 ? String(teile.last!.prefix(1)) : ""
        return (erste + letzte).uppercased()
    }

    /// Uhrzeit links in der Zeile eines offenen Spiels: "18:30"
    static func uhrzeit(_ t: some Zeitraum) -> String {
        Zeit.minutesToTime(Zeit.minutesOf(t.beginn))
    }

    /// Klein unter der Uhrzeit: "heute", "morgen" oder der Wochentag ("Do").
    static func offenesSpielTag(_ o: OffenesSpiel, jetzt: Date) -> String {
        let tag = Startseite.dayTag(beginn: o.beginn, now: jetzt)
        return tag == "HEUTE" || tag == "MORGEN" ? tag.lowercased() : "\(tag.prefix(1))\(tag.dropFirst().lowercased())"
    }

    /// Titel eines offenen Spiels: "Doppel · 1 gesucht"; ohne Zahl nur die Art.
    static func offenesSpielTitel(_ o: OffenesSpiel) -> String {
        let art = o.artName ?? "Spiel"
        guard let frei = o.frei, frei > 0 else { return art }
        return "\(art) · \(frei) gesucht"
    }

    /// Initialen fuer den Avatar: "MM"
    static func initialen(_ name: MeinName?) -> String {
        guard let name else { return "" }
        return (String(name.vorname.prefix(1)) + String(name.nachname.prefix(1))).uppercased()
    }
}
