/**
 * Segment "Mitglieder" der Verwaltung (TCM-134)
 *
 * Nur mit vollen Rechten (VerwaltungBildschirm zeigt das Segment nur dann).
 * Oben "Zu erledigen" aus pfand_hinweise, wenn es etwas gibt; darunter drei
 * Wege: Alle Mitglieder, Beitragsarten, Rechtstexte; zuletzt der Hinweis aufs
 * Web fuer alles andere. Die Unterseiten liegen im NavigationStack der
 * Verwaltung (VerwaltungZiel).
 */

import SwiftUI

/// Die Unterseiten des Segments.
enum VerwaltungZiel: Hashable {
    case alleMitglieder
    case mitglied(String)
    case forderung(String)
    case beitragsarten
    case rechtstexte
}

/// Die Seite zu einem Ziel.
struct VerwaltungZielSeite: View {
    let ziel: VerwaltungZiel

    var body: some View {
        switch ziel {
        case .alleMitglieder: AlleMitgliederSeite()
        case let .mitglied(id): MitgliedSeite(personId: id)
        case let .forderung(id): ForderungSeite(forderungId: id)
        case .beitragsarten: BeitragsartenSeite()
        case .rechtstexte: RechtstexteSeite()
        }
    }
}

// MARK: - Segment

struct MitgliederAnsicht: View {
    @Environment(Sitzung.self) private var sitzung
    @Environment(\.scenePhase) private var phase
    /// Zaehlt hoch, wenn die Seite neu laden soll (Herunterziehen).
    var neu = 0

    @State private var hinweise: Abschnitt<[PfandHinweis]>?
    @State private var laedt = false
    @State private var abhaken: PfandHinweis?
    @State private var meldung: (text: String, ok: Bool)?
    @State private var laeuft = false

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if let meldung {
                Label(meldung.text, systemImage: meldung.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(meldung.ok ? Farbe.greenInk : Farbe.redInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let f = hinweise?.fehler {
                FehlerZeile(text: f, erneut: Erneut(laeuft: laedt) { Task { await laden() } })
            }
            if let liste = hinweise?.wert, !liste.isEmpty {
                ZuErledigen(hinweise: liste) { abhaken = $0 }
            }
            VStack(alignment: .leading, spacing: 10) {
                KleinKopf(titel: "Verein")
                Karte {
                    NavigationLink(value: VerwaltungZiel.alleMitglieder) {
                        TextZeile(titel: "Alle Mitglieder", pfeil: true)
                    }
                    Trenner()
                    NavigationLink(value: VerwaltungZiel.beitragsarten) {
                        TextZeile(titel: "Beitragsarten", unterzeile: "Anteil im Eintrittsjahr", pfeil: true)
                    }
                    Trenner()
                    NavigationLink(value: VerwaltungZiel.rechtstexte) {
                        TextZeile(titel: "Rechtstexte", unterzeile: "Satzung, Beitragsordnung, Datenschutz", pfeil: true)
                    }
                }
                .buttonStyle(.plain)
            }
            WebHinweis(admin: true)
        }
        .confirmationDialog(
            MitgliederLogik.abhakenFrage,
            isPresented: Binding(get: { abhaken != nil }, set: { if !$0 { abhaken = nil } }),
            titleVisibility: .visible,
            presenting: abhaken
        ) { h in
            Button("Abhaken") { Task { await erledigen(h) } }
            Button("Doch nicht", role: .cancel) {}
        } message: { h in
            Text(MitgliederLogik.abhakenText(h))
        }
        .sensoryFeedback(trigger: meldung?.text) { _, neu in neu == nil ? nil : .success }
        .task(id: neu) { await laden() }
        .onChange(of: phase) { _, p in
            if p == .active { Task { await laden() } }
        }
    }

    private func laden() async {
        laedt = true
        let d = Mitgliederdaten(sitzung.rpc)
        hinweise = await Abschnitt.aus { try await d.pfandHinweise() }
        laedt = false
    }

    private func erledigen(_ h: PfandHinweis) async {
        guard !laeuft else { return }
        laeuft = true
        let fehler = await Mitgliederdaten(sitzung.rpc).pfandErledigen(mitgliedschaftId: h.mitgliedschaftId)
        laeuft = false
        meldung = (fehler ?? "Hinweis abgehakt.", fehler == nil)
        await laden()
    }
}

/// Karte "Zu erledigen": je Hinweis Name, was zu tun ist, seit wann, und "Abhaken".
private struct ZuErledigen: View {
    let hinweise: [PfandHinweis]
    let abhaken: (PfandHinweis) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            KleinKopf(titel: "Zu erledigen", zusatz: "\(hinweise.count)")
            Karte {
                ForEach(Array(hinweise.enumerated()), id: \.element.id) { i, h in
                    if i > 0 { Trenner() }
                    HStack(spacing: 8) {
                        NavigationLink(value: VerwaltungZiel.mitglied(h.personId)) {
                            TextZeile(
                                titel: h.name ?? "",
                                unterzeile: MitgliederLogik.hinweisText(h),
                                zweiteZeile: MitgliederLogik.seitText(h.seit)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Öffnet das Mitglied")
                        KartenKnopf(text: "Abhaken") { abhaken(h) }
                            .padding(.trailing, 14)
                            .accessibilityLabel("Abhaken: \(h.name ?? "")")
                    }
                }
            }
        }
    }
}

// MARK: - Alle Mitglieder

/**
 * Suchfeld und Liste aus personen_uebersicht. Ohne Suchtext nur Mitglieder,
 * mit Suchtext alle (Hinweise betreffen auch Ausgetretene). Die Suche wartet
 * kurz; jede neue Eingabe bricht die vorige Anfrage ab, so gewinnt die neueste.
 */
struct AlleMitgliederSeite: View {
    @Environment(Sitzung.self) private var sitzung
    @State private var suche = ""
    @State private var liste: Abschnitt<[VerwaltetePerson]>?
    @State private var laedt = false
    @State private var neu = 0

    var body: some View {
        VStack(spacing: 0) {
            ZurueckKopf(titel: "Alle Mitglieder")
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Suchfeld(text: $suche, platzhalter: "Name oder Nummer")
                    if let f = liste?.fehler {
                        FehlerZeile(text: f, erneut: Erneut(laeuft: laedt) { neu += 1 })
                    } else if let l = liste?.wert {
                        if l.isEmpty {
                            LeerKarte(symbol: "person.2", titel: suche.isEmpty ? "Noch keine Mitglieder." : "Niemand gefunden.")
                        } else {
                            Karte {
                                ForEach(Array(l.enumerated()), id: \.element.id) { i, p in
                                    if i > 0 { Trenner() }
                                    NavigationLink(value: VerwaltungZiel.mitglied(p.id)) {
                                        TextZeile(titel: p.name, unterzeile: MitgliederLogik.nummerText(p.nummer), pfeil: true)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    } else {
                        ProgressView().tint(Farbe.muted).frame(maxWidth: .infinity).padding(.vertical, 24)
                    }
                }
                .padding(.horizontal, Entwurf.rand)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .entwurfSeite()
        .navigationBarBackButtonHidden(true)
        .task(id: "\(suche)|\(neu)") {
            // Verzoegert: erst wenn eine Weile nichts getippt wurde. Abgebrochen heisst: eine neuere Suche laeuft.
            if liste != nil { try? await Task.sleep(for: .milliseconds(300)) }
            guard !Task.isCancelled else { return }
            laedt = true
            let d = Mitgliederdaten(sitzung.rpc)
            let s = suche
            let ergebnis = await Abschnitt.aus { try await d.personen(suche: s) }
            guard !Task.isCancelled else { return }
            liste = ergebnis
            laedt = false
        }
    }
}

/// Graues Suchfeld mit Lupe.
struct Suchfeld: View {
    @Binding var text: String
    var platzhalter = "Suchen"

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Farbe.muted).accessibilityHidden(true)
            TextField("", text: $text, prompt: Text(platzhalter).foregroundStyle(Farbe.muted))
                .font(.body)
                .foregroundStyle(Farbe.ink)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .accessibilityLabel("Suche")
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Farbe.muted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Suche leeren")
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 46)
        .background(Farbe.chip, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
