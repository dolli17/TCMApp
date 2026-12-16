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
    /// Ob die angemeldete Person Mitglied ist (ich().mitglied); ohne Antwort von ich() true.
    var mitglied = true

    /**
     * Ohne Mitgliedschaft (Elternteil, ausgetreten, Thekenkonto): nichts
     * gefragt, denn die Datenbank lehnt diese Abschnitte ab (TCM-97, wie
     * apps/web/src/app/page.tsx). `frei` hat keinen Wert, Home zeigt es nicht.
     */
    static func ohneMitgliedschaft(name: MeinName?) -> HomeInhalt {
        HomeInhalt(name: name, termine: .wert([]), frei: .fehler(""), offen: .wert([]), events: .wert([]), mitglied: false)
    }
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

/**
 * Eine Veranstaltung der vertretenen Personen, wie sie auf der Startseite
 * steht (KreisEvent in Android). Sind Geschwister angemeldet, steht sie
 * einmal da, mit allen in der Reihenfolge der Personen und ihrem Stand
 * (Teil 23, Z-k). Ein Tipp wechselt auf die erste Person.
 */
struct KreisEvent: Equatable, Sendable, Identifiable {
    struct Fuer: Equatable, Sendable {
        let person: IchPerson
        /// mein_stand der Person: "angemeldet" oder "wartend"
        let stand: String?
    }

    let termin: MitgliedEvent
    let fuer: [Fuer]

    var id: String { termin.id }
    /// Die erste Person; zu ihr wechselt ein Tipp.
    var person: IchPerson { fuer[0].person }
    /// "Kai (Warteliste), Lina" (Startseite.eventNamen)
    var namen: String { Startseite.eventNamen(fuer.map { (vorname: $0.person.vorname, stand: $0.stand) }) }
}

/// Eine Zeile unter "Jetzt frei".
struct FreiKarte: Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let bis: String
}

enum HomeLogik {
    // MARK: - Termine des Kreises (termineImKreis, terminNamen)

    /// Die Person im Kreis: die angemeldete ohne Namen am Termin, ein Kind mit.
    static func terminPerson(_ p: IchPerson, selbst: Bool = false) -> TerminPerson {
        TerminPerson(id: p.id, vorname: p.vorname, selbst: selbst)
    }

    /**
     * Die Buchungen des ganzen Kreises (Teil 21, W13): die eigenen zuerst,
     * dann je vertretene Person ihre, mit Kopf abgefragt. Ein Termin, den
     * Geschwister oder Elternteil und Kind teilen, steht einmal da; die Namen
     * am Termin baut terminNamen. Wie apps/web/src/app/page.tsx.
     */
    static func kreisTermine(
        eigene: [MeineBuchung], selbst: TerminPerson, vertreten: [VertreteneTermine], jetzt: Date
    ) -> [TerminImKreis<MeineBuchung>] {
        let listen = [(person: selbst, termine: eigene)]
            + vertreten.map { (person: terminPerson($0.person), termine: $0.buchungen) }
        return Startseite.termineImKreis(listen, schluessel: \.belegungId, now: jetzt)
    }

    /// Was "Als Nächstes" zeigt: die Karte fuer den ersten Termin, darunter bis zu drei Termine mit Namen, der Rest als Zahl.
    struct KreisAnzeige: Equatable, Sendable {
        let erster: TerminImKreis<MeineBuchung>?
        let mitNamen: [TerminImKreis<MeineBuchung>]
        let weitere: Int
    }

    /**
     * Unter der Karte je Person hoechstens eine Zeile, ihr naechster Termin
     * nach der Karte (Teil 23, Z-i); massgeblich ist die erste Person des
     * Termins (`person`, nicht `auch`). So verdraengt ein Kind mit vielen
     * Terminen das Geschwisterkind nicht. Der Rest zaehlt in "weitere".
     */
    static func kreisAnzeige(_ termine: [TerminImKreis<MeineBuchung>], zeilen: Int = 3) -> KreisAnzeige {
        guard let erster = termine.first else { return KreisAnzeige(erster: nil, mitNamen: [], weitere: 0) }
        let rest = termine.dropFirst()
        var personen = Set<String>()
        var mitNamen: [TerminImKreis<MeineBuchung>] = []
        for t in rest where t.namen != nil && mitNamen.count < zeilen {
            if personen.insert(t.person.id).inserted { mitNamen.append(t) }
        }
        return KreisAnzeige(erster: erster, mitNamen: mitNamen, weitere: rest.count - mitNamen.count)
    }

    /// "Du hast gebucht" oder "Kai hat gebucht": bin_bucher gilt fuer die Person, aus deren Liste der Termin kommt.
    static func gebuchtText(_ t: TerminImKreis<MeineBuchung>) -> String? {
        guard t.termin.binBucher == true else { return nil }
        return t.person.selbst ? "Du hast gebucht" : "\(t.person.vorname) hat gebucht"
    }

    /// Ein Tipp wechselt den Umschalter, wenn der Termin einer anderen Person gehoert als der, fuer die gerade gehandelt wird.
    static func wechselZu(_ t: TerminImKreis<MeineBuchung>, handelnd: String?) -> String? {
        t.person.id == handelnd ? nil : t.person.id
    }

    /// Der Name am Termin: "Für Kai" oder "Für Kai, Lina".
    static func fuerText(_ namen: String) -> String { "Für \(namen)" }

    static func fuerText(_ p: IchPerson) -> String { fuerText(p.vorname) }

    /// Fuer den Screenreader: "Dein Termin: …" oder "Für Kai: …".
    static func terminLabel(_ t: TerminImKreis<MeineBuchung>, jetzt: Date) -> String {
        guard let namen = t.namen else { return terminLabel(t.termin, jetzt: jetzt) }
        return "\(fuerText(namen)): \(Startseite.bookingKicker(beginn: t.termin.beginn, ende: t.termin.ende, now: jetzt)), \(zeitSpanne(t.termin)), \(terminArt(t.termin))"
    }

    // MARK: - Veranstaltungen der vertretenen Personen

    /**
     * Veranstaltungen, fuer die eine vertretene Person angemeldet ist oder
     * wartet, nicht abgesagt und nicht vorbei; die naechsten `n` nach Beginn.
     * Eine Veranstaltung mehrerer Geschwister steht einmal da, mit allen
     * Namen (Teil 23, Z-k; vertreteneEvents in Android).
     */
    static func vertreteneEvents(_ je: [VertreteneTermine], jetzt: Date, n: Int = 3) -> [KreisEvent] {
        var reihenfolge: [String] = []
        var nachId: [String: KreisEvent] = [:]
        for v in je {
            for e in v.events where Veranstaltungen.eventIchDabei(e) && e.stand != "abgesagt" && !Veranstaltungen.eventVorbei(e, now: jetzt) {
                let fuer = KreisEvent.Fuer(person: v.person, stand: e.meinStand)
                if let schon = nachId[e.id] {
                    if !schon.fuer.contains(where: { $0.person.id == v.person.id }) {
                        nachId[e.id] = KreisEvent(termin: schon.termin, fuer: schon.fuer + [fuer])
                    }
                } else {
                    nachId[e.id] = KreisEvent(termin: e, fuer: [fuer])
                    reihenfolge.append(e.id)
                }
            }
        }
        // Stabil: bei gleichem Beginn bleibt die Reihenfolge der Personen.
        let alle = reihenfolge.compactMap { nachId[$0] }.enumerated().sorted { a, b in
            let x = Zeit.datum(a.element.termin.beginn) ?? .distantFuture
            let y = Zeit.datum(b.element.termin.beginn) ?? .distantFuture
            return x != y ? x < y : a.offset < b.offset
        }
        return Array(alle.map(\.element).prefix(n))
    }

    /// Fuer den Screenreader: "Für Kai (Warteliste), Lina: Samstag, 21. November, Sommerfest".
    static func vertretenLabel(_ k: KreisEvent) -> String {
        let s = eventStreifen(k.termin)
        return "\(fuerText(k.namen)): \(s.datum), \(s.titel)"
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
