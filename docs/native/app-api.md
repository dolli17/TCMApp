# API-Vertrag der App

Stand: 16.12.2026 (TCM-97: Kopf bei den RPCs, die die Mitgliedschaft prüfen), neues Datenmodell (Umbau Phase 2). Quelle der Liste: die frühere Expo-App in `apps/mobile` (bis Commit 9097399 in der Git-Historie), je alte RPC der neue Name nach `docs/umbau/funktionen.md`.

Hier steht, was die Apps mit Supabase sprechen: 62 RPCs, 6 RPCs als Ersatz der früheren Tabellenzugriffe, der Kopf `x-tcm-person`, die Edge Function `member-login` (Aktion `kind_einladen`), ein Realtime-Kanal und die Auth-Aufrufe. Direkt auf Tabellen greifen die Apps nicht zu. Fahrplan: [`native-apps.md`](../native-apps.md).

**Maschinenlesbar:** [`app-api.json`](app-api.json). Sie enthält Parameter und Rückgaben jeder RPC und die Werte der Enums. Erzeugt wird sie aus `packages/core/src/database.types.ts` mit `pnpm --filter @tcm/core build:app-api`. Der Test `packages/core/src/app-api.test.ts` prüft, dass sie aktuell ist. Braucht eine App eine neue RPC, kommt sie von Hand in `packages/core/scripts/app-api.ts`.

## Grundsätze

- **Alles läuft als angemeldete Person** (Publishable Key plus Sitzungs-JWT). Was jemand darf, entscheiden RLS und die RPCs, nie die App. Die App blendet nur aus, was die Datenbank ohnehin ablehnen würde (`bookingActions`, `canStartAt`, siehe `packages/core/golden/`).
- **Lesen und Schreiben nur über RPCs.** Die Felder heißen wie in der Datenbank.
- **Zeitpunkte** gehen als ISO-8601 mit Zone hinaus (`toISOString()`, also UTC). Tage (`p_tag`, `p_gueltig_ab`) gehen als `JJJJ-MM-TT`, Uhrzeiten (`p_beginn`) als `HH:MM`. Tag und Minute werden immer in Europe/Berlin zu einem Zeitpunkt (`berlinTime`), nie in der Zeitzone des Geräts.
- **Rückgaben:** `setof`/`returns table` kommt als Liste. Bei Funktionen, die genau eine Zeile liefern (`mein_kontingent`, `buchungsregeln`), nimmt die App die erste Zeile. `void` liefert nichts.
- **Json:** RPCs, die `jsonb` liefern, liest der Kern mit einem Leser `xLesen(json)`, der nie wirft (Spalte „Rückgabe“). Ein Beispiel jeder Antwort liegt unter `packages/core/src/beispiele/`. Die Apps bauen die Leser nach.
- **Nullbarkeit:** Die generierten Typen sagen bei Rückgabespalten von RPCs nichts Verlässliches über `null`. Die Modelle der Apps machen deshalb jede Rückgabespalte optional, die nicht offensichtlich Pflicht ist (Kennungen, Zeitpunkte).
- **Optionale Parameter** (`p_titel?` in der JSON) lässt die App weg, statt `null` zu schicken. Ein fehlender Parameter nimmt den Standardwert der Funktion.

## Der Kopf `x-tcm-person`

Ein Elternteil handelt für ein vertretenes Kind, indem die App den Kopf `x-tcm-person: <uuid>` mitschickt. Die Personen für den Umschalter liefert `ich()` in `personen` (`art`: `selbst` oder `vertretung`).

- Gesetzt wird der Kopf, solange im Umschalter ein Kind gewählt ist. `ich()` läuft immer ohne ihn.
- Ohne Kopf gilt die angemeldete Person. Mit einer Person, für die man handeln darf, gilt diese. Mit irgendetwas anderem (fremde Person, keine UUID) lehnt die Datenbank ab (`42501`, „Für diese Person darfst du nicht handeln.“). Einen stillen Rückfall auf die eigene Person gibt es nicht.
- Wirkung hat der Kopf nur bei den RPCs mit „ja“ in der Spalte „Kopf“ unten. Alle anderen lesen nur die angemeldete Person. `mein_beitrag` und `meine_forderungen` nehmen außer den vertretenen Personen auch die, für die man zahlt (`art` `zahler`, `private.abrechnung_fuer`); den Kopf dafür baut `abrechnungKopf` in `ich.ts`, für alle anderen `handelnKopf`. `mandat_erteilen` lehnt den Kopf ab: Für Kinder zahlt der Elternteil über sein eigenes Mandat. `kinderzugang_pausieren` läuft ohne Kopf, das Kind steht im Parameter `p_person_id`.
- Minderjährige mit eigenem Zugang dürfen nur, was `minderjaehrige.erlaubt` freigibt (`plaetze_buchen`, `getraenke`, `veranstaltungen`).

## Fehler

Jeder Fehler geht durch `translateDbError` (`packages/core/src/errors.ts`, Golden File `translateDbError.json`). Was dort herauskommt, zeigt die App unverändert an. Die Regeln in Kürze:

1. Kein Netz (`fetch failed`, `Network request failed`, `ECONNREFUSED` …): „Keine Verbindung zum Server. Bitte prüfe die Internetverbindung und versuche es erneut.“
2. Bekannter Constraint-Name in `message` oder `details` (`CONSTRAINT_TEXTE`, etwa `belegungen_keine_ueberschneidung` → „Dieser Platz ist zu der Zeit bereits belegt.“, `personen_email_key` → „Diese E-Mail-Adresse ist schon vergeben.“, `anmeldungen_eine_je_person` → „Dieses Mitglied ist schon angemeldet.“): fester Satz.
3. Meldung aus einer RPC, die auf `.`, `!` oder `?` endet und kein „violates“ enthält: unverändert durchreichen. Deshalb enden alle `raise exception`-Texte der Migrationen auf einen Punkt.
4. Sonst nach SQLSTATE: `23P01` belegt, `23505` existiert bereits, `23503` verknüpft, `23514` Regel verletzt, `42501` keine Berechtigung, `22023` ungültig, `P0002` nicht gefunden.
5. Sonst „Das hat nicht geklappt. Bitte versuche es erneut.“, ohne `message` „Unbekannter Fehler.“

Am Wortlaut erkennt der Kern nur zwei Fälle: `isSlotConflict` (Platz belegt) und `istHandelnAbgelehnt` (Kopf abgelehnt, die App setzt den Umschalter auf die eigene Person zurück). Lesende Aufrufe werfen den übersetzten Satz, der Bildschirm zeigt ihn mit „Erneut versuchen“. Schreibende geben `{ ok: false, meldung }` zurück, die Meldung erscheint im Formular oder als Hinweis.

## Auth

| Aufruf | Wo | Zweck, Besonderheiten |
|---|---|---|
| `signInWithPassword(email, password)` | Anmeldung | E-Mail wird getrimmt. Jeder Fehler wird zu „E-Mail-Adresse oder Passwort stimmt nicht.“, damit die Antwort nicht verrät, ob es die Adresse gibt. |
| `signOut()` | Konto, Onboarding, Kein Zugang | Vorher den Getränkekorb leeren und das Gerät abmelden (`push_geraet_abmelden`), sonst bekommt es weiter die Nachrichten des Vorbesitzers. |
| `signOut({ scope: "local" })` | Passwort setzen | Eine bestehende Sitzung verwerfen, bevor ein Link eingelöst wird. |
| `resetPasswordForEmail(email, { redirectTo })` | Anmeldung | Antwort ist immer „Wenn es zu dieser Adresse ein Konto gibt, ist die E-Mail unterwegs.“, auch im Fehlerfall. |
| `verifyOtp({ token_hash, type })` | Passwort setzen | Link aus Einladungs- oder Passwortmail (`?token_hash=…&type=invite\|recovery`). |
| `setSession({ access_token, refresh_token })` | Passwort setzen | Altes Linkformat mit Tokens im Fragment. Entfällt mit S20 (`docs/goLive.md`, Schritt 1). |
| `updateUser({ password })` | Passwort setzen, Onboarding | Fehler über `translateDbError`. Erfolg: „Passwort gespeichert.“ |
| `getSession()`, `onAuthStateChange` | Start | Ohne Sitzung zur Anmeldung, mit Sitzung `ich()` fragen. |

Die Sitzung liegt in der Keychain (mit App Group, damit Widgets lesen können) bzw. im Android Keystore.

## RPCs

Die Spalte „Auch in“ nennt weitere Bereiche der App, „Kopf“ sagt, ob `x-tcm-person` wirkt. Die genauen Typen stehen in `app-api.json`.
### Start

| RPC | Parameter | Rückgabe | Auch in | Kopf | Hinweise |
|---|---|---|---|---|---|
| `meine_ungelesenen` | – | `number` | Nachrichten | – | Ein Fehler zählt als 0. |
| `push_geraet_anmelden` | `p_anbieter`, `p_geraetename?`, `p_plattform`, `p_token` | – | – | – | `p_anbieter` ist `apns` oder `fcm`. Eine Marke, die noch für eine andere Person aktiv ist, zieht nicht um. |

### Onboarding

| RPC | Parameter | Rückgabe | Auch in | Kopf | Hinweise |
|---|---|---|---|---|---|
| `mandat_erteilen` | `p_iban`, `p_inhaber`, `p_zustimmung` | `string` | Konto | – | Ohne Kopf: Für Kinder zahlt der Elternteil über sein eigenes Mandat. IBAN vorher mit `isValidIban`. |
| `mandat_vorschau` | – | Json, Leser `mandatVorschauLesen (abrechnung.ts)` | Konto | – |  |
| `mein_onboarding` | – | Json, Leser `meinOnboardingLesen (onboarding.ts)` | – | ja | Seit Teil 21 ohne den Schritt `mandat` für eine vertretene oder minderjährige Person. |
| `onboarding_abschliessen` | – | `string` | – | ja | Fehlt noch etwas, kommt `check_violation` mit den fehlenden Schritten. |
| `onboarding_stammdaten_speichern` | `p_daten` | – | – | ja |  |
| `person_aendern` | `p_aenderung` | – | Konto | ja | Das Objekt baut `profilAenderung` (profil.ts) und prüft `memberProfileSchema`; nur geänderte Felder. LK: „Die LK muss zwischen 1 und 25 liegen.“ |
| `rechtstexte_zustimmen` | `p_codes` | – | – | ja |  |

### Plätze

| RPC | Parameter | Rückgabe | Auch in | Kopf | Hinweise |
|---|---|---|---|---|---|
| `buchung_anlegen` | `p_art`, `p_beginn`, `p_fuer?`, `p_gaeste?`, `p_lk_bis?`, `p_lk_von?`, `p_mitspieler?`, `p_platz`, `p_sucht?` | `string` | – | ja | Zeitpunkt als ISO mit Zone aus `berlinTime`. LK-Grenzen 1–25 mit höchstens einer Nachkommastelle, ohne Grenze `null`. Typische Meldungen: „Dieser Platz ist zu der Zeit bereits belegt.“, Kontingent, Vorlauf, „Für „Doppel“ musst du mindestens einen Mitspieler angeben.“ Erfolg: „Platz gebucht.“ |
| `buchung_austragen` | `p_id` | – | – | ja | Austragen storniert die ganze Buchung; alle Beteiligten bekommen eine Nachricht. |
| `buchung_mitspielen` | `p_id` | – | – | ja | Passt man nicht zur Suche (LK, Damen/Herren), kommt der Satz der Datenbank. |
| `buchung_mitspieler_setzen` | `p_gaeste?`, `p_id`, `p_mitspieler?` | – | – | ja |  |
| `buchung_stornieren` | `p_grund?`, `p_id` | – | – | ja | Nur Buchungen; Sperrungen hebt `sperrung_aufheben` auf, Serientermine sagt `serientermin_absagen` ab. |
| `buchung_suche_setzen` | `p_fuer?`, `p_id`, `p_lk_bis?`, `p_lk_von?`, `p_sucht` | – | – | ja |  |
| `buchung_umsetzen` | `p_beginn`, `p_grund?`, `p_id`, `p_platz` | – | – | – | Nur mit Platzrechten. |
| `buchungsregeln` | – | Liste `{anzeige_minuten, gastgebuehr_cent, max_offen, oeffnung, raster_minuten, schluss, vorlauf_tage}` | – | ja | Eine Zeile; die App nimmt die erste. |
| `mein_kontingent` | – | Liste `{belegt, erlaubt}` | – | ja | Eine Zeile `{belegt, erlaubt}`; ohne Zeile 0 und 0. |
| `meine_buchungen` | `p_ab?` | Liste `{art_name, art_schluessel, beginn, belegung_id, bin_bucher, bucher_name, ende, platz_name, sorte, spieler, titel}` | – | ja |  |
| `offene_spiele` | `p_bis?`, `p_von?` | Liste `{art_name, art_schluessel, beginn, belegung_id, bin_dabei, bucher_id, bucher_name, ende, frei, fuer, ist_eigene, lk_bis, lk_von, platz_name, spieler}` | – | ja |  |
| `sperrung_aendern` | `p_art`, `p_bis`, `p_id`, `p_plaetze`, `p_titel?`, `p_verdraengen?`, `p_von` | Liste `{angelegt, verdraengt}` | Verwaltung Plätze | – | Zweistufig wie `sperrung_anlegen`. |
| `sperrung_anlegen` | `p_art`, `p_bis`, `p_plaetze`, `p_titel?`, `p_verdraengen?`, `p_von` | Liste `{angelegt, verdraengt}` | Verwaltung Plätze | – | **Zweistufig:** Liegen Buchungen im Weg, lehnt die RPC ohne `p_verdraengen` mit „<n> Buchungen liegen in diesem Zeitraum. …“ ab; die App fragt nach und ruft erneut mit `true`. Nur mit Platzrechten. |
| `sperrung_aufheben` | `p_grund?`, `p_id` | – | Verwaltung Plätze | – |  |
| `tagesplan` | `p_tag` | Liste `{art_name, art_schluessel, beginn, belegung_id, bin_dabei, bucher_id, bucher_name, ende, frei, gaeste, ist_eigene, platz_id, serie_id, sorte, spieler, spieler_ids, suche_fuer, suche_lk_bis, suche_lk_von, sucht_mitspieler, titel}` | Verwaltung Plätze | ja | Berliner Tag als `JJJJ-MM-TT`. Mit Kopf: die Sicht des Kindes (`ist_eigene`, `bin_dabei`). Seit Teil 21 stehen `spieler` nach Nachname und Vorname, Gäste zuletzt; `spieler_ids` in derselben Reihenfolge. |
| `verzeichnis` | `p_suche?` | Liste `{id, nachname, vorname}` | – | ja | Für die Mitspielerauswahl; Suchtext leer heißt alle. |

### Getränke

| RPC | Parameter | Rückgabe | Auch in | Kopf | Hinweise |
|---|---|---|---|---|---|
| `entnahme_buchen` | `p_getraenk`, `p_menge?` | `string` | – | ja | Menge 1 bis 50. Was scheitert, bleibt im Korb. |
| `entnahme_stornieren` | `p_grund?`, `p_id` | – | – | ja | Nur bis `stornierbar_bis` aus `meine_entnahmen`. |
| `getraenkekarte` | – | Liste `{beschreibung, id, kategorie, name, position, preis_cent, storno_minuten}` | – | ja | Aktive Getränke mit Preis. `storno_minuten` (seit Teil 21): so lange lässt sich eine Entnahme selbst zurücknehmen, für den Hinweis. |
| `meine_entnahmen` | `p_monat?` | Liste `{angelegt_am, einzelpreis_cent, forderung_id, getraenk_name, id, menge, quelle, stornierbar_bis, storniert_am, summe_cent}` | – | ja | Je Zeile `stornierbar_bis`; das frühere Stornofenster aus `settings` entfällt. |
| `meine_getraenke_summe` | `p_monat?` | Liste `{getraenk_name, menge, summe_cent}` | – | ja |  |

### Veranstaltungen

| RPC | Parameter | Rückgabe | Auch in | Kopf | Hinweise |
|---|---|---|---|---|---|
| `anmeldung_aendern` | `p_begleitpersonen`, `p_bemerkung?`, `p_veranstaltung` | `enum:anmeldestand` | – | ja |  |
| `mein_wartelistenplatz` | `p_veranstaltung` | `number` | – | ja |  |
| `veranstaltung_abmelden` | `p_veranstaltung` | – | – | ja |  |
| `veranstaltung_anmelden` | `p_begleitpersonen?`, `p_bemerkung?`, `p_veranstaltung` | `enum:anmeldestand` | – | ja | Ausgebucht: Platz auf der Warteliste. |
| `veranstaltungen_fuer_mich` | – | Liste `{anmeldeschluss, art, beginn, begleitpersonen_erlaubt, beschreibung, ende, gebuehr_cent, id, mein_stand, meine_begleitpersonen, meine_bemerkung, meine_forderung_id, meine_forderung_stand, meine_gebuehr_cent, meine_stunden, mit_anmeldung, ort, personen, plaetze, stand, stunden, titel, warteliste}` | – | ja | Mit eigenem Stand und eigener Forderung (`meine_forderung_id`, `meine_forderung_stand`). |

### Nachrichten

| RPC | Parameter | Rückgabe | Auch in | Kopf | Hinweise |
|---|---|---|---|---|---|
| `benachrichtigungen_gelesen` | `p_ids?` | `number` | – | – |  |
| `meine_benachrichtigungen` | `p_limit?` | Liste `{angelegt_am, art, belegung_id, betrifft_id, betrifft_name, betrifft_vorname, gelesen_am, gruppe, id, text, titel, veranstaltung_id}` | – | – | Ungelesene zuerst. Für eine vertretene Person stehen `betrifft_id`, `betrifft_name` und `betrifft_vorname`; den Titel baut `benachrichtigungTitel` (Vorname davor). |

### Konto

| RPC | Parameter | Rückgabe | Auch in | Kopf | Hinweise |
|---|---|---|---|---|---|
| `kinderzugang_pausieren` | `p_person_id`, `p_pausiert` | – | – | – | Ein Elternteil pausiert den Zugang eines vertretenen minderjährigen Kindes oder gibt ihn wieder frei. Ohne Kopf: Das Kind steht im Parameter. Fehler: „Den eigenen Zugang pausiert der Elternteil.“, „Für diese Person darfst du nicht handeln.“ (`42501`), „Pausieren lässt sich nur der Zugang einer minderjährigen Person.“. Seit Teil 23 im Vertrag (Teil 21, S2). |
| `konto_loeschen` | `p_bestaetigung` | – | – | ja | Die Person löscht selbst; vorher `konto_loeschen_pruefen`. |
| `konto_loeschen_pruefen` | – | Liste von string | – | ja | Liste der Gründe, die dagegen sprechen; leer heißt: löschen geht. |
| `kuendigen` | `p_grund?` | – | – | ja | Kündigung der betroffenen Person zum Ende der Frist; der Vorstand bestätigt sie. Seit Teil 21 im Vertrag. |
| `kuendigung_zuruecknehmen` | – | – | – | ja | Solange der Vorstand die Kündigung nicht bestätigt hat. Seit Teil 21 im Vertrag. |
| `mein_arbeitsdienst` | `p_jahr?` | Liste `{abgerechnet, betrag_cent, fehlend, forderung_id, ist, jahr, soll}` | – | ja |  |
| `mein_beitrag` | – | Json, Leser `meinBeitragLesen (abrechnung.ts)` | – | ja | Kopf wie `meine_forderungen`. Seit Teil 21 `zahler` (`person_id`, Name, `selbst`, `hat_mandat`), ohne Bankdaten. |
| `meine_arbeitsstunden` | `p_jahr?` | Liste `{beschreibung, id, stunden, tag, veranstaltung_id}` | – | ja |  |
| `meine_forderungen` | – | Json, Leser `meineForderungenLesen (abrechnung.ts)` | – | ja | Den Kopf setzt `abrechnungKopf` (ich.ts): auch für Personen, für die man zahlt (`ich().personen` mit `art` `zahler`). |
| `meine_lastschriften` | – | Json, Leser `meineLastschriftenLesen (abrechnung.ts)` | – | – |  |
| `meine_zustimmungen` | – | Liste `{code, fassung, gilt_fuer, offen, titel, zugestimmt_am, zugestimmt_von}` | – | ja | Die Rechtstexte der betroffenen Person mit Stand der Zustimmung. Seit Teil 21 im Vertrag. |
| `meine_merkmale` | – | Liste `{beschreibung, code, darf_ich, einwilligung, gesetzt_am, gesetzt_von, mehrfach, name, option_bezeichnung, option_wert, optionen, selbst_aenderbar, textwert, wertart}` | – | ja |  |
| `merkmal_entfernen` | `p_code`, `p_option?` | – | – | ja |  |
| `merkmal_setzen` | `p_code`, `p_option?`, `p_textwert?` | – | – | ja |  |
| `push_geraet_abmelden` | `p_token` | `boolean` | – | – | Vor dem Abmelden aufrufen, sonst bekommt das Gerät weiter die Nachrichten. |

### Verwaltung Plätze

| RPC | Parameter | Rückgabe | Auch in | Kopf | Hinweise |
|---|---|---|---|---|---|
| `plaetze_uebersicht` | – | Liste `{aktiv, id, kurzname, name, offene_belegungen, position, zusatz}` | – | – |  |
| `serie_aendern` | `p_beginn`, `p_ende`, `p_gueltig_bis?`, `p_id`, `p_titel`, `p_verdraengen?` | Liste `{abgesagt, angelegt, verdraengt}` | – | – | Zweistufig wie `sperrung_anlegen`. |
| `serie_anlegen` | `p_art`, `p_beginn`, `p_ende`, `p_gueltig_ab`, `p_gueltig_bis`, `p_platz`, `p_titel`, `p_verdraengen?`, `p_wochentag` | Liste `{angelegt, serie_id, verdraengt}` | – | – | Zuerst `serie_vorschau`; ohne Verdrängen bricht eine Kollision mit Meldung ab. |
| `serie_beenden` | `p_ab?`, `p_id` | `number` | – | – |  |
| `serie_vorschau` | `p_beginn`, `p_ende`, `p_gueltig_ab`, `p_gueltig_bis`, `p_platz`, `p_wochentag` | Liste `{beginn, belegt_von, belegung_id, ende, sorte}` | – | – |  |
| `serien_uebersicht` | – | Liste `{art_name, beginn, ende, gueltig_ab, gueltig_bis, id, kuenftige, platz_name, titel, wochentag}` | – | – |  |
| `serientermin_absagen` | `p_grund?`, `p_id` | – | – | – |  |

### Ideen & Fehler

Seit TCM-100. Es handelt immer die angemeldete Person, der Kopf wirkt nicht (für Kinder wird nicht abgestimmt). Jede Person mit Zugang darf, auch ohne Mitgliedschaft und auch Minderjährige; das Thekengerät nicht („An der Theke geht das nicht.“, `42501`). Ohne Anmeldung und ohne Zugang (gesperrt, pausiert): „Bitte melde dich an.“ (`42501`). Die Liste und das Entfernen für die Verwaltung (`rueckmeldungen_uebersicht`, `rueckmeldung_entfernen`) gehören nicht zum Vertrag der Apps.

| RPC | Parameter | Rückgabe | Auch in | Kopf | Hinweise |
|---|---|---|---|---|---|
| `ideen` | `p_sortierung?` | Liste `{angelegt_am, beschreibung, id, ist_eigene, meine_stimme, stimmen, titel}` | – | wirkt nicht | Alle Ideen ohne Namen und ohne Fehler, ohne Entferntes. `p_sortierung`: `beliebt` (Vorgabe; meiste Stimmen zuerst, bei Gleichstand die neuere) oder `neu` (neueste zuerst); sonst „Diese Sortierung gibt es nicht.“ (`22023`). `ist_eigene` trägt die Marke „Deine Idee“. `beschreibung` ist leer (`null`), wenn es keine gibt; die Apps machen das Feld optional. |
| `idee_stimme_setzen` | `p_id`, `p_dafuer` | `number` | – | wirkt nicht | Setzt (`true`) oder nimmt (`false`) die eigene Stimme zurück und liefert die neue Zahl der Stimmen. Doppelt setzen zählt einmal. Fehler: „Diese Idee gibt es nicht.“ (`P0002`, auch für Fehler und Entferntes), „Bitte gib an, ob du dafür stimmst.“ (`22023`). |
| `rueckmeldung_anlegen` | `p_art`, `p_titel`, `p_beschreibung?`, `p_plattform?`, `p_version?` | `string` (Kennung) | – | wirkt nicht | `p_art`: `idee` oder `fehler`. Die Apps schicken `p_plattform` (`ios`, `android`) und die Version der App (`p_version`, höchstens 30 Zeichen). Eine Idee hat sofort die Stimme der Person; einen Fehler liest danach nur die Verwaltung. Fehler (`22023`): „Der Titel braucht mindestens 3 Zeichen.“, „Der Titel darf höchstens 120 Zeichen lang sein.“, „Die Beschreibung darf höchstens 2000 Zeichen lang sein.“, „Diese Plattform kennt die App nicht.“, „Die Version darf höchstens 30 Zeichen lang sein.“, „Bitte wähle, ob es eine Idee oder ein Fehler ist.“; nach 5 Meldungen in 24 Stunden (`23514`): „Du hast in den letzten 24 Stunden schon 5 Ideen oder Fehler gemeldet. Bitte versuche es später noch einmal.“ |

## Ersatz der früheren Tabellenzugriffe

Diese RPCs ersetzen, was die Expo-App direkt aus Tabellen las (`booking_types`, `courts`, `members`, `member_roles`, `memberships`, `push_tokens`, `sepa_mandates`). In `app-api.json` stehen sie unter `nativ`, in `app-api.ts` heißt die Liste `NATIVE_RPCS`. Zwei frühere Zugriffe sind in andere RPCs aufgegangen: das Stornofenster der Getränke (`settings`) als `stornierbar_bis` je Zeile in `meine_entnahmen`, die eigene Forderung einer Veranstaltung (`charges`) als `meine_forderung_id` und `meine_forderung_stand` in `veranstaltungen_fuer_mich`.

| RPC | Parameter | Rückgabe | Kopf | Wofür |
|---|---|---|---|---|
| `belegungsarten_aktiv` | `p_sorte` | Liste `{dauer_minuten, max_spieler, min_spieler, mitspieler_pflicht, name, position, schluessel}` | ja | Aktive Buchungsarten bzw. Sperrarten mit Dauer und Spielerzahlen, nach Reihenfolge (ersetzt booking_types). `buchung` oder `sperrung`. |
| `ich` | – | Json, Leser `ichLesen (ich.ts)` | – | Wer angemeldet ist: Person, Name, Rollen, volle Rechte, Platzrechte, Theke, Zugang und Grund, die Personen fuer den Umschalter (ersetzt members, member_roles und mein_zugang). Läuft immer ohne Kopf. `personen` sind die eigene und die vertretenen Personen für den Umschalter. |
| `mein_mandat` | – | Json, Leser `meinMandatLesen (abrechnung.ts)` | – | Das gueltige eigene SEPA-Mandat mit Kontoinhaber, Bank und den letzten Stellen der IBAN, dazu die laufenden Lastschriften (ersetzt sepa_mandates).  |
| `mein_profil` | – | Json, Leser `meinProfilLesen (profil.ts)` | ja | Stammdaten, Notfallkontakt, Tennisangaben und die Mitgliedschaft der betroffenen Person (ersetzt members und memberships; geaendert wird ueber person_aendern). Mit Kopf die vertretene Person. `mitgliedschaft.kuendigung_bestaetigt_am` seit der Sammel-Migration, `zugang_pausiert_am` seit Teil 21. |
| `plaetze_aktiv` | – | Liste `{id, kurzname, name, position, zusatz}` | ja | Aktive Plaetze mit Namen und Reihenfolge (ersetzt courts).  |
| `push_geraet_aktiv` | `p_token` | `boolean` | – | Ist dieses Geraet fuer mich angemeldet und nicht stillgelegt? (ersetzt push_tokens)  |

## Edge Function `member-login`

Die Apps rufen nur die Aktion `kind_einladen` (POST, `Authorization: Bearer <Sitzungs-JWT>`, ohne den Kopf `x-tcm-person`):

```json
{ "aktion": "kind_einladen", "personId": "<uuid des Kindes>" }
```

- Erlaubt nur, wenn die angemeldete Person einen Zugang hat und das Kind vertritt und das Kind minderjährig ist; sonst `403` mit „Das geht nur für ein Kind, das du vertrittst.“
- Die Function hält den Versand im Protokoll fest (`zugang_protokollieren`, Ereignis `einladung`, mit dem Token des Elternteils) und setzt damit `eingeladen_am`. Ohne Eintrag geht keine Einladung hinaus.
- Antwort `{ ok, meldung }`: `200` mit „Einladung an … verschickt.“, `400` mit dem Grund (etwa „Diese Person hat schon einen Zugang. Für einen neuen Link gibt es „Einladung erneut senden“.“, „Diese Person ist gesperrt.“, „Ohne E-Mail-Adresse gibt es keinen Zugang.“).

Die übrigen Aktionen (`einladen`, `einladung_erneut`, `passwort_zuruecksetzen`, `email_aendern`, `stand`, `theke_anlegen`) verlangen volle Rechte und gehören zur Verwaltung im Web.

## Push

Die Apps melden APNs- bzw. FCM-Marken mit `push_geraet_anmelden` an (`p_anbieter`: `apns` oder `fcm`, Pflicht). Eine Marke, die noch für eine andere Person mit Zugang aktiv ist, zieht nicht um. `push_geraet_aktiv(p_token)` sagt, ob das Gerät noch angemeldet ist.

Der Versand (`pushes_abholen`, nur die Edge Function `notification-pushes`) liefert je Empfänger die Geräte und die Einträge mit `betrifft_name` und `betrifft_vorname`; der Titel trägt den Vornamen der vertretenen Person davor („Lina: Du bist als Mitspieler eingetragen“). Als Daten kommen `ziel` und, wenn eindeutig, `art`, `gruppe`, `veranstaltung_id` und `belegung_id` mit; bei APNs neben `aps`, bei FCM in `data`.

## Realtime

| Kanal | Abo | Wo | Verhalten |
|---|---|---|---|
| `plan-<datum>` | `postgres_changes`, Event `*`, Schema `public`, Tabelle `belegungen` | Plätze | Jede Änderung lädt den Tagesplan neu, höchstens einmal pro Sekunde. Der Kanal filtert nicht nach Tag, RLS bestimmt, was ankommt. Nach dem Aufwachen der App wird ohnehin neu geladen, weil der Kanal im Hintergrund nichts sieht. Beim Wechsel des Tages wird der Kanal neu aufgebaut. |

Ein Widget abonniert nichts, es lädt im Zeitplan.
