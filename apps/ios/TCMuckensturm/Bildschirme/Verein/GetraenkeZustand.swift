/**
 * Korb, Getraenkekarte und die eigenen Entnahmen
 *
 * "Jetzt eintragen", "Rückgängig" und "Zurücknehmen" gehen alle hier durch:
 * Gebucht oder zurueckgenommen ist erst, was die Datenbank bestaetigt. Bleibt
 * die Antwort aus, steht das da, und nichts geht ein zweites Mal hinaus.
 * `VereinZustand` haelt es, damit was unterwegs ist, Reiter, Tab und "Zuletzt"
 * ueberdauert. Ohne Ansicht, damit sich das ohne Ansicht pruefen laesst.
 */

import Foundation

/// Was "Rückgängig" zuruecknimmt: genau die eben bestaetigten Entnahmen.
struct Rueckgaengig: Identifiable {
    struct Entnahme { let id: String; let posten: String }
    let id = UUID()
    var entnahmen: [Entnahme]
    /// So lange nimmt die Datenbank sie alle zurueck; nil, bis das geladen ist.
    var bis: Date?
    var text: String { "Eingetragen: \(entnahmen.map(\.posten).joined(separator: ", "))." }
}

/// Was unter "Zuletzt" kurz hervorgehoben ist (U16).
enum Hervorhebung: Equatable {
    /// alles, was es vor dem Eintragen nicht gab
    case neu(vorher: Set<String>)
    /// die eine zurueckgenommene Zeile
    case eine(String)

    func trifft(_ id: String) -> Bool {
        switch self {
        case let .neu(vorher): !vorher.contains(id)
        case let .eine(eine): eine == id
        }
    }
}

@MainActor @Observable
final class GetraenkeZustand {
    /// Ein Getraenk im Korb, wie es am Knopf steht.
    struct Posten: Equatable {
        let id: String, name: String, menge: Int, preis: Int
        var text: String { "\(menge)× \(name)" }
    }

    var korb: Getraenkekorb = [:]
    /// Die zuletzt geladene Karte - fuer die Erinnerung, auch wenn der Bildschirm weg ist.
    var karte: [Getraenk] = []
    /// Ging nicht hinaus oder wurde abgelehnt und liegt deshalb noch im Korb.
    private(set) var fehlgeschlagen: Set<String> = []
    private(set) var fehler: String?
    private(set) var laedt = true
    private(set) var aktualisiert = false
    /// Etwas ist unterwegs. So lange bleibt der Korb, wie er ist, und nichts Zweites geht hinaus.
    private(set) var laeuft = false
    /// Erfolge, und was nicht mehr dort stehen kann, wo es hingehoert.
    var meldung: ToastMeldung?
    var rueckgaengig: Rueckgaengig?
    var markiert: Hervorhebung?
    /// Fuer das Stornofenster und den Monat.
    private(set) var jetzt: Date

    let eintragen = Vorgang()
    /// Traegt nur den Grund: "Rückgängig" selbst ist dann schon weg.
    let zurueck = Vorgang()
    let zeile = Vorgang()
    private(set) var zeileZu: String?

    /// Die Entnahmen, ihr Monat ("2026-12") und die Anfrage, die sie brachte.
    private var liste: (entnahmen: [EigenesGetraenk], monat: String, von: Int)?
    /// Erst ab dieser Anfrage kennt eine Liste den letzten Versuch.
    private var gueltigAb = 0
    /// Vielleicht schon eingetragen, und noch niemand hat nachgesehen: "2× Wasser".
    private var offen: [String] = []
    /// Vielleicht schon zurueckgenommen, und noch keine Liste hat es gesagt.
    private var ungewiss: Set<String> = []
    /// Sicher zurueckgenommen, gleich auf welchem Weg.
    private var erledigt: Set<String> = []
    /// "Rückgängig" kam nur bis `bei`. `grund`: das Nein dazu, wenn eines kam.
    private var abbruch: (entnahmen: [Rueckgaengig.Entnahme], bei: String, grund: String?)?
    @ObservationIgnored private var anfrage = 0
    @ObservationIgnored private var karteVon = 0
    @ObservationIgnored private var runde = 0
    @ObservationIgnored private(set) var unterwegs = 0
    /// So lange wartet ein Knopf hoechstens auf das Nachsehen.
    @ObservationIgnored private let frist: Duration
    @ObservationIgnored private let uhr: () -> Date

    /// Beides nur fuer Tests.
    init(frist: Duration = .seconds(5), uhr: @escaping () -> Date = { Date() }) {
        (self.frist, self.uhr, jetzt) = (frist, uhr, uhr())
    }

    // MARK: - Was dasteht

    var auswahl: [Posten] {
        Getraenke.basketSummary(karte, korb).lines.map {
            Posten(id: $0.id, name: $0.name ?? "Getränk", menge: korb[$0.id] ?? 0, preis: $0.preisCent ?? 0)
        }
    }

    /// Die Entnahmen des laufenden Monats; nil, solange sie fehlen. Unter einem anderen Monat stehen sie nie.
    var entnahmen: [EigenesGetraenk]? { liste.flatMap { $0.monat == VereinLogik.monat(jetzt) ? $0.entnahmen : nil } }

    /// Ihre Summe; nil auch, solange offen ist, ob eine davon schon zurueckgenommen ist.
    var summe: Int? { entnahmen.flatMap { $0.contains { ungewiss.contains($0.id) } ? nil : Startseite.sumOpenDrinks($0) } }

    /// Die Entnahmen sind nach dem letzten Versuch geladen.
    var frisch: Bool { entnahmen != nil && liste.map { $0.von >= gueltigAb } == true }

    /// Was "Rückgängig" anbietet. Ist das Stornofenster vorbei, nichts mehr.
    var angebot: Rueckgaengig? { rueckgaengig.flatMap { $0.bis.map { jetzt >= $0 } == true ? nil : $0 } }

    // MARK: - Eintragen

    func aendern(_ id: String, _ um: Int) {
        // Waehrend des Sendens gesperrt: das Ergebnis setzt den Korb neu.
        guard !laeuft else { return }
        meldung = nil
        gelesen(eintragen)
        fehlgeschlagen.remove(id)
        korb = Getraenke.changeBasket(korb, itemId: id, delta: um)
    }

    /// `amKnopf`: was beim Tippen dort stand. Gebucht wird nur genau das.
    func trageEin(_ amKnopf: [Posten], _ sitzung: Sitzung) {
        guard !laeuft, !amKnopf.isEmpty, let lauf = eintragen.starte() else { return }
        (laeuft, meldung) = (true, nil)
        gelesen(zurueck)
        let (vorher, stand) = (liste.map { Set($0.entnahmen.map(\.id)) }, liste?.von)
        sitzung.imKonto { [self] in
            let grund = await karteGeaendert(amKnopf, sitzung)
            // Abgemeldet: Die Seite blendet nur noch aus und meldet nichts mehr.
            if Task.isCancelled { return }
            if let grund {
                laeuft = false
                eintragen.gescheitert(lauf, grund)
                return
            }
            let daten = Vereinsdaten(sitzung.rpc)
            var (ergebnisse, neue, dazu, unklar) = ([EintragErgebnis](), [Rueckgaengig.Entnahme](), [EigenesGetraenk](), false)
            // Nacheinander, nicht parallel: die Meldung folgt der Reihenfolge der
            // Karte, und die Datenbank sieht keine gleichzeitigen Buchungen.
            for p in amKnopf {
                var nein = unklar ? "Nicht gesendet" : nil
                if !unklar {
                    let antwort = await daten.bucheGetraenk(p.id, menge: p.menge)
                    if Task.isCancelled { return }
                    switch antwort {
                    case let .success(id):
                        neue.append(.init(id: id, posten: p.text))
                        dazu.insert(EigenesGetraenk(
                            id: id, getraenkName: p.name, menge: p.menge, summeCent: p.menge * p.preis, angelegtAm: Zeit.iso(uhr()), quelle: "app"
                        ), at: 0)
                    case let .failure(m):
                        if m.ohneAntwort {
                            unklar = true
                            offen.append(p.text)
                            continue
                        }
                        nein = m.text
                    }
                }
                ergebnisse.append(EintragErgebnis(id: p.id, name: p.name, quantity: p.menge, ok: nein == nil, message: nein))
            }
            (laeuft, rueckgaengig, gueltigAb) = (false, nil, anfrage + 1)
            if unklar || !neue.isEmpty { markiert = vorher.map { .neu(vorher: $0) } }
            // Bestaetigtes zaehlt sofort mit, auch wenn das Nachladen scheitert. Ist etwas offen oder kam inzwischen eine
            // Liste, die einen Teil davon schon kennt, gibt es bis dahin keine Summe.
            if unklar || liste?.von != stand { liste = nil }
            liste?.entnahmen.insert(contentsOf: dazu, at: 0)
            // Nur abgelehnte und noch nicht gesendete Positionen bleiben im Korb.
            korb = Getraenke.basketAfterBatch(ergebnisse)
            fehlgeschlagen = Set(korb.keys)
            let bericht = Getraenke.drinkBatchReport(ergebnisse)
            if !offen.isEmpty || !bericht.ok {
                eintragen.gescheitert(lauf, self.grund(ergebnisse.isEmpty ? "" : bericht.text, sofort: !neue.isEmpty))
            } else {
                eintragen.vergiss()
                // Neben einem Grund, der noch offen ist, gibt es kein zweites "Rückgängig", ohne Stornofenster gar keins.
                if zurueck.fehler == nil, karte.lazy.compactMap(\.stornoMinuten).first != 0 {
                    rueckgaengig = Rueckgaengig(entnahmen: neue)
                    ErgebnisHaptik.senden(.success)
                } else {
                    melde(ok: true, bericht.text)
                }
            }
            await laden(sitzung)
        }
    }

    /// Laedt die Karte neu. nil: Was am Knopf stand, gilt noch. Sonst wird nichts gebucht, und das ist der Grund.
    private func karteGeaendert(_ amKnopf: [Posten], _ sitzung: Sitzung) async -> Fehlschlag? {
        let posten = amKnopf.map(\.text)
        do {
            try await ladeKarte(sitzung)
        } catch {
            let m = Meldung.aus(error)
            return grund(VereinLogik.nichtEingetragen(posten, m.text), wiederholbar: m.ohneAntwort, erstLesen: true)
        }
        let (alt, neu) = (amKnopf, auswahl)
        if alt == neu { return nil }
        func betrag(_ p: [Posten]) -> Int { p.reduce(0) { $0 + $1.menge * $1.preis } }
        return grund(VereinLogik.nichtEingetragen(posten, VereinLogik.karteGeaendert(betrag(alt), betrag(neu))), sofort: true, erstLesen: true)
    }

    /// Was ohne Antwort blieb, steht bei jedem weiteren Grund dabei, bis jemand nachsieht.
    private func grund(_ text: String, sofort: Bool = false, wiederholbar: Bool = false, erstLesen: Bool = false) -> Fehlschlag {
        if offen.isEmpty { return Fehlschlag(text: text, wiederholbar: wiederholbar, sofort: sofort, erstLesen: erstLesen) }
        let davor = VereinLogik.entnahmeOffen(offen, "eingetragen")
        return Fehlschlag(text: text.isEmpty ? davor : "\(davor) \(text)", ohneAntwort: true, sofort: true)
    }

    // MARK: - Zuruecknehmen

    /// "Rückgängig": nimmt die eben eingetragenen Buchungen zurueck, eine nach der anderen.
    func macheRueckgaengig(_ sitzung: Sitzung) {
        guard !laeuft, let r = rueckgaengig else { return }
        jetzt = uhr()
        guard angebot != nil, let lauf = zurueck.starte() else { return }
        (laeuft, meldung) = (true, nil)
        gelesen(eintragen)
        sitzung.imKonto { [self] in
            abbruch = nil
            for e in r.entnahmen where abbruch == nil && !Task.isCancelled {
                if let nein = await storniere(e.id, sitzung) { abbruch = (r.entnahmen, e.id, nein.ohneAntwort ? nil : nein.text) }
            }
            if Task.isCancelled { return }
            (laeuft, rueckgaengig) = (false, nil)
            if let bericht {
                zurueck.gescheitert(lauf, bericht)
            } else {
                zurueck.vergiss()
                melde(ok: true, "Zurückgenommen.")
            }
            await laden(sitzung)
        }
    }

    /// "Zurücknehmen" in einer Zeile unter "Zuletzt".
    func nimmZurueck(_ id: String, _ sitzung: Sitzung) {
        guard !laeuft else { return }
        if zeileZu != id { zeile.vergiss(); zeile.knopfImBild = true }
        guard let lauf = zeile.starte() else { return }
        (laeuft, meldung, zeileZu) = (true, nil, id)
        gelesen(eintragen)
        gelesen(zurueck)
        sitzung.imKonto { [self] in
            let nein = await storniere(id, sitzung)
            if Task.isCancelled { return }
            laeuft = false
            if let nein {
                let text = nein.ohneAntwort ? VereinLogik.zuruecknehmenOffen : nein.text
                // Ist "Zuletzt" schon zu oder die Zeile weg, sagt es die Karte.
                let fehlschlag = Fehlschlag(text: text, ohneAntwort: nein.ohneAntwort)
                if entnahmen?.contains(where: { $0.id == id }) != true || !zeile.gescheitert(lauf, fehlschlag, dahinter: true) {
                    zeile.vergiss()
                    melde(ok: false, text)
                }
            } else {
                markiert = .eine(id)
                let gesagt = zeile.sofortGelungen(lauf, meldung: "Zurückgenommen.")
                melde(ok: true, "Zurückgenommen.", gespuert: gesagt)
            }
            await laden(sitzung)
        }
    }

    /**
     * nil: zurueckgenommen. Ohne Antwort entscheidet die Entnahme in der neu geladenen Liste. Das gilt auch fuer ein Nein
     * danach: Ist das Stornofenster vorbei, kommt es auch, wenn der Versuch davor gewirkt hat.
     */
    private func storniere(_ id: String, _ sitzung: Sitzung) async -> Meldung? {
        var nein = await Vereinsdaten(sitzung.rpc).storniereGetraenk(id)
        if Task.isCancelled { return nein }
        gueltigAb = anfrage + 1
        if let m = nein {
            if m.ohneAntwort || ungewiss.contains(id) {
                try? await mitFrist(frist) { try await self.ladeListe(sitzung) }
                // Erst jetzt offen: Waehrend des Nachsehens bleibt die Summe stehen.
                if (liste?.von ?? 0) < gueltigAb || liste?.entnahmen.contains(where: { $0.id == id }) != true { ungewiss.insert(id) }
                nein = erledigt.contains(id) ? nil
                    : ungewiss.contains(id) ? Meldung(text: m.text, ohneAntwort: true)
                    : m.ohneAntwort ? Meldung(text: "Keine Antwort erhalten.") : m
            }
        } else {
            // Die Summe stimmt sofort, auch wenn das Nachladen scheitert.
            if let i = liste?.entnahmen.firstIndex(where: { $0.id == id }) { liste?.entnahmen[i].storniertAm = Zeit.iso(uhr()) }
            erledige([id])
        }
        berichtige()
        return nein
    }

    /// Zurueckgenommen: "Rückgängig" bietet es nicht mehr an, und an der Zeile steht nichts mehr.
    private func erledige(_ ids: Set<String>) {
        erledigt.formUnion(ids)
        ungewiss.subtract(ids)
        if let id = zeileZu, ids.contains(id), !zeile.laeuft { zeile.vergiss() }
        if !zurueck.laeuft, var r = rueckgaengig {
            r.entnahmen.removeAll { ids.contains($0.id) }
            rueckgaengig = r.entnahmen.isEmpty ? nil : r
        }
    }

    /// Was "Rückgängig" zurueckgenommen hat und was nicht, nach allem, was seitdem bekannt ist; nil, wenn nichts aussteht.
    private var bericht: Fehlschlag? {
        guard let abbruch else { return nil }
        let aus = abbruch.entnahmen.filter { !erledigt.contains($0.id) }
        if aus.isEmpty { return nil }
        let offen = aus.filter { ungewiss.contains($0.id) }
        let noch = aus.filter { !ungewiss.contains($0.id) }.map { e in
            guard e.id == abbruch.bei, let nein = abbruch.grund else { return e.posten }
            return "\(e.posten) (\(nein.hasSuffix(".") ? String(nein.dropLast()) : nein))"
        }
        let text = VereinLogik.rueckgaengigBericht(
            offen: offen.map(\.posten), noch: noch, fertig: abbruch.entnahmen.filter { erledigt.contains($0.id) }.map(\.posten)
        )
        return Fehlschlag(text: text, ohneAntwort: !offen.isEmpty, sofort: true)
    }

    private func berichtige() {
        if zurueck.fehler != nil, !zurueck.laeuft { zurueck.berichtige(bericht) }
    }

    // MARK: - Meldungen

    private func melde(ok: Bool, _ text: String, gespuert: Bool = false) {
        meldung = ToastMeldung(ok: ok, text: text)
        if !gespuert { ErgebnisHaptik.senden(ok ? .success : .error) }
    }

    /// Ein gelesenes Nein ist mit der naechsten Handlung erledigt. Was offen ist, bleibt, bis jemand nachsieht.
    private func gelesen(_ v: Vorgang) {
        if v.fehler?.ohneAntwort != true { v.eingabeGeaendert() }
    }

    /// "Zuletzt" ist vorn und `frisch`: Das beantwortet, was an der Karte noch zu lesen war.
    func gesehen() {
        guard frisch, !laeuft else { return }
        offen = []
        eintragen.vergiss()
        zurueck.vergiss()
    }

    // MARK: - Laden

    /// Alle 30 Sekunden, solange eine der beiden Seiten vorn ist.
    func takte(_ sitzung: Sitzung) async {
        while true {
            try? await Task.sleep(for: .seconds(30))
            if Task.isCancelled { return }
            takt(sitzung)
        }
    }

    func takt(_ sitzung: Sitzung) {
        jetzt = uhr()
        // Ein neues Laden ueberholte sonst jedes, das noch haengt, und dessen Fehler kaeme nie an.
        if unterwegs == 0, !laeuft, !frisch { ladeNeu(sitzung) }
    }

    func ladeNeu(_ sitzung: Sitzung, vonHand: Bool = false) {
        sitzung.imKonto { [self] in await laden(sitzung, vonHand: vonHand) }
    }

    /// Karte und Entnahmen gelten jede fuer sich. Fertig ist es, wenn beide da oder gescheitert sind.
    func laden(_ sitzung: Sitzung, vonHand: Bool = false) async {
        runde += 1
        unterwegs += 1
        defer { unterwegs -= 1 }
        let (meine, konto) = (runde, sitzung.kontoRunde)
        jetzt = uhr()
        if vonHand { aktualisiert = true }
        // Ohne `async let` (Daten/Gleichzeitig.swift, TCM-107).
        let (k, l) = await gleichzeitig(
            { await Result.von { try await self.ladeKarte(sitzung) } },
            { await Result.von { try await self.ladeListe(sitzung) } }
        )
        guard meine == runde, konto == sitzung.kontoRunde else { return }
        (laedt, aktualisiert, jetzt) = (false, false, uhr())
        do {
            try k.get()
            try l.get()
            fehler = nil
            // Wer selbst neu laedt, hat ein Nein gelesen, und eine Zeile sagt jetzt selbst, was gilt.
            if vonHand, !laeuft { [eintragen, zurueck, zeile].forEach(gelesen) }
        } catch {
            fehler = Meldung.aus(error).text
        }
        #if DEBUG
        // Fuer Bildschirmfotos per simctl (README): `-TCMVereinKorb` legt zwei Artikel in den Korb.
        if meine == 1, korb.isEmpty, ProcessInfo.processInfo.arguments.contains("-TCMVereinKorb") {
            korb = Dictionary(uniqueKeysWithValues: karte.prefix(2).enumerated().map { ($1.id, 2 - $0) })
        }
        #endif
    }

    /// Eine aeltere Antwort, die spaeter kommt, ersetzt die juengere Karte nicht.
    private func ladeKarte(_ sitzung: Sitzung) async throws {
        anfrage += 1
        let (nummer, konto) = (anfrage, sitzung.kontoRunde)
        let neu = try await Vereinsdaten(sitzung.rpc).getraenkekarte()
        if nummer > karteVon, konto == sitzung.kontoRunde { (karte, karteVon) = (neu, nummer) }
    }

    private func ladeListe(_ sitzung: Sitzung) async throws {
        anfrage += 1
        let (nummer, konto, monat) = (anfrage, sitzung.kontoRunde, VereinLogik.monat(uhr()))
        let neu = try await Vereinsdaten(sitzung.rpc).eigeneGetraenke()
        guard nummer > liste?.von ?? 0, nummer >= gueltigAb, konto == sitzung.kontoRunde else { return }
        (liste, jetzt) = ((neu, monat, nummer), uhr())
        // Was in der Liste fehlt, etwa aus dem Monat davor, bleibt ungewiss.
        ungewiss.subtract(neu.map(\.id))
        erledige(Set(neu.filter { $0.storniertAm != nil }.map(\.id)))
        if zeile.fehler?.ohneAntwort == true, neu.contains(where: { $0.id == zeileZu }) { zeile.vergiss() }
        if let r = rueckgaengig {
            let fristen = neu.filter { b in b.storniertAm == nil && r.entnahmen.contains { $0.id == b.id } }.map { $0.stornierbarBis.flatMap(Zeit.datum) ?? .distantPast }
            if let bis = fristen.min() { rueckgaengig?.bis = bis }
        }
        berichtige()
    }
}
