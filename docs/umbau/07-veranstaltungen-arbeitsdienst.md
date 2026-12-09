# Umbau, Teil 7: Veranstaltungen und Arbeitsdienst

Stand: Entwurf, 09.12.2026. Grundlage: `docs/datenmodell-zielbild.md` („Arbeitsdienst“, „Umbenennung der übrigen Tabellen“), Teile 1 bis 6.

Veranstaltungen werden umbenannt und aufgeräumt; wo dieser Text nichts anderes sagt, gilt die alte Regel mit dem alten Wortlaut der Meldung. Der Arbeitsdienst wird nach dem Zielbild umgebaut. Der alte Stand steht in den Migrationen auf `origin/main` und in `supabase/tests/alt/`.

## 1. Umfang und Grenzen

**Im Paket:** Veranstaltungen mit Anmeldung, Begleitpersonen, Warteliste, Gebühr, Absage und Nachrichten; Arbeitseinsätze als Art von Veranstaltung mit Bestätigen der Stunden; Regeln, Stunden und Abrechnung des Arbeitsdiensts; die Folgen des Austritts für Anmeldungen.

**Nicht im Paket:**

- Versand von Mail und Push, die Listen der Arten je Kanal (Paket 8). Paket 8 muss die Arten aus Abschnitt 6 kennen.
- `packages/`, `apps/`, `tools/` (Phasen 2 bis 5).

**Neu durch das Modell, nicht durch dieses Paket:**

- Gehandelt wird für die **betroffene Person** (`private.betroffene_person()`, Teil 1). Ein Elternteil meldet über den Umschalter sein Kind an. Angemeldet ist dann das Kind.
- „Mitglied“ heißt `private.ist_mitglied()`: laufende Mitgliedschaft, Onboarding abgeschlossen, nicht gesperrt.
- Gebühren und die Forderung des Arbeitsdiensts sind Forderungen nach Teil 4. Sie haben keinen Stand; „entfällt“ heißt Storno über `private.forderung_stornieren`, „erlassen“ ist ein Erlass nach Teil 4.

## 2. Tabellen

Für alle gilt wie in den Teilen 1 bis 6: RLS an, kein Schreibrecht für `authenticated`, Schreiben nur über RPCs (`security definer`, `set search_path = ''`), Längen-Checks für jeden Freitext.

Neue Typen:

| Typ | Werte | Bisher |
|---|---|---|
| `veranstaltungsart` | `fest`, `termin`, `arbeitseinsatz` | `event_kind` (`fest`, `termin`, `arbeitsdienst`) |
| `veranstaltungsstand` | `entwurf`, `veroeffentlicht`, `abgesagt` | `event_status` |
| `anmeldestand` | `angemeldet`, `wartend`, `abgemeldet` | `event_registration_status` |

### 2.1 `veranstaltungen` (bisher `events`)

| Spalte | Typ | Bisher | Regel |
|---|---|---|---|
| `id` | uuid | | |
| `art` | `veranstaltungsart` | `kind` | Pflicht |
| `titel` | text | `title` | Pflicht, höchstens 200 Zeichen |
| `beschreibung` | text | `description` | höchstens 4000 Zeichen |
| `ort` | text | `location` | höchstens 200 Zeichen |
| `beginn` | timestamptz | `starts_at` | Pflicht |
| `ende` | timestamptz | `ends_at` | leer oder nicht vor dem Beginn |
| `stand` | `veranstaltungsstand` | `status` | Vorgabe `entwurf` |
| `mit_anmeldung` | boolean | `registration_enabled` | Vorgabe `false` |
| `anmeldeschluss` | timestamptz | `registration_deadline` | leer oder nicht nach dem Beginn. Ohne Angabe gilt der Beginn |
| `plaetze` | integer | `max_participants` | leer = unbegrenzt, sonst mindestens 1. Personen samt Begleitpersonen |
| `begleitpersonen_erlaubt` | boolean | `companions_allowed` | Vorgabe `false` |
| `gebuehr_cent` | integer | `fee_cents` | leer oder 1 bis 100000, je Person |
| `stunden` | numeric(6,2) | `work_hours` | Vorgabe der Stunden je Person; nur bei `arbeitseinsatz`, größer 0 bis 24 |
| `gebuehren_am` | timestamptz | | wann die Gebühren erzeugt wurden (5); leer = noch nicht oder ohne Gebühr |
| `veroeffentlicht_am`, `abgesagt_am` | timestamptz | | |
| `angekuendigt_am` | timestamptz | `members_notified_at` | |
| `erinnert_am` | timestamptz | `reminder_sent_at` | |
| `angelegt_von` | uuid | `created_by` | `set null` |
| `angelegt_am`, `geaendert_am` | timestamptz | | |

- Ohne Anmeldung sind Schluss, Plätze, Gebühr leer und Begleitpersonen aus (wie bisher).
- **Neu:** Ein Arbeitseinsatz hat keine Gebühr und keine Begleitpersonen (Check).
- Protokoll-Trigger wie bisher (Kennfelder `titel`, `beginn`; ohne die technischen Zeitstempel).
- Die Trigger für Nachrichten bei Absage und Verlegung und für das Zurücksetzen der Erinnerung bleiben (6).

### 2.2 `anmeldungen` (bisher `event_registrations`)

| Spalte | Typ | Bisher | Regel |
|---|---|---|---|
| `id` | uuid | | |
| `veranstaltung_id` | uuid | `event_id` | Pflicht; `restrict` (bisher `cascade`) |
| `person_id` | uuid | `member_id` | Pflicht; `restrict` (bisher `cascade`) |
| `begleitpersonen` | integer | `companions` | 0 bis 20 |
| `bemerkung` | text | `note` | höchstens 500 Zeichen |
| `stand` | `anmeldestand` | `status` | Vorgabe `angemeldet` |
| `stunden` | numeric(6,2) | | nur bei einem Arbeitseinsatz, nur mit `bestaetigt_am`; größer 0 bis 24 |
| `bestaetigt_am` | timestamptz | `attended` | nur bei Stand `angemeldet` |
| `bestaetigt_von` | uuid | | `set null` |
| `angemeldet_am` | timestamptz | `registered_at` | |
| `wartend_seit` | timestamptz | `waitlisted_at` | Reihenfolge der Warteliste |
| `abgemeldet_am` | timestamptz | `cancelled_at` | |
| `angelegt_von` | uuid | | die handelnde Person; `set null` |
| `geaendert_am` | timestamptz | | |

Eindeutig je `(veranstaltung_id, person_id)`. `attended` entfällt; bei Festen und Terminen gibt es kein „anwesend“ mehr.

### 2.3 `arbeitsdienst_regeln` (bisher `work_duty_rules`)

| Spalte | Typ | Bisher | Regel |
|---|---|---|---|
| `beitragsart_id` | uuid | `fee_type_id` | Pflicht; `restrict` |
| `gueltig_ab_jahr` | integer | `year` | 2000 bis 2200 |
| `pflichtstunden` | numeric(6,2) | `required_hours` | 0 bis 200 |
| `pflichtstunden_erstes_jahr` | numeric(6,2) | | 0 bis 200 |
| `angelegt_am` | timestamptz | | |

Primärschlüssel `(beitragsart_id, gueltig_ab_jahr)`. Es gilt die jüngste Regel bis zum gefragten Jahr; ohne Regel gilt 0. Protokoll-Trigger wie bisher.

### 2.4 `arbeitsstunden` (bisher `work_duty_entries`)

| Spalte | Typ | Bisher | Regel |
|---|---|---|---|
| `id` | uuid | | |
| `person_id` | uuid | `member_id` | Pflicht; `restrict` |
| `tag` | date | `worked_on` | Pflicht; das Jahr ergibt sich daraus |
| `stunden` | numeric(6,2) | `hours` | größer 0 bis 24 |
| `beschreibung` | text | `description` | höchstens 500 Zeichen |
| `anmeldung_id` | uuid | `event_id` | eindeutig; leer bei Stunden ohne Einsatz; `restrict` |
| `eingetragen_von` | uuid | `created_by`, `confirmed_by` | `set null` |
| `angelegt_am` | timestamptz | | |

`year`, `confirmed_at`, `confirmed_by` entfallen. Protokoll: Eintragen und Löschen durch die Verwaltung für eine andere Person, wie bisher.

### 2.5 `arbeitsdienst_abrechnungen` (bisher `work_duty_settlements`)

| Spalte | Typ | Bisher | Regel |
|---|---|---|---|
| `person_id` | uuid | `member_id` | `restrict` |
| `jahr` | integer | `year` | |
| `soll`, `ist` | numeric(6,2) | `required_hours`, `completed_hours` | nicht negativ |
| `stundensatz_cent` | integer | `hourly_rate_cents` | |
| `betrag_cent` | integer | `amount_cents` | nicht negativ |
| `forderung_id` | uuid | `charge_id` | `set null`; leer bei Betrag 0 |
| `abgerechnet_am` | timestamptz | `settled_at` | |
| `abgerechnet_von` | uuid | `settled_by` | `set null` |

Primärschlüssel `(person_id, jahr)`. Die fehlenden Stunden sind `greatest(soll - ist, 0)` und stehen nicht mehr als Spalte. Eine Zeile wird nie geändert oder gelöscht (Schutz-Trigger wie bei `abrechnungsmonate` in Paket 6).

### 2.6 Ergänzungen an bestehenden Tabellen

- `forderungen.anmeldung_id` → `anmeldungen`, `set null`: die Anmeldung einer Veranstaltungsgebühr.
- `benachrichtigungen.veranstaltung_id` → `veranstaltungen`, `set null`.

### 2.7 Einstellungen

| Schlüssel | Vorgabe | Art | Bisher |
|---|---|---|---|
| `arbeitsdienst.stundensatz_cent` | 1500 | ganzzahl | `work_duty.hourly_rate_cents` |

### 2.8 Sichtbarkeit

| Tabelle | Lesen (`authenticated`) |
|---|---|
| `veranstaltungen` | volle Rechte alles; die Platzverwaltung Arbeitseinsätze; Mitglieder alles außer Entwürfen, ohne die Spalten `angelegt_von`, `angekuendigt_am`, `erinnert_am`, `gebuehren_am` |
| `anmeldungen` | die betroffene Person ihre eigenen; volle Rechte alle; die Platzverwaltung die der Arbeitseinsätze |
| `arbeitsdienst_regeln` | Mitglieder, volle Rechte |
| `arbeitsstunden` | die betroffene Person ihre eigenen; volle Rechte und Platzverwaltung alle |
| `arbeitsdienst_abrechnungen` | die betroffene Person ihre eigenen; volle Rechte alle |

Teilnehmerlisten sehen Mitglieder nicht, nur Zahlen (wie bisher).

## 3. Rechte

| Wer | Was |
|---|---|
| Mitglied (betroffene Person) | anmelden, ändern, abmelden; `private.pruefe_mitglied()` und `private.darf_selbst('veranstaltungen')`, sonst „Zu Veranstaltungen meldet dich dein Elternteil an.“ |
| volle Rechte | alles in 4.2, 7.3 und 7.4. Meldung ohne Recht: `private.pruefe_volle_rechte()` |
| Platzverwaltung (`private.darf_plaetze()`: Platzwart oder volle Rechte) | Stunden eines Arbeitseinsatzes bestätigen, zurücknehmen, nachtragen (7.2). Meldung ohne Recht: „Das ist Platzwart, Vorstand und App Admins vorbehalten.“ |

Alle Übersichten werfen ohne Recht, statt leer zu antworten.

## 4. Veranstaltungen

### 4.1 Mitglieder

Alle RPCs handeln für die betroffene Person und sperren die Zeile der Veranstaltung, bevor sie prüfen.

| RPC | Inhalt | Bisher |
|---|---|---|
| `veranstaltungen_fuer_mich()` → Tabelle | alle Veranstaltungen außer Entwürfen, nach Beginn: Stammdaten, `personen` (belegt), `warteliste`, dazu für die betroffene Person `mein_stand`, `meine_begleitpersonen`, `meine_bemerkung`, `meine_stunden`, `meine_gebuehr_cent` (was die Anmeldung kostet oder kosten wird), `meine_forderung_id`, `meine_forderung_stand` | `events_fuer_mitglied` |
| `mein_wartelistenplatz(p_veranstaltung uuid)` → integer | wie bisher. Neu: Gezählt werden nur Wartende, die nachrücken können (Mitglieder) | `event_mein_wartelistenplatz` |
| `veranstaltung_anmelden(p_veranstaltung uuid, p_begleitpersonen integer default 0, p_bemerkung text default null)` → `anmeldestand` | wie bisher: Prüfungen, Reihenfolge und Wortlaut aus `event_anmelden`; ganze Gruppe oder Warteliste | `event_anmelden` |
| `anmeldung_aendern(p_veranstaltung uuid, p_begleitpersonen integer, p_bemerkung text default null)` → `anmeldestand` | wie bisher | `event_anmeldung_aendern` |
| `veranstaltung_abmelden(p_veranstaltung uuid)` → void | wie bisher: bis zum Beginn. Neu: bei einer abgesagten Veranstaltung „Diese Veranstaltung ist abgesagt.“; bei bestätigten Stunden „Die Stunden sind schon bestätigt.“ | `event_abmelden` |

Nach dem Anmeldeschluss gilt wie bisher: keine Anmeldung, keine Änderung, die Abmeldung lässt die Gebühr stehen, und niemand rückt nach.

### 4.2 Verwaltung (volle Rechte)

| RPC | Inhalt | Bisher |
|---|---|---|
| `veranstaltung_speichern(…)` → uuid | Parameter wie `event_speichern`, deutsch benannt. Prüfungen und Wortlaut wie bisher. Anders: siehe unten | `event_speichern` |
| `veranstaltung_veroeffentlichen(p_id)` | wie bisher | `event_veroeffentlichen` |
| `veranstaltung_absagen(p_id)` → Tabelle (`storniert`, `verbleibend`) | wie bisher; die Gebühren nach 5.4 | `event_absagen` |
| `veranstaltung_loeschen(p_id)` | wie bisher: nur ein Entwurf ohne Anmeldungen | `event_loeschen` |
| `veranstaltung_ankuendigen(p_id)` → integer | wie bisher, Empfänger nach 6 | `event_mitglieder_benachrichtigen` |
| `veranstaltungen_uebersicht()` → Tabelle | wie `event_verwaltung`: Stammdaten und Kennzahlen (`anmeldungen`, `personen`, `begleitpersonen`, `warteliste`, `abgemeldet`, `forderungen`, `forderungen_cent`, `offen`, `offen_cent`, `bestaetigt`) | `event_verwaltung` |
| `veranstaltung_teilnehmer(p_veranstaltung)` → Tabelle | wie bisher, dazu `stunden`, `bestaetigt_am`, `forderung_id`, `forderung_stand`. Bei einem Arbeitseinsatz auch für die Platzverwaltung | `event_teilnehmer` |
| `anmeldung_anlegen(p_veranstaltung, p_person, p_begleitpersonen default 0, p_bemerkung default null)` → uuid | wie bisher: auch nach dem Schluss und über die Plätze hinaus. Neu: Die Person braucht eine laufende Mitgliedschaft und darf nicht gesperrt sein, sonst „Kein aktives Mitglied.“ | `event_admin_anmelden` |
| `anmeldung_setzen(p_anmeldung, p_begleitpersonen, p_bemerkung default null)` | wie bisher. Neu: sperrt erst die Veranstaltung, dann liest sie | `event_admin_aendern` |
| `anmeldung_abmelden(p_anmeldung)` | wie bisher: jederzeit, die Gebühr entfällt (5.3). Bei bestätigten Stunden: „Die Stunden sind schon bestätigt. Erst die Bestätigung zurücknehmen.“ | `event_admin_abmelden` |

**`veranstaltung_speichern`, anders als bisher:**

1. „Weniger Plätze gehen nicht.“ wird nur geprüft, wenn die Zahl der Plätze sinkt. Bisher sperrte eine Überbuchung durch den Vorstand jedes weitere Speichern.
2. Die Art lässt sich nicht mehr ändern, sobald es Anmeldungen gibt: „Es gibt schon Anmeldungen. Die Art lässt sich nicht mehr ändern.“
3. Ist der alte Schluss erreicht (veröffentlicht, `now() >= schluss`), steht die **Gebühr** fest, auch wenn der Lauf noch aussteht und auch bei einer bisher kostenlosen Veranstaltung: „Der Anmeldeschluss ist vorbei. Die Gebühr steht fest.“ Hat die Veranstaltung eine Gebühr, steht auch der **Anmeldeschluss** fest (ohne eigenen Schluss: der Beginn): „Der Anmeldeschluss ist vorbei. Gebühr und Anmeldeschluss stehen fest.“ Ohne Gebühr lässt sich der Schluss weiter ändern, auch verlängern (Entscheidung 11).
4. Ein Arbeitseinsatz mit Gebühr oder Begleitpersonen: „Ein Arbeitseinsatz hat keine Gebühr und keine Begleitpersonen.“

**Entfällt:** `event_anwesenheit_setzen`, `event_stunden_gutschreiben` (ersetzt durch 7.2).

### 4.3 Warteliste

`private.veranstaltung_nachruecken(p_veranstaltung)` bleibt die eine Stelle, wie bisher: nur vor dem Schluss, in der Reihenfolge `wartend_seit`, ganze Gruppen, kleinere überholen größere, nur Mitglieder.

### 4.4 Protokoll

`anmeldungen` kommt ins Verwaltungsprotokoll, wenn die Verwaltung für eine andere Person anmeldet, ändert, abmeldet oder Stunden bestätigt. Nicht, was jemand für sich selbst oder ein Elternteil für sein Kind tut (wie Teil 5, 5.3), und nicht das Nachrücken.

**Ausnahme (Entscheidung 10):** Eigene Stunden stehen im Protokoll. Wer (Platzwart oder Vorstand) seine eigenen Stunden bestätigt, berichtigt, zurücknimmt oder sich selbst nachträgt (`arbeitseinsatz_nachtragen`), bekommt einen Eintrag. Für das eigene Kind bleibt es ohne Eintrag.

## 5. Gebühr

Die Gebühr entsteht **erst mit dem Anmeldeschluss.** Bis dahin kann sich jede Anmeldung ändern; entsteht die Forderung erst danach, steckt vorher keine in einer Bankdatei, die wieder weg müsste. Dasselbe Prinzip wie bei der Gastgebühr (Teil 5, Abschnitt 7).

### 5.1 Der Lauf

`private.veranstaltungsgebuehren_erzeugen()`, per `pg_cron` alle 15 Minuten (Muster wie `gastgebuehren_erzeugen`): für jede veröffentlichte Veranstaltung mit Gebühr, deren Schluss (`coalesce(anmeldeschluss, beginn)`) erreicht und deren `gebuehren_am` leer ist: Zeile sperren, je Anmeldung mit Stand `angemeldet` eine Forderung, dann `gebuehren_am` setzen. Je Veranstaltung ein eigener Ausnahmeblock mit `lauf_gescheitert`. Veranstaltungen ohne Gebühr fasst der Lauf nicht an; ihr `gebuehren_am` bleibt leer (Entscheidung 11).

Dieselbe Stelle (`private.veranstaltung_gebuehren_nachholen`) erzeugt die Gebühren sofort, wenn sich ein Mitglied zwischen Schluss und Lauf abmeldet oder in dieser Zeit austritt. Sonst entginge ihm die Gebühr (Entscheidung 2).

Die Forderung, über `private.forderung_anlegen`:

- Person der Anmeldung, ihre Mitgliedschaft am Tag der Veranstaltung, `art = 'veranstaltung'`, `anmeldung_id`
- Betrag `gebuehr_cent * (1 + begleitpersonen)`
- Bezeichnung wie bisher: „Sommerfest am 06.11.2026 (3 Personen)“
- fällig ab dem Tag des Laufs

### 5.2 Vor dem Schluss

Anmelden, Ändern, Abmelden, Nachrücken, Absage und Austritt berühren keine Forderung. Das Mitglied sieht die erwartete Gebühr in `veranstaltungen_fuer_mich`.

### 5.3 Nach dem Schluss

`private.anmeldung_gebuehr_abgleichen(p_anmeldung)` ist **die eine Stelle** für jede Änderung danach. Sie wirkt nur, wenn `gebuehren_am` gesetzt ist.

| Vorgang | Folge |
|---|---|
| Mitglied meldet sich ab | die Forderung bleibt (wie bisher) |
| Verwaltung meldet ab | die Forderung wird storniert (`private.forderung_stornieren`, Grund „Abgemeldet“) |
| Verwaltung meldet nachträglich an | eine Forderung entsteht |
| Verwaltung ändert die Begleitpersonen | offene Forderung: storniert und mit dem neuen Betrag neu angelegt; bezahlte oder in einer Bankdatei: bleibt, dazu ein Nachtrag über den Mehrbetrag oder `veranstaltung_erstatten` über den Unterschied |

Gerechnet wird gegen die Summe aller nicht stornierten Forderungen der Anmeldung, damit nichts doppelt entsteht (Entscheidung 12):

- **Fest** sind Forderungen, die bezahlt sind oder in einer Bankdatei oder eingereichten Lastschrift stecken. Sie bleiben stehen.
- **Rest** = Soll − fest. Eine offene Forderung über genau den Rest bleibt; jede andere offene wird storniert.
- **Rest größer 0:** eine Forderung über den Rest. Gibt es schon feste, ist es ein Nachtrag: „Sommerfest am 06.11.2026 (Nachtrag, 1 Person)“.
- **Rest kleiner 0:** keine neue Forderung. Feste in einer Bankdatei bekommen `storno_offen` (sie bleiben nach Teil 4 stehen); für den zu viel bezahlten Betrag bekommt die Verwaltung `veranstaltung_erstatten` mit dem Unterschied. Meldet die Verwaltung ganz ab, ist das der volle bezahlte Betrag.

Die Aktion gelingt in jedem Fall. (Bisher scheiterte der ganze Vorgang, wenn die Forderung in einem Einzug steckte.) Eine erlassene Forderung bleibt erlassen: Zu dieser Anmeldung entsteht keine neue (wie bisher).

### 5.4 Absage

- Vor dem Schluss: nichts zu tun.
- Nach dem Schluss: jede Forderung der Veranstaltung wird über `private.forderung_stornieren` storniert (Grund „Veranstaltung abgesagt“). Was in einer Bankdatei steckt, bleibt mit `storno_offen`. Für bezahlte bekommt die Verwaltung **eine** Nachricht `veranstaltung_erstatten` mit Zahl und Summe.
- Die Anmeldungen bleiben, wie sie sind (wie bisher). Der Text an die Angemeldeten bleibt: „Die Gebühr entfällt.“ oder „… der Verein meldet sich wegen der Erstattung.“

## 6. Nachrichten

`private.veranstaltung_melden(p_veranstaltung, p_person, p_art, p_titel, p_text)` ist die eine Stelle: Empfänger sind die Person und ihr Vertreter, betrifft ist die Person, `veranstaltung_id` ist gesetzt; wer selbst handelt, bekommt nichts.

| Art | Bisher | Wann, an wen |
|---|---|---|
| `veranstaltung_neu` | `event_published` | `veranstaltung_ankuendigen`: an alle Mitglieder |
| `veranstaltung_erinnerung` | `event_reminder` | stündlicher Lauf, zwei Tage vor dem Schluss: an Mitglieder ohne Anmeldung |
| `veranstaltung_nachgerueckt` | `event_promoted` | nur beim echten Nachrücken, aus `private.veranstaltung_nachruecken`. Meldet die Verwaltung eine wartende Person an oder trägt sie nach, gibt es keine Nachricht (Entscheidung 10) |
| `veranstaltung_abgesagt` | `event_cancelled` | Trigger: an Angemeldete und Wartende |
| `veranstaltung_geaendert` | `event_changed` | Trigger bei neuem Beginn, Ende oder Ort |
| `veranstaltung_erstatten` | neu | an die Verwaltung (5.3, 5.4) |

Titel und Texte wie bisher; „Arbeitsdienst“ heißt im Text „Arbeitseinsatz“.

**Empfänger der beiden Rundnachrichten** (bisher: `status = 'active'`): jede Person mit `ist_mitglied`, dazu ihr Vertreter. Je Empfänger und Veranstaltung entsteht genau eine Nachricht; ein Elternteil mit drei Kindern bekommt eine, nicht vier.

Der Lauf `veranstaltungen_erinnern` bleibt stündlich zur Minute 7.

## 7. Arbeitsdienst

### 7.1 Soll

`private.arbeitsdienst_soll(p_person uuid, p_jahr integer)` → numeric ist die eine Stelle:

1. Hat die Person im Jahr keine Mitgliedschaft (kein Tag des Jahres zwischen Beginn und Ende): 0.
2. Die Beitragsarten, die ihrer Mitgliedschaft im Jahr zugeordnet sind (Teil 3). Sind es mehrere (Wechsel im Jahr), gilt die höchste Zahl (wie bisher „höchste Regel“).
3. Je Beitragsart die jüngste Regel mit `gueltig_ab_jahr <= p_jahr`.
4. Beginnt die Mitgliedschaft in diesem Jahr (auch ein Wiedereintritt), gilt `pflichtstunden_erstes_jahr`, sonst `pflichtstunden`.

Feste Zahlen, keine Staffel nach Monat, keine Befreiung je Person. `private.arbeitsdienst_ist(p_person, p_jahr)` ist die Summe der `arbeitsstunden` mit Tag im Jahr.

### 7.2 Einsatz bestätigen (Platzverwaltung)

| RPC | Inhalt |
|---|---|
| `arbeitseinsatz_bestaetigen(p_anmeldung uuid, p_stunden numeric default null)` → void | Sperrt die Veranstaltung. Prüft: Arbeitseinsatz, nicht abgesagt („Die Veranstaltung ist abgesagt.“), begonnen („Die Veranstaltung hat noch nicht begonnen.“), Stand `angemeldet` („Bestätigt wird nur, wer angemeldet ist.“), Stunden größer 0 bis 24, das Jahr der Person nicht abgerechnet (7.4). Setzt `stunden` (Vorgabe: die Stunden der Veranstaltung), `bestaetigt_am`, `bestaetigt_von` und legt die Zeile in `arbeitsstunden` an (Tag = Berliner Tag des Beginns, Beschreibung = Titel) oder ändert ihre Stunden. Ein zweiter Aufruf mit anderer Zahl berichtigt |
| `arbeitseinsatz_bestaetigung_zuruecknehmen(p_anmeldung uuid)` → void | Löscht die Zeile in `arbeitsstunden`, leert `stunden` und `bestaetigt_*`. Nur solange das Jahr der Person nicht abgerechnet ist |
| `arbeitseinsatz_nachtragen(p_veranstaltung uuid, p_person uuid, p_stunden numeric default null)` → uuid | Für eine Person ohne Anmeldung: legt die Anmeldung an (auch über die Plätze hinaus und nach dem Schluss; eine abgemeldete oder wartende wird `angemeldet`) und bestätigt sie. Person wie in `anmeldung_anlegen` |
| `arbeitseinsaetze(p_jahr integer default null)` → Tabelle | die Arbeitseinsätze des Jahres (Vorgabe: das laufende): `id`, `titel`, `beginn`, `stunden`, `angemeldet`, `bestaetigt`, `abgesagt`. Die Liste je Einsatz liefert `veranstaltung_teilnehmer` |

### 7.3 Stunden ohne Einsatz und Regeln (volle Rechte)

| RPC | Inhalt | Bisher |
|---|---|---|
| `arbeitsstunden_eintragen(p_person, p_stunden, p_tag, p_beschreibung default null)` → uuid | wie bisher. Neu: Die Person braucht im Jahr des Tages eine Mitgliedschaft, sonst „% war % kein Mitglied.“ | `record_work_duty` |
| `arbeitsstunden_loeschen(p_id)` | wie bisher. Neu: Stunden aus einem Einsatz nimmt nur 7.2 zurück: „Diese Stunden gehören zu einem Arbeitseinsatz. Nimm dort die Bestätigung zurück.“ | `delete_work_duty` |
| `arbeitsdienst_regel_speichern(p_beitragsart, p_gueltig_ab_jahr, p_pflichtstunden, p_pflichtstunden_erstes_jahr)` | Wie `upsert_work_duty_rule`. Sperre: Ist ein Jahr ab `p_gueltig_ab_jahr` schon abgerechnet, „Für % ist der Arbeitsdienst bereits abgerechnet. Lege die Regel ab einem späteren Jahr an.“ | `upsert_work_duty_rule` |
| `arbeitsdienst_regel_entfernen(p_beitragsart, p_gueltig_ab_jahr)` | dieselbe Sperre | `remove_work_duty_rule` |

**Pflichtstunden bei den Beitragsarten (Entscheidung 13):** `beitragsarten_uebersicht` (Teil 3) liefert je Beitragsart zusätzlich die Regel, die im Jahr der Übersicht gilt (Vorgabe: das laufende): `pflichtstunden`, `pflichtstunden_erstes_jahr`, `arbeitsdienst_gueltig_ab_jahr` (leer ohne Regel), dazu die nächste künftige Regel als `arbeitsdienst_naechste` (jsonb mit denselben drei Feldern, sonst null). Die übrigen Spalten bleiben. Gepflegt wird weiter nur über `arbeitsdienst_regel_speichern` und `arbeitsdienst_regel_entfernen`; die Oberfläche ruft sie aus der Bearbeitung der Beitragsart auf.

### 7.4 Abrechnung (volle Rechte)

| RPC | Inhalt | Bisher |
|---|---|---|
| `arbeitsdienst_uebersicht(p_jahr default null)` → Tabelle | je Person mit Soll größer 0 im Jahr: Name, Beitragsarten, `soll`, `ist`, `fehlend`, `eintraege`, `betrag_cent`, `abgerechnet`, `ausgetreten`. Für abgerechnete Personen die eingefrorenen Werte der Abrechnung, sonst der Stundensatz von jetzt | `work_duty_overview`, `work_duty_settlement_preview` |
| `arbeitsdienst_abrechnen(p_jahr)` → Tabelle (`abgerechnet`, `forderungen`, `summe_cent`) | siehe unten | `work_duty_settle_year` |

`arbeitsdienst_abrechnen`:

1. Nur ein abgeschlossenes Jahr (Wortlaut wie bisher).
2. Ein Advisory-Lock je Jahr; zwei Läufe gleichzeitig rechnen nicht doppelt ab.
3. Für **jede Person mit Soll größer 0** im Jahr ohne Abrechnung, auch ausgetretene und gesperrte (Zielbild; bisher nur aktive):
   - Betrag = fehlende Stunden mal `arbeitsdienst.stundensatz_cent`, gerundet
   - bei Betrag größer 0 eine Forderung über `private.forderung_anlegen`: `art = 'arbeitsdienst'`, `zeitraum` = das Jahr, die Mitgliedschaft der Person in dem Jahr, fällig ab heute, Bezeichnung wie bisher „Arbeitsdienst 2026: 2,5 von 8 Stunden nicht geleistet“
   - die Zeile in `arbeitsdienst_abrechnungen` mit Soll, Ist, Stundensatz, Betrag und der Forderung
4. Ein Sammeleintrag im Protokoll (`arbeitsdienst_abgerechnet`).
5. Liefert die Zahl der Abrechnungen, die Zahl der **tatsächlich angelegten** Forderungen und ihre Summe.

Ein zweiter Lauf rechnet nur ab, wer noch keine Zeile hat (wie bisher). Eine Rücknahme gibt es nicht; korrigiert wird an der Forderung (Teil 4). Ein `p_due_date` gibt es nicht mehr; die Forderung geht in den nächsten Einzug.

**Sperre nach der Abrechnung:** Ist die Person für das Jahr abgerechnet, lassen sich für dieses Jahr keine Stunden eintragen, löschen, bestätigen oder zurücknehmen. Wortlaute wie bisher.

### 7.5 Mitglieder

| RPC | Inhalt | Bisher |
|---|---|---|
| `mein_arbeitsdienst(p_jahr default null)` → Tabelle | für die betroffene Person: `jahr`, `soll`, `ist`, `fehlend`, `abgerechnet`, `betrag_cent`, `forderung_id`. Ist das Jahr abgerechnet, die eingefrorenen Werte | `my_work_duty` |
| `meine_arbeitsstunden(p_jahr default null)` → Tabelle | `id`, `tag`, `stunden`, `beschreibung`, `veranstaltung_id` | `my_work_duty_entries` |

Beide verlangen eine Anmeldung und eine Person, kein Mitglied: Auch wer ausgetreten ist, sieht, was abgerechnet wird. `work_duty_entries_for` entfällt; die Verwaltung liest die Tabelle.

## 8. Austritt und Konto löschen

- **`private.austritt_vollziehen`** (Paket 2, zuletzt Paket 5) wird ergänzt: Die Person wird von allen künftigen, nicht abgesagten Veranstaltungen abgemeldet (Stand `angemeldet` und `wartend`), danach rückt nach, wer nachrücken kann. Vor dem Schluss gibt es keine Gebühr; nach dem Schluss bleibt sie, wie bei der Abmeldung durch das Mitglied. Bestätigte Stunden und vergangene Anmeldungen bleiben.
- **Sperre einer Person:** ändert nichts an Anmeldungen (wie Teil 5 für Buchungen). Eine gesperrte Person rückt nicht nach.
- **`private.konto_loeschen_hindernisse`** bekommt einen weiteren Grund: Die Person hat in einem Jahr ohne Abrechnung ein Soll größer 0 und fehlende Stunden. Meldung: „Der Arbeitsdienst für % ist noch nicht abgerechnet.“ Sonst entstünde später eine Forderung an eine anonymisierte Person.

## 9. Tests

Dateien: `23_veranstaltungen.sql`, `24_veranstaltungsgebuehr.sql`, `25_arbeitsdienst.sql`. Alte Tests mit Bezug werden übernommen und aus `supabase/tests/alt/` entfernt. Pflicht:

1. Rechte je RPC: Mitglied, Platzwart, volle Rechte, `anon`; kein Schreibrecht auf den Tabellen; Mitglieder lesen keine fremden Anmeldungen und keine Entwürfe.
2. Anmelden: jede Prüfung mit ihrem Wortlaut; Gruppe passt oder wartet; gleichzeitige Anmeldungen auf den letzten Platz (Zeilensperre belegt).
3. Elternteil meldet sein Kind an und ab; ein Kind ohne Erlaubnis `veranstaltungen` abgewiesen; fremde Person abgewiesen.
4. Warteliste: Nachrücken in Reihenfolge, kleinere überholen größere, Nicht-Mitglieder rücken nicht nach und zählen nicht beim Wartelistenplatz, nach dem Schluss rückt niemand nach.
5. Vor dem Schluss gibt es keine Forderung, auch nicht nach Ändern, Abmelden und Absage.
6. Der Lauf erzeugt je Anmeldung genau eine Forderung mit Betrag, Bezeichnung, Mitgliedschaft und Fälligkeit; zweimal ohne Doppel; Wartende und Abgemeldete bekommen keine; eine Veranstaltung ohne Gebühr fasst er nicht an.
7. Nach dem Schluss: jede Zeile der Tabelle in 5.3; Forderung in der Bankdatei bleibt und die Aktion gelingt; erlassen bleibt erlassen.
8. Absage nach dem Schluss: offene storniert, in der Bankdatei bleibt, bezahlte führen zu einer Nachricht an die Verwaltung.
9. `veranstaltung_speichern`: die vier Punkte aus 4.2; Überbuchung sperrt das Speichern nicht.
10. Nachrichten: jede Art aus 6 mit Empfänger, Vertreter und `betrifft`; ein Elternteil mit zwei Kindern bekommt eine Rundnachricht; wer handelt, bekommt nichts.
11. Erinnerung: Empfänger, nicht doppelt, nach Verschieben des Schlusses erneut.
12. Protokoll nach 4.4.
13. Soll: jüngste Regel bis zum Jahr; erstes Jahr; Wiedereintritt; Wechsel der Beitragsart im Jahr; ohne Mitgliedschaft 0; ohne Regel 0.
14. Bestätigen: Vorgabe und abweichende Stunden, berichtigen, zurücknehmen, nachtragen; Platzwart darf, Mitglied nicht; vor Beginn, abgesagt und bei Fest abgewiesen.
15. Abmelden bei bestätigten Stunden abgewiesen (Mitglied und Verwaltung).
16. Stunden ohne Einsatz: Grenzen, Zukunft, ohne Mitgliedschaft im Jahr; Löschen eines Einsatz-Eintrags abgewiesen.
17. Abrechnung: Betrag, Bezeichnung, eingefrorene Werte; erfülltes Soll ohne Forderung; Ausgetretene werden abgerechnet; laufendes Jahr abgewiesen; zweiter Lauf erzeugt nichts; Rückgabe zählt nur angelegte Forderungen.
18. Nach der Abrechnung: Eintragen, Löschen, Bestätigen, Zurücknehmen und Regeländerung abgewiesen.
19. `mein_arbeitsdienst` und `meine_arbeitsstunden`: eigene, Kind über den Umschalter, nach dem Austritt lesbar, eingefrorene Werte.
20. Austritt meldet von künftigen Veranstaltungen ab und lässt nachrücken; Konto löschen mit offenem Arbeitsdienst abgewiesen.
21. Arbeitseinsatz mit Gebühr oder Begleitpersonen abgewiesen.

## 10. Auftrag für Paket 7

1. Branch `feature/umbau-07-veranstaltungen` von `origin/umbau`.
2. **Migrationen,** jeweils neu, je Datei ein Commit mit ihren Tests:
   - `20270101002100_veranstaltungen.sql`: Abschnitte 2.1, 2.2, 2.6, 3, 4, 6
   - `20270101002200_veranstaltungsgebuehr.sql`: Abschnitt 5
   - `20270101002300_arbeitsdienst.sql`: Abschnitte 2.3 bis 2.5, 2.7, 7, 8
3. **Seed:** ein Fest mit Gebühr und Begleitpersonen (Anmeldungen, eine wartend, eine eines Kindes), ein Termin ohne Anmeldung, ein vergangener Arbeitseinsatz mit bestätigten Stunden, ein künftiger; Regeln für die Beitragsarten wie im alten Seed (8 Stunden, im ersten Jahr 4); ein abgerechnetes Vorjahr.
4. **Tests** nach Abschnitt 9.
5. **`docs/umbau/funktionen.md`:** Paket 7 füllen.
6. `pnpm db:reset && pnpm db:test` grün, vorher `migrations-pruefer` und `pruefer`, dann PR nach `umbau` nach der Vorlage, mit der Tabelle „alte Meldung, neue Meldung“.

Den `migrations-pruefer` ausdrücklich ansetzen auf: (a) doppelte, fehlende oder stehen bleibende Gebühren, Lauf und Änderung gleichzeitig, (b) wer welche Anmeldungen und Stunden liest, auch mit `x-tcm-person`, (c) Abrechnung des Arbeitsdiensts doppelt oder an der Sperre vorbei, (d) Rundnachrichten: Empfänger und Doppel.

**Nicht anfassen:** wie in Teil 1. **Unklares:** als Frage in den PR, nicht raten. Fällt eine alte Regel auf, die dieser Text nicht nennt und die falsch wirkt: so übernehmen, wie sie ist, und im PR melden.

## 11. Abnahme

- Alle 21 Pflichtpunkte aus Abschnitt 9 sind als Tests vorhanden.
- Nachrücken, Gebühr, Nachrichten, Soll und Abrechnung haben je genau eine Stelle.
- Keine Tabelle ohne RLS, keine Funktion ohne `search_path`, kein Schreibrecht für `authenticated`.
- In `docs/umbau/funktionen.md` ist jede Funktion des Pakets erledigt.

## 12. Bewusst anders als bisher

| Bisher | Neu |
|---|---|
| Gebühr entstand bei der Anmeldung, löschbar bis zum Schluss | entsteht mit dem Schluss durch einen Lauf |
| angekündigte Forderung ließ sich löschen oder ändern | Storno nach Teil 4; in der Bankdatei bleibt sie, die Verwaltung erfährt es |
| Forderung im Einzug ließ Abmelden und Speichern scheitern | die Aktion gelingt |
| Absage ließ bezahlte Gebühren ohne Hinweis stehen | Nachricht an die Verwaltung |
| Überbuchung durch den Vorstand sperrte jedes Speichern | geprüft nur, wenn die Plätze sinken |
| Vorstand meldete jede Person an, auch gesperrte | laufende Mitgliedschaft, nicht gesperrt |
| Art ließ sich mit Anmeldungen ändern | gesperrt |
| Arbeitsdienst mit Gebühr und Begleitpersonen möglich | Check |
| Abmelden bei abgesagter Veranstaltung möglich | abgewiesen |
| Austritt räumte nur die Warteliste | meldet von künftigen Veranstaltungen ab |
| Rundnachrichten an `status = 'active'` | an Mitglieder und Vertreter, eine je Empfänger |
| Anmeldungen nicht im Protokoll | im Protokoll, wenn die Verwaltung für andere handelt |
| Mitglieder nur für sich selbst | Elternteil für sein Kind |
| „anwesend“, dann Sammelknopf mit gleichen Stunden für alle | je Person bestätigen, Stunden je Person, sofort gutgeschrieben |
| nur Vorstand bestätigte | Platzwart oder Vorstand |
| Regel je Jahr, ohne Erstjahr | gültig ab Jahr, eigene Zahl fürs erste Jahr |
| Soll aus der Beitragsart des Mitglieds im Jahr | aus der Mitgliedschaft; ohne Mitgliedschaft im Jahr 0 |
| Ausgetretene wurden nie abgerechnet | werden abgerechnet |
| Abrechnung zählte nicht angelegte Forderungen mit | zählt nur angelegte |
| Übersicht zeigte abgerechnete Jahre mit dem Satz von heute | eingefrorene Werte |
| Stunden für jede Person und jedes Jahr | nur mit Mitgliedschaft im Jahr |
| Mitglied sah nicht, ob abgerechnet ist | `mein_arbeitsdienst` |

## 13. Entscheidungen von Lucas (09.12.2026)

1. **Gebühr:** Die Forderung entsteht erst mit dem Anmeldeschluss, durch den Lauf alle 15 Minuten (5).
2. **Abmelden nach dem Schluss:** Meldet sich das Mitglied ab, bleibt die Gebühr. Meldet die Verwaltung ab, entfällt sie (5.3).
3. **Absage mit bezahlten Gebühren:** Offene Forderungen werden storniert; für bezahlte bekommt die Verwaltung eine Nachricht und erstattet von Hand. Keine automatische Erstattung (5.4).
4. **Warteliste:** wie bisher. Kleinere Gruppen überholen größere; eine neue Anmeldung bekommt einen freien Platz, auch wenn eine größere Gruppe wartet; nach dem Schluss rückt niemand nach (4.3).
5. **Anmelden durch die Verwaltung:** nur Personen mit laufender Mitgliedschaft, die nicht gesperrt sind. Ein offenes Onboarding hindert nicht (4.2).
6. **Stunden:** Platzwart und Vorstand bestätigen je Person und ändern die Zahl. Stunden ohne Einsatz trägt nur der Vorstand ein. Mit bestätigten Stunden gibt es kein Abmelden, bis die Bestätigung zurückgenommen ist (7.2, 7.3).
7. **Soll:** Bei einem Wechsel der Beitragsart im Jahr gilt die höhere Zahl. Wer im Lauf des Jahres austritt, hat das volle Soll (7.1).
8. **Abrechnung:** keine Rücknahme. Danach ist das Jahr der Person gesperrt; korrigiert wird an der Forderung (7.4).
9. **Konto löschen:** gesperrt, solange die Person in einem nicht abgerechneten Jahr Stunden schuldet (8).

Nicht im Paket: eine Erinnerung an den Termin selbst. Es gibt weiter nur die Erinnerung an den Anmeldeschluss.

### Nachträge zu PR 226 (Lucas, 09.12.2026)

10. **Protokoll und Nachrücken:** Eigene Stunden (bestätigen, berichtigen, zurücknehmen, sich selbst nachtragen) stehen im Protokoll, auch für Platzwart und Vorstand selbst; für das eigene Kind nicht (4.4). `veranstaltung_nachgerueckt` kommt nur beim echten Nachrücken, nicht wenn die Verwaltung eine wartende Person anmeldet oder nachträgt (6).
11. **Kostenlose Veranstaltungen:** Der Lauf fasst nur Veranstaltungen mit Gebühr an; ohne Gebühr bleibt `gebuehren_am` leer. Ist der Schluss erreicht, steht die Gebühr fest, auch vor dem Lauf und auch bei einer bisher kostenlosen Veranstaltung. Der Schluss steht nur bei einer Veranstaltung mit Gebühr fest (4.2, 5.1). Ohne eigenen Anmeldeschluss ist der Beginn der Schluss; danach gibt es bei einer Veranstaltung mit Gebühr kein Verschieben mehr.
12. **Bezahlte Gebühr und geänderte Begleitpersonen:** nur der Unterschied. Bezahltes bleibt stehen; Nachtrag über den Mehrbetrag oder `veranstaltung_erstatten` über den Unterschied; gerechnet gegen die Summe aller nicht stornierten Forderungen der Anmeldung (5.3).
13. **Pflichtstunden bei den Beitragsarten:** `beitragsarten_uebersicht` liefert die geltende und die nächste Regel mit; gepflegt wird nur über die RPCs des Arbeitsdiensts (7.3).
