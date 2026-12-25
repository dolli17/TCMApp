/**
 * Beitragsarten und Anteil im Eintrittsjahr (TCM-134)
 *
 * Die aktiven Arten aus beitragsarten_uebersicht (Jahr in Berlin) mit
 * Jahrespreis und Verwaltung.staffelText. Ein Tipp oeffnet das Blatt "Anteil
 * im Eintrittsjahr": Zeilen von Monat, bis Monat, Anteil in %. Vor dem
 * Speichern prueft Verwaltung.staffelFehler (Golden File) dieselben Regeln
 * wie beitragsstaffel_setzen.
 */

import SwiftUI

struct BeitragsartenSeite: View {
    @Environment(Sitzung.self) private var sitzung
    @State private var arten: Abschnitt<[Beitragsart]>?
    @State private var laedt = false
    @State private var fehlerMeldung: String?
    /// Zaehlt die Ladevorgaenge: Nur die Antwort des juengsten zaehlt.
    @State private var ladeNr = 0
    @State private var blatt: Beitragsart?
    @State private var meldung: String?
    /// Nach dem Speichern bis zum naechsten gelungenen Laden: Die Liste zeigt noch
    /// den alten Stand, ein neues Blatt wuerde ihn ueber den gespeicherten schreiben.
    @State private var veraltet = false
    /// Der Fehler, solange die Liste veraltet ist; mit "Noch einmal", damit die Sperre einen Grund hat.
    @State private var nachladeFehler: String?

    var body: some View {
        VStack(spacing: 0) {
            ZurueckKopf(titel: "Beitragsarten")
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch arten {
                    case nil:
                        ProgressView().tint(Farbe.muted).frame(maxWidth: .infinity).padding(.vertical, 40)
                    case let .fehler(f):
                        FehlerZeile(text: f, erneut: Erneut(laeuft: laedt) { Task { await laden() } })
                    case let .wert(liste):
                        if liste.isEmpty {
                            LeerKarte(symbol: "eurosign.circle", titel: "Keine aktiven Beitragsarten.")
                        } else {
                            if veraltet, let f = nachladeFehler {
                                FehlerZeile(text: f, erneut: Erneut(laeuft: laedt) { Task { await laden() } })
                            }
                            KleinKopf(titel: "Aktiv", zusatz: "\(liste.count)")
                            Karte {
                                ForEach(Array(liste.enumerated()), id: \.element.id) { i, a in
                                    if i > 0 { Trenner() }
                                    Button { blatt = a } label: {
                                        TextZeile(
                                            titel: a.name ?? "",
                                            unterzeile: MitgliederLogik.preisText(a.preisCent),
                                            zweiteZeile: Verwaltung.staffelText(a.staffel),
                                            pfeil: true
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(veraltet)
                                    .opacity(veraltet ? 0.45 : 1)
                                    .accessibilityHint("Öffnet Anteil im Eintrittsjahr")
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, Entwurf.rand)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .tennisAktualisieren { await laden() }
        }
        .entwurfSeite()
        .navigationBarBackButtonHidden(true)
        .bestaetigung($meldung)
        .bestaetigung($fehlerMeldung, ok: false)
        .task { await laden() }
        .sheet(item: $blatt) { a in
            StaffelBlatt(art: a, fertig: {
                blatt = nil
                veraltet = true
                fehlerMeldung = nil
                meldung = "Anteil im Eintrittsjahr gespeichert."
                Task { await laden() }
            }) { _ in
                // Die Antwort kann nach dem Speichern verloren sein: sperren und still
                // neu laden. Das Blatt bleibt offen; ein zweites Speichern setzt
                // dieselbe Staffel noch einmal.
                veraltet = true
                await laden(still: true)
                return false
            }
        }
    }

    /// `still`: ein Fehler beim Nachladen meldet sich nicht als Leiste (aus dem Blatt heraus).
    private func laden(still: Bool = false) async {
        ladeNr += 1
        let nr = ladeNr
        laedt = true
        let d = Mitgliederdaten(sitzung.rpc)
        let jahr = Zeit.jahr(Date())
        let neu = await Abschnitt.aus { try await d.beitragsarten(jahr: jahr) }
        // Abgebrochen oder ueberholt: nichts aendern. Ein Fehler beim Nachladen
        // verdraengt nicht, was schon da ist, meldet sich aber.
        guard nr == ladeNr, !Task.isCancelled else { return }
        laedt = false
        if neu.wert != nil || arten?.wert == nil {
            arten = neu
            if neu.wert != nil, veraltet { (veraltet, nachladeFehler, fehlerMeldung) = (false, nil, nil) }
        } else {
            if !still {
                meldung = nil
                fehlerMeldung = neu.fehler
            }
            if veraltet { nachladeFehler = neu.fehler }
        }
    }
}

/// Blatt "Anteil im Eintrittsjahr" einer Beitragsart.
private struct StaffelBlatt: View {
    @Environment(Sitzung.self) private var sitzung
    let art: Beitragsart
    let fertig: () -> Void
    /// Bekommt den Fehler; die Seite laedt still neu (die Antwort kann nach dem
    /// Speichern verloren gegangen sein) und sagt, ob das Blatt zugeht.
    let fehlgeschlagen: (String) async -> Bool

    @State private var zeilen: [MitgliederLogik.StaffelEingabe]
    @State private var laeuft = false
    @State private var fehler: String?
    private let anfang: [Verwaltung.StaffelZeile]

    init(art: Beitragsart, fertig: @escaping () -> Void, fehlgeschlagen: @escaping (String) async -> Bool) {
        self.art = art
        self.fertig = fertig
        self.fehlgeschlagen = fehlgeschlagen
        anfang = art.staffel
        _zeilen = State(initialValue: MitgliederLogik.eingabe(art.staffel))
    }

    var body: some View {
        ScrollViewReader { leser in
            formular.onChange(of: zeilen.count) { alt, neu in
                if neu > alt { leser.scrollTo("staffelende", anchor: .top) }
            }
        }
    }

    private var formular: some View {
        let staffel = MitgliederLogik.staffel(zeilen)
        let pruefung = Verwaltung.staffelFehler(staffel)
        return VerwaltungsBlatt(
            kicker: art.name ?? "", titel: "Anteil im Eintrittsjahr", knopf: "Speichern",
            gesperrt: pruefung != nil || staffel == anfang, geaendert: staffel != anfang, laeuft: laeuft, fehler: fehler,
            aktion: speichern
        ) {
            ForEach($zeilen) { $z in
                StaffelZeileAnsicht(zeile: $z) { zeilen.removeAll { $0.id == z.id } }
            }
            if let neu = MitgliederLogik.neueZeile(zeilen) {
                Button {
                    zeilen.append(neu)
                } label: {
                    Label("Zeile hinzufügen", systemImage: "plus")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Farbe.blueInk)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 40)
                        .background(Farbe.blueSoft, in: Capsule())
                }
                .buttonStyle(.eintauchend(auf: Farbe.blueSoft, klein: true))
            } else if pruefung == nil {
                BlattSatz(text: "Alle Monate sind vergeben. Kürze zuerst einen Zeitraum, um eine Zeile hinzuzufügen.")
            }
            // Bei einem Fehler nur der Fehler: Eine Vorschau des alten Stands
            // laese sich wie das Ergebnis der Eingabe.
            VStack(alignment: .leading, spacing: 14) {
                BlattSatz(text: MitgliederLogik.staffelSatz)
                if let pruefung {
                    Text(pruefung).font(.footnote).foregroundStyle(Farbe.redInk)
                } else {
                    BlattSatz(text: Verwaltung.staffelText(staffel))
                }
            }
            .id("staffelende")
        }
    }

    private func speichern() {
        let staffel = MitgliederLogik.staffel(zeilen)
        guard !laeuft, Verwaltung.staffelFehler(staffel) == nil else { return }
        laeuft = true
        fehler = nil
        let d = Mitgliederdaten(sitzung.rpc)
        let id = art.id
        Task {
            let f = await d.staffelSetzen(beitragsart: id, staffel: staffel)
            if let f {
                let zu = await fehlgeschlagen(f)
                if !zu { fehler = f }
            } else {
                fertig()
            }
            laeuft = false
        }
    }
}

/// Eine Zeile der Staffel: von Monat, bis Monat, Anteil in %, entfernen.
private struct StaffelZeileAnsicht: View {
    @Binding var zeile: MitgliederLogik.StaffelEingabe
    let entfernen: () -> Void

    var body: some View {
        Karte {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    MonatWahl(label: "von Monat", monat: $zeile.monatVon)
                    MonatWahl(label: "bis Monat", monat: $zeile.monatBis)
                }
                HStack(spacing: 10) {
                    RahmenFeld(label: "Anteil in %", text: $zeile.anteil, tastatur: .numberPad)
                    Button(action: entfernen) {
                        Image(systemName: "trash")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Farbe.redInk)
                            .frame(width: 48, height: 48)
                            .background(Farbe.red.opacity(0.1), in: Circle())
                    }
                    .buttonStyle(.eintauchend(auf: Farbe.red.opacity(0.1), klein: true, haptik: false))
                    .accessibilityLabel("Zeile entfernen")
                }
            }
            .padding(12)
        }
    }
}

/// Monat als Menue, im Stil der grauen Felder.
private struct MonatWahl: View {
    let label: String
    @Binding var monat: Int

    var body: some View {
        Menu {
            Picker(label, selection: $monat) {
                ForEach(1...12, id: \.self) { m in Text(Verwaltung.monatsnamen[m - 1]).tag(m) }
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.caption).foregroundStyle(Farbe.ink2)
                HStack {
                    Text(Verwaltung.monatsnamen[max(1, min(12, monat)) - 1]).font(.body).foregroundStyle(Farbe.ink)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Farbe.muted)
                }
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(Farbe.chip, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .accessibilityLabel(label)
        .accessibilityValue(Verwaltung.monatsnamen[max(1, min(12, monat)) - 1])
    }
}
