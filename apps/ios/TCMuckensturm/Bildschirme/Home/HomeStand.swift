/**
 * Was Home aus einem frueheren Laden zeigt
 *
 * Beim Start der letzte Stand (Daten/LetzterStand.swift), spaeter das, was bei fehlendem Netz stehen bleibt. Wie
 * HomeInhalt in HomeLogik.kt der Android-App; die Regeln stehen in docs/native/app-api.md, "Letzter Stand".
 */

import Foundation

extension HomeInhalt {
    /// Etwas blieb ohne Antwort; was die Datenbank ablehnt, zaehlt nicht.
    var ohneAntwort: Bool {
        veraltet != nil || termine.ohneAntwort || frei.ohneAntwort || offen.ohneAntwort || events.ohneAntwort
    }

    /// Nur ein ganz frischer Stand wird fuer den naechsten Start gemerkt.
    var vollstaendig: Bool {
        veraltet == nil && ich != nil && termine.wert != nil && offen.wert != nil && events.wert != nil
    }

    /// Die Datenbank verweigert etwas, das der letzte Stand noch zeigen wuerde.
    var verweigert: Bool { termine.verweigert || offen.verweigert || events.verweigert }

    /// Was beim Start sofort dasteht. Vergangenes faellt weg; was dann offen ist, wartet auf die frische Antwort.
    static func aus(_ stand: LetzterStand, jetzt: Date) -> HomeInhalt {
        let inhalt = HomeInhalt(
            name: stand.ich.name, termine: .wert(stand.termine), frei: .laedt, offen: .wert(stand.offen), events: .wert(stand.events),
            mitglied: stand.mitglied, geladen: stand.geladen
        )
        return inhalt.nochGueltig(jetzt)
    }

    /**
     * Ohne Antwort bleibt stehen, was vorher da war. Eine Absage der Datenbank gilt dagegen, und "Jetzt frei" bleibt nie alt
     * stehen: Der Platz kann laengst vergeben sein.
     */
    func ueber(_ vorher: HomeInhalt?) -> HomeInhalt {
        guard let alt = vorher?.nochGueltig(geladen), alt.mitglied == mitglied else { return self }
        var ausfall: String?
        func bleibt<T>(_ neu: Abschnitt<T>, _ alt: Abschnitt<T>) -> Abschnitt<T> {
            guard case let .fehler(text, true) = neu, case .wert = alt else { return neu }
            ausfall = ausfall ?? text
            return alt
        }
        var gesamt = HomeInhalt(
            name: name ?? alt.name, termine: bleibt(termine, alt.termine), frei: frei, offen: bleibt(offen, alt.offen),
            events: bleibt(events, alt.events), mitglied: mitglied, ich: ich, geladen: geladen
        )
        gesamt.veraltet = ausfall.map { Veraltet(seit: alt.veraltet?.seit ?? alt.geladen, fehler: $0) }
        return gesamt
    }

    /// Ohne das, was seitdem vorbei ist.
    private func nochGueltig(_ jetzt: Date) -> HomeInhalt {
        let seit = veraltet?.seit ?? geladen
        let selberTag = Zeit.berlinDay(seit) == Zeit.berlinDay(jetzt)
        // Blieb nichts uebrig, weiss erst die frische Antwort, was jetzt da ist. Auch "Noch nichts geplant" von gestern
        // sagt nichts ueber heute.
        func rest<T>(_ alle: Abschnitt<[T]>, _ gilt: (T) -> Bool) -> Abschnitt<[T]> {
            guard let liste = alle.wert else { return alle }
            let rest = liste.filter(gilt)
            return rest.isEmpty && !(liste.isEmpty && selberTag) ? .laedt : .wert(rest)
        }
        return HomeInhalt(
            name: name,
            // Nach dem Spiel hat die Getraenkekarte noch eine Weile Vorrang (HomeLogik.nachSpiel).
            termine: rest(termine) { t in Zeit.datum(t.ende).map { jetzt < $0 } == true || HomeLogik.nachSpiel([t], jetzt: jetzt) },
            frei: frei,
            offen: rest(offen) { o in Zeit.datum(o.beginn).map { jetzt < $0 } == true },
            events: rest(events) { !Veranstaltungen.eventVorbei($0, now: jetzt) },
            mitglied: mitglied, ich: ich, geladen: geladen, veraltet: veraltet
        )
    }
}

private extension Abschnitt {
    var ohneAntwort: Bool {
        if case .fehler(_, true) = self { true } else { false }
    }

    var verweigert: Bool {
        if case .fehler(_, false) = self { true } else { false }
    }
}
