@testable import TCMuckensturm

/// Ein ich() fuer die Tests: angemeldet, Mitglied, ohne weitere Personen (wie TestIch.kt in Android).
func testIch(
    id: String = "ich",
    vorname: String = "Lucas",
    nachname: String = "Beispiel",
    platzRechte: Bool = false,
    volleRechte: Bool = false,
    mitglied: Bool = true,
    weitere: [IchPerson] = []
) -> Ich {
    var rollen: [String] = []
    if platzRechte { rollen.append("platzwart") }
    if volleRechte { rollen.append("vorstand") }
    return Ich(
        zugang: true,
        person: IchKurz(id: id, vorname: vorname, nachname: nachname),
        rollen: rollen,
        volleRechte: volleRechte,
        mitglied: mitglied,
        personen: [IchPerson(id: id, vorname: vorname, nachname: nachname, mitglied: mitglied, art: "selbst")] + weitere
    )
}
