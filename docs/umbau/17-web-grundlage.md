# Umbau, Teil 17: Web, Grundlage (Phase 3, Paket W0)

Phase 3 stellt die Clients auf die neue Datenbank und den neuen Kern um. Dieses Paket legt im Web den Boden, auf dem die Bereichs-Pakete (W1 und folgende) nebeneinander arbeiten: wer angemeldet ist, für wen gehandelt wird, die Weichen der Middleware, der Aufruf des Anmeldedienstes, das Rüstzeug der E2E-Tests und eine Prüfung, die in der CI zeigt, wie weit das Web ist.

Es gilt weiter: Geschäftsregeln stehen in der Datenbank, Sätze und Rechnen im Kern (`@tcm/core`). Das Web ruft RPCs und zeigt an. Es liest keine Tabelle direkt, wo es eine RPC gibt. Felder heißen wie in der Datenbank.

## 1. Regeln für alle Web-Pakete der Phase 3

1. **Keine Migration, keine Änderung an `packages/core/src` oder `supabase/`.** Fehlt dem Web etwas im Kern oder in der Datenbank, steht es im PR unter „Fehlt“, mit Vorschlag. Ausnahme: ein offensichtlicher Fehler im Kern, mit Test, als eigener Commit.
2. **Die Oberfläche bleibt, wie sie ist.** Aussehen, Aufbau und Wörter ändern sich nur, wo das neue Modell es verlangt (etwa „Person“ statt „Mitglied“, wo jemand kein Mitglied ist; die Kündigung als Antrag). Vor jeder Änderung an der Oberfläche `docs/design/README.md` und `docs/design/web.md` lesen, der Skill `webdesign` führt. Neue Bausteine kommen in `web.md`.
3. **Zuordnung alt → neu:** `docs/umbau/funktionen.md` (alle alten Funktionen mit ihrem Nachfolger) und, sobald gemergt, `docs/umbau/16-uebergabe-phase-3.md`. Was die neue RPC liefert, steht in `packages/core/src/database.types.ts`, in den Lesern des Kerns (`xLesen`) und in den Beispielen unter `packages/core/src/beispiele/`. Weicht ein Dokument von `database.types.ts` ab, gilt `database.types.ts`.
4. **Antworten als `jsonb`** gehen immer durch den Leser des Kerns, nie durch einen eigenen Cast.
5. **Fehler** übersetzt `translateDbError` aus dem Kern. Eigene Sätze für Fälle, die die Datenbank schon meldet, schreibt das Web nicht.
6. **Mannschaften entfallen.** Seiten, Komponenten, Aktionen und E2E-Tests dazu werden gelöscht, samt der Einträge in der Navigation.
7. **Server Actions fremder Bereiche:** Eine Komponente importiert Aktionen nur aus ihrem eigenen Bereich. Wo das heute anders ist, bleibt der Import bestehen, bis das Paket des Besitzers die Aktion umgestellt hat; kein Paket ändert Dateien eines anderen.
8. **Lokale Datenbank:** Kein `db:reset`, kein `db:test`, kein `verify`, kein `verify:ci`, kein E2E, solange die orchestrierende Sitzung es nicht ausdrücklich freigibt. Erlaubt: `pnpm --filter @tcm/web typecheck`, `pnpm exec eslint apps/web`, `pnpm --filter @tcm/core test`, `node scripts/web-umbau.mjs` (Abschnitt 6) und lesende Aufrufe gegen den lokalen Stack. Der Stack kann von einer anderen Sitzung jederzeit zurückgesetzt werden.
9. **E2E:** Jedes Paket zieht die E2E-Dateien seines Bereichs auf die neuen Helfer, Konten und Namen um, ohne sie auszuführen. Ausgeführt und repariert werden sie im Schlusspaket.

## 2. Wer bin ich: `lib/supabase/server.ts`

`getCurrentMember()` entfällt. An seine Stelle tritt:

```ts
/** Angemeldetes Konto und die Antwort von ich(). null ohne Sitzung. Je Anfrage einmal (React cache). */
export const ichHolen: () => Promise<{ user: User; ich: Ich } | null>;
```

- Ruft `auth.getUser()` und danach `rpc("ich")` **ohne** den Kopf `x-tcm-person`, liest mit `ichLesen`. Scheitert der Aufruf, gilt `ichLesen(null)` (kein Zugang, keine Rechte).
- Rechte in der Oberfläche: `ich.volle_rechte` für alles, was bisher `isAdmin(roles)` prüfte; `hatPlatzRechte(ich.rollen)` für `darfPlaetze`; `ich.theke` für das Thekengerät; `ich.mitglied` dafür, ob jemand buchen und Getränke nehmen darf. `lib/supabase/rollen.ts` wird entsprechend klein oder entfällt.
- Die eigene Kennung ist `ich.person?.id`. Namen `first_name`/`last_name` heißen `vorname`/`nachname`.

Dieses Paket stellt alle Aufrufer von `getCurrentMember()` in **seinen** Dateien um (Abschnitt 7). Für die übrigen bleibt bis zum jeweiligen Bereichs-Paket ein Typfehler stehen; das ist gewollt und steht in der Liste aus Abschnitt 6.

## 3. Für wen handle ich: der Umschalter

Ein Elternteil handelt für sein Kind, ein Zahler sieht die Abrechnung der Personen, für die er zahlt (`packages/core/src/ich.ts`, dort steht auch, welcher Kopf zu welchem Aufruf gehört).

**Neue Datei `lib/person.ts` (nur Server):**

| Export | Bedeutung |
|---|---|
| `PERSON_COOKIE = "tcm-person"` | Cookie mit der gewählten Kennung: `httpOnly`, `sameSite: "lax"`, `secure` wie die übrigen Cookies, Pfad `/`, ohne Ablaufdatum (Sitzung) |
| `gewaehltePersonId()` | liest das Cookie, sonst `null` |
| `handelndePerson(ich)` | `gewaehltePerson(ich, cookie)` aus dem Kern: nie eine fremde Person |
| `supabaseFuerPerson()` | Server-Client mit `handelnKopf(ich, cookie)`. Für alle Seiten und Aktionen der Mitgliederbereiche (Start, Plätze, Verein, Konto, Nachrichten) |
| `supabaseFuerAbrechnung()` | Server-Client mit `abrechnungKopf(ich, cookie)`. Nur für `mein_beitrag` und `meine_forderungen` |

`createServerSupabase()` bleibt der Client **ohne** Kopf: für die Verwaltung (`/admin`), die Theke, die Anmeldung und alles, was die eigene Person betrifft. Die Verwaltung sendet den Kopf nie.

**Server Action `personWaehlen(personId)`** (eigene Datei mit `"use server"`): prüft gegen `ichHolen()`, dass die Kennung in `abrechnungsPersonen(ich)` steht, setzt das Cookie (oder löscht es für die eigene Person) und ruft `revalidatePath("/", "layout")`. Eine fremde Kennung wird stumm verworfen.

**Abmelden und Kontowechsel** löschen das Cookie (`AbmeldeKnopf`, Middleware beim Abmelden wegen Inaktivität oder fehlendem Zugang).

**Lehnt die Datenbank den Kopf ab** (`istHandelnAbgelehnt` aus `errors.ts`, etwa weil die Vertretung inzwischen endete): Cookie löschen und die Seite neu laden. Dafür eine Hilfe `handelnAbgelehntBehandeln(error)` in `lib/person.ts`, die Bereichs-Pakete nutzen sie.

**Oberfläche:** Der Umschalter erscheint nur, wenn `abrechnungsPersonen(ich).length > 1`. Er sitzt im Seitenmenü über dem Konto-Eintrag und am Telefon oben auf der Seite „Konto“; Beschriftung je Person aus `umschalterText`. Personen mit `art = "zahler"` stehen in der Liste unter der Zwischenzeile „Nur Abrechnung“. Ist eine andere Person gewählt, zeigt die Kopfzeile jeder Mitgliederseite einen schmalen Hinweis „Du handelst für Vorname“ mit dem Knopf „Zurück zu mir“. Ist eine Person mit `art = "zahler"` gewählt, gilt das nur für die Abrechnung: Alle anderen Seiten handeln für die eigene Person und zeigen keinen Hinweis. Bausteine dafür aus `web.md` nehmen; der Umschalter selbst kommt als neuer Baustein in `web.md`.

## 4. Middleware

- `rpc("mein_zugang")` wird `rpc("ich")` (ohne Kopf), gelesen mit `ichLesen`.
- `zugang: false` und nicht `theke`: abmelden und nach `/kein-zugang?grund=…` wie bisher, Grund über `zugangsGrund`. Das Cookie `tcm-person` wird dabei gelöscht.
- `onboarding_offen`: Weiche nach `/onboarding` wie bisher.
- Thekenkonto (`theke: true`): darf nur `/kiosk` und die öffentlichen Seiten; alles andere leitet nach `/kiosk`. (Prüfen, wie es heute geregelt ist, und das Verhalten erhalten.)
- Fällt der Aufruf aus, geht es weiter wie heute (die Datenbank sperrt selbst).
- CSP, Nonce, Inaktivität und die öffentlichen Pfade bleiben unverändert.

## 5. Anmeldedienst: `lib/supabase/member-login.ts`

Der Vertrag steht in `packages/core/src/anmeldedienst.ts` (`AnmeldedienstAnfrage`, `AnmeldedienstAntwort`). Die Datei im Web wird ein dünner, typisierter Aufruf:

```ts
export async function anmeldedienst(anfrage: AnmeldedienstAnfrage): Promise<AnmeldedienstAntwort>;
```

- Reicht das Token der Sitzung weiter wie bisher. Trägt die Antwort `code`, geht die Meldung durch `translateDbError`; Verbindungsfehler werden `VERBINDUNGSFEHLER_TEXT`.
- Die alten Aktionen (`anlegen`, `antrag_annehmen`, `login_deaktivieren`, `login_aktivieren`, `loeschen`, `einladung_status`) und ihre Typen entfallen. Was sie taten, rufen die Bereichs-Pakete jetzt als RPC (`person_anlegen`, `antragsperson_annehmen`, `person_sperren`, `konto_loeschen`, `konto_loeschen_verwaltung`) und danach, wo nötig, `anmeldedienst({ aktion: "einladen", … })`.
- `lib/einladungen.ts` nimmt den Stand aus der Aktion `stand` (`AnmeldungStand`) und rechnet mit `einladungsStatus` aus dem Kern.

## 6. Fortschritt messen: `scripts/web-umbau.mjs` und `apps/web/umbau-offen.txt`

Das Web wird erst mit dem letzten Bereichs-Paket ganz grün. Damit die CI bis dahin trotzdem jedes Paket prüft:

- `apps/web/umbau-offen.txt`: eine Zeile je Datei unter `apps/web` (Pfad ab der Wurzel des Repos, sortiert), die noch Typfehler haben darf. Dieses Paket erzeugt die Liste am Ende aus dem Stand nach seiner Arbeit.
- `node scripts/web-umbau.mjs` ruft `tsc --noEmit --pretty false` für `@tcm/web`, sammelt die Dateien mit Fehlern und
  - **scheitert,** wenn eine Datei Fehler hat, die nicht in der Liste steht (mit den Fehlern dieser Dateien),
  - **scheitert,** wenn in der Liste eine Datei steht, die es nicht mehr gibt,
  - **meldet nur,** wenn eine Datei der Liste keine Fehler mehr hat („kann aus der Liste“),
  - gibt am Ende aus: so viele Dateien offen, so viele Fehler.
  - `--schreiben` schreibt die Liste neu aus dem Stand (nur dieses Paket und das Schlusspaket nutzen das).
- ESLint: `pnpm exec eslint apps/web` läuft über alle Dateien, die **nicht** in der Liste stehen. Das Skript ruft ESLint dafür selbst mit den übrigen Dateien auf.
- `scripts/ci-lokal.sh`, Stufe 2: nach den Prüfungen des Kerns läuft `node scripts/web-umbau.mjs`. Der Kommentar oben im Skript beschreibt das. Stufe 3 bleibt, wie sie ist; `UMBAU_PHASE` bleibt 2. `.github/` wird in diesem Paket nicht geändert.
- Jedes Bereichs-Paket nimmt seine Dateien aus der Liste. Am Ende ist die Liste leer, das Schlusspaket löscht sie samt Skript und stellt auf Stufe 3.

Das Skript bekommt einen kleinen Test für das Zerlegen der `tsc`-Ausgabe (Vitest, wo die übrigen Tests für `scripts/` liegen; gibt es dort keine, dann `node --test`).

## 7. Dateien dieses Pakets

Dieses Paket stellt um und nimmt aus der Liste:

- `apps/web/src/lib/supabase/*`, `lib/person.ts` (neu), `lib/einladungen.ts`, `lib/konto-kanal.ts`, `lib/inaktivitaet.ts`, `lib/pfad.ts`, `lib/sicherheit.ts`
- `apps/web/src/middleware.ts`
- `apps/web/src/app/layout.tsx`, `error.tsx`, `global-error.tsx`, `not-found.tsx`
- `components/Navigation.tsx`, `KontoWaechter.tsx`, `AbmeldeKnopf.tsx`, `Inaktivitaet.tsx`, `MenueSchliessen.tsx`, der neue Umschalter
- `app/login`, `app/kein-zugang`, `app/passwort-setzen`, `app/passwort-vergessen`, `components/LoginKarte.tsx`, `AnmeldeBuehne.tsx`, `AnmeldeFeld.tsx`
- `app/impressum`, `datenschutz`, `satzung`, `beitragsordnung`, `components/Rechtsseite.tsx`, `Rechtstext.tsx`, `app/.well-known`
- Mannschaften löschen: `app/admin/mitglieder/mannschaften`, `app/konto/mannschaft`, `components/Mannschaft*.tsx`, `AufstellungKarte.tsx`, `e2e/mannschaft.spec.ts`, die Einträge in der Navigation. Importiert eine Datei eines anderen Bereichs etwas davon, bleibt dort ein Typfehler stehen (Liste).
- E2E-Rüstzeug (Abschnitt 8)
- `scripts/web-umbau.mjs`, `apps/web/umbau-offen.txt`, `scripts/ci-lokal.sh`

Die Navigation zeigt die Einträge nach `ich`: Verwaltung bei `volle_rechte`, Plätze-Verwaltung bei Platzrechten, Buchen und Getränke nur bei `mitglied` (wer kein Mitglied ist, sieht Konto, Nachrichten, Veranstaltungen und den Weg zum Antrag). Die Zähler in der Navigation (Glocke und Ähnliches) rufen die neuen RPCs; gehört der Zähler einem anderen Bereich, dessen Aktion noch alt ist, bleibt der Aufruf in der Navigation selbst neu geschrieben.

**Nicht in diesem Paket:** `app/page.tsx` (Startseite), `app/onboarding`, `app/antrag`, `app/plan`, `app/verein`, `app/konto`, `app/admin`, `app/kiosk` und ihre Komponenten.

## 8. E2E-Rüstzeug

Ohne die Tests auszuführen:

- **Konten:** Der Seed (`supabase/seed.sql`, Kopfkommentar) nennt die neuen Konten und Personen. `e2e/hilfen.ts` bekommt `NUTZER` und die festen Kennungen aus dem Seed; die Namen der Umgebungsvariablen (`DEV_USER_*`) werden dem Seed angepasst und in `.env.example`, `scripts/e2e.sh` und der Dokumentation nachgezogen. `.github/workflows/ci.yml` nennt dieselben Variablen; dieses Paket ändert die Datei nicht, sondern nennt im PR die Zeilen, die das Schlusspaket dort ändern muss.
- **Datenbank-Helfer:** `e2e/lokale-db.ts`, `testbestand-zuruecksetzen.ts`, `onboarding-zuruecksetzen.ts`, `aufraeumen.ts`, `verwaltung-hilfen.ts` und `edge-functions.ts` auf die neuen Tabellen, RPCs und den neuen Anmeldedienst. Die Namen der Helfer bleiben, wo es geht, damit die Bereichs-Pakete wenig ändern müssen; jede geänderte Signatur steht im PR.
- Braucht ein Helfer einen Zustand, den der Seed nicht hat, steht das im PR unter „Fehlt“ (der Seed wird hier nicht geändert).
- `e2e/sicherheit.spec.ts`, `kein-zugang.spec.ts`, `well-known.spec.ts`, `anmeldung-ios-stil.spec.ts`, `menue-schliessen.spec.ts` gehören diesem Paket.

## 9. Prüfung und PR

1. `node scripts/web-umbau.mjs` ist grün: keine Datei dieses Pakets steht in der Liste (außer mit Grund im PR), ESLint für die übrigen Dateien ist grün.
2. `pnpm --filter @tcm/core test` und `pnpm exec eslint packages scripts` grün.
3. Agent `pruefer` vor dem PR.
4. PR nach `umbau`, Titel „Umbau W0: Web-Grundlage“. Er nennt: die Zahl der offenen Dateien und Fehler je Bereich (aus dem Skript), geänderte Signaturen der E2E-Helfer, „Fehlt“, Entscheidungen, Fragen an Lucas mit Vorschlag, und ehrlich, was nicht geprüft wurde (kein Build, kein E2E, nichts im Browser gesehen).
