/*
 * Was im Onboarding und unter den Tabs laeuft, gehoert dem angemeldeten Konto
 *
 * Die Modelle der Seiten haengen sonst an der Activity und ueberleben einen
 * Kontowechsel (Link aus der E-Mail): Das naechste Konto saehe ihren Stand, und
 * was sie noch vorhatten - nachsehen und dann schreiben, nach dem Loeschen
 * abmelden -, traefe es, denn die Verbindung nimmt immer den Zugang, der gerade
 * gilt.
 */

package de.tcmuckensturm.app.start

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelStore
import androidx.lifecycle.ViewModelStoreOwner
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.LocalViewModelStoreOwner
import androidx.lifecycle.viewmodel.compose.viewModel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.launch

/** Traegt die Modelle, bis sich ihr Konto abmeldet; dann bricht ab, was in ihnen noch laeuft. Drehen aendert nichts. */
internal class Kontobereich(konto: Flow<String?>) : ViewModel(), ViewModelStoreOwner {
    override val viewModelStore = ViewModelStore()

    private var fuer: String? = null
    private var vorbei = false

    /** Zaehlt hoch, wenn die Seiten noch zu sehen sind und mit neuen Modellen von vorn anfangen muessen. */
    var anfang by mutableIntStateOf(0)
        private set

    /** Blenden die Seiten beim Abmelden noch aus, fingen sie ohne ihre Modelle sichtbar von vorn an. */
    var zuSehen = false
        set(wert) {
            field = wert
            aufraeumen()
        }

    init {
        viewModelScope.launch {
            konto.collect { jetzt ->
                if (jetzt == null || (fuer != null && jetzt != fuer)) vorbei = true
                fuer = jetzt
                // Das naechste Konto wartet nicht auf das Ausblenden: Es saehe den alten Stand, und der schriebe noch.
                if (vorbei && zuSehen && jetzt != null) {
                    anfang++
                    vorbei = false
                    leeren()
                }
                aufraeumen()
            }
        }
    }

    private fun aufraeumen() {
        if (!vorbei || zuSehen) return
        vorbei = false
        leeren()
    }

    /**
     * Wer auf ein anderes Modell wartet, laeuft mit dessen Ende weiter - ohne die Coroutine hier sofort, noch bevor er
     * selbst an der Reihe ist, und schriebe dann doch. In ihr kommt er erst danach dran und bricht ab.
     */
    private fun leeren() {
        CoroutineScope(Dispatchers.Main.immediate).launch { viewModelStore.clear() }
    }

    override fun onCleared() = leeren()
}

/**
 * `inhalt` mit Modellen, die nur fuer das angemeldete Konto gelten. Jeder `name` hat seinen eigenen Bereich: Vom
 * Onboarding in die Tabs blenden beide kurz zugleich, und das Ende des einen gilt nicht dem anderen.
 */
@Composable
internal fun ImKonto(name: String, konto: Flow<String?>, inhalt: @Composable () -> Unit) {
    val bereich = viewModel(key = name) { Kontobereich(konto) }
    DisposableEffect(bereich) {
        bereich.zuSehen = true
        onDispose { bereich.zuSehen = false }
    }
    key(bereich.anfang) { CompositionLocalProvider(LocalViewModelStoreOwner provides bereich, content = inhalt) }
}
