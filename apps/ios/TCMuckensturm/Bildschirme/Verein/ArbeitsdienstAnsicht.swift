/**
 * Arbeitsdienst, der dritte Reiter von "Verein"
 *
 * Oben der eigene Stand des Jahres (mein_arbeitsdienst) mit Balken, darunter die
 * kommenden Einsaetze - Veranstaltungen der Art "arbeitseinsatz" mit den
 * Stunden, die es dafuer gibt -, ganz unten was schon gutgeschrieben ist
 * (Gutschriften aus mein_arbeitsdienst). Ein Einsatz fuehrt ins Detail der Veranstaltung,
 * dort meldet man sich an. Aus dem Konto fuehrt die Zeile "Arbeitsdienst"
 * hierher.
 *
 * Jede Quelle laedt fuer sich: schlaegt eine fehl, steht dort der Fehler.
 *
 * Einsaetze sehen nur Mitglieder. Wer keines (mehr) ist, liest das hier; Stand
 * und geleistete Stunden bleiben sichtbar, wenn es welche gibt (wie im Web).
 */

import SwiftUI

private struct ArbeitsdienstInhalt: Sendable {
    let stand: Abschnitt<Arbeitsdienst?>
    let einsaetze: Abschnitt<[MitgliedEvent]>
    let eintraege: Abschnitt<[ArbeitsdienstEintrag]>
}

struct ArbeitsdienstAnsicht: View {
    @Environment(Sitzung.self) private var sitzung
    @Environment(VereinZustand.self) private var zustand
    @Environment(\.accessibilityReduceMotion) private var ruhig
    @State private var inhalt: ArbeitsdienstInhalt?
    @State private var aktualisiert = false
    @State private var vergangen = false

    var body: some View {
        let jetzt = Date()
        let erneut = Erneut(laeuft: aktualisiert) { Task { await laden(.nachladen) } }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VereinKopf().padding(.bottom, 22)
                let mitglied = sitzung.ich?.mitglied != false
                if !mitglied {
                    NurFuerMitglieder(text: NurMitglieder.arbeitsdienst).padding(.bottom, 26)
                }
                if let d = inhalt {
                    let geplant = ArbeitsdienstLogik.geplanteStunden(
                        d.einsaetze.wert ?? [], jahr: ArbeitsdienstLogik.jahr(jetzt), jetzt: jetzt
                    )
                    let mitStand = mitglied || ArbeitsdienstLogik.hatStand(d.stand, eintraege: d.eintraege)
                    if mitStand { stand(d.stand, geplant: geplant, erneut: erneut).padding(.bottom, 26) }
                    if mitglied { einsaetze(d.einsaetze, jetzt: jetzt, erneut: erneut).padding(.bottom, 26) }
                    if mitStand { eintraege(d.eintraege, erneut: erneut) }
                } else {
                    ProgressView().tint(Farbe.muted).frame(maxWidth: .infinity).padding(.vertical, 24)
                }
            }
            .padding(.horizontal, Entwurf.rand)
            .padding(.bottom, 28)
        }
        .tennisAktualisieren { await laden(.nachladen) }
        .task { await laden(.erstes) }
        // Zurueck aus dem Detail, etwa nach dem Anmelden: still nachladen.
        .onAppear { if inhalt != nil { Task { await laden(.still) } } }
    }

    // MARK: - Stand

    @ViewBuilder private func stand(_ stand: Abschnitt<Arbeitsdienst?>, geplant: Double, erneut: Erneut) -> some View {
        if let f = stand.fehler {
            VStack(alignment: .leading, spacing: 10) {
                KleinKopf(titel: "Dein Stand")
                FehlerZeile(text: f, erneut: erneut)
            }
        } else if let d = stand.wert ?? nil {
            let z = d.stand
            let text = Arbeitsstunden.arbeitsdienstText(z)
            let erledigt = z.soll > 0 && z.fehlend == 0
            let soll = z.soll > 0 ? " von \(Veranstaltungen.stundenText(z.soll))" : ""
            VStack(alignment: .leading, spacing: 10) {
                Vereinsbild(motiv: erledigt ? .danke : .arbeit, format: 4)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(.bottom, 4)
                Text("Dein Stand \(d.jahr.map(String.init) ?? "")")
                    .font(.footnote.weight(.bold))
                    .tracking(0.8)
                    .textCase(.uppercase)
                    .foregroundStyle(Farbe.ink2)
                Text("\(Veranstaltungen.stundenText(z.ist))\(soll) h bestätigt")
                    .font(.title3.bold()).monospacedDigit().foregroundStyle(Farbe.ink)
                    .accessibilityLabel("\(Veranstaltungen.stundenText(z.ist))\(soll) Stunden bestätigt")
                if z.soll > 0 {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Farbe.blueSoft)
                            Capsule().fill(erledigt ? Farbe.green : Farbe.blue)
                                .frame(width: geo.size.width * CGFloat(max(0, KontoLogik.dienstAnteil(d))))
                                .animation(ruhig ? nil : .easeOut(duration: 0.35), value: z.ist)
                        }
                    }
                    .frame(height: 10)
                    .accessibilityHidden(true)
                }
                if text.fall == .fehlt {
                    Text("\(Veranstaltungen.stundenText(z.fehlend)) h \(z.fehlend == 1 ? "fehlt" : "fehlen")")
                        .font(.body.weight(.semibold)).foregroundStyle(Farbe.ink)
                    if z.betragCent > 0 {
                        Text("Möglicher Ersatzbetrag \(Geld.formatCents(z.betragCent))").foregroundStyle(Farbe.ink2)
                    }
                } else if text.fall == .erfuellt {
                    Label("Erledigt", systemImage: "checkmark.circle.fill")
                        .font(.body.weight(.semibold)).foregroundStyle(Farbe.greenInk)
                } else {
                    Text(text.satz).foregroundStyle(Farbe.ink2)
                }
                if geplant > 0 {
                    Text("\(Veranstaltungen.stundenText(geplant)) h geplant · noch nicht bestätigt")
                        .font(.subheadline).foregroundStyle(Farbe.ink2)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 22)
            .frame(maxWidth: .infinity)
            .background(Farbe.surf, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Farbe.line, lineWidth: 1))
        }
    }

    // MARK: - Einsaetze

    @ViewBuilder private func einsaetze(_ einsaetze: Abschnitt<[MitgliedEvent]>, jetzt: Date, erneut: Erneut) -> some View {
        let gruppen = Veranstaltungen.eventMonatsGruppen(einsaetze.wert ?? [], now: jetzt, vergangen: vergangen)
        let alle = gruppen.flatMap(\.events)
        AbschnittKopf(titel: vergangen ? "Vergangene Einsätze" : "Kommende Einsätze").padding(.bottom, 4)
        if let f = einsaetze.fehler {
            FehlerZeile(text: f, erneut: erneut)
        } else if alle.isEmpty {
            GrauFlaeche {
                Text(vergangen ? "Noch keine vergangenen Einsätze." : "Gerade ist kein Arbeitsdienst geplant.")
                    .foregroundStyle(Farbe.ink2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            ZeilenStapel(daten: alle) { e in
                EventZeile(e: e, jetzt: jetzt, arbeitsdienst: true) { zustand.pfad.append(e.id) }
            }
        }
        Button { vergangen.toggle() } label: {
            Text(vergangen ? "Kommende Einsätze" : "Vergangene Einsätze")
                .font(.body.weight(.semibold))
                .foregroundStyle(Farbe.blueInk)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Farbe.chip, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .padding(.top, 12)
    }

    // MARK: - Gutschriften

    @ViewBuilder private func eintraege(_ eintraege: Abschnitt<[ArbeitsdienstEintrag]>, erneut: Erneut) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            AbschnittKopf(titel: "Geleistet \(ArbeitsdienstLogik.jahr(Date()))")
            if let f = eintraege.fehler {
                FehlerZeile(text: f, erneut: erneut)
            } else if let liste = eintraege.wert, liste.isEmpty {
                GrauFlaeche {
                    Text("Noch keine Stunden eingetragen.").foregroundStyle(Farbe.ink2).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            ZeilenStapel(daten: eintraege.wert ?? [], einzug: 46) { e in
                HStack(spacing: 14) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Farbe.greenInk)
                        .frame(width: 32, height: 32)
                        .background(Farbe.green.opacity(0.14), in: Circle())
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ArbeitsdienstLogik.titel(e)).font(.body.weight(.semibold)).foregroundStyle(Farbe.ink)
                        Text(ArbeitsdienstLogik.zeile(e)).font(.subheadline).foregroundStyle(Farbe.ink2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(ArbeitsdienstLogik.stunden(e))
                        .font(.body.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(Farbe.ink)
                }
                .padding(.vertical, 12)
                .accessibilityElement(children: .combine)
            }
        }
    }

    // MARK: - Laden

    private enum Art { case erstes, nachladen, still }

    private func laden(_ art: Art) async {
        if art == .nachladen { aktualisiert = true }
        let d = Vereinsdaten(sitzung.rpc)
        let jahr = ArbeitsdienstLogik.jahr(Date())
        let (stand, einsaetze, eintraege) = await gleichzeitig(
            { await Abschnitt.von { try await d.arbeitsdienst() } },
            { await Abschnitt.von { try await d.veranstaltungen().filter { $0.art == "arbeitseinsatz" } } },
            { await Abschnitt.von { try await d.arbeitsdienstEintraege(jahr: jahr) } }
        )
        inhalt = ArbeitsdienstInhalt(stand: stand, einsaetze: einsaetze, eintraege: eintraege)
        aktualisiert = false
    }
}

enum ArbeitsdienstLogik {
    /// Das laufende Jahr in Berliner Zeit.
    static func jahr(_ jetzt: Date) -> Int {
        Int(Zeit.berlinDay(jetzt).prefix(4)) ?? 0
    }

    /// Ohne Mitgliedschaft: Gibt es in diesem Jahr Stunden oder ein Soll zu zeigen? Ein Ladefehler bleibt sichtbar.
    static func hatStand(_ stand: Abschnitt<Arbeitsdienst?>, eintraege: Abschnitt<[ArbeitsdienstEintrag]>) -> Bool {
        guard let dienst = stand.wert, let liste = eintraege.wert else { return true }
        return !liste.isEmpty || (dienst?.soll ?? 0) > 0 || dienst?.abgerechnet == true
    }

    static func geplanteStunden(_ termine: [MitgliedEvent], jahr: Int, jetzt: Date) -> Double {
        termine.reduce(0.0) { summe, e in
            guard e.art == "arbeitseinsatz", e.stand == "veroeffentlicht", e.meinStand == "angemeldet",
                  let beginn = Zeit.datum(e.beginn), beginn > jetzt, Self.jahr(beginn) == jahr else { return summe }
            return summe + (e.stunden ?? 0)
        }
    }

    /// "15.03." - der Tag des Eintrags (meine_arbeitsstunden kennt keine Bestaetigung mehr).
    static func zeile(_ e: ArbeitsdienstEintrag) -> String {
        guard let tag = e.tag else { return "" }
        let teile = tag.prefix(10).split(separator: "-")
        return teile.count == 3 ? "\(teile[2]).\(teile[1])." : tag
    }

    /// Titel eines Eintrags; ohne Beschreibung "Arbeitsdienst".
    static func titel(_ e: ArbeitsdienstEintrag) -> String {
        Platzplan.nichtLeer(e.beschreibung) ?? "Arbeitsdienst"
    }

    /// "4 h" - Stunden sind ganze Zahlen (Entscheidung vom 10.12.2026).
    static func stunden(_ e: ArbeitsdienstEintrag) -> String {
        "\(e.stundenText) h"
    }
}
