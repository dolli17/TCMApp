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
    /// Was die Seite beim Tippen fuer jetzt hielt.
    private var getippt = Date()
    @ObservationIgnored private var anfrage = 0
    /// So lange wartet ein Knopf hoechstens auf das Nachsehen.
    @ObservationIgnored private let frist: Duration

    /// `frist`: nur fuer Tests.
    init(id: String, frist: Duration = .seconds(5)) { (self.id, self.frist) = (id, frist) }

    var gezeigt: VeranstaltungDetail? { fest ?? detail }
    var gesperrt: Bool { fest != nil }
    /// Beginnt die Veranstaltung gerade, bleibt der Knopf noch, solange er sendet oder einen Grund zeigt.
    var jetzt: Date { gesperrt || abmelden.phase != .ruhe || abmelden.fehler != nil ? getippt : Date() }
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
        if !gesperrt, ungewiss { ladeNeu(sitzung, vonHand: false) }
    }

    /// Auf der Warteliste ist man inzwischen vielleicht nachgerueckt.
    func wiederDa(_ sitzung: Sitzung) {
        guard let e = detail?.event, e.meinStand == "wartend", e.stand != "abgesagt", !aktualisiert, !gesperrt, !karte else { return }
        ladeNeu(sitzung, vonHand: false)
    }

    // MARK: - Senden

    /**
     * Kommt keine Antwort, zaehlt, was in der Datenbank steht; nach einem Nein nur, wenn genau das davor schon ohne Antwort
     * hinausging. Kommt es anders als angekuendigt, geht es sofort und ohne Haken weiter.
     */
    func sende(_ v: Vorgang, _ a: Anmeldung, _ sitzung: Sitzung, jetzt: Date = Date()) {
        // Geht das Blatt gerade zu, gilt sein Knopf nicht mehr.
        guard !gesperrt, a.art == .ab || karte, let vorher = detail, let lauf = v.starte() else { return }
        (fest, meldung, getippt) = (vorher, nil, jetzt)
        let seite = abmelden.lauf
        let (daten, erwartet) = (Vereinsdaten(sitzung.rpc), VereinLogik.erwartet(a, vorher.event))
        // Steht genau das schon da, beweist Nachsehen nichts: Ein frueherer Versuch kann noch ankommen.
        let (schon, nochmal) = (a.steht(vorher.event), offen[a] != nil)
        sitzung.imKonto { [self] in
            var r = await daten.sende(id, a)
            var nachgesehen = false
            if case let .failure(nein) = r, !Task.isCancelled {
                if nein.ohneAntwort, !schon { offen[a] = erwartet }
                // Auch nach einem Nein zu etwas anderem: Kam der Versuch davor an, aendert die Karte von da an diese Anmeldung.
                if nein.ohneAntwort || ungewiss { await laden(sitzung, nachsehen: true) }
                // Beim Absenden stand es noch nicht da, also ist es seitdem geladen.
                if nein.ohneAntwort || nochmal, !schon, let e = detail?.event, a.steht(e) {
                    (nachgesehen, r) = (true, .success(e.meinStand ?? erwartet))
                }
            }
            // Mit der Seite verwirft auch „Abmelden“ seinen Versuch. Auf der naechsten waere nicht klar, wovon die Rede ist.
            if Task.isCancelled || abmelden.lauf != seite { return }
            switch r {
            case let .success(stand):
                if !nachgesehen { detail = detail?.nach(a, stand: stand) }
                let weiter = { [self] (haken: Haken) in
                    (fest, offen) = (nil, [:])
                    if haken.schliesst { karte = false }
                    // Die Seite bleibt, und man kann sich wieder an- und noch einmal abmelden.
                    if a.art == .ab { v.vergiss() }
                    // Waehrend des Hakens ist man vielleicht schon nachgerueckt.
                    let gilt = detail.flatMap { VereinLogik.dabei($0.event) ? $0.event.meinStand : nil } ?? stand
                    if let text = haken.leiste(VereinLogik.ergebnisSatz(a, stand: gilt, erwartet: erwartet)) { melde(.erfolg(text)) }
                }
                if stand != erwartet {
                    v.ohneErgebnis(lauf)
                    ErgebnisHaptik.senden(stand == "wartend" ? .warning : .success)
                    weiter(Haken(gesehen: false, schliesst: true))
                } else {
                    v.gelungen(lauf, dann: weiter)
                }
                if !nachgesehen { await laden(sitzung) }
            case let .failure(nein):
                fest = nil
                // Nicht mehr dabei: Derselbe Knopf meldete jetzt neu an, vielleicht mit Gebuehr. Das geht nur ueber eine neue Karte.
                if a.art == .aendern, let e = detail?.event, !VereinLogik.dabei(e) {
                    (offen[a], karte) = (nil, false)
                    v.vergiss()
                    ErgebnisHaptik.senden(.error)
                    return melde(.fehler(VereinLogik.nichtGeaendert(e)))
                }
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

    func ladeNeu(_ sitzung: Sitzung, vonHand: Bool = true) {
        sitzung.imKonto { [self] in await laden(sitzung, nachladen: vonHand) }
    }

    /// `nachladen`: von Hand. Nur dann ist gelesen, was nicht ging. `nachsehen`: Darauf wartet ein Knopf, und der zeigt dann
    /// auch den Grund.
    func laden(_ sitzung: Sitzung, nachladen: Bool = false, nachsehen: Bool = false) async {
        // Eine spaete Antwort darf keine neuere Zusage oder Abmeldung ueberschreiben.
        anfrage += 1
        let (nummer, konto, seite, grund, alteMeldung) = (anfrage, sitzung.kontoRunde, abmelden.lauf, abmelden.fehler, meldung)
        if nachladen { aktualisiert = true }
        defer { if nummer == anfrage { (laedt, aktualisiert) = (false, false) } }
        do {
            let (id, daten) = (id, Vereinsdaten(sitzung.rpc))
            let neu = nachsehen
                ? try await mitFrist(frist) { try await daten.veranstaltung(id) } : try await daten.veranstaltung(id)
            guard nummer == anfrage, konto == sitzung.kontoRunde else { return }
            // Waehrend etwas unterwegs ist, sagt es gleich der Knopf.
            if !gesperrt {
                let spaet = neu.flatMap { angekommen($0.event) }
                let satz = spaet ?? neu.flatMap { VereinLogik.standSatz($0.event) }
                if let alt = detail?.event, VereinLogik.standSatz(alt) != satz {
                    // Nachgerueckt, abgesagt oder jetzt erst angekommen: Was davor gemeldet war, gilt nicht mehr.
                    meldung = spaet.map { .erfolg($0) }
                    if let satz, abmelden.lauf == seite { FehlerAnsage.beimWechsel(satz) }
                } else if nachladen, meldung == alteMeldung, meldung?.ok == false {
                    meldung = nil
                }
                // Ohne „Abmelden“ gibt es auch dessen Grund nicht mehr. Sonst bleibt er, wenn er erst unterwegs kam.
                if neu.map({ VereinLogik.dabei($0.event) }) != true {
                    abmelden.vergiss()
                } else if nachladen, let grund, abmelden.fehler == grund {
                    abmelden.eingabeGeaendert()
                }
            }
            nachgerueckt = detail?.event.meinStand == "wartend" && neu?.event.meinStand == "angemeldet"
            (detail, fehler) = (neu, nil)
        } catch {
            if nummer == anfrage, !nachsehen { fehler = Meldung.aus(error).text }
        }
    }

    /// Was ohne Antwort blieb und jetzt dasteht, ist angekommen: der Satz dazu. Spaeter beweist es nichts mehr.
    private func angekommen(_ e: MitgliedEvent) -> String? {
        guard let (a, erwartet) = offen.first(where: { $0.key.steht(e) }) else { return nil }
        offen[a] = nil
        return VereinLogik.ergebnisSatz(a, stand: e.meinStand ?? erwartet, erwartet: erwartet)
    }
}
