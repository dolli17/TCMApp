# Umbau, Teil 13: Phase 2, Paket 3b (Versand: Benachrichtigungen, Mail, Push)

Stand: Entwurf, 09.12.2026. Grundlage: Teil 9 (`09-kern-grundlage.md`, Regeln 1.2 und Entscheidung 3), Teil 8 (`08-uebriges.md`, Abschnitte 4 bis 6), `docs/umbau/funktionen.md`.

Die Datenbank entscheidet jetzt, wer welche Benachrichtigung auf welchem Weg bekommt (Katalog `benachrichtigungsarten`, `private.mail_zustellbar`, `private.push_zustellbar`). Vorlagen und Functions filtern nicht mehr. Sie holen ab, gruppieren, beschriften und senden.

## 1. Umfang und Grenzen

**Im Paket:** `benachrichtigungen.ts`, `mailvorlage.ts`, `pushvorlage.ts` mit ihren Tests; die Functions `supabase/functions/notification-mails` und `notification-pushes` mit ihren Deno-Tests; `supabase/functions/_tests/attrappe.ts`, soweit die beiden Functions sie brauchen; ein neuer Golden-Bereich `versand`; die eigenen Zeilen in `index.ts`; ein Absatz in `docs/goLive.md` (Abschnitt 7).

**Nicht im Paket:** alles aus Teil 9, Regel 9; die Module aus Paket 3a; `member-login`, `mitgliedsantrag` und `antragsmail.ts` (Paket 4); `supabase/config.toml`, Migrationen, `apps/`. `dienstschluessel.ts`, `versandstapel.ts`, `brevo.ts`, `apns.ts`, `fcm.ts`, `jwt.ts` bleiben, wie sie sind.

**Braucht keine Datenbank.** Kein `db:reset`, kein `db:test`, kein `pnpm verify:ci` lokal. Geprüft wird mit `pnpm --filter @tcm/core typecheck`, `test`, `build:golden`, `pnpm test:functions` (Deno), ESLint über `packages` und `supabase/functions` und am Ende die CI. Die Functions werden nirgends ausgerollt.

Die Vorlagen liegen im Kern und sind per Symlink neben den Functions. Sie laufen in Deno und haben deshalb keine Importe. Was Vorlage und `benachrichtigungen.ts` gemeinsam wissen müssen (Gruppen), steht in beiden, und ein Test hält es gleich.

## 2. Ein Eintrag

So liefern ihn `mails_abholen` und `pushes_abholen` in `eintraege`, und so heißt er im Kern:

```
art, gruppe, titel, text, angelegt_am, betrifft_name, veranstaltung_id, belegung_id
```

`gruppe` ist einer von `buchung, veranstaltung, geld, mitgliedschaft, verwaltung`. `betrifft_name` ist gesetzt, wenn die Nachricht an den Vertreter geht und ein Kind betrifft. `meine_benachrichtigungen` liefert dieselben Felder, dazu `id`, `gelesen_am`, `betrifft_id`.

Die Typen `Posten` (Mail) und `PushPosten` bekommen diese Felder. Kein Modul erkennt eine Art mehr an einem englischen Präfix (`booking_`, `charge_`, `event_`).

## 3. Benachrichtigungen in der Oberfläche (`benachrichtigungen.ts`)

- `BENACHRICHTIGUNGS_GRUPPEN`: je Gruppe Bezeichnung, Symbol und Ziel im Web.

| Gruppe | Bezeichnung | Symbol | Ziel im Web | Linktext |
|---|---|---|---|---|
| `buchung` | Buchungen | `platz` | `/plan/meine` | Meine Buchungen |
| `veranstaltung` | Veranstaltungen | `glocke` | die Veranstaltung, sonst `/verein/veranstaltungen` | Zur Veranstaltung / Veranstaltungen |
| `geld` | Konto | `geld` | `/konto` | Zum Konto |
| `mitgliedschaft` | Mitgliedschaft | `person` | `/konto` | Zum Konto |
| `verwaltung` | Verwaltung | `glocke` | `/admin` | Zur Verwaltung |

- `notificationSymbol(n)` nimmt jetzt den Eintrag (`art`, `gruppe`). `storno` bekommen die Arten, die etwas absagen: `buchung_storniert`, `buchung_verdraengt`, `buchung_ausgetragen`, `veranstaltung_abgesagt`. Sonst gilt das Symbol der Gruppe, für eine unbekannte Gruppe `glocke`. Die fünf Symbole bleiben; ein neues bräuchte Bilder in Web und Apps.
- `notificationWebZiel(n)` liefert Pfad und Linktext nach der Tabelle. Mit `veranstaltung_id` führt es zur Veranstaltung, gleich welche Gruppe.
- `notificationZiel(n)` (Pfade für die Apps) bleibt bei der Veranstaltung: mit `veranstaltung_id` wie bisher, sonst `null`. Die übrigen Ziele der Apps legt Phase 3 fest.
- Neu `benachrichtigungTitel(n)`: der Titel, mit `betrifft_name` davor: „Kai: Deine Buchung wurde storniert“. Ohne `betrifft_name` der Titel allein.
- `groupNotifications` liest `angelegt_am`.
- Ein Test liest die Gruppen und die Arten aus den Migrationen: jede Gruppe des Katalogs hat einen Eintrag, jede Art mit Symbol `storno` gibt es.

## 4. Mail (`mailvorlage.ts`)

- **Ziel und Anrede nach Gruppe.** Sind alle Einträge aus einer Gruppe, gelten ihr Satz und ihr Knopf; sonst der allgemeine.

| Einträge | Einleitung | Knopf | Ziel |
|---|---|---|---|
| nur `buchung` | an deinen Platzbuchungen hat sich etwas geändert: | Meine Buchungen ansehen | `/plan/meine` |
| nur `geld` | es gibt Neues zu deinem Konto beim Verein: | Konto ansehen | `/konto` |
| nur `veranstaltung` | es gibt Neues zu Veranstaltungen im Verein: | Veranstaltung ansehen (eine) / Veranstaltungen ansehen | die Veranstaltung / `/verein/veranstaltungen` |
| nur `mitgliedschaft` | es gibt Neues zu deiner Mitgliedschaft: | Konto ansehen | `/konto` |
| nur `verwaltung` | in der Verwaltung gibt es etwas zu tun: | Zur Verwaltung | `/admin` |
| gemischt | es gibt Neues aus dem Verein: | In der App ansehen | Startseite |

  Die bisherigen Sätze bleiben, wo es sie gab; die Sitzung gleicht die Tabelle mit dem heutigen Wortlaut ab und nennt Abweichungen im PR.
- **Betreff:** bei einem Eintrag dessen Titel (mit `betrifft_name` davor wie in 3), sonst „n Hinweise vom TC Muckensturm“.
- **Zeilen:** Titel mit `betrifft_name` davor, Text, Zeit. Weiter höchstens 20 Einträge, der Rest gezählt.
- **Fußzeile.** Die alte Einwilligung „E-Mails zu Buchungen“ gibt es nicht mehr. Neu:
  - gewöhnlich: „Welche E-Mails du bekommst, stellst du unter Konto → Einwilligungen → E-Mail-Benachrichtigungen ein. In der App stehen immer alle.“
  - enthält die Mail nur Pflichtmails (heute `lastschrift_angekuendigt`): „Diese E-Mail bekommst du immer: Eine Lastschrift müssen wir dir vorher ankündigen.“ Ohne Hinweis aufs Abstellen.
  - gemischt: der gewöhnliche Satz, dazu „Die Ankündigung einer Lastschrift kommt immer per E-Mail.“
- **Pflichtmail erkennen:** `eintraege` trägt kein Feld dafür. Die Vorlage führt die Liste der Pflichtarten selbst (`PFLICHTMAIL_ARTEN`), und ein Test vergleicht sie mit dem Katalog in den Migrationen (`pflichtmail = true`). Im PR steht das als Fund für die Sammel-Migration: `mails_abholen` könnte `pflichtmail` je Eintrag mitliefern.
- HTML und Text bleiben im Aufbau; alles, was aus der Datenbank kommt, wird weiter maskiert.

## 5. Push (`pushvorlage.ts`)

- Ein Eintrag: Titel (mit `betrifft_name` davor) und Text.
- Mehrere: Sammeltitel nach Gruppe, Text die Titel mit „ · “.

| Einträge | Titel |
|---|---|
| nur `buchung` | n Änderungen an deinen Buchungen |
| nur `veranstaltung` | n Neuigkeiten zu Veranstaltungen |
| nur `geld` | n Neuigkeiten zu deinem Konto |
| nur `mitgliedschaft` | n Neuigkeiten zu deiner Mitgliedschaft |
| nur `verwaltung` | n Aufgaben in der Verwaltung |
| gemischt | n Neuigkeiten vom TC Muckensturm |

- `pushZiel`: genau eine Veranstaltung (`veranstaltung_id`) öffnet sie, sonst `/nachrichten`. Wie bisher.

## 6. Functions

### 6.1 Beide

- **Wer ruft:** der Dienstschlüssel (wie bisher) oder ein angemeldeter Nutzer mit vollen Rechten. Die Prüfung liest `ich()` mit dem Token des Aufrufers und verlangt `zugang` und `volle_rechte` (gelesen wie `ichLesen` es tut; die Function hat keine Importe aus dem Kern außer den Symlinks, deshalb liest sie die zwei Felder selbst und prüft streng auf `true`). `am_i_admin` gibt es nicht mehr.
- **Abholen und Freigeben** mit dem Dienstschlüssel. `authenticated` darf die RPCs nicht rufen.
- Antworten, Statuscodes und Trockenlauf ohne Schlüssel bleiben.

### 6.2 `notification-mails`

| Schritt | Bisher | Neu |
|---|---|---|
| Abholen | `claim_notification_mails({p_limit: 200})` | `mails_abholen({p_limit: 200})` |
| Zeile | `member_id, email, first_name, notification_ids, items` | `empfaenger_id, email, vorname, ids, eintraege` |
| Freigeben | `release_notification_mails({p_ids})` | `mails_freigeben`, Argumente nach `database.types.ts` |

Die Datenbank hat schon geprüft, ob die Mail zustellbar ist. Die Function filtert nicht nach Art, Adresse oder Vorliebe.

### 6.3 `notification-pushes`

| Schritt | Bisher | Neu |
|---|---|---|
| Abholen | `claim_notification_pushes` | `pushes_abholen`: `empfaenger_id, geraete [{token, anbieter}], ids, eintraege` |
| Gerät | `{token, provider}` | `{token, anbieter}` (`zustellung.ts`) |
| Totes Gerät | `disable_push_token({p_token})` | `push_geraet_stilllegen({p_token})` |
| Freigeben | `release_notification_pushes` | `pushes_freigeben` |

**Daten im Push** (Teil 9, Entscheidung 3):

| Schlüssel | Wert | Wann |
|---|---|---|
| `ziel` | Pfad aus `pushZiel` | immer (Name wie bisher; heißt er heute anders, bleibt der heutige Name) |
| `art` | die Art | wenn alle Einträge dieselbe Art haben |
| `gruppe` | die Gruppe | wenn alle Einträge aus einer Gruppe sind |
| `veranstaltung_id` | die Kennung | wenn alle Einträge dieselbe Veranstaltung nennen |
| `belegung_id` | die Kennung | wenn alle Einträge dieselbe Belegung nennen |

`kind` und `event_id` entfallen ohne Übergang. Vor dem Go-live gibt es nur Testgeräte.

### 6.4 Attrappe und Tests

- `attrappe.ts` prüft jeden RPC-Namen gegen die Funktionen in `database.types.ts` (als Liste gelesen) und wirft bei einem unbekannten Namen. So fällt ein vergessener alter Name auf, auch wenn Test und Function denselben Fehler teilen. Die Prüfung gilt für alle, die die Attrappe nutzen; für `member-login` und `mitgliedsantrag` (Paket 4, noch alte Namen) gibt es einen Schalter, der sie bis dahin abstellt, und der PR nennt ihn.
- Die Deno-Tests der beiden Functions laufen mit den neuen Namen und Zeilen. Neu: ein Nutzer ohne volle Rechte wird abgewiesen; ein Nutzer mit vollen Rechten stößt an; `ich()` mit `zugang: false` wird abgewiesen; ein totes Gerät wird stillgelegt; Freigeben nach einem Fehler; die Daten im Push in allen Zeilen der Tabelle.

## 7. Lokal anstoßen

Lokal fehlen die Vault-Einträge `funktionen_url` und `dienst_schluessel`, der Cron stößt deshalb nichts an. `docs/goLive.md` bekommt beim Hinweis zu den Vault-Einträgen einen Absatz, wie man den Versand lokal von Hand auslöst (Aufruf der Function mit dem lokalen Dienstschlüssel, Mailpit). Keine Schlüssel im Text.

## 8. Golden Files

Neuer Bereich `versand` (`src/golden/faelle/versand.ts`, `aufrufe/versand.ts`, je eine Zeile in der Zusammenführung):

- `notificationSymbol`: je Gruppe ein Fall, die vier Storno-Arten, eine unbekannte Gruppe
- `notificationZiel`: mit und ohne Veranstaltung
- `pushMeldung`: ein Eintrag, mit `betrifft_name`, mehrere je Gruppe, gemischt
- `benachrichtigungTitel`: mit und ohne `betrifft_name`

## 9. Tests

1. `benachrichtigungen.ts`: Tabelle aus 3, Abgleich mit den Migrationen, `groupNotifications` mit `angelegt_am`.
2. Mailvorlage: jede Zeile der Tabelle in 4, Betreff, `betrifft_name`, die drei Fußzeilen, mehr als 20 Einträge, Maskierung von HTML in Titel, Text und `betrifft_name`, Pflichtarten gegen den Katalog.
3. Pushvorlage: jede Zeile der Tabelle in 5, Ziel.
4. Gleichstand der Gruppen in `benachrichtigungen.ts`, `mailvorlage.ts` und `pushvorlage.ts`.
5. Deno-Tests nach 6.4.
6. Golden-Test grün; `typecheck`, `test`, `test:functions`, ESLint.

## 10. Was der PR nennt

- neue und geänderte Golden Files (Regel 7)
- alle Texte als Tabelle: Einleitungen, Knöpfe, Fußzeilen der Mail, Sammeltitel im Push, Bezeichnungen der Gruppen
- die Daten im Push vorher und nachher, für die Apps in Phase 3
- Fundstellen in `apps/web`, die brechen (für Phase 3)
- was an der Datenbank aufgefallen ist, nicht behoben (darunter `pflichtmail` in `eintraege`)
- Fragen an Lucas

## 11. Bewusst anders als bisher

| Bisher | Neu |
|---|---|
| Gruppe aus englischen Präfixen der Art | `gruppe` aus dem Katalog |
| drei Gruppen in Mail und Push | fünf, dazu Mitgliedschaft und Verwaltung |
| Nachricht an den Vertreter ohne Namen des Kindes | `betrifft_name` vor dem Titel |
| Fußzeile nennt „E-Mails zu Buchungen“ | nennt „E-Mail-Benachrichtigungen“; die Pflichtmail ohne Hinweis aufs Abstellen |
| Function prüfte `am_i_admin` | `ich()` mit `volle_rechte` |
| Function und Vorlage filterten mit | die Datenbank entscheidet, die Function sendet |
| Push-Daten `kind`, `event_id` | `art`, `gruppe`, `veranstaltung_id`, `belegung_id` |
| Attrappe nahm jeden RPC-Namen | prüft gegen `database.types.ts` |
