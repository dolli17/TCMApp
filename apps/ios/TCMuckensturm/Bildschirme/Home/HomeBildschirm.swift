/**
 * Home - die Startseite (im Web apps/web/src/app/page.tsx)
 *
 * Gestaltung nach dem Klickentwurf "hell und luftig" (Dezember 2026): weisser
 * Grund statt gruppierter Liste, grosser Titel in der Navigationsleiste mit
 * der Glocke rechts, darunter Abschnitte mit fetter Ueberschrift und Verweis.
 * Hellblau traegt die Terminkarte, Blau die Aktionen, Gelb heisst "deins".
 *
 * Inhalt wie bisher: der naechste eigene Termin, zwei Aktionen, freie
 * Plaetze, offene Spiele und die naechste Veranstaltung. Nur Lesen -
 * gebucht und eingetragen wird auf den Bildschirmen, auf die die Zeilen
 * fuehren (zuPlaetze, zuVerein).
 *
 * Alle Abschnitte laden parallel und jeder fuer sich: schlaegt einer fehl,
 * steht dort der Fehler, und der Rest bleibt gefuellt.
 *
 * Beim Start steht zuerst der letzte Stand da (HomeStand.swift), nur "Jetzt
 * frei" wartet auf die frische Antwort. Bleibt sie aus, bleibt der Rest
 * stehen, und oben steht der Fehler mit dem Zeitpunkt des Stands.
 *
 * Wer kein Mitglied ist (TCM-97), sieht wie im Web statt Termin,
 * Schnellaktionen, Jetzt frei und Offene Spiele den Weg zum Antrag; die
 * RPCs dazu ruft Home dann gar nicht auf.
 */

import SwiftUI

struct HomeBildschirm: View {
    @Environment(Sitzung.self) private var sitzung
    @State private var inhalt: HomeInhalt?
    /// Zaehlen mit, welches Laden zuletzt begann und welches zuletzt fertig war: Ein aelteres, das danach kommt, verfaellt.
    @State private var begonnen = 0
    @State private var fertig = 0
    @State private var aktualisiert = false
    @State private var jetzt = Date()
    @Environment(\.accessibilityReduceMotion) private var ruhig
    @Environment(\.kontoRunde) private var runde

    /// Bis zur ersten frischen Antwort der letzte Stand.
    private var gezeigt: HomeInhalt? { inhalt ?? sitzung.letzterStand.map { .aus($0, jetzt: jetzt) } }

    var body: some View {
        let gezeigt = gezeigt
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    // Eigener Kopf wie im Entwurf: klein das Datum, gross der Gruss, rechts die Glocke.
                    SeitenKopf(kicker: HomeLogik.kopfDatum(Date()), titel: HomeLogik.titel(vorname: gezeigt?.name?.vorname)) {
                        Glocke()
                    }
                    if let d = gezeigt {
                        let erneut = Erneut(laeuft: aktualisiert) { Task { await laden(.nachladen) } }
                        let fehler = [d.termine.fehler, d.frei.fehler, d.offen.fehler, d.events.fehler].compactMap { $0 }.filter { !$0.isEmpty }
                        let gemeinsam = fehler.count > 1 || d.veraltet != nil
                        if let v = d.veraltet {
                            FehlerZeile(
                                text: Set(fehler + [v.fehler]).sorted().joined(separator: " ") + " " + HomeLogik.standText(seit: v.seit, jetzt: jetzt),
                                erneut: erneut
                            )
                        } else if gemeinsam {
                            VStack(spacing: 8) {
                                Vereinsbild(motiv: .regen, format: 3.65).clipShape(RoundedRectangle(cornerRadius: 20))
                                FehlerZeile(text: Set(fehler).sorted().joined(separator: " "), erneut: erneut)
                            }
                        }
                        if d.mitglied {
                            let nachSpiel = HomeLogik.nachSpiel(d.termine.wert ?? [], jetzt: jetzt)
                            if !gemeinsam || d.termine.fehler == nil {
                                AlsNaechstes(termine: d.termine, ich: d.name, erneut: erneut, jetzt: jetzt, nachSpiel: nachSpiel)
                            }
                            Schnellaktionen(frei: d.frei.wert, jetzt: jetzt, nachSpiel: nachSpiel)
                            if !gemeinsam || d.frei.fehler == nil { JetztFrei(frei: d.frei, erneut: erneut, jetzt: jetzt) }
                            if !gemeinsam || d.offen.fehler == nil {
                                OffeneSpiele(
                                    offen: d.offen, eigene: HomeLogik.eigeneBuchungen(d.termine.wert ?? []), erneut: erneut
                                )
                            }
                        } else {
                            NurFuerMitglieder(text: NurMitglieder.home)
                        }
                        if !gemeinsam || d.events.fehler == nil {
                            DemnaechstImVerein(events: d.events, erneut: erneut)
                        }
                    } else {
                        HomeLaedt()
                    }
                }
                .padding(.horizontal, Entwurf.rand)
                .padding(.top, 14)
                .padding(.bottom, 28)
            }
            .tint(Farbe.blue)
            .tennisAktualisieren { await laden(.nachladen) }
            .navigationTitle(HomeLogik.titel(vorname: gezeigt?.name?.vorname))
            .entwurfSeite()
            .zurueckWischen()
        }
        .task {
            await laden(.erstes)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled else { return }
                // Ist das Netz zurueck, kommt das Neue von selbst.
                if Zeit.berlinDay(jetzt) != Zeit.berlinDay(Date()) || inhalt?.ohneAntwort == true || sitzung.vorlaeufig { await laden(.still) }
                jetzt = Date()
            }
        }
        // Zurueck auf Home: still nachladen, ohne Ladekreis.
        .onAppear { if inhalt != nil { Task { await laden(.still) } } }
    }

    private enum Art { case erstes, nachladen, still }

    private func laden(_ art: Art) async {
        if art == .nachladen { aktualisiert = true }
        begonnen += 1
        let meins = begonnen
        let beleg = sitzung.beleg()
        let vorab = art == .erstes ? sitzung.homeVomStart() : nil
        let neu = await Self.lade(Startdaten(sitzung.rpc), bekannt: sitzung.ich, vorab: vorab) { [sitzung] in
            // Beim ersten Mal fragt die Weiche gerade selbst.
            art == .erstes ? await sitzung.ichVomStart() : await sitzung.ladeIch()
        }
        // Inzwischen abgemeldet: Die Termine kaemen sonst zurueck ins Widget. Abgebrochen (anderer Tab): Das ist kein Ausfall.
        guard runde == sitzung.kontoRunde, !Task.isCancelled, meins > fertig else { return }
        fertig = meins
        let vorher = gezeigt
        jetzt = Date()
        withAnimation(ruhig || art != .nachladen ? nil : .easeOut(duration: 0.18)) { inhalt = neu.ueber(vorher) }
        // Die Widgets zeigen dasselbe (TCMWidgets/Gemeinsam).
        WidgetBruecke.ablegen(neu, umgebung: sitzung.umgebung)
        sitzung.standMerken(neu, beleg)
        aktualisiert = false
    }

    /// Fragt alles zugleich, wenn `bekannt` ein Mitglied ist; sonst sagt das erst ich() (TCM-97). Antwortet es anders, gilt das.
    nonisolated static func lade(
        _ d: Startdaten, bekannt: Ich?, vorab: Task<HomeInhalt, Never>? = nil, ich fragen: @escaping @Sendable () async -> Ich?
    ) async -> HomeInhalt {
        let (ich, da) = await gleichzeitig(fragen, { () async -> HomeInhalt? in
            if let vorab { return await withTaskCancellationHandler { await vorab.value } onCancel: { vorab.cancel() } }
            return bekannt?.mitglied == true ? await teile(d) : nil
        })
        let name = (ich ?? bekannt)?.name
        if (ich ?? bekannt)?.mitglied ?? true {
            var inhalt = if let da { da } else { await teile(d) }
            (inhalt.name, inhalt.ich) = (name, ich)
            return inhalt
        }
        guard ich == nil else { return .ohneMitgliedschaft(name: name, ich: ich) }
        // Mehr fragt Home hier nicht: Die leeren Listen saehen sonst aus wie frisch geladen.
        let text = DbFehler.verbindungsfehlerText
        return HomeInhalt(
            name: name, termine: .fehler(text, ohneAntwort: true), frei: .fehler(""), offen: .fehler(text, ohneAntwort: true),
            events: .fehler(text, ohneAntwort: true), mitglied: false
        )
    }

    /// Was nur Mitglieder fragen duerfen.
    nonisolated static func teile(_ d: Startdaten) async -> HomeInhalt {
        func frage<T: Sendable>(_ laden: @escaping @Sendable () async throws -> T) -> @Sendable () async -> Abschnitt<T> {
            { await Abschnitt.von { try await laengstens(Rpc.frist, laden) } }
        }
        let heute = Zeit.berlinDay(Date())
        let (meine, p, t, e, a, offen, events) = await gleichzeitig(
            frage { try await d.meineBuchungen() },
            frage { try await d.plaetze() },
            frage { try await d.tagesplan(heute) },
            frage { try await d.buchungsregeln() },
            frage { try await d.buchungsarten() },
            frage { try await d.offeneSpiele() },
            frage { try await d.veranstaltungen() }
        )
        // "Jetzt frei" braucht vier Quellen; fehlt eine, fehlt der Abschnitt.
        let frei: Abschnitt<FreiDaten>
        if let p = p.wert, let t = t.wert, case let .wert(e) = e, let a = a.wert {
            frei = .wert(FreiDaten(heute: heute, plaetze: p, belegung: t, einstellungen: e, dauer: a.first?.dauerMinuten ?? 60))
        } else {
            // Der erste Ausfall; die Werte daneben braucht er nicht.
            frei = [p.map { _ in }, t.map { _ in }, e.map { _ in }, a.map { _ in }].first { $0.fehler != nil }?.alsFehler()
                ?? .fehler("Konnte nicht geladen werden.")
        }

        return HomeInhalt(
            name: nil,
            termine: meine,
            frei: frei,
            offen: offen,
            events: events
        )
    }
}

/// Was ein Abschnitt braucht, um nach einem Fehler neu zu laden.
struct Erneut {
    let laeuft: Bool
    let aktion: () -> Void
}

// MARK: - Bausteine

/// Abschnittskopf: fette Ueberschrift links, blauer Verweis rechts (AbschnittKopf des Entwurfs).
private struct HomeKopf: View {
    let titel: String
    var zusatz: String?
    var verweis: String?
    var aktion: (() -> Void)?

    var body: some View {
        AbschnittKopf(titel: titel, zusatz: zusatz, verweis: verweis, aktion: aktion)
    }
}

/// Ladezustand wie im Entwurf: graue Bloecke in der Form der Abschnitte.
private struct HomeLaedt: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 12) {
                block(22, breite: 0.3, radius: 8)
                block(150, radius: 24)
            }
            HStack(spacing: 10) { block(96, radius: 20); block(96, radius: 20) }
            VStack(alignment: .leading, spacing: 12) {
                block(22, breite: 0.36, radius: 8)
                HStack(spacing: 8) { block(44, radius: 22).frame(width: 150); block(44, radius: 22).frame(width: 150) }
            }
            VStack(alignment: .leading, spacing: 12) {
                block(22, breite: 0.44, radius: 8)
                block(56, radius: 12)
                block(56, radius: 12)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Wird geladen")
    }

    private func block(_ hoehe: CGFloat, breite: CGFloat = 1, radius: CGFloat) -> some View {
        GeometryReader { g in
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Farbe.chip)
                .frame(width: g.size.width * breite)
        }
        .frame(height: hoehe)
    }
}

/// Der Rest der Startseite steht schon, nur dieser Abschnitt wartet noch.
private struct LaedtFlaeche: View {
    let hoehe: CGFloat
    let radius: CGFloat

    var body: some View {
        // Der Text laesst sie mit der Schriftgroesse wachsen wie das, was hier gleich steht.
        Text(" ").font(.subheadline)
            .frame(maxWidth: .infinity, minHeight: hoehe)
            .background(Farbe.chip, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .accessibilityElement()
            .accessibilityLabel("Wird geladen")
    }
}

/// Runder Avatar mit Initialen; der eigene mit gelbem Ring ("deins").
private struct KleinerAvatar: View {
    let initialen: String
    var dein = false

    var body: some View {
        Text(initialen)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(dein ? Farbe.goldInk : Farbe.blueInk)
            .frame(width: 32, height: 32)
            .background(dein ? Farbe.goldSoft : Farbe.surf, in: Circle())
            .overlay(Circle().strokeBorder(dein ? Farbe.gold : Farbe.line2, lineWidth: dein ? 2 : 1))
            .background(Farbe.blueSoft, in: Circle().inset(by: -2))
            .accessibilityHidden(true)
    }
}

// MARK: - Als Naechstes

/// Der naechste eigene Termin als hellblaue Karte; ohne Termin eine leere Karte mit "Platz buchen".
private struct AlsNaechstes: View {
    @Environment(\.zuPlaetze) private var zuPlaetze
    let termine: Abschnitt<[MeineBuchung]>
    let ich: MeinName?
    let erneut: Erneut
    let jetzt: Date
    let nachSpiel: Bool

    var body: some View {
        let kommende = Startseite.upcomingBookings(termine.wert ?? [], now: jetzt)
        VStack(alignment: .leading, spacing: 12) {
            HomeKopf(
                titel: kommende.first.map { HomeLogik.terminKicker($0, jetzt: jetzt).tag } ?? "Heute",
                verweis: "Meine Spiele"
            ) { zuPlaetze(.spiele(offeneZuerst: false)) }
            if let f = termine.fehler {
                FehlerZeile(text: f, erneut: erneut)
            } else if termine == .laedt {
                LaedtFlaeche(hoehe: 150, radius: 24)
            } else if let t = kommende.first {
                karte(t, jetzt: jetzt)
                if let weitere = HomeLogik.weitereTermine(kommende.count - 1) {
                    Button { zuPlaetze(.spiele(offeneZuerst: false)) } label: {
                        Text("\(weitere) ›").font(.subheadline).foregroundStyle(Farbe.ink2)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 4)
                }
            } else {
                leer
            }
        }
    }

    private func karte(_ t: MeineBuchung, jetzt: Date) -> some View {
        let gebucht = t.binBucher == true
        let kicker = HomeLogik.terminKicker(t, jetzt: jetzt)
        let kachel = HomeLogik.datumKachel(beginn: t.beginn)
        let mit = HomeLogik.mitNamen(t, ich: ich)
        return Button { zuPlaetze(.spiele(offeneZuerst: false)) } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 14) {
                    VStack(spacing: 0) {
                        Text(kachel.monat).font(.caption.weight(.bold)).foregroundStyle(Farbe.blueInk)
                        Text(kachel.tag).font(.title.weight(.heavy)).monospacedDigit().foregroundStyle(Farbe.ink)
                    }
                    .frame(width: 60, height: 64)
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                    .background(Farbe.surf, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        if let wann = kicker.wann {
                            // Laeuft der Termin, ist der Hinweis gruen mit Punkt.
                            let laeuft = HomeLogik.fortschritt(t, jetzt: jetzt) != nil
                            HStack(spacing: 6) {
                                if laeuft {
                                    // Sendet dezent einen Ring aus, solange das Spiel laeuft.
                                    LaeuftPunkt()
                                        .padding(3)
                                        .background(Farbe.green.opacity(0.2), in: Circle())
                                }
                                Text(wann)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(laeuft ? Farbe.greenInk : Farbe.blueInk)
                            }
                        }
                        Text(HomeLogik.zeitSpanne(t))
                            .font(.title2.weight(.heavy))
                            .monospacedDigit()
                            .foregroundStyle(Farbe.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text(HomeLogik.terminArt(t)).font(.subheadline).foregroundStyle(Farbe.ink2).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    ZeilenPfeil()
                }
                // Laeuft der Termin, zeigt ein gruener Balken, wie weit er ist (jede Minute neu).
                if HomeLogik.fortschritt(t, jetzt: jetzt) != nil {
                    TimelineView(.periodic(from: .now, by: 60)) { kontext in
                        let anteil = HomeLogik.fortschritt(t, jetzt: kontext.date) ?? 1
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Farbe.surf)
                                Capsule().fill(Farbe.green).frame(width: g.size.width * anteil)
                            }
                        }
                        .frame(height: 6)
                        .accessibilityHidden(true)
                    }
                }
                // Unten: wer mitspielt, und gelb, wenn man selbst gebucht hat.
                if !mit.isEmpty || gebucht {
                    // Passt es nicht in eine Zeile (grosse Schrift), steht der Marker darunter.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            mitZeile(mit, gekuerzt: true)
                            if gebucht { DeinMarker("Du hast gebucht") }
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            mitZeile(mit, gekuerzt: false)
                            if gebucht { DeinMarker("Du hast gebucht") }
                        }
                    }
                } else {
                    Text(HomeLogik.mitText(t, ich: ich)).font(.subheadline).foregroundStyle(Farbe.ink2)
                }
            }
            .padding(16)
            .background(Farbe.blueSoft, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(HomeLogik.terminLabel(t, ich: ich, jetzt: jetzt))
        .accessibilityAddTraits(.isButton)
    }

    /// Avatare und "mit Jonas Weber"; ohne Mitspieler bleibt die Zeile leer.
    @ViewBuilder private func mitZeile(_ mit: [String], gekuerzt: Bool) -> some View {
        if !mit.isEmpty {
            HStack(spacing: 10) {
                HStack(spacing: -6) {
                    if let ich { KleinerAvatar(initialen: HomeLogik.initialen(ich), dein: true) }
                    // Namen koennen doppelt sein, deshalb zaehlt die Stelle.
                    ForEach(Array(mit.prefix(3).enumerated()), id: \.offset) { _, name in KleinerAvatar(initialen: HomeLogik.initialen(name: name)) }
                }
                Text("mit \(mit.joined(separator: ", "))")
                    .font(.subheadline)
                    .foregroundStyle(Farbe.ink2)
                    .lineLimit(gekuerzt ? 1 : 3)
                    .fixedSize(horizontal: gekuerzt, vertical: !gekuerzt)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var leer: some View {
        VStack(alignment: .leading, spacing: 0) {
            Vereinsbild(motiv: .tag(jetzt), format: 3.65)
            Text(nachSpiel ? "Dein Spiel ist vorbei" : "Noch nichts geplant")
                .font(.headline).foregroundStyle(Farbe.ink).padding(.horizontal, 16).padding(.vertical, 12)
        }
        .background(Farbe.surf2)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

// MARK: - Die zwei Aktionen

/// Zwei Kacheln: "Platz buchen" und "Getränk eintragen".
private struct Schnellaktionen: View {
    @Environment(\.zuPlaetze) private var zuPlaetze
    @Environment(\.zuVerein) private var zuVerein
    @Environment(\.dynamicTypeSize) private var textgroesse
    let frei: FreiDaten?
    let jetzt: Date
    let nachSpiel: Bool

    var body: some View {
        let zeit = frei.flatMap { HomeLogik.naechsteZeit($0, jetzt: jetzt) }
        let morgen = zeit == nil && (frei?.einstellungen?.vorlaufTage ?? 0) > 0
        let name = frei?.plaetze.first { $0.id == zeit?.platzId }?.name ?? "Platz"
        let hinweis = zeit?.minute.map { "\(name) ab \(Zeit.minutesToTime($0)) Uhr" }
        // Bei grosser Schrift untereinander (U5).
        let layout = textgroesse >= .xxLarge ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            kachel("Platz buchen", symbol: "plus", vorrang: !nachSpiel, hinweis: hinweis ?? (morgen ? "Morgen ansehen" : "Zur Belegung")) {
                if let zeit {
                    zuPlaetze(.plan(zeit))
                } else if morgen {
                    zuPlaetze(.plan(Platzwunsch(tag: PlaetzeLogik.verschiebe(Zeit.berlinDay(jetzt), um: 1))))
                } else {
                    zuPlaetze(.belegung)
                }
            }
            kachel("Getränk eintragen", symbol: "wineglass", vorrang: nachSpiel, hinweis: nachSpiel ? "Nach dem Spiel" : "Auf deinen Deckel") {
                zuVerein(.getraenke)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func kachel(_ text: String, symbol: String, vorrang: Bool, hinweis: String, aktion: @escaping () -> Void) -> some View {
        Button(action: aktion) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: symbol)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(vorrang ? Farbe.onBrand : Farbe.blueInk)
                    .frame(width: 40, height: 40)
                    .background(vorrang ? Farbe.blue : Farbe.blueSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(true)
                Text(text)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Farbe.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxHeight: .infinity, alignment: .topLeading)
                Text(hinweis).font(.subheadline).foregroundStyle(Farbe.ink2).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(14)
            .background(vorrang ? Farbe.blueSoft : Farbe.surf, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Farbe.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Jetzt frei

/// Freie Plaetze als Kapseln, quer zu wischen.
private struct JetztFrei: View {
    @Environment(\.zuPlaetze) private var zuPlaetze
    let frei: Abschnitt<FreiDaten>
    let erneut: Erneut
    let jetzt: Date

    var body: some View {
        let karten = frei.wert.map { HomeLogik.jetztFreiKarten($0, jetzt: jetzt) } ?? []
        VStack(alignment: .leading, spacing: 12) {
            HomeKopf(
                titel: "Jetzt frei",
                verweis: karten.isEmpty ? "Belegung" : "Alle \(karten.count) anzeigen"
            ) { zuPlaetze(.belegung) }
            if let f = frei.fehler {
                FehlerZeile(text: f, erneut: erneut)
            } else if case .laedt = frei {
                LaedtFlaeche(hoehe: 44, radius: 22)
            } else if karten.isEmpty {
                // So hoch wie die Kapseln: Darunter springt nichts, wenn die Antwort kommt.
                GrauFlaeche { Text("Gerade ist kein Platz frei.").font(.subheadline).foregroundStyle(Farbe.ink2).padding(.vertical, -3) }
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(karten) { k in
                            Button { zuPlaetze(.plan(Platzwunsch(tag: Zeit.berlinDay(jetzt), platzId: k.id, minute: k.minute))) } label: {
                                HStack(spacing: 8) {
                                    Circle().fill(Farbe.green).frame(width: 8, height: 8).accessibilityHidden(true)
                                    Text(k.name).font(.subheadline.weight(.bold)).foregroundStyle(Farbe.ink)
                                    Text("bis \(k.bis)").font(.subheadline).monospacedDigit().foregroundStyle(Farbe.ink2)
                                }
                                .padding(.horizontal, 16)
                                .frame(minHeight: 44)
                                .background(Farbe.surf, in: Capsule())
                                .overlay(Capsule().strokeBorder(Farbe.line, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(k.name), frei bis \(k.bis), buchen")
                        }
                    }
                    .padding(.horizontal, Tokens.Abstand.rand)
                }
                .scrollIndicators(.hidden)
                // Die Kapseln laufen bis an den Rand.
                .padding(.horizontal, -Tokens.Abstand.rand)
            }
        }
    }
}

// MARK: - Offene Spiele

private struct OffeneSpiele: View {
    @Environment(\.dynamicTypeSize) private var textgroesse
    private var gross: Bool { textgroesse >= .xxLarge }
    @Environment(\.zuPlaetze) private var zuPlaetze
    let offen: Abschnitt<[OffenesSpiel]>
    /// Buchungen, die man selbst angelegt hat
    let eigene: Set<String>
    let erneut: Erneut

    var body: some View {
        let liste = HomeLogik.offeneSpiele(offen.wert ?? [])
        let jetzt = Date()
        VStack(alignment: .leading, spacing: 6) {
            HomeKopf(titel: "Offene Spiele", verweis: liste.isEmpty ? nil : "Alle anzeigen") {
                zuPlaetze(.spiele(offeneZuerst: true))
            }
            if let f = offen.fehler {
                FehlerZeile(text: f, erneut: erneut)
            } else if offen == .laedt {
                LaedtFlaeche(hoehe: 56, radius: 12)
            } else if liste.isEmpty {
                GrauFlaeche { Text("Gerade sucht niemand Mitspieler.").font(.subheadline).foregroundStyle(Farbe.ink2) }
            }
            ForEach(Array(liste.enumerated()), id: \.element.id) { i, o in
                if i > 0 { Divider().overlay(Farbe.line).padding(.leading, gross ? 0 : 70) }
                zeile(o, jetzt: jetzt)
            }
        }
    }

    private func zeile(_ o: OffenesSpiel, jetzt: Date) -> some View {
        let wann = HomeLogik.offenesSpielWann(o, jetzt: jetzt)
        let layout = gross ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            if gross {
                Text(wann).font(.headline).monospacedDigit().foregroundStyle(Farbe.ink)
            } else {
                VStack(spacing: 1) {
                    Text(HomeLogik.uhrzeit(o)).font(.headline).monospacedDigit().foregroundStyle(Farbe.ink)
                    Text(HomeLogik.offenesSpielTag(o, jetzt: jetzt)).font(.caption).foregroundStyle(Farbe.muted)
                }
                .frame(width: 58)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(wann)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(HomeLogik.offenesSpielTitel(o)).font(.body.weight(.semibold)).foregroundStyle(Farbe.ink).lineLimit(gross ? nil : 1)
                Text(HomeLogik.offenesSpielZeile(o, eigenes: eigene.contains(o.belegungId)))
                    .font(.subheadline)
                    .foregroundStyle(Farbe.ink2)
                    .lineLimit(gross ? nil : 1)
                if let zusatz = SpieleLogik.filterZusatz(o) {
                    Text(zusatz)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Farbe.blueInk)
                        .lineLimit(gross ? nil : 1)
                        .accessibilityLabel("Nur für \(o.suchfilter.vorleseText)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if eigene.contains(o.belegungId) || o.istEigene == true {
                DeinMarker("Dein Spiel")
            } else if o.binDabei == true {
                // Gelb heisst "deins".
                DeinMarker("Du bist dabei")
            } else {
                Button { zuPlaetze(.spiele(offeneZuerst: true, spiel: o.belegungId)) } label: {
                    Text("Mitspielen")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Farbe.blueInk)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(Farbe.blueSoft, in: Capsule())
                }
                .buttonStyle(.eintauchend(auf: Farbe.blueSoft, klein: true))
                .accessibilityLabel("Mitspielen: \(o.artName ?? ""), \(wann)")
            }
        }
        .padding(.vertical, 10)
    }
}

// MARK: - Demnaechst im Verein

/// Die naechste Veranstaltung; der Rest steht unter Verein.
private struct DemnaechstImVerein: View {
    @Environment(\.zuVerein) private var zuVerein
    let events: Abschnitt<[MitgliedEvent]>
    let erneut: Erneut

    var body: some View {
        if let f = events.fehler {
            VStack(alignment: .leading, spacing: 12) {
                HomeKopf(titel: "Demnächst im Verein")
                FehlerZeile(text: f, erneut: erneut)
            }
        } else if let e = Veranstaltungen.eventDemnaechst(events.wert ?? [], now: Date()).first {
            let streifen = HomeLogik.eventStreifen(e)
            let kachel = HomeLogik.datumKachel(beginn: e.beginn)
            VStack(alignment: .leading, spacing: 12) {
                HomeKopf(titel: "Demnächst im Verein", verweis: "Alle") { zuVerein(.veranstaltungen) }
                Button { zuVerein(.veranstaltung(e.id)) } label: {
                    HStack(spacing: 14) {
                        VStack(spacing: 0) {
                            Text(kachel.monat).font(.caption2.weight(.bold)).foregroundStyle(Farbe.blueInk)
                            Text(kachel.tag).font(.title3.weight(.heavy)).monospacedDigit().foregroundStyle(Farbe.ink)
                        }
                        .frame(width: 50, height: 52)
                        .dynamicTypeSize(...DynamicTypeSize.xLarge)
                        .background(Farbe.blueSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(streifen.titel).font(.body.weight(.semibold)).foregroundStyle(Farbe.ink)
                            Text(streifen.datum).font(.subheadline).foregroundStyle(Farbe.ink2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        ZeilenPfeil()
                    }
                    .padding(12)
                    .background(Farbe.surf, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Farbe.line, lineWidth: 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Demnächst im Verein: \(streifen.datum), \(streifen.titel)")
            }
        }
    }
}
