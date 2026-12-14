/**
 * Was "Meine & offene Spiele" zeigt, als reine Funktionen
 *
 * Texte und Auswahl wie apps/mobile/app/(tabs)/plaetze/spiele.tsx, ohne
 * SwiftUI - damit sich jeder Satz ohne Simulator pruefen laesst
 * (SpieleLogikTests). offenesSpielText kommt aus @tcm/core
 * (offeneSpiele.ts) und ist gegen die Golden Files geprueft.
 *
 * Der Unterschied zwischen "gebucht" und "eingetragen" bestimmt, was man
 * darf: der Bucher storniert (buchung_stornieren), ein Mitspieler traegt sich
 * aus (buchung_austragen) - beides nur bis Spielbeginn. Seit dem Austragen die
 * ganze Buchung storniert, sagt die Rueckfrage das ausdruecklich.
 */

import Foundation

/// Die zwei Sichten des Tabs Plaetze (Bereichsreiter.tsx).
enum PlaetzeSicht: String, CaseIterable, Hashable, Sendable {
    case belegung, spiele

    var label: String {
        switch self {
        case .belegung: "Belegung"
        case .spiele: "Meine & offene Spiele"
        }
    }
}

/// Die zwei Abschnitte der Spiele-Sicht.
enum SpieleAbschnitt: Hashable, Sendable {
    case meine, offen
}

/// Was man an einem eigenen Termin tun darf.
enum TerminAktion: Equatable, Sendable {
    /// Bucher: buchung_stornieren
    case stornieren
    /// Mitspieler: buchung_austragen - storniert die ganze Buchung
    case austragen
}

/// Kopf und "Schon dabei"-Zeile einer Karte unter "Offene Spiele" (OffenesSpielText).
struct OffenesSpielText: Equatable, Sendable {
    let kopf: String
    let dabei: String?
}

/// Die Rueckfrage vor dem Stornieren oder Austragen.
struct Rueckfrage: Equatable, Sendable {
    let titel: String
    let text: String
    let knopf: String
}

enum SpieleLogik {
    // MARK: - Reihenfolge

    /// Kommt man ueber "Mitspielen" oder "Alle" bei den offenen Spielen, stehen diese oben (U75).
    static func abschnitte(offeneZuerst: Bool) -> [SpieleAbschnitt] {
        offeneZuerst ? [.offen, .meine] : [.meine, .offen]
    }

    // MARK: - Deine Termine

    /// Was noch nicht vorbei ist, der naechste zuerst - laufende Spiele bleiben stehen.
    static func termine(_ meine: [MeineBuchung], jetzt: Date) -> [MeineBuchung] {
        Startseite.upcomingBookings(meine, now: jetzt)
    }

    /// Die Buchungen, die man selbst gebucht hat - fuer "Du suchst" bei den offenen Spielen.
    static func eigene(_ meine: [MeineBuchung]) -> Set<String> {
        Set(meine.filter { $0.binBucher == true }.map(\.belegungId))
    }

    /// Stornieren oder austragen, nil sobald das Spiel begonnen hat.
    static func aktion(_ b: MeineBuchung, jetzt: Date) -> TerminAktion? {
        let bucher = b.binBucher == true
        let darf = Platzplan.bookingActions(startsAt: b.beginn, own: bucher, joined: !bucher, now: jetzt)
        if bucher { return darf.cancel ? .stornieren : nil }
        return darf.leave ? .austragen : nil
    }

    /// Obere Zeile der Datumskachel: "HEUTE", "MORGEN" oder "MI 4."
    static func kachelTag(_ b: some Zeitraum, jetzt: Date) -> String {
        let tag = Startseite.dayTag(beginn: b.beginn, now: jetzt)
        guard tag != "HEUTE" && tag != "MORGEN", let beginn = Zeit.datum(b.beginn) else { return tag }
        return "\(tag) \(Zeit.berlin.component(.day, from: beginn))."
    }

    /// Die erste Karte ist gelb, wenn sie heute ist.
    static func hervorgehoben(_ b: some Zeitraum, index: Int, jetzt: Date) -> Bool {
        index == 0 && Startseite.dayTag(beginn: b.beginn, now: jetzt) == "HEUTE"
    }

    static func uhrzeit(_ iso: String) -> String {
        Zeit.minutesToTime(Zeit.minutesOf(iso))
    }

    /// Rechts neben "Deine Termine": "1 Buchung", "2 Buchungen"
    static func terminZaehler(_ n: Int) -> String {
        n == 1 ? "1 Buchung" : "\(n) Buchungen"
    }

    /// "Platz 1 · Einzel"
    static func terminTitel(_ b: MeineBuchung) -> String {
        [b.platzName, b.artName].compactMap { Platzplan.nichtLeer($0) }.joined(separator: " · ")
    }

    /// "mit Erika, Jonas", "nur du" oder "du bist eingetragen · gebucht von Max"
    static func terminZeile(_ b: MeineBuchung) -> String {
        if b.binBucher == true {
            let mit = (b.spieler ?? []).compactMap { $0 }.filter { !$0.isEmpty && $0 != b.bucherName }
            return mit.isEmpty ? "nur \(b.fuerName ?? "du")" : "mit \(mit.joined(separator: ", "))"
        }
        let wer = b.fuerName.map { "\($0) ist eingetragen" } ?? "du bist eingetragen"
        return "\(wer) · gebucht von \(b.bucherName ?? "")"
    }

    // MARK: - Handeln ohne Umschalter (Entscheidung 13.12.2026)

    /**
     * Die Termine des ganzen Kreises: je Person ihre meine_buchungen, die
     * eigene Person zuerst. Jeder Termin nur einmal, die eigene Sicht geht vor;
     * Termine der Kinder tragen ihren Namen. Nach Beginn sortiert.
     */
    static func kreisTermine(selbstId: String?, _ je: [(person: IchPerson, termine: [MeineBuchung])]) -> [MeineBuchung] {
        var gesehen = Set<String>()
        let sortiert = je.enumerated().sorted { a, b in
            let ra = a.element.person.id == selbstId ? 0 : 1
            let rb = b.element.person.id == selbstId ? 0 : 1
            return ra != rb ? ra < rb : a.offset < b.offset
        }
        return sortiert
            .flatMap { e in
                e.element.termine.map { t -> MeineBuchung in
                    guard e.element.person.id != selbstId else { return t }
                    var c = t
                    c.fuerId = e.element.person.id
                    c.fuerName = e.element.person.vorname
                    return c
                }
            }
            .filter { gesehen.insert($0.belegungId).inserted }
            .enumerated()
            .sorted { $0.element.beginn != $1.element.beginn ? $0.element.beginn < $1.element.beginn : $0.offset < $1.offset }
            .map(\.element)
    }

    /**
     * Offene Spiele aus Sicht des Kreises: dabei ist, wer einen Termin dazu
     * hat. Hat nur ein Kind ihn, steht sein Name. Massgeblich sind die Termine,
     * nicht bin_dabei: das gilt fuer die vorbelegte Person, und das kann bei
     * einem Elternteil ohne Mitgliedschaft das Kind sein.
     */
    static func kreisOffene(_ offen: [OffenesSpiel], meine: [MeineBuchung]) -> [OffenesSpiel] {
        let je = Dictionary(meine.map { ($0.belegungId, $0) }, uniquingKeysWith: { a, _ in a })
        return offen.map { o in
            guard let t = je[o.belegungId] else { return o }
            var c = o
            c.binDabei = true
            c.kindName = t.fuerName
            return c
        }
    }

    /// Der Marker eines Termins: "Dein Spiel", "Du bist dabei", "Gebucht für Kai", "Kai ist dabei".
    static func terminMarker(_ b: MeineBuchung) -> String {
        switch (b.fuerName, b.binBucher == true) {
        case let (name?, true): "Gebucht für \(name)"
        case let (name?, false): "\(name) ist dabei"
        case (nil, true): "Dein Spiel"
        case (nil, false): "Du bist dabei"
        }
    }

    /// Fuer den Screenreader, die ganze Karte in einem Satz.
    static func terminLabel(_ b: MeineBuchung, jetzt: Date) -> String {
        let laeuft = aktion(b, jetzt: jetzt) == nil ? ", läuft" : ""
        return "\(Startseite.dayLabel(beginn: b.beginn, now: jetzt)), \(HomeLogik.zeitSpanne(b)), "
            + "\(terminTitel(b)), \(terminZeile(b))\(laeuft)"
    }

    /// Der Knopf rechts an der Karte
    static func optionenLabel(_ b: MeineBuchung, jetzt: Date) -> String {
        "Optionen für \(Startseite.dayLabel(beginn: b.beginn, now: jetzt)) \(uhrzeit(b.beginn))"
    }

    static func aktionText(_ a: TerminAktion) -> String {
        switch a {
        case .stornieren: "Buchung stornieren"
        case .austragen: "Mich austragen"
        }
    }

    static func rueckfrage(_ a: TerminAktion) -> Rueckfrage {
        switch a {
        case .stornieren:
            Rueckfrage(
                titel: "Buchung stornieren?",
                text: "Der Platz wird wieder frei. Alle Mitspieler werden benachrichtigt.",
                knopf: "Stornieren"
            )
        case .austragen:
            Rueckfrage(
                titel: "Austragen und Buchung stornieren?",
                text: "Wenn du dich austrägst, wird die ganze Buchung storniert. "
                    + "Der Bucher und alle Mitspieler werden benachrichtigt.",
                knopf: "Austragen und stornieren"
            )
        }
    }

    // MARK: - Offene Spiele

    /// "A", "A und B", "A, B und C" (aufzaehlung)
    static func aufzaehlung(_ namen: [String]) -> String {
        guard namen.count > 1 else { return namen.first ?? "" }
        return "\(namen.dropLast().joined(separator: ", ")) und \(namen[namen.count - 1])"
    }

    /// offenesSpielText aus @tcm/core
    static func offenesSpielText(ownerName: String?, players: [String?], frei: Int, eigenes: Bool = false) -> OffenesSpielText {
        let wer = eigenes ? "Du suchst" : "\(Platzplan.nichtLeer(ownerName) ?? "Jemand") sucht"
        // "Mitspieler" lautet im Plural gleich; die Zahl traegt den Unterschied
        let n = max(frei, 0)
        let namen = players.compactMap { Platzplan.nichtLeer($0) }
        return OffenesSpielText(
            kopf: "\(wer) \(n == 1 ? "einen" : String(n)) Mitspieler",
            dabei: namen.isEmpty ? nil : "Schon dabei: \(aufzaehlung(namen))"
        )
    }

    static func offenesSpielText(_ o: OffenesSpiel, eigene: Set<String>) -> OffenesSpielText {
        offenesSpielText(ownerName: o.bucherName, players: o.spieler ?? [], frei: o.frei ?? 0, eigenes: eigene.contains(o.belegungId))
    }

    /// Bucher und Mitspieler; players nennt die Mitspieler ohne den Bucher.
    static func leute(_ o: OffenesSpiel) -> [String] {
        [o.bucherName ?? ""] + (o.spieler ?? []).compactMap { $0 }
    }

    /// "Morgen · Platz 3"
    static func spielKicker(_ o: OffenesSpiel, jetzt: Date) -> String {
        "\(Startseite.dayLabel(beginn: o.beginn, now: jetzt)) · \(o.platzName ?? "")"
    }

    /// "Doppel · 2 von 4 dabei"
    static func besetzung(_ o: OffenesSpiel) -> String {
        let dabei = 1 + (o.spieler ?? []).count
        let gesamt = dabei + max(o.frei ?? 0, 0)
        return "\(o.artName ?? "") · \(dabei) von \(gesamt) dabei"
    }

    /// "2 von 4 dabei"
    static func besetzungKurz(dabei: Int, frei: Int) -> String {
        "\(dabei) von \(dabei + max(frei, 0)) dabei"
    }

    /// Zusatz, wenn die Suche eingeschraenkt ist: "LK 10–16 · Herren", "bis LK 16", "Damen" - sonst nil.
    static func filterZusatz(_ o: OffenesSpiel) -> String? {
        o.suchfilter.kurztext
    }

    /// Nicht fuer eigene, schon besetzte oder begonnene Spiele (buchung_mitspielen).
    static func darfMitspielen(_ o: OffenesSpiel, eigene: Set<String>, jetzt: Date) -> Bool {
        Platzplan.bookingActions(
            startsAt: o.beginn, own: eigene.contains(o.belegungId), joined: o.binDabei, partnerWanted: true,
            free: o.frei, now: jetzt
        ).join
    }

    static func mitspielenLabel(_ o: OffenesSpiel, jetzt: Date) -> String {
        "Mitspielen: \(o.artName ?? "") \(Startseite.dayLabel(beginn: o.beginn, now: jetzt)) \(uhrzeit(o.beginn))"
    }

    /// Initialen fuer die runden Marken: erster und letzter Teil des Namens.
    static func initialen(_ name: String) -> String {
        let teile = name.split(whereSeparator: \.isWhitespace)
        guard let erstes = teile.first?.first else { return "" }
        let letztes = teile.count > 1 ? teile.last?.first.map(String.init) ?? "" : ""
        return (String(erstes) + letztes).uppercased()
    }
}
