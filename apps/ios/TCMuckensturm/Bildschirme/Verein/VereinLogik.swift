/**
 * Was der Tab Verein zeigt, als reine Funktionen
 *
 * Texte wie apps/mobile/app/(tabs)/verein/ (getraenke.tsx, veranstaltung/[id].tsx),
 * ohne SwiftUI - damit sich jeder Satz ohne Simulator pruefen laesst
 * (VereinLogikTests). Die Regeln selbst stehen im Kern (Getraenke,
 * Veranstaltungen); hier nur, was die Bildschirme daraus zusammensetzen.
 */

import Foundation

enum VereinReiter: String, CaseIterable, Sendable {
    case getraenke, veranstaltungen, arbeitsdienst

    var label: String {
        switch self {
        case .getraenke: "Getränke"
        case .veranstaltungen: "Veranstaltungen"
        case .arbeitsdienst: "Arbeitsdienst"
        }
    }
}

enum VereinLogik {
    // MARK: - Getraenke

    private static let quelle = ["theke": "Theke", "verwaltung": "Verwaltung", "app": "App"]

    /// Woher eine Entnahme kommt; Unbekanntes gilt als App.
    static func quelleText(_ source: String?) -> String {
        quelle[source ?? ""] ?? "App"
    }

    /// "Do., 29.10., 18:05" wie Intl.DateTimeFormat("de-DE", {weekday: "short", day, month, hour, minute})
    static func zeitpunkt(_ iso: String?) -> String {
        guard let iso, let d = Zeit.datum(iso) else { return "" }
        let k = Zeit.berlin.dateComponents([.day, .month, .hour, .minute], from: d)
        return "\(Zeit.kurzerWochentag(d))., "
            + String(format: "%02d.%02d., %02d:%02d", k.day ?? 0, k.month ?? 0, k.hour ?? 0, k.minute ?? 0)
    }

    /// Die Unterzeile in "Zuletzt": "Do., 29.10., 18:05 · App · zurückgenommen"
    static func entnahmeZeile(_ g: EigenesGetraenk) -> String {
        let zurueck = g.storniertAm != nil ? " · zurückgenommen" : ""
        return "\(zeitpunkt(g.angelegtAm)) · \(quelleText(g.quelle))\(zurueck)"
    }

    /// "2× Bier", eins ohne Zahl
    static func entnahmeTitel(_ g: EigenesGetraenk) -> String {
        let menge = g.menge ?? 1
        return "\(menge > 1 ? "\(menge)× " : "")\(g.getraenkName ?? "")"
    }

    /// "Nicht eingetragen: 2× Bier, 1× Cola. Warum."
    static func nichtEingetragen(_ posten: [String], _ grund: String) -> String {
        "Nicht eingetragen: \(posten.joined(separator: ", ")). \(grund)"
    }

    /// Ein neuer Preis, oder ein Artikel fehlt jetzt. Der Betrag kann dabei gleich bleiben.
    static func karteGeaendert(_ vorher: Int, _ jetzt: Int) -> String {
        "Die Getränkekarte hat sich geändert"
            + (jetzt == vorher ? "." : ": jetzt \(Geld.formatCents(jetzt)) statt \(Geld.formatCents(vorher)).")
    }

    /// Ohne Antwort, ob `posten` "eingetragen" oder "zurückgenommen" ist. Neu eingetragen, kostete er vielleicht doppelt.
    static func entnahmeOffen(_ posten: [String], _ was: String) -> String {
        "Keine Antwort erhalten. \(posten.joined(separator: ", ")) \(posten.count == 1 ? "ist" : "sind") vielleicht schon \(was). "
            + "Prüfe zuerst deine Entnahmen im laufenden Monat."
    }

    static let zuruecknehmenOffen = Fehlschlag.ohneAntwort("Die Entnahme ist vielleicht schon zurückgenommen.", imBlatt: false)

    /// "Rückgängig" brach ab. `offen` ist vielleicht trotzdem zurueckgenommen, `noch` sicher nicht.
    static func rueckgaengigBericht(offen: [String], noch: [String], fertig: [String]) -> String {
        [
            offen.isEmpty ? nil : entnahmeOffen(offen, "zurückgenommen"),
            noch.isEmpty ? nil : "Nicht zurückgenommen: \(noch.joined(separator: ", ")).",
            fertig.isEmpty ? nil : "Zurückgenommen: \(fertig.joined(separator: ", ")).",
        ].compactMap { $0 }.joined(separator: " ")
    }

    /// Der Monat in Berlin: "2026-12"
    static func monat(_ jetzt: Date) -> String { String(Zeit.berlinDay(jetzt).prefix(7)) }

    /// Kicker der Monatskarte: "Oktober · läuft noch"
    static func monatKicker(_ jetzt: Date) -> String {
        "\(Zeit.monatLang(jetzt)) · läuft noch"
    }

    /// "3 Entnahmen · wird mit der Monatsabrechnung eingezogen"
    static func entnahmenText(_ anzahl: Int) -> String {
        "\(anzahl) \(anzahl == 1 ? "Entnahme" : "Entnahmen") · wird mit der Monatsabrechnung eingezogen"
    }

    /// Das Symbol einer Zeile der Karte: Glas fuer Bier und Wein, Tasse fuer Heisses, Besteck fuer Essen, sonst die Flasche.
    static func artikelSymbol(_ a: Getraenk) -> String {
        if a.kategorie == "speise" { return "fork.knife" }
        let n = (a.name ?? "").lowercased()
        if ["bier", "radler", "weizen", "pils", "wein", "sekt", "spritz"].contains(where: n.contains) && !n.contains("wasser spritzig") {
            return "wineglass"
        }
        if ["kaffee", "tee", "espresso", "cappuccino", "kakao"].contains(where: n.contains) { return "cup.and.saucer" }
        return "waterbottle"
    }

    /// "18:05 · App" unter einer Entnahme; der Tag steht darueber.
    static func entnahmeUhrzeit(_ g: EigenesGetraenk) -> String {
        guard let iso = g.angelegtAm, let d = Zeit.datum(iso) else { return quelleText(g.quelle) }
        let k = Zeit.berlin.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", k.hour ?? 0, k.minute ?? 0) + " · \(quelleText(g.quelle))"
    }

    /// Die Entnahmen je Tag, der neueste oben: "Heute", "Gestern", sonst "Do, 26. November".
    static func nachTag(_ liste: [EigenesGetraenk], jetzt: Date) -> [(titel: String, buchungen: [EigenesGetraenk])] {
        let heute = Zeit.berlinDay(jetzt)
        let gestern = Zeit.berlinDay(jetzt.addingTimeInterval(-86_400))
        var ergebnis: [(titel: String, buchungen: [EigenesGetraenk])] = []
        for g in liste {
            let d = g.angelegtAm.flatMap(Zeit.datum)
            let tag = d.map(Zeit.berlinDay) ?? ""
            let titel: String
            if tag == heute { titel = "Heute" }
            else if tag == gestern { titel = "Gestern" }
            else if let d {
                let k = Zeit.berlin.dateComponents([.day], from: d)
                titel = "\(Zeit.kurzerWochentag(d)), \(k.day ?? 0). \(Zeit.monatLang(d))"
            } else { titel = "" }
            if let i = ergebnis.firstIndex(where: { $0.titel == titel }) {
                ergebnis[i].buchungen.append(g)
            } else {
                ergebnis.append((titel, [g]))
            }
        }
        return ergebnis
    }

    /// Die erste Eckdaten-Zeile: "Dienstag, 8. Dezember" und darunter "19–23:30 Uhr".
    static func tagUndUhr(_ e: MitgliedEvent) -> (tag: String, uhr: String) {
        let lang = Veranstaltungen.eventLangeZeit(beginn: e.beginn, ende: e.ende)
        guard let i = lang.range(of: " · ") else { return (lang, "") }
        return (String(lang[..<i.lowerBound]), String(lang[i.upperBound...]))
    }

    /// "1. Dezember" fuer den Anmeldeschluss.
    static func tagLang(_ iso: String) -> String {
        guard let d = Zeit.datum(iso) else { return Veranstaltungen.eventTagKurz(iso) }
        let k = Zeit.berlin.dateComponents([.day], from: d)
        return "\(k.day ?? 0). \(Zeit.monatLang(d))"
    }

    /// "Noch 9 Plätze frei"; ohne Obergrenze die Belegung.
    static func platzText(_ e: MitgliedEvent) -> String {
        guard let frei = Veranstaltungen.eventFrei(e) else { return Veranstaltungen.eventBelegungText(e) }
        if frei <= 0 { return "Ausgebucht" }
        return frei == 1 ? "Noch 1 Platz frei" : "Noch \(frei) Plätze frei"
    }

    /// Links in der Fussleiste: "12,50 € p. P.", "+3 h Arbeitsdienst" oder "Kostenlos".
    static func fussTitel(_ e: MitgliedEvent) -> String {
        if let fee = e.gebuehrCent, fee != 0 { return "\(Geld.formatCents(fee)) p. P." }
        if e.art == "arbeitseinsatz", let h = e.stunden, h > 0 { return "+\(Veranstaltungen.stundenText(h)) h Arbeitsdienst" }
        return "Kostenlos"
    }

    /// Unterzeile einer Kachel: "2,50 € · 0,5 l"
    static func artikelZeile(_ a: Getraenk) -> String {
        let preis = Geld.formatCents(a.preisCent ?? 0)
        guard let d = a.beschreibung, !d.isEmpty else { return preis }
        return "\(preis) · \(d)"
    }

    /// Die Eintragen-Leiste: "3 Getränke · 7,50 €"
    static func korbMenge(stueck: Int, sorten: Int) -> String {
        "\(stueck) \(stueck == 1 ? "Getränk" : "Getränke") · \(sorten) \(sorten == 1 ? "Sorte" : "Sorten")"
    }

    static func korbZeile(stueck: Int, sorten: Int, betrag: Int) -> String {
        "\(korbMenge(stueck: stueck, sorten: sorten)) · \(Geld.formatCents(betrag))"
    }

    /// Die Rueckfrage beim Verlassen mit vollem Korb.
    static func erinnerung(stueck: Int, betrag: Int) -> String {
        "\(Getraenke.basketReminder(count: stueck, totalCents: betrag)) Gebucht wird erst mit „Eintragen“ – die Auswahl bleibt gemerkt."
    }

    /**
     * Der Hinweis zum Zuruecknehmen (entnahmeStornoHinweis in packages/core,
     * gegen die Golden Files). Die Minuten kommen aus getraenkekarte.storno_minuten
     * (Teil 21, S9); alle Zeilen tragen denselben Wert. Fehlt er, steht der Satz
     * ohne Zahl da; bei 0 nimmt der Vorstand zurueck (Teil 24, Y-a). Ob eine
     * Entnahme noch geht, entscheidet je Zeile stornierbar_bis.
     */
    static func stornoHinweis(_ karte: [Getraenk]) -> String {
        stornoHinweis(minuten: karte.lazy.compactMap(\.stornoMinuten).first)
    }

    static func stornoHinweis(minuten: Int?) -> String {
        guard let minuten, minuten >= 0 else {
            return "Eine Entnahme lässt sich kurz nach dem Eintragen selbst zurücknehmen. Danach hilft der Vorstand weiter."
        }
        switch minuten {
        case 0: return "Eine Entnahme nimmt der Vorstand zurück."
        case 1: return "Eine Entnahme lässt sich 1 Minute lang selbst zurücknehmen. Danach hilft der Vorstand weiter."
        default: return "Eine Entnahme lässt sich \(minuten) Minuten lang selbst zurücknehmen. Danach hilft der Vorstand weiter."
        }
    }

    // MARK: - Veranstaltung im Detail

    /// Abgesagt ist abgesagt: dann zaehlt die Anmeldung nicht mehr, es gibt nur den Hinweis.
    /// Zum Teilen: "Herbstfest\nFr, 27.11.2026, 18 Uhr\nClubhaus\nTC Muckensturm"
    static func teilenText(_ e: MitgliedEvent) -> String {
        [e.titel, Veranstaltungen.eventZeitText(beginn: e.beginn, ende: e.ende), Platzplan.nichtLeer(e.ort), "TC Muckensturm"]
            .compactMap { $0 }
            .joined(separator: "\n")
    }

    static func dabei(_ e: MitgliedEvent) -> Bool {
        e.stand != "abgesagt" && Veranstaltungen.eventIchDabei(e)
    }

    /// Bis zum Anmeldeschluss gibt es nur die Vorschau. Danach gilt der gelieferte Forderungsstand.
    static func meineGebuehr(_ e: MitgliedEvent) -> String? {
        guard e.meinStand == "angemeldet", let cent = e.meineGebuehrCent, cent > 0 else { return nil }
        let betrag = Geld.formatCents(cent)
        if let stand = e.meineForderungStand {
            return "\(betrag) · \(Veranstaltungen.forderungsstand[stand] ?? stand)"
        }
        let tag = Veranstaltungen.eventTagKurz(Veranstaltungen.eventSchluss(e))
        return "\(betrag) · wird nach dem Anmeldeschluss am \(tag) fällig"
    }

    static func preisHinweis(_ e: MitgliedEvent, now: Date) -> String? {
        guard e.stand == "veroeffentlicht", !Veranstaltungen.eventSchlussVorbei(e, now: now) else { return nil }
        if Veranstaltungen.eventPreisNurBeiZusage(e) { return "Du zahlst nur, wenn du nachrückst. Die Gebühr wird nach dem Anmeldeschluss fällig." }
        return (e.begleitpersonenErlaubt == true ? "Auch für Begleitpersonen. " : "")
            + "Die Gebühr wird nach dem Anmeldeschluss fällig und per Lastschrift eingezogen."
    }

    /// Die Rueckfrage vor dem Abmelden.
    static func abmeldenFrage(_ e: MitgliedEvent, now: Date) -> String {
        if e.meinStand != "wartend", (e.gebuehrCent ?? 0) != 0, Veranstaltungen.eventSchlussVorbei(e, now: now) {
            return "Der Anmeldeschluss ist vorbei – die Gebühr bleibt trotzdem fällig. Wirklich abmelden?"
        }
        return "Wirklich abmelden?"
    }

    /// Der Knopf im Aenderungsformular, angemeldet mit Gebuehr mit dem neuen Betrag.
    static func aenderungKnopf(_ e: MitgliedEvent, begleitpersonen: Int) -> String {
        guard let fee = e.gebuehrCent, fee != 0, e.meinStand == "angemeldet" else { return "Änderung sichern" }
        return "Änderung sichern · \(Geld.formatCents(Veranstaltungen.eventGebuehrCents(fee, begleitpersonen: begleitpersonen)))"
    }

    /// Unter "Begleitpersonen": der Preis je Person oder wer gemeint ist.
    static func begleitHinweis(_ e: MitgliedEvent) -> String {
        guard let fee = e.gebuehrCent, fee != 0 else { return "Familie, Freunde" }
        return "je \(Geld.formatCents(fee))"
    }

    /// Passt die Gruppe nicht mehr, sagt das Formular es vor dem Absenden.
    static func wartelisteVorab(begleitpersonen: Int) -> String {
        "Für \(begleitpersonen > 0 ? "euch alle" : "dich") ist gerade kein Platz frei – du kommst auf die Warteliste "
            + "und rückst automatisch nach, wenn etwas frei wird."
    }

    /// Wenn es nichts zu tun gibt: warum nicht.
    static func nichtsZuTun(_ e: MitgliedEvent, now: Date) -> String {
        if e.stand == "abgesagt" { return "Diese Veranstaltung ist abgesagt." }
        if Veranstaltungen.eventVorbei(e, now: now) { return "Diese Veranstaltung ist vorbei." }
        if e.mitAnmeldung != true { return "Ohne Anmeldung – komm einfach vorbei." }
        if Veranstaltungen.eventBegonnen(e, now: now) { return "Die Veranstaltung läuft schon." }
        return "Der Anmeldeschluss ist vorbei."
    }

    /// Die Marken unter dem Kopf: Art und - abgesagt oder vorbei - der Stand.
    static func marken(_ e: MitgliedEvent, now: Date) -> [MeineMarke] {
        let art = e.art ?? ""
        var liste = [MeineMarke(text: Veranstaltungen.artLabel[art] ?? art, ton: Veranstaltungen.artTon[art] ?? .grau)]
        if e.stand == "abgesagt" || Veranstaltungen.eventVorbei(e, now: now) {
            liste.append(Veranstaltungen.eventStatusMarke(e, now: now))
        }
        return liste
    }

    // MARK: - Anmelden

    static func anmeldenText(warteliste: Bool) -> String {
        warteliste ? "Auf die Warteliste" : "Anmelden"
    }

    static func angemeldetText(wartet: Bool) -> String {
        wartet ? "Du stehst auf der Warteliste" : "Du bist angemeldet"
    }

    /// Der eigene Stand in einem Satz. Nie angemeldet: nil.
    static func standSatz(_ e: MitgliedEvent) -> String? {
        if e.stand == "abgesagt" { return "Diese Veranstaltung ist abgesagt." }
        if e.meinStand == "abgemeldet" { return "Du bist abgemeldet." }
        return dabei(e) ? angemeldetText(wartet: e.meinStand == "wartend") + "." : nil
    }

    /// Der Stand, den der Knopf ankuendigt.
    static func erwartet(_ a: Anmeldung, _ e: MitgliedEvent) -> String {
        switch a.art {
        case .neu: Veranstaltungen.eventNurWarteliste(e, begleitpersonen: a.begleitpersonen) ? "wartend" : "angemeldet"
        case .aendern: e.meinStand ?? "angemeldet"
        case .ab: "abgemeldet"
        }
    }

    /// Was daraus wurde.
    static func ergebnisSatz(_ a: Anmeldung, stand: String, erwartet: String) -> String {
        let wartet = stand == "wartend"
        switch a.art {
        case .ab: return "Du bist abgemeldet."
        case .aendern where wartet: return "Geändert – du stehst weiter auf der Warteliste."
        case .aendern: return stand == erwartet ? "Deine Anmeldung ist geändert." : "Geändert – du bist jetzt angemeldet."
        case .neu where stand == erwartet: return angemeldetText(wartet: wartet) + "."
        case .neu where wartet: return "Für \(a.begleitpersonen > 0 ? "euch alle" : "dich") war kein Platz mehr frei. Du stehst auf der Warteliste."
        case .neu: return "Es war doch noch Platz: Du bist angemeldet."
        }
    }

    /// Beim Aendern ist man gar nicht mehr dabei.
    static func nichtGeaendert(_ e: MitgliedEvent) -> String {
        "Nicht gespeichert: " + (e.stand == "abgesagt" ? "Die Veranstaltung ist abgesagt." : "Du bist inzwischen abgemeldet.")
    }

    /// Keine Antwort, und auch in der Datenbank steht noch nichts davon.
    static func ohneAntwort(_ art: Anmeldung.Art) -> String {
        switch art {
        case .neu: "Keine Antwort erhalten. Du bist vielleicht schon angemeldet. Ein zweiter Versuch meldet dich nicht doppelt an."
        case .aendern: "Keine Antwort erhalten. Deine Änderung ist vielleicht schon gespeichert. Ein zweiter Versuch schadet nicht."
        case .ab: Fehlschlag.ohneAntwort("Du bist vielleicht schon abgemeldet.", imBlatt: false)
        }
    }
}
