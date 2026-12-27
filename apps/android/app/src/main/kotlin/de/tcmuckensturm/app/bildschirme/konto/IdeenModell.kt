/*
 * Ideen (TCM-103): Laden, Sortieren, Abstimmen und Einreichen
 *
 * Das Modell haelt die Liste der gewaehlten Sortierung. Ein Tipp aufs Herz
 * wechselt Zahl und Zustand sofort (IdeenLogik.umschalten); antwortet die
 * Datenbank, gilt ihre Zahl, lehnt sie ab, geht die Idee auf den alten Stand
 * und der Satz der Datenbank erscheint als Rueckmeldung (wie "Mitspielen" auf
 * Plaetze). Solange eine Stimme unterwegs ist, nimmt dieselbe Idee keinen
 * weiteren Tipp an.
 */

package de.tcmuckensturm.app.bildschirme.konto

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import de.tcmuckensturm.app.bildschirme.plaetze.Hinweis
import de.tcmuckensturm.app.daten.Idee
import de.tcmuckensturm.app.daten.IdeenQuelle
import de.tcmuckensturm.app.daten.IdeenSortierung
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.RueckmeldungsArt
import de.tcmuckensturm.app.daten.Schreibergebnis
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class IdeenZustand(
    val sortierung: IdeenSortierung = IdeenSortierung.BELIEBT,
    /** null, bis zum ersten Mal geladen ist. */
    val ideen: List<Idee>? = null,
    /** Der Ladefehler; steht schon eine Liste da, bleibt sie stehen. */
    val fehler: String? = null,
    /** Ziehen zum Aktualisieren oder "Erneut versuchen" laeuft. */
    val aktualisiert: Boolean = false,
    /** Ideen, deren Stimme gerade unterwegs ist. */
    val unterwegs: Set<String> = emptySet(),
    /** Rueckmeldung fuer die Snackbar: abgelehnte Stimme oder "Danke …". */
    val meldung: Hinweis? = null,
)

class IdeenModell(
    private val quelle: IdeenQuelle,
    /** In den Tests ein eigener Bereich; sonst viewModelScope. */
    private val bereich: CoroutineScope? = null,
) : ViewModel() {
    private val scope: CoroutineScope get() = bereich ?: viewModelScope

    private val _zustand = MutableStateFlow(IdeenZustand())
    val zustand: StateFlow<IdeenZustand> = _zustand.asStateFlow()

    private var laden: Job? = null

    /** Beim Erscheinen: das erste Mal laden, danach still nachladen. */
    fun erscheinen() = laden(vonHand = false)

    /** Herunterziehen und "Erneut versuchen". */
    fun vonHand() = laden(vonHand = true)

    fun sortieren(neu: IdeenSortierung) {
        if (neu == _zustand.value.sortierung) return
        _zustand.update { it.copy(sortierung = neu) }
        laden(vonHand = false)
    }

    private fun laden(vonHand: Boolean) {
        val sortierung = _zustand.value.sortierung
        if (vonHand) _zustand.update { it.copy(aktualisiert = true) }
        val vorher = laden
        laden = scope.launch {
            try {
                val liste = quelle.ideen(sortierung)
                _zustand.update { if (it.sortierung == sortierung) it.copy(ideen = liste, fehler = null, aktualisiert = false) else it }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Meldung) {
                _zustand.update { it.copy(fehler = e.text, aktualisiert = false) }
            }
        }
        // Erst jetzt: Wer auf den alten Lauf wartet (einreichen), findet schon den neuen vor.
        vorher?.cancel()
    }

    /** Der Tipp aufs Herz: sofort umschalten, dann fragen, bei Ablehnung zurueck. */
    fun stimme(id: String) {
        val z = _zustand.value
        val vorher = z.ideen?.firstOrNull { it.id == id } ?: return
        if (id in z.unterwegs) return
        val dafuer = vorher.meineStimme != true
        _zustand.update { it.copy(ideen = it.ideen?.let { l -> IdeenLogik.umschalten(l, id) }, unterwegs = it.unterwegs + id) }
        scope.launch {
            val r = quelle.stimmeSetzen(id, dafuer)
            _zustand.update {
                val liste = it.ideen.orEmpty()
                when (r) {
                    is Schreibergebnis.Ok -> it.copy(ideen = IdeenLogik.bestaetigt(liste, id, dafuer, r.wert), unterwegs = it.unterwegs - id)
                    is Schreibergebnis.Fehler -> it.copy(
                        ideen = IdeenLogik.zurueck(liste, vorher),
                        unterwegs = it.unterwegs - id,
                        meldung = Hinweis(false, r.meldung),
                    )
                }
            }
        }
    }

    /**
     * Fuer das Blatt: senden und das Ergebnis zurueckgeben. Die Liste laedt gleich neu, auch ohne Antwort: Der Grund
     * schickt dorthin, und dann steht schon da, was vielleicht doch angekommen ist.
     */
    suspend fun einreichen(art: RueckmeldungsArt, titel: String, beschreibung: String?): Schreibergebnis<String> {
        val r = quelle.einreichen(art, titel, beschreibung)
        val ohneAntwort = r is Schreibergebnis.Fehler && r.ohneAntwort
        if (art == RueckmeldungsArt.IDEE && (ohneAntwort || r is Schreibergebnis.Ok)) {
            laden(vonHand = false)
            // Ein juengeres Laden bricht dieses ab; dann zaehlt das juengere.
            if (ohneAntwort) while (laden?.isActive == true) laden?.join()
        }
        return r
    }

    /** Der Dank, wenn das Blatt zugeht. */
    fun melden(h: Hinweis) {
        _zustand.update { it.copy(meldung = h) }
    }

    fun gemeldet(h: Hinweis) {
        _zustand.update { if (it.meldung == h) it.copy(meldung = null) else it }
    }
}
