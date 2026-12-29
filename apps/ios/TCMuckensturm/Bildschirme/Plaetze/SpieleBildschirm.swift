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

    /// Ob man bei diesem Spiel dabei ist. Eine Liste genuegt: Die andere ist vielleicht noch nicht so weit.
    func dabei(_ id: String) -> Bool {
        offen.wert?.contains { $0.belegungId == id && $0.binDabei == true } == true || meine.wert?.contains { $0.belegungId == id } == true
    }

    /// Was nicht laedt, bleibt beim alten Stand. Nur ob man bei `id` dabei ist, sagt allein das gerade Geladene.
    func ergaenzt(_ alt: SpieleInhalt?, zu id: String) -> SpieleInhalt {
        let dabei = dabei(id)
        let termine = alt?.meine.wert?.filter { dabei || $0.belegungId != id }
        let spiele = alt?.offen.wert?.map { o in
            var o = o
            if o.belegungId == id { o.binDabei = dabei }
            return o
        }
        return SpieleInhalt(
            meine: meine.wert == nil ? termine.map { .wert($0) } ?? meine : meine,
            offen: offen.wert == nil ? spiele.map { .wert($0) } ?? offen : offen
        )
    }
}

struct SpieleBildschirm: View {
    @Environment(Sitzung.self) private var sitzung
    @Environment(PlaetzeZustand.self) private var zustand
    @Environment(\.scenePhase) private var phase
    @State private var inhalt: SpieleInhalt?
    @State private var laedt = true
    @State private var aktualisiert = false
    @State private var beitritt = Vorgang()
    /// Das Spiel, an dessen Knopf er steht.
    @State private var beitrittZu: String?
    /// Vor einem Reiterwechsel ging ein Beitritt hinaus, und seitdem hat diese Liste nicht neu geladen.
    @State private var veraltet = false
    /// Eingetragen, aber die Liste weiss es noch nicht.
    @State private var laedtNach = false
    /// Wie oft das Laden begonnen hat, welches davon zu sehen ist und was es brachte, ohne den alten Stand in `inhalt`.
    @State private var stand = (begonnen: 0, gezeigt: 0, geladen: SpieleInhalt?.none)
    @State private var meldung: ToastMeldung?
    /// Fuer die Karte eines eigenen Spiels: dasselbe Modell wie der Belegungsplan, auf den Tag des Spiels geladen.
    @State private var karte: PlaetzeModell?
    @State private var jetzt = Date()

    private var daten: Platzdaten { Platzdaten(sitzung.rpc) }
    private var gesperrt: Bool { beitritt.gesperrt || veraltet || laedtNach }

    var body: some View {
        NavigationStack {
            VorgangSeite(vorgang: beitritt, fuss: EmptyView?.none) {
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
                                OffeneSpieleListe(offen: d.offen, eigene: eigene, termine: termine, jetzt: jetzt, beitritt: beitritt, beitrittZu: beitrittZu, gesperrt: gesperrt, erneut: erneut, mitspielen: mitspielen)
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
                uebernimmMeldung()
                Task { await laden(.still) }
            }
        ) { f in
            if let k = karte { Buchungsblatt(modell: k, fenster: f) }
        }
        // Die Antwort auf ein Absagen kann auch erst nach dem Schliessen kommen.
        .onChange(of: karte?.meldung) { _, neu in
            guard neu?.gespuert == true else { return }
            uebernimmMeldung()
            Task { await laden(.still) }
        }
        .onChange(of: zustand.beitrittUnterwegs, initial: true) { _, neu in
            if neu { veraltet = true } else if veraltet { Task { await laden(.still); veraltet = false } }
        }
        .sensoryFeedback(trigger: meldung) { _, neu in
            guard let neu, !neu.gespuert else { return nil }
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

    /// `nachsehen`: nach einem gescheiterten Beitritt zu diesem Spiel. Was dann nicht bald laedt, bleibt beim alten Stand.
    /// Zurueck kommt nur, was gerade geladen ist, von hier oder von einem spaeteren Laden, das schneller war.
    @discardableResult
    private func laden(_ art: Art, nachsehen id: String? = nil) async -> SpieleInhalt {
        if art == .nachladen { aktualisiert = true }
        stand.begonnen += 1
        let nummer = stand.begonnen
        let neu = await Self.lade(daten.start, frist: id == nil ? .seconds(600) : .seconds(5))
        // Eine aeltere Antwort ersetzt keine neuere: Sie kennt den Beitritt vielleicht noch nicht.
        guard nummer > stand.gezeigt else { return stand.geladen ?? neu }
        (stand.gezeigt, stand.geladen) = (nummer, neu)
        inhalt = id.map { neu.ergaenzt(inhalt, zu: $0) } ?? neu
        jetzt = Date()
        laedt = false
        aktualisiert = false
        // Der Grund schickt zum Neuladen. Danach zeigt die Liste, was gilt.
        if art == .nachladen, neu.offen.wert != nil, !beitritt.gesperrt { beitritt.vergiss() }
        return neu
    }

    private func uebernimmMeldung() {
        guard let neu = karte?.meldung else { return }
        meldung = neu
        karte?.meldung = nil
    }

    /// Die Frist gilt fuer jede Liste einzeln. Mit zehn Minuten entscheidet die Verbindung.
    nonisolated private static func lade(_ d: Startdaten, frist: Duration) async -> SpieleInhalt {
        let (meine, offen) = await gleichzeitig(
            { await Abschnitt.von { try await mitFrist(frist) { try await d.meineBuchungen() } } },
            { await Abschnitt.von { try await mitFrist(frist) { try await d.offeneSpiele() } } }
        )
        return SpieleInhalt(meine: meine, offen: offen)
    }

    /// Laedt den Tag des Spiels und oeffnet darauf die Buchung als Karte.
    private func oeffneKarte(_ t: MeineBuchung) {
        guard let beginn = Zeit.datum(t.beginn) else { return }
        if zustand.spiel == t.belegungId { zustand.spiel = nil }
        let m = karte ?? PlaetzeModell(sitzung, zustand)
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

    /**
     * Eins nach dem anderen. Danach zeigt die Zeile, was jetzt gilt, auch nach einem Nein: Vielleicht war jemand
     * schneller. Ohne Antwort zaehlen die neuen Listen, nach einem Nein nur, wenn schon einmal die Antwort fehlte.
     */
    private func mitspielen(_ o: OffenesSpiel) {
        let id = o.belegungId
        guard !gesperrt else { return }
        // Der Grund stand an einem anderen Spiel, vielleicht schon aus dem Bild gerollt. Dieser Knopf ist zu sehen.
        if beitrittZu != id { beitritt.vergiss(); beitritt.knopfImBild = true }
        guard let lauf = beitritt.starte() else { return }
        (beitrittZu, meldung) = (id, nil)
        let (daten, zustand) = (daten, zustand)
        zustand.beitrittUnterwegs = true
        sitzung.imKonto {
            let r = await daten.spieleMit(id)
            (zustand.beitrittUnterwegs, veraltet) = (false, false)
            if Task.isCancelled { return }
            var erfolg = r.ok ? r.meldung : nil
            if !r.ok {
                let dabei = await laden(.still, nachsehen: id).dabei(id)
                if Task.isCancelled { return }
                if r.ohneAntwort { zustand.beitrittUnbeantwortet.insert(id) }
                if dabei, zustand.beitrittUnbeantwortet.contains(id) {
                    erfolg = Platzdaten.eingetragen
                } else {
                    let text = r.ohneAntwort ? Fehlschlag.ohneAntwort("Du bist vielleicht schon eingetragen.", imBlatt: false) : r.meldung
                    // Knopf weg oder aus dem Bild gerollt: Dann sagt es die Leiste.
                    if !dabei, inhalt?.offen.wert?.contains(where: { $0.belegungId == id }) == true, beitritt.knopfImBild,
                       beitritt.gescheitert(lauf, Fehlschlag(text: text, ohneAntwort: r.ohneAntwort)) { return }
                    meldung = ToastMeldung(ok: false, text: text)
                }
            }
            // Auch der Grund vom Versuch davor geht jetzt, nicht erst mit der neuen Liste. Vielleicht laeuft hier schon der naechste.
            if beitritt.gilt(lauf) {
                beitritt.vergiss()
                beitrittZu = nil
            }
            guard let erfolg else { return }
            meldung = ToastMeldung(ok: true, text: erfolg)
            zustand.beitrittUnbeantwortet.remove(id)
            guard r.ok else { return }
            laedtNach = true
            await laden(.still)
            laedtNach = false
        }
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

    /// Einzeln statt mit `ForEach`: In `ViewThatFits` ruft SwiftUI dessen Closure neben dem Hauptfaden auf, solange etwas
    /// animiert (der Balken in "Mitspielen"). Dann stuerzt die App ab.
    @ViewBuilder private func kreise(_ mit: [String]) -> some View {
        let text = mit.map(SpieleLogik.initialen)
        NamensKreis(art: .du, groesse: 28)
        if text.count > 0 { NamensKreis(text: text[0], groesse: 28) }
        if text.count > 1 { NamensKreis(text: text[1], groesse: 28) }
        if text.count > 2 { NamensKreis(text: text[2], groesse: 28) }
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
    let beitritt: Vorgang
    let beitrittZu: String?
    let gesperrt: Bool
    let erneut: Erneut
    let mitspielen: (OffenesSpiel) -> Void
    /// Fuer die anderen Zeilen.
    @State private var ruht = Vorgang()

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
                let marker = SpieleLogik.offenMarker(o, eigene: eigene, termine: termine ?? [])
                OffeneSpielZeile(
                    // Unter "Du bist dabei" steht kein alter Grund.
                    o: o, eigene: eigene, marker: marker, jetzt: jetzt, vorgang: marker == nil && o.belegungId == beitrittZu ? beitritt : ruht,
                    gesperrt: gesperrt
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
    let vorgang: Vorgang
    /// Hier oder an einem anderen Spiel laeuft gerade etwas.
    let gesperrt: Bool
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
            MitGrund(vorgang: vorgang, mitKarte: false) {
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
            }
        }
        .padding(16)
        .background(Farbe.surf, in: RoundedRectangle(cornerRadius: Entwurf.karte, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Entwurf.karte, style: .continuous).strokeBorder(Farbe.line, lineWidth: 1))
    }

    /// Der blaue Knopf "Mitspielen".
    private var knopf: some View {
        VorgangKnopf(
            titel: "Mitspielen", vorne: Farbe.onBrand, hinten: Farbe.blue, gesperrt: gesperrt && !vorgang.gesperrt, klein: true,
            vorgang: vorgang, aktion: mitspielen
        )
        .fixedSize()
        .accessibilityLabel(SpieleLogik.mitspielenLabel(o, jetzt: jetzt))
    }
}
