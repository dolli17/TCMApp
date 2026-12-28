/**
 * Neuigkeiten (app/nachrichten.tsx)
 *
 * Zwei Dinge sind anders als in einer gewoehnlichen Liste: Gelesen markiert
 * wird erst beim Oeffnen dieses Bildschirms, und der ungelesene Zustand
 * bleibt beim ersten Anzeigen sichtbar - erst anzeigen, dann abhaken. Beim
 * Herunterziehen unterbleibt das Abhaken ganz. Der Schalter ändert nur die Hervorhebung.
 */

import SwiftUI

struct NachrichtenBildschirm: View {
    @Environment(Sitzung.self) private var sitzung
    @Environment(\.zuVerein) private var zuVerein
    @Environment(\.kontoRunde) private var runde
    @State private var nachrichten: [Benachrichtigung]?
    @State private var fehler: String?
    @State private var laedt = true
    @State private var aktualisiert = false
    @State private var schonAbgehakt = false
    @State private var ausgeblendet = false
    /// Als Blatt (aus einer Mitteilung geoeffnet): oben ✕ statt Zurueck.
    var schliessen: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            ZurueckKopf(
                titel: "Neuigkeiten",
                symbol: schliessen == nil ? "chevron.left" : "xmark",
                label: schliessen == nil ? "Zurück" : "Schließen",
                aktion: schliessen
            )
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
                        let neu = nachrichten.filter { $0.gelesenAm == nil }.count
                        if neu > 0 {
                            VStack(alignment: .leading, spacing: 0) {
                                Text("\(neu) neu seit dem letzten Besuch")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Farbe.ink)
                                Button(ausgeblendet ? "Markierungen zeigen" : "Markierungen ausblenden") {
                                    ausgeblendet.toggle()
                                }
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Farbe.blueInk)
                                .buttonStyle(.plain)
                                .frame(minHeight: 44)
                            }
                            .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 0, trailing: 20))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        }
                        NachrichtenListe(liste: nachrichten, ausgeblendet: ausgeblendet) { zuVerein(.veranstaltung($0)) }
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
        let daten = Startdaten(sitzung.rpc)
        do {
            let liste = try await daten.benachrichtigungen()
            // Inzwischen abgemeldet: Abgehakt wuerden sonst die Nachrichten des naechsten Kontos.
            guard runde == sitzung.kontoRunde else { return }
            nachrichten = liste
            ausgeblendet = false
            fehler = nil
            if !schonAbgehakt && liste.contains(where: { $0.gelesenAm == nil }) {
                schonAbgehakt = true
                // Ohne Warten: die Liste soll sofort stehen, das Abhaken darf nachlaufen.
                sitzung.imKonto { _ = try? await daten.markiereGelesen() }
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
