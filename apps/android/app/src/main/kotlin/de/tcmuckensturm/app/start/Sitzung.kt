/*
 * Sitzung und Weiche der App
 *
 * Haelt den Supabase-Client, hoert auf An- und Abmeldung und legt danach
 * fest, welcher Bildschirm zu sehen ist (StartLogik). An- und Abmelden laufen
 * nur hier durch - so gibt es fuer beides genau eine Stelle. Wie
 * App/Sitzung.swift der iOS-App.
 *
 * Dazu der Link aus der E-Mail (Einladung, Passwort vergessen): Solange einer
 * offen ist, liegt "Passwort festlegen" ueber der Weiche (PasswortAblauf).
 *
 * Lebt so lange wie die App (TcmApp), nicht wie ein Bildschirm.
 */

package de.tcmuckensturm.app.start

import de.tcmuckensturm.app.bildschirme.plaetze.Hinweis
import de.tcmuckensturm.app.daten.Meldung
import de.tcmuckensturm.app.daten.Pushdaten
import de.tcmuckensturm.app.daten.Startdaten
import de.tcmuckensturm.app.daten.Zugangsdaten
import de.tcmuckensturm.app.daten.authFehlerForm
import de.tcmuckensturm.app.push.PushZentrale
import de.tcmuckensturm.kern.Anmeldefehler
import de.tcmuckensturm.kern.AuthFehlerForm
import de.tcmuckensturm.kern.Ich
import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.auth.OtpType
import io.github.jan.supabase.auth.SignOutScope
import io.github.jan.supabase.auth.auth
import io.github.jan.supabase.auth.providers.builtin.Email
import io.github.jan.supabase.auth.status.SessionStatus
import kotlin.coroutines.cancellation.CancellationException
import kotlin.random.Random
import kotlin.time.Clock
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.async
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.transform
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/** Was "Passwort festlegen" gerade zeigt. */
sealed interface PasswortZustand {
    /** Ein anderes Konto ist angemeldet - erst fragen. */
    data class Rueckfrage(val email: String?) : PasswortZustand

    /** Der Link wird eingeloest. */
    data object Laden : PasswortZustand

    /** Bereit fuer das neue Passwort; `konto` ist die Adresse, fuer die es gilt. */
    data class Bereit(val konto: String?, val nutzerId: String?) : PasswortZustand

    data class Fehler(val text: String) : PasswortZustand
}

class Sitzung(
    val umgebung: Umgebung,
    val client: SupabaseClient,
    private val scope: CoroutineScope,
    /** Meldet beim Abmelden das Geraet fuer Push ab; null in Tests. */
    private val push: PushZentrale? = null,
    /** Nach jedem Abmelden: die Widgets vergessen alles (WidgetBruecke.vergessen). */
    private val nachAbmelden: suspend () -> Unit = {},
) {
    private val _ich = MutableStateFlow<Ich?>(null)

    /** Die letzte Antwort von ich(); null vor dem ersten Laden und nach dem Abmelden. */
    val ich: StateFlow<Ich?> = _ich.asStateFlow()

    private val _ziel = MutableStateFlow<StartZiel>(StartZiel.Laden)
    val ziel: StateFlow<StartZiel> = _ziel.asStateFlow()

    /** Wessen Sitzung gerade gilt: die Nutzer-ID, abgemeldet null. Scheitert nur das Erneuern, bleibt es dabei. */
    internal val konto: Flow<String?> = client.auth.sessionStatus
        .filter { it is SessionStatus.NotAuthenticated || (it is SessionStatus.Authenticated && it.session.user != null) }
        .map { (it as? SessionStatus.Authenticated)?.session?.user?.id }
        .distinctUntilChanged()

    private val _anmeldungBereit = MutableStateFlow(false)

    /**
     * Entschieden ist, dass es bei der Anmeldung bleibt: Auf einen Wechsel wartet dort nichts mehr. Haengt
     * nicht am Wechsel von [ziel], denn eine neue Sitzung kann gleich wieder enden, waehrend die Anmeldung
     * laengst wieder dasteht.
     */
    val anmeldungBereit: StateFlow<Boolean> = _anmeldungBereit.asStateFlow()

    /**
     * Wartet, bis entschieden ist, dass es bei der Anmeldung bleibt. Endet eine neue Sitzung sofort wieder, sieht der
     * Beobachter in [starten] sie womoeglich gar nicht und meldet nichts. Dann zaehlt, dass niemand angemeldet ist.
     */
    suspend fun bleibtBeiDerAnmeldung() {
        combine(_anmeldungBereit, client.auth.sessionStatus) { bereit, status ->
            bereit || (status is SessionStatus.NotAuthenticated && _ziel.value == StartZiel.Anmelden)
        }.first { it }
    }

    /** Der offene Link aus der E-Mail; null, solange keiner offen ist. */
    private val _passwort = MutableStateFlow<PasswortZustand?>(null)
    val passwort: StateFlow<PasswortZustand?> = _passwort.asStateFlow()

    /** Ein Ergebnis, dessen Seite schon weg ist. Mit gesehenem Haken liest es TalkBack nur noch vor. */
    private val _meldung = MutableStateFlow<Hinweis?>(null)
    val meldung: StateFlow<Hinweis?> = _meldung.asStateFlow()

    fun melden(hinweis: Hinweis) {
        _meldung.value = hinweis
    }

    fun gemeldet() {
        _meldung.value = null
    }

    private var beobachter: Job? = null

    /** Zaehlt Entscheidungen mit; eine aeltere, die spaeter fertig wird, verfaellt. */
    private var runde = 0

    /** Der Link, ueber den noch die Rueckfrage entscheidet. */
    private var offenerLink: LinkInhalt? = null

    // Zufaelliger Anfang: Ab 0 traefe der erste Link nach einem Prozessende auf den gespeicherten Bildschirm des alten.
    private val _linkRunde = MutableStateFlow(Random.nextInt())

    /** Wie `runde`, fuer Links: oeffnet jemand einen neuen, verfaellt alles vom alten, auch die Eingaben. */
    val linkRunde: StateFlow<Int> = _linkRunde.asStateFlow()

    /** Der Link, der gerade eingeloest wird; ein neuer bricht ihn ab. */
    private var einloesung: Job? = null

    /**
     * Anmelden, Einloesen, Speichern und Abmelden schreiben alle die Sitzung, supabase-kt aber erst mit der Antwort.
     * Gleichzeitig gewaenne die spaetere Antwort statt des neueren Links, und das neue Passwort gaelte fuer das
     * falsche Konto. Deshalb strikt der Reihe nach, wie in iOS, und jeder Schritt hat eine Frist, damit keiner die
     * naechsten aufhaelt. Wer aus einem Schritt heraus einen weiteren anstellt, wartet auf sich selbst.
     */
    private val reihe = Mutex()

    /** Geht der Bildschirm, bevor der Schritt dran ist, entfaellt er. Danach laeuft er zu Ende, ohne den Aufrufer. */
    private suspend fun <T> nacheinander(schritt: suspend () -> T): T {
        val ergebnis = reihe.withLock { withContext(NonCancellable) { schritt() } }
        currentCoroutineContext().ensureActive()
        return ergebnis
    }

    /** Startet die Beobachtung. Der erste Stand nach dem Laden meldet die gespeicherte Sitzung. */
    fun starten() {
        if (beobachter != null) return
        beobachter = scope.launch {
            var zuletzt: String? = null
            client.auth.sessionStatus
                .transform { status ->
                    val angemeldet = angemeldet(status) ?: return@transform
                    val nutzer = (status as? SessionStatus.Authenticated)?.session?.user?.id
                    // Folgt ein Konto direkt auf ein anderes, kam die Abmeldung dazwischen hier nur nicht an.
                    if (nutzer != null && zuletzt != null && nutzer != zuletzt) emit(false)
                    zuletzt = if (angemeldet) nutzer ?: zuletzt else null
                    emit(angemeldet)
                }
                // Token erneuert, Nutzer geaendert usw.: kein Wechsel des Bildschirms.
                .distinctUntilChanged()
                .collect { angemeldet ->
                    runde += 1
                    if (angemeldet) {
                        // Hier darauf zu warten, verpasste den Wechsel zum naechsten Konto.
                        val meine = runde
                        scope.launch { entscheiden(meine) }
                    } else {
                        val neu = StartLogik.nachAbmelden(_ziel.value)
                        _ziel.value = neu
                        _anmeldungBereit.value = neu == StartZiel.Anmelden
                        _ich.value = null
                        nachAbmelden()
                    }
                }
        }
    }

    /** null: noch nicht entschieden. Scheitert nur das Erneuern (kein Netz), bleibt man angemeldet. */
    private fun angemeldet(status: SessionStatus): Boolean? = when (status) {
        SessionStatus.Initializing -> null
        is SessionStatus.Authenticated, is SessionStatus.RefreshFailure -> true
        is SessionStatus.NotAuthenticated -> false
    }

    private suspend fun entscheiden(meine: Int) {
        val ich = Zugangsdaten(client).ichOderNull()
        if (meine != runde) return
        _ich.value = ich
        val neu = StartLogik.ziel(angemeldet = true, ich = ich)
        _ziel.value = neu
        // Wie kein-zugang.tsx: abmelden, damit der naechste Start bei der Anmeldung beginnt.
        if (neu is StartZiel.KeinZugang) abmelden()
    }

    /**
     * Fragt ich() und merkt sich die Antwort; wirft eine Meldung. Wie in iOS bleibt der Bildschirm dabei stehen: Eine
     * Antwort von unterwegs soll niemanden aus den Tabs holen.
     */
    suspend fun ladeIch(): Ich {
        val meine = runde
        val frage = ++gefragt
        // Nicht im scope der Seite: Ohne Mitgliedschaft lehnt die Datenbank deren uebrige Fragen ab, und sie bricht alles ab.
        return scope.async {
            Zugangsdaten(client).ich().also {
                // Inzwischen abgemeldet, ein anderes Konto oder schon juenger beantwortet: Die Antwort gilt nicht mehr.
                if (meine == runde && frage > beantwortet) {
                    beantwortet = frage
                    // Ohne Zugang heisst nicht "kein Mitglied": Was nicht geht, sagt dann weiter die Datenbank.
                    _ich.value = it.takeIf { ich -> ich.zugang }
                }
            }
        }.await()
    }

    /** Die letzte Frage von [ladeIch] und die juengste, deren Antwort gilt: Mehrere Seiten fragen zugleich. */
    private var gefragt = 0
    private var beantwortet = 0

    /** Fuer die Seiten der Tabs: Fragt eine ich(), kennen danach alle die Antwort. */
    val startdaten = Startdaten(client, ::ladeIch)

    /**
     * Fiel ich() beim Start aus: ein Versuch jetzt und einer, sobald die Sitzung wieder gilt. Solange supabase-kt sie
     * noch laedt oder erneuert, fragte die App ohne Anmeldung.
     */
    suspend fun ichNachholen() {
        client.auth.sessionStatus.filter { it is SessionStatus.Authenticated && _ich.value == null }.collect {
            try {
                ladeIch()
            } catch (_: Meldung) {
                // Bleibt offen bis zum naechsten Anlass.
            }
        }
    }

    // ---- An- und Abmelden ---------------------------------------------------

    /**
     * Meldet an. Gibt bei Erfolg null zurueck, sonst die Meldung fuer die Anzeige.
     * Den Bildschirm wechselt danach die Weiche (sessionStatus).
     */
    suspend fun anmelden(email: String, passwort: String): Meldung? = try {
        reihe.withLock {
            sitzungHolen {
                client.auth.signInWith(Email) {
                    this.email = email.trim()
                    this.password = passwort
                }
            }
            // Ist die Sitzung schon wieder beendet, kommt auch kein Wechsel.
            if (client.auth.currentSessionOrNull() != null) _anmeldungBereit.value = false
        }
        null
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        // Zu viele Versuche: Auch wenn das nur ein Proxy sagt, heisst es warten und nicht "Erneut versuchen".
        val form = authFehlerForm(e).let { if (it.status == 429) it.copy(ohneAntwort = false) else it }
        Meldung.ausAuth(Anmeldefehler.anmeldeFehlerText(form), form)
    }

    /**
     * Holt eine Sitzung, laengstens [FRIST]. supabase-kt legt sie erst ab und meldet dann an; dazwischen abgebrochen
     * (Frist vorbei, verworfen), kaeme sie beim naechsten Start wieder.
     */
    private suspend fun <T> sitzungHolen(arbeit: suspend () -> T): T = mitFrist(FRIST) {
        try {
            arbeit()
        } catch (e: CancellationException) {
            withContext(NonCancellable) { if (client.auth.currentSessionOrNull() == null) client.auth.clearSession() }
            throw e
        }
    }

    /** Zaehlt erledigte Abmeldungen mit: Ohne eine endete die Sitzung von selbst, und das Geraet ist noch angemeldet. */
    private var abmeldungen = 0

    /** Die eine Stelle zum Abmelden. */
    suspend fun abmelden() {
        val bisher = abmeldungen
        val gemeint = kontoAufDemGeraet()
        nacheinander {
            val jetzt = kontoAufDemGeraet()
            // Meldete inzwischen ein Link ein anderes Konto an, gilt das nicht ihm. Ist nach einer Abmeldung niemand mehr
            // da, war es ein zweiter Tipp. Sonst wie supabase-js und supabase-swift: alle Sitzungen des Kontos beenden.
            val offen = if (jetzt == null) bisher == abmeldungen else jetzt == gemeint
            if (gemeint == null || offen) abmeldenJetzt(SignOutScope.GLOBAL)
        }
    }

    /** Die Nutzer-ID, auch solange supabase-kt niemanden nennt (Rueckkehr in die App, Erneuern gescheitert). */
    private suspend fun kontoAufDemGeraet(): String? =
        (client.auth.currentSessionOrNull() ?: client.auth.sessionManager.loadSessionOrNull())?.user?.id

    /** Nur innerhalb eines Schritts der [reihe]. */
    private suspend fun abmeldenJetzt(umfang: SignOutScope) {
        // Vorher das Geraet abmelden (push_geraet_abmelden), solange die Sitzung noch gilt -
        // sonst bekommt es weiter die Nachrichten des Vorbesitzers (wie meldeGeraetAb in push.ts).
        if (push == null) sitzungBeenden(umfang) else push.abmelden(Pushdaten(client)) { sitzungBeenden(umfang) }
        abmeldungen++
    }

    private suspend fun sitzungBeenden(umfang: SignOutScope) {
        try {
            mitFrist(ABMELDE_FRIST) { client.auth.signOut(umfang) }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            // Kein Netz oder Server gestoert: abgemeldet ist man trotzdem.
            client.auth.clearSession()
        }
    }

    // ---- Passwort vergessen und setzen --------------------------------------

    /**
     * Fordert den Link zum Neusetzen an. Gibt bei Erfolg null zurueck, sonst die
     * Meldung fuer die Anzeige. Erfolg heisst nur "abgeschickt": ob es die Adresse
     * gibt, verraet die Antwort nicht.
     */
    suspend fun passwortLinkAnfordern(email: String): Meldung? = try {
        client.auth.resetPasswordForEmail(email.trim(), redirectUrl = umgebung.passwortRueckleitung)
        null
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        // Kein Netz oder Server gestoert: sonst wartet jemand auf eine Mail, die
        // nie verschickt wurde (U19). "Zu viele Versuche" dagegen nicht - das
        // meldet Auth nur fuer Adressen, die es gibt.
        val form = authFehlerForm(e)
        Anmeldefehler.stoerungText(form)
            ?.takeIf { it != Anmeldefehler.ZU_VIELE_VERSUCHE }
            ?.let { Meldung.ausAuth(it, form) }
    }

    /**
     * Ein Link aus einem Intent: nimmt Links nach passwort-setzen an. Gibt
     * false zurueck, wenn der Link nicht hierher gehoert.
     */
    fun linkOeffnen(adresse: String): Boolean {
        val link = Passwortlink.auswerten(adresse) ?: return false
        _linkRunde.value += 1
        einloesung?.cancel()
        // Was vom alten Link noch zu melden war, stuende sonst ueber dem neuen.
        _meldung.value = null
        offenerLink = link
        ausfuehren(PasswortAblauf.beimOeffnen(link, angemeldetesKonto()))
        return true
    }

    /** "Fortfahren" in der Rueckfrage: abmelden, dann den Link einloesen. */
    fun linkBestaetigen() {
        if (_passwort.value !is PasswortZustand.Rueckfrage) return
        ausfuehren(PasswortAblauf.nachBestaetigung)
    }

    /** "Abbrechen" in der Rueckfrage, "Zurueck" oder fertig: den Link verwerfen, zurueck in die Weiche. */
    fun passwortSchliessen() {
        _linkRunde.value += 1
        einloesung?.cancel()
        offenerLink = null
        if (!reihe.isLocked) {
            _passwort.value = null
            return
        }
        // Laeuft noch ein Schritt (Speichern, Abmelden), entscheidet erst sein Ausgang, wohin es geht.
        _passwort.value = PasswortZustand.Laden
        val meine = _linkRunde.value
        scope.launch { reihe.withLock { if (meine == _linkRunde.value) _passwort.value = null } }
    }

    /**
     * Speichert das neue Passwort. Gibt bei Erfolg null zurueck, sonst die Meldung fuer die Anzeige.
     * `imKonto`: aus dem Konto statt aus einem Mail-Link (andere Meldung ohne Sitzung).
     */
    suspend fun passwortSpeichern(neu: String, imKonto: Boolean = false): Meldung? {
        var gesendet = false
        // Ging das neue Passwort nicht hinaus, gilt es auch ohne Antwort sicher noch nicht.
        fun meldung(form: AuthFehlerForm) =
            Meldung.ausAuth(Anmeldefehler.passwortFehlerText(form, imKonto), form.copy(ohneAntwort = form.ohneAntwort && gesendet))
        return try {
            val genannt = (_passwort.value as? PasswortZustand.Bereit)?.nutzerId
            nacheinander {
                val sitzung = client.auth.currentSessionOrNull()
                if (client.auth.sessionStatus.value is SessionStatus.RefreshFailure) {
                    // Abgelaufen, und das Erneuern bekam bisher keine Antwort: Angemeldet ist man trotzdem.
                    meldung(AuthFehlerForm(ohneAntwort = true))
                } else if (sitzung == null || (genannt != null && sitzung.user?.id != genannt)) {
                    // Ohne Sitzung fragt supabase-kt mit dem oeffentlichen Schluessel und Auth
                    // antwortet 403 bad_jwt - also gar nicht erst fragen, sondern sagen, was
                    // fehlt: ein neuer Link bzw. neu anmelden (wie session_not_found).
                    // Ebenso, wenn sie nicht dem Konto gehoert, das der Bildschirm nennt.
                    meldung(AuthFehlerForm(code = "session_not_found"))
                } else {
                    mitFrist(FRIST) {
                        // updateUser erneuerte auch selbst, verschwiege aber, woran es scheitert.
                        if (sitzung.expiresAt <= Clock.System.now()) client.auth.refreshCurrentSession()
                        gesendet = true
                        client.auth.updateUser { password = neu }
                    }
                    null
                }
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            meldung(authFehlerForm(e))
        }
    }

    private fun angemeldetesKonto(): AngemeldetesKonto? {
        val nutzer = client.auth.currentSessionOrNull()?.user ?: return null
        return AngemeldetesKonto(nutzerId = nutzer.id.lowercase(), email = nutzer.email)
    }

    private fun ausfuehren(schritt: PasswortAblauf.Schritt) {
        when (schritt) {
            is PasswortAblauf.Schritt.Rueckfrage -> _passwort.value = PasswortZustand.Rueckfrage(schritt.email)
            PasswortAblauf.Schritt.EigenesKonto -> {
                offenerLink = null
                _passwort.value = client.auth.currentUserOrNull().let { PasswortZustand.Bereit(it?.email, it?.id) }
            }
            is PasswortAblauf.Schritt.Fehler -> {
                offenerLink = null
                _passwort.value = PasswortZustand.Fehler(schritt.text)
            }
            is PasswortAblauf.Schritt.Einloesen -> {
                val link = offenerLink ?: return
                offenerLink = null
                _passwort.value = PasswortZustand.Laden
                val meine = _linkRunde.value
                einloesung = scope.launch { reihe.withLock { einloesen(link, schritt.abmelden, meine) } }
            }
        }
    }

    private suspend fun einloesen(link: LinkInhalt, vorherAbmelden: Boolean, meine: Int) {
        val auth = client.auth
        try {
            // Nie zwei Konten zugleich. Nur auf diesem Geraet (app-api.md): Gehoert der Link demselben Konto, beendete
            // ein GLOBAL, das erst nach der Frist ankommt, auch die neue Sitzung.
            if (vorherAbmelden) withContext(NonCancellable) { abmeldenJetzt(SignOutScope.LOCAL) }
            val gespeichert = auth.sessionManager.loadSessionOrNull()
            // Waehrend des Wartens kam ein neuer Link oder "Zurueck": Dieser verfaellt uneingeloest.
            if (meine != _linkRunde.value) return
            if (gespeichert != null) {
                // Beim Start, bei der Rueckkehr in die App und wenn das Erneuern scheitert, nennt supabase-kt niemanden,
                // obwohl jemand angemeldet ist. Auch dann erst fragen (PasswortAblauf).
                offenerLink = link
                _passwort.value = PasswortZustand.Rueckfrage(gespeichert.user?.email)
                return
            }
            val nutzer = sitzungHolen {
                when (link) {
                    is LinkInhalt.Token -> {
                        val art = if (link.typ == LinkTyp.INVITE) OtpType.Email.INVITE else OtpType.Email.RECOVERY
                        auth.verifyEmailOtp(type = art, tokenHash = link.tokenHash)
                    }
                    // Uebergang, bis die Cloud-Vorlagen token_hash schicken (S20). importAuthToken erneuerte erst
                    // hinterher, an der Reihe vorbei, und bis dahin gaelte noch niemand oder das Konto davor.
                    is LinkInhalt.Fragment -> auth.importSession(auth.refreshSession(link.refreshToken))
                    LinkInhalt.Ungueltig, LinkInhalt.Ohne -> error("Kein Link zum Einloesen")
                }
                auth.currentUserOrNull()
            }
            if (meine != _linkRunde.value) return
            _passwort.value = PasswortZustand.Bereit(nutzer?.email, nutzer?.id)
        } catch (e: Zeitueberschreitung) {
            if (meine != _linkRunde.value) return
            _passwort.value = PasswortZustand.Fehler(PasswortAblauf.einloeseFehlerText(null, zeitUeberschritten = true))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            if (meine != _linkRunde.value) return
            _passwort.value = PasswortZustand.Fehler(PasswortAblauf.einloeseFehlerText(authFehlerForm(e)))
        }
    }

    /**
     * Das Onboarding ist fertig (oder gar nicht noetig, etwa beim Kiosk): in
     * die Tabs. Vorher laedt die Sitzung ich() neu, denn mit dem Abschluss
     * aendert sich etwa `mitglied` - Plaetze und Getraenke lesen es aus
     * `ich` (wie ladeIch() in iOS, TCM-114). Das Ziel entscheidet die
     * Antwort aber nicht: meldete sie das Onboarding noch als offen, pendelte
     * die Weiche sonst zwischen Onboarding und Tabs. Scheitert das Nachladen,
     * bleibt der bisherige Stand, und es geht trotzdem in die Tabs.
     */
    fun onboardingVerlassen() {
        if (_ziel.value != StartZiel.Onboarding) return
        runde += 1
        val meine = runde
        scope.launch {
            val neu = Zugangsdaten(client).ichOderNull()
            if (meine != runde) return@launch
            if (neu != null) _ich.value = neu
            _ziel.value = StartZiel.Tabs
        }
    }

    /** Von "Kein Zugang" zurueck zur Anmeldung. */
    fun zurAnmeldung() {
        runde += 1
        _ziel.value = StartZiel.Anmelden
        _anmeldungBereit.value = true
    }

    companion object {
        /** Laenger wartet niemand vor einem Ladekreis (wie FRIST_MS in passwort-setzen.tsx). */
        val FRIST = 15.seconds

        /** Abmelden beim Server, wie in iOS: kuerzer, weil ein neuer Link darauf wartet. Danach gilt es auf dem Geraet. */
        val ABMELDE_FRIST = 5.seconds
    }
}
