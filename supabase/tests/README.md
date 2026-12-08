# Datenbank-Testsuite

pgTAP-Tests für Tabellen, Rechte und RPCs. Während des Umbaus des Datenmodells
(`docs/datenmodell-zielbild.md`) wächst die Suite je Arbeitspaket.

## Ausführen

```bash
pnpm db:start          # lokaler Stack (Docker)
pnpm db:reset          # Migrationen und seed.sql neu einspielen
pnpm db:test           # supabase test db supabase/tests/*.sql
```

`pnpm db:test` nennt nur die Dateien dieser Ebene. Ohne Pfad ginge die CLI auch
in `alt/` und spielte die alten Tests ein; ihre Funktionen blieben danach im
Schema `tests` liegen, bis `pnpm db:reset` sie entfernt.

## Aufbau

| Datei | Inhalt |
|---|---|
| `01_grundlagen.sql` | Helfer der Suite; RLS und Policy auf allen Tabellen; kein Schreibrecht für Clients auf den sieben Tabellen aus Paket 1; private Funktionen nur, wo Policies sie brauchen; `search_path` überall; `anon` sieht nichts; Einstellungen; Protokoll (Urheber, kein Leereintrag, ohne Notizen, nur volle Rechte, IBAN maskiert); Benachrichtigungen nur für den Empfänger |
| `02_rechte.sql` | `betroffene_person()` mit dem Kopf `x-tcm-person`; Vertretung bis zum Tag vor dem 18. Geburtstag, beendet, nachgeführt; `ist_mitglied`; `hat_rolle` endet mit der Mitgliedschaft, gilt beim Handeln für das Kind, nicht für Gesperrte; keine überschneidenden Mitgliedschaften; Zahler; was Minderjährige selbst dürfen; Zugang nach dem Austritt; Sichtbarkeit der Tabellen |
| `03_personen.sql` | RPCs aus Paket 1: `ich`, `mein_profil`, `person_aendern`, `verzeichnis`, die Verwaltung (`personen_uebersicht`, `person_akte`, `person_anlegen`, `person_aendern_verwaltung`, `person_sperren`, `mitgliedschaft_aendern`, `rolle_setzen`) und die RPCs für `member-login`; Regeln der Tabelle `personen`; E-Mail-Adresse aus Supabase Auth |
| `99_runtests.sql` | Führt die Suite aus |
| `alt/` | Die Tests vor dem Umbau. Jedes Paket holt seine Dateien übersetzt zurück. Ist der Ordner leer, fehlt nichts. |

Die Dateien `01` bis `03` **definieren nur Funktionen** `tests.test_…`.
Ausgeführt wird alles in `99_runtests.sql`, jede Funktion in einer eigenen
Transaktion, die danach zurückgerollt wird.

## Regeln für neue Tests

Spezifikation 1.6: Jede RPC hat den Normalfall, einen abgelehnten Fall der
Regel, „unangemeldet wird abgewiesen“ und „eine fremde Person wird
abgewiesen“. Jede Tabelle hat einen Test, dass `authenticated` nicht direkt
schreibt und nur die eigenen Zeilen liest.

## Helfer

| Helfer | Zweck |
|---|---|
| `tests.person(vorname, rolle, zugang, mitglied, geburtsdatum)` | Person für einen Test; Vorgabe erwachsen, mit Zugang, Mitglied |
| `tests.kind(vertreter, zugang, geburtsdatum)` | Kind mit Vertretung und Zahler; Vorgabe zehn Jahre, ohne Zugang |
| `tests.anmeldung(email)` | Konto in `auth.users` |
| `tests.act_as(auth_id)` | als angemeldetes Konto, Rolle `authenticated` |
| `tests.act_as_fuer(auth_id, kopf)` | dazu der Kopf `x-tcm-person` |
| `tests.act_as_anon()` | als Besucher, Rolle `anon` |
| `tests.als(auth_id, kopf)` | nur die Anmeldung setzen, Rolle bleibt `postgres`; für Funktionen in `private`, die `authenticated` nicht aufrufen darf |

Nach einem Wechsel auf `authenticated` oder `anon` besteht **kein** Zugriff
mehr auf das Schema `tests`. Vor jedem weiteren Helfer deshalb zurück:

```sql
perform set_config('role', 'postgres', true);
```

## Umbenannte Testfunktionen

`create or replace` legt die neue Funktion an, löscht die alte aber nicht. Sie
läuft in der Suite weiter mit. Nach jedem Umbenennen oder Löschen einer
Testfunktion deshalb `pnpm db:reset`.
