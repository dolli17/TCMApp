# API-Vertrag der App

Hier steht, was die nativen Apps (iOS und Android) mit Supabase sprechen: 76 Bereichs-RPCs, 6 Basis-RPCs (`nativ`), ein Realtime-Kanal und die Auth-Aufrufe. Direkt auf Tabellen greifen die Apps nicht zu.

**Maschinenlesbar:** [`app-api.json`](app-api.json). Sie enthält Parameter und Rückgaben jeder RPC und die Werte der Enums. Erzeugt wird sie aus `packages/core/src/database.types.ts` mit `pnpm --filter @tcm/core build:app-api`. Der Test `packages/core/src/app-api.test.ts` prüft, dass sie aktuell ist. Braucht eine App eine neue RPC, kommt sie von Hand in `packages/core/scripts/app-api.ts`.

## Grundsätze

- **Alles läuft als angemeldete Person** (Publishable Key plus Sitzungs-JWT). Was jemand darf, entscheiden RLS und die RPCs, nie die App. Die App blendet nur aus, was die Datenbank ohnehin ablehnen würde (`bookingActions`, `canStartAt`, siehe `packages/core/golden/`).
- **Lesen und Schreiben nur über RPCs.** Die Felder heißen wie in der Datenbank.
- **Zeitpunkte** gehen als ISO-8601 mit Zone hinaus (`toISOString()`, also UTC). Tage (`p_tag`, `p_gueltig_ab`) gehen als `JJJJ-MM-TT`, Uhrzeiten (`p_beginn`) als `HH:MM`. Tag und Minute werden immer in Europe/Berlin zu einem Zeitpunkt (`berlinTime`), nie in der Zeitzone des Geräts.
- **Rückgaben:** `setof`/`returns table` kommt als Liste. Bei Funktionen, die genau eine Zeile liefern (`mein_kontingent`, `buchungsregeln`), nimmt die App die erste Zeile. `void` liefert nichts.
- **Json:** RPCs, die `jsonb` liefern, liest der Kern mit einem Leser `xLesen(json)`, der nie wirft (Spalte „Rückgabe“). Ein Beispiel jeder Antwort liegt unter `packages/core/src/beispiele/`. Die Apps bauen die Leser nach.
- **Nullbarkeit:** Die generierten Typen sagen bei Rückgabespalten von RPCs nichts Verlässliches über `null`. Die Modelle der Apps machen deshalb jede Rückgabespalte optional, die nicht offensichtlich Pflicht ist (Kennungen, Zeitpunkte).
- **Optionale Parameter** (`p_titel?` in der JSON) lässt die App weg, statt `null` zu schicken. Ein fehlender Parameter nimmt den Standardwert der Funktion.

## Eine Person je Konto

Jeder Aufruf handelt für die angemeldete Person. Einen Kopf, mit dem die App eine andere Person wählt, gibt es seit TCM-128 nicht mehr; die Apps schicken keinen. Seit TCM-129 zahlt jede Person selbst: `meine_forderungen` zeigt nur eigene Posten, Mandat und Einzug gehören immer der Person selbst.

## Fehler

Jeder Fehler geht durch `translateDbError` (`packages/core/src/errors.ts`, Golden File `translateDbError.json`). Was dort herauskommt, zeigt die App unverändert an. Die Regeln in Kürze:

1. Kein Netz (`fetch failed`, `Network request failed`, `ECONNREFUSED` …): „Keine Verbindung zum Server. Bitte prüfe die Internetverbindung und versuche es erneut.“
2. Bekannter Constraint-Name in `message` oder `details` (`CONSTRAINT_TEXTE`, etwa `belegungen_keine_ueberschneidung` → „Dieser Platz ist zu der Zeit bereits belegt.“, `personen_email_key` → „Diese E-Mail-Adresse ist schon vergeben.“, `anmeldungen_eine_je_person` → „Dieses Mitglied ist schon angemeldet.“): fester Satz.
3. Meldung aus einer RPC, die auf `.`, `!` oder `?` endet und kein „violates“ enthält: unverändert durchreichen. Deshalb enden alle `raise exception`-Texte der Migrationen auf einen Punkt.
4. Sonst nach SQLSTATE: `23P01` belegt, `23505` existiert bereits, `23503` verknüpft, `23514` Regel verletzt, `42501` keine Berechtigung, `22023` ungültig, `P0002` nicht gefunden.
5. Sonst „Das hat nicht geklappt. Bitte versuche es erneut.“, ohne `message` „Unbekannter Fehler.“

Am Wortlaut erkennt der Kern nur `isSlotConflict` (Platz belegt). Lesende Aufrufe werfen den übersetzten Satz, der Bildschirm zeigt ihn mit „Erneut versuchen“. Schreibende geben `{ ok: false, meldung }` zurück, die Meldung erscheint im Formular oder als Hinweis.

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

### Letzter Stand

Beim Start steht zuerst der letzte bekannte Stand da, das Neue kommt still nach (Android, iOS zieht nach):

- **Gespeichert** je Konto, verschlüsselt, außerhalb des Backups: Nutzer-ID, Zeitpunkt, eigener Name, `mitglied`, eigene Termine, offene Spiele (ohne Mitspieler) und Veranstaltungen. Keine Rollen, kein Tagesplan. Nur aus einem vollständigen Laden und nur, wenn `ich()` ohne Umweg in die Tabs führt (Zugang, Onboarding fertig, nicht die Theke). Gilt höchstens 7 Tage.
- **Gezeigt** erst, wenn die gespeicherte Anmeldung zur selben Nutzer-ID gehört. Vergangenes fällt beim Lesen weg. „Noch nichts geplant“ und „Gerade sucht niemand Mitspieler“ gelten nur am selben Berliner Tag.
- **Erst frisch**: „Jetzt frei“, der Bereich Verwaltung und alles, was Rechte braucht. Die erste Antwort von `ich()` entscheidet über Sperre und Onboarding wie ohne den Stand.
- **Gelöscht** mit jedem Ende der Sitzung (auch wenn das Erneuern abgelehnt wird), bei Sperre, offenem Onboarding, Theke, fremder Nutzer-ID, unlesbarer Datei und wenn die Datenbank einen gespeicherten Abschnitt verweigert. Was davor geladen wurde, legt ihn nicht wieder an.
- **Ohne Antwort** bleibt der Stand stehen, oben steht der Fehler mit „Du siehst den Stand von heute, 14:05 Uhr.“ Lehnt die Datenbank ab, verschwindet der betroffene Abschnitt. Ohne gespeicherten Stand zeigt die App das Logo höchstens 5 Sekunden.

## RPCs

Die Spalte „Auch in“ nennt weitere Bereiche der App. Die genauen Typen stehen in `app-api.json`.
### Start

| RPC | Parameter | Rückgabe | Auch in | Hinweise |
|---|---|---|---|---|
| `meine_ungelesenen` | – | `number` | Nachrichten | Ein Fehler zählt als 0. |
| `push_geraet_anmelden` | `p_anbieter`, `p_geraetename?`, `p_plattform`, `p_token` | – | – | `p_anbieter` ist `apns` oder `fcm`. Eine Marke, die noch für eine andere Person aktiv ist, zieht nicht um. |

### Onboarding

| RPC | Parameter | Rückgabe | Auch in | Hinweise |
|---|---|---|---|---|
| `mandat_erteilen` | `p_iban`, `p_inhaber`, `p_zustimmung` | `string` | Konto | Jede Person erteilt ihr eigenes Mandat. `p_inhaber` ist Pflicht und wird nie aus dem eigenen Namen ergänzt (sonst „Bitte den Kontoinhaber angeben.“, `22023`); das Konto kann jemand anderem gehören. IBAN vorher mit `isValidIban`. |
| `mandat_vorschau` | – | Json, Leser `mandatVorschauLesen (abrechnung.ts)` | Konto | Seit 19.12.2026 ohne `inhaber`: Das Feld Kontoinhaber ist für jede Person leer, ohne Autofill, darunter `MANDAT_INHABER_HINWEIS` (`mandat.ts`). |
| `mein_onboarding` | – | Json, Leser `meinOnboardingLesen (onboarding.ts)` | – | Seit TCM-129 mit dem Schritt `mandat` für jede Person, die ein Mandat braucht. Seit 19.12.2026 ohne `minderjaehrig`: Das Konto kennt kein Alter. |
| `onboarding_abschliessen` | – | `string` | – | Fehlt noch etwas, kommt `check_violation` mit den fehlenden Schritten. |
| `onboarding_stammdaten_speichern` | `p_daten` | – | – |  |
| `person_aendern` | `p_aenderung` | – | Konto | Das Objekt baut `profilAenderung` (profil.ts) und prüft `memberProfileSchema`; nur geänderte Felder. LK: „Die LK muss zwischen 1 und 25 liegen.“ |
| `rechtstexte_zustimmen` | `p_codes`, `p_fassungen?` | – | – | `p_fassungen`: je Code die Fassung aus `meine_zustimmungen`, die auf dem Bildschirm steht. Gilt inzwischen eine neue, kommt `23514` mit einer Meldung; dann neu laden und die Haken leeren. |

### Plätze

| RPC | Parameter | Rückgabe | Auch in | Hinweise |
|---|---|---|---|---|
| `buchung_anlegen` | `p_art`, `p_beginn`, `p_fuer?`, `p_gaeste?`, `p_lk_bis?`, `p_lk_von?`, `p_mitspieler?`, `p_platz`, `p_sucht?` | `string` | – | Zeitpunkt als ISO mit Zone aus `berlinTime`. LK-Grenzen 1–25 mit höchstens einer Nachkommastelle, ohne Grenze `null`. Typische Meldungen: „Dieser Platz ist zu der Zeit bereits belegt.“, Kontingent, Vorlauf, „Für „Doppel“ musst du mindestens einen Mitspieler angeben.“ Erfolg: „Platz gebucht.“ |
| `buchung_austragen` | `p_id` | – | – | Austragen storniert die ganze Buchung; alle Beteiligten bekommen eine Nachricht. |
| `buchung_mitspielen` | `p_id` | – | – | Passt man nicht zur Suche (LK, Damen/Herren), kommt der Satz der Datenbank. |
| `buchung_mitspieler_setzen` | `p_gaeste?`, `p_id`, `p_mitspieler?` | – | – |  |
| `buchung_stornieren` | `p_grund?`, `p_id` | – | – | Nur Buchungen; Sperrungen hebt `sperrung_aufheben` auf, Serientermine sagt `serientermin_absagen` ab. |
| `buchung_suche_setzen` | `p_fuer?`, `p_id`, `p_lk_bis?`, `p_lk_von?`, `p_sucht` | – | – |  |
| `buchung_umsetzen` | `p_beginn`, `p_grund?`, `p_id`, `p_platz` | – | – | Nur mit Platzrechten. |
| `buchungsregeln` | – | Liste `{anzeige_minuten, gastgebuehr_cent, max_offen, oeffnung, raster_minuten, schluss, vorlauf_tage}` | – | Eine Zeile; die App nimmt die erste. |
| `mein_kontingent` | – | Liste `{belegt, erlaubt}` | – | Eine Zeile `{belegt, erlaubt}`; ohne Zeile 0 und 0. |
| `meine_buchungen` | `p_ab?` | Liste `{art_name, art_schluessel, beginn, belegung_id, bin_bucher, bucher_name, ende, platz_name, sorte, spieler, titel}` | – |  |
| `offene_spiele` | `p_bis?`, `p_von?` | Liste `{art_name, art_schluessel, beginn, belegung_id, bin_dabei, bucher_id, bucher_name, ende, frei, fuer, ist_eigene, lk_bis, lk_von, platz_name, spieler}` | – |  |
| `sperrung_aendern` | `p_art`, `p_bis`, `p_id`, `p_plaetze`, `p_titel?`, `p_verdraengen?`, `p_von` | Liste `{angelegt, verdraengt}` | Verwaltung Plätze | Zweistufig wie `sperrung_anlegen`. |
| `sperrung_anlegen` | `p_art`, `p_bis`, `p_plaetze`, `p_titel?`, `p_verdraengen?`, `p_von` | Liste `{angelegt, verdraengt}` | Verwaltung Plätze | **Zweistufig:** Liegen Buchungen im Weg, lehnt die RPC ohne `p_verdraengen` mit „<n> Buchungen liegen in diesem Zeitraum. …“ ab; die App fragt nach und ruft erneut mit `true`. Nur mit Platzrechten. |
| `sperrung_aufheben` | `p_grund?`, `p_id` | – | Verwaltung Plätze |  |
| `tagesplan` | `p_tag` | Liste `{art_name, art_schluessel, beginn, belegung_id, bin_dabei, bucher_id, bucher_name, ende, frei, gaeste, ist_eigene, platz_id, serie_id, sorte, spieler, spieler_ids, suche_fuer, suche_lk_bis, suche_lk_von, sucht_mitspieler, titel}` | Verwaltung Plätze | Berliner Tag als `JJJJ-MM-TT`. Seit Teil 21 stehen `spieler` nach Nachname und Vorname, Gäste zuletzt; `spieler_ids` in derselben Reihenfolge. |
| `verzeichnis` | `p_suche?` | Liste `{id, nachname, vorname}` | – | Für die Mitspielerauswahl; Suchtext leer heißt alle. |

### Getränke

| RPC | Parameter | Rückgabe | Auch in | Hinweise |
|---|---|---|---|---|
| `entnahme_buchen` | `p_getraenk`, `p_menge?` | `string` | – | Menge 1 bis 50. Was scheitert, bleibt im Korb. |
| `entnahme_stornieren` | `p_grund?`, `p_id` | – | – | Nur bis `stornierbar_bis` aus `meine_entnahmen`. |
| `getraenkekarte` | – | Liste `{beschreibung, id, kategorie, name, position, preis_cent, storno_minuten}` | – | Aktive Getränke mit Preis. `storno_minuten` (seit Teil 21): so lange lässt sich eine Entnahme selbst zurücknehmen, für den Hinweis. |
| `meine_entnahmen` | `p_monat?` | Liste `{angelegt_am, einzelpreis_cent, forderung_id, getraenk_name, id, menge, quelle, stornierbar_bis, storniert_am, summe_cent}` | – | Je Zeile `stornierbar_bis`; das frühere Stornofenster aus `settings` entfällt. |

### Veranstaltungen

| RPC | Parameter | Rückgabe | Auch in | Hinweise |
|---|---|---|---|---|
| `anmeldung_aendern` | `p_begleitpersonen`, `p_bemerkung?`, `p_veranstaltung` | `enum:anmeldestand` | – |  |
| `mein_wartelistenplatz` | `p_veranstaltung` | `number` | – |  |
| `veranstaltung_abmelden` | `p_veranstaltung` | – | – |  |
| `veranstaltung_anmelden` | `p_begleitpersonen?`, `p_bemerkung?`, `p_veranstaltung` | `enum:anmeldestand` | – | Ausgebucht: Platz auf der Warteliste. |
| `veranstaltungen_fuer_mich` | – | Liste `{anmeldeschluss, art, beginn, begleitpersonen_erlaubt, beschreibung, ende, gebuehr_cent, id, mein_stand, meine_begleitpersonen, meine_bemerkung, meine_forderung_id, meine_forderung_stand, meine_gebuehr_cent, meine_stunden, mit_anmeldung, ort, personen, plaetze, stand, stunden, titel, warteliste}` | – | Mit eigenem Stand und eigener Forderung (`meine_forderung_id`, `meine_forderung_stand`). |

### Nachrichten

| RPC | Parameter | Rückgabe | Auch in | Hinweise |
|---|---|---|---|---|
| `benachrichtigungen_gelesen` | `p_ids?` | `number` | – |  |
| `meine_benachrichtigungen` | `p_limit?` | Liste `{angelegt_am, art, belegung_id, betrifft_id, betrifft_name, betrifft_vorname, gelesen_am, gruppe, id, text, titel, veranstaltung_id}` | – | Ungelesene zuerst. Betrifft eine Nachricht eine andere Person (etwa an die Verwaltung), stehen `betrifft_id`, `betrifft_name` und `betrifft_vorname`; den Titel baut `benachrichtigungTitel` (Vorname davor). |

### Konto

| RPC | Parameter | Rückgabe | Auch in | Hinweise |
|---|---|---|---|---|
| `konto_loeschen` | `p_bestaetigung` | – | – | Die Person löscht selbst; vorher `konto_loeschen_pruefen`. |
| `konto_loeschen_pruefen` | – | Liste von string | – | Liste der Gründe, die dagegen sprechen; leer heißt: löschen geht. |
| `kuendigen` | `p_grund?` | – | – | Kündigung der angemeldeten Person zum Ende der Frist; der Vorstand bestätigt sie. Seit Teil 21 im Vertrag. |
| `kuendigung_zuruecknehmen` | – | – | – | Solange der Vorstand die Kündigung nicht bestätigt hat. Seit Teil 21 im Vertrag. |
| `mein_arbeitsdienst` | `p_jahr?` | Liste `{abgerechnet, betrag_cent, fehlend, forderung_id, ist, jahr, soll}` | – |  |
| `meine_arbeitsstunden` | `p_jahr?` | Liste `{beschreibung, id, stunden, tag, veranstaltung_id}` | – |  |
| `meine_forderungen` | – | Json, Leser `meineForderungenLesen (abrechnung.ts)` | – | Seit TCM-129 nur eigene Posten. `person` ist der eigene Vorname; die Apps zeigen ihn nicht an. |
| `meine_zustimmungen` | – | Liste `{code, fassung, gilt_fuer, offen, titel, zugestimmt_am, zugestimmt_von}` | – | Die Rechtstexte der angemeldeten Person mit Stand der Zustimmung. Seit Teil 21 im Vertrag. |
| `meine_merkmale` | – | Liste `{beschreibung, code, darf_ich, einwilligung, gesetzt_am, gesetzt_von, mehrfach, name, option_bezeichnung, option_wert, optionen, selbst_aenderbar, textwert, wertart}` | – |  |
| `merkmal_entfernen` | `p_code`, `p_option?` | – | – |  |
| `merkmal_setzen` | `p_code`, `p_option?`, `p_textwert?` | – | – |  |
| `push_geraet_abmelden` | `p_token` | `boolean` | – | Vor dem Abmelden aufrufen, sonst bekommt das Gerät weiter die Nachrichten. |

### Verwaltung Plätze

| RPC | Parameter | Rückgabe | Auch in | Hinweise |
|---|---|---|---|---|
| `plaetze_uebersicht` | – | Liste `{aktiv, id, kurzname, name, offene_belegungen, position, zusatz}` | – |  |
| `serie_aendern` | `p_beginn`, `p_ende`, `p_gueltig_bis?`, `p_id`, `p_titel`, `p_verdraengen?` | Liste `{abgesagt, angelegt, verdraengt}` | – | Zweistufig wie `sperrung_anlegen`. |
| `serie_anlegen` | `p_art`, `p_beginn`, `p_ende`, `p_gueltig_ab`, `p_gueltig_bis`, `p_platz`, `p_titel`, `p_verdraengen?`, `p_wochentag` | Liste `{angelegt, serie_id, verdraengt}` | – | Zuerst `serie_vorschau`; ohne Verdrängen bricht eine Kollision mit Meldung ab. |
| `serie_beenden` | `p_ab?`, `p_id` | `number` | – |  |
| `serie_vorschau` | `p_beginn`, `p_ende`, `p_gueltig_ab`, `p_gueltig_bis`, `p_platz`, `p_wochentag` | Liste `{beginn, belegt_von, belegung_id, ende, sorte}` | – |  |
| `serien_uebersicht` | – | Liste `{art_name, beginn, ende, gueltig_ab, gueltig_bis, id, kuenftige, platz_name, titel, wochentag}` | – |  |
| `serientermin_absagen` | `p_grund?`, `p_id` | – | – |  |

### Verwaltung Mitglieder

Seit TCM-134, nur mit vollen Rechten (`ich.volle_rechte`); der Platzwart bekommt `42501`. Was gerade möglich ist, sagt die Datenbank: `schluesselStand` (verwaltung.ts, Golden File) macht aus `person_akte` den Text und die erlaubten Knöpfe, `zahlung_zuruecknehmbar` steht in `forderung_akte`.

| RPC | Parameter | Rückgabe | Auch in | Hinweise |
|---|---|---|---|---|
| `beitragsarten_uebersicht` | `p_jahr` | Liste `{aktiv, alter_hoechstens, arbeitsdienst_gueltig_ab_jahr, arbeitsdienst_naechste, beschreibung, code, gemeinschaft, id, im_antrag, laufzeit_jahre, nachfolge_id, nachfolge_name, naechster_preis_ab_jahr, naechster_preis_cent, name, pflichtstunden, pflichtstunden_erstes_jahr, preis_ab_jahr, preis_cent, reihenfolge, staffel, zuordnungen}` | Verwaltung Verein | Für eine Beitragsgemeinschaft nur Arten mit `aktiv` und `gemeinschaft = paar`. `staffel` liest `staffelLesen` (verwaltung.ts). |
| `beitragsgemeinschaft_aufloesen` | `p_id` | – | – | `p_id` ist `beitragsgemeinschaft_id` aus `person_akte`. Beide zahlen ab dem nächsten 01.01. die Nachfolge-Art und bekommen eine Nachricht. Vorher nachfragen. |
| `beitragsgemeinschaft_bilden` | `p_angaben?`, `p_beitragsart_id`, `p_mitgliedschaft_a`, `p_mitgliedschaft_b` | `string` | – | Die Mitgliedschaft des Partners kommt aus dessen `person_akte`. `p_angaben` weglassen: Der Beitrag wechselt zum nächsten 01.01., bei der ersten Zuordnung gilt er ab dem Beginn. |
| `beitragszuordnungen` | `p_mitgliedschaft_id` | Liste `{anteil_prozent, beitragsart_id, beitragsart_name, berechnet_bis, betrag_cent, gemeinschaft, gueltig_ab, gueltig_bis, hinweis, id, jahr, preis_cent}` | – |  |
| `forderung_akte` | `p_forderung` | Json, Leser `forderungAkteLesen (admin.ts)` | – | `zahlung_zuruecknehmbar`: Nur dann den Knopf „Zahlung zurücknehmen“ bzw. „Erlass zurücknehmen“ zeigen. `ruecknehmbare_zahlung_id` dabei als `p_zahlung` mitschicken. |
| `forderungen_uebersicht` | `p_filter?` | Json, Leser `forderungenUebersichtLesen (admin.ts)` | – | Die Forderungen eines Mitglieds: `p_filter = {"person_id": …, "grenze": 200}`. |
| `mandat_entsperren` | `p_id` | – | – | Kennung des Mandats mit `stand = gesperrt` aus `person_finanzen`. |
| `person_akte` | `p_person_id` | Json, Leser `personAkteLesen (antrag.ts)` | – | Je Mitgliedschaft `partner` und `pfand_stand`, oben `pfand_cent`. |
| `person_finanzen` | `p_person` | Json, Leser `personFinanzenLesen (admin.ts)` | – |  |
| `personen_uebersicht` | `p_filter?`, `p_limit?`, `p_suche?` | Liste `{beginn, email, ende, geburtsdatum, gesperrt, hat_zugang, id, nachname, nummer, rollen, stand, volle_rechte, vorname}` | – | Suche und Partnerwahl mit `p_filter = mitglieder`. |
| `pfand_erledigen` | `p_mitgliedschaft_id`, `p_art?` | – | – | Hakt den offenen Hinweis ab und setzt den Schlüssel auf „nein“, auch nach dem Austritt. `p_art` ist der gezeigte Hinweis (`hinweis_art` aus `schluesselStand` oder `art` aus `pfand_hinweise`): Verlangt er inzwischen etwas anderes oder gibt es keinen mehr, kommt `23514` mit einer Meldung; dann neu laden. |
| `pfand_hinweise` | – | Liste `{art, betrag_cent, mitgliedschaft_id, name, nummer, person_id, schluessel, seit}` | – | Text mit `pfandHinweisText` (verwaltung.ts, Golden File). `schluessel`: noch draußen. |
| `schluessel_setzen` | `p_mitgliedschaft_id`, `p_ohne_forderung?`, `p_schluessel` | – | – | Ausgeben fordert das Pfand (`pfand_cent`); `p_ohne_forderung` heißt: schon vor der App bezahlt. |
| `zahlung_zuruecknehmen` | `p_forderung`, `p_grund`, `p_zahlung?` | – | – | Grund ist Pflicht, höchstens 500 Zeichen. `p_zahlung` ist `ruecknehmbare_zahlung_id` aus `forderung_akte`: Gibt es inzwischen eine andere Buchung, kommt `23514` mit einer Meldung; dann neu laden. Danach ist die Forderung offen; ein Schlüsselpfand, dessen Schlüssel schon zurück ist oder dessen Mitgliedschaft beendet ist, ist storniert, außer es war schon ausgezahlt. |

### Verwaltung Verein

Seit TCM-134, nur mit vollen Rechten.

| RPC | Parameter | Rückgabe | Auch in | Hinweise |
|---|---|---|---|---|
| `beitragsstaffel_setzen` | `p_beitragsart_id`, `p_staffel` | – | – | Ersetzt die ganze Staffel: Liste aus `{monat_von, monat_bis, anteil_prozent}`, leer heißt voller Beitrag. Vorher `staffelFehler` (Golden File). |
| `rechtstext_aendern` | `p_fassung?`, `p_id`, `p_text_md`, `p_titel` | – | – | Nur bei `aenderbar`; hat jemand zugestimmt oder gilt die Fassung nicht mehr, kommt `23514`. Der geänderte Text bekommt die nächste Fassungsnummer, die `id` bleibt. `p_fassung` ist die Nummer beim Öffnen: Hat inzwischen jemand anderes den Text geändert, kommt `23514` mit einer Meldung. |
| `rechtstext_anlegen` | `p_code`, `p_gilt_fuer?`, `p_text_md`, `p_titel` | `string` | – | Neue Fassung, gilt sofort. Zustimmen muss ihr, wer das Onboarding noch vor sich hat; wer es abgeschlossen hat, wird nicht neu gefragt. Das Formular sagt das. |
| `rechtstexte_uebersicht` | – | Liste `{aenderbar, aktiv, angelegt_am, code, fassung, gilt_fuer, gueltig_ab, id, text_md, titel, zustimmungen}` | – | Gruppiert `rechtstextGruppen` (Golden File). |

### Ideen & Fehler

Seit TCM-100. Jede Person mit Zugang darf, auch ohne Mitgliedschaft; das Thekengerät nicht („An der Theke geht das nicht.“, `42501`). Ohne Anmeldung und ohne Zugang (gesperrt): „Bitte melde dich an.“ (`42501`). Die Liste und das Entfernen für die Verwaltung (`rueckmeldungen_uebersicht`, `rueckmeldung_entfernen`) gehören nicht zum Vertrag der Apps.

| RPC | Parameter | Rückgabe | Auch in | Hinweise |
|---|---|---|---|---|
| `ideen` | `p_sortierung?` | Liste `{angelegt_am, beschreibung, id, ist_eigene, meine_stimme, stimmen, titel}` | – | Alle Ideen ohne Namen und ohne Fehler, ohne Entferntes. `p_sortierung`: `beliebt` (Vorgabe; meiste Stimmen zuerst, bei Gleichstand die neuere) oder `neu` (neueste zuerst); sonst „Diese Sortierung gibt es nicht.“ (`22023`). `ist_eigene` trägt die Marke „Deine Idee“. `beschreibung` ist leer (`null`), wenn es keine gibt; die Apps machen das Feld optional. |
| `idee_stimme_setzen` | `p_id`, `p_dafuer` | `number` | – | Setzt (`true`) oder nimmt (`false`) die eigene Stimme zurück und liefert die neue Zahl der Stimmen. Doppelt setzen zählt einmal. Fehler: „Diese Idee gibt es nicht.“ (`P0002`, auch für Fehler und Entferntes), „Bitte gib an, ob du dafür stimmst.“ (`22023`). |
| `rueckmeldung_anlegen` | `p_art`, `p_titel`, `p_beschreibung?`, `p_plattform?`, `p_version?` | `string` (Kennung) | – | `p_art`: `idee` oder `fehler`. Die Apps schicken `p_plattform` (`ios`, `android`) und die Version der App (`p_version`, höchstens 30 Zeichen). Eine Idee hat sofort die Stimme der Person; einen Fehler liest danach nur die Verwaltung. Fehler (`22023`): „Der Titel braucht mindestens 3 Zeichen.“, „Der Titel darf höchstens 120 Zeichen lang sein.“, „Die Beschreibung darf höchstens 2000 Zeichen lang sein.“, „Diese Plattform kennt die App nicht.“, „Die Version darf höchstens 30 Zeichen lang sein.“, „Bitte wähle, ob es eine Idee oder ein Fehler ist.“; nach 5 Meldungen in 24 Stunden (`23514`): „Du hast in den letzten 24 Stunden schon 5 Ideen oder Fehler gemeldet. Bitte versuche es später noch einmal.“ |

## Basis-RPCs (`nativ`)

In `app-api.json` stehen diese sechs Basis-RPCs unter `nativ` (in `packages/core/scripts/app-api.ts` als `NATIVE_RPCS`).

| RPC | Parameter | Rückgabe | Wofür |
|---|---|---|---|
| `belegungsarten_aktiv` | `p_sorte` | Liste `{dauer_minuten, max_spieler, min_spieler, mitspieler_pflicht, name, position, schluessel}` | Aktive Buchungs- bzw. Sperrarten (`buchung` oder `sperrung`) mit Dauer und Spielerzahlen. |
| `ich` | – | Json, Leser `ichLesen (ich.ts)` | Angemeldete Person: Name, Rollen, Rechte, Zugang, Mitgliedschaft und offene Schritte (Onboarding, Mandat). |
| `mein_mandat` | – | Json, Leser `meinMandatLesen (abrechnung.ts)` | Gültiges eigenes SEPA-Mandat mit Kontoinhaber, Bank, letzten IBAN-Stellen und laufenden Lastschriften. |
| `mein_profil` | – | Json, Leser `meinProfilLesen (profil.ts)` | Stammdaten, Notfallkontakt, Tennisangaben und Mitgliedschaft der angemeldeten Person (Änderungen über `person_aendern`). |
| `plaetze_aktiv` | – | Liste `{id, kurzname, name, position, zusatz}` | Aktive Plätze mit Namen und Reihenfolge. |
| `push_geraet_aktiv` | `p_token` | `boolean` | Prüft, ob dieses Gerät für die angemeldete Person aktiv registriert ist. |

## Edge Function `member-login`

Die Apps rufen sie nicht auf. Ihre Aktionen (`einladen`, `einladung_erneut`, `passwort_zuruecksetzen`, `email_aendern`, `stand`, `theke_anlegen`, `theke_passwort`) verlangen volle Rechte und gehören zur Verwaltung im Web. Die frühere Aktion `kind_einladen` gibt es seit TCM-128 nicht mehr.

## Push

Die Apps melden APNs- bzw. FCM-Marken mit `push_geraet_anmelden` an (`p_anbieter`: `apns` oder `fcm`, Pflicht). Eine Marke, die noch für eine andere Person mit Zugang aktiv ist, zieht nicht um. `push_geraet_aktiv(p_token)` sagt, ob das Gerät noch angemeldet ist.

Der Versand (`pushes_abholen`, nur die Edge Function `notification-pushes`) liefert je Empfänger die Geräte und die Einträge mit `betrifft_name` und `betrifft_vorname`; betrifft ein Eintrag eine andere Person, trägt der Titel deren Vornamen davor („Kai: Gastgebühr prüfen“). Als Daten kommen `ziel` und, wenn eindeutig, `art`, `gruppe`, `veranstaltung_id` und `belegung_id` mit; bei APNs neben `aps`, bei FCM in `data`.

## Realtime

| Kanal | Abo | Wo | Verhalten |
|---|---|---|---|
| `plan-<datum>` | `postgres_changes`, Event `*`, Schema `public`, Tabelle `belegungen` | Plätze | Jede Änderung lädt den Tagesplan neu, höchstens einmal pro Sekunde. Der Kanal filtert nicht nach Tag, RLS bestimmt, was ankommt. Nach dem Aufwachen der App wird ohnehin neu geladen, weil der Kanal im Hintergrund nichts sieht. Beim Wechsel des Tages wird der Kanal neu aufgebaut. |

Ein Widget abonniert nichts, es lädt im Zeitplan.
