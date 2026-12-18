/*
 * Ein ich() fuer die Tests: angemeldet und Mitglied
 */

package de.tcmuckensturm.app.daten

import de.tcmuckensturm.kern.Ich
import de.tcmuckensturm.kern.IchKurz

/** Die eigene Person; mit `platzRechte` als Platzwart, mit `volleRechte` als Vorstand. */
fun testIch(
    id: String = "ich",
    vorname: String = "Lucas",
    nachname: String = "Beispiel",
    platzRechte: Boolean = false,
    volleRechte: Boolean = false,
    mitglied: Boolean = true,
): Ich = Ich(
    zugang = true,
    person = IchKurz(id, vorname, nachname),
    rollen = buildList {
        if (platzRechte) add("platzwart")
        if (volleRechte) add("vorstand")
    },
    volleRechte = volleRechte,
    mitglied = mitglied,
)
