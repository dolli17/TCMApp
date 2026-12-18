/**
 * Leerzustand fuer Menschen ohne Mitgliedschaft
 *
 * Buchen und Getraenke zeigen dann den Weg zum Antrag im Web.
 */

import SwiftUI

enum NurMitglieder {
    static let buchen = "Plätze buchen können nur Mitglieder."
    static let getraenke = "Getränke über die App gibt es für Mitglieder."
    /// Home, statt Buchen, Jetzt frei und Offene Spiele (wie im Web).
    static let home = "Plätze buchen und Getränke eintragen können nur Mitglieder."
    static let knopf = "Mitglied werden"
    static let pfad = "/antrag"
}

/// Die Karte mit dem Weg zum Antrag.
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
