/**
 * Arbeitsdienst, der dritte Reiter von "Verein"
 *
 * Oben der eigene Stand des Jahres (my_work_duty) mit Balken, darunter die
 * kommenden Einsaetze - Veranstaltungen der Art "arbeitsdienst" mit den
 * Stunden, die es dafuer gibt -, ganz unten was schon gutgeschrieben ist
 * (my_work_duty_entries). Ein Einsatz fuehrt ins Detail der Veranstaltung,
 * dort meldet man sich an. Aus dem Konto fuehrt die Zeile "Arbeitsdienst"
 * hierher.
 *
 * Jede Quelle laedt fuer sich: schlaegt eine fehl, steht dort der Fehler.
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
    @State private var inhalt: ArbeitsdienstInhalt?
    @State private var aktualisiert = false
    @State private var vergangen = false

    var body: some View {
        let jetzt = Date()
        let erneut = Erneut(laeuft: aktualisiert) { Task { await laden(.nachladen) } }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VereinKopf().padding(.bottom, 22)
                if let d = inhalt {
                    stand(d.stand, erneut: erneut).padding(.bottom, 26)
                    einsaetze(d.einsaetze, jetzt: jetzt, erneut: erneut)
                    eintraege(d.eintraege, erneut: erneut).padding(.top, 26)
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

    @ViewBuilder private func stand(_ stand: Abschnitt<Arbeitsdienst?>, erneut: Erneut) -> some View {
        if let f = stand.fehler {
            VStack(alignment: .leading, spacing: 10) {
                KleinKopf(titel: "Dein Stand")
                FehlerZeile(text: f, erneut: erneut)
            }
        } else if let d = stand.wert ?? nil {
            let soll = d.requiredHours ?? 0
            let ist = d.completedHours ?? 0
            // Wie im Entwurf: Karte mit Ring, in der Mitte "4 / 10 h", darunter der Satz.
            VStack(spacing: 14) {
                Text("Dein Stand \(d.year.map(String.init) ?? "")")
                    .font(.footnote.weight(.bold))
                    .tracking(0.8)
                    .textCase(.uppercase)
                    .foregroundStyle(Farbe.ink2)
                ZStack {
                    Circle()
                        .trim(from: 0, to: 0.58)
                        .stroke(Farbe.blueSoft, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                        .rotationEffect(.degrees(165.6))
                    Circle()
                        .trim(from: 0, to: 0.58 * (soll > 0 ? KontoLogik.dienstAnteil(d) : 0))
                        .stroke(soll > 0 && ist >= soll ? Farbe.green : Farbe.blue, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                        .rotationEffect(.degrees(165.6))
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(HomeLogik.jsZahl(ist))
                            .font(.system(size: 46, weight: .heavy))
                            .monospacedDigit()
                            .foregroundStyle(Farbe.ink)
                        if soll > 0 {
                            Text("/ \(HomeLogik.jsZahl(soll)) h")
                                .font(.system(size: 22, weight: .bold))
                                .foregroundStyle(Farbe.ink2)
                        } else {
                            Text("h").font(.system(size: 22, weight: .bold)).foregroundStyle(Farbe.ink2)
                        }
                    }
                    .offset(y: 14)
                }
                .frame(width: 180, height: 180)
                .padding(.bottom, -62)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Arbeitsdienst")
                .accessibilityValue("\(HomeLogik.jsZahl(ist)) von \(HomeLogik.jsZahl(soll)) Stunden geleistet")
                if soll > 0 && ist >= soll {
                    Label("Erledigt", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Farbe.greenInk)
                }
                Text(KontoLogik.dienstText(d))
                    .font(.system(size: 16))
                    .foregroundStyle(Farbe.ink2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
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
                    Image(systemName: e.bestaetigt == true ? "checkmark" : "clock")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(e.bestaetigt == true ? Farbe.greenInk : Farbe.ink2)
                        .frame(width: 32, height: 32)
                        .background(e.bestaetigt == true ? Farbe.green.opacity(0.14) : Farbe.chip, in: Circle())
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Platzplan.nichtLeer(e.description) ?? "Arbeitsdienst").font(.body.weight(.semibold)).foregroundStyle(Farbe.ink)
                        Text(ArbeitsdienstLogik.zeile(e)).font(.subheadline).foregroundStyle(Farbe.ink2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text("\(Veranstaltungen.stundenText(e.hours ?? 0)) h")
                        .font(.body.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(e.bestaetigt == true ? Farbe.ink : Farbe.muted)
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
        let d = Vereinsdaten(client: sitzung.client)
        let jahr = ArbeitsdienstLogik.jahr(Date())
        async let stand = Abschnitt.von { try await d.arbeitsdienst() }
        async let einsaetze = Abschnitt.von { try await d.veranstaltungen().filter { $0.kind == "arbeitsdienst" } }
        async let eintraege = Abschnitt.von { try await d.arbeitsdienstEintraege(jahr: jahr) }
        inhalt = await ArbeitsdienstInhalt(stand: stand, einsaetze: einsaetze, eintraege: eintraege)
        aktualisiert = false
    }
}

enum ArbeitsdienstLogik {
    /// Das laufende Jahr in Berliner Zeit.
    static func jahr(_ jetzt: Date) -> Int {
        Int(Zeit.berlinDay(jetzt).prefix(4)) ?? 0
    }

    /// "15.03. · bestätigt von Uwe Engel" bzw. "15.03. · noch nicht bestätigt"
    static func zeile(_ e: ArbeitsdienstEintrag) -> String {
        let datum = e.workedOn.map { tag -> String in
            let teile = tag.split(separator: "-")
            return teile.count == 3 ? "\(teile[2]).\(teile[1])." : tag
        }
        let stand = e.bestaetigt == true
            ? (Platzplan.nichtLeer(e.erfasstVon).map { "bestätigt von \($0)" } ?? "bestätigt")
            : "noch nicht bestätigt"
        return [datum, stand].compactMap { $0 }.joined(separator: " · ")
    }
}
