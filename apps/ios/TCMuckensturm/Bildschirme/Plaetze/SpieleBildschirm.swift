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
 *
 * Ohne Umschalter (Entscheidung 13.12.2026): die Termine kommen aus dem
 * ganzen Kreis, je Person mit ihrem Kopf (SpieleLogik.kreisTermine); die
 * offenen Spiele aus Sicht der vorbelegten Person. Wer fuer mehr als sich
 * selbst mitspielen kann, bekommt je Person einen Knopf ("Ich", "Kai").
 */

import SwiftUI

private struct SpieleInhalt: Sendable {
    let name: MeinName?
    let meine: Abschnitt<[MeineBuchung]>
    let offen: Abschnitt<[OffenesSpiel]>
    var ich: Ich?
    /// Wer mitspielen kann, "Ich" zuerst; ab zwei Personen je Person ein Knopf.
    var personen: [FuerKnopf] = []
}

/// Eine Person unter "Mitspielen": Kennung (nil fuer sich selbst) und "Ich" oder der Vorname.
struct FuerKnopf: Equatable, Sendable {
    let id: String?
    let text: String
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

    /// Ohne Kopf; fuer wen gehandelt wird, sagt jeder Aufruf selbst (Platzdaten.fuer).
    private var daten: Platzdaten { Platzdaten(sitzung.rpcOhneWahl) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    PlaetzeKopf().padding(.bottom, 26)
                    if laedt && inhalt == nil {
                        ProgressView().tint(Farbe.muted).frame(maxWidth: .infinity).padding(.vertical, 24)
                    } else if let d = inhalt {
                        let erneut = Erneut(laeuft: aktualisiert) { Task { await laden(.nachladen) } }
                        let eigene = SpieleLogik.eigene(d.meine.wert ?? [])
                        ForEach(SpieleLogik.abschnitte(offeneZuerst: zustand.offeneZuerst), id: \.self) { a in
                            switch a {
                            case .meine:
                                DeineTermine(termine: d.meine, jetzt: jetzt, erneut: erneut) { oeffneKarte($0) }
                                    .padding(.bottom, 28)
                            case .offen:
                                OffeneSpieleListe(
                                    offen: d.offen, eigene: eigene, jetzt: jetzt, laeuft: laeuft, personen: d.personen, erneut: erneut
                                ) { o, fuer in
                                    Task { await mitspielen(o, fuer: fuer, ich: d.ich) }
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
        inhalt = await Self.lade(daten)
        jetzt = Date()
        laedt = false
        aktualisiert = false
    }

    nonisolated private static func lade(_ d: Platzdaten) async -> SpieleInhalt {
        guard let ich = try? await d.ich() else {
            // Ohne ich() nur die eigene Sicht, wie bisher.
            async let meine = Abschnitt.von { try await d.start.meineBuchungen() }
            async let offen = Abschnitt.von { try await d.start.offeneSpiele() }
            return await SpieleInhalt(name: nil, meine: meine, offen: offen)
        }
        let kreis = IchLogik.buchbarePersonen(ich)
        let selbst = ich.person?.id
        async let meine = Abschnitt.von { try await kreisTermine(d, ich: ich, kreis: kreis) }
        async let offen = Abschnitt.von { () async throws -> [OffenesSpiel] in
            let person = IchLogik.vorbelegtePerson(ich)
            guard let pd = d.fuer(person?.id == selbst ? nil : person?.id, ich: ich) else { throw Meldung(text: Platzdaten.nichtErlaubt) }
            return try await pd.start.offeneSpiele()
        }
        let m = await meine
        var o = await offen
        if let liste = o.wert { o = .wert(SpieleLogik.kreisOffene(liste, meine: m.wert ?? [])) }
        let personen = kreis.map { FuerKnopf(id: $0.id == selbst ? nil : $0.id, text: IchLogik.fuerText(ich, $0)) }
        return SpieleInhalt(name: ich.name, meine: m, offen: o, ich: ich, personen: personen)
    }

    /// meine_buchungen je Person des Kreises, mit ihrem Kopf; ohne Kreis nur die eigenen.
    nonisolated private static func kreisTermine(_ d: Platzdaten, ich: Ich, kreis: [IchPerson]) async throws -> [MeineBuchung] {
        guard !kreis.isEmpty else { return try await d.start.meineBuchungen() }
        let je = try await withThrowingTaskGroup(of: (Int, IchPerson, [MeineBuchung]).self) { gruppe in
            for (i, p) in kreis.enumerated() {
                guard let pd = d.fuer(p.id == ich.person?.id ? nil : p.id, ich: ich) else { continue }
                gruppe.addTask { (i, p, try await pd.start.meineBuchungen()) }
            }
            var alle: [(Int, IchPerson, [MeineBuchung])] = []
            for try await e in gruppe { alle.append(e) }
            return alle.sorted { $0.0 < $1.0 }.map { (person: $0.1, termine: $0.2) }
        }
        return SpieleLogik.kreisTermine(selbstId: ich.person?.id, je)
    }

    /// Mitspielen, fuer sich (nil) oder ein Kind.
    private func mitspielen(_ o: OffenesSpiel, fuer: String?, ich: Ich?) async {
        await ausfuehren {
            guard let d = daten.fuer(fuer, ich: ich) else { return PlatzErgebnis(ok: false, meldung: Platzdaten.nichtErlaubt) }
            return await d.spieleMit(o.belegungId, erfolg: fuer == nil ? nil : "Eingetragen. Viel Spaß!")
        }
    }

    /// Laedt den Tag des Spiels und oeffnet darauf die Buchung als Karte.
    private func oeffneKarte(_ t: MeineBuchung) {
        guard let beginn = Zeit.datum(t.beginn) else { return }
        let m = karte ?? PlaetzeModell { [sitzung] in sitzung.rpcOhneWahl }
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
                TerminZeile(b: b, jetzt: jetzt) { oeffnen(b) }
            }
        }
    }
}

/// Ein eigener Termin als Karte wie im Entwurf: Datumskachel, gross die Zeit, gelb der Marker, darunter die Spieler als Kreise.
private struct TerminZeile: View {
    let b: MeineBuchung
    let jetzt: Date
    let oeffnen: () -> Void

    var body: some View {
        let laeuftSchon = SpieleLogik.aktion(b, jetzt: jetzt) == nil
        let kachel = DatumKachel.wochentag(b.beginn)
        let mit = (b.spieler ?? []).compactMap { Platzplan.nichtLeer($0) }.filter { $0 != b.bucherName || b.binBucher != true }
            .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        Button(action: oeffnen) {
            HStack(alignment: .top, spacing: 14) {
                DatumKachel(oben: kachel.oben, tag: kachel.tag, groesse: 52, grund: Farbe.blueSoft)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(HomeLogik.zeitSpanne(b))
                            .font(.system(size: 20, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(Farbe.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                        if laeuftSchon {
                            Text("läuft").font(.subheadline).foregroundStyle(Farbe.muted)
                        } else {
                            // Gelb heisst "deins": das selbst gebuchte Spiel und das, bei dem man eingetragen ist.
                            DeinMarker(SpieleLogik.terminMarker(b))
                        }
                    }
                    Text("\(Startseite.dayLabel(beginn: b.beginn, now: jetzt)) · \(SpieleLogik.terminTitel(b))")
                        .font(.system(size: 15))
                        .foregroundStyle(Farbe.ink2)
                    HStack(spacing: 6) {
                        // Gelb wie "Du"; beim Termin eines Kindes mit seinem Anfangsbuchstaben.
                        NamensKreis(text: b.fuerName.map { String($0.prefix(1)) } ?? "", art: .du, groesse: 28)
                        ForEach(mit.prefix(3), id: \.self) { NamensKreis(text: SpieleLogik.initialen($0), groesse: 28) }
                        Text(
                            b.binBucher == true
                                ? (mit.isEmpty ? "nur \(b.fuerName ?? "du")" : "mit \(SpieleLogik.aufzaehlung(mit))")
                                : "gebucht von \(b.bucherName ?? "")"
                        )
                            .font(.system(size: 15))
                            .foregroundStyle(Farbe.ink2)
                            .lineLimit(1)
                            .padding(.leading, 2)
                    }
                    .padding(.top, 2)
                }
            }
            .padding(14)
            .background(Farbe.surf, in: RoundedRectangle(cornerRadius: Entwurf.karte, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Entwurf.karte, style: .continuous).strokeBorder(Farbe.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SpieleLogik.terminLabel(b, jetzt: jetzt))
        .accessibilityHint("Öffnet das Spiel")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Offene Spiele

private struct OffeneSpieleListe: View {
    @Environment(PlaetzeZustand.self) private var zustand
    let offen: Abschnitt<[OffenesSpiel]>
    let eigene: Set<String>
    let jetzt: Date
    let laeuft: Bool
    let personen: [FuerKnopf]
    let erneut: Erneut
    let mitspielen: (OffenesSpiel, String?) -> Void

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
            ForEach(offen.wert ?? []) { o in
                OffeneSpielZeile(o: o, eigene: eigene, jetzt: jetzt, laeuft: laeuft, personen: personen) { mitspielen(o, $0) }
            }
        }
    }
}

/// Ein offenes Spiel als Karte: wann, Platz und Spielform, die Spieler als Kreise mit freien Plaetzen, unten "Mitspielen".
private struct OffeneSpielZeile: View {
    let o: OffenesSpiel
    let eigene: Set<String>
    let jetzt: Date
    let laeuft: Bool
    var personen: [FuerKnopf] = []
    let mitspielen: (_ fuer: String?) -> Void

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
            HStack(spacing: 12) {
                Text(text.kopf)
                    .font(.system(size: 15))
                    .foregroundStyle(Farbe.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if o.binDabei == true {
                    DeinMarker(o.kindName.map { "\($0) ist dabei" } ?? "Du bist dabei")
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                } else if SpieleLogik.darfMitspielen(o, eigene: eigene, jetzt: jetzt) && personen.count <= 1 {
                    knopf("Mitspielen", label: SpieleLogik.mitspielenLabel(o, jetzt: jetzt)) { mitspielen(personen.first?.id) }
                        .transition(.opacity)
                }
            }
            .animation(Bewegung.feder, value: o.binDabei)
            .sensoryFeedback(.success, trigger: o.binDabei) { alt, neu in alt != true && neu == true }
            if o.binDabei != true && SpieleLogik.darfMitspielen(o, eigene: eigene, jetzt: jetzt) && personen.count > 1 {
                // Mitspielen fuer: je Person ein Knopf, "Ich" zuerst (Entscheidung 13.12.2026), in eigener Zeile.
                HStack(spacing: 8) {
                    Text("Mitspielen für").font(.system(size: 15, weight: .semibold)).foregroundStyle(Farbe.ink2)
                    Spacer(minLength: 4)
                    ForEach(personen, id: \.text) { p in
                        knopf(p.text, label: p.id == nil ? SpieleLogik.mitspielenLabel(o, jetzt: jetzt) : "\(p.text) spielt mit") {
                            mitspielen(p.id)
                        }
                    }
                }
                .transition(.opacity)
            }
        }
        .padding(16)
        .background(Farbe.surf, in: RoundedRectangle(cornerRadius: Entwurf.karte, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Entwurf.karte, style: .continuous).strokeBorder(Farbe.line, lineWidth: 1))
    }

    /// Der blaue Knopf "Mitspielen" (oder mit Namen: "Ich", "Kai").
    private func knopf(_ text: String, label: String, aktion: @escaping () -> Void) -> some View {
        Button(action: aktion) {
            Text(text)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Farbe.onBrand)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 18)
                .frame(minHeight: 42)
                .background(Farbe.blue, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(laeuft)
        .accessibilityLabel(label)
    }
}
