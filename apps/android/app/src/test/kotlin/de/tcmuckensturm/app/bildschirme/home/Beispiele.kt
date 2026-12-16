package de.tcmuckensturm.app.bildschirme.home

import de.tcmuckensturm.app.daten.AktiverPlatz
import de.tcmuckensturm.app.daten.Benachrichtigung
import de.tcmuckensturm.app.daten.Buchungsregeln
import de.tcmuckensturm.app.daten.MeinName
import de.tcmuckensturm.app.daten.MeineBuchung
import de.tcmuckensturm.app.daten.OffenesSpiel
import de.tcmuckensturm.app.daten.TagesBelegung
import de.tcmuckensturm.kern.IchPerson
import de.tcmuckensturm.kern.MitgliedEvent
import de.tcmuckensturm.kern.Zeit

/** Beispieldaten fuer Tests und Bildschirmfotos. JETZT ist Montag, 28.09.2026, 14:00 in Berlin. */
object Beispiele {
    val jetzt = Zeit.datum("2026-09-28T12:00:00Z")!!

    val termine = listOf(
        MeineBuchung(
            "b1", "2026-09-28T15:00:00Z", "2026-09-28T16:00:00Z", platzName = "Platz 3", artName = "Einzel",
            bucherName = "Max Muster", binBucher = true, spieler = listOf("Max Muster", "Erika Muster"),
        ),
        MeineBuchung(
            "b2", "2026-09-30T16:00:00Z", "2026-09-30T17:30:00Z", platzName = "Platz 1", artName = "Doppel",
            bucherName = "Jonas Weber", binBucher = false, spieler = listOf("Jonas Weber"),
        ),
    )

    val plaetze = (1..4).map { AktiverPlatz("c$it", "Platz $it") }

    val belegung = listOf(
        TagesBelegung("t1", "c1", "2026-09-28T07:00:00Z", "2026-09-28T09:00:00Z", sorte = "buchung"),
        TagesBelegung("t2", "c1", "2026-09-28T14:00:00Z", "2026-09-28T15:00:00Z", sorte = "buchung", istEigene = true),
        TagesBelegung("t3", "c2", "2026-09-28T15:00:00Z", "2026-09-28T17:00:00Z", sorte = "buchung", serieId = "s1"),
        TagesBelegung("t4", "c3", "2026-09-28T12:00:00Z", "2026-09-28T13:00:00Z", sorte = "buchung"),
        TagesBelegung("t5", "c4", "2026-09-28T09:00:00Z", "2026-09-28T19:00:00Z", sorte = "sperrung"),
    )

    val einstellungen = Buchungsregeln("08:00:00", "21:00:00", rasterMinuten = 30, vorlaufTage = 7)

    val offen = listOf(
        OffenesSpiel(
            "o1", "2026-09-28T16:00:00Z", "2026-09-28T17:30:00Z", platzName = "Platz 2", artName = "Doppel",
            bucherName = "Erika Muster", frei = 2, binDabei = false, lkVon = 10.0, lkBis = 16.0, fuer = "maennlich",
        ),
        OffenesSpiel(
            "o2", "2026-09-30T08:00:00Z", "2026-09-30T09:00:00Z", platzName = "Platz 4", artName = "Einzel",
            bucherName = "Jonas Weber", frei = 1, binDabei = true,
        ),
    )

    val nachrichten = listOf(
        Benachrichtigung(
            "n1", art = "buchung_storniert", gruppe = "buchung", titel = "Buchung storniert",
            text = "Deine Buchung auf Platz 1 am Dienstag um 17 Uhr wurde vom Platzwart storniert.",
            angelegtAm = "2026-09-28T11:55:00Z",
        ),
        Benachrichtigung(
            "n2", art = "veranstaltung_erinnerung", gruppe = "veranstaltung", titel = "Saisonabschluss",
            text = "Am Samstag ab 18 Uhr im Clubhaus. Melde dich bis Donnerstag an.",
            angelegtAm = "2026-09-27T09:00:00Z", veranstaltungId = "e1",
        ),
        Benachrichtigung(
            "n3", art = "forderung_neu", gruppe = "geld", titel = "Neue Gebühr",
            text = "Gastgebühr 5,00 € für das Spiel am 24.09.", angelegtAm = "2026-09-24T10:00:00Z",
            gelesenAm = "2026-09-24T12:00:00Z",
        ),
        Benachrichtigung(
            "n4", art = "antrag_neu", gruppe = "verwaltung", titel = "Neuer Antrag", text = "Lena Fischer möchte Mitglied werden.",
            angelegtAm = "2026-09-10T10:00:00Z", gelesenAm = "2026-09-10T12:00:00Z",
        ),
    )

    val events = listOf(
        MitgliedEvent(
            "e1", art = "fest", stand = "veroeffentlicht", titel = "Saisonabschluss", ort = "Clubhaus",
            beginn = "2026-10-03T16:00:00Z", ende = "2026-10-03T21:00:00Z", mitAnmeldung = true,
            anmeldeschluss = "2026-10-01T20:00:00Z", plaetze = 60, personen = 23,
        ),
        MitgliedEvent(
            "e2", art = "arbeitseinsatz", stand = "veroeffentlicht", titel = "Plätze winterfest machen",
            beginn = "2026-10-10T07:00:00Z", ende = "2026-10-10T11:00:00Z", mitAnmeldung = true,
            plaetze = 12, personen = 5, stunden = 4.0, meinStand = "angemeldet",
        ),
    )

    val voll = HomeInhalt(
        name = MeinName("Max", "Muster"),
        termine = Abschnitt.Wert(termine),
        frei = Abschnitt.Wert(FreiDaten("2026-09-28", plaetze, belegung, einstellungen, 60)),
        offen = Abschnitt.Wert(offen),
        events = Abschnitt.Wert(events),
    )

    val leer = HomeInhalt(
        name = MeinName("Erika", "Muster"),
        termine = Abschnitt.Wert(emptyList()),
        frei = Abschnitt.Wert(FreiDaten("2026-09-28", plaetze.take(1), listOf(belegung[4].copy(platzId = "c1")), einstellungen, 60)),
        offen = Abschnitt.Wert(emptyList()),
        events = Abschnitt.Wert(emptyList()),
    )

    val fehler = HomeInhalt(
        name = null,
        termine = Abschnitt.Fehler("Keine Verbindung zum Server."),
        frei = Abschnitt.Fehler("Keine Verbindung zum Server."),
        offen = Abschnitt.Wert(offen.take(1)),
        events = Abschnitt.Fehler("Keine Verbindung zum Server."),
    )

    // ---- Eltern: Max vertritt Kai und Lina (Teil 22, N-h) --------------------

    val kai = IchPerson("kai", "Kai", "Muster", minderjaehrig = true, mitglied = true, art = "vertretung")
    val lina = IchPerson("lina", "Lina", "Muster", minderjaehrig = true, mitglied = true, art = "vertretung")

    /** Kai spielt heute vor Max; Kai und Lina spielen am Dienstag zusammen (dieselbe Belegung). */
    val geschwister = MeineBuchung(
        "g1", "2026-09-29T15:00:00Z", "2026-09-29T16:00:00Z", platzName = "Platz 2", artName = "Einzel",
        bucherName = "Kai Muster", spieler = listOf("Kai Muster", "Lina Muster"),
    )
    val kaiHeute = MeineBuchung(
        "k1", "2026-09-28T13:00:00Z", "2026-09-28T14:00:00Z", platzName = "Platz 4", artName = "Training",
        bucherName = "Kai Muster", binBucher = true,
    )

    val eltern = voll.copy(
        selbstId = "max",
        vertreten = listOf(
            VertreteneTermine(kai, buchungen = listOf(kaiHeute, geschwister), events = listOf(events[1].copy(meinStand = "wartend"))),
            VertreteneTermine(lina, buchungen = listOf(geschwister), events = listOf(events[1])),
        ),
    )

    /**
     * Z-i (Teil 23): Kai hat vier Termine, Lina einen spaeteren. Unter der
     * Karte steht je Kind nur sein naechster; Lina wird nicht verdraengt.
     */
    val elternViel = voll.copy(
        selbstId = "max",
        vertreten = listOf(
            VertreteneTermine(
                kai,
                buchungen = listOf(
                    kaiHeute,
                    kaiHeute.copy(belegungId = "k2", beginn = "2026-09-29T13:00:00Z", ende = "2026-09-29T14:00:00Z"),
                    kaiHeute.copy(belegungId = "k3", beginn = "2026-09-30T13:00:00Z", ende = "2026-09-30T14:00:00Z"),
                    kaiHeute.copy(belegungId = "k4", beginn = "2026-10-01T13:00:00Z", ende = "2026-10-01T14:00:00Z"),
                ),
            ),
            VertreteneTermine(
                lina,
                buchungen = listOf(
                    MeineBuchung(
                        "l1", "2026-10-02T14:00:00Z", "2026-10-02T15:00:00Z", platzName = "Platz 1", artName = "Training",
                        bucherName = "Lina Muster", binBucher = true,
                    ),
                ),
            ),
        ),
    )

    // ---- Ohne Mitgliedschaft (TCM-97) ----------------------------------------

    /** Otto ist ausgetreten: Home fragt nichts fuer Mitglieder, nur der Hinweis bleibt. */
    val ohneMitgliedschaft = HomeInhalt(
        name = MeinName("Otto", "Ausgetreten"),
        termine = Abschnitt.Wert(emptyList()),
        frei = Abschnitt.Wert(FreiDaten("2026-09-28", emptyList(), emptyList(), null, 60)),
        offen = Abschnitt.Wert(emptyList()),
        events = Abschnitt.Wert(emptyList()),
        selbstId = "otto",
        mitglied = false,
    )

    /** Eva ist kein Mitglied und vertritt Kai und Lina: deren Termine, dazu der Hinweis. */
    val elternteilOhneMitgliedschaft = ohneMitgliedschaft.copy(
        name = MeinName("Eva", "Muster"),
        selbstId = "eva",
        vertreten = eltern.vertreten,
    )
}
