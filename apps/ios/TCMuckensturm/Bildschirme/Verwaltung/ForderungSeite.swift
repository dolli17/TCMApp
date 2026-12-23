/**
 * Detail einer Forderung in der Verwaltung (TCM-134)
 *
 * forderung_akte: Betrag, Stand, wofuer und der Verlauf (wie im Web,
 * ForderungsTabelle.tsx). Nur bei zahlung_zuruecknehmbar ein Knopf: bei
 * Stand "erlassen" "Erlass zurücknehmen", sonst "Zahlung zurücknehmen". Das
 * Blatt verlangt einen Grund (hoechstens 500 Zeichen). Scheitert es, laedt die
 * Seite neu: Gilt die gezeigte Buchung noch (etwa nur keine Verbindung), bleibt
 * das Blatt mit Fehler und Grund offen, sonst (inzwischen eine neuere Buchung,
 * 23514) schliesst es und die Meldung steht auf der Seite.
 */

import SwiftUI

struct ForderungSeite: View {
    @Environment(Sitzung.self) private var sitzung
    let forderungId: String

    @State private var akte: Abschnitt<ForderungAkte>?
    @State private var laedt = false
    @State private var fehlerMeldung: String?
    /// Zaehlt die Ladevorgaenge: Nur die Antwort des juengsten zaehlt.
    @State private var ladeNr = 0
    /// Das offene Blatt mit der Akte von beim Oeffnen: Ein Nachladen darunter
    /// tauscht weder die Buchung (p_zahlung) noch leert es das Blatt.
    @State private var blatt: RuecknahmeBlatt?
    /// Nach einer Ruecknahme bis zum naechsten angekommenen Laden: Der Knopf
    /// gehoert noch zum alten Stand.
    @State private var wartet = false
    /// Das letzte Nachladen ist gescheitert: Die Akte bleibt zum Lesen stehen,
    /// aber ohne Knopf "zurücknehmen" aus dem alten Stand (wie im Web); an
    /// seiner Stelle der Fehler mit "Noch einmal".
    @State private var nachladeFehler: String?
    @State private var meldung: String?

    var body: some View {
        VStack(spacing: 0) {
            ZurueckKopf(titel: "Forderung")
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    switch akte {
                    case nil:
                        ProgressView().tint(Farbe.muted).frame(maxWidth: .infinity).padding(.vertical, 40)
                    case let .fehler(f):
                        FehlerZeile(text: f, erneut: Erneut(laeuft: laedt) { Task { await laden() } })
                    case let .wert(a):
                        inhalt(a)
                    }
                }
                .padding(.horizontal, Entwurf.rand)
                .padding(.top, 4)
                .padding(.bottom, 32)
            }
            .tennisAktualisieren { await laden() }
        }
        .entwurfSeite()
        .navigationBarBackButtonHidden(true)
        .bestaetigung($meldung)
        .bestaetigung($fehlerMeldung, ok: false)
        .task { await laden() }
        .sheet(item: $blatt) { b in
            ZuruecknehmenBlatt(akte: b.akte, knopf: b.knopf) { fehler in
                guard let fehler else {
                    blatt = nil
                    fehlerMeldung = nil
                    meldung = MitgliederLogik.zuruecknehmenErfolg(b.akte.zeile.stand)
                    wartet = true
                    Task { await laden() }
                    return true
                }
                // Still: Den Fehler zeigt das Blatt, oder er kommt gleich als Meldung.
                await laden(still: true)
                if MitgliederLogik.gleicheBuchung(b.akte, akte?.wert) { return false }
                blatt = nil
                meldung = nil
                fehlerMeldung = fehler
                return true
            }
        }
    }

    @ViewBuilder private func inhalt(_ a: ForderungAkte) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Pille(text: MitgliederLogik.standText(a.zeile.stand), ton: MitgliederLogik.standTon(a.zeile.stand))
            Text(Geld.formatCents(a.zeile.betragCent))
                .font(.system(size: 34, weight: .heavy))
                .monospacedDigit()
                .foregroundStyle(Farbe.ink)
                .accessibilityAddTraits(.isHeader)
            Text([a.zeile.bezeichnung, a.person].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.subheadline).foregroundStyle(Farbe.ink2)
            Text("Fällig ab \(KontoLogik.tagDatum(a.zeile.faelligAb))").font(.subheadline).foregroundStyle(Farbe.ink2)
        }
        .padding(.horizontal, 4)

        if let f = nachladeFehler {
            FehlerZeile(text: f, erneut: Erneut(laeuft: laedt) { Task { await laden() } })
        } else if let knopf = MitgliederLogik.zuruecknehmenKnopf(a) {
            KartenKnopf(text: knopf) { blatt = RuecknahmeBlatt(akte: a, knopf: knopf) }
                .disabled(wartet)
        }

        VStack(alignment: .leading, spacing: 10) {
            KleinKopf(titel: "Verlauf")
            Karte {
                ForEach(Array(a.verlauf.enumerated()), id: \.offset) { i, v in
                    if i > 0 { Trenner(einzug: 36) }
                    VerlaufZeileAnsicht(zeile: MitgliederLogik.verlaufZeile(v))
                }
                if a.verlauf.isEmpty { TextZeile(titel: "Noch kein Verlauf") }
            }
        }
    }

    /// `still`: ein Fehler beim Nachladen meldet sich nicht (aus dem Blatt heraus).
    private func laden(still: Bool = false) async {
        ladeNr += 1
        let nr = ladeNr
        laedt = true
        let d = Mitgliederdaten(sitzung.rpc)
        let id = forderungId
        let neu = await Abschnitt.aus { try await d.forderungAkte(id) }
        // Abgebrochen oder ueberholt: nichts aendern. Ein Fehler beim Nachladen
        // verdraengt nicht, was schon da ist, meldet sich aber.
        guard nr == ladeNr, !Task.isCancelled else { return }
        laedt = false
        wartet = false
        nachladeFehler = akte?.wert != nil ? neu.fehler : nil
        if neu.wert != nil || akte?.wert == nil {
            akte = neu
        } else if !still {
            meldung = nil
            fehlerMeldung = neu.fehler
        }
    }
}

private struct RuecknahmeBlatt: Identifiable {
    let akte: ForderungAkte
    let knopf: String
    var id: String { akte.zeile.id }
}

/// Eine Zeile im Verlauf: farbiger Punkt, fett was geschah, grau wann und wie.
private struct VerlaufZeileAnsicht: View {
    let zeile: MitgliederLogik.VerlaufZeile

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Circle()
                .fill(farbe)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(zeile.titel).font(.system(size: 16, weight: .semibold)).foregroundStyle(Farbe.ink)
                if !zeile.text.isEmpty {
                    Text(zeile.text).font(.system(size: 14)).foregroundStyle(Farbe.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    private var farbe: Color {
        switch zeile.ton {
        case .gruen: Farbe.green
        case .rot: Farbe.red
        case .grau: Farbe.muted
        }
    }
}

/// Blatt "Zahlung zurücknehmen" bzw. "Erlass zurücknehmen": Grund ist Pflicht.
private struct ZuruecknehmenBlatt: View {
    @Environment(Sitzung.self) private var sitzung
    let akte: ForderungAkte
    let knopf: String
    /// Bekommt nil bei Erfolg, sonst die Meldung der Datenbank; sagt, ob das Blatt zugeht.
    let fertig: (String?) async -> Bool

    @State private var grund = ""
    @State private var laeuft = false
    @State private var fehler: String?

    var body: some View {
        VerwaltungsBlatt(
            kicker: akte.zeile.bezeichnung, titel: knopf, knopf: knopf,
            gesperrt: !MitgliederLogik.grundGueltig(grund), geaendert: !grund.isEmpty, laeuft: laeuft,
            fehler: fehler, aktion: absenden
        ) {
            AbschnittKopf(titel: "Grund")
            MehrzeilenFeld(label: "Grund", text: $grund, zeilen: 3...8)
                .onChange(of: grund) { _, neu in
                    let g = MitgliederLogik.gekuerzt(neu, auf: MitgliederLogik.grundGrenze)
                    if g != neu { grund = g }
                }
            Text("\(MitgliederLogik.zeichen(grund)) / \(MitgliederLogik.grundGrenze)")
                .font(.caption).foregroundStyle(Farbe.ink2).frame(maxWidth: .infinity, alignment: .trailing)
            BlattSatz(text: MitgliederLogik.zuruecknehmenSatz(akte.zeile.art))
        }
    }

    private func absenden() {
        guard !laeuft, MitgliederLogik.grundGueltig(grund) else { return }
        laeuft = true
        fehler = nil
        let d = Mitgliederdaten(sitzung.rpc)
        let (id, zahlung, g) = (akte.zeile.id, akte.ruecknehmbareZahlungId, grund.trimmingCharacters(in: .whitespacesAndNewlines))
        Task {
            let f = await d.zahlungZuruecknehmen(forderung: id, zahlung: zahlung, grund: g)
            let zu = await fertig(f)
            laeuft = false
            if !zu { fehler = f }
        }
    }
}
