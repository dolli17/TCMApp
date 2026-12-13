# Umbau, Teil 14: Anmeldedienst und Mitgliedsantrag (Phase 2, Paket 4)

Es gelten alle Regeln aus Teil 9 (`09-kern-grundlage.md`). Dieses Paket stellt die Edge Functions `member-login` und `mitgliedsantrag` auf die neue Datenbank um und ergänzt im Kern, was Web und Apps für Antrag und Zugänge brauchen.

## 1. Umfang und Grenzen

**Im Paket:**

- `supabase/functions/member-login/` (Neuschrieb der Abläufe), `supabase/functions/mitgliedsantrag/`
- `supabase/functions/_tests/member-login.test.ts`, `mitgliedsantrag.test.ts`, in `attrappe.ts` nur die Liste `OHNE_NAMENSPRUEFUNG` (wird leer)
- im Kern: `antragsmail.ts`, `adresshinweis.ts` (nur, falls ein Feldname es verlangt), neu `anmeldedienst.ts`, neu `antrag.ts`, `einladung.ts` (Kommentar), Tests und Beispiele dazu
- `docs/native/` nur, wenn dort der alte Vertrag von `member-login` steht (dann die Stelle nennen, nicht umschreiben)

**Nicht im Paket:** Migrationen, `apps/`, `supabase/config.toml`, `.github/`, die Functions des Versands, die gemeinsamen Dateien aus Paket 0. `apps/web/src/lib/supabase/member-login.ts` und alle Aufrufer bleiben rot bis Phase 3; der PR nennt sie.

**Reihenfolge der Commits:** Kern (`anmeldedienst.ts`, `antrag.ts`, `antragsmail.ts`), `mitgliedsantrag`, `member-login`, Tests und Attrappe.

## 2. Was sich am Modell geändert hat

| Bisher | Neu |
|---|---|
| Jedes Mitglied hat einen Login (Login-Pflicht). Die Function legt erst den Login an, dann das Mitglied, und räumt auf, wenn es scheitert | Zuerst entsteht die Person, danach der Zugang (Teil 2, 4.4). Eine Person ohne Zugang ist erlaubt. Scheitert die Einladung, lädt die Verwaltung erneut ein |
| `am_i_admin()` | `ich()` mit dem Token des Aufrufers, `zugang` und `volle_rechte` streng `true` (wie `darfAnstossen` in `notification-mails`) |
| Function legt Mitglieder an und nimmt Anträge an | Das tut der Client direkt über `person_anlegen` und `antragsperson_annehmen`. Die Function lädt nur noch ein |
| Function löscht und anonymisiert, danach den Login | `konto_loeschen`, `konto_loeschen_verwaltung` löschen die Zeile in `auth.users` selbst. Die Function hat damit nichts mehr zu tun |
| Sperren: Bann in `auth` und `set_login_disabled` | Nur `person_sperren` (Client direkt). **Kein Bann in `auth`:** Eine gesperrte Person bekommt von der Datenbank nichts mehr (`ich()` liefert `grund: gesperrt`), ein zweiter Schalter in `auth` könnte nur auseinanderlaufen. Entscheidung dieser Spezifikation, der PR nennt sie |
| Function liest `members`, `member_roles`, `kiosk_devices`, `membership_applications` | Keine Tabelle mehr mit dem Dienstschlüssel. Gelesen wird über `person_fuer_anmeldung` und `anmeldung_stand` (beide nur `service_role`) |
| Thekengeräte nur per SQL | Aktion `theke_anlegen` |
| Zugang für ein Kind gab es nicht | Aktion `kind_einladen` für den Vertreter |

## 3. Kern

### 3.1 `anmeldedienst.ts` (neu)

Der Vertrag zwischen Client und `member-login`, als Typen und Konstanten **ohne Importe**, damit ein Symlink neben der Function liegen kann (wie `mailvorlage.ts`). `index.ts` exportiert die Datei.

- `AnmeldedienstAktion`: `"einladen" | "kind_einladen" | "einladung_erneut" | "passwort_zuruecksetzen" | "email_aendern" | "stand" | "theke_anlegen" | "theke_passwort"`
- `AnmeldedienstAnfrage`: je Aktion die Felder aus Abschnitt 5 (unterscheidbare Vereinigung über `aktion`)
- `AnmeldedienstAntwort`: `{ ok, meldung, code?, details?, teilweise?, hinweis?, ergebnisse?, stand?, id? }`
- `anfrageLesen(json: unknown)`: prüft Aktion und Pflichtfelder, liefert `{ ok: true, anfrage }` oder `{ ok: false, meldung: "Die Anfrage ist unvollständig." }` bzw. „Unbekannte Aktion.“ Wirft nie. Kennungen müssen wie eine UUID aussehen. Die Function nutzt genau diese Funktion.
- `THEKE_PASSWORT_MIN = 12` und `thekePasswortPruefen(passwort)`: mindestens 12 Zeichen, Satz „Das Passwort der Theke braucht mindestens 12 Zeichen.“
- Die festen Sätze der Function als Konstanten (`ANMELDEDIENST_TEXT`), damit Tests in Vitest und Deno denselben Wortlaut prüfen.

### 3.2 `antrag.ts` (neu)

- `AntragPerson`, `AntragEingabe`: die Form von `p_daten` für `antrag_beginnen` und `antrag_aus_konto` (Teil 2, 4.1 und 4.2). Die Schlüssel je Person stehen als Liste `ANTRAG_PERSON_FELDER`; ein Test liest die erlaubten Schlüssel aus der Migration (`20270101000600_antrag.sql`) und hält die Liste gleich, weil die Datenbank unbekannte Schlüssel abweist.
- `antragEingabe(formular)`: baut `p_daten` aus den Feldern des Formulars: leere Texte fallen weg, E-Mail klein, genau ein `ist_antragsteller`. Keine Regel der Datenbank wird nachgebaut außer dem, was vor dem Absenden ohne Datenbank klar ist: mindestens eine Person, genau ein Antragsteller, Vor- und Nachname, Geburtsdatum. Sätze wortgleich mit der Datenbank, der Test prüft sie gegen die Migration.
- `ANTRAGSSTAND` und `ANTRAGSPERSONENSTAND`: Bezeichnung und Ton je Wert der Enums (Form `Beschriftung` aus `forderungen.ts`).
- `ANTRAG_BESTAETIGUNG`: Titel und Text je Rückgabe von `antrag_bestaetigung_stand` und `antrag_bestaetigen` (`bestaetigt`, `offen`, `abgelaufen`, `schon_bestaetigt`). Die bisherigen Sätze der Seite `/antrag/bestaetigen` im Web übernehmen, soweit sie passen.
- `antragAkteLesen(json)` für `antrag_akte()` mit Beispiel. `personAkteLesen(json)` für `person_akte()`, **falls es dafür noch keinen Leser gibt** (vorher suchen; gibt es ihn, bleibt er).
- `einladenNachAnnahme(zeilen)`: aus den Zeilen von `antragsperson_annehmen` die Kennungen aus `einladen`, ohne Doppelte. Das ist, was der Client danach an `member-login` (`einladen`) gibt.

### 3.3 `antragsmail.ts`

- Parameter und Kommentare auf die Felder von `antrag_beginnen` (`vorname`, `token`).
- Den Text prüfen: Er muss auch stimmen, wenn der Antragsteller selbst nicht Mitglied wird (ein Elternteil meldet Kinder an) und wenn mehrere Personen im Antrag stehen. „deinen Antrag“ statt „deine Mitgliedschaft“, wo es sonst falsch wäre. Der PR zeigt alten und neuen Text.

### 3.4 `einladung.ts`

Nur der Kommentar: Die Eingaben kommen aus der Aktion `stand` (Abschnitt 5.6).

## 4. `mitgliedsantrag`

- `antrag_beginnen({ p_daten, p_ip, p_user_agent })`, Rückgabe `antrag_id, email, vorname, token`; `antrag_mail_freigeben({ p_antrag_id })`.
- Der Körper der Anfrage bleibt `{ daten, userAgent }`; `daten` ist `p_daten` nach 3.2 und geht unverändert an die Datenbank.
- Statuscodes, Trockenlauf, Mailpit und die Reihenfolge (anlegen, senden, bei Fehler freigeben) bleiben.
- Aus `OHNE_NAMENSPRUEFUNG` entfernen.

## 5. `member-login`

### 5.1 Tor

1. Nur `POST`, sonst 405. Ohne `Authorization` 401.
2. `getUser()` mit dem Token des Aufrufers, sonst 401.
3. `anfrageLesen` (3.1), sonst 400.
4. `ich()` mit dem Token des Aufrufers:
   - alle Aktionen außer `kind_einladen`: `zugang === true` und `volle_rechte === true`, sonst 403 „Zugänge verwaltet der Vorstand oder ein App Admin.“
   - `kind_einladen`: `zugang === true`, dazu die Prüfung aus 5.3, sonst 403.
5. Erst danach entsteht der Client mit dem Dienstschlüssel.

Die E-Mail-Adresse kommt immer aus der Datenbank, nie aus der Anfrage (außer bei `email_aendern` und `theke_anlegen`, wo sie der Gegenstand ist). Fehler einer RPC, die mit dem Token des Aufrufers lief, gehen mit `code` und `details` zurück wie bisher (`dbFehler`).

### 5.2 `einladen` `{ personIds: string[] }` (1 bis 20)

Je Person, der Reihe nach; ein Fehler bei einer Person hält die anderen nicht auf. Antwort: `ergebnisse: [{ personId, ok, meldung }]`, `ok` der Antwort ist wahr, wenn alle geklappt haben, sonst `teilweise: true`.

1. `person_fuer_anmeldung`: keine Zeile → „Diese Person gibt es nicht.“; `geloescht` → der Satz aus `anmeldung_stand.grund`; `auth_user_id` gesetzt → „Diese Person hat schon einen Zugang. Für einen neuen Link gibt es „Einladung erneut senden“.“
2. `anmeldung_stand`: `grund` gesetzt → dieser Satz.
3. `zugang_protokollieren(person, 'einladung')` mit dem Token des Aufrufers, vor dem Versand. Ohne Eintrag geht nichts raus.
4. Konto anlegen wie bisher `loginAnlegen`: Testadresse (`ist_testadresse`) → `createUser({ email, email_confirm: true })` ohne Mail; sonst `inviteUserByEmail` mit `redirectTo: SITE_URL/passwort-setzen`. Scheitert das, weil es zur Adresse schon ein Konto gibt, wird dieses übernommen (`findeBenutzer`).
5. `anmeldung_verknuepfen(person, konto)` mit dem Dienstschlüssel. Die Datenbank prüft: gleiche Adresse, kein Konto der Theke, Person ohne anderen Zugang, Konto bei keiner anderen Person. Scheitert es, wird ein in Schritt 4 neu angelegtes Konto wieder gelöscht, ein übernommenes nicht. Die Meldung der Datenbank geht durch.

Meldungen bei Erfolg wie bisher („Einladung an … verschickt.“, der Satz zur Testadresse, der Satz zum übernommenen Zugang).

### 5.3 `kind_einladen` `{ personId }`

Für den Vertreter, nachdem er mit `kind_zugang_vorbereiten` die Adresse des Kindes eingetragen hat.

- Prüfung: ein Client mit dem Token des Aufrufers **und dem Kopf `x-tcm-person: <personId>`** ruft `mein_profil()`. Verlangt: die Antwort hat `id === personId`, `minderjaehrig === true`, und `ich().person_id` (ohne Kopf) ist eine andere Person. Alles andere → 403 „Das geht nur für ein Kind, das du vertrittst.“ Den Namen des Feldes mit der eigenen Person aus `ich.ts` nehmen.
- Danach die Schritte 1, 2, 4 und 5 aus 5.2. Schritt 3 entfällt (`zugang_protokollieren` verlangt volle Rechte); der PR merkt für die Sammel-Migration vor, dass die Einladung eines Kindes im Protokoll fehlt.

### 5.4 `einladung_erneut` `{ personId }` und `passwort_zuruecksetzen` `{ personId }`

Wie bisher, mit neuen Namen:

- `person_fuer_anmeldung`; ohne `auth_user_id` oder ohne Adresse → „Diese Person hat keinen Zugang.“; `geloescht` oder `gesperrt` → „Diese Person ist gesperrt.“ bzw. der Satz für gelöschte Konten; Testadresse → der bisherige Satz.
- `einladung_erneut` nur bei offenem Onboarding: `personen.onboarding_abgeschlossen_am` mit dem Token des Aufrufers lesen (die Policy lässt volle Rechte lesen). Danach wie bisher: unbestätigt neue Einladung, bestätigt ein Recovery-Link.
- Vor dem Versand `zugang_protokollieren` (`einladung_erneut` bzw. `passwort_zuruecksetzen`).
- Bekannt und nicht in diesem Paket: `personen.eingeladen_am` hält nur den ersten Versand fest. Die Sammel-Migration (Paket 5) liefert einen Weg, den letzten festzuhalten; die Stelle bekommt einen Kommentar.

### 5.5 `email_aendern` `{ personId, email }`

Wie bisher: zuerst `person_aendern_verwaltung(p_person_id, { email })` mit dem Token des Aufrufers, dann `auth.admin.updateUserById(email, email_confirm: true)`, bei Fehler zurück auf die alte Adresse, sonst der Hinweis an die alte Adresse (`adresshinweis.ts`, Trockenlauf ohne `BREVO_API_KEY`). Der Auslöser `personen_email_uebernehmen` auf `auth.users` schreibt dabei dieselbe Adresse noch einmal und ändert nichts; ein Kommentar sagt das. Eine Person ohne Zugang bekommt nur die Änderung in der Datenbank.

### 5.6 `stand` `{ personIds: string[] }` (höchstens 200)

Ersetzt `einladung_status`. Je Person `anmeldung_stand` mit dem Dienstschlüssel; Antwort `stand: { [personId]: { hat_zugang, eingeladen_am, letzte_anmeldung, gesperrt, grund } }`. `email` und `volle_rechte` aus der RPC gehen nicht mit. Kein Aufruf der Admin-API mehr.

### 5.7 `theke_anlegen` `{ email, passwort, name, ort? }` und `theke_passwort` `{ geraetId, passwort }`

- `theke_anlegen`: `thekePasswortPruefen`; `createUser({ email, password, email_confirm: true })`; dann `kiosk_geraet_anlegen(p_anmeldung, p_name, p_ort)` **mit dem Token des Aufrufers** (die RPC verlangt volle Rechte und trägt den Anleger ein). Scheitert sie, wird das eben angelegte Konto gelöscht. Gibt es zur Adresse schon ein Konto, wird **nichts übernommen**: „Zu dieser Adresse gibt es schon ein Konto.“ Antwort mit `id` des Geräts. Das Passwort steht in keiner Antwort und in keinem Log.
- `theke_passwort`: das Konto des Geräts mit dem Token des Aufrufers aus `kiosk_geraete` lesen (`anmeldung_id`), dann `updateUserById(password)`. Lässt die Policy das Lesen nicht zu, entfällt die Aktion in diesem Paket, und der PR merkt eine RPC für die Sammel-Migration vor.

### 5.8 Was entfällt

`anlegen`, `antrag_annehmen`, `login_deaktivieren`, `login_aktivieren`, `loeschen`, `einladung_status`, `bleibtEinAdmin` (die Datenbank schützt die letzte Person mit vollen Rechten selbst), `istKiosk`, `BANN_DAUER`, `ANLEGE_PARAMETER`.

## 6. Tests

1. Vitest: `anfrageLesen` je Aktion (gültig, Feld fehlt, falscher Typ, keine UUID, zu viele Kennungen), `thekePasswortPruefen`, `antragEingabe`, die Leser gegen ihre Beispiele und gegen `null`, `{}` und falsche Typen, die Listen gegen die Migrationen, `antragsmail` mit dem neuen Text.
2. Deno, `mitgliedsantrag`: wie bisher mit neuen Namen; ohne Zeile kein Versand; Versand scheitert → `antrag_mail_freigeben`.
3. Deno, `member-login`, je Aktion mindestens: ohne Token 401; ohne volle Rechte 403; Erfolg mit den erwarteten Aufrufen in der erwarteten Reihenfolge; jeder Abbruch aus Abschnitt 5 mit seinem Satz. Ausdrücklich:
   - `einladen`: Testadresse ohne Mail; echtes Konto mit Einladung; vorhandenes Konto wird übernommen; `anmeldung_verknuepfen` scheitert → neues Konto gelöscht, übernommenes nicht; ohne Protokolleintrag kein Versand; zwei Personen, eine scheitert → `teilweise`.
   - `kind_einladen`: fremdes Kind 403; volljährige Person 403; die eigene Person 403; der Kopf `x-tcm-person` steht am Aufruf von `mein_profil`.
   - `email_aendern`: Datenbank lehnt ab → `auth` wird nicht angefasst; `auth` scheitert → zurück auf die alte Adresse; beides scheitert → `teilweise` mit dem bisherigen Satz.
   - `theke_anlegen`: zu kurzes Passwort; `kiosk_geraet_anlegen` scheitert → Konto gelöscht; das Passwort steht in keiner Antwort.
   - Der Dienstschlüssel wird vor Schritt 4 des Tors nie benutzt (die Attrappe zeichnet auf, mit welchem Schlüssel gerufen wurde).
4. `OHNE_NAMENSPRUEFUNG` ist leer; die Prüfung der RPC-Namen gilt für alle Functions.
5. `typecheck`, `test`, ESLint über `packages` und `supabase/functions`, `pnpm test:functions`.

Bibliotheken (supabase-js Admin-API: `createUser`, `inviteUserByEmail`, `updateUserById`, `deleteUser`, `listUsers`, `resetPasswordForEmail`) vor dem Schreiben über Context7 nachschlagen.

## 7. Was der PR nennt

- den Vertrag von `member-login` als Tabelle: Aktion, Felder, wer darf, Antwort (für Phase 3)
- alte und neue Aktionen nebeneinander, mit dem Weg, den der Client jetzt geht (etwa „Mitglied anlegen: `person_anlegen`, danach `einladen`“)
- alle Sätze der Function und der Antragsmail als Tabelle
- Fundstellen in `apps/web`, die brechen
- die Entscheidungen dieser Spezifikation (kein Bann in `auth`, Passwort der Theke vom Vorstand gewählt, Kind einladen ohne Protokoll)
- was an der Datenbank aufgefallen ist, nicht behoben; was für die Sammel-Migration vorgemerkt ist
- Fragen an Lucas, je mit Vorschlag

## 8. Bewusst anders als bisher

| Bisher | Neu |
|---|---|
| Login-Pflicht, Function legt Mitglied und Login zusammen an | Person zuerst, Einladung danach |
| Sperre als Bann in `auth` und in der Datenbank | nur in der Datenbank |
| Löschen über die Function | die Datenbank löscht Konto und Anmeldung |
| Stand der Einladung aus der Admin-API | aus `anmeldung_stand` |
| Die Function prüfte „es bleibt ein Admin“ selbst | die Datenbank prüft |
