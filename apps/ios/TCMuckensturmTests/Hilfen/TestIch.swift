@testable import TCMuckensturm

/// Ein ich() fuer die Tests: angemeldet und Mitglied (wie TestIch.kt in Android).
func testIch(platzRechte: Bool = false, volleRechte: Bool = false) -> Ich {
    var rollen: [String] = []
    if platzRechte { rollen.append("platzwart") }
    if volleRechte { rollen.append("vorstand") }
    return Ich(
        zugang: true,
        person: IchKurz(id: "ich", vorname: "Lucas", nachname: "Beispiel"),
        rollen: rollen,
        volleRechte: volleRechte,
        mitglied: true
    )
}
