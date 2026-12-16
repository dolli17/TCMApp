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
 * Home zeigt immer die angemeldete Person, egal was der Umschalter waehlt.
 * Dazu kommen die Termine der vertretenen Personen (Kinder), je Person mit
 * dem Kopf x-tcm-person abgefragt, mit dem Namen am Termin (Entscheidung
 * von Lucas, 10.12.2026). Ein Tipp darauf stellt den Umschalter auf das
 * Kind. Getraenke, Arbeitsstunden und Nachrichten bleiben die eigenen.
 * Seit Teil 22 (N-i) laufen die Buchungen dafuer durch termineImKreis und
 * terminNamen aus dem Kern: ein geteilter Termin steht einmal da, mit allen
 * Namen ("Für Kai, Lina"). Seit Teil 23: je Person hoechstens eine Zeile
 * unter der Karte (Z-i), keine Abfrage fuer Kinder ohne Mitgliedschaft
 * (Z-j), eine Veranstaltung der Geschwister einmal mit allen Namen und
 * der Warteliste je Kind ("Für Kai (Warteliste), Lina", Z-k, Z-l).
 *
 * Wer kein Mitglied ist (TCM-97), sieht wie im Web statt Schnellaktionen,
 * Jetzt frei und Offene Spiele den Weg zum Antrag; die RPCs dazu ruft Home
 * dann gar nicht auf. Ein Elternteil behaelt die Termine seiner Kinder.
 */

import Supabase
import SwiftUI

struct HomeBildschirm: View {
    @Environment(Sitzung.self) private var sitzung
    @State private var inhalt: HomeInhalt?
    @State private var laedt = true
    @State private var aktualisiert = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    // Eigener Kopf wie im Entwurf: klein das Datum, gross der Gruss, rechts die Glocke.
                    SeitenKopf(kicker: HomeLogik.kopfDatum(Date()), titel: HomeLogik.titel(vorname: inhalt?.name?.vorname)) {
                        Glocke()
                    }
                    if laedt && inhalt == nil {
                        HomeLaedt()
                    } else if let d = inhalt {
                        let erneut = Erneut(laeuft: aktualisiert) { Task { await laden(.nachladen) } }
                        if d.mitglied || !d.vertreten.isEmpty {
                            AlsNaechstes(termine: d.termine, ich: d.name, vertreten: d.vertreten, erneut: erneut)
                        }
                        if d.mitglied {
                            Schnellaktionen()
                            JetztFrei(frei: d.frei, erneut: erneut)
                            OffeneSpiele(
                                offen: d.offen, eigene: HomeLogik.eigeneBuchungen(d.termine.wert ?? []), erneut: erneut
                            )
                        } else {
                            NurFuerMitglieder(text: NurMitglieder.home)
                        }
                        DemnaechstImVerein(events: d.events, vertreten: d.vertreten, erneut: erneut)
                    } else {
                        Text("Die Startseite konnte nicht geladen werden.").foregroundStyle(Farbe.muted)
                    }
                }
                .padding(.horizontal, Entwurf.rand)
                .padding(.top, 14)
                .padding(.bottom, 28)
            }
            .tint(Farbe.blue)
            .tennisAktualisieren { await laden(.nachladen) }
            .navigationTitle(HomeLogik.titel(vorname: inhalt?.name?.vorname))
            .entwurfSeite()
            .zurueckWischen()
        }
        .task { await laden(.erstes) }
        // Zurueck auf Home: still nachladen, ohne Ladekreis.
        .onAppear { if inhalt != nil { Task { await laden(.still) } } }
    }

    private enum Art { case erstes, nachladen, still }

    private func laden(_ art: Art) async {
        if art == .nachladen { aktualisiert = true }
        // Erst ich(): davon haengt ab, was man fragen darf. Beim ersten Mal hat die Weiche es gerade geladen.
        let vorhanden = sitzung.ich
        let ich = art == .erstes && vorhanden != nil ? vorhanden : await sitzung.ladeIch() ?? vorhanden
        var neu = await Self.lade(Startdaten(client: sitzung.client), ich: ich)
        if let ich {
            neu.vertreten = await Self.ladeVertretene(ich, client: sitzung.client)
        }
        inhalt = neu
        // Die Widgets zeigen dasselbe (TCMWidgets/Gemeinsam).
        WidgetBruecke.ablegen(neu, umgebung: sitzung.umgebung)
        laedt = false
        aktualisiert = false
    }

    /**
     * Je vertretene Person ihre Buchungen und Veranstaltungen, mit ihrem Kopf.
     * Schlaegt eine Abfrage fehl, fehlt nur diese Person; die eigenen Termine
     * bleiben. Ein abgelehnter Kopf aendert hier die Wahl nicht.
     */
    nonisolated static func ladeVertretene(_ ich: Ich, client: SupabaseClient) async -> [VertreteneTermine] {
        // Nur, wer Mitglied ist (Teil 23, Z-j, wie das Web): meine_buchungen und veranstaltungen_fuer_mich lehnen alle anderen ab.
        let personen = IchLogik.vertretenePersonen(ich).filter(\.mitglied)
        return await withTaskGroup(of: (Int, VertreteneTermine).self) { gruppe in
            for (i, p) in personen.enumerated() {
                let d = Startdaten(Rpc(client: client, wahl: HandelnStand(ich: ich, gewaehlt: p.id, abgelehnt: { _ in })))
                gruppe.addTask {
                    async let buchungen = try? d.meineBuchungen()
                    async let events = try? d.veranstaltungen()
                    return (i, VertreteneTermine(person: p, buchungen: await buchungen ?? [], events: await events ?? []))
                }
            }
            var ergebnis: [(Int, VertreteneTermine)] = []
            for await e in gruppe { ergebnis.append(e) }
            return ergebnis.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    nonisolated static func lade(_ d: Startdaten, ich: Ich?) async -> HomeInhalt {
        if let ich, !ich.mitglied { return .ohneMitgliedschaft(name: ich.name) }
        let heute = Zeit.berlinDay(Date())
        async let meine = Abschnitt.von { try await d.meineBuchungen() }
        async let plaetze = Abschnitt.von { try await d.plaetze() }
        async let plan = Abschnitt.von { try await d.tagesplan(heute) }
        async let einstellungen = Abschnitt.von { try await d.buchungsregeln() }
        async let arten = Abschnitt.von { try await d.buchungsarten() }
        async let offen = Abschnitt.von { try await d.offeneSpiele() }
        async let events = Abschnitt.von { try await d.veranstaltungen() }

        let (p, t, e, a) = await (plaetze, plan, einstellungen, arten)
        // "Jetzt frei" braucht vier Quellen; fehlt eine, fehlt der Abschnitt.
        let frei: Abschnitt<FreiDaten>
        if let p = p.wert, let t = t.wert, case let .wert(e) = e, let a = a.wert {
            frei = .wert(FreiDaten(heute: heute, plaetze: p, belegung: t, einstellungen: e, dauer: a.first?.dauerMinuten ?? 60))
        } else {
            frei = .fehler(p.fehler ?? t.fehler ?? e.fehler ?? a.fehler ?? "Konnte nicht geladen werden.")
        }

        return await HomeInhalt(
            name: ich?.name,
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

/// Runder Avatar mit Initialen; der eigene mit gelbem Ring ("deins").
private struct KleinerAvatar: View {
    let initialen: String
    var dein = false

    var body: some View {
        Text(initialen)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(dein ? Farbe.onGold : Farbe.blueInk)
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
    @Environment(Sitzung.self) private var sitzung
    let termine: Abschnitt<[MeineBuchung]>
    let ich: MeinName?
    var vertreten: [VertreteneTermine] = []
    let erneut: Erneut

    var body: some View {
        let jetzt = Date()
        // Die eigenen und die der Kinder zusammen (termineImKreis); nach einem Fehler nur die der Kinder.
        let a = HomeLogik.kreisAnzeige(HomeLogik.kreisTermine(
            eigene: termine.wert ?? [], selbst: selbst, vertreten: vertreten, jetzt: jetzt
        ))
        VStack(alignment: .leading, spacing: 12) {
            HomeKopf(
                titel: a.erster.map { HomeLogik.terminKicker($0.termin, jetzt: jetzt).tag } ?? "Heute",
                verweis: "Meine Spiele"
            ) { zuPlaetze(.spiele(offeneZuerst: false)) }
            if let f = termine.fehler {
                FehlerZeile(text: f, erneut: erneut)
            }
            if let t = a.erster {
                karte(t, jetzt: jetzt)
            } else if termine.fehler == nil {
                leer
            }
            // Weitere Termine mit Namen; ein Tipp stellt den Umschalter auf die Person.
            ForEach(a.mitNamen) { t in
                VertretenZeile(
                    namen: t.namen ?? t.person.vorname,
                    vorname: t.person.selbst ? nil : t.person.vorname,
                    kachel: HomeLogik.datumKachel(beginn: t.termin.beginn),
                    titel: "\(HomeLogik.terminKicker(t.termin, jetzt: jetzt).tag), \(HomeLogik.zeitSpanne(t.termin))",
                    unter: HomeLogik.terminArt(t.termin),
                    label: HomeLogik.terminLabel(t, jetzt: jetzt)
                ) { oeffne(t) }
            }
            if let weitere = HomeLogik.weitereTermine(a.weitere) {
                Button { zuPlaetze(.spiele(offeneZuerst: false)) } label: {
                    Text("\(weitere) ›").font(.subheadline).foregroundStyle(Farbe.ink2)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 4)
            }
        }
    }

    /// Die angemeldete Person im Kreis; ohne ich() die eigene ohne Kennung.
    private var selbst: TerminPerson {
        let p = sitzung.handeln.ich?.person
        return TerminPerson(id: p?.id ?? "", vorname: p?.vorname ?? ich?.vorname ?? "", selbst: true)
    }

    /// Zu "Meine Spiele"; die zeigen die Spiele des Kreises ohnehin, keine Wahl noetig (wie Android).
    private func oeffne(_: TerminImKreis<MeineBuchung>) {
        zuPlaetze(.spiele(offeneZuerst: false))
    }

    private func karte(_ k: TerminImKreis<MeineBuchung>, jetzt: Date) -> some View {
        let t = k.termin
        let gebucht = HomeLogik.gebuchtText(k)
        let kicker = HomeLogik.terminKicker(t, jetzt: jetzt)
        let kachel = HomeLogik.datumKachel(beginn: t.beginn)
        let mit = HomeLogik.mitNamen(t)
        return Button { oeffne(k) } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 14) {
                    VStack(spacing: 0) {
                        Text(kachel.monat).font(.caption.weight(.bold)).foregroundStyle(Farbe.blueInk)
                        Text(kachel.tag).font(.title.weight(.heavy)).monospacedDigit().foregroundStyle(Farbe.ink)
                    }
                    .frame(width: 60, height: 64)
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
                    // Ein Termin eines Kindes traegt dessen Namen (terminNamen).
                    if let namen = k.namen { Pille(text: HomeLogik.fuerText(namen), ton: .blau) }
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
                if !mit.isEmpty || gebucht != nil {
                    // Passt es nicht in eine Zeile (grosse Schrift), steht der Marker darunter.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            mitZeile(mit, gekuerzt: true, eigener: k.person.selbst)
                            if let gebucht { DeinMarker(gebucht) }
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            mitZeile(mit, gekuerzt: false, eigener: k.person.selbst)
                            if let gebucht { DeinMarker(gebucht) }
                        }
                    }
                } else {
                    Text(HomeLogik.mitText(t)).font(.subheadline).foregroundStyle(Farbe.ink2)
                }
            }
            .padding(16)
            .background(Farbe.blueSoft, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(HomeLogik.terminLabel(k, jetzt: jetzt))
        .accessibilityAddTraits(.isButton)
    }

    /// Avatare und "mit Jonas Weber"; ohne Mitspieler bleibt die Zeile leer. Der eigene Avatar nur am eigenen Termin.
    @ViewBuilder private func mitZeile(_ mit: [String], gekuerzt: Bool, eigener: Bool) -> some View {
        if !mit.isEmpty {
            HStack(spacing: 10) {
                HStack(spacing: -6) {
                    if eigener, let ich { KleinerAvatar(initialen: HomeLogik.initialen(ich), dein: true) }
                    ForEach(mit.prefix(3), id: \.self) { KleinerAvatar(initialen: HomeLogik.initialen(name: $0)) }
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
        VStack(spacing: 8) {
            Image(systemName: "calendar")
                .font(.title3)
                .foregroundStyle(Farbe.blue)
                .frame(width: 48, height: 48)
                .background(Farbe.surf, in: Circle())
                .accessibilityHidden(true)
            Text("Noch nichts geplant").font(.headline).foregroundStyle(Farbe.ink).padding(.top, 4)
            Text("Such dir einen Platz – heute ist noch einiges frei.")
                .font(.subheadline)
                .foregroundStyle(Farbe.ink2)
                .multilineTextAlignment(.center)
            Button("Platz buchen") { zuPlaetze(.belegung) }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .tint(Farbe.blue)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .padding(.horizontal, 20)
        .background(Farbe.surf2, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

// MARK: - Die zwei Aktionen

/// Zwei Kacheln: "Platz buchen" und "Getränk eintragen".
private struct Schnellaktionen: View {
    @Environment(\.zuPlaetze) private var zuPlaetze
    @Environment(\.zuVerein) private var zuVerein
    @Environment(\.dynamicTypeSize) private var textgroesse

    var body: some View {
        // Bei grosser Schrift untereinander (U5).
        let layout = textgroesse >= .xxLarge ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            kachel("Platz buchen", symbol: "plus") { zuPlaetze(.belegung) }
            kachel("Getränk eintragen", symbol: "wineglass") { zuVerein(.getraenke) }
        }
    }

    private func kachel(_ text: String, symbol: String, aktion: @escaping () -> Void) -> some View {
        Button(action: aktion) {
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: symbol)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(Farbe.blue)
                    .frame(width: 40, height: 40)
                    .background(Farbe.blueSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(true)
                Text(text)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Farbe.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Farbe.surf, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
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

    var body: some View {
        let karten = frei.wert.map { HomeLogik.jetztFreiKarten($0, jetzt: Date()) } ?? []
        VStack(alignment: .leading, spacing: 12) {
            HomeKopf(
                titel: "Jetzt frei",
                verweis: karten.isEmpty ? "Belegung" : "Alle \(karten.count) anzeigen"
            ) { zuPlaetze(.belegung) }
            if let f = frei.fehler {
                FehlerZeile(text: f, erneut: erneut)
            } else if karten.isEmpty {
                GrauFlaeche { Text("Gerade ist kein Platz frei.").font(.subheadline).foregroundStyle(Farbe.ink2) }
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(karten) { k in
                            Button { zuPlaetze(.belegung) } label: {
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
            } else if liste.isEmpty {
                GrauFlaeche { Text("Gerade sucht niemand Mitspieler.").font(.subheadline).foregroundStyle(Farbe.ink2) }
            }
            ForEach(Array(liste.enumerated()), id: \.element.id) { i, o in
                if i > 0 { Divider().overlay(Farbe.line).padding(.leading, 70) }
                zeile(o, jetzt: jetzt)
            }
        }
    }

    private func zeile(_ o: OffenesSpiel, jetzt: Date) -> some View {
        let wann = HomeLogik.offenesSpielWann(o, jetzt: jetzt)
        return HStack(spacing: 12) {
            VStack(spacing: 1) {
                Text(HomeLogik.uhrzeit(o)).font(.headline).monospacedDigit().foregroundStyle(Farbe.ink)
                Text(HomeLogik.offenesSpielTag(o, jetzt: jetzt)).font(.caption).foregroundStyle(Farbe.muted)
            }
            .frame(width: 58)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(wann)
            VStack(alignment: .leading, spacing: 2) {
                Text(HomeLogik.offenesSpielTitel(o)).font(.body.weight(.semibold)).foregroundStyle(Farbe.ink).lineLimit(1)
                Text(HomeLogik.offenesSpielZeile(o, eigenes: eigene.contains(o.belegungId)))
                    .font(.subheadline)
                    .foregroundStyle(Farbe.ink2)
                    .lineLimit(1)
                if let zusatz = SpieleLogik.filterZusatz(o) {
                    Text(zusatz)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Farbe.blueInk)
                        .lineLimit(1)
                        .accessibilityLabel("Nur für \(o.suchfilter.vorleseText)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if o.binDabei == true {
                // Gelb heisst "deins".
                DeinMarker("Du bist dabei")
            } else {
                Button("Mitspielen") { zuPlaetze(.spiele(offeneZuerst: true)) }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Farbe.blueInk)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .background(Farbe.blueSoft, in: Capsule())
                    .buttonStyle(.plain)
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
    @Environment(Sitzung.self) private var sitzung
    let events: Abschnitt<[MitgliedEvent]>
    var vertreten: [VertreteneTermine] = []
    let erneut: Erneut

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            eigene
            // Ohne eigene Veranstaltung steht die Ueberschrift sonst nicht da.
            if !hatEigene && !HomeLogik.vertreteneEvents(vertreten, jetzt: Date()).isEmpty {
                HomeKopf(titel: "Demnächst im Verein")
            }
            // Wofuer ein Kind angemeldet ist; ein Tipp oeffnet die Veranstaltung „Für“ das Kind, ohne den Umschalter.
            // Geschwister an derselben Veranstaltung stehen in einer Zeile ("Kai (Warteliste), Lina"), der Tipp gilt dem ersten.
            ForEach(HomeLogik.vertreteneEvents(vertreten, jetzt: Date())) { v in
                let streifen = HomeLogik.eventStreifen(v.termin)
                VertretenZeile(
                    namen: v.namen,
                    vorname: v.person.vorname,
                    kachel: HomeLogik.datumKachel(beginn: v.termin.beginn),
                    titel: streifen.titel,
                    unter: streifen.datum,
                    label: HomeLogik.vertretenLabel(v),
                    markeUmbrechen: true
                ) {
                    zuVerein(.veranstaltungFuer(v.termin.id, person: v.person.id))
                }
            }
        }
    }

    private var hatEigene: Bool {
        events.fehler != nil || !Veranstaltungen.eventDemnaechst(events.wert ?? [], now: Date()).isEmpty
    }

    @ViewBuilder private var eigene: some View {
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

/// Ein Termin mit Namen (Kind, Geschwister): Datumskachel, Titel, darunter was es ist, rechts die Namen.
private struct VertretenZeile: View {
    /// "Kai" oder "Kai, Lina"
    let namen: String
    /// Zu wem ein Tipp wechselt; nil beim eigenen Termin
    let vorname: String?
    let kachel: (monat: String, tag: String)
    let titel: String
    let unter: String
    let label: String
    /// Passt die Marke nicht neben den Text ("Für Kai (Warteliste), Lina"), steht sie darunter statt gekuerzt.
    var markeUmbrechen = false
    let aktion: () -> Void

    var body: some View {
        Button(action: aktion) {
            Group {
                if markeUmbrechen {
                    ViewThatFits(in: .horizontal) {
                        zeile(markeUnten: false)
                        zeile(markeUnten: true)
                    }
                } else {
                    zeile(markeUnten: false)
                }
            }
            .padding(12)
            .background(Farbe.surf, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Farbe.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityHint(vorname.map { "Wechselt zu \($0)" } ?? "")
        .accessibilityAddTraits(.isButton)
    }

    private func zeile(markeUnten: Bool) -> some View {
        HStack(spacing: 14) {
            VStack(spacing: 0) {
                Text(kachel.monat).font(.caption2.weight(.bold)).foregroundStyle(Farbe.blueInk)
                Text(kachel.tag).font(.title3.weight(.heavy)).monospacedDigit().foregroundStyle(Farbe.ink)
            }
            .frame(width: 50, height: 52)
            .background(Farbe.blueSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(titel).font(.body.weight(.semibold)).foregroundStyle(Farbe.ink).lineLimit(1)
                Text(unter).font(.subheadline).foregroundStyle(Farbe.ink2).lineLimit(1)
                if markeUnten { Pille(text: HomeLogik.fuerText(namen), ton: .blau).padding(.top, 4) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !markeUnten { Pille(text: HomeLogik.fuerText(namen), ton: .blau) }
            ZeilenPfeil()
        }
    }
}
