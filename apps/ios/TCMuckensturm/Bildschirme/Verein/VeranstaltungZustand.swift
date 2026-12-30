/**
 * Eine Veranstaltung und die eigene Anmeldung dazu
 *
 * Anmelden, auf die Warteliste, aendern und abmelden gehen alle durch
 * `sende`: Kommt keine Antwort, sieht es nach, ob es trotzdem ankam, und
 * behauptet sonst nichts. Ohne Ansicht, damit sich das ohne Ansicht pruefen
 * laesst.
 */

import Foundation

@MainActor @Observable
final class VeranstaltungZustand {
    let id: String
    private var detail: VeranstaltungDetail?
    private(set) var nachgerueckt = false
    private(set) var fehler: String?
    private(set) var laedt = true
    private(set) var aktualisiert = false
    /// Nur, was der Haken nicht zeigen konnte.
    private(set) var meldung: Ergebnis?
    /// Die Anmeldekarte: neu anmelden oder die bestehende Anmeldung aendern.
    var karte = false
    let abmelden = Vorgang()
    /// Etwas ist unterwegs, oder sein Haken steht noch: Bis dahin bleibt alles, wie es beim Absenden war, und ein zweites
    /// geht nicht hinaus.
    private var fest: VeranstaltungDetail?
    /// Was ohne Antwort blieb, mit dem angekuendigten Stand: Es gilt vielleicht schon oder kommt noch an.
    private var offen: [Anmeldung: String] = [:]
    @ObservationIgnored private var anfrage = 0

    init(id: String) { self.id = id }

    var gezeigt: VeranstaltungDetail? { fest ?? detail }
    var gesperrt: Bool { fest != nil }
    /// Ein Versuch blieb ohne Antwort. Dann gilt vielleicht schon er, auch wenn die Eingabe wieder zurueck ist.
    var ungewiss: Bool { !offen.isEmpty }

    // MARK: - Blatt und App

    func oeffneKarte() {
        meldung = nil
        abmelden.eingabeGeaendert()
        karte = true
    }

    /// Ging etwas ohne Antwort hinaus, ist es inzwischen vielleicht angekommen.
    func karteZu(_ sitzung: Sitzung) {
        if !gesperrt, ungewiss { ladeNeu(sitzung, sichtbar: false) }
    }

    /// Auf der Warteliste ist man inzwischen vielleicht nachgerueckt.
    func wiederDa(_ sitzung: Sitzung) {
        guard let e = detail?.event, e.meinStand == "wartend", e.stand != "abgesagt", !aktualisiert, !gesperrt, !karte else { return }
        ladeNeu(sitzung)
    }

    // MARK: - Senden

    /**
     * Kommt keine Antwort, zaehlt, was in der Datenbank steht; nach einem Nein nur, wenn genau das davor schon ohne Antwort
     * hinausging. Kommt es anders als angekuendigt, geht es sofort und ohne Haken weiter.
     */
    func sende(_ v: Vorgang, _ a: Anmeldung, _ sitzung: Sitzung) {
        guard !gesperrt, let vorher = detail, let lauf = v.starte() else { return }
        (fest, meldung) = (vorher, nil)
        let (daten, erwartet) = (Vereinsdaten(sitzung.rpc), VereinLogik.erwartet(a, vorher.event))
        // Steht genau das schon da, beweist Nachsehen nichts: Ein frueherer Versuch kann noch ankommen.
        let (schon, nochmal) = (a.steht(vorher.event), offen[a] != nil)
        sitzung.imKonto { [self] in
            var r = await daten.sende(id, a)
            if Task.isCancelled { return }
            var da: MitgliedEvent?
            if case let .failure(nein) = r {
                if nein.ohneAntwort, !schon { offen[a] = erwartet }
                // Auch nach einem Nein zu etwas anderem: Kam der Versuch davor an, aendert die Karte von da an diese Anmeldung.
                if nein.ohneAntwort || ungewiss { da = await laden(sitzung, nachsehen: true) }
                if Task.isCancelled { return }
                if let da, nein.ohneAntwort || nochmal, !schon, a.steht(da) { r = .success(da.meinStand ?? erwartet) }
            }
            switch r {
            case let .success(stand):
                offen = [:]
                if da == nil { detail = detail?.nach(a, stand: stand) }
                let weiter = { [self] (haken: Haken) in
                    fest = nil
                    if haken.schliesst { karte = false }
                    // Die Seite bleibt, und man kann sich wieder an- und noch einmal abmelden.
                    if a.art == .ab { v.vergiss() }
                    if let text = haken.leiste(VereinLogik.ergebnisSatz(a, stand: stand, erwartet: erwartet)) { melde(.erfolg(text)) }
                }
                if stand != erwartet, v.gilt(lauf) {
                    v.ohneErgebnis(lauf)
                    ErgebnisHaptik.senden(.success)
                    weiter(Haken(gesehen: false, schliesst: true))
                } else {
                    v.gelungen(lauf, dann: weiter)
                }
                if da == nil { await laden(sitzung) }
            case let .failure(nein):
                fest = nil
                // Kam ein frueherer Versuch an, geht es jetzt um eine Aenderung.
                let art = a.art == .neu && detail.map { VereinLogik.dabei($0.event) } == true ? .aendern : a.art
                let grund = nein.ohneAntwort ? VereinLogik.ohneAntwort(art) : nein.text
                let fehlschlag = Fehlschlag(text: grund, wiederholbar: nein.ohneAntwort && a.art != .ab, ohneAntwort: nein.ohneAntwort)
                if !v.gescheitert(lauf, fehlschlag, dahinter: a.art != .ab) {
                    ErgebnisHaptik.senden(.error)
                    melde(.fehler(grund))
                }
            }
        }
    }

    private func melde(_ r: Ergebnis) {
        meldung = r
        FehlerAnsage.beimWechsel(r.meldung)
    }

    // MARK: - Laden

    func ladeNeu(_ sitzung: Sitzung, sichtbar: Bool = true) {
        sitzung.imKonto { [self] in await laden(sitzung, nachladen: sichtbar) }
    }

    /// Was jetzt in der Datenbank steht. nil: Es laesst sich nicht laden, also ist nichts bewiesen. `nachsehen`: Darauf
    /// wartet ein Knopf, und der zeigt dann auch den Grund.
    @discardableResult
    func laden(_ sitzung: Sitzung, nachladen: Bool = false, nachsehen: Bool = false) async -> MitgliedEvent? {
        // Eine spaete Antwort darf keine neuere Zusage oder Abmeldung ueberschreiben.
        anfrage += 1
        let (nummer, konto, grund, alteMeldung) = (anfrage, sitzung.kontoRunde, abmelden.fehler, meldung)
        if nachladen { aktualisiert = true }
        defer { if nummer == anfrage { (laedt, aktualisiert) = (false, false) } }
        do {
            let (id, daten) = (id, Vereinsdaten(sitzung.rpc))
            let neu = nachsehen
                ? try await mitFrist(.seconds(5)) { try await daten.veranstaltung(id) } : try await daten.veranstaltung(id)
            guard nummer == anfrage, konto == sitzung.kontoRunde else { return neu?.event }
            // Waehrend etwas unterwegs ist, sagt es gleich der Knopf.
            if !gesperrt {
                let spaet = neu.flatMap { angekommen($0.event) }
                let satz = spaet ?? neu.flatMap { VereinLogik.standSatz($0.event) }
                if let alt = detail?.event, VereinLogik.standSatz(alt) != satz {
                    // Nachgerueckt, abgesagt oder jetzt erst angekommen: Was davor gemeldet war, gilt nicht mehr.
                    meldung = spaet.map { .erfolg($0) }
                    if let satz { FehlerAnsage.beimWechsel(satz) }
                } else if meldung == alteMeldung, meldung?.ok == false {
                    meldung = nil
                }
                // Der Grund am Knopf hat sich damit beantwortet, ausser er kam erst unterwegs.
                if let grund, abmelden.fehler == grund { abmelden.eingabeGeaendert() }
            }
            nachgerueckt = detail?.event.meinStand == "wartend" && neu?.event.meinStand == "angemeldet"
            (detail, fehler) = (neu, nil)
            return neu?.event
        } catch {
            if nummer == anfrage, !nachsehen { fehler = Meldung.aus(error).text }
            return nil
        }
    }

    /// Was ohne Antwort blieb und jetzt dasteht, ist angekommen: der Satz dazu. Spaeter beweist es nichts mehr.
    private func angekommen(_ e: MitgliedEvent) -> String? {
        guard let (a, erwartet) = offen.first(where: { $0.key.steht(e) }) else { return nil }
        offen[a] = nil
        return VereinLogik.ergebnisSatz(a, stand: e.meinStand ?? erwartet, erwartet: erwartet)
    }
}
