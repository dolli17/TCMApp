/**
 * Veranstaltungen (apps/mobile/app/(tabs)/verein/(reiter)/veranstaltungen.tsx)
 *
 * Kommendes nach Monat, darunter ein Schalter fuer Vergangenes. Gruppierung
 * und Texte kommen aus dem Kern (eventMonatsGruppen, eventKartenZeile) -
 * dieselben wie im Web. Eine Karte fuehrt ins Detail; zurueck von dort wird
 * still nachgeladen, etwa nach dem Anmelden.
 */

import SwiftUI

struct VeranstaltungenAnsicht: View {
    @Environment(Sitzung.self) private var sitzung
    @Environment(VereinZustand.self) private var zustand
    @State private var events: [MitgliedEvent]?
    @State private var fehler: String?
    @State private var laedt = true
    @State private var aktualisiert = false
    @State private var vergangen = false

    var body: some View {
        let jetzt = Date()
        // Arbeitsdienste haben ihren eigenen Reiter.
        let liste = (events ?? []).filter { $0.art != "arbeitseinsatz" }
        let gruppen = Veranstaltungen.eventMonatsGruppen(liste, now: jetzt, vergangen: vergangen)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VereinKopf().padding(.bottom, 26)
                if sitzung.ich?.mitglied == false {
                    // Nur Darstellung, die Datenbank prueft es (wie im Web).
                    NurFuerMitglieder(text: NurMitglieder.veranstaltungen)
                } else {
                if let fehler {
                    FehlerZeile(text: fehler, erneut: Erneut(laeuft: aktualisiert) { Task { await laden(.nachladen) } })
                        .padding(.bottom, 16)
                }
                if laedt && events == nil {
                    ProgressView().tint(Farbe.muted).frame(maxWidth: .infinity).padding(.vertical, 24)
                } else if events != nil {
                    if gruppen.isEmpty {
                        GrauFlaeche {
                            Text(vergangen ? "Noch keine vergangenen Veranstaltungen." : "Gerade ist nichts geplant.")
                                .foregroundStyle(Farbe.ink2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    // Wie im Entwurf: der Monat als Titel, darunter die Veranstaltungen offen auf Weiss.
                    ForEach(gruppen, id: \.schluessel) { g in
                        Text(g.titel)
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(Farbe.ink)
                            .padding(.top, 4)
                            .accessibilityAddTraits(.isHeader)
                        ZeilenStapel(daten: g.events) { e in
                            EventZeile(e: e, jetzt: jetzt) { zustand.pfad.append(e.id) }
                        }
                        .padding(.bottom, 18)
                    }
                    Button { vergangen.toggle() } label: {
                        Text(vergangen ? "Kommende Veranstaltungen" : "Vergangene Veranstaltungen")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Farbe.blueInk)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(Farbe.chip, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 6)
                }
                }
            }
            .padding(.horizontal, Entwurf.rand)
            .padding(.bottom, 28)
        }
        .tennisAktualisieren { await laden(.nachladen) }
        .task { await laden(.erstes) }
        // Zurueck aus dem Detail oder auf den Tab: still nachladen.
        .onAppear { if events != nil { Task { await laden(.still) } } }
    }

    private enum Art { case erstes, nachladen, still }

    private func laden(_ art: Art) async {
        if art == .nachladen { aktualisiert = true }
        let d = Vereinsdaten(sitzung.rpc)
        do {
            events = try await d.veranstaltungen()
            fehler = nil
        } catch {
            fehler = Meldung.aus(error).text
        }
        laedt = false
        aktualisiert = false
    }
}
