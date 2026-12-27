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
    func kontoTab(_ zustand: KontoZustand) -> some View {
        environment(zustand)
    }
}

struct KontoBildschirm: View {
    @Environment(Sitzung.self) private var sitzung
    @Environment(KontoZustand.self) private var zustand
    @AppStorage(Erscheinungsbild.schluessel) private var erscheinungsbild: Erscheinungsbild = .system
    @State private var inhalt: KontoInhalt?
    @State private var laedt = true
    @State private var aktualisiert = false
    @State private var blatt: KontoBlatt?
    @State private var meldung: String?
    @State private var fehlerMeldung: String?
    /// Zaehlt das Laden und merkt sich, welches zuletzt zu sehen war: Eine aeltere Antwort ersetzt keine neuere.
    /// `noetig`: ab welchem der Stand enthaelt, was ein Formular geaendert hat.
    @State private var geladen = (gestartet: 0, gezeigt: 0, noetig: 0)
    /// Was davon noch laeuft.
    @State private var laeufe: [Int: Task<KontoInhalt, Never>] = [:]
    /// Aenderungen aus Formularen, deren Antwort noch aussteht.
    @State private var unterwegs = 0
    @State private var offenesMandat: OffenesMandat?
    @State private var abmeldenFragen = false
    /// „Fehler melden“ aus der Gruppe „App“: das Blatt zum Einreichen.
    @State private var melden: RueckmeldungsArt?
    /// Nur fuer Bildschirmfotos (DEBUG): wohin die Seite nach dem Laden rollt.
    @State private var rollenZu: String?

    var body: some View {
        @Bindable var z = zustand
        NavigationStack(path: $z.pfad) {
            ScrollViewReader { leser in
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        // Die Glocke wie auf allen Tabs oben rechts.
                        HStack {
                            Spacer()
                            Glocke()
                        }
                        .padding(.bottom, -14)
                        if laedt && inhalt == nil {
                            ProgressView().tint(Farbe.muted).frame(maxWidth: .infinity).padding(.vertical, 40)
                        } else if let d = inhalt {
                            Profilkopf(profil: d.profil, erneut: erneut) { gehe(.blatt(.daten)) }
                            AbrechnungKurzKarte(
                                forderungen: d.forderungen, getraenke: d.getraenke, erneut: erneut,
                                ohneMandat: KontoLogik.ohneMandat(d), zuMandat: zuMandat
                            ) {
                                gehe(.abrechnung)
                            }
                            persoenlich(d)
                            appAbschnitt
                            rechtliches
                            Button { abmeldenFragen = true } label: {
                                Karte { SymbolZeile(symbol: "rectangle.portrait.and.arrow.right", titel: "Abmelden", farbe: Farbe.redInk, ende: .keins) }
                            }
                            .buttonStyle(.plain)
                            if let f = d.profil.fehler {
                                // Ohne Profil ist offen, ob eine Kuendigung laeuft. „Kündigen“ saehe aus wie eine Antwort.
                                FehlerZeile(text: f, erneut: erneut)
                            } else {
                                // Abgesetzt, damit niemand sie beim Abmelden streift (U44).
                                Button(KontoLogik.endeTitel(d.profil.wert ?? nil)) { blatt = .loeschen }
                                    .font(.subheadline)
                                    .foregroundStyle(Farbe.redInk)
                                    .buttonStyle(.plain)
                                    .frame(maxWidth: .infinity)
                                    .padding(.top, 4)
                                    .id("kuendigen")
                            }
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
            .navigationTitle("Konto")
            .entwurfSeite()
            .navigationDestination(for: KontoZiel.self) { ziel in
                switch ziel {
                case .profil, .einstellungen: einstellungenSeite
                case .abrechnung: abrechnungSeite
                case .ideen: IdeenBildschirm()
                case let .blatt(art): formular(art, zuMandat: zuMandat) { zurueck(von: art) }
                }
            }
            .zurueckWischen()
        }
        .task {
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
            formular(art) { blatt = nil }.environment(sitzung)
        }
        .sheet(item: $melden) { art in
            RueckmeldungBlatt(art: art) { (meldung, fehlerMeldung) = ($0, nil) }
                .environment(sitzung)
        }
        // Ein Fehltipp am Ende der Liste meldete sofort ab (U28).
        .alert("Wirklich abmelden?", isPresented: $abmeldenFragen) {
            Button("Abbrechen", role: .cancel) {}
            // Sitzung.abmelden meldet vorher das Geraet fuer Push ab.
            Button("Abmelden", role: .destructive) { Task { await sitzung.abmelden() } }
        }
    }

    private func formular(_ art: KontoBlatt, zuMandat: (() -> Void)? = nil, zu: @escaping () -> Void) -> some View {
        KontoBlattInhalt(
            art: art, inhalt: inhalt, veraltet: unterwegs > 0 || geladen.gezeigt < geladen.noetig, zaehle: { unterwegs += $0 },
            zuMandat: zuMandat, erneut: erneut, zu: zu, offenesMandat: $offenesMandat
        ) { text, haken in
            if haken.schliesst { zu() }
            (meldung, fehlerMeldung) = (haken.leiste(text), nil)
        } gescheitert: {
            (meldung, fehlerMeldung) = (nil, $0)
        } geaendert: {
            geladen.noetig = geladen.gestartet + 1
            return Task {
                await laden(.still)
                return inhalt
            }
        }
    }

    /// Nur diese Seite schliessen: Ist sie schon weg, bleibt die davor stehen.
    private func zurueck(von art: KontoBlatt) {
        if zustand.pfad.last == .blatt(art) { zustand.pfad.removeLast() }
    }

    /// Eine Unterseite oeffnen.
    private func gehe(_ ziel: KontoZiel) {
        zustand.pfad.append(ziel)
    }

    /// Das eigene Mandat hinzufuegen oder wechseln (TCM-123).
    private func zuMandat() {
        gehe(.blatt(.mandat))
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
                        // Nicht geladen heisst nicht, dass es keine gibt: Dort steht dann der Ladefehler.
                        if let d = inhalt, d.merkmale.fehler != nil || KontoLogik.zeigeEinwilligungen(d.merkmale.wert) {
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
                    AbrechnungSeite(
                        forderungen: d.forderungen, getraenke: d.getraenke,
                        sepa: KontoLogik.abrechnungSepa(mandat: d.mandat),
                        fuss: KontoLogik.abrechnungFuss(mandat: d.mandat),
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

    private var erneut: Erneut { Erneut(laeuft: aktualisiert) { Task { await laden(.nachladen) } } }

    private func laden(_ art: Art) async {
        if art == .nachladen {
            aktualisiert = true
            (meldung, fehlerMeldung) = (nil, nil)
        }
        geladen.gestartet += 1
        let nummer = geladen.gestartet
        let (konto, start) = (Kontodaten(sitzung.rpc), Startdaten(sitzung.rpc))
        let lauf = Task { await Self.lade(konto, start) }
        laeufe[nummer] = lauf
        let neu = await lauf.value
        laeufe[nummer] = nil
        guard nummer > geladen.gezeigt else { return }
        geladen.gezeigt = nummer
        inhalt = neu
        laedt = false
        // Ein juengeres Laden laeuft vielleicht noch.
        if nummer == geladen.gestartet { aktualisiert = false }
        // Auf ein aelteres, das haengt, warteten sonst Knopf und Einwilligungen weiter.
        for (aelter, lauf) in laeufe where aelter < nummer { lauf.cancel() }
    }

    nonisolated static func lade(_ k: Kontodaten, _ s: Startdaten) async -> KontoInhalt {
        // Ohne `async let`: mehrere davon brechen im optimierten Build ab (Daten/Gleichzeitig.swift, TCM-107).
        let (profil, forderungen, getraenke, dienst, mandat, merkmale, vorschau) = await gleichzeitig(
            { await Abschnitt.von { try await k.profil() } },
            { await Abschnitt.von { try await k.forderungen() } },
            { await Abschnitt.von { try await s.eigeneGetraenke() } },
            { await Abschnitt.von { try await s.arbeitsdienst() } },
            { await Abschnitt.von { try await k.mandat() } },
            { await Abschnitt.von { try await k.merkmale() } },
            { await Abschnitt.von { try await k.mandatVorschau() } }
        )
        return KontoInhalt(
            profil: profil.map { Optional($0) },
            forderungen: forderungen,
            getraenke: getraenke,
            dienst: dienst,
            mandat: mandat.map { Optional($0) },
            merkmale: merkmale,
            vorschau: vorschau.map { Optional($0) }
        )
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
/// Rot ist die ganze Karte nur ohne Mandat (TCM-123).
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
            if fehler == nil && posten > 0 {
                OffenKarte(
                    posten: posten, summe: summe, anteile: Abrechnung.abrechnungsAnteile(offen, laufend: laufend),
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
    let anteile: [Abrechnung.Anteil]
    private var rot: Bool { ohneMandat != nil }
    private var karte: Color { rot ? Farbe.red : Farbe.brand }
    let ohneMandat: MandatHinweis?
    let zuMandat: () -> Void
    /// nil auf der Abrechnung selbst.
    var zuAbrechnung: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Gesamt offen · \(posten) Posten")
                    .font(.subheadline.weight(.semibold))
                Text(Geld.formatCents(summe))
                    .font(.system(size: 40, weight: .heavy))
                    .tracking(-1)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                ForEach(anteile, id: \.titel) { anteil in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(anteil.titel).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Text(Geld.formatCents(anteil.cent)).bold().monospacedDigit().fixedSize()
                    }
                    .font(.subheadline)
                    .padding(.top, 4)
                }
                if let ohneMandat {
                    Text(ohneMandat.text).font(.callout.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 8)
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
            form.fill(karte)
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
        }
        .buttonStyle(.eintauchend(auf: voll ? Farbe.onBrand : karte, rand: voll ? 0 : 1.5, klein: true))
        .padding(.top, voll ? 12 : 10)
    }
}

/**
 * Teilbeträge pro Einzugstermin und Status, darunter die einzelnen Posten mit
 * Datumskachel. Der laufende Getraenkemonat steht als Normalfall da ("läuft
 * noch") und ist keine Schuld (U76).
 */
private struct AbrechnungSeite: View {
    let forderungen: Abschnitt<[ForderungZeile]>
    let getraenke: Abschnitt<[EigenesGetraenk]>
    /// Die Zeile "SEPA-Lastschrift" (KontoLogik.abrechnungSepa); nil ohne Zeile.
    let sepa: String?
    /// Der Satz unter den Posten (KontoLogik.abrechnungFuss).
    let fuss: String
    /// Fehlt das Mandat: die rote Karte statt "Nächster Einzug" (KontoLogik.ohneMandat).
    let ohneMandat: MandatHinweis?
    let zuMandat: () -> Void
    let erneut: Erneut

    var body: some View {
        let fehler = forderungen.fehler ?? getraenke.fehler
        let offen = KontoLogik.offen(forderungen.wert ?? [])
        let zurueck = KontoLogik.zurueck(offen) > 0
        let laufend = Startseite.sumOpenDrinks(getraenke.wert ?? [])
        let summe = KontoLogik.summe(offen: offen, getraenkeLaufend: laufend)
        let posten = offen.count + (laufend > 0 ? 1 : 0)

        VStack(alignment: .leading, spacing: 22) {
            Text("Abrechnung")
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
            } else if fehler == nil && posten > 0 {
                OffenKarte(
                    posten: posten, summe: summe, anteile: Abrechnung.abrechnungsAnteile(offen, laufend: laufend),
                    ohneMandat: ohneMandat, zuMandat: zuMandat
                )
                if zurueck, let text = KontoLogik.zurueckText(KontoLogik.zurueck(offen)) {
                    Text(text).font(.subheadline).foregroundStyle(Farbe.ink2).padding(.horizontal, 4)
                }
                VStack(alignment: .leading, spacing: 0) {
                    AbschnittKopf(titel: "Posten", zusatz: "\(posten)").padding(.bottom, 4)
                    ForEach(Array(offen.enumerated()), id: \.element.id) { i, f in
                        if i > 0 { Trenner(einzug: 4) }
                        postenZeile(
                            datum: f.faelligAb,
                            titel: KontoLogik.forderungTitel(f),
                            marke: KontoLogik.statusmarke(stand: f.stand, einzugstag: f.einzugstag, faelligAb: f.faelligAb),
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

    @Environment(\.dynamicTypeSize) private var schrift

    private func postenZeile(datum: String?, titel: String, marke: Statusmarke, betrag: Int) -> some View {
        let k = datum.map { HomeLogik.datumKachel(beginn: $0.count == 10 ? "\($0)T12:00:00Z" : $0) }
        let preis = Text(Geld.formatCents(betrag)).font(.body.weight(.semibold)).monospacedDigit().foregroundStyle(Farbe.ink)
        return HStack(alignment: .center, spacing: 14) {
            DatumKachel(oben: k?.monat ?? "", tag: k?.tag ?? "", grund: Farbe.blueSoft)
            VStack(alignment: .leading, spacing: 4) {
                Text(titel).font(.body.weight(.semibold)).foregroundStyle(Farbe.ink).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Circle().fill(punktFarbe(marke)).frame(width: 8, height: 8)
                    PostenStand(marke: marke)
                }
                if schrift.isAccessibilitySize { preis.frame(maxWidth: .infinity, alignment: .trailing) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !schrift.isAccessibilitySize { preis.fixedSize() }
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

/// Der Stand eines Postens. Die Kachel mit dem Tag waechst nicht mit und ist fuer VoiceOver stumm:
/// Bei sehr grosser Schrift und beim Vorlesen steht der Tag deshalb hier.
private struct PostenStand: View {
    @Environment(\.dynamicTypeSize) private var schrift
    let marke: Statusmarke

    var body: some View {
        Text(schrift.isAccessibilitySize ? marke.mitTag : marke.text)
            .font(.subheadline)
            .foregroundStyle(Farbe.ink2)
            // Mehrzeilig bleibt der farbige Punkt an der ersten Zeile.
            .alignmentGuide(VerticalAlignment.center) { schrift.isAccessibilitySize ? $0[.firstTextBaseline] * 0.63 : $0[VerticalAlignment.center] }
            .accessibilityLabel(marke.mitTag)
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
