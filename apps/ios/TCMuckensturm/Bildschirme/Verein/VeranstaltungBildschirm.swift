/**
 * Eine Veranstaltung (apps/mobile/app/(tabs)/verein/veranstaltung/[id].tsx)
 *
 * Gestaltet wie Apples App Einladungen: oben gross Titel und Datum, darunter
 * "Zum Kalender" und "Teilen", dann die Eckdaten als Zeilen mit Symbolen,
 * die Beschreibung und der eigene Stand. Angemeldet wird ueber den Knopf
 * unten; er oeffnet die Anmeldekarte (AnmeldeKarte) mit ✕ und ✓. Wer schon
 * dabei ist, sieht oben gelb seinen Stand ("deins"), kann die Anmeldung
 * aendern oder sich ueber ein Action Sheet abmelden.
 *
 * Ob es klappt, entscheiden die RPCs; die Knoepfe zeigen nur, was gerade
 * geht. Der Betrag kommt aus der eigenen Forderung (meine_forderung_* in
 * veranstaltungen_fuer_mich) - so steht hier dasselbe wie im Konto.
 */

import EventKit
import EventKitUI
import SwiftUI

struct VeranstaltungBildschirm: View {
    @Environment(Sitzung.self) private var sitzung
    @Environment(\.scenePhase) private var phase
    let id: String
    @State private var detail: VeranstaltungDetail?
    @State private var nachgerueckt = false
    @State private var anfrage = 0
    @State private var fehler: String?
    @State private var laedt = true
    @State private var aktualisiert = false
    @State private var meldung: Ergebnis?
    /// Die Anmeldekarte: neu anmelden oder die bestehende Anmeldung aendern.
    @State private var karte: AnmeldeKarte.Art?
    @State private var abmeldeFrage = false
    @State private var laeuft = false
    @State private var kalender = false
    /// Nach "Hinzufügen" im Kalenderblatt: der Knopf zeigt kurz einen gruenen Haken.
    @State private var imKalender = false
    @Environment(\.accessibilityReduceMotion) private var ruhig

    var body: some View {
        let jetzt = Date()
        VStack(spacing: 0) {
            // Wie im Entwurf: rund zurueck, rechts rund Kalender und Teilen.
            ZurueckKopf {
                if let e = detail?.event {
                    HStack(spacing: 8) {
                        ZStack {
                            if imKalender {
                                ZStack {
                                    Circle().fill(Farbe.green)
                                    ZeichnenderHaken(farbe: .white, groesse: 20, strich: 2.8)
                                }
                                .frame(width: 40, height: 40)
                                .transition(.scale(scale: 0.6).combined(with: .opacity))
                                .accessibilityElement()
                                .accessibilityLabel("Im Kalender eingetragen")
                            } else {
                                RunderKnopf(symbol: "calendar", label: "Zum Kalender") { kalender = true }
                                    .transition(.opacity)
                            }
                        }
                        .overlay(alignment: .bottomTrailing) {
                            if imKalender { KurzPille(text: "Im Kalender eingetragen").offset(x: 48, y: 46) }
                        }
                        .animation(ruhig ? nil : .easeOut(duration: 0.22), value: imKalender)
                        .sensoryFeedback(.success, trigger: imKalender) { _, neu in neu }
                        ShareLink(item: VereinLogik.teilenText(e)) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(Farbe.ink)
                                .frame(width: 40, height: 40)
                                .background(Farbe.chip, in: Circle())
                        }
                        .buttonStyle(.eintauchend(auf: Farbe.chip, klein: true, haptik: false))
                        .accessibilityLabel("Teilen")
                    }
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    // Etwa aus einem geteilten Link.
                    let keinMitglied = sitzung.ich?.mitglied == false
                    if keinMitglied {
                        NurFuerMitglieder(text: NurMitglieder.veranstaltungen)
                    } else if let fehler {
                        FehlerZeile(text: fehler, erneut: Erneut(laeuft: aktualisiert) { Task { await laden(nachladen: true) } })
                            .padding(.bottom, 16)
                    }
                    if keinMitglied {
                        EmptyView()
                    } else if laedt && detail == nil {
                        ProgressView().tint(Farbe.muted).frame(maxWidth: .infinity).padding(.vertical, 40)
                    } else if let d = detail {
                        inhalt(d, jetzt: jetzt)
                    } else if fehler == nil {
                        GrauFlaeche {
                            Text("Diese Veranstaltung gibt es nicht (mehr).").foregroundStyle(Farbe.ink2).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .tennisAktualisieren { await laden(nachladen: true) }
        }
        .entwurfSeite()
        .toolbar(.hidden, for: .tabBar)
        .navigationBarBackButtonHidden(true)
        .navigationTitle(detail?.event.titel ?? "")
        // Unten fest: Preis und "Anmelden", angemeldet "Anmeldung ändern" und "Abmelden".
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let e = detail?.event { fuss(e, jetzt: jetzt) }
        }
        .sheet(item: $karte) { art in
            if let e = detail?.event {
                AnmeldeKarte(e: e, art: art) { r in
                    meldung = r
                    Task { await laden(nachladen: false) }
                }
            }
        }
        .sheet(isPresented: $kalender) {
            if let e = detail?.event {
                KalenderBlatt(e: e) {
                    // Erst wenn das Blatt zu ist: Haken und Pille, nach drei Sekunden wieder der Kalender.
                    Task {
                        try? await Task.sleep(for: .milliseconds(450))
                        imKalender = true
                        try? await Task.sleep(for: .seconds(3))
                        imKalender = false
                    }
                }
                .ignoresSafeArea()
            }
        }
        .sensoryFeedback(trigger: meldung) { _, neu in
            guard let neu else { return nil }
            return neu.ok ? .success : .error
        }
        .task { await laden(nachladen: false) }
        .onChange(of: phase) { _, neu in
            guard neu == .active, detail?.event.meinStand == "wartend", detail?.event.stand != "abgesagt",
                  !aktualisiert, !laeuft, karte == nil else { return }
            Task { await laden(nachladen: true) }
        }
        #if DEBUG
        // Fuer Bildschirmfotos per simctl (README): `-TCMAnmeldeKarte` oeffnet die Karte nach dem Laden.
        .task(id: detail == nil) {
            if detail != nil, ProcessInfo.processInfo.arguments.contains("-TCMAnmeldeKarte") {
                try? await Task.sleep(for: .milliseconds(400))
                karte = VereinLogik.dabei(detail!.event) ? .aendern : .neu
            }
        }
        #endif
    }

    // MARK: - Fussleiste

    @ViewBuilder private func fuss(_ e: MitgliedEvent, jetzt: Date) -> some View {
        let dabei = VereinLogik.dabei(e)
        let aendern = dabei && Veranstaltungen.eventAenderbar(e, now: jetzt)
        let abmelden = dabei && Veranstaltungen.eventAbmeldbar(e, now: jetzt)
        if dabei && (aendern || abmelden) {
            leiste {
                HStack(spacing: 12) {
                    if aendern {
                        Button { meldung = nil; karte = .aendern } label: {
                            Text("Anmeldung ändern").font(.system(size: 17, weight: .semibold)).foregroundStyle(Farbe.blueInk)
                                .lineLimit(1).minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity, minHeight: 52)
                                .background(Farbe.blueSoft, in: Capsule())
                        }
                        .buttonStyle(.eintauchend(auf: Farbe.blueSoft))
                    }
                    if abmelden {
                        Button { abmeldeFrage = true } label: {
                            Group {
                                if laeuft { ProgressView() } else { Text("Abmelden").font(.system(size: 17, weight: .semibold)) }
                            }
                            .foregroundStyle(Farbe.redInk)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(Farbe.red.opacity(0.1), in: Capsule())
                        }
                        .buttonStyle(.eintauchend(auf: Farbe.red.opacity(0.1)))
                        .disabled(laeuft)
                        // Am Knopf: Unter iOS 26 erscheint die Rueckfrage dort, wo der Modifier haengt.
                        .confirmationDialog(
                            VereinLogik.abmeldenFrage(e, now: jetzt), isPresented: $abmeldeFrage, titleVisibility: .visible
                        ) {
                            Button(Veranstaltungen.eventAbmeldenKnopf(e, now: jetzt), role: .destructive) { self.abmelden(e.id) }
                            Button("Abbrechen", role: .cancel) {}
                        }
                    }
                }
            }
        } else if !dabei, Veranstaltungen.eventAnmeldbar(e, now: jetzt) {
            leiste {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(VereinLogik.fussTitel(e))
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(Farbe.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        if e.mitAnmeldung == true {
                            Text("Anmeldeschluss \(Veranstaltungen.eventTagKurz(Veranstaltungen.eventSchluss(e)))")
                                .font(.footnote)
                                .foregroundStyle(Farbe.ink2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    Button { meldung = nil; karte = .neu } label: {
                        Text(VereinLogik.anmeldenText(warteliste: Veranstaltungen.eventNurWarteliste(e, begleitpersonen: 0)))
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(Farbe.onBrand)
                            .padding(.horizontal, 30)
                            .frame(minHeight: 52)
                            .background(Farbe.blue, in: Capsule())
                    }
                    .buttonStyle(.eintauchend(auf: Farbe.blue))
                }
            }
        }
    }

    private func leiste<Inhalt: View>(@ViewBuilder _ inhalt: () -> Inhalt) -> some View {
        inhalt()
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity)
            .background(Farbe.bg)
            .overlay(alignment: .top) { Rectangle().fill(Farbe.line).frame(height: 1) }
    }

    // MARK: - Inhalt

    @ViewBuilder private func inhalt(_ d: VeranstaltungDetail, jetzt: Date) -> some View {
        let e = d.event
        let dabei = VereinLogik.dabei(e)
        let abgesagt = e.stand == "abgesagt"
        Kopf(e: e, jetzt: jetzt).padding(.bottom, 16)
        if !abgesagt {
            Vereinsbild(motiv: .veranstaltung(e), format: 3.2, licht: !Veranstaltungen.eventVorbei(e, now: jetzt))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.bottom, 16)
        }

        VStack(alignment: .leading, spacing: 0) {
            if abgesagt {
                StatusKarte(symbol: "xmark", titel: "Diese Veranstaltung ist abgesagt.", art: .rot)
            } else if dabei {
                meinStand(d, jetzt: jetzt).id(e.meinStand).transition(.opacity)
            } else if e.mitAnmeldung != true {
                StatusKarte(symbol: "checkmark", titel: "Ohne Anmeldung – komm einfach vorbei.", art: .blau)
            }
        }
        .animation(ruhig ? nil : .easeOut(duration: nachgerueckt ? 0.30 : 0.25), value: e.meinStand)

        if let meldung {
            Label(meldung.meldung, systemImage: meldung.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.subheadline)
                .foregroundStyle(meldung.ok ? Farbe.greenInk : Farbe.redInk)
                .padding(.top, 14)
                .onAppear { UIAccessibility.post(notification: .announcement, argument: meldung.meldung) }
        }

        Eckdaten(e: e, jetzt: jetzt).padding(.top, 14)

        if let text = Platzplan.nichtLeer(e.beschreibung) {
            AbschnittKopf(titel: "Beschreibung").padding(.top, 26).padding(.bottom, 8)
            Text(text)
                .font(.system(size: 17))
                .foregroundStyle(Farbe.ink)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        }

        if !abgesagt && !dabei && e.mitAnmeldung == true && !Veranstaltungen.eventAnmeldbar(e, now: jetzt) {
            GrauFlaeche {
                Text(VereinLogik.nichtsZuTun(e, now: jetzt)).foregroundStyle(Farbe.ink2).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 22)
        } else if Veranstaltungen.eventAnmeldbar(e, now: jetzt), let gebuehr = Veranstaltungen.eventGebuehrHinweis(e) {
            Text(gebuehr).font(.footnote).foregroundStyle(Farbe.ink2).padding(.top, 22)
        }
    }

    // MARK: - Der eigene Stand

    private func meinStand(_ d: VeranstaltungDetail, jetzt: Date) -> some View {
        let e = d.event
        let wartet = e.meinStand == "wartend"
        var zeilen = [Veranstaltungen.eventPersonenText(e.meineBegleitpersonen ?? 0)]
        if wartet {
            zeilen.append(Veranstaltungen.eventSchlussVorbei(e, now: jetzt)
                ? "Der Anmeldeschluss ist vorbei. Du bist nicht nachgerückt."
                : Veranstaltungen.eventWartelisteText(platz: d.wartePlatz, laenge: e.warteliste ?? 0))
        } else if let gebuehr = VereinLogik.meineGebuehr(e) {
            zeilen.append(gebuehr)
        }
        if let b = Platzplan.nichtLeer(e.meineBemerkung) { zeilen.append("Bemerkung: \(b)") }
        return StatusKarte(
            symbol: wartet ? "hourglass" : "checkmark",
            titel: VereinLogik.angemeldetText(wartet: wartet),
            zeilen: zeilen,
            art: wartet ? .grau : .gold
        )
    }

    // MARK: - Handlungen

    private func abmelden(_ id: String) {
        let daten = Vereinsdaten(sitzung.rpc)
        Task {
            laeuft = true
            let r = await daten.meldeAb(id)
            laeuft = false
            meldung = r
            if r.ok { await laden(nachladen: false) }
        }
    }

    private func laden(nachladen: Bool) async {
        // Beim Zurückkehren kann die Anfrage mit einer Änderung im Blatt zusammenfallen.
        anfrage += 1
        let nummer = anfrage
        if nachladen { aktualisiert = true }
        do {
            let neu = try await Vereinsdaten(sitzung.rpc).veranstaltung(id)
            guard nummer == anfrage else { return }
            nachgerueckt = detail?.event.meinStand == "wartend" && neu?.event.meinStand == "angemeldet"
            detail = neu
            fehler = nil
            if nachgerueckt {
                meldung = nil
                UIAccessibility.post(notification: .announcement, argument: VereinLogik.angemeldetText(wartet: false))
            }
        } catch {
            guard nummer == anfrage else { return }
            fehler = Meldung.aus(error).text
        }
        laedt = false
        aktualisiert = false
    }
}

// MARK: - Kopf

/// Wie im Entwurf: mittig die Datumskachel, darunter gross der Titel und klein die Art; abgesagt mit rotem Kicker.
private struct Kopf: View {
    let e: MitgliedEvent
    let jetzt: Date

    var body: some View {
        let abgesagt = e.stand == "abgesagt"
        let k = Veranstaltungen.eventDatumKachel(e.beginn)
        VStack(alignment: .center, spacing: 6) {
            VStack(spacing: 0) {
                Text(k.monat.uppercased()).font(.system(size: 14, weight: .bold))
                Text(k.tag).font(.system(size: 36, weight: .heavy)).monospacedDigit()
            }
            .foregroundStyle(abgesagt ? Farbe.muted : Farbe.blueInk)
            .frame(width: 76, height: 80)
            .background(abgesagt ? Farbe.chip : Farbe.blueSoft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .accessibilityHidden(true)
            .padding(.bottom, 12)
            if abgesagt {
                Text("Abgesagt")
                    .font(.footnote.weight(.bold))
                    .tracking(0.8)
                    .textCase(.uppercase)
                    .foregroundStyle(Farbe.redInk)
            } else if Veranstaltungen.eventVorbei(e, now: jetzt) {
                Text("Vorbei")
                    .font(.footnote.weight(.bold))
                    .tracking(0.8)
                    .textCase(.uppercase)
                    .foregroundStyle(Farbe.ink2)
            }
            Text(e.titel ?? "")
                .font(.system(size: 32, weight: .heavy))
                .tracking(-0.6)
                .foregroundStyle(Farbe.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(Veranstaltungen.artLabel[e.art ?? ""] ?? "Veranstaltung")
                .font(.system(size: 16))
                .foregroundStyle(Farbe.ink2)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }
}

/// Die Karte zum eigenen Stand: gelb "deins", rot abgesagt, hellblau ohne Anmeldung, grau Warteliste.
private struct StatusKarte: View {
    enum Art { case gold, rot, blau, grau }
    let symbol: String
    let titel: String
    var zeilen: [String] = []
    let art: Art

    var body: some View {
        let (grund, rand, kreis, tinte, text): (Color, Color?, Color, Color, Color) = switch art {
        case .gold: (Farbe.goldSoft, Farbe.goldLine, Farbe.gold, Farbe.onGold, Farbe.goldInk)
        case .rot: (Farbe.red.opacity(0.1), nil, Farbe.red, Farbe.onBrand, Farbe.redInk)
        case .blau: (Farbe.blueSoft, nil, .clear, Farbe.blueInk, Farbe.blueInk)
        case .grau: (Farbe.blueSoft, Farbe.blue.opacity(0.3), Farbe.blue, Farbe.onBrand, Farbe.blueInk)
        }
        HStack(alignment: zeilen.isEmpty ? .center : .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: art == .blau ? 15 : 15, weight: .bold))
                .foregroundStyle(tinte)
                .frame(width: art == .blau ? 20 : 34, height: art == .blau ? 20 : 34)
                .background(kreis, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(titel)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(art == .blau ? Farbe.blueInk : Farbe.ink)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(zeilen, id: \.self) { z in
                    Text(z).font(.subheadline).foregroundStyle(text).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background(grund, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            if let rand { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(rand, lineWidth: 1.5) }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Eckdaten

/// Die Eckdaten wie im Entwurf: Symbol, Text und grau der Zusatz, darunter eine feine Linie.
private struct Eckdaten: View {
    let e: MitgliedEvent
    let jetzt: Date

    var body: some View {
        let abgesagt = e.stand == "abgesagt"
        let zeit = VereinLogik.tagUndUhr(e)
        VStack(alignment: .leading, spacing: 0) {
            zeile("clock", zeit.tag, zusatz: zeit.uhr, durch: abgesagt)
            if let ort = Platzplan.nichtLeer(e.ort) {
                trenner
                let url = URL(string: "maps://?q=\(ort.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")")
                HStack(alignment: .top, spacing: 14) {
                    symbol("mappin")
                    VStack(alignment: .leading, spacing: 3) {
                        Text(ort).font(.system(size: 18)).foregroundStyle(Farbe.ink).strikethrough(abgesagt)
                        if let url, !abgesagt {
                            Link(destination: url) {
                                Text("In Karten öffnen").font(.system(size: 15, weight: .semibold)).foregroundStyle(Farbe.blueInk)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 14)
            }
            if let fee = e.gebuehrCent, fee != 0 {
                trenner
                zeile("eurosign", "\(Geld.formatCents(fee)) pro Person", zusatz: VereinLogik.preisHinweis(e, now: jetzt))
            }
            if e.art == "arbeitseinsatz", let h = e.stunden {
                trenner
                zeile(
                    "wrench.adjustable", "\(Veranstaltungen.stundenText(h)) Stunden Arbeitsdienst",
                    zusatz: "Werden gutgeschrieben, sobald der Vorstand deine Teilnahme bestätigt."
                )
            }
            if e.mitAnmeldung == true {
                trenner
                zeile(
                    "hourglass", "Anmeldeschluss \(VereinLogik.tagLang(Veranstaltungen.eventSchluss(e)))",
                    zusatz: !abgesagt && (e.gebuehrCent ?? 0) != 0 && e.meinStand == "angemeldet" ? "Wer sich danach abmeldet, zahlt trotzdem." : nil
                )
                if !abgesagt {
                    trenner
                    zeile("square.grid.2x2", VereinLogik.platzText(e))
                }
            }
        }
    }

    private var trenner: some View {
        Rectangle().fill(Farbe.line).frame(height: 1).padding(.leading, 38)
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 18))
            .foregroundStyle(Farbe.ink2)
            .frame(width: 24)
            .padding(.top, 2)
            .accessibilityHidden(true)
    }

    private func zeile(_ s: String, _ titel: String, zusatz: String? = nil, durch: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 14) {
            symbol(s)
            VStack(alignment: .leading, spacing: 3) {
                Text(titel).font(.system(size: 18)).foregroundStyle(Farbe.ink).strikethrough(durch).fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.numericText())
                if let zusatz {
                    Text(zusatz).font(.system(size: 15)).foregroundStyle(Farbe.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Die Anmeldekarte

/**
 * Anmelden oder die Anmeldung aendern - eine Karte wie die Buchungskarte:
 * ✕ links schliesst, ✓ rechts schickt ab. Begleitpersonen als Kapsel
 * "− n +", die Bemerkung als Feld. Schlaegt es fehl, bleibt die Karte offen
 * und zeigt den Grund; klappt es, schliesst sie und die Seite zeigt die Meldung.
 */
struct AnmeldeKarte: View {
    enum Art: String, Identifiable {
        case neu, aendern
        var id: String { rawValue }
    }

    @Environment(Sitzung.self) private var sitzung
    @Environment(\.dismiss) private var schliessen
    @Environment(\.accessibilityReduceMotion) private var ruhig
    let e: MitgliedEvent
    let art: Art
    let fertig: (Ergebnis) -> Void

    @State private var begleitung = 0
    @State private var bemerkung = ""
    @State private var fehler: String?
    @State private var laeuft = false
    @State private var erledigt: Erledigt?
    @State private var verwerfen = false
    @FocusState private var feld: Bool

    static let maxBegleitung = 20

    private var geaendert: Bool {
        art == .neu
            ? begleitung != 0 || !bemerkung.isEmpty
            : begleitung != (e.meineBegleitpersonen ?? 0) || bemerkung != (e.meineBemerkung ?? "")
    }

    var body: some View {
        let arbeitsdienst = e.art == "arbeitseinsatz"
        // Wie im Entwurf: Kicker, gross der Titel, rund ✕; "Wer kommt", die Bemerkung, unten der grosse Knopf.
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(art == .aendern ? "Anmeldung ändern" : arbeitsdienst ? "Für den Arbeitsdienst anmelden" : "Anmelden")
                                .font(.footnote.weight(.bold))
                                .tracking(0.6)
                                .textCase(.uppercase)
                                .foregroundStyle(Farbe.blueInk)
                            Text(e.titel ?? "")
                                .font(.system(size: 30, weight: .heavy))
                                .tracking(-0.6)
                                .foregroundStyle(Farbe.ink)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityAddTraits(.isHeader)
                            Text(Veranstaltungen.eventZeitText(beginn: e.beginn, ende: e.ende))
                                .font(.system(size: 16))
                                .foregroundStyle(Farbe.ink2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        RunderKnopf(symbol: "xmark", label: "Schließen", groesse: 36, farbe: Farbe.ink2) {
                            geaendert ? (verwerfen = true) : schliessen()
                        }
                        .confirmationDialog("Änderungen verwerfen?", isPresented: $verwerfen, titleVisibility: .visible) {
                            Button("Verwerfen", role: .destructive) { schliessen() }
                            Button("Weiter bearbeiten", role: .cancel) {}
                        }
                    }
                    .padding(.bottom, 24)

                    if let fehler {
                        Label(fehler, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(Farbe.redInk)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Farbe.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .padding(.bottom, 16)
                    }

                    AbschnittKopf(titel: "Wer kommt").padding(.bottom, 6)
                    PersonZeile(text: "Du", zusatz: "meldest dich an")
                    if e.begleitpersonenErlaubt == true {
                        Rectangle().fill(Farbe.line).frame(height: 1)
                        HStack(spacing: 14) {
                            Image(systemName: "person.2")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Farbe.blueInk)
                                .frame(width: 44, height: 44)
                                .background(Farbe.blueSoft, in: Circle())
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Begleitpersonen").font(.system(size: 18, weight: .semibold)).foregroundStyle(Farbe.ink)
                                Text(VereinLogik.begleitHinweis(e)).font(.subheadline).foregroundStyle(Farbe.ink2)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            HStack(spacing: 0) {
                                knopf("minus", "Eine Begleitperson weniger", aus: begleitung <= 0) { begleitung -= 1 }
                                Text("\(begleitung)")
                                    .font(.system(size: 17, weight: .bold))
                                    .monospacedDigit()
                                    .foregroundStyle(Farbe.blueInk)
                                    .frame(minWidth: 20)
                                    .accessibilityLabel("\(begleitung) \(begleitung == 1 ? "Begleitperson" : "Begleitpersonen")")
                                knopf("plus", "Eine Begleitperson mehr", aus: begleitung >= Self.maxBegleitung) { begleitung += 1 }
                            }
                            .frame(height: 40)
                            .overlay(Capsule().strokeBorder(begleitung > 0 ? Farbe.blue : Farbe.line2, lineWidth: begleitung > 0 ? 2 : 1))
                        }
                        .padding(.vertical, 16)
                        .sensoryFeedback(.selection, trigger: begleitung)
                    }
                    if art == .neu && Veranstaltungen.eventNurWarteliste(e, begleitpersonen: begleitung) {
                        Text(VereinLogik.wartelisteVorab(begleitpersonen: begleitung))
                            .font(.subheadline)
                            .foregroundStyle(Farbe.ink2)
                            .padding(.top, 4)
                    }

                    AbschnittKopf(titel: "Bemerkung (freiwillig)").padding(.top, 22).padding(.bottom, 10)
                    TextField(
                        "", text: $bemerkung,
                        prompt: Text(arbeitsdienst ? "z. B. komme erst um 10 Uhr" : "z. B. vegetarisch").foregroundStyle(Farbe.muted),
                        axis: .vertical
                    )
                    .lineLimit(1...4)
                    .focused($feld)
                    .font(.system(size: 17))
                    .foregroundStyle(Farbe.ink)
                    .accessibilityLabel("Bemerkung")
                    .padding(.horizontal, 14)
                    .frame(minHeight: 48)
                    .background(Farbe.chip, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .id("bemerkung")
                    .onChange(of: bemerkung) { _, neu in
                        if neu.count > 500 { bemerkung = String(neu.prefix(500)) }
                    }

                    if let fee = e.gebuehrCent, fee != 0 {
                        let summe = Geld.formatCents(Veranstaltungen.eventGebuehrCents(fee, begleitpersonen: begleitung))
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("\(begleitung + 1) \(begleitung == 0 ? "Person" : "Personen") × \(Geld.formatCents(fee))")
                                    .font(.system(size: 16))
                                Spacer()
                                Text(summe).font(.system(size: 17, weight: .bold)).monospacedDigit()
                            }
                            .foregroundStyle(Farbe.ink)
                            if let hinweis = Veranstaltungen.eventGebuehrHinweis(e, begleitpersonen: begleitung) {
                                Text(hinweis).font(.footnote).foregroundStyle(Farbe.ink2).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(16)
                        .background(Farbe.chip, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .accessibilityElement(children: .combine)
                        .padding(.top, 22)
                    } else if arbeitsdienst, let h = e.stunden, h > 0 {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: "wrench.adjustable").foregroundStyle(Farbe.blueInk).accessibilityHidden(true)
                            (Text("+\(Veranstaltungen.stundenText(h)) Stunden").bold()
                                + Text(" für dich, sobald der Termin vorbei ist und du dabei warst."))
                                .font(.system(size: 15))
                                .foregroundStyle(Farbe.blueInk)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Farbe.blueSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .padding(.top, 22)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 28)
                .padding(.bottom, 20)
            }
            .scrollDismissesKeyboard(.interactively)
            .aktivesFeldZeigen(feld ? "bemerkung" : nil)
            VStack {
                GrossKnopf(
                    titel: art == .neu ? Veranstaltungen.eventAnmeldenKnopf(e, begleitpersonen: begleitung) : "Änderung speichern",
                    laeuft: laeuft,
                    gesperrt: art == .aendern && !geaendert,
                    erledigt: erledigt,
                    aktion: absenden
                )
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .overlay(alignment: .top) { Rectangle().fill(Farbe.line).frame(height: 1) }
        }
        .background(Farbe.bg.ignoresSafeArea())
        .tint(Farbe.blue)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(geaendert || laeuft || erledigt != nil)
        .onAppear {
            if art == .aendern {
                begleitung = e.meineBegleitpersonen ?? 0
                bemerkung = e.meineBemerkung ?? ""
            }
        }
    }

    private func knopf(_ symbol: String, _ label: String, aus: Bool, aktion: @escaping () -> Void) -> some View {
        Button(action: aktion) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(aus ? Farbe.line2 : Farbe.blueInk)
                .frame(width: 38, height: 40)
        }
        // Die Zahl gibt schon selbst einen Impuls (begleitung).
        .buttonStyle(.eintauchend(auf: nil, klein: true, haptik: false, gesperrtBlass: false))
        .disabled(aus)
        .accessibilityLabel(label)
    }

    private func absenden() {
        let daten = Vereinsdaten(sitzung.rpc)
        let (b, text, id) = (begleitung, bemerkung, e.id)
        feld = false
        Task {
            laeuft = true
            let (r, warteliste) = art == .neu
                ? await daten.meldeAn(id, begleitpersonen: b, bemerkung: text)
                : (await daten.aendereAnmeldung(id, begleitpersonen: b, bemerkung: text), false)
            laeuft = false
            if r.ok {
                // Die Antwort entscheidet zwischen Zusage und Warteliste.
                erledigt = art == .aendern ? Erledigt(text: "Gespeichert")
                    : warteliste ? Erledigt(text: "Auf der Warteliste", stil: .warteliste)
                    : Erledigt(text: "Angemeldet", stil: .gelb)
                if !ruhig { try? await Task.sleep(for: .milliseconds(250)) }
                fertig(r)
                schliessen()
            } else {
                fehler = r.meldung
            }
        }
    }
}

/// "Du · meldest dich an" mit Initialen-Kreis in Gelb ("deins").
private struct PersonZeile: View {
    let text: String
    let zusatz: String

    var body: some View {
        // Gelb heisst "deins": der eigene Kreis mit "Du".
        HStack(spacing: 14) {
            Text("Du")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Farbe.goldInk)
                .frame(width: 44, height: 44)
                .background(Farbe.goldSoft, in: Circle())
                .overlay(Circle().strokeBorder(Farbe.gold, lineWidth: 2))
                .accessibilityHidden(true)
            Text(text).font(.system(size: 18, weight: .semibold)).foregroundStyle(Farbe.ink)
            Spacer()
            Text(zusatz).font(.subheadline).foregroundStyle(Farbe.ink2)
        }
        .padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Kalender

/// Apples Fenster "Neues Ereignis", vorausgefuellt. Braucht keinen Kalenderzugriff:
/// das Fenster laeuft ausserhalb der App, gespeichert wird erst, wenn man "Hinzufügen" tippt.
private struct KalenderBlatt: UIViewControllerRepresentable {
    let e: MitgliedEvent
    /// Nur nach "Hinzufügen", nicht nach "Abbrechen".
    let gesichert: @MainActor () -> Void

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let store = EKEventStore()
        let ereignis = EKEvent(eventStore: store)
        ereignis.title = e.titel
        ereignis.location = e.ort
        ereignis.notes = e.beschreibung
        let beginn = Zeit.datum(e.beginn) ?? Date()
        ereignis.startDate = beginn
        ereignis.endDate = e.ende.flatMap(Zeit.datum) ?? beginn.addingTimeInterval(2 * 3600)
        let vc = EKEventEditViewController()
        vc.eventStore = store
        vc.event = ereignis
        vc.editViewDelegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: EKEventEditViewController, context: Context) {}

    func makeCoordinator() -> Koordinator { Koordinator(gesichert: gesichert) }

    final class Koordinator: NSObject, EKEventEditViewDelegate {
        let gesichert: @MainActor () -> Void
        init(gesichert: @escaping @MainActor () -> Void) { self.gesichert = gesichert }

        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
            controller.dismiss(animated: true)
            let g = gesichert
            if action == .saved { MainActor.assumeIsolated { g() } }
        }
    }
}
