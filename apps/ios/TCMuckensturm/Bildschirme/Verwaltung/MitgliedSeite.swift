/**
 * Ein Mitglied in der Verwaltung (TCM-134)
 *
 * person_akte, person_finanzen, die Forderungen (forderungen_uebersicht) und
 * die Beitragszuordnungen der juengsten Mitgliedschaft. Abschnitte:
 * Schluessel (Text und Knoepfe nach Verwaltung.schluesselStand), Beitrag
 * (Beitragsgemeinschaft bilden oder aufloesen), Bank & Mandat (Sperre
 * aufheben) und Forderungen (Tipp oeffnet das Detail). Was geht, sagt die
 * Datenbank; jede Aktion laedt die Seite danach neu und meldet sich unten.
 */

import SwiftUI

/// Mit dem Stand beim Oeffnen: Ein Nachladen darunter tauscht weder die
/// Mitgliedschaft im Blatt noch leert es das Blatt.
private enum MitgliedBlatt: Identifiable {
    case schluesselAusgeben(MitgliedStand)
    case gemeinschaftBilden(MitgliedStand)

    var id: String {
        switch self {
        case .schluesselAusgeben: "schluesselAusgeben"
        case .gemeinschaftBilden: "gemeinschaftBilden"
        }
    }
}

private enum MitgliedFrage: Equatable {
    /// Mit der Mitgliedschaft beim Oeffnen der Rueckfrage.
    case zuruecknehmen(folge: String?, mitgliedschaftId: String)
    /// `art`: der gezeigte Hinweis (hinweisArt) fuer p_art; hat er sich geaendert, lehnt die Datenbank ab.
    case abhaken(hinweis: String, mitgliedschaftId: String, art: String?)
    case aufloesen(id: String)
    case entsperren(id: String)

    var titel: String {
        switch self {
        case .zuruecknehmen: "Schlüssel zurücknehmen?"
        case .abhaken: MitgliederLogik.abhakenFrage
        case .aufloesen: "Beitragsgemeinschaft auflösen?"
        case .entsperren: "Sperre aufheben?"
        }
    }

    var knopf: String {
        switch self {
        case .zuruecknehmen: "Schlüssel zurücknehmen"
        case .abhaken: "Abhaken"
        case .aufloesen: "Beitragsgemeinschaft auflösen"
        case .entsperren: "Sperre aufheben"
        }
    }

    var text: String {
        switch self {
        case let .zuruecknehmen(folge, _): folge ?? ""
        case let .abhaken(hinweis, _, _): MitgliederLogik.abhakenText(hinweis)
        case .aufloesen: MitgliederLogik.aufloesenText
        case .entsperren: MitgliederLogik.entsperrenText
        }
    }

    var zerstoerend: Bool {
        switch self {
        case .zuruecknehmen, .aufloesen: true
        case .abhaken, .entsperren: false
        }
    }
}

struct MitgliedSeite: View {
    @Environment(Sitzung.self) private var sitzung
    let personId: String

    @State private var stand: Abschnitt<MitgliedStand>?
    @State private var laedt = false
    @State private var blatt: MitgliedBlatt?
    @State private var frage: MitgliedFrage?
    @State private var meldung: String?
    @State private var fehlerMeldung: String?
    @State private var laeuft = false
    /// Nach einer Aktion: "laeuft" bleibt, bis ein Laden wirklich angekommen ist
    /// (auch ein spaeter gestartetes, das das eigene ueberholt).
    @State private var sperreBisGeladen = false
    /// Zaehlt die Ladevorgaenge: Nur die Antwort des juengsten zaehlt.
    @State private var ladeNr = 0

    private var heute: String { Zeit.berlinDay(Date()) }

    var body: some View {
        VStack(spacing: 0) {
            ZurueckKopf(titel: "")
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    switch stand {
                    case nil:
                        ProgressView().tint(Farbe.muted).frame(maxWidth: .infinity).padding(.vertical, 40)
                    case let .fehler(f):
                        FehlerZeile(text: f, erneut: Erneut(laeuft: laedt) { Task { await laden() } })
                    case let .wert(s):
                        inhalt(s)
                    }
                }
                .padding(.horizontal, Entwurf.rand)
                .padding(.top, 4)
                .padding(.bottom, 32)
            }
            .tennisAktualisieren { await laden() }
        }
        .entwurfSeite()
        .navigationBarBackButtonHidden(true)
        .bestaetigung($meldung)
        .bestaetigung($fehlerMeldung, ok: false)
        .task { await laden() }
        .sheet(item: $blatt) { b in
            switch b {
            case let .schluesselAusgeben(s):
                if let m = s.mitgliedschaft {
                    SchluesselAusgebenBlatt(
                        name: s.akte.name, mitgliedschaftId: m.id, pfandCent: s.akte.pfandCent,
                        keinNeuesPfand: Verwaltung.schluesselStand(m, heute: heute).keinNeuesPfand,
                        fertig: { erledigt("Schlüssel ausgegeben.") }
                    ) { f in
                        // Wie im Web auch nach einer Ablehnung neu laden: Laesst sich an derselben
                        // Mitgliedschaft inzwischen kein Schluessel mehr ausgeben (schon einer
                        // ausgegeben, beendet), passt das Blatt nicht mehr und geht zu.
                        await laden(still: true, frisch: true)
                        if let neu = stand?.wert, let nm = neu.mitgliedschaft, nm.id == m.id,
                           Verwaltung.schluesselStand(nm, heute: heute).aktionen.contains(.ausgeben) {
                            // Bleibt offen, aber mit dem frischen Stand (Pfand-Satz, Schalter).
                            blatt = .schluesselAusgeben(neu)
                            return false
                        }
                        blatt = nil
                        meldung = nil
                        fehlerMeldung = f
                        return true
                    }
                }
            case let .gemeinschaftBilden(s):
                if let m = s.mitgliedschaft {
                    GemeinschaftBildenBlatt(
                        name: s.akte.name, personId: s.akte.personId, mitgliedschaftId: m.id,
                        fertig: { erledigt("Beitragsgemeinschaft gebildet.") }
                    ) { f in
                        // Wie im Web auch nach einer Ablehnung neu laden: Besteht inzwischen eine
                        // Gemeinschaft (oder laesst sich keine mehr bilden), passt das Blatt nicht
                        // mehr und geht zu.
                        await laden(still: true, frisch: true)
                        if let neu = stand?.wert?.mitgliedschaft, neu.id == m.id, neu.beitragsgemeinschaftId == nil,
                           MitgliederLogik.kannGemeinschaftBilden(neu, heute: heute) {
                            return false
                        }
                        blatt = nil
                        meldung = nil
                        fehlerMeldung = f
                        return true
                    }
                }
            }
        }
        .confirmationDialog(
            frage?.titel ?? "",
            isPresented: Binding(get: { frage != nil }, set: { if !$0 { frage = nil } }),
            titleVisibility: .visible,
            presenting: frage
        ) { f in
            Button(f.knopf, role: f.zerstoerend ? .destructive : nil) { Task { await ausfuehren(f) } }
            Button("Doch nicht", role: .cancel) {}
        } message: { f in
            Text(f.text)
        }
    }

    // MARK: Inhalt

    @ViewBuilder private func inhalt(_ s: MitgliedStand) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(s.akte.name)
                .font(.system(size: 32, weight: .heavy))
                .tracking(-0.8)
                .foregroundStyle(Farbe.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let nr = MitgliederLogik.nummerText(s.mitgliedschaft?.nummer) {
                Text(nr).font(.subheadline).foregroundStyle(Farbe.ink2)
            }
            if MitgliederLogik.beendet(s.mitgliedschaft, heute: heute), let ende = s.mitgliedschaft?.ende {
                Pille(text: "Ausgetreten zum \(KontoLogik.tagDatum(ende))", ton: .grau).padding(.top, 4)
            }
        }
        .padding(.horizontal, 4)

        if let m = s.mitgliedschaft {
            schluessel(m)
            // Hat eine fruehere Mitgliedschaft noch einen offenen Hinweis (etwa aus
            // "Zu erledigen"), steht er in einer eigenen Karte zum Abhaken.
            ForEach(MitgliederLogik.fruehereMitHinweis(s.akte.mitgliedschaften, heute: heute), id: \.id) { f in
                fruehererSchluessel(f)
            }
            beitrag(s, m)
        } else {
            LeerKarte(symbol: "person.crop.circle.badge.questionmark", titel: "Keine Mitgliedschaft.")
        }
        bankUndMandat(s.finanzen)
        forderungen(s.forderungen)
    }

    @ViewBuilder private func schluessel(_ m: AkteMitgliedschaft) -> some View {
        let st = Verwaltung.schluesselStand(m, heute: heute)
        VStack(alignment: .leading, spacing: 10) {
            KleinKopf(titel: "Schlüssel")
            Karte {
                TextZeile(titel: st.text, unterzeile: st.hinweis.map { "Offen: \($0)" })
                if !st.aktionen.isEmpty {
                    FlussLayout(abstand: 8) {
                        ForEach(st.aktionen, id: \.self) { a in
                            KartenKnopf(text: MitgliederLogik.aktionText(a)) {
                                switch a {
                                case .ausgeben: if let s = stand?.wert { blatt = .schluesselAusgeben(s) }
                                case .zuruecknehmen: frage = .zuruecknehmen(folge: st.folge, mitgliedschaftId: m.id)
                                case .abhaken: frage = .abhaken(hinweis: st.hinweis ?? "", mitgliedschaftId: m.id, art: st.hinweisArt)
                                }
                            }
                            .disabled(laeuft)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 14)
                }
            }
        }
    }

    @ViewBuilder private func fruehererSchluessel(_ m: AkteMitgliedschaft) -> some View {
        let st = Verwaltung.schluesselStand(m, heute: heute)
        VStack(alignment: .leading, spacing: 10) {
            KleinKopf(titel: MitgliederLogik.fruehererSchluesselTitel(m))
            Karte {
                TextZeile(titel: st.text, unterzeile: st.hinweis.map { "Offen: \($0)" })
                if let h = st.hinweis {
                    KartenKnopf(text: "Abhaken") { frage = .abhaken(hinweis: h, mitgliedschaftId: m.id, art: st.hinweisArt) }
                        .disabled(laeuft)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 14)
                }
            }
        }
    }

    @ViewBuilder private func beitrag(_ s: MitgliedStand, _ m: AkteMitgliedschaft) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            KleinKopf(titel: "Beitrag")
            Karte {
                switch s.zuordnungen {
                case let .fehler(f):
                    Text(f).font(.subheadline).foregroundStyle(Farbe.redInk).padding(16)
                case let .wert(z):
                    let aktuell = MitgliederLogik.aktuelleZuordnung(z, heute: heute)
                    if let a = aktuell {
                        TextZeile(
                            titel: a.beitragsartName ?? "",
                            unterzeile: MitgliederLogik.betragText(a),
                            zweiteZeile: MitgliederLogik.kuenftigeZuordnung(z, aktuell: a, heute: heute).map(MitgliederLogik.kuenftigText)
                        )
                    } else {
                        TextZeile(
                            titel: MitgliederLogik.ohneZuordnungTitel(z),
                            unterzeile: MitgliederLogik.kuenftigeZuordnung(z, aktuell: nil, heute: heute).map(MitgliederLogik.kuenftigText)
                                ?? MitgliederLogik.vergangenText(z, heute: heute)
                        )
                    }
                }
                if let gid = m.beitragsgemeinschaftId {
                    // Auch ohne Partner (unvollstaendige Gemeinschaft) laesst sie sich aufloesen.
                    Trenner()
                    TextZeile(titel: m.partner.map { "Beitragsgemeinschaft mit \($0.name)" } ?? "Beitragsgemeinschaft")
                    KartenKnopf(text: "Beitragsgemeinschaft auflösen", rot: true) { frage = .aufloesen(id: gid) }
                        .disabled(laeuft)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 14)
                } else if MitgliederLogik.kannGemeinschaftBilden(m, heute: heute) {
                    KartenKnopf(text: "Beitragsgemeinschaft bilden") { if let s = stand?.wert { blatt = .gemeinschaftBilden(s) } }
                        .disabled(laeuft)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 14)
                }
            }
        }
    }

    @ViewBuilder private func bankUndMandat(_ f: Abschnitt<PersonFinanzen>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            KleinKopf(titel: "Bank & Mandat")
            switch f {
            case let .fehler(t):
                Karte { Text(t).font(.subheadline).foregroundStyle(Farbe.redInk).padding(16) }
            case let .wert(fin):
                if fin.mandate.isEmpty {
                    Karte {
                        TextZeile(titel: "Noch kein Mandat", pille: fin.brauchtMandat ? ("Ohne Mandat", .gold) : nil)
                    }
                } else {
                    Karte {
                        ForEach(Array(fin.mandate.enumerated()), id: \.element.id) { i, mandat in
                            if i > 0 { Trenner() }
                            let st = MitgliederLogik.mandatStand(mandat.stand)
                            TextZeile(
                                titel: mandat.referenz,
                                unterzeile: MitgliederLogik.mandatZeile(mandat, bank: fin.bankverbindungen.first { $0.id == mandat.bankverbindungId }),
                                zweiteZeile: mandat.stand == "gesperrt" ? mandat.sperrgrund.map { "Grund: \($0)" } : nil,
                                pille: (st.text, st.ton)
                            )
                            if mandat.stand == "gesperrt" {
                                KartenKnopf(text: "Sperre aufheben") { frage = .entsperren(id: mandat.id) }
                                    .disabled(laeuft)
                                    .padding(.horizontal, 16)
                                    .padding(.bottom, 14)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func forderungen(_ f: Abschnitt<[ForderungZeile]>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            KleinKopf(titel: "Forderungen", zusatz: f.wert.map { "\($0.count)" })
            switch f {
            case let .fehler(t):
                Karte { Text(t).font(.subheadline).foregroundStyle(Farbe.redInk).padding(16) }
            case let .wert(liste):
                if liste.isEmpty {
                    Karte { TextZeile(titel: "Noch keine Forderungen") }
                } else {
                    Karte {
                        ForEach(Array(liste.enumerated()), id: \.element.id) { i, z in
                            if i > 0 { Trenner() }
                            NavigationLink(value: VerwaltungZiel.forderung(z.id)) {
                                TextZeile(
                                    titel: z.bezeichnung,
                                    unterzeile: "\(Geld.formatCents(z.betragCent)) · fällig ab \(KontoLogik.tagDatum(z.faelligAb))",
                                    pille: (MitgliederLogik.standText(z.stand), MitgliederLogik.standTon(z.stand)),
                                    pfeil: true
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    // MARK: Aktionen

    /// `still`: ein Fehler beim Nachladen meldet sich nicht als Leiste (aus einem Blatt heraus).
    /// `frisch`: nach einem Schreiben, dessen Ausgang offen ist - kein alter Teil bleibt stehen.
    private func laden(still: Bool = false, frisch: Bool = false) async {
        ladeNr += 1
        let nr = ladeNr
        laedt = true
        let d = Mitgliederdaten(sitzung.rpc)
        let id = personId
        let neu = await Abschnitt.aus { try await d.mitglied(id) }
        // Eine abgebrochene oder ueberholte Antwort aendert nichts (sonst stuende
        // nach dem Wegnavigieren "Keine Verbindung" oder ein alter Stand da).
        guard nr == ladeNr, !Task.isCancelled else { return }
        laedt = false
        let nachAktion = sperreBisGeladen
        if nachAktion { (sperreBisGeladen, laeuft) = (false, false) }
        // Ein Fehler beim Nachladen verdraengt nicht, was schon da ist, auch nicht in einem
        // Teil. Ausser direkt nach einer Aktion: Dann ist der alte Stand ueberholt, seine
        // Knoepfe liessen denselben Schritt noch einmal los; der Fehler hat "Noch einmal".
        if let n = neu.wert {
            // Nach einer Aktion bleibt nichts Altes stehen: Ein Teilfehler steht dann im Abschnitt.
            let (s, f) = MitgliederLogik.zusammenfuehren(alt: nachAktion || frisch ? nil : stand?.wert, neu: n)
            stand = .wert(s)
            if let f, !still {
                meldung = nil
                fehlerMeldung = f
            }
        } else if stand?.wert == nil || nachAktion {
            stand = neu
        } else if !still {
            meldung = nil
            fehlerMeldung = neu.fehler
        }
    }

    private func erledigt(_ text: String) {
        blatt = nil
        fehlerMeldung = nil
        meldung = text
        // Bis zum Neuladen gesperrt, wie nach einer Aktion.
        laeuft = true
        sperreBisGeladen = true
        Task { await laden() }
    }

    private func ausfuehren(_ f: MitgliedFrage) async {
        guard !laeuft else { return }
        laeuft = true
        let d = Mitgliederdaten(sitzung.rpc)
        let fehler: String?
        let erfolg: String
        switch f {
        case let .zuruecknehmen(_, mitgliedschaftId):
            fehler = await d.schluesselZuruecknehmen(mitgliedschaftId: mitgliedschaftId)
            erfolg = "Schlüssel zurückgenommen."
        case let .abhaken(_, hinweisMitgliedschaft, art):
            fehler = await d.pfandErledigen(mitgliedschaftId: hinweisMitgliedschaft, art: art)
            erfolg = "Hinweis abgehakt."
        case let .aufloesen(id):
            fehler = await d.gemeinschaftAufloesen(id)
            erfolg = "Beitragsgemeinschaft aufgelöst."
        case let .entsperren(id):
            fehler = await d.mandatEntsperren(id)
            erfolg = "Sperre aufgehoben."
        }
        if let fehler {
            meldung = nil
            fehlerMeldung = fehler
        } else {
            fehlerMeldung = nil
            meldung = erfolg
        }
        // Erst nach dem Neuladen wieder frei: sonst ginge derselbe veraltete Schritt noch einmal los.
        sperreBisGeladen = true
        await laden()
    }
}

// MARK: - Schluessel ausgeben

private struct SchluesselAusgebenBlatt: View {
    @Environment(Sitzung.self) private var sitzung
    let name: String
    let mitgliedschaftId: String
    let pfandCent: Int
    let keinNeuesPfand: String?
    let fertig: () -> Void
    /// Bekommt den Fehler; die Seite laedt still neu (die Antwort kann nach dem
    /// Speichern verloren gegangen sein) und sagt, ob das Blatt zugeht.
    let fehlgeschlagen: (String) async -> Bool

    @State private var vorApp = false
    @State private var laeuft = false
    @State private var fehler: String?

    var body: some View {
        let fall = MitgliederLogik.pfandFall(pfandCent: pfandCent, keinNeuesPfand: keinNeuesPfand)
        VerwaltungsBlatt(
            kicker: name, titel: "Schlüssel ausgeben", knopf: "Ausgeben",
            geaendert: vorApp, laeuft: laeuft, fehler: fehler, aktion: { ausgeben(fall) }
        ) {
            if case .fordern = fall {
                SchalterZeile(titel: "Pfand schon vor der App bezahlt", an: $vorApp)
            }
            BlattSatz(text: MitgliederLogik.pfandSatz(fall, ohneForderung: vorApp))
        }
    }

    private func ausgeben(_ fall: MitgliederLogik.PfandFall) {
        guard !laeuft else { return }
        laeuft = true
        fehler = nil
        let d = Mitgliederdaten(sitzung.rpc)
        let ohne = MitgliederLogik.ohneForderung(fall, schalter: vorApp)
        let id = mitgliedschaftId
        Task {
            let f = await d.schluesselAusgeben(mitgliedschaftId: id, ohneForderung: ohne)
            if let f {
                let zu = await fehlgeschlagen(f)
                if !zu { fehler = f }
            } else {
                fertig()
            }
            laeuft = false
        }
    }
}

// MARK: - Beitragsgemeinschaft bilden

private struct GemeinschaftBildenBlatt: View {
    @Environment(Sitzung.self) private var sitzung
    let name: String
    let personId: String
    let mitgliedschaftId: String
    let fertig: () -> Void
    /// Bekommt den Fehler; die Seite laedt still neu (die Antwort kann nach dem
    /// Speichern verloren gegangen sein) und sagt, ob das Blatt zugeht.
    let fehlgeschlagen: (String) async -> Bool

    @State private var suche = ""
    @State private var treffer: Abschnitt<[VerwaltetePerson]>?
    @State private var partner: VerwaltetePerson?
    /// Mitgliedschaft des Partners aus dessen person_akte; nil solange unbekannt.
    @State private var partnerMitgliedschaft: Abschnitt<String?>?
    @State private var arten: Abschnitt<[Beitragsart]>?
    @State private var art: String = ""
    @State private var korrektur = false
    @State private var laeuft = false
    @State private var fehler: String?

    /// Die vorgewaehlte Beitragsart (nur eine fuer Paare); jede andere Wahl ist eine Eingabe.
    @State private var vorgewaehlt = ""

    private var geaendert: Bool {
        partner != nil || !suche.isEmpty || korrektur || art != vorgewaehlt
    }

    private var bereit: Bool {
        partnerMitgliedschaft?.wert.flatMap { $0 } != nil && !art.isEmpty
    }

    var body: some View {
        VerwaltungsBlatt(
            kicker: name, titel: "Beitragsgemeinschaft bilden", knopf: "Beitragsgemeinschaft bilden",
            gesperrt: !bereit, geaendert: geaendert, laeuft: laeuft, fehler: fehler, aktion: bilden
        ) {
            AbschnittKopf(titel: "Partner")
            if let p = partner {
                Karte {
                    HStack {
                        TextZeile(titel: p.name, unterzeile: MitgliederLogik.nummerText(p.nummer))
                        Button("Ändern") {
                            partner = nil
                            partnerMitgliedschaft = nil
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Farbe.blueInk)
                        .buttonStyle(.plain)
                        .padding(.trailing, 16)
                    }
                }
                if let f = partnerMitgliedschaft?.fehler {
                    Text(f).font(.footnote).foregroundStyle(Farbe.redInk)
                } else if partnerMitgliedschaft?.wert.map({ $0 == nil }) == true {
                    Text("Diese Person hat keine Mitgliedschaft.").font(.footnote).foregroundStyle(Farbe.redInk)
                }
            } else {
                Suchfeld(text: $suche, platzhalter: MitgliederLogik.suchPlatzhalter)
                if let f = treffer?.fehler {
                    Text(f).font(.footnote).foregroundStyle(Farbe.redInk)
                } else if let l = treffer?.wert {
                    let alle = MitgliederLogik.partnerAuswahl(l, ohne: personId)
                    let auswahl = Array(alle.prefix(8))
                    if !auswahl.isEmpty {
                        Karte {
                            ForEach(Array(auswahl.enumerated()), id: \.element.id) { i, p in
                                if i > 0 { Trenner() }
                                Button { waehlen(p) } label: {
                                    TextZeile(titel: p.name, unterzeile: MitgliederLogik.nummerText(p.nummer))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        if alle.count > auswahl.count { BlattSatz(text: "Weitere findest du über die Suche.") }
                    } else if !suche.isEmpty {
                        BlattSatz(text: "Niemand gefunden.")
                    }
                }
            }

            AbschnittKopf(titel: "Beitragsart").padding(.top, 8)
            switch arten {
            case nil: ProgressView().tint(Farbe.muted)
            case let .fehler(f): Text(f).font(.footnote).foregroundStyle(Farbe.redInk)
            case let .wert(a):
                if a.isEmpty {
                    BlattSatz(text: "Es gibt keine aktive Beitragsart für Paare.")
                } else {
                    WahlKapseln(optionen: a.map { ($0.id, $0.name ?? "") }, auswahl: $art)
                }
            }

            SchalterZeile(titel: "Schon ab diesem Jahr", an: $korrektur).padding(.top, 8)
            BlattSatz(text: MitgliederLogik.gemeinschaftSatz(korrektur: korrektur, jetzt: Date()))
        }
        .task(id: suche) {
            guard partner == nil else { return }
            if treffer != nil { try? await Task.sleep(for: .milliseconds(300)) }
            guard !Task.isCancelled else { return }
            let d = Mitgliederdaten(sitzung.rpc)
            let s = suche
            let r = await Abschnitt.aus { try await d.personen(suche: s, nurMitglieder: true) }
            guard !Task.isCancelled else { return }
            treffer = r
        }
        .task {
            let d = Mitgliederdaten(sitzung.rpc)
            let jahr = Zeit.jahr(Date())
            let r = await Abschnitt.aus { MitgliederLogik.paarArten(try await d.beitragsarten(jahr: jahr)) }
            arten = r
            if art.isEmpty, let v = r.wert.flatMap(MitgliederLogik.vorgewaehlteArt) {
                vorgewaehlt = v
                art = v
            }
        }
    }

    private func waehlen(_ p: VerwaltetePerson) {
        partner = p
        partnerMitgliedschaft = nil
        let d = Mitgliederdaten(sitzung.rpc)
        Task {
            let r = await Abschnitt.aus { try await d.akte(p.id).mitgliedschaften.first?.id }
            if partner?.id == p.id { partnerMitgliedschaft = r }
        }
    }

    private func bilden() {
        guard !laeuft, let b = partnerMitgliedschaft?.wert.flatMap({ $0 }), !art.isEmpty else { return }
        laeuft = true
        fehler = nil
        let d = Mitgliederdaten(sitzung.rpc)
        let (a, beitragsart, k) = (mitgliedschaftId, art, korrektur)
        Task {
            let f = await d.gemeinschaftBilden(a: a, b: b, beitragsart: beitragsart, korrektur: k)
            if let f {
                let zu = await fehlgeschlagen(f)
                if !zu { fehler = f }
            } else {
                fertig()
            }
            laeuft = false
        }
    }
}
