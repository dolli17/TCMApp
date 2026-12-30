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
    @State private var z: VeranstaltungZustand
    @State private var abmeldeFrage = false
    @State private var kalender = false
    /// Nach "Hinzufügen" im Kalenderblatt: der Knopf zeigt kurz einen gruenen Haken.
    @State private var imKalender = false
    @Environment(\.accessibilityReduceMotion) private var ruhig

    init(id: String) { _z = State(initialValue: VeranstaltungZustand(id: id)) }

    var body: some View {
        let (jetzt, gezeigt) = (z.jetzt, z.gezeigt)
        VStack(spacing: 0) {
            // Wie im Entwurf: rund zurueck, rechts rund Kalender und Teilen.
            ZurueckKopf {
                if let e = gezeigt?.event {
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
            // Unten fest: Preis und "Anmelden", angemeldet "Anmeldung ändern" und "Abmelden".
            VorgangSeite(
                vorgang: z.abmelden, fussBleibt: true,
                fuss: gezeigt.flatMap { hatFuss($0.event, jetzt: jetzt) ? fuss($0.event, jetzt: jetzt) : nil }
            ) {
                VStack(alignment: .leading, spacing: 0) {
                    // Etwa aus einem geteilten Link.
                    let keinMitglied = sitzung.ich?.mitglied == false
                    if keinMitglied {
                        NurFuerMitglieder(text: NurMitglieder.veranstaltungen)
                    } else if let fehler = z.fehler {
                        FehlerZeile(text: fehler, erneut: Erneut(laeuft: z.aktualisiert) { z.ladeNeu(sitzung) })
                            .padding(.bottom, 16)
                    }
                    if keinMitglied {
                        EmptyView()
                    } else if z.laedt && gezeigt == nil {
                        ProgressView().tint(Farbe.muted).frame(maxWidth: .infinity).padding(.vertical, 40)
                    } else if let d = gezeigt {
                        inhalt(d, jetzt: jetzt)
                    } else if z.fehler == nil {
                        GrauFlaeche {
                            Text("Diese Veranstaltung gibt es nicht (mehr).").foregroundStyle(Farbe.ink2).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 16)
            }
            .tennisAktualisieren { await z.laden(sitzung, nachladen: true) }
        }
        .entwurfSeite()
        .toolbar(.hidden, for: .tabBar)
        .navigationBarBackButtonHidden(true)
        .navigationTitle(gezeigt?.event.titel ?? "")
        .sheet(isPresented: $z.karte, onDismiss: { z.karteZu(sitzung) }) {
            if let e = z.gezeigt?.event { AnmeldeKarte(e: e, ungewiss: z.ungewiss) { z.sende($0, $1, sitzung, jetzt: jetzt) } }
        }
        .sheet(isPresented: $kalender) {
            if let e = z.gezeigt?.event {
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
        .task { await z.laden(sitzung) }
        .onChange(of: phase) { _, neu in if neu == .active { z.wiederDa(sitzung) } }
        #if DEBUG
        // Fuer Bildschirmfotos per simctl (README): `-TCMAnmeldeKarte` oeffnet die Karte nach dem Laden.
        .task(id: z.gezeigt == nil) {
            if z.gezeigt != nil, ProcessInfo.processInfo.arguments.contains("-TCMAnmeldeKarte") {
                try? await Task.sleep(for: .milliseconds(400))
                z.karte = true
            }
        }
        #endif
    }

    // MARK: - Fussleiste

    private func hatFuss(_ e: MitgliedEvent, jetzt: Date) -> Bool {
        Veranstaltungen.eventAenderbar(e, now: jetzt) || Veranstaltungen.eventAbmeldbar(e, now: jetzt)
            || Veranstaltungen.eventAnmeldbar(e, now: jetzt)
    }

    @ViewBuilder private func fuss(_ e: MitgliedEvent, jetzt: Date) -> some View {
        if VereinLogik.dabei(e) {
            HStack(spacing: 12) {
                if Veranstaltungen.eventAenderbar(e, now: jetzt) {
                    Button(action: z.oeffneKarte) {
                        Text("Anmeldung ändern").font(.system(size: 17, weight: .semibold)).foregroundStyle(Farbe.blueInk)
                            .lineLimit(1).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(Farbe.blueSoft, in: Capsule())
                    }
                    .buttonStyle(.eintauchend(auf: Farbe.blueSoft))
                    // Auch bis der Grund daneben gelesen ist: Sonst bliebe er nach der Aenderung stehen.
                    .disabled(z.gesperrt || z.abmelden.knopfZu)
                }
                if Veranstaltungen.eventAbmeldbar(e, now: jetzt) {
                    // Steht der Grund schon laenger da, ist der Anmeldeschluss inzwischen vielleicht vorbei.
                    let gefragt = abmeldeFrage ? Date() : jetzt
                    VorgangKnopf(
                        titel: "Abmelden", vorne: Farbe.redInk, hinten: Farbe.red.opacity(0.1), getoent: true,
                        gesperrt: z.gesperrt && !z.abmelden.gesperrt, federt: false,
                        wieNebenan: (.system(size: 17, weight: .semibold), 52), vorgang: z.abmelden
                    ) { abmeldeFrage = true }
                    // Die Schrift waechst wie nebenan nicht mit, also auch der Haken nicht.
                    .dynamicTypeSize(.large)
                    // Am Knopf: Unter iOS 26 erscheint die Rueckfrage dort, wo der Modifier haengt.
                    .confirmationDialog(
                        VereinLogik.abmeldenFrage(e, now: gefragt), isPresented: $abmeldeFrage, titleVisibility: .visible
                    ) {
                        Button(Veranstaltungen.eventAbmeldenKnopf(e, now: gefragt), role: .destructive) {
                            z.sende(z.abmelden, Anmeldung(.ab), sitzung, jetzt: jetzt)
                        }
                        Button("Abbrechen", role: .cancel) {}
                    }
                }
            }
        } else {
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
                Button(action: z.oeffneKarte) {
                    Text(VereinLogik.anmeldenText(warteliste: Veranstaltungen.eventNurWarteliste(e, begleitpersonen: 0)))
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Farbe.onBrand)
                        .padding(.horizontal, 30)
                        .frame(minHeight: 52)
                        .background(Farbe.blue, in: Capsule())
                }
                .buttonStyle(.eintauchend(auf: Farbe.blue))
                .disabled(z.gesperrt)
            }
        }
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
        .animation(ruhig ? nil : .easeOut(duration: z.nachgerueckt ? 0.30 : 0.25), value: e.meinStand)

        if let meldung = z.meldung {
            // Warteliste statt Zusage: Ein gruener Haken saehe nach dem aus, was gerade nicht geklappt hat.
            let wartet = meldung.ok && e.meinStand == "wartend"
            Label(meldung.meldung, systemImage: wartet ? "hourglass" : meldung.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.subheadline)
                .foregroundStyle(wartet ? Farbe.ink2 : meldung.ok ? Farbe.greenInk : Farbe.redInk)
                .padding(.top, 14)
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
                    // Nach einer eigenen Aenderung fehlt die Zahl, bis neu geladen ist.
                    zeile("square.grid.2x2", e.personen == nil ? "…" : VereinLogik.platzText(e))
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
 * und zeigt den Grund am Knopf; klappt es, wird er zum Haken, und sie schliesst.
 */
struct AnmeldeKarte: View {
    @Environment(\.dismiss) private var schliessen
    let e: MitgliedEvent
    /// Dann laesst sich auch speichern, was schon dasteht (`VeranstaltungZustand.ungewiss`).
    let ungewiss: Bool
    let senden: (Vorgang, Anmeldung) -> Void

    @State private var begleitung = 0
    @State private var bemerkung = ""
    /// Was man in diesem Blatt selbst eingegeben hat, auch wenn es wieder ist wie davor.
    @State private var angefasst = (begleitung: false, bemerkung: false)
    @State private var vorgang = Vorgang()
    @State private var verwerfen = false

    static let maxBegleitung = 20

    /// Die Anmeldung, wie sie dasteht, sonst eine leere.
    private var bisher: Anmeldung { Anmeldung(aus: e) }
    private var eingabe: Anmeldung { Anmeldung(bisher.art, begleitpersonen: begleitung, bemerkung: bemerkung) }
    private var geaendert: Bool { eingabe != bisher }

    var body: some View {
        let arbeitsdienst = e.art == "arbeitseinsatz"
        let art = bisher.art
        // Wie im Entwurf: Kicker, gross der Titel, rund ✕; "Wer kommt", die Bemerkung, unten der grosse Knopf.
        VorgangSeite(vorgang: vorgang, fuss: GrossKnopf(
            titel: art == .neu ? Veranstaltungen.eventAnmeldenKnopf(e, begleitpersonen: begleitung) : "Änderung speichern",
            gesperrt: art == .aendern && !geaendert && !ungewiss, vorgang: vorgang
        ) { senden(vorgang, eingabe) }) {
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
                        // Schon abgeschickt: Zu verwerfen gibt es dann nichts mehr.
                        geaendert && !vorgang.gesperrt ? (verwerfen = true) : schliesse()
                    }
                    .verwerfenFragen($verwerfen, vorgang: vorgang, verwerfen: schliesse)
                }
                .padding(.bottom, 24)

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
                            knopf("minus", "Eine Begleitperson weniger", aus: begleitung <= 0) { waehle(begleitung - 1) }
                            Text("\(begleitung)")
                                .font(.system(size: 17, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(Farbe.blueInk)
                                .frame(minWidth: 20)
                                .accessibilityLabel("\(begleitung) \(begleitung == 1 ? "Begleitperson" : "Begleitpersonen")")
                            knopf("plus", "Eine Begleitperson mehr", aus: begleitung >= Self.maxBegleitung) { waehle(begleitung + 1) }
                        }
                        .frame(height: 40)
                        .overlay(Capsule().strokeBorder(begleitung > 0 ? Farbe.blue : Farbe.line2, lineWidth: begleitung > 0 ? 2 : 1))
                    }
                    .padding(.vertical, 16)
                    .eingabenStehen(vorgang.gesperrt)
                    .sensoryFeedback(.selection, trigger: begleitung)
                }
                if art == .neu && Veranstaltungen.eventNurWarteliste(e, begleitpersonen: begleitung) {
                    Text(VereinLogik.wartelisteVorab(begleitpersonen: begleitung))
                        .font(.subheadline)
                        .foregroundStyle(Farbe.ink2)
                        .padding(.top, 4)
                }

                RahmenFeld(
                    label: "Bemerkung (freiwillig)", text: Binding(get: { bemerkung }, set: { schreibe($0) }), stil: .grau, zeilen: 1...4,
                    hinweis: arbeitsdienst ? "z. B. komme erst um 10 Uhr" : "z. B. vegetarisch"
                )
                .eingabenStehen(vorgang.gesperrt)
                .padding(.top, 22)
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
            .padding(.bottom, 8)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Farbe.bg.ignoresSafeArea())
        .tint(Farbe.blue)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(geaendert && !vorgang.gesperrt)
        .onAppear { (begleitung, bemerkung) = (bisher.begleitpersonen, bisher.bemerkung) }
        // Ein Versuch von davor kam an: Von da an aendert die Karte diese Anmeldung, und was man nicht angefasst hat, zeigt,
        // was jetzt gilt. Bleibt nichts zu aendern, ist man fertig.
        .onChange(of: bisher) { alt, neu in
            let text = angefasst.bemerkung ? bemerkung : neu.bemerkung
            let jetzt = Anmeldung(neu.art, begleitpersonen: angefasst.begleitung ? begleitung : neu.begleitpersonen, bemerkung: text)
            if alt.art == .neu, jetzt == neu, vorgang.phase == .ruhe, vorgang.fehler == nil { return schliessen() }
            (begleitung, bemerkung) = (jetzt.begleitpersonen, text)
        }
    }

    private func schliesse() {
        schliessen()
        vorgang.verlassen()
    }

    /// Nur, was man selbst eingibt, erledigt den Grund am Knopf.
    private func waehle(_ neu: Int) {
        (begleitung, angefasst.begleitung) = (neu, true)
        vorgang.eingabeGeaendert()
    }

    private func schreibe(_ neu: String) {
        guard neu != bemerkung else { return }
        (bemerkung, angefasst.bemerkung) = (neu, true)
        vorgang.eingabeGeaendert()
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
