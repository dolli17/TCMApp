/*
 * Ein ich() fuer die Tests: angemeldet, Mitglied, ohne weitere Personen
 */

package de.tcmuckensturm.app.daten

import de.tcmuckensturm.kern.Ich
import de.tcmuckensturm.kern.IchKurz
import de.tcmuckensturm.kern.IchPerson

/** Die eigene Person; mit `platzRechte` als Platzwart, mit `volleRechte` als Vorstand. */
fun testIch(
    id: String = "ich",
    vorname: String = "Lucas",
    nachname: String = "Beispiel",
    platzRechte: Boolean = false,
    volleRechte: Boolean = false,
    mitglied: Boolean = true,
    weitere: List<IchPerson> = emptyList(),
): Ich = Ich(
    zugang = true,
    person = IchKurz(id, vorname, nachname),
    rollen = buildList {
        if (platzRechte) add("platzwart")
        if (volleRechte) add("vorstand")
    },
    volleRechte = volleRechte,
    mitglied = mitglied,
    personen = listOf(IchPerson(id, vorname, nachname, mitglied = mitglied, art = "selbst")) + weitere,
)
