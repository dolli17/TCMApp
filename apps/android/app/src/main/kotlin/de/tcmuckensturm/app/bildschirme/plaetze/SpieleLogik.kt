/*
 * Was "Meine & offene Spiele" zeigt, als reine Funktionen
 *
 * Texte und Auswahl wie SpieleLogik.swift der iOS-App, ohne Compose - damit
 * sich jeder Satz ohne Geraet pruefen laesst (SpieleLogikTest).
 * offenesSpielText kommt aus dem Kern (OffeneSpiele, gegen die Golden Files
 * geprueft), was man an einem Spiel darf aus bookingActions.
 */

package de.tcmuckensturm.app.bildschirme.plaetze

import de.tcmuckensturm.app.bildschirme.home.HomeLogik
import de.tcmuckensturm.app.daten.MeineBuchung
import de.tcmuckensturm.app.daten.OffenesSpiel
import de.tcmuckensturm.kern.IchPerson
import de.tcmuckensturm.kern.OffeneSpiele
import de.tcmuckensturm.kern.OffenesSpielText
import de.tcmuckensturm.kern.Platzplan
import de.tcmuckensturm.kern.Startseite
import de.tcmuckensturm.kern.Zeit
import java.time.Instant

/** Die zwei Abschnitte der Spiele-Sicht. */
enum class SpieleAbschnitt { MEINE, OFFEN }

object SpieleLogik {
    /** "Erika", "Erika und Jonas", "Erika, Jonas und Max" */
    fun aufzaehlung(namen: List<String>): String =
        if (namen.size <= 1) namen.firstOrNull() ?: "" else "${namen.dropLast(1).joinToString(", ")} und ${namen.last()}"

    /** Wer schon dabei ist, der Bucher zuerst, ohne Doppelte und Leere. */
    fun leute(o: OffenesSpiel): List<String> =
        (listOf(o.bucherName ?: "") + o.spieler.orEmpty().filterNotNull()).filter { it.isNotEmpty() }.distinct()

    /** Die Mitspieler eines eigenen Termins fuer die Kreise: ohne einen selbst als Bucher, ohne Doppelte. */
    fun mitspieler(b: MeineBuchung): List<String> =
        b.spieler.orEmpty().mapNotNull { Platzplan.nichtLeer(it) }.filter { it != b.bucherName || b.binBucher != true }.distinct()

    /** "2 von 4 dabei" */
    fun besetzungKurz(dabei: Int, frei: Int): String = "$dabei von ${dabei + maxOf(frei, 0)} dabei"

    /** Kommt man ueber "Mitspielen" oder "Alle anzeigen", stehen die offenen Spiele oben (U75). */
    fun abschnitte(offeneZuerst: Boolean): List<SpieleAbschnitt> =
        if (offeneZuerst) listOf(SpieleAbschnitt.OFFEN, SpieleAbschnitt.MEINE) else listOf(SpieleAbschnitt.MEINE, SpieleAbschnitt.OFFEN)

    /** Was noch nicht vorbei ist, der naechste zuerst - laufende Spiele bleiben stehen. */
    fun termine(meine: List<MeineBuchung>, jetzt: Instant): List<MeineBuchung> = Startseite.upcomingBookings(meine, jetzt)

    /** Die Buchungen, die man selbst gebucht hat - fuer "Du suchst" bei den offenen Spielen. */
    fun eigene(meine: List<MeineBuchung>): Set<String> = meine.filter { it.binBucher == true }.map { it.belegungId }.toSet()

    /** Hat das Spiel schon begonnen? Dann gibt es weder Stornieren noch Austragen. */
    fun laeuft(b: MeineBuchung, jetzt: Instant): Boolean {
        val bucher = b.binBucher == true
        val darf = Platzplan.bookingActions(b.beginn, own = bucher, joined = !bucher, now = jetzt)
        return if (bucher) !darf.cancel else !darf.leave
    }

    /** Rechts neben "Deine Termine": "1 Buchung", "2 Buchungen" */
    fun terminZaehler(n: Int): String = if (n == 1) "1 Buchung" else "$n Buchungen"

    /** "Platz 1 · Einzel" */
    fun terminTitel(b: MeineBuchung): String = listOfNotNull(Platzplan.nichtLeer(b.platzName), Platzplan.nichtLeer(b.artName)).joinToString(" · ")

    /** "mit Erika, Jonas", "nur du" oder "du bist eingetragen · gebucht von Max" */
    fun terminZeile(b: MeineBuchung): String {
        if (b.binBucher == true) {
            val mit = b.spieler.orEmpty().filterNotNull().filter { it.isNotEmpty() && it != b.bucherName }
            return if (mit.isEmpty()) "nur ${b.fuerName ?: "du"}" else "mit ${mit.joinToString(", ")}"
        }
        val wer = b.fuerName?.let { "$it ist eingetragen" } ?: "du bist eingetragen"
        return "$wer · gebucht von ${b.bucherName ?: ""}"
    }

    /** Fuer TalkBack, die ganze Zeile in einem Satz. */
    fun terminLabel(b: MeineBuchung, jetzt: Instant): String {
        val laeuft = if (laeuft(b, jetzt)) ", läuft" else ""
        return "${Startseite.dayLabel(b.beginn, jetzt)}, ${HomeLogik.zeitSpanne(b)}, ${terminTitel(b)}, ${terminZeile(b)}$laeuft"
    }

    fun offenesSpielText(o: OffenesSpiel, eigene: Set<String>): OffenesSpielText =
        OffeneSpiele.offenesSpielText(o.bucherName, o.spieler.orEmpty(), o.frei ?: 0, eigene.contains(o.belegungId))

    /** "Doppel · 2 von 4 dabei" */
    fun besetzung(o: OffenesSpiel): String {
        val dabei = 1 + o.spieler.orEmpty().size
        val gesamt = dabei + maxOf(o.frei ?: 0, 0)
        return "${o.artName ?: ""} · $dabei von $gesamt dabei"
    }

    /** "Platz 2 · Doppel · 2 von 4 dabei" */
    fun ortUndBesetzung(o: OffenesSpiel): String = listOfNotNull(Platzplan.nichtLeer(o.platzName), besetzung(o)).joinToString(" · ")

    /** Nicht fuer eigene, schon besetzte oder begonnene Spiele (join_booking). */
    fun darfMitspielen(o: OffenesSpiel, eigene: Set<String>, jetzt: Instant): Boolean = Platzplan.bookingActions(
        o.beginn, own = eigene.contains(o.belegungId), joined = o.binDabei, partnerWanted = true, free = o.frei, now = jetzt,
    ).join

    // ---- Handeln ohne Umschalter (Entscheidung 13.12.2026) ----

    /**
     * Die Termine des ganzen Kreises: je Person ihre meine_buchungen, die
     * eigene Person zuerst. Jeder Termin nur einmal, die eigene Sicht geht vor;
     * Termine der Kinder tragen ihren Namen. Nach Beginn sortiert.
     */
    fun kreisTermine(selbstId: String?, je: List<Pair<IchPerson, List<MeineBuchung>>>): List<MeineBuchung> {
        val gesehen = mutableSetOf<String>()
        return je.sortedBy { if (it.first.id == selbstId) 0 else 1 }
            .flatMap { (p, liste) ->
                liste.map { if (p.id == selbstId) it else it.copy(fuerId = p.id, fuerName = p.vorname) }
            }
            .filter { gesehen.add(it.belegungId) }
            .sortedBy { it.beginn }
    }

    /**
     * Offene Spiele aus Sicht des Kreises: dabei ist, wer einen Termin dazu
     * hat. Hat nur ein Kind ihn, steht sein Name. Massgeblich sind die Termine,
     * nicht bin_dabei: das gilt fuer die vorbelegte Person, und das kann bei
     * einem Elternteil ohne Mitgliedschaft das Kind sein.
     */
    fun kreisOffene(offen: List<OffenesSpiel>, meine: List<MeineBuchung>): List<OffenesSpiel> {
        val je = meine.associateBy { it.belegungId }
        return offen.map { o ->
            val t = je[o.belegungId] ?: return@map o
            o.copy(binDabei = true, kindName = t.fuerName)
        }
    }

    /** Der Marker eines Termins: "Dein Spiel", "Du bist dabei", "Gebucht für Kai", "Kai ist dabei". */
    fun terminMarker(b: MeineBuchung): String = when {
        b.fuerName != null && b.binBucher == true -> "Gebucht für ${b.fuerName}"
        b.fuerName != null -> "${b.fuerName} ist dabei"
        b.binBucher == true -> "Dein Spiel"
        else -> "Du bist dabei"
    }

    fun mitspielenLabel(o: OffenesSpiel, jetzt: Instant): String =
        "Mitspielen: ${o.artName ?: ""} ${Startseite.dayLabel(o.beginn, jetzt)} ${Zeit.minutesToTime(Zeit.minutesOf(o.beginn))}"
}
