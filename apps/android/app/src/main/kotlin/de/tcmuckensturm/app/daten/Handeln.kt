/*
 * Fuer wen handle ich? Der Umschalter der App (docs/umbau/20-apps.md, Abschnitt 3)
 *
 * Ein Elternteil handelt fuer sein Kind, ein Zahler sieht die Abrechnung der
 * Personen, fuer die er zahlt. Welche Personen erlaubt sind und welcher Kopf
 * zu welchem Aufruf gehoert, entscheidet der Kern (kern/Ich.kt) aus der
 * Antwort von ich(); die Datenbank prueft den Kopf noch einmal. Wie
 * apps/web/src/lib/person.ts.
 *
 * Gemerkt wird die gewaehlte Kennung je Geraet im DataStore "einstellungen",
 * nicht im Sitzungsspeicher. Beim Abmelden wird sie geloescht. Eine Kennung,
 * die nicht (mehr) erlaubt ist, wirkt nie: die Koepfe fallen dann auf die
 * eigene Person zurueck.
 *
 * Welche RPC welchen Kopf nimmt, steht in KOPF_RPCS und ABRECHNUNG_RPCS,
 * geprueft gegen docs/native/app-api.json (KopfTest). Widgets und Push
 * nehmen Handeln.OHNE: sie zeigen immer die angemeldete Person.
 */

package de.tcmuckensturm.app.daten

import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import de.tcmuckensturm.kern.Ich
import de.tcmuckensturm.kern.IchLogik
import de.tcmuckensturm.kern.IchPerson
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.first

/** Wo die gewaehlte Kennung liegt; in Tests eine Attrappe. */
interface HandelnSpeicher {
    suspend fun lesen(): String?

    suspend fun schreiben(id: String?)
}

class HandelnDataStore(private val daten: DataStore<Preferences>) : HandelnSpeicher {
    private val schluessel = stringPreferencesKey("handeln_fuer")

    override suspend fun lesen(): String? = daten.data.first()[schluessel]

    override suspend fun schreiben(id: String?) {
        daten.edit { if (id == null) it.remove(schluessel) else it[schluessel] = id }
    }
}

class Handeln(private val speicher: HandelnSpeicher? = null, ueberall: Boolean = false) {
    private val _ich = MutableStateFlow<Ich?>(null)

    /**
     * Nur bei fester Person (fest): der Kopf geht an jeden Aufruf ausser
     * NIE_KOPF, wie im Web (supabaseFuer). Die Datenbank prueft auch bei
     * plaetze_aktiv, buchungsregeln, belegungsarten_aktiv und verzeichnis die
     * Mitgliedschaft; ein Elternteil ohne eigene liest sie so mit dem Kopf
     * seines Kindes.
     */
    private var ueberall = ueberall

    /** Die letzte Antwort von ich(); null vor dem ersten Laden. */
    val ich: StateFlow<Ich?> = _ich.asStateFlow()

    private val _gewaehlt = MutableStateFlow<String?>(null)

    /** Die gewaehlte Kennung, ungeprueft; erst der Kern entscheidet. */
    val gewaehlt: StateFlow<String?> = _gewaehlt.asStateFlow()

    /**
     * Meldet jeden kuenftigen Wechsel der Person; die Bildschirme laden danach neu.
     * Der Stand beim Abonnieren zaehlt nicht, sonst luede jeder Bildschirm beim Erscheinen doppelt.
     */
    private val _wechsel = MutableStateFlow(0)
    val wechsel: Flow<Int> = _wechsel.asStateFlow().drop(1)

    /** Der Satz der Datenbank, wenn sie den Kopf abgelehnt hat; der Bildschirm zeigt ihn einmal. */
    private val _abgelehnt = MutableStateFlow<String?>(null)
    val abgelehnt: StateFlow<String?> = _abgelehnt.asStateFlow()

    /** Laedt ich() neu; setzt die Sitzung, sobald es einen Client gibt. */
    var ichNeuLaden: suspend () -> Unit = {}

    /** Nach dem Laden von ich(): die gemerkte Wahl dazuholen. */
    suspend fun ichSetzen(neu: Ich?) {
        _ich.value = neu
        if (_gewaehlt.value == null) _gewaehlt.value = speicher?.lesen()
    }

    /** Fuer wen gehandelt wird: die gewaehlte Person, wenn sie erlaubt ist, sonst die eigene. */
    val handelndePerson: IchPerson? get() = _ich.value?.let { IchLogik.gewaehltePerson(it, _gewaehlt.value) }

    /** Wessen Abrechnung gezeigt wird: auch eine Person, fuer die man nur zahlt. */
    val abrechnungsPerson: IchPerson?
        get() {
            val ich = _ich.value ?: return null
            val erlaubt = IchLogik.abrechnungsPersonen(ich)
            return erlaubt.firstOrNull { it.id == _gewaehlt.value } ?: erlaubt.firstOrNull()
        }

    /** Eine andere als die eigene Person ist zum Handeln gewaehlt: dann der Hinweis "Du handelst fuer …". */
    val fuerAndere: IchPerson?
        get() {
            val ich = _ich.value ?: return null
            val p = handelndePerson ?: return null
            val eigene = ich.person?.id ?: return null
            return if (p.id != eigene) p else null
        }

    /** Der Kopf fuer einen Aufruf: abrechnungKopf, handelnKopf oder keiner. */
    fun kopf(rpc: String): Map<String, String> {
        val ich = _ich.value ?: return emptyMap()
        return when (rpc) {
            in ABRECHNUNG_RPCS -> IchLogik.abrechnungKopf(ich, _gewaehlt.value)
            in KOPF_RPCS -> IchLogik.handelnKopf(ich, _gewaehlt.value)
            else -> if (ueberall && rpc !in NIE_KOPF) IchLogik.handelnKopf(ich, _gewaehlt.value) else emptyMap()
        }
    }

    /** Waehlt eine Person aus abrechnungsPersonen; eine fremde wird ignoriert. */
    suspend fun waehlen(id: String) {
        val ich = _ich.value ?: return
        if (IchLogik.abrechnungsPersonen(ich).none { it.id == id }) return
        if (id == _gewaehlt.value) return
        val eigene = ich.person?.id
        _gewaehlt.value = id
        speicher?.schreiben(if (id == eigene) null else id)
        _wechsel.value += 1
    }

    /** "Zurueck zu mir". */
    suspend fun zurueckZuMir() {
        val eigene = _ich.value?.person?.id ?: return zuruecksetzen()
        waehlen(eigene)
    }

    /** Die Wahl vergessen (Abmelden, abgelehnter Kopf). */
    suspend fun zuruecksetzen() {
        val vorher = _gewaehlt.value
        _gewaehlt.value = _ich.value?.person?.id
        speicher?.schreiben(null)
        if (vorher != _gewaehlt.value) _wechsel.value += 1
    }

    /** Beim Abmelden: alles vergessen. */
    suspend fun abmelden() {
        speicher?.schreiben(null)
        _gewaehlt.value = null
        _ich.value = null
        _abgelehnt.value = null
    }

    /**
     * Die Datenbank hat den Kopf abgelehnt (istHandelnAbgelehnt): zurueck auf
     * die eigene Person, ich() neu laden, den Satz der Datenbank zeigen.
     */
    suspend fun kopfAbgelehnt(satz: String) {
        zuruecksetzen()
        _abgelehnt.value = satz
        runCatching { ichNeuLaden() }
    }

    fun abgelehntGezeigt() {
        _abgelehnt.value = null
    }

    companion object {
        /** Fuer Widgets, Push und Tests: nie ein Kopf. */
        val OHNE: Handeln get() = Handeln()

        /**
         * Fest fuer eine Person, ohne Speicher: die Startseite fragt so die
         * Termine jeder vertretenen Person mit ihrem Kopf ab (Teil 22, N-h),
         * ohne die Wahl im Umschalter zu aendern. Eine nicht erlaubte Person
         * faellt wie sonst auf die eigene zurueck.
         */
        suspend fun fest(ich: Ich, personId: String): Handeln = Handeln().also {
            it.ueberall = true
            it.ichSetzen(ich)
            it.waehlen(personId)
        }

        /** Nie mit Kopf, auch nicht bei fester Person: ich() und was ihn ablehnt (app-api.json, kopf.ohne). */
        val NIE_KOPF: Set<String> = setOf("ich", "mandat_erteilen", "kinderzugang_pausieren")

        /**
         * Die RPCs mit "Kopf: ja" in docs/native/app-api.md (app-api.json,
         * kopf.wirkt), ohne die beiden der Abrechnung. Seit Teil 21 (S13)
         * stehen auch kuendigen, kuendigung_zuruecknehmen und
         * meine_zustimmungen im Vertrag.
         */
        val KOPF_RPCS: Set<String> = setOf(
            "anmeldung_aendern", "buchung_anlegen", "buchung_austragen", "buchung_mitspielen",
            "buchung_mitspieler_setzen", "buchung_stornieren", "buchung_suche_setzen", "entnahme_buchen",
            "entnahme_stornieren", "konto_loeschen", "konto_loeschen_pruefen", "mein_arbeitsdienst",
            "mein_kontingent", "mein_onboarding", "mein_profil", "mein_wartelistenplatz",
            "meine_arbeitsstunden", "meine_buchungen", "meine_entnahmen", "meine_getraenke_summe",
            "meine_merkmale", "merkmal_entfernen", "merkmal_setzen", "offene_spiele",
            "onboarding_abschliessen", "onboarding_stammdaten_speichern", "person_aendern",
            "rechtstexte_zustimmen", "tagesplan", "veranstaltung_abmelden", "veranstaltung_anmelden",
            "veranstaltungen_fuer_mich",
            "kuendigen", "kuendigung_zuruecknehmen", "meine_zustimmungen",
            // TCM-97: pruefen die Mitgliedschaft der betroffenen Person (private.ist_mitglied()).
            "belegungsarten_aktiv", "buchungsregeln", "getraenkekarte", "plaetze_aktiv", "verzeichnis",
        )

        /** Kopf aus abrechnungKopf: auch fuer Personen, fuer die man zahlt. */
        val ABRECHNUNG_RPCS: Set<String> = setOf("mein_beitrag", "meine_forderungen")

        /** Rufen die App auf, stehen aber (noch) nicht in app-api.json. Seit Teil 21 (S13) leer. */
        val NICHT_IM_VERTRAG: Set<String> = emptySet()

        /**
         * Ruft die App ohne Kopf auf, stehen aber (noch) nicht in app-api.json
         * (PR, "Fehlt"). Seit Teil 23 (Z-e) leer: kinderzugang_pausieren steht
         * im Vertrag, ohne Kopf, das Kind kommt als Parameter.
         */
        val OHNE_KOPF_NICHT_IM_VERTRAG: Set<String> = emptySet()
    }
}
