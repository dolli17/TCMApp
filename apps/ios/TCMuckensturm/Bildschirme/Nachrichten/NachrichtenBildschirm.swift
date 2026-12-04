/**
 * Neuigkeiten (app/nachrichten.tsx)
 *
 * Zwei Dinge sind anders als in einer gewoehnlichen Liste: Gelesen markiert
 * wird erst beim Oeffnen dieses Bildschirms, und der ungelesene Zustand
 * bleibt beim ersten Anzeigen sichtbar - erst anzeigen, dann abhaken. Beim
 * Herunterziehen unterbleibt das Abhaken ganz. "Alle als gelesen" nimmt die
 * Hervorhebung weg.
 */

import SwiftUI

struct NachrichtenBildschirm: View {
    @Environment(Sitzung.self) private var sitzung
    @Environment(\.zuVerein) private var zuVerein
    @State private var nachrichten: [Benachrichtigung]?
    @State private var fehler: String?
    @State private var laedt = true
    @State private var aktualisiert = false
    @State private var schonAbgehakt = false
    @State private var alleGesehen = false
    /// Als Blatt (aus einer Mitteilung geoeffnet): oben ✕ statt Zurueck.
    var schliessen: (() -> Void)?

    var body: some View {
        let aktiv = !laedt && HomeLogik.zeigeAlleGelesen(nachrichten, alleGesehen: alleGesehen)
        VStack(spacing: 0) {
            // Kopf wie im Entwurf: rund zurueck, mittig der Titel, rechts blau "Alle als gelesen" (grau, wenn nichts neu ist).
            ZurueckKopf(
                titel: "Neuigkeiten",
                symbol: schliessen == nil ? "chevron.left" : "xmark",
                label: schliessen == nil ? "Zurück" : "Schließen",
                aktion: schliessen
            ) {
                Button("Alle als gelesen") { alleGesehen = true }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(aktiv ? Farbe.blueInk : Farbe.line2)
                    .disabled(!aktiv)
                    .buttonStyle(.plain)
            }
            List {
                if laedt {
                    NachrichtenLaedt()
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                } else {
                    if let fehler {
                        FehlerZeile(text: fehler, erneut: Erneut(laeuft: aktualisiert) { Task { await laden(nachladen: true) } })
                            .listRowInsets(EdgeInsets(top: 18, leading: 16, bottom: 0, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                    if let nachrichten {
                        NachrichtenListe(liste: nachrichten, alleGesehen: alleGesehen) { zuVerein(.veranstaltung($0)) }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .tennisAktualisieren { await laden(nachladen: true) }
        }
        .tint(Farbe.blue)
        .navigationTitle("Neuigkeiten")
        .entwurfSeite()
        .task { await laden(nachladen: false) }
    }

    private func laden(nachladen: Bool) async {
        if nachladen { aktualisiert = true }
        defer {
            laedt = false
            aktualisiert = false
        }
        let daten = Startdaten(client: sitzung.client)
        do {
            let liste = try await daten.benachrichtigungen()
            nachrichten = liste
            fehler = nil
            if !schonAbgehakt && liste.contains(where: { $0.readAt == nil }) {
                schonAbgehakt = true
                // Ohne Warten: die Liste soll sofort stehen, das Abhaken darf nachlaufen.
                Task { try? await daten.markiereGelesen() }
            }
        } catch {
            fehler = Meldung.aus(error).text
        }
    }
}

/// Ladezustand wie im Entwurf: graue Kreise und Balken in der Form der Zeilen.
private struct NachrichtenLaedt: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            RoundedRectangle(cornerRadius: 4).fill(Farbe.chip).frame(width: 60, height: 12)
                .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 6)
            ForEach(0..<5, id: \.self) { _ in
                HStack(alignment: .top, spacing: 14) {
                    Circle().fill(Farbe.chip).frame(width: 42, height: 42)
                    GeometryReader { g in
                        VStack(alignment: .leading, spacing: 8) {
                            RoundedRectangle(cornerRadius: 6).fill(Farbe.chip).frame(width: g.size.width * 0.6, height: 16)
                            RoundedRectangle(cornerRadius: 6).fill(Farbe.chip).frame(width: g.size.width * 0.9, height: 14)
                            RoundedRectangle(cornerRadius: 6).fill(Farbe.chip).frame(width: g.size.width * 0.7, height: 14)
                        }
                    }
                    .frame(height: 56)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Wird geladen")
    }
}
