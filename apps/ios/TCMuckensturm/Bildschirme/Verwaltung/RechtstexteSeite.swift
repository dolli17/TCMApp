/**
 * Rechtstexte der Verwaltung (TCM-134)
 *
 * Gruppen aus Verwaltung.rechtstextGruppen(rechtstexte_uebersicht()):
 * Satzung, Beitragsordnung, Datenschutz und weitere Codes. Je Text die
 * geltende Fassung mit Datum und Zustimmungen, Lesen der geltenden und der
 * frueheren Fassungen. "Neue Fassung" geht immer; "Text bearbeiten" nur an
 * der geltenden Fassung mit `aenderbar` (niemand hat zugestimmt).
 */

import SwiftUI

private enum RechtstextBlatt: Identifiable {
    case lesen(RechtstextZeile, name: String)
    case neu(RechtstextGruppe<RechtstextZeile>)
    case bearbeiten(RechtstextZeile, name: String)

    var id: String {
        switch self {
        case let .lesen(z, _): "lesen-\(z.id)"
        case let .neu(g): "neu-\(g.code)"
        case let .bearbeiten(z, _): "bearbeiten-\(z.id)"
        }
    }
}

/// Vor einem weiteren Veroeffentlichen: Ist der Ausgang des letzten Versuchs
/// offen (Fehler, Nachladen gescheitert), laedt die Seite erst neu.
private enum VorPruefung {
    /// Stand bekannt: weiter zur Rueckfrage mit der Fassung, die jetzt gilt.
    case weiter(aktiveFassung: Int?)
    /// Der Entwurf gilt schon, es gibt nichts mehr zu senden.
    case erledigt
    /// Wieder nicht geladen: nichts senden, der Fehler bleibt im Blatt.
    case fehler(String)
}

/// Was ein Blatt gesendet hat: Daran erkennt die Seite nach einem Fehler, ob
/// die Datenbank es doch gespeichert hat.
private struct TextEntwurf {
    /// Bei "Text bearbeiten" die bearbeitete Zeile, bei einer neuen Fassung nil.
    let id: String?
    let titel: String
    let text: String
    let giltFuer: String
}

struct RechtstexteSeite: View {
    @Environment(Sitzung.self) private var sitzung
    @State private var gruppen: Abschnitt<[RechtstextGruppe<RechtstextZeile>]>?
    @State private var laedt = false
    @State private var fehlerMeldung: String?
    /// Zaehlt die Ladevorgaenge: Nur die Antwort des juengsten zaehlt.
    @State private var ladeNr = 0
    @State private var blatt: RechtstextBlatt?
    @State private var meldung: String?
    /// Nach dem Speichern bis zum naechsten gelungenen Laden: Die Seite zeigt noch
    /// den alten Stand, "Neue Fassung" oder "Text bearbeiten" griffe auf ihn zurueck
    /// (etwa die nicht mehr geltende Fassung). Lesen bleibt offen.
    @State private var veraltet = false
    /// Der Fehler, solange die Seite veraltet ist; mit "Noch einmal".
    @State private var nachladeFehler: String?
    /// Der Ausgang eines Veroeffentlichens ist offen (keine Antwort oder Nachladen gescheitert): die Fassung davor.
    @State private var offenerVersuch: (code: String, vorher: Int?)?

    var body: some View {
        VStack(spacing: 0) {
            ZurueckKopf(titel: "Rechtstexte")
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    switch gruppen {
                    case nil:
                        ProgressView().tint(Farbe.muted).frame(maxWidth: .infinity).padding(.vertical, 40)
                    case let .fehler(f):
                        FehlerZeile(text: f, erneut: Erneut(laeuft: laedt) { Task { await laden() } })
                    case let .wert(liste):
                        if veraltet, let f = nachladeFehler {
                            FehlerZeile(text: f, erneut: Erneut(laeuft: laedt) { Task { await laden() } })
                        }
                        ForEach(liste, id: \.code) { g in gruppe(g) }
                    }
                }
                .padding(.horizontal, Entwurf.rand)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .tennisAktualisieren { await laden() }
        }
        .entwurfSeite()
        .navigationBarBackButtonHidden(true)
        .bestaetigung($meldung)
        .bestaetigung($fehlerMeldung, ok: false)
        .task { await laden() }
        // Der offene Versuch gehoert zu diesem einen Blatt, bis es zugeht: Wer den Text aendert und wieder zurueckstellt,
        // legte ihn sonst doch doppelt an.
        .onChange(of: blatt?.id) { offenerVersuch = nil }
        .sheet(item: $blatt) { b in
            switch b {
            case let .lesen(z, name): RechtstextLesenBlatt(zeile: z, name: name)
            case let .neu(g):
                // Rueckfrage und Vergleich mit der Fassung, die jetzt gilt: Nach einem
                // Fehler hat die Seite neu geladen, vielleicht gilt eine fremde Fassung.
                NeueFassungBlatt(gruppe: g, pruefen: { e in await vorVeroeffentlichen(g, e) }) { e in
                    // Beim Absenden gemerkt: Bis klar ist, dass die Antwort fehlt, kann die Seite die neue schon geladen haben.
                    let vorher = aktiveFassung(g)
                    // Ist der Entwurf doch gespeichert, schliesst das Blatt: ein zweites
                    // Veroeffentlichen legte ihn doppelt an.
                    return weg("Die neue Fassung gilt jetzt.") { f in await nachFehler(f, code: g.code, vorher: vorher, entwurf: e) }
                }
            case let .bearbeiten(z, name):
                TextBearbeitenBlatt(zeile: z, name: name) { e in
                    // Bleibt offen, auch wenn die Fassung inzwischen gesperrt ist: Der Entwurf
                    // geht nicht verloren (ein zweiter Versuch lehnt die Datenbank ab, 23514).
                    weg("Text gespeichert.") { f in await nachFehler(f, code: z.code, vorher: z.fassung, entwurf: e) }
                }
            }
        }
    }

    @ViewBuilder private func gruppe(_ g: RechtstextGruppe<RechtstextZeile>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            KleinKopf(titel: g.name)
            Karte {
                if let a = g.aktiv {
                    // Veraltet koennte hier schon eine andere Fassung gelten.
                    Button { blatt = .lesen(a, name: g.name) } label: {
                        TextZeile(
                            titel: a.titel,
                            unterzeile: MitgliederLogik.fassungText(a),
                            zweiteZeile: Verwaltung.zustimmungenText(a.zustimmungen ?? 0),
                            pille: ("gilt", .gruen),
                            pfeil: true
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(veraltet)
                    .opacity(veraltet ? 0.45 : 1)
                    .accessibilityHint("Liest die geltende Fassung")
                } else {
                    TextZeile(titel: "Noch kein Text")
                }
                FlussLayout(abstand: 8) {
                    KartenKnopf(text: "Neue Fassung") { blatt = .neu(g) }
                    if let a = g.aktiv, a.aenderbar == true {
                        KartenKnopf(text: "Text bearbeiten") { blatt = .bearbeiten(a, name: g.name) }
                    }
                }
                .disabled(veraltet)
                .opacity(veraltet ? 0.45 : 1)
                .padding(.horizontal, 16)
                .padding(.bottom, 14)
                // Wie im Web in derselben Liste, mit der Marke "früher" (docs/begriffe.md).
                ForEach(g.fruehere) { z in
                    Trenner()
                    Button { blatt = .lesen(z, name: g.name) } label: {
                        TextZeile(
                            titel: z.titel,
                            unterzeile: MitgliederLogik.fassungText(z),
                            zweiteZeile: Verwaltung.zustimmungenText(z.zustimmungen ?? 0),
                            pille: ("früher", .grau),
                            pfeil: true
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// `still`: ein Fehler beim Nachladen meldet sich nicht als Leiste (aus einem Blatt heraus).
    private func laden(still: Bool = false) async {
        ladeNr += 1
        let nr = ladeNr
        laedt = true
        let d = Mitgliederdaten(sitzung.rpc)
        let neu = await Abschnitt.aus { Verwaltung.rechtstextGruppen(try await d.rechtstexte()) }
        // Abgebrochen oder ueberholt: nichts aendern. Ein Fehler beim Nachladen
        // verdraengt nicht, was schon da ist, meldet sich aber.
        guard nr == ladeNr, !Task.isCancelled else { return }
        laedt = false
        if neu.wert != nil || gruppen?.wert == nil {
            gruppen = neu
            if neu.wert != nil, veraltet { (veraltet, nachladeFehler, fehlerMeldung) = (false, nil, nil) }
        } else {
            if !still {
                meldung = nil
                fehlerMeldung = neu.fehler
            }
            if veraltet { nachladeFehler = neu.fehler }
        }
    }

    /// Nach einem Fehler beim Speichern: Ob die Datenbank schon gespeichert hat,
    /// ist offen (Antwort verloren). Also sperren und still neu laden. Gilt jetzt
    /// genau der Entwurf (MitgliederLogik.entwurfGilt), ist es doch gelungen
    /// (sonst legte ein zweiter Versuch ihn doppelt an). Sonst
    /// bleibt es mit Fehler und Entwurf offen; vor dem Ueberschreiben einer
    /// inzwischen neueren Fassung schuetzen die Rueckfrage bzw. p_fassung.
    private func nachFehler(_ fehler: Meldung, code: String, vorher: Int?, entwurf e: TextEntwurf) async -> Bool {
        veraltet = true
        await laden(still: true)
        // Fehlt die Antwort oder scheitert auch das Laden, bleibt der Ausgang offen: Vor
        // dem naechsten Veroeffentlichen wird erst nachgesehen (vorVeroeffentlichen).
        if fehler.ohneAntwort || veraltet, offenerVersuch == nil { offenerVersuch = (code, vorher) }
        return gilt(e, code: code, vorher: vorher)
    }

    /// Ob nach einem gelungenen Laden genau dieser Entwurf gilt.
    private func gilt(_ e: TextEntwurf, code: String, vorher: Int?) -> Bool {
        guard !veraltet, let g = gruppen?.wert?.first(where: { $0.code == code }) else { return false }
        return MitgliederLogik.entwurfGilt(g.aktiv, vorher: vorher, id: e.id, titel: e.titel, text: e.text, giltFuer: e.giltFuer)
    }

    /// Ist der Ausgang eines Versuchs offen, erst neu laden: Gilt der Entwurf, wie er
    /// jetzt im Blatt steht, seither schon, ist er gespeichert (sonst legte ein zweiter
    /// Versuch ihn doppelt an). Wurde weitergeschrieben, geht es zur Rueckfrage, und
    /// die Eingaben bleiben.
    private func vorVeroeffentlichen(_ g: RechtstextGruppe<RechtstextZeile>, _ e: TextEntwurf) async -> VorPruefung {
        if let (code, vorher) = offenerVersuch {
            veraltet = true
            await laden(still: true)
            if veraltet { return .fehler(nachladeFehler ?? DbFehler.verbindungsfehlerText) }
            if gilt(e, code: code, vorher: vorher) { return .erledigt }
        }
        return .weiter(aktiveFassung: aktiveFassung(g))
    }

    /// Die Fassung, die nach dem zuletzt gelungenen Laden gilt.
    private func aktiveFassung(_ g: RechtstextGruppe<RechtstextZeile>) -> Int? {
        (gruppen?.wert?.first { $0.code == g.code } ?? g).aktiv?.fassung
    }

    /// Senden aus einem Blatt. `dochGespeichert`: laedt nach einem Fehler neu und sieht nach.
    private func weg(_ erfolg: String, dochGespeichert: @escaping (Meldung) async -> Bool) -> Blattweg {
        Blattweg(gespeichert: {
            fehlerMeldung = nil
            veraltet = true
            Task { await laden() }
        }, nachsehen: { fehler in
            await dochGespeichert(fehler) ? .gespeichert : .passt
        }, fertig: { haken in
            if haken.schliesst { blatt = nil }
            meldung = haken.leiste(erfolg)
            if meldung != nil { fehlerMeldung = nil }
        })
    }
}

// MARK: - Lesen

private struct RechtstextLesenBlatt: View {
    let zeile: RechtstextZeile
    let name: String
    /// Nichts zu senden, er bleibt in Ruhe.
    @State private var vorgang = Vorgang()

    var body: some View {
        VerwaltungsBlatt(kicker: name, titel: zeile.titel, vorgang: vorgang) {
            Text(MitgliederLogik.fassungText(zeile)).font(.subheadline).foregroundStyle(Farbe.ink2)
            Text(Verwaltung.kreisText[zeile.giltFuer].map { "Gilt für: \($0)" } ?? "")
                .font(.subheadline).foregroundStyle(Farbe.ink2)
            RechtstextAnsicht(md: zeile.textMd ?? "").padding(.top, 8)
        }
    }
}

/// Der Text mit Ueberschriften, Aufzaehlungen und Fett (wie MarkdownText im Web).
struct RechtstextAnsicht: View {
    let md: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(MitgliederLogik.bloecke(md, ohneTitel: true).enumerated()), id: \.offset) { _, b in
                switch b {
                case let .ueberschrift(t, ebene):
                    Text(Self.inline(t))
                        .font(ebene <= 2 ? .title3.weight(.bold) : .headline)
                        .foregroundStyle(Farbe.ink)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, 6)
                case let .liste(punkte):
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(punkte.enumerated()), id: \.offset) { _, p in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("•").foregroundStyle(Farbe.ink2)
                                Text(Self.inline(p)).foregroundStyle(Farbe.ink).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                case let .absatz(zeilen):
                    // Fett wie im Web je Zeile: ein offenes ** reicht nicht in die naechste.
                    Text(zeilen.enumerated().reduce(into: AttributedString()) { text, z in
                        if z.offset > 0 { text += AttributedString("\n") }
                        text += Self.inline(z.element)
                    })
                        .foregroundStyle(Farbe.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .font(.body)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static func inline(_ text: String) -> AttributedString {
        var ergebnis = AttributedString()
        for teil in MitgliederLogik.inline(text) {
            var a = AttributedString(teil.text)
            if teil.fett { a.inlinePresentationIntent = .stronglyEmphasized }
            ergebnis += a
        }
        return ergebnis
    }
}

// MARK: - Neue Fassung

private struct NeueFassungBlatt: View {
    @Environment(Sitzung.self) private var sitzung
    let gruppe: RechtstextGruppe<RechtstextZeile>
    /// Vor der Rueckfrage, mit dem Entwurf im Blatt: ist der Stand nach einem Fehler bekannt?
    let pruefen: (TextEntwurf) async -> VorPruefung
    let weg: (TextEntwurf) -> Blattweg

    @State private var titel: String
    @State private var text: String
    @State private var giltFuer: String
    @State private var fragen = false
    /// Fuer die Rueckfrage: die Fassung, die jetzt gilt, nicht die beim Oeffnen.
    @State private var aktiveFassung: Int?
    @State private var vorgang = Vorgang()
    private let anfang: (String, String, String)

    init(gruppe: RechtstextGruppe<RechtstextZeile>, pruefen: @escaping (TextEntwurf) async -> VorPruefung,
         weg: @escaping (TextEntwurf) -> Blattweg) {
        self.gruppe = gruppe
        self.pruefen = pruefen
        self.weg = weg
        let t = gruppe.aktiv?.titel ?? gruppe.name
        let md = gruppe.aktiv?.textMd ?? ""
        anfang = (t, md, gruppe.giltFuer)
        _titel = State(initialValue: t)
        _text = State(initialValue: md)
        _giltFuer = State(initialValue: gruppe.giltFuer)
    }

    private var geaendert: Bool { titel != anfang.0 || text != anfang.1 || giltFuer != anfang.2 }

    var body: some View {
        let titelFehler = MitgliederLogik.titelFehler(titel)
        VerwaltungsBlatt(
            kicker: gruppe.name, titel: "Neue Fassung", knopf: "Veröffentlichen",
            gesperrt: titelFehler != nil || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            geaendert: geaendert, vorgang: vorgang, aktion: vorFragen
        ) {
            RahmenFeld(label: "Titel", text: $titel, fehler: titel.isEmpty ? nil : titelFehler)
            RahmenFeld(label: "Text", text: $text, zeilen: 10...30)
            BlattSatz(text: MitgliederLogik.textHilfe)
            AbschnittKopf(titel: "Gilt für").padding(.top, 6)
            WahlFelder(optionen: [("mitglieder", "Mitglieder"), ("alle", "Alle mit Zugang")], auswahl: $giltFuer)
            BlattSatz(text: MitgliederLogik.neueFassungSatz).padding(.top, 4)
        }
        .onChange(of: titel) { vorgang.eingabeGeaendert() }
        .onChange(of: text) { vorgang.eingabeGeaendert() }
        .onChange(of: giltFuer) { vorgang.eingabeGeaendert() }
        .confirmationDialog("Neue Fassung veröffentlichen?", isPresented: $fragen, titleVisibility: .visible) {
            Button("Veröffentlichen") { veroeffentlichen() }
            Button("Doch nicht", role: .cancel) {}
        } message: {
            Text(MitgliederLogik.neueFassungFrage(aktiveFassung: aktiveFassung))
        }
    }

    private var entwurf: TextEntwurf {
        TextEntwurf(id: nil, titel: titel.trimmingCharacters(in: .whitespacesAndNewlines), text: text, giltFuer: giltFuer)
    }

    private func vorFragen() {
        guard let lauf = vorgang.starte() else { return }
        let e = entwurf
        Task {
            switch await pruefen(e) {
            case let .weiter(fassung):
                vorgang.ohneErgebnis(lauf)
                aktiveFassung = fassung
                fragen = true
            case .erledigt: vorgang.gelungen(lauf, dann: weg(e).fertig)
            case let .fehler(f): vorgang.gescheitert(lauf, Fehlschlag(text: f, ohneAntwort: true))
            }
        }
    }

    private func veroeffentlichen() {
        let d = Mitgliederdaten(sitzung.rpc)
        let (c, e) = (gruppe.code, entwurf)
        vorgang.sende(weg(e), ohneAntwort: MitgliederLogik.neueFassungOhneAntwort) {
            await d.rechtstextAnlegen(code: c, titel: e.titel, text: e.text, giltFuer: e.giltFuer)
        }
    }
}

// MARK: - Text bearbeiten

private struct TextBearbeitenBlatt: View {
    @Environment(Sitzung.self) private var sitzung
    let zeile: RechtstextZeile
    let name: String
    let weg: (TextEntwurf) -> Blattweg

    @State private var titel: String
    @State private var text: String
    @State private var vorgang = Vorgang()

    init(zeile: RechtstextZeile, name: String, weg: @escaping (TextEntwurf) -> Blattweg) {
        self.zeile = zeile
        self.name = name
        self.weg = weg
        _titel = State(initialValue: zeile.titel)
        _text = State(initialValue: zeile.textMd ?? "")
    }

    private var geaendert: Bool { titel != zeile.titel || text != (zeile.textMd ?? "") }

    var body: some View {
        let titelFehler = MitgliederLogik.titelFehler(titel)
        VerwaltungsBlatt(
            kicker: name, titel: "Text bearbeiten", knopf: "Speichern",
            gesperrt: !geaendert || titelFehler != nil || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            geaendert: geaendert, vorgang: vorgang, aktion: speichern
        ) {
            RahmenFeld(label: "Titel", text: $titel, fehler: titel.isEmpty ? nil : titelFehler)
            RahmenFeld(label: "Text", text: $text, zeilen: 10...30)
            BlattSatz(text: MitgliederLogik.textHilfe)
            BlattSatz(text: MitgliederLogik.textBearbeitenSatz).padding(.top, 4)
        }
        .onChange(of: titel) { vorgang.eingabeGeaendert() }
        .onChange(of: text) { vorgang.eingabeGeaendert() }
    }

    private func speichern() {
        let d = Mitgliederdaten(sitzung.rpc)
        let (id, fassung) = (zeile.id, zeile.fassung)
        let e = TextEntwurf(id: id, titel: titel.trimmingCharacters(in: .whitespacesAndNewlines), text: text, giltFuer: zeile.giltFuer)
        vorgang.sende(weg(e), ohneAntwort: MitgliederLogik.textOhneAntwort) {
            await d.rechtstextAendern(id: id, fassung: fassung, titel: e.titel, text: e.text)
        }
    }
}
