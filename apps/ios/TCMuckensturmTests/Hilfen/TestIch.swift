@testable import TCMuckensturm

/// Ein ich() fuer die Tests: angemeldet und Mitglied (wie TestIch.kt in Android).
func testIch(
    id: String = "ich",
    vorname: String = "Lucas",
    nachname: String = "Beispiel",
    platzRechte: Bool = false,
    volleRechte: Bool = false,
    mitglied: Bool = true
) -> Ich {
    var rollen: [String] = []
    if platzRechte { rollen.append("platzwart") }
    if volleRechte { rollen.append("vorstand") }
    return Ich(
        zugang: true,
        person: IchKurz(id: id, vorname: vorname, nachname: nachname),
        rollen: rollen,
        volleRechte: volleRechte,
        mitglied: mitglied
    )
}
