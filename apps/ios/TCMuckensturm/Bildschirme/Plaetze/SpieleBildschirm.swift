/**
 * Meine & offene Spiele (apps/mobile/app/(tabs)/plaetze/spiele.tsx), die
 * zweite Sicht im Tab Plaetze
 *
 * Beantwortet zwei Fragen: wann spiele ich, und wo fehlt noch jemand?
 * "Deine Termine" aus meine_buchungen, "Offene Spiele" aus offene_spiele. Beide
 * laden fuer sich: schlaegt einer fehl, steht dort der Fehler, und der
 * andere bleibt gefuellt.
 *
 * Gebucht oder eingetragen bestimmt, was der Knopf an der Karte anbietet
 * (SpieleLogik.aktion): der Bucher storniert, ein Mitspieler traegt sich aus.
 * Austragen storniert die ganze Buchung - die Rueckfrage sagt das. Danach
 * laden beide Listen neu.
 *
 * Kommt man ueber "Mitspielen" oder "Alle" bei den offenen Spielen, stehen
 * diese oben (PlaetzeZustand.offeneZuerst, U75). Ist die Liste leer,
 * fuehrt der Leerzustand zur Belegung - ein offenes Spiel entsteht nur dort.
 */

import SwiftUI

private struct SpieleInhalt: Sendable {
    let meine: Abschnitt<[MeineBuchung]>
    let offen: Abschnitt<[OffenesSpiel]>
}

struct SpieleBildschirm: View {
    @Environment(Sitzung.self) private var sitzung
    @Environment(PlaetzeZustand.self) private var zustand
    @Environment(\.scenePhase) private var phase
    @State private var inhalt: SpieleInhalt?
    @State private var laedt = true
    @State private var aktualisiert = false
    @State private var laeuft = false
    @State private var meldung: ToastMeldung?
    /// Fuer die Karte eines eigenen Spiels: dasselbe Modell wie der Belegungsplan, auf den Tag des Spiels geladen.
    @State private var karte: PlaetzeModell?
    @State private var jetzt = Date()

    private var daten: Platzdaten { Platzdaten(sitzung.rpc) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    PlaetzeKopf(unterzeile: zustand.kopfzeile ?? " ").padding(.bottom, 26)
                    if laedt && inhalt == nil {
                        ProgressView().tint(Farbe.muted).frame(maxWidth: .infinity).padding(.vertical, 24)
                    } else if let d = inhalt {
                        let erneut = Erneut(laeuft: aktualisiert) { Task { await laden(.nachladen) } }
                        let eigene = SpieleLogik.eigene(d.meine.wert ?? [])
                        let termine = d.meine.wert.map { Set($0.map(\.belegungId)) }
                        ForEach(SpieleLogik.abschnitte(offeneZuerst: zustand.offeneZuerst), id: \.self) { a in
                            switch a {
                            case .meine:
                                DeineTermine(termine: d.meine, ich: sitzung.ich?.name, jetzt: jetzt, erneut: erneut) { oeffneKarte($0) }
                                    .padding(.bottom, 28)
                            case .offen:
                                OffeneSpieleListe(offen: d.offen, eigene: eigene, termine: termine, jetzt: jetzt, laeuft: laeuft, erneut: erneut) { o in
                                    Task { await ausfuehren { await daten.spieleMit(o.belegungId) } }
                                }
                                .padding(.bottom, 28)
                            }
                        }
                    } else {
                        GrauFlaeche {
                            Text("Die Spiele konnten nicht geladen werden.").foregroundStyle(Farbe.ink2).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(.horizontal, Entwurf.rand)
                .padding(.bottom, 20)
            }
            .tennisAktualisieren { await laden(.nachladen) }
            .plaetzeTitel()
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    if let meldung { Toast(meldung: meldung) { self.meldung = nil } }
                }
                .padding(.horizontal, Tokens.Abstand.m)
                .padding(.bottom, 8)
                .animation(.snappy, value: meldung)
            }
            .zurueckWischen()
        }
        // Ein eigenes Spiel oeffnet dieselbe Karte wie im Belegungsplan (Buchungsblatt).
        .sheet(
            item: Binding(get: { karte?.fenster }, set: { if $0 == nil { karte?.schliesseFenster() } }),
            onDismiss: {
                if let t = karte?.meldung {
                    meldung = t
                    karte?.meldung = nil
                }
                Task { await laden(.still) }
            }
        ) { f in
            if let k = karte { Buchungsblatt(modell: k, fenster: f) }
        }
        .sensoryFeedback(trigger: meldung) { _, neu in
            guard let neu else { return nil }
            return neu.ok ? .success : .error
        }
        .task {
            await laden(.erstes)
            #if DEBUG
            // Fuer Bildschirmfotos per simctl: `-TCMSpielKarte` oeffnet das erste eigene Spiel als Karte.
            if ProcessInfo.processInfo.arguments.contains("-TCMSpielKarte"), let t = inhalt?.meine.wert?.first {
                oeffneKarte(t)
            }
            #endif
        }
        .task { await zustand.ladeKopfzeile(daten.start) }
        // Zurueck in den Vordergrund: still nachladen, ohne Ladekreis.
        .onChange(of: phase) { _, neu in
            if neu == .active && inhalt != nil { Task { await laden(.still) } }
        }
        // Taktgeber: Knoepfe verschwinden mit Spielbeginn, "Heute" wird zu "Morgen".
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                jetzt = Date()
            }
        }
        // Erfolg verschwindet nach ein paar Sekunden, ein Fehler bleibt, bis man ihn schliesst.
        .task(id: meldung) {
            guard let m = meldung, m.ok else { return }
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { meldung = nil }
        }
    }

    private enum Art { case erstes, nachladen, still }

    private func laden(_ art: Art) async {
        if art == .nachladen { aktualisiert = true }
        inhalt = await Self.lade(daten.start)
        jetzt = Date()
        laedt = false
        aktualisiert = false
    }

    nonisolated private static func lade(_ d: Startdaten) async -> SpieleInhalt {
        let (meine, offen) = await gleichzeitig(
            { await Abschnitt.von { try await d.meineBuchungen() } },
            { await Abschnitt.von { try await d.offeneSpiele() } }
        )
        return SpieleInhalt(meine: meine, offen: offen)
    }

    /// Laedt den Tag des Spiels und oeffnet darauf die Buchung als Karte.
    private func oeffneKarte(_ t: MeineBuchung) {
        guard let beginn = Zeit.datum(t.beginn) else { return }
        if zustand.spiel == t.belegungId { zustand.spiel = nil }
        let m = karte ?? PlaetzeModell(sitzung.rpc)
        karte = m
        Task {
            m.datum = Zeit.berlinDay(beginn)
            await m.laden()
            if let b = m.belegung.first(where: { $0.belegungId == t.belegungId }) {
                m.oeffne(b)
            } else {
                meldung = ToastMeldung(ok: false, text: m.ladeFehler ?? "Das Spiel konnte nicht geöffnet werden.")
            }
        }
    }

    /// Eine Aktion nach der anderen; danach beide Listen neu.
    private func ausfuehren(_ arbeit: () async -> PlatzErgebnis) async {
        guard !laeuft else { return }
        laeuft = true
        let r = await arbeit()
        meldung = ToastMeldung(ok: r.ok, text: r.meldung)
        if r.ok { await laden(.still) }
        laeuft = false
    }
}

// MARK: - Deine Termine

private struct DeineTermine: View {
    @Environment(PlaetzeZustand.self) private var zustand
    let termine: Abschnitt<[MeineBuchung]>
    let ich: MeinName?
    let jetzt: Date
    let erneut: Erneut
    let oeffnen: (MeineBuchung) -> Void

    var body: some View {
        let liste = SpieleLogik.termine(termine.wert ?? [], jetzt: jetzt)
        VStack(alignment: .leading, spacing: 12) {
            AbschnittKopf(titel: "Deine Termine", zusatz: liste.isEmpty ? nil : SpieleLogik.terminZaehler(liste.count), zusatzRechts: true)
            if let f = termine.fehler {
                FehlerZeile(text: f, erneut: erneut)
            }
            if termine.wert != nil && liste.isEmpty {
                LeerKarte(
                    symbol: "calendar",
                    titel: "Für dich steht gerade nichts an.",
                    text: "Such dir einen freien Platz und buch dein nächstes Spiel.",
                    knopf: "Freie Plätze ansehen"
                ) { zustand.wechsle(zu: .belegung) }
            }
            ForEach(liste) { b in
                TerminZeile(b: b, ich: ich, jetzt: jetzt) { oeffnen(b) }
            }
        }
    }
}

/// Ein eigener Termin als Karte wie im Entwurf: Datumskachel, gross die Zeit, gelb der Marker, darunter die Spieler als Kreise.
private struct TerminZeile: View {
    let b: MeineBuchung
    let ich: MeinName?
    let jetzt: Date
    let oeffnen: () -> Void

    var body: some View {
        let kachel = DatumKachel.wochentag(b.beginn)
        let mit = HomeLogik.mitNamen(b, ich: ich)
            .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        Button(action: oeffnen) {
            HStack(alignment: .top, spacing: 14) {
                DatumKachel(oben: kachel.oben, tag: kachel.tag, groesse: 52, grund: Farbe.blueSoft)
                VStack(alignment: .leading, spacing: 5) {
                    // Passt der Marker nicht daneben (grosse Schrift), steht er unter der Zeit.
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            zeit
                            Spacer(minLength: 0)
                            stand
                        }
                        VStack(alignment: .leading, spacing: 5) {
                            zeit
                            stand
                        }
                    }
                    Text("\(Startseite.dayLabel(beginn: b.beginn, now: jetzt)) · \(SpieleLogik.terminTitel(b))")
                        .font(.system(size: 15))
                        .foregroundStyle(Farbe.ink2)
                    // Passen die Namen nicht neben die Kreise, stehen sie ungekuerzt darunter.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            kreise(mit)
                            namen(mit).padding(.leading, 2)
                        }
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) { kreise(mit) }
                            namen(mit)
                        }
                    }
                    .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
            .background(Farbe.surf, in: RoundedRectangle(cornerRadius: Entwurf.karte, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Entwurf.karte, style: .continuous).strokeBorder(Farbe.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SpieleLogik.terminLabel(b, ich: ich, jetzt: jetzt))
        .accessibilityHint("Öffnet das Spiel")
        .accessibilityAddTraits(.isButton)
    }

    private var zeit: some View {
        Text(HomeLogik.zeitSpanne(b))
            .font(.system(size: 20, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(Farbe.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }

    @ViewBuilder private var stand: some View {
        if SpieleLogik.aktion(b, jetzt: jetzt) == nil {
            Text("läuft").font(.subheadline).foregroundStyle(Farbe.muted)
        } else {
            // Gelb heisst "deins": das selbst gebuchte Spiel und das, bei dem man eingetragen ist.
            DeinMarker(SpieleLogik.terminMarker(b))
        }
    }

    @ViewBuilder private func kreise(_ mit: [String]) -> some View {
        NamensKreis(art: .du, groesse: 28)
        ForEach(mit.prefix(3), id: \.self) { NamensKreis(text: SpieleLogik.initialen($0), groesse: 28) }
    }

    private func namen(_ mit: [String]) -> some View {
        Text(
            b.binBucher == true
                ? (mit.isEmpty ? "nur du" : "mit \(SpieleLogik.aufzaehlung(mit))")
                : "gebucht von \(b.bucherName ?? "")"
        )
        .font(.system(size: 15))
        .foregroundStyle(Farbe.ink2)
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Offene Spiele

private struct OffeneSpieleListe: View {
    @Environment(PlaetzeZustand.self) private var zustand
    let offen: Abschnitt<[OffenesSpiel]>
    let eigene: Set<String>
    /// Alle Termine aus meine_buchungen
    let termine: Set<String>?
    let jetzt: Date
    let laeuft: Bool
    let erneut: Erneut
    let mitspielen: (OffenesSpiel) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            AbschnittKopf(titel: "Offene Spiele", zusatz: "Mitspieler gesucht", zusatzRechts: true)
            if let f = offen.fehler {
                FehlerZeile(text: f, erneut: erneut)
            }
            if let liste = offen.wert, liste.isEmpty {
                LeerKarte(
                    symbol: "person.2",
                    titel: "Gerade sucht niemand Mitspieler.",
                    text: "Wenn du selbst buchst, schalte „Mitspieler gesucht“ ein – dann steht dein Spiel hier.",
                    knopf: "Platz buchen"
                ) { zustand.wechsle(zu: .belegung) }
            }
            let spiel = zustand.spiel
            let liste = offen.wert ?? []
            if let spiel, let termine, offen.wert != nil, !liste.contains(where: { $0.belegungId == spiel }), !termine.contains(spiel) {
                Text("Dieses Spiel ist nicht mehr offen.").leise()
            }
            ForEach(liste.sorted { $0.belegungId == spiel && $1.belegungId != spiel }) { o in
                OffeneSpielZeile(
                    o: o, eigene: eigene, marker: SpieleLogik.offenMarker(o, eigene: eigene, termine: termine ?? []), jetzt: jetzt, laeuft: laeuft
                ) { mitspielen(o) }
                .overlay {
                    if o.belegungId == spiel { RoundedRectangle(cornerRadius: 20).strokeBorder(Farbe.blue, lineWidth: 2) }
                }
            }
        }
    }
}

/// Ein offenes Spiel als Karte: wann, Platz und Spielform, die Spieler als Kreise mit freien Plaetzen, unten "Mitspielen".
private struct OffeneSpielZeile: View {
    @Environment(\.dynamicTypeSize) private var textgroesse
    let o: OffenesSpiel
    let eigene: Set<String>
    let marker: String?
    let jetzt: Date
    let laeuft: Bool
    let mitspielen: () -> Void

    var body: some View {
        let text = SpieleLogik.offenesSpielText(o, eigene: eigene)
        let wann = HomeLogik.offenesSpielWann(o, jetzt: jetzt)
        // Ohne Doppelte: players kann den Bucher schon enthalten.
        let leute = SpieleLogik.leute(o).filter { !$0.isEmpty }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(wann)
                        .font(.system(size: 19, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Farbe.ink)
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                    Text([Platzplan.nichtLeer(o.platzName), Platzplan.nichtLeer(o.artName)].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 15))
                        .foregroundStyle(Farbe.ink2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let zusatz = SpieleLogik.filterZusatz(o) {
                    Text(zusatz)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Farbe.blueInk)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 26)
                        .background(Farbe.blueSoft, in: Capsule())
                        .accessibilityLabel("Nur für \(o.suchfilter.vorleseText)")
                }
            }
            HStack(spacing: 6) {
                ForEach(Array(leute.enumerated()), id: \.offset) { _, n in
                    NamensKreis(text: SpieleLogik.initialen(n), groesse: 32).transition(.scale.combined(with: .opacity))
                }
                ForEach(0..<max(o.frei ?? 0, 0), id: \.self) { _ in NamensKreis(art: .frei, groesse: 32) }
            }
            // Nach "Mitspielen": ein freier Kreis fuellt sich.
            .animation(Bewegung.feder, value: leute.count)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(SpieleLogik.besetzung(o) + (text.dabei.map { ", \($0)" } ?? ""))
            // Bei grosser Schrift steht der Marker unter der Suche, sonst fehlt ihm der Platz.
            let unten = marker != nil && textgroesse >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
            unten {
                Text(text.kopf)
                    .font(.system(size: 15))
                    .foregroundStyle(Farbe.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let marker {
                    DeinMarker(marker)
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                } else if SpieleLogik.darfMitspielen(o, eigene: eigene, jetzt: jetzt) {
                    knopf
                        .transition(.opacity)
                }
            }
            .animation(Bewegung.feder, value: marker)
            .sensoryFeedback(.success, trigger: marker) { alt, neu in alt == nil && neu != nil }
        }
        .padding(16)
        .background(Farbe.surf, in: RoundedRectangle(cornerRadius: Entwurf.karte, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Entwurf.karte, style: .continuous).strokeBorder(Farbe.line, lineWidth: 1))
    }

    /// Der blaue Knopf "Mitspielen".
    private var knopf: some View {
        Button(action: mitspielen) {
            Text("Mitspielen")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Farbe.onBrand)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 18)
                .frame(minHeight: 42)
                .background(Farbe.blue, in: Capsule())
        }
        .buttonStyle(.eintauchend(auf: Farbe.blue, klein: true))
        .disabled(laeuft)
        .accessibilityLabel(SpieleLogik.mitspielenLabel(o, jetzt: jetzt))
    }
}
