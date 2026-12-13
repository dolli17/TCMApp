/**
 * Umschalter "Für wen?" und Hinweis "Du handelst für …"
 *
 * Wie bildschirme/Umschalter.kt der Android-App und PersonUmschalter.tsx im
 * Web: Wer fuer Kinder handeln oder fuer andere zahlen darf, waehlt oben im
 * Tab Konto die Person (Entscheidung von Lucas, 10.12.2026). Zur Wahl stehen
 * abrechnungsPersonen aus dem Kern; wer nur zahlt, steht unter "Nur
 * Abrechnung" und aendert nur die Abrechnung, nicht fuer wen gehandelt wird
 * (handelnKopf ignoriert eine solche Wahl).
 *
 * Die Wahl haelt `Handeln` (Daten/Handeln.swift) und merkt sie in
 * UserDefaults. Ist eine andere Person gewaehlt, steht in Plaetze, Verein,
 * Konto und Onboarding die Zeile "Du handelst für {vorname}" mit "Zurück zu
 * mir". Lehnt die Datenbank den Kopf ab, setzt `Handeln` auf die eigene
 * Person zurueck; die Zeile zeigt dann einmal den Satz der Datenbank.
 *
 * Dazu der Leerzustand fuer Menschen ohne Mitgliedschaft (NurMitglieder):
 * Buchen und Getraenke zeigen dann den Weg zum Antrag im Web.
 */

import SwiftUI

/// Eine Zeile im Umschalter.
struct UmschalterEintrag: Equatable, Identifiable, Sendable {
    let id: String
    let text: String
    let nurAbrechnung: Bool
}

enum UmschalterLogik {
    static let titel = "Für wen?"
    static let nurAbrechnung = "Nur Abrechnung"
    static let zurueck = "Zurück zu mir"

    /// Die Personen in der Reihenfolge des Kerns; leer, wenn es nichts zu waehlen gibt.
    static func eintraege(_ ich: Ich?) -> [UmschalterEintrag] {
        guard let ich else { return [] }
        let personen = IchLogik.abrechnungsPersonen(ich)
        guard personen.count >= 2 else { return [] }
        return personen.map { UmschalterEintrag(id: $0.id, text: IchLogik.umschalterText(ich, $0), nurAbrechnung: $0.art == "zahler") }
    }

    /// Die gewaehlte Zeile: eine erlaubte Wahl, sonst die eigene Person (erste Zeile).
    static func gewaehlt(_ eintraege: [UmschalterEintrag], _ wahl: String?) -> UmschalterEintrag? {
        eintraege.first { $0.id == wahl } ?? eintraege.first
    }

    static func hinweis(_ vorname: String) -> String { "Du handelst für \(vorname)" }
}

enum NurMitglieder {
    static let buchen = "Plätze buchen können nur Mitglieder."
    static let getraenke = "Getränke über die App gibt es für Mitglieder."
    static let knopf = "Mitglied werden"
    static let pfad = "/antrag"

    /// Ob die handelnde Person Mitglied ist; ohne Antwort von ich() nil (dann zeigt der Bildschirm seinen Inhalt).
    static func istMitglied(_ ich: Ich?, _ gewaehlt: String?) -> Bool? {
        guard let ich else { return nil }
        return IchLogik.gewaehltePerson(ich, gewaehlt)?.mitglied ?? ich.mitglied
    }
}

// MARK: - Mit Sitzung

/// Oben im Tab Konto; ohne andere Personen nichts.
struct HandelnUmschalter: View {
    @Environment(Sitzung.self) private var sitzung

    var body: some View {
        let h = sitzung.handeln
        let eintraege = UmschalterLogik.eintraege(h.ich)
        if !eintraege.isEmpty {
            UmschalterAnsicht(eintraege: eintraege, gewaehlt: UmschalterLogik.gewaehlt(eintraege, h.gewaehlt)?.id) { id in
                h.waehlen(id)
            }
        }
    }
}

/**
 * "Du handelst für Lena" mit "Zurück zu mir", nur wenn eine andere Person
 * gewaehlt ist. Hat die Datenbank den Kopf abgelehnt, steht einmal ihr Satz da.
 */
struct HandelnHinweis: View {
    @Environment(Sitzung.self) private var sitzung

    var body: some View {
        let h = sitzung.handeln
        if let satz = h.abgelehntSatz {
            HandelnAbgelehntAnsicht(satz: satz) { h.abgelehntGezeigt() }
        } else if let andere = h.fuerAndere {
            HandelnHinweisAnsicht(vorname: andere.vorname) { h.zurueckZuMir() }
        }
    }
}

/// Die Karte mit "Mitglied werden"; oeffnet /antrag im Web. Ohne Adresse (lokal) fehlt der Knopf.
struct NurFuerMitglieder: View {
    @Environment(Sitzung.self) private var sitzung
    @Environment(\.openURL) private var oeffnen
    let text: String

    var body: some View {
        let link = sitzung.umgebung.webLink(NurMitglieder.pfad)
        LeerKarte(
            symbol: "person.badge.plus",
            titel: text,
            knopf: link == nil ? nil : NurMitglieder.knopf,
            aktion: link.map { l in { oeffnen(l) } }
        )
    }
}

extension Sitzung {
    /// Ob die handelnde Person Mitglied ist (NurMitglieder.istMitglied).
    var handeltAlsMitglied: Bool? { NurMitglieder.istMitglied(handeln.ich, handeln.gewaehlt) }
}

// MARK: - Ansichten

/// Die Kapsel mit der gewaehlten Person; Tippen oeffnet das Blatt mit allen.
struct UmschalterAnsicht: View {
    let eintraege: [UmschalterEintrag]
    let gewaehlt: String?
    /// In Bildschirmfotos offen gezeichnet.
    var offenAnfangs = false
    let waehlen: (String) -> Void

    @State private var offen = false

    var body: some View {
        if let aktuell = UmschalterLogik.gewaehlt(eintraege, gewaehlt) {
            Button { offen = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "person.fill").font(.system(size: 14)).foregroundStyle(Farbe.blueInk)
                    Text(aktuell.text)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Farbe.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(Farbe.muted)
                }
                .padding(.leading, 14)
                .padding(.trailing, 12)
                .frame(minHeight: 40)
                .frame(maxWidth: 260, alignment: .leading)
                .background(Farbe.surf, in: Capsule())
                .overlay(Capsule().strokeBorder(Farbe.line, lineWidth: 1))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(UmschalterLogik.titel) \(aktuell.text)")
            .accessibilityIdentifier("umschalter")
            .onAppear { if offenAnfangs { offen = true } }
            .sheet(isPresented: $offen) {
                UmschalterListe(eintraege: eintraege, gewaehlt: aktuell.id) { id in
                    offen = false
                    waehlen(id)
                }
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
        }
    }
}

/// Der Inhalt des Blatts: erst wer handeln kann, dann "Nur Abrechnung".
struct UmschalterListe: View {
    let eintraege: [UmschalterEintrag]
    let gewaehlt: String?
    let waehlen: (String) -> Void

    var body: some View {
        let handeln = eintraege.filter { !$0.nurAbrechnung }
        let zahlen = eintraege.filter(\.nurAbrechnung)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(UmschalterLogik.titel)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Farbe.muted)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .accessibilityAddTraits(.isHeader)
                ForEach(handeln) { zeile($0) }
                if !zahlen.isEmpty {
                    Text(UmschalterLogik.nurAbrechnung.uppercased())
                        .font(.system(size: 12, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(Farbe.ink2)
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                        .padding(.bottom, 4)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(zahlen) { zeile($0) }
                }
            }
            .padding(.vertical, 6)
            .background(Farbe.surf, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 16)
            .padding(.top, 24)
        }
        .background(Farbe.bg.ignoresSafeArea())
    }

    private func zeile(_ e: UmschalterEintrag) -> some View {
        let an = e.id == gewaehlt
        return Button { waehlen(e.id) } label: {
            HStack {
                Text(e.text).font(.body).foregroundStyle(Farbe.ink).frame(maxWidth: .infinity, alignment: .leading)
                if an { Image(systemName: "checkmark").font(.system(size: 16, weight: .semibold)).foregroundStyle(Farbe.blueInk) }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(an ? .isSelected : [])
    }
}

/// Die Zeile "Du handelst für Lena · Zurück zu mir".
struct HandelnHinweisAnsicht: View {
    let vorname: String
    let zurueck: () -> Void

    var body: some View {
        HStack {
            Text(UmschalterLogik.hinweis(vorname))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Farbe.blueInk)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(UmschalterLogik.zurueck, action: zurueck)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Farbe.blueInk)
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .buttonStyle(.plain)
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 4)
        .background(Farbe.blueSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

/// Der Satz der Datenbank nach einem abgelehnten Kopf; "OK" blendet ihn aus.
struct HandelnAbgelehntAnsicht: View {
    let satz: String
    let ok: () -> Void

    var body: some View {
        HStack {
            Text(satz)
                .font(.subheadline)
                .foregroundStyle(Farbe.redInk)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("OK", action: ok)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Farbe.redInk)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .buttonStyle(.plain)
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 4)
        .background(Farbe.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onAppear { UIAccessibility.post(notification: .announcement, argument: satz) }
    }
}
