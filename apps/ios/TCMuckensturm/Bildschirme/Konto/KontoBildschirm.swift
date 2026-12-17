/**
 * Konto (apps/mobile/app/(tabs)/konto.tsx, Entwurf AppKonto)
 *
 * Oben wer man ist, darunter was offen ist und der Arbeitsdienst. Die
 * Einstellungen stehen als gruppierte Liste; Meine Daten, Notfallkontakt,
 * Tennis (LK, nuLiga-ID), Einwilligungen, Mandat, Passwort und die Kuendigung oeffnen je ein
 * eigenes Blatt (KontoBlaetter.swift), statt als lange Formulare die Seite
 * zu fuellen.
 *
 * Jede Quelle laedt fuer sich: schlaegt eine fehl (etwa das Mandat), zeigt
 * nur ihr Abschnitt den Fehler, und der Rest der Seite bleibt gefuellt.
 *
 * Konto „Familie“ (Entscheidung 13.12.2026, statt des Umschalters): unter
 * „Familie“ je vertretene Person und je Person, fuer die man zahlt, eine
 * Zeile. Sie oeffnet dieselbe Seite fuer diese Person („Konto von Kai“) als
 * eigenen Stapel mit fester Wahl (Handeln.fest); wer nur zahlt, sieht nur
 * „Abrechnung von Pia“. Ist die Person (nicht mehr) erlaubt oder lehnt die
 * Datenbank den Kopf ab, schliesst die Seite: nie still das eigene Konto
 * unter fremdem Namen. Wie KontoFamilie in Android und /konto/familie im Web.
 *
 * "Mitteilungen aufs Handy" meldet die APNs-Marke an und ab (App/PushSchalter.swift).
 */

import SwiftUI

enum KontoBlatt: String, Identifiable, Hashable, Sendable {
    case daten, notfall, tennis, einwilligungen, bank, mandat, passwort, loeschen
    var id: String { rawValue }
}

/// Der Pfad im Konto; HauptTabs haelt ihn, damit Push und Neuigkeiten hinfuehren.
@MainActor @Observable
final class KontoZustand {
    var pfad: [KontoZiel] = []

    func oeffne(_ ziel: KontoZiel) {
        pfad = [ziel]
    }
}

extension View {
    /// Haengt das Konto an die Tabs (HauptTabs): stellt den Zustand bereit.
    func kontoTab(_ zustand: KontoZustand, tab: Binding<HauptTab>) -> some View {
        environment(zustand)
    }
}

extension EnvironmentValues {
    /// Fuer wen die Seiten und Blaetter des Kontos handeln; nil: die Sitzung (das eigene Konto).
    @Entry var kontoHandeln: Handeln?
}

struct KontoBildschirm: View {
    /// Konto „Familie“: die Person dieser Seite; nil fuer das eigene Konto.
    var familie: FamilienEintrag?

    @Environment(Sitzung.self) private var sitzung
    @Environment(KontoZustand.self) private var zustand
    @Environment(\.dismiss) private var schliessen
    /// Die feste Wahl fuer familie, sobald ich() sie erlaubt.
    @State private var familienHandeln: Handeln?
    /// Der Pfad einer Seite der Familie; das eigene Konto nimmt zustand.pfad.
    @State private var eigenerPfad: [KontoZiel] = []
    @State private var familieOffen: FamilienEintrag?

    /// - Parameter pfad: nur fuer eine Seite der Familie, die gleich eine Unterseite zeigt (Tests).
    init(familie: FamilienEintrag? = nil, pfad: [KontoZiel] = []) {
        self.familie = familie
        _eigenerPfad = State(initialValue: pfad)
    }
    @AppStorage(Erscheinungsbild.schluessel) private var erscheinungsbild: Erscheinungsbild = .system
    @State private var inhalt: KontoInhalt?
    @State private var laedt = true
    @State private var aktualisiert = false
    @State private var blatt: KontoBlatt?
    @State private var meldung: String?
    /// Ein Satz der Datenbank nach einem gescheiterten Schalter (Zugang pausieren).
    @State private var fehlerMeldung: String?
    @State private var abmeldenFragen = false
    /// „Fehler melden“ aus der Gruppe „App“: das Blatt zum Einreichen.
    @State private var melden: RueckmeldungsArt?
    /// Nur fuer Bildschirmfotos (DEBUG): wohin die Seite nach dem Laden rollt.
    @State private var rollenZu: String?

    private var handeln: Handeln { familienHandeln ?? sitzung.handeln }
    private var rpc: Rpc { Rpc(client: sitzung.client, wahl: handeln.stand) }

    var body: some View {
        @Bindable var z = zustand
        NavigationStack(path: familie == nil ? $z.pfad : $eigenerPfad) {
            ScrollViewReader { leser in
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        // Die Glocke wie auf allen Tabs oben rechts; auf der Seite der Familie links der Weg zurueck.
                        HStack {
                            if familie != nil {
                                Button { schliessen() } label: {
                                    Text("‹ \(FamilienLogik.zurueck)").font(.headline).foregroundStyle(Farbe.blueInk)
                                }
                                .buttonStyle(.plain)
                                .frame(minHeight: 44)
                            }
                            Spacer()
                            Glocke()
                        }
                        .padding(.bottom, -14)
                        if let f = familie, f.nurAbrechnung {
                            nurAbrechnung(f)
                        } else if (laedt && inhalt == nil) || (familie != nil && familienHandeln == nil) {
                            ProgressView().tint(Farbe.muted).frame(maxWidth: .infinity).padding(.vertical, 40)
                        } else if let d = inhalt {
                            let erneut = Erneut(laeuft: aktualisiert) { Task { await laden(.nachladen) } }
                            Profilkopf(profil: d.profil, erneut: erneut) { gehe(.blatt(.daten)) }
                            // Nur fuer ein gewaehltes, minderjaehriges Kind mit Zugang (Teil 21, W2), nie fuer mich.
                            if let kind = KontoLogik.pausierenFuer(handeln.ich, gewaehlt: handeln.handelndePerson),
                               let p = d.profil.wert ?? nil, KontoLogik.zeigePausieren(kind: kind, profil: p) {
                                ZugangPausieren(kind: kind, pausiert: p.zugangPausiertAm != nil, daten: Kontodaten(rpc)) { r in
                                    if r.ok {
                                        meldung = r.meldung
                                        Task { await laden(.still) }
                                    } else {
                                        fehlerMeldung = r.meldung
                                    }
                                }
                                .id(kind.id)
                            }
                            AbrechnungKurzKarte(
                                forderungen: d.forderungen, getraenke: d.getraenke, erneut: erneut,
                                ohneMandat: KontoLogik.ohneMandat(d), zuMandat: zuMandat
                            ) {
                                gehe(.abrechnung)
                            }
                            persoenlich(d)
                            if familie == nil { familieAbschnitt }
                            // Ideen & Fehler (TCM-102) nur im eigenen Konto, nie auf der Seite einer Person der Familie.
                            if familie == nil { appAbschnitt }
                            rechtliches
                            // Abmelden nur auf dem eigenen Konto.
                            if familie == nil {
                                Button { abmeldenFragen = true } label: {
                                    Karte { SymbolZeile(symbol: "rectangle.portrait.and.arrow.right", titel: "Abmelden", farbe: Farbe.redInk, ende: .keins) }
                                }
                                .buttonStyle(.plain)
                            }
                            // Abgesetzt, damit niemand sie beim Abmelden streift (U44).
                            Button((d.profil.wert ?? nil)?.mitglied == false ? KontoLoeschen.titel : Kuendigung.titel) { blatt = .loeschen }
                                .font(.subheadline)
                                .foregroundStyle(Farbe.redInk)
                                .buttonStyle(.plain)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 4)
                                .id("kuendigen")
                        }
                    }
                    .padding(.horizontal, Entwurf.rand)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
                .tennisAktualisieren { await laden(.nachladen) }
                .onChange(of: rollenZu) { _, ziel in
                    if let ziel { leser.scrollTo(ziel, anchor: UnitPoint(x: 0.5, y: 0.12)) }
                }
            }
            .tint(Farbe.blue)
            .navigationTitle(familie.map(FamilienLogik.seitenTitel) ?? "Konto")
            .entwurfSeite()
            .navigationDestination(for: KontoZiel.self) { ziel in
                switch ziel {
                case .profil, .einstellungen: einstellungenSeite
                case .abrechnung: abrechnungSeite
                case .ideen: IdeenBildschirm()
                case let .blatt(art):
                    KontoBlattInhalt(art: art, inhalt: inhalt, zuMandat: zuMandat, zu: { zurueck() }) { text in
                        zurueck()
                        meldung = text
                        Task { await laden(.still) }
                    } geaendert: {
                        Task { await laden(.still) }
                    } erneut: {
                        Task { await laden(.nachladen) }
                    }
                }
            }
            .zurueckWischen()
        }
        // Die Seiten und Blaetter darunter handeln fuer dieselbe Person.
        .environment(\.kontoHandeln, familienHandeln)
        // Lehnt die Datenbank den Kopf ab, faellt die Wahl auf einen selbst zurueck: dann zu, statt die eigenen Daten zu zeigen.
        .onChange(of: familienHandeln?.gewaehlt) { _, neu in
            if let f = familie, familienHandeln != nil, neu != f.id { schliessen() }
        }
        .fullScreenCover(item: $familieOffen) { e in KontoBildschirm(familie: e) }
        .task {
            if let f = familie {
                // Erst mit ich(), und nur fuer eine Person, die unter „Familie“ steht (wie familienPerson im Web).
                guard let ich = sitzung.handeln.ich, FamilienLogik.eintraege(ich).contains(where: { $0.id == f.id }) else {
                    schliessen()
                    return
                }
                familienHandeln = Handeln.fest(ich, f.id)
            }
            await laden(.erstes)
            #if DEBUG
            // Fuer Bildschirmfotos per simctl (README): `-TCMKontoBlatt daten` oeffnet eine Formularseite.
            let argumente = ProcessInfo.processInfo.arguments
            if let i = argumente.firstIndex(of: "-TCMKontoBlatt"), i + 1 < argumente.count, let art = KontoBlatt(rawValue: argumente[i + 1]) {
                if art == .loeschen { blatt = art } else { gehe(.blatt(art)) }
            }
            // `-TCMKontoRollen einstellungen` oeffnet die Einstellungen.
            if let i = argumente.firstIndex(of: "-TCMKontoRollen"), i + 1 < argumente.count {
                switch argumente[i + 1] {
                case "einstellungen": gehe(.einstellungen)
                case "abrechnung": gehe(.abrechnung)
                default: rollenZu = argumente[i + 1]
                }
            }
            #endif
        }
        // Ueber jeder Unterseite: gespeichert wird meist aus einer Formularseite heraus.
        .bestaetigung($meldung)
        .bestaetigung($fehlerMeldung, ok: false)
        // Zurueck auf den Tab, etwa nach einem Getraenk: die Forderungen stimmen sonst nicht mehr (B19).
        .onAppear { if inhalt != nil { Task { await laden(.still) } } }
        // Die Kuendigung bleibt ein Blatt (Entwurf).
        .sheet(item: $blatt) { art in
            KontoBlattInhalt(art: art, inhalt: inhalt, zu: { blatt = nil }) { text in
                blatt = nil
                meldung = text
            } geaendert: {
                Task { await laden(.still) }
            } erneut: {}
            .environment(sitzung)
            .environment(\.kontoHandeln, familienHandeln)
        }
        .sheet(item: $melden) { art in
            RueckmeldungBlatt(art: art) { _, text in meldung = text }
                .environment(sitzung)
        }
        // Ein Fehltipp am Ende der Liste meldete sofort ab (U28).
        .alert("Wirklich abmelden?", isPresented: $abmeldenFragen) {
            Button("Abbrechen", role: .cancel) {}
            // Sitzung.abmelden meldet vorher das Geraet fuer Push ab.
            Button("Abmelden", role: .destructive) { Task { await sitzung.abmelden() } }
        }
    }

    private func zurueck() {
        if familie != nil {
            if !eigenerPfad.isEmpty { eigenerPfad.removeLast() }
        } else if !zustand.pfad.isEmpty {
            zustand.pfad.removeLast()
        }
    }

    /// Eine Unterseite oeffnen: im Stapel dieser Seite (das eigene Konto oder die Person der Familie).
    private func gehe(_ ziel: KontoZiel) {
        if familie != nil { eigenerPfad.append(ziel) } else { zustand.pfad.append(ziel) }
    }

    /**
     * Das eigene Mandat hinzufuegen oder wechseln (TCM-123). Immer im eigenen
     * Konto: Fuer ein Kind zahlt das Mandat des Elternteils, die Seite der
     * Familie schliesst deshalb.
     */
    private func zuMandat() {
        zustand.pfad.append(.blatt(.mandat))
        if familie != nil { schliessen() }
    }

    // MARK: - Einstellungen

    @ViewBuilder private var einstellungenSeite: some View {
        VStack(spacing: 0) {
            ZurueckKopf(titel: "Einstellungen")
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Karte(innen: 16) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Erscheinungsbild").font(.body.weight(.bold)).foregroundStyle(Farbe.ink)
                            Text("Hell, dunkel oder wie dein iPhone.").font(.subheadline).foregroundStyle(Farbe.ink2)
                        }
                        .padding(.bottom, 14)
                        HStack(spacing: 10) {
                            ForEach(Erscheinungsbild.allCases) { e in
                                ErscheinungsVorschau(art: e, an: erscheinungsbild == e) { erscheinungsbild = e }
                            }
                        }
                    }
                    Karte(innen: 16) {
                        PushSchalter(beschreibung: "Buchungen, Einladungen und Erinnerungen.", inListe: true)
                            .padding(.vertical, 6)
                    }
                    Karte {
                        if let d = inhalt, KontoLogik.zeigeEinwilligungen(d.merkmale.wert) {
                            Button { gehe(.blatt(.einwilligungen)) } label: {
                                SymbolZeile(symbol: "checkmark", titel: "Einwilligungen")
                            }
                            .buttonStyle(.plain)
                            Trenner(einzug: 52)
                        }
                        Button { gehe(.blatt(.passwort)) } label: {
                            SymbolZeile(symbol: "lock", titel: "Passwort ändern")
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Entwurf.rand)
                .padding(.top, 10)
                .padding(.bottom, 28)
            }
        }
        .navigationTitle("Einstellungen")
        .entwurfSeite()
        .navigationBarBackButtonHidden(true)
    }

    // MARK: - Abrechnung im Einzelnen

    @ViewBuilder private var abrechnungSeite: some View {
        VStack(spacing: 0) {
            ZurueckKopf()
            ScrollView {
                if let d = inhalt {
                    let erneut = Erneut(laeuft: aktualisiert) { Task { await laden(.nachladen) } }
                    AbrechnungSeite(
                        forderungen: d.forderungen, getraenke: d.getraenke,
                        sepa: KontoLogik.abrechnungSepa(eigene: !anderePerson, mandat: d.mandat, beitrag: d.beitrag),
                        fuss: KontoLogik.abrechnungFuss(eigene: !anderePerson, mandat: d.mandat),
                        ohneMandat: KontoLogik.ohneMandat(d), zuMandat: zuMandat,
                        erneut: erneut
                    )
                        .padding(.horizontal, Entwurf.rand)
                        .padding(.top, 4)
                        .padding(.bottom, 28)
                }
            }
            .tennisAktualisieren { await laden(.nachladen) }
        }
        .navigationTitle("Abrechnung")
        .entwurfSeite()
        .navigationBarBackButtonHidden(true)
    }

    /// Die Abrechnung einer anderen Person ist gewaehlt (Kind oder jemand, fuer den man zahlt).
    private var anderePerson: Bool {
        let h = handeln
        guard let p = h.abrechnungsPerson, let ich = h.ich?.person?.id else { return false }
        return p.id != ich
    }

    // MARK: - Persoenlich

    @ViewBuilder private func persoenlich(_ d: KontoInhalt) -> some View {
        let p = d.profil.wert ?? nil
        VStack(alignment: .leading, spacing: 10) {
            KleinKopf(titel: "Persönlich")
            Karte {
                Zeile(titel: "Meine Daten", symbol: "person") { gehe(.blatt(.daten)) }
                Trenner(einzug: 52)
                Zeile(titel: "Notfallkontakt", symbol: "phone", wert: p?.notfallName) { gehe(.blatt(.notfall)) }
                Trenner(einzug: 52)
                Zeile(
                    titel: TennisLogik.titel,
                    symbol: "tennis.racket",
                    wert: d.profil.fehler == nil ? TennisLogik.uebersicht(p) : nil
                ) { gehe(.blatt(.tennis)) }
                Trenner(einzug: 52)
                Zeile(titel: "Bankverbindung & Mandat", symbol: "building.columns") { gehe(.blatt(.bank)) }
                Trenner(einzug: 52)
                Zeile(titel: "Einstellungen", symbol: "gearshape") { gehe(.einstellungen) }
            }
        }
    }

    // MARK: - Familie

    /// Konto „Familie“: je Person eine Zeile, sie oeffnet ihr Konto.
    @ViewBuilder private var familieAbschnitt: some View {
        let eintraege = FamilienLogik.eintraege(sitzung.handeln.ich)
        if !eintraege.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                KleinKopf(titel: FamilienLogik.titel)
                Karte {
                    ForEach(Array(eintraege.enumerated()), id: \.element.id) { i, e in
                        if i > 0 { Trenner(einzug: 52) }
                        Zeile(titel: e.name, symbol: "person", wert: e.nurAbrechnung ? FamilienLogik.nurAbrechnung : nil) {
                            familieOffen = e
                        }
                    }
                }
            }
        }
    }

    /// Fuer eine Person, fuer die man nur zahlt: nur ihre Abrechnung (wie im Web und in Android).
    @ViewBuilder private func nurAbrechnung(_ f: FamilienEintrag) -> some View {
        if familienHandeln == nil || (laedt && inhalt == nil) {
            ProgressView().tint(Farbe.muted).frame(maxWidth: .infinity).padding(.vertical, 40)
        } else if let d = inhalt {
            let erneut = Erneut(laeuft: aktualisiert) { Task { await laden(.nachladen) } }
            AbrechnungSeite(
                forderungen: d.forderungen, getraenke: d.getraenke,
                sepa: KontoLogik.abrechnungSepa(eigene: false, mandat: d.mandat, beitrag: d.beitrag),
                fuss: KontoLogik.abrechnungFuss(eigene: false, mandat: d.mandat),
                titel: FamilienLogik.seitenTitel(f),
                ohneMandat: KontoLogik.ohneMandat(d), zuMandat: zuMandat,
                erneut: erneut
            )
        }
    }

    // MARK: - App

    /// Gruppe „App“: „Ideen“ fuehrt zur Liste, „Fehler melden“ oeffnet das Blatt mit „Fehler“.
    @ViewBuilder private var appAbschnitt: some View {
        VStack(alignment: .leading, spacing: 10) {
            KleinKopf(titel: "App")
            Karte {
                Zeile(titel: IdeenLogik.titel, symbol: "lightbulb") { gehe(.ideen) }
                Trenner(einzug: 52)
                Zeile(titel: IdeenLogik.fehlerMelden, symbol: "ladybug") { melden = .fehler }
            }
        }
    }

    // MARK: - Rechtliches

    /// Datenschutz und Impressum liegen im Web; ohne Basisadresse (lokal) fehlen die Zeilen.
    @ViewBuilder private var rechtliches: some View {
        if let datenschutz = sitzung.umgebung.webLink("/datenschutz"), let impressum = sitzung.umgebung.webLink("/impressum") {
            Karte {
                Link(destination: datenschutz) { SymbolZeile(symbol: "shield", titel: "Datenschutz", ende: .extern) }
                Trenner(einzug: 52)
                Link(destination: impressum) { SymbolZeile(symbol: "info.circle", titel: "Impressum", ende: .extern) }
            }
        }
    }

    // MARK: - Laden

    private enum Art { case erstes, nachladen, still }

    private func laden(_ art: Art) async {
        if art == .nachladen { aktualisiert = true }
        if art != .still { meldung = nil }
        let h = handeln
        var neu = await Self.lade(Kontodaten(rpc), Startdaten(rpc),
                                  mitGetraenken: h.abrechnungsPerson?.id == h.handelndePerson?.id)
        neu.abrechnungAndere = anderePerson
        neu.ichId = h.ich?.person?.id ?? ""
        neu.ichMinderjaehrig = h.ich?.personen.contains { $0.art == "selbst" && $0.minderjaehrig } ?? false
        inhalt = neu
        laedt = false
        aktualisiert = false
    }

    /// - Parameter mitGetraenken: meine_entnahmen liest nur fuer die handelnde Person. Ist die
    ///   Abrechnung einer Person gewaehlt, fuer die man nur zahlt, fehlen die Getraenke (wie Android und Web).
    nonisolated static func lade(_ k: Kontodaten, _ s: Startdaten, mitGetraenken: Bool = true) async -> KontoInhalt {
        // Ohne `async let`: mehrere davon brechen im optimierten Build ab (Daten/Gleichzeitig.swift, TCM-107).
        let (profil, forderungen, getraenke, dienst, mandat, merkmale, beitrag, vorschau) = await gleichzeitig(
            { await Abschnitt.von { try await k.profil() } },
            { await Abschnitt.von { try await k.forderungen() } },
            { await Abschnitt.von { mitGetraenken ? try await s.eigeneGetraenke() : [] } },
            { await Abschnitt.von { try await s.arbeitsdienst() } },
            { await Abschnitt.von { try await k.mandat() } },
            { await Abschnitt.von { try await k.merkmale() } },
            { await Abschnitt.von { try await k.beitrag() } },
            { await Abschnitt.von { try await k.mandatVorschau() } }
        )
        return KontoInhalt(
            profil: profil.map { Optional($0) },
            forderungen: forderungen,
            getraenke: getraenke,
            dienst: dienst,
            mandat: mandat.map { Optional($0) },
            merkmale: merkmale,
            beitrag: beitrag.map { Optional($0) },
            vorschau: vorschau.map { Optional($0) }
        )
    }
}

// MARK: - Zugang pausieren

/**
 * Schalter "Zugang pausieren" fuer das gewaehlte Kind (ZugangPausieren.tsx im
 * Web). Der Stand kommt aus mein_profil.zugang_pausiert_am; geschaltet wird
 * ueber kinderzugang_pausieren ohne Kopf. Scheitert es, springt der Schalter
 * zurueck, und der Satz der Datenbank erscheint.
 */
struct ZugangPausieren: View {
    let kind: IchPerson
    let pausiert: Bool
    let daten: Kontodaten
    let fertig: (Ergebnis) -> Void

    @State private var an: Bool?
    @State private var laeuft = false

    var body: some View {
        let stand = an ?? pausiert
        SchalterKarte(
            titel: KontoLogik.pausierenTitel,
            text: KontoLogik.pausierenBeschreibung(vorname: kind.vorname, pausiert: stand),
            an: Binding(get: { stand }, set: { umschalten($0) }),
            gesperrt: laeuft
        )
        // Kommt nach dem Nachladen ein neuer Stand, gilt er statt des getippten.
        .onChange(of: pausiert) { _, _ in if !laeuft { an = nil } }
    }

    private func umschalten(_ neu: Bool) {
        guard !laeuft else { return }
        an = neu
        laeuft = true
        Task {
            let r = await daten.kinderzugangPausieren(kind, pausiert: neu)
            if !r.ok { an = !neu }
            laeuft = false
            fertig(r)
        }
    }
}

// MARK: - Zeile

/// Eine Zeile der Karte "Persoenlich": Symbol, Titel, grau der Stand, Pfeil.
private struct Zeile: View {
    let titel: String
    let symbol: String
    var wert: String?
    let aktion: () -> Void

    var body: some View {
        Button(action: aktion) {
            SymbolZeile(symbol: symbol, titel: titel, neben: (wert?.isEmpty ?? true) ? nil : wert)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Profilkopf

/// Wer man ist: der Name gross, darunter seit wann Mitglied, rechts der Avatar mit Stift (fuehrt zu Meine Daten).
private struct Profilkopf: View {
    let profil: Abschnitt<MeinProfil?>
    let erneut: Erneut
    let aktion: () -> Void

    var body: some View {
        let p = profil.wert ?? nil
        let vorname = p?.vorname ?? ""
        let nachname = p?.nachname ?? ""
        VStack(alignment: .leading, spacing: 12) {
            Button(action: aktion) {
                HStack(alignment: .center, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(vorname) \(nachname)")
                            .font(.system(size: 34, weight: .heavy))
                            .tracking(-0.8)
                            .foregroundStyle(Farbe.ink)
                            .lineLimit(2)
                            .minimumScaleFactor(0.6)
                        let marken = KontoLogik.marken(p)
                        if !marken.isEmpty {
                            Text(marken.joined(separator: " · "))
                                .font(.subheadline)
                                .foregroundStyle(Farbe.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(KontoLogik.initialen(vorname: vorname, nachname: nachname))
                        .font(.system(size: 24, weight: .bold))
                        .dynamicTypeSize(...DynamicTypeSize.xLarge)
                        .foregroundStyle(Farbe.blueInk)
                        .frame(width: 68, height: 68)
                        .background(Farbe.blueSoft, in: Circle())
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "pencil")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(Farbe.onBrand)
                                .frame(width: 26, height: 26)
                                .background(Farbe.blue, in: Circle())
                                .overlay(Circle().strokeBorder(Farbe.bg, lineWidth: 3).padding(-1.5))
                                .offset(x: 2, y: 2)
                        }
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Öffnet Meine Daten")
            if let f = profil.fehler {
                FehlerZeile(text: f, erneut: erneut)
            }
        }
    }
}

// MARK: - Abrechnung

/// Im Konto nur der Stand: blau, was zusammen offen ist, und "Abrechnung ansehen"; ohne Offenes eine helle Karte.
/// Rot, wenn eine Lastschrift zurueckkam oder das Mandat fehlt (TCM-123).
private struct AbrechnungKurzKarte: View {
    let forderungen: Abschnitt<[ForderungZeile]>
    let getraenke: Abschnitt<[EigenesGetraenk]>
    let erneut: Erneut
    let ohneMandat: MandatHinweis?
    let zuMandat: () -> Void
    let aktion: () -> Void

    var body: some View {
        let fehler = forderungen.fehler ?? getraenke.fehler
        let offen = KontoLogik.offen(forderungen.wert ?? [])
        let zurueck = KontoLogik.zurueck(offen)
        let laufend = Startseite.sumOpenDrinks(getraenke.wert ?? [])
        let summe = KontoLogik.summe(offen: offen, getraenkeLaufend: laufend)
        let posten = offen.count + (laufend > 0 ? 1 : 0)

        VStack(alignment: .leading, spacing: 12) {
            if let fehler {
                FehlerZeile(text: fehler, erneut: erneut)
            }
            if zurueck > 0 {
                // Wie im Entwurf: rote Karte oben, fuehrt in die Abrechnung.
                Button(action: aktion) {
                    HStack(alignment: .top, spacing: 12) {
                        Text("!")
                            .font(.system(size: 16, weight: .heavy))
                            .foregroundStyle(Farbe.onBrand)
                            .frame(width: 32, height: 32)
                            .background(Farbe.red, in: Circle())
                        VStack(alignment: .leading, spacing: 3) {
                            Text(zurueck == 1 ? "Eine Lastschrift kam zurück" : "\(zurueck) Lastschriften kamen zurück")
                                .font(.body.weight(.bold))
                                .foregroundStyle(Farbe.redInk)
                            Text("Die Beträge sind wieder offen. Bitte melde dich beim Verein.")
                                .font(.subheadline)
                                .foregroundStyle(Farbe.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .background(Farbe.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            if posten > 0 {
                OffenKarte(
                    posten: posten, summe: summe, rot: zurueck > 0 || ohneMandat != nil,
                    unterzeile: KontoLogik.naechsterEinzug(offen).map { "Einzug am \($0) per Lastschrift" },
                    ohneMandat: ohneMandat, zuMandat: zuMandat, zuAbrechnung: aktion
                )
            } else if fehler == nil {
                // Nach einem Ladefehler waere "Nichts offen" falsch beruhigend.
                Button(action: aktion) {
                    HStack(spacing: 14) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Farbe.greenInk)
                            .frame(width: 44, height: 44)
                            .background(Farbe.green.opacity(0.14), in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Nichts offen").font(.system(size: 19, weight: .bold)).foregroundStyle(Farbe.ink)
                            Text("Alles bezahlt.").font(.subheadline).foregroundStyle(Farbe.ink2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Pfeil()
                    }
                    .padding(20)
                    .background(
                        LinearGradient(colors: [Farbe.blueSoft, Farbe.surf], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 24, style: .continuous)
                    )
                    .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Farbe.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/**
 * Die Karte "Offen · 2 Posten" mit der Summe: blau, oder ganz rot. Fehlt das
 * Mandat, steht statt des Einzugs der Satz dazu und, wenn die Person es selbst
 * kann, der Knopf "Mandat hinzufügen" (Mandatregeln.mandatHinweis).
 */
private struct OffenKarte: View {
    let posten: Int
    let summe: Int
    let rot: Bool
    var unterzeile: String?
    let ohneMandat: MandatHinweis?
    let zuMandat: () -> Void
    /// nil auf der Abrechnung selbst.
    var zuAbrechnung: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            VStack(alignment: .leading, spacing: 4) {
                Text(posten == 1 ? "Offen · 1 Posten" : "Offen · \(posten) Posten")
                    .font(.subheadline.weight(.semibold))
                    .opacity(rot ? 1 : 0.9)
                Text(Geld.formatCents(summe))
                    .font(.system(size: 40, weight: .heavy))
                    .tracking(-1)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let ohneMandat {
                    Text(ohneMandat.text).font(.callout.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                } else if let unterzeile {
                    Text(unterzeile).font(.subheadline).opacity(0.9)
                }
            }
            .accessibilityElement(children: .combine)
            if ohneMandat?.knopf == true { knopf(Mandatregeln.hinzufuegen, voll: true, aktion: zuMandat) }
            if let zuAbrechnung { knopf("Abrechnung ansehen", voll: false, aktion: zuAbrechnung) }
        }
        .foregroundStyle(Farbe.onBrand)
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            let form = RoundedRectangle(cornerRadius: 24, style: .continuous)
            if rot { form.fill(Farbe.red) } else { form.fill(Entwurf.verlauf) }
        }
        .shadow(color: (rot ? Farbe.red : Farbe.blue).opacity(0.25), radius: 12, y: 10)
    }

    /// Knopf auf der farbigen Karte: weiss gefuellt oder nur mit Rand.
    private func knopf(_ titel: String, voll: Bool, aktion: @escaping () -> Void) -> some View {
        Button(action: aktion) {
            Text(titel)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(voll ? Farbe.red : Farbe.onBrand)
                .padding(.horizontal, 18)
                .frame(minHeight: 40)
                .background { if voll { Capsule().fill(Farbe.onBrand) } }
                .overlay { if !voll { Capsule().strokeBorder(Farbe.onBrand.opacity(0.85), lineWidth: 1.5) } }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .padding(.top, voll ? 12 : 10)
    }
}

/**
 * Die Abrechnung wie im Entwurf: gross der Titel, eine Karte mit dem naechsten
 * Einzug und den Stufen Angekuendigt, Einzug, Bezahlt, darunter die Posten mit
 * Datumskachel. Der laufende Getraenkemonat steht als Normalfall da ("läuft
 * noch") und ist keine Schuld (U76).
 */
private struct AbrechnungSeite: View {
    let forderungen: Abschnitt<[ForderungZeile]>
    let getraenke: Abschnitt<[EigenesGetraenk]>
    /// Die Zeile "SEPA-Lastschrift" (KontoLogik.abrechnungSepa); nil ohne Zeile.
    var sepa: String?
    /// Der Satz unter den Posten (KontoLogik.abrechnungFuss).
    var fuss: String = KontoLogik.abrechnungFuss(eigene: true, mandat: nil)
    /// Der grosse Titel; fuer eine Person, fuer die man nur zahlt, „Abrechnung von Pia“.
    var titel = "Abrechnung"
    /// Fehlt das Mandat: die rote Karte statt "Nächster Einzug" (KontoLogik.ohneMandat).
    var ohneMandat: MandatHinweis?
    var zuMandat: () -> Void = {}
    let erneut: Erneut

    var body: some View {
        let fehler = forderungen.fehler ?? getraenke.fehler
        let offen = KontoLogik.offen(forderungen.wert ?? [])
        let zurueck = KontoLogik.zurueck(offen) > 0
        let laufend = Startseite.sumOpenDrinks(getraenke.wert ?? [])
        let summe = KontoLogik.summe(offen: offen, getraenkeLaufend: laufend)
        let posten = offen.count + (laufend > 0 ? 1 : 0)

        VStack(alignment: .leading, spacing: 22) {
            Text(titel)
                .font(.system(size: 36, weight: .heavy))
                .tracking(-0.8)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .foregroundStyle(Farbe.ink)
                .padding(.horizontal, 4)
                .accessibilityAddTraits(.isHeader)
            if let fehler {
                FehlerZeile(text: fehler, erneut: erneut)
            }
            if let sepa {
                // Der Stand des Zahlers, ohne Weg zu dessen Bankdaten (Teil 21, W10).
                Karte(innen: 16) {
                    HStack(spacing: 14) {
                        Image(systemName: "building.columns")
                            .font(.system(size: 19))
                            .foregroundStyle(Farbe.ink)
                            .frame(width: 24)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("SEPA-Lastschrift").font(.body.weight(.semibold)).foregroundStyle(Farbe.ink)
                            Text(sepa).font(.subheadline).foregroundStyle(Farbe.ink2).fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if fehler == nil && posten == 0 {
                VStack(spacing: 14) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 36, weight: .bold))
                        .foregroundStyle(Farbe.greenInk)
                        .frame(width: 84, height: 84)
                        .background(Farbe.green.opacity(0.14), in: Circle())
                    Text("Nichts offen.").font(.system(size: 22, weight: .bold)).foregroundStyle(Farbe.ink)
                    Text("Sobald ein Beitrag oder Getränke anstehen, siehst du sie hier.")
                        .font(.body)
                        .foregroundStyle(Farbe.ink2)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 260)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 80)
            } else if posten > 0 {
                if let ohneMandat {
                    OffenKarte(posten: posten, summe: summe, rot: true, ohneMandat: ohneMandat, zuMandat: zuMandat)
                } else {
                    Einzugskarte(offen: offen, summe: summe, zurueck: zurueck)
                }
                if zurueck, let text = KontoLogik.zurueckText(KontoLogik.zurueck(offen)) {
                    Text(text).font(.subheadline).foregroundStyle(Farbe.ink2).padding(.horizontal, 4)
                }
                VStack(alignment: .leading, spacing: 0) {
                    AbschnittKopf(titel: "Posten", zusatz: "\(posten)").padding(.bottom, 4)
                    ForEach(Array(offen.enumerated()), id: \.element.id) { i, f in
                        if i > 0 { Trenner(einzug: 4) }
                        postenZeile(
                            datum: f.faelligAb,
                            titel: KontoLogik.forderungTitel(f) + (f.zahlt == nil && f.person.isEmpty ? "" : " · \(f.person)"),
                            marke: KontoLogik.statusmarke(stand: f.stand, einzugstag: f.einzugstag),
                            betrag: f.betragCent
                        )
                    }
                    if laufend > 0 {
                        if !offen.isEmpty { Trenner(einzug: 4) }
                        postenZeile(
                            datum: Zeit.berlinDay(Date()),
                            titel: KontoLogik.getraenkeTitel(Date()),
                            marke: KontoLogik.statusmarke(stand: "laufend", einzugstag: nil),
                            betrag: laufend
                        )
                    }
                    Rectangle().fill(Farbe.ink.opacity(0.12)).frame(height: 1).padding(.horizontal, 4).padding(.top, 4)
                    HStack {
                        Text("Zusammen")
                        Spacer()
                        Text(Geld.formatCents(summe)).monospacedDigit()
                    }
                    .font(.body.weight(.bold))
                    .foregroundStyle(Farbe.ink)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 14)
                    .accessibilityElement(children: .combine)
                }
                Text(fuss)
                    .font(.footnote)
                    .foregroundStyle(Farbe.ink2)
                    .padding(.horizontal, 4)
            }
        }
    }

    private func postenZeile(datum: String?, titel: String, marke: Statusmarke, betrag: Int) -> some View {
        let k = datum.map { HomeLogik.datumKachel(beginn: $0.count == 10 ? "\($0)T12:00:00Z" : $0) }
        return HStack(alignment: .center, spacing: 14) {
            DatumKachel(oben: k?.monat ?? "", tag: k?.tag ?? "", grund: Farbe.blueSoft)
            VStack(alignment: .leading, spacing: 4) {
                Text(titel).font(.body.weight(.semibold)).foregroundStyle(Farbe.ink).lineLimit(1)
                HStack(spacing: 6) {
                    Circle().fill(punktFarbe(marke)).frame(width: 8, height: 8)
                    Text(marke.text).font(.subheadline).foregroundStyle(Farbe.ink2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(Geld.formatCents(betrag)).font(.body.weight(.semibold)).monospacedDigit().foregroundStyle(Farbe.ink)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }

    private func punktFarbe(_ m: Statusmarke) -> Color {
        switch m.ton {
        case .rot: Farbe.red
        case .gold: Farbe.blue
        default: Farbe.line2
        }
    }
}

/// Karte "Nächster Einzug": Summe, Marke und die drei Stufen.
private struct Einzugskarte: View {
    let offen: [ForderungZeile]
    let summe: Int
    let zurueck: Bool

    var body: some View {
        let einzug = KontoLogik.naechsterEinzug(offen)
        let angekuendigt = offen.contains { ["angekuendigt", "im_einzug", "ruecklaeufer", "zur_klaerung"].contains($0.stand) }
        VStack(alignment: .leading, spacing: 10) {
            Text(zurueck ? "Wieder offen" : "Nächster Einzug").font(.subheadline).foregroundStyle(Farbe.ink2)
            Text(Geld.formatCents(summe))
                .font(.system(size: 38, weight: .heavy))
                .tracking(-1)
                .monospacedDigit()
                .foregroundStyle(Farbe.ink)
            if zurueck {
                Pille(text: "Zurückgebucht", ton: .rot)
            } else if let einzug {
                Pille(text: "Einzug am \(einzug)", ton: .blau)
            }
            HStack(alignment: .top) {
                stufe("Angekündigt", fertig: angekuendigt, jetzt: !angekuendigt)
                Spacer()
                stufe("Einzug", unter: einzug, fertig: zurueck, jetzt: angekuendigt && !zurueck)
                Spacer()
                if zurueck {
                    VStack(spacing: 6) {
                        Text("!").font(.system(size: 15, weight: .heavy)).foregroundStyle(Farbe.onBrand)
                            .frame(width: 28, height: 28).background(Farbe.red, in: Circle())
                        Text("Zurück").font(.footnote.weight(.semibold)).foregroundStyle(Farbe.redInk)
                    }
                    .frame(width: 92)
                } else {
                    stufe("Bezahlt", fertig: false, jetzt: false)
                }
            }
            .background(alignment: .top) {
                GeometryReader { g in
                    HStack(spacing: 0) {
                        Rectangle().fill(Farbe.blue)
                        Rectangle().fill(zurueck ? Farbe.red : Farbe.line2)
                    }
                    .frame(height: 2)
                    .padding(.horizontal, 46)
                    .offset(y: 13)
                    .frame(width: g.size.width)
                }
            }
            .padding(.top, 12)
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Farbe.surf, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Farbe.line, lineWidth: 1))
        .shadow(color: Farbe.ink.opacity(0.06), radius: 1, y: 1)
    }

    private func stufe(_ titel: String, unter: String? = nil, fertig: Bool, jetzt: Bool) -> some View {
        VStack(spacing: 6) {
            ZStack {
                if fertig {
                    Circle().fill(Farbe.blue)
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(Farbe.onBrand)
                } else if jetzt {
                    Circle().fill(Farbe.surf)
                    Circle().strokeBorder(Farbe.blue, lineWidth: 3)
                    Circle().fill(Farbe.blue).frame(width: 10, height: 10)
                } else {
                    Circle().fill(Farbe.surf)
                    Circle().strokeBorder(Farbe.line2, lineWidth: 2)
                }
            }
            .frame(width: 28, height: 28)
            Text(titel).font(.footnote.weight(.semibold)).foregroundStyle(fertig || jetzt ? Farbe.ink : Farbe.ink2)
            if let unter { Text(unter).font(.caption).foregroundStyle(Farbe.ink2) }
        }
        .frame(width: 92)
    }
}

// MARK: - Arbeitsdienst

/// Der Stand; ein Tipp fuehrt in den Reiter Arbeitsdienst im Verein.
private struct ArbeitsdienstAbschnitt: View {
    let dienst: Abschnitt<Arbeitsdienst?>
    let erneut: Erneut
    @Environment(\.zuVerein) private var zuVerein

    var body: some View {
        if let f = dienst.fehler {
            Section {
                FehlerZeile(text: f, erneut: erneut).gruppenZeile()
            } header: {
                GruppenKopf(titel: "Arbeitsdienst")
            }
        } else if let d = dienst.wert ?? nil {
            let soll = d.stand.soll
            Section {
                Button { zuVerein(.arbeitsdienst) } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Stunden \(d.jahr.map(String.init) ?? "")").foregroundStyle(Farbe.ink)
                        Spacer()
                        Text(KontoLogik.dienstWert(d)).monospacedDigit().foregroundStyle(Farbe.muted)
                        ZeilenPfeil()
                    }
                    if soll > 0 {
                        ProgressView(value: KontoLogik.dienstAnteil(d))
                            .tint(Farbe.blue)
                            .accessibilityLabel("Arbeitsdienst")
                            .accessibilityValue(
                                "\(HomeLogik.jsZahl(d.stand.ist)) von \(HomeLogik.jsZahl(soll)) Stunden geleistet"
                            )
                    }
                }
                .padding(.vertical, 4)
                .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .gruppenZeile()
            } header: {
                GruppenKopf(titel: "Arbeitsdienst")
            } footer: {
                Text(KontoLogik.dienstText(d)).foregroundStyle(Farbe.muted)
            }
        }
    }
}

/// Eine Vorschau fuer System, Hell oder Dunkel: gewaehlt mit blauem Rand.
private struct ErscheinungsVorschau: View {
    let art: Erscheinungsbild
    let an: Bool
    let aktion: () -> Void

    var body: some View {
        Button(action: aktion) {
            VStack(spacing: 8) {
                HStack(spacing: 0) {
                    switch art {
                    case .system: seite(dunkel: false); seite(dunkel: true)
                    case .hell: seite(dunkel: false)
                    case .dunkel: seite(dunkel: true)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Farbe.line, lineWidth: 1))
                .padding(4)
                .frame(height: 74)
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(an ? Farbe.blue : Farbe.line, lineWidth: an ? 2.5 : 1))
                Text(art.label)
                    .font(.subheadline.weight(an ? .bold : .medium))
                    .foregroundStyle(an ? Farbe.blueInk : Farbe.ink)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Erscheinungsbild \(art.label)")
        .accessibilityAddTraits(an ? .isSelected : [])
    }

    private func seite(dunkel: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            RoundedRectangle(cornerRadius: 3).fill(dunkel ? Color(white: 0.27) : Color(white: 0.85)).frame(width: 22, height: 5)
            RoundedRectangle(cornerRadius: 4).fill(dunkel ? Color(red: 0.11, green: 0.23, blue: 0.32) : Color(red: 0.92, green: 0.95, blue: 0.98)).frame(height: 14)
            RoundedRectangle(cornerRadius: 3).fill(dunkel ? Color(white: 0.2) : Color(white: 0.9)).frame(width: 30, height: 5)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(dunkel ? Color(red: 0.06, green: 0.09, blue: 0.11) : Color.white)
    }
}
