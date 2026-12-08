# Umbau, Teil 2: Vertretung, Antrag, Onboarding und Lebenslauf der Mitgliedschaft

Stand: 08.12.2026 · Status: **Entwurf.** Fachliche Grundlage ist `docs/datenmodell-zielbild.md`, Abschnitt „Person, Mitgliedschaft, Vertretung“. Die Regeln für den ganzen Umbau stehen in Teil 1 (`01-grundlagen-personen-rechte.md`, Abschnitt 1) und gelten hier unverändert. Was hier nicht steht, wird nicht mitgebaut; fällt etwas auf, kommt es als Frage in den PR.

Wer umsetzt, liest zuerst: `CLAUDE.md`, `supabase/CLAUDE.md`, das Zielbild, Teil 1, dann dieses Dokument.

## 1. Umfang und Grenzen

**In Paket 2:**

- Rechtstexte und Zustimmungen
- Merkmale (darunter die Einwilligungen) und Notizen
- Mitgliedsantrag mit einer oder mehreren Personen, aus dem Formular und aus dem Konto
- Annahme: Personen, Mitgliedschaften, Vertretungen und Zahler entstehen
- Onboarding je Person
- Zugang für das Kind, Pausieren
- 18. Geburtstag
- Kündigung, Beenden durch den Vorstand, Austritt, Wiedereintritt
- „Konto löschen“

**Nicht in Paket 2,** aber hier vorbereitet:

| Was | Kommt in | Vorbereitung in Paket 2 |
|---|---|---|
| Beitragsart im Antrag und bei der Annahme | Paket 3 | Spalte `gewuenschte_beitragsart_id` ohne Fremdschlüssel; `antragsperson_annehmen` nimmt `p_angaben jsonb` und weist unbekannte Schlüssel ab, Paket 3 ergänzt `beitragsart_id` |
| Schritt „SEPA-Mandat“ im Onboarding, Bankverbindung | Paket 4 | `private.onboarding_schritte` ist die einzige Stelle, die Schritte kennt; Paket 4 ergänzt dort den Schritt |
| „Zahlen beenden“, Zahler durch die Verwaltung setzen | Paket 4 | Der Zahler entsteht bei der Annahme (4.4) |
| „alles bezahlt“ als Bedingung für „Konto löschen“ | Paket 4 | `private.konto_loeschen_hindernisse` (7.5) |
| Künftige Buchungen, Mitspielerplätze, Anmeldungen beim Austritt absagen | Pakete 5 und 7 | `private.austritt_vollziehen` (7.3) ist die einzige Stelle; die Pakete ergänzen dort |
| Zustellbarkeit von Mails, Mail-Vorliebe, `ist_testadresse` | Paket 8 | nichts |

## 2. Tabellen

Neue Erweiterungen in diesem Paket: `pg_cron`, `pgcrypto` (Schema `extensions`). Das Geheimnis `ip_hash_pepper` liegt wie bisher im Vault.

### 2.1 `rechtstexte` (bisher `legal_documents`)

| Spalte | Typ | Bisher | Anmerkung |
|---|---|---|---|
| `id` | uuid pk | | |
| `code` | text, `^[a-z0-9_]+$`, höchstens 40 | `code` | die feste Liste von drei Codes entfällt |
| `fassung` | integer > 0 | `version` | |
| `titel` | text, Pflicht, höchstens 200 | `title` | |
| `text_md` | text, Pflicht | `body_md` | |
| `gilt_fuer` | enum `rechtstext_kreis` (alle, mitglieder) | neu | `alle`: auch Personen ohne Mitgliedschaft (Eltern) müssen zustimmen |
| `gueltig_ab` | date, Vorgabe `private.heute()` | `valid_from` | |
| `aktiv` | boolean, Vorgabe true | `active` | |
| `angelegt_am` | | | |

- Eindeutig: (`code`, `fassung`); je `code` höchstens eine aktive Fassung.
- Trigger wie heute: `titel` und `text_md` einer Fassung lassen sich nicht mehr ändern, sobald es eine Zustimmung dazu gibt. Meldung: „Dieser Fassung haben Mitglieder bereits zugestimmt. Für einen neuen Text bitte eine neue Fassung anlegen.“
- Lesen: `anon` und `authenticated` die aktiven Fassungen, volle Rechte alle.
- Seed: `satzung` (mitglieder), `beitragsordnung` (mitglieder), `datenschutz` (alle), je Fassung 1 mit Platzhaltertext.
- Protokoll ohne `text_md`.

### 2.2 `zustimmungen` (bisher `member_consents`)

`id`, `person_id` (Pflicht, `on delete cascade`), `code`, `fassung` (Fremdschlüssel auf `rechtstexte (code, fassung)`), `erteilt_am`, `erteilt_von` (→ personen, `on delete set null`).

- Eindeutig: (`person_id`, `code`, `fassung`).
- **`erteilt_von` ist neu** und hält fest, wer zugestimmt hat. Bei Minderjährigen ist das der Elternteil.
- Lesen: wer für die Person handeln darf, und volle Rechte.

### 2.3 Merkmale (bisher `member_attribute_*`)

**`merkmalsarten`:** `id`, `code` (eindeutig, `^[a-z0-9_]+$`), `name` (Pflicht), `beschreibung` (Pflicht, die Zweckbindung), `wertart` (enum `wertart`: liste, text, datum, ja_nein, zahl), `mehrfach`, `selbst_aenderbar`, `einwilligung` (boolean, neu), `aktiv`, `reihenfolge`, `angelegt_am`, `geaendert_am`.

**`merkmalsoptionen`:** `id`, `merkmalsart_id` (cascade), `wert` (Pflicht), `bezeichnung`, `reihenfolge`, `aktiv`. Eindeutig (`merkmalsart_id`, `wert`).

**`merkmale`** (bisher `member_attribute_values`): `id`, `person_id` (cascade), `merkmalsart_id` (restrict), `option_id` (restrict), `textwert` (höchstens 500), `gesetzt_am`, `gesetzt_von`. Genau eines von `option_id` und `textwert` ist gesetzt. Eindeutig (`person_id`, `merkmalsart_id`, `coalesce(option_id::text, textwert)`). Der Trigger gegen einen zweiten Wert bei `mehrfach = false` bleibt.

- **Entfällt:** `in_application` (ohne Wirkung), das Merkmal `mannschaft_interesse`.
- **`einwilligung`:** Bei einer Einwilligung bedeutet die Zeile „erteilt“, `gesetzt_am` den Zeitpunkt, `gesetzt_von` die Person, die sie erteilt hat, und das Löschen den Widerruf. Minderjährige setzen und widerrufen Einwilligungen nicht selbst (`darf_selbst('einwilligungen')`).
- Seed: `foto`, `newsletter`, `whatsapp` (ja_nein, selbst änderbar, Einwilligung) und `buchungsmail` (liste: alle, wichtige, keine; selbst änderbar, keine Einwilligung).
- Lesen: Arten und Optionen jede angemeldete Person; Werte, wer für die Person handeln darf, und volle Rechte.

### 2.4 `notizen` (bisher `member_note_entries`)

`id`, `person_id` (cascade), `text` (getrimmt 1 bis 2000 Zeichen), `verfasst_von` (→ personen, set null), `verfasser_name` (Name zum Zeitpunkt), `angelegt_am`.

- Lesen nur volle Rechte. Das Protokoll hält fest, dass eine Notiz angelegt oder gelöscht wurde, nie den Text.
- Die alte Spalte `members.notes` gibt es nicht mehr; nichts schreibt mehr Vermerke in ein Freitextfeld.

### 2.5 `mitgliedsantraege` (bisher `membership_applications`)

Der Kopf des Antrags: wer ihn gestellt hat, die Bestätigung und der Schutz gegen Missbrauch.

| Spalte | Typ | Bisher | Anmerkung |
|---|---|---|---|
| `id` | uuid pk | | |
| `email` | citext, Pflicht | `email` | Adresse des Antragstellers; an sie geht der Link |
| `antragsteller_id` | uuid → personen, set null | neu | gesetzt, wenn der Antrag aus dem Konto kommt, und nach der ersten Annahme |
| `nachricht` | text, höchstens 2000 | `message` | |
| `eingegangen_am` | timestamptz | `submitted_at` | |
| `bestaetigt_am` | timestamptz | `confirmed_at` | leer: unbestätigt |
| `token_hash` | text, eindeutig | `confirmation_token_hash` | SHA-256 als Hex |
| `mail_gesendet_am` | timestamptz | `confirmation_sent_at` | |
| `mails` | smallint, Vorgabe 0 | `confirmation_mails` | |
| `spam_am`, `spam_von` | timestamptz, uuid | Stand `spam` | |
| `ip_hash` | text | `ip_hash` | |
| `user_agent` | text, höchstens 300 | `user_agent` | |

- Eindeutig: `email`, solange der Antrag offen ist. **Offen** ist ein Antrag, der kein Spam ist und mindestens eine Antragsperson mit Stand `neu` hat. Weil das über zwei Tabellen geht, hält eine Spalte `offen boolean` den Wert; ein Trigger auf `antragspersonen` und `spam_am` führt sie nach. Der Index ist `unique (email) where offen`.
- Lesen: volle Rechte, und nur bestätigte Anträge. Der Antragsteller liest seine eigenen Anträge aus dem Konto über die RPC (4.2).
- **Entfällt:** alle Personenspalten (sie stehen in `antragspersonen`), `guardian_*`, `emergency_contact_*`, `attribute_choices`, `possible_duplicate`, `status`, `decided_*`, `created_member_id`.

### 2.6 `antragspersonen` (neu)

Jede Person des Antrags ist eine Zeile, auch der Elternteil, der selbst nicht Mitglied wird.

| Spalte | Typ | Anmerkung |
|---|---|---|
| `id` | uuid pk | |
| `antrag_id` | uuid → mitgliedsantraege, cascade | |
| `ist_antragsteller` | boolean | genau eine Zeile je Antrag |
| `wird_mitglied` | boolean | false nur beim Antragsteller erlaubt (Elternteil ohne Mitgliedschaft) |
| `person_id` | uuid → personen, set null | vorbelegt, wenn die Person schon besteht (Antrag aus dem Konto); nach der Annahme die entstandene Person |
| `vorname`, `nachname` | text, Pflicht, höchstens 100 | |
| `titel`, `geschlecht`, `anrede`, `geburtsdatum` | wie `personen` | `geburtsdatum` Pflicht, nicht in der Zukunft, höchstens 120 Jahre zurück |
| `email` | citext | Pflicht bei Erwachsenen; beim Antragsteller gleich der Adresse im Kopf |
| `telefon`, `mobil`, `strasse`, `plz`, `ort`, `land` | wie `personen` | |
| `gewuenschte_beitragsart_id` | uuid | Fremdschlüssel kommt in Paket 3 |
| `moegliches_duplikat` | boolean | es gibt schon eine Person mit dieser E-Mail-Adresse oder mit gleichem Namen und Geburtsdatum |
| `stand` | enum `antragsstand` (neu, angenommen, abgelehnt) | je Person, weil je Person einzeln entschieden wird |
| `entschieden_am`, `entschieden_von`, `hinweis` | | `hinweis` höchstens 500 |
| `mitgliedschaft_id` | uuid → mitgliedschaften, set null | die entstandene Mitgliedschaft |

- Eine Zeile mit `wird_mitglied = false` hat immer den Stand, den der Antrag für sie braucht: Sie wird nicht entschieden, sondern entsteht mit der ersten Annahme als Person (4.4). Ihr Stand ist `neu`, bis das passiert ist, danach `angenommen`; für „offen“ zählt sie nicht.
- Lesen: volle Rechte, nur bei bestätigtem Antrag.

### 2.7 Änderungen an Tabellen aus Paket 1

Neue Migration, die bestehenden Dateien bleiben unverändert.

| Tabelle | Spalte | Zweck |
|---|---|---|
| `mitgliedschaften` | `austritt_vollzogen_am timestamptz` | der Austritt ist abgearbeitet (7.3) |
| `personen` | `volljaehrig_gemeldet_am timestamptz` | die Nachricht vier Wochen vor dem 18. Geburtstag ist raus (6) |
| `personen` | `loesch_erinnerung_am timestamptz` | der Vorstand wurde an das ungenutzte Konto erinnert (7.5) |

Neue Einstellungen: `konto.erinnerung_monate` (Vorgabe 12), `antrag.personen_hoechstens` (Vorgabe 8).

## 3. Rechtstexte, Merkmale, Notizen: RPCs

### 3.1 Rechtstexte

| RPC | Wer | Was | Ersetzt |
|---|---|---|---|
| `rechtstext_anlegen(p_code text, p_titel text, p_text_md text, p_gilt_fuer rechtstext_kreis)` → uuid | volle Rechte | legt die nächste Fassung zu `p_code` an und macht sie aktiv; die bisherige wird inaktiv. `gilt_fuer` gilt für den Code: Weicht der Wert von der bisherigen Fassung ab, gilt der neue. | direktes Schreiben per RLS |
| `rechtstext_aendern(p_id uuid, p_titel text, p_text_md text)` | volle Rechte | nur, solange niemand zugestimmt hat | direktes Schreiben |
| `rechtstexte_zustimmen(p_codes text[])` | betroffene Person | legt je Code eine Zustimmung zur aktiven Fassung an, `erteilt_von` ist die handelnde Person. Minderjährige dürfen nicht selbst (`darf_selbst('einwilligungen')`). Meldungen wie heute: „Es wurde kein Text ausgewählt.“, „Den Text "%" gibt es nicht.“ | `onboarding_accept_documents` |
| `meine_zustimmungen()` → table | betroffene Person | je aktivem Text, der für die Person gilt: Code, Titel, Fassung, zugestimmt am, zugestimmt von (Name), `offen` | neu |

Welche Texte für eine Person gelten, sagt `private.offene_rechtstexte(p_person uuid) → text[]`: alle aktiven mit `gilt_fuer = 'alle'`, dazu die mit `mitglieder`, wenn die Person eine laufende oder künftige Mitgliedschaft hat. Offen ist ein Text ohne Zustimmung zur aktiven Fassung. **Ab dem 18. Geburtstag zählen nur Zustimmungen, die die Person selbst erteilt hat** (`erteilt_von = person_id`).

### 3.2 Merkmale

| RPC | Wer | Was | Ersetzt |
|---|---|---|---|
| `meine_merkmale()` → table | betroffene Person | jedes aktive Merkmal mit Werten, Optionen und `darf_ich` | `member_attributes` |
| `merkmal_setzen(p_code text, p_option text, p_textwert text)` | betroffene Person | nur `selbst_aenderbar`. Ist das Merkmal eine Einwilligung: `darf_selbst('einwilligungen')`. `gesetzt_von` ist die handelnde Person. | `set_member_attribute` |
| `merkmal_entfernen(p_code text, p_option text)` | betroffene Person | wie oben; ohne Option alle Werte des Merkmals | `remove_member_attribute` |
| `merkmale_verwaltung(p_person_id uuid)` → table | volle Rechte | wie `meine_merkmale` für eine beliebige Person | `member_attributes` |
| `merkmal_setzen_verwaltung(p_person_id, p_code, p_option, p_textwert)`, `merkmal_entfernen_verwaltung(p_person_id, p_code, p_option)` | volle Rechte | jedes Merkmal | wie oben |
| `merkmalsart_speichern(p_code, p_name, p_beschreibung, p_wertart, p_mehrfach, p_selbst_aenderbar, p_einwilligung, p_aktiv, p_reihenfolge)` → uuid | volle Rechte | anlegen oder ändern | `upsert_member_attribute_type` |
| `merkmalsoptionen_setzen(p_merkmalsart_id uuid, p_optionen jsonb)` → integer | volle Rechte | wie heute: nicht mehr Genanntes löschen, wenn ungenutzt, sonst stilllegen | `set_member_attribute_options` |
| `merkmalsart_loeschen(p_code text)` | volle Rechte | nur ohne Werte | `delete_member_attribute_type` |

Regeln und Meldungen wie heute, übersetzt („Mitglied“ wird „Person“, „Administrator“ wird „Vorstand“). Zwei Fehler von heute werden behoben: Auch `merkmal_entfernen` weist ein stillgelegtes Merkmal ab. `meine_merkmale` wirft, statt leer zu antworten, wenn niemand angemeldet ist.

### 3.3 Notizen

| RPC | Wer | Was | Ersetzt |
|---|---|---|---|
| `notizen(p_person_id uuid)` → table | volle Rechte | neueste zuerst | `member_notes` |
| `notiz_anlegen(p_person_id uuid, p_text text)` → uuid | volle Rechte | Leerraum zusammenfassen; Meldungen wie heute | `add_member_note` |
| `notiz_loeschen(p_id uuid)` | volle Rechte | | `delete_member_note` |

`private.notizzeile_zeit` entfällt (diente nur der Übernahme).

## 4. Mitgliedsantrag

### 4.1 Aus dem Formular (unangemeldet)

Der Ablauf bleibt: Die Edge Function nimmt das Formular an, die Datenbank legt den Antrag unbestätigt an und gibt ein Token zurück, die Mail enthält den Link, und erst ein Knopfdruck auf der Seite bestätigt.

| RPC | Wer | Was | Ersetzt |
|---|---|---|---|
| `antrag_beginnen(p_daten jsonb, p_ip text, p_user_agent text)` → table (antrag_id, email, vorname, token) | nur `service_role` | siehe unten | `begin_membership_application` |
| `antrag_mail_freigeben(p_antrag_id uuid)` | nur `service_role` | wie heute: Token und Sendezeit leeren, Zähler um eins zurück | `release_membership_application_mail` |
| `antrag_bestaetigung_stand(p_token text)` → text | `anon`, `authenticated` | `bestaetigt`, `offen`, `abgelaufen`; ändert nichts | `membership_application_confirmation_state` |
| `antrag_bestaetigen(p_token text)` → text | `anon`, `authenticated` | `bestaetigt`, `schon_bestaetigt`, `abgelaufen`; benachrichtigt alle, die volle Rechte ausüben können (Art `antrag_neu`) | `confirm_membership_application` |

`submit_membership_application` und `application_form_options` entfallen. Die Beitragsarten für das Formular liefert Paket 3.

**`p_daten`:**

```json
{
  "nachricht": "…",
  "personen": [
    { "ist_antragsteller": true, "wird_mitglied": false, "vorname": "…", "nachname": "…",
      "geburtsdatum": "1985-04-02", "geschlecht": "weiblich", "email": "…",
      "telefon": "…", "strasse": "…", "plz": "…", "ort": "…" },
    { "wird_mitglied": true, "vorname": "…", "nachname": "…", "geburtsdatum": "2014-09-12",
      "geschlecht": "maennlich", "gewuenschte_beitragsart_id": "…" }
  ]
}
```

Erlaubte Schlüssel je Person: die Spalten aus 2.6 außer `person_id`, `stand`, `entschieden_*`, `hinweis`, `mitgliedschaft_id`, `moegliches_duplikat`. **Unbekannte Schlüssel werden abgewiesen,** nicht mehr still verworfen.

**Regeln, in dieser Reihenfolge:**

1. Mindestens eine, höchstens `antrag.personen_hoechstens` Personen. Genau ein Antragsteller.
2. Der Antragsteller ist volljährig und hat eine gültige E-Mail-Adresse (kleingeschrieben).
3. Mindestens eine Person wird Mitglied. Nur der Antragsteller darf `wird_mitglied = false` haben, und nur, wenn eine minderjährige Person im Antrag steht.
4. Je Person: Vor- und Nachname, Geburtsdatum (nicht in der Zukunft), Geschlecht.
5. Adresse und Telefon: beim Antragsteller Pflicht. Fehlen sie bei einer anderen Person, werden sie vom Antragsteller übernommen.
6. Weitere Erwachsene brauchen eine eigene E-Mail-Adresse. Keine Adresse kommt im Antrag zweimal vor. Minderjährige dürfen ohne Adresse sein.
7. `anrede` ist die Eingabe, sonst aus dem Geschlecht abgeleitet (`private.anrede_aus_geschlecht`: divers ergibt `keine`).

Meldungen wie heute, mit dem Namen der Person davor, wenn es mehr als eine gibt: „Bitte Vor- und Nachnamen angeben.“, „Bitte eine gültige E-Mail-Adresse angeben.“, „Bitte das Geburtsdatum angeben.“, „Das Geburtsdatum liegt in der Zukunft.“, „Bitte noch angeben: %.“ Neu: „Den Antrag stellt eine volljährige Person.“, „Für Minderjährige stellt ein Elternteil den Antrag.“, „Jede erwachsene Person braucht eine eigene E-Mail-Adresse.“

**Schutz gegen Missbrauch,** Zahlen wie heute:

- derselbe `ip_hash`: ab 10 Anträgen in einer Stunde gesperrt
- insgesamt: ab 20 bestätigten Anträgen in einer Stunde gesperrt
- beides meldet „Es sind gerade zu viele Anträge eingegangen. Bitte später erneut versuchen.“
- offener Antrag zur selben Adresse: schon bestätigt → stiller Ausstieg ohne Zeile; unbestätigt → neues Token, außer die letzte Mail ist jünger als 10 Minuten oder es sind schon 5 Mails
- Token: 32 Zufallsbytes als Hex, gespeichert nur als SHA-256; gültig 24 Stunden ab `mail_gesendet_am`
- zwei gleichzeitige Absendungen: stiller Ausstieg
- `private.unbestaetigte_antraege_loeschen()` stündlich über `pg_cron`, wie heute

### 4.2 Aus dem Konto

Wer angemeldet ist, braucht keine Bestätigung per E-Mail. Das deckt drei Fälle: Ein Elternteil meldet ein weiteres Kind an, ein Elternteil ohne Mitgliedschaft wird selbst Mitglied, und jemand tritt wieder ein.

| RPC | Wer | Was |
|---|---|---|
| `antrag_aus_konto(p_daten jsonb)` → uuid | handelnde Person, volljährig | legt einen bestätigten Antrag an; Antragsteller ist die handelnde Person |
| `meine_antraege()` → table | handelnde Person | eigene Anträge mit den Personen und ihrem Stand |
| `antrag_zurueckziehen(p_antrag_id uuid)` | handelnde Person | löscht den eigenen Antrag, solange keine Person entschieden ist |

`p_daten`: `{ "nachricht": "…", "ich": true, "personen": [ … ] }`.

- `ich: true`: Die handelnde Person will selbst Mitglied werden (Erst- oder Wiedereintritt). Abgewiesen, wenn sie eine laufende oder künftige Mitgliedschaft hat.
- `personen`: neue Kinder wie in 4.1, oder bestehende mit `{ "person_id": "…" }`. Eine bestehende Person muss minderjährig sein, von der handelnden Person vertreten werden und darf keine laufende oder künftige Mitgliedschaft haben. Für neue Personen gilt: nur Minderjährige. Erwachsene stellen ihren eigenen Antrag.
- Die Zeile des Antragstellers entsteht aus seinen Daten in `personen`; `wird_mitglied` folgt `ich`.
- Höchstens ein offener Antrag je Antragsteller. Der Schutz über `ip_hash` entfällt hier.
- Benachrichtigung `antrag_neu` wie bei der Bestätigung.

### 4.3 Verwaltung: lesen

| RPC | Was | Ersetzt |
|---|---|---|
| `antraege_uebersicht(p_filter text)` → table | Filter `offen`, `erledigt`, `spam`. Je Antrag: Antragsteller, eingegangen am, Zahl der Personen, Zahl der offenen. Nur bestätigte Anträge. | direktes Lesen |
| `antrag_akte(p_antrag_id uuid)` → jsonb | Kopf und alle Personen, je Person die möglichen Dubletten (Name, Geburtsdatum, E-Mail-Adresse, Stand der Mitgliedschaft) | direktes Lesen |

### 4.4 Verwaltung: entscheiden

| RPC | Was | Ersetzt |
|---|---|---|
| `antragsperson_annehmen(p_id uuid, p_angaben jsonb)` → table (person_id, mitgliedschaft_id, nummer, einladen uuid[]) | siehe unten | `accept_membership_application`, `create_member`, `reactivate_membership` |
| `antragsperson_ablehnen(p_id uuid, p_hinweis text)` | Stand `abgelehnt` | `decline_membership_application` |
| `antrag_als_spam(p_antrag_id uuid)` | nur, solange keine Person angenommen ist; setzt `spam_am` | `mark_application_spam` |

Alle drei verlangen volle Rechte und einen **bestätigten** Antrag, der kein Spam ist. Eine schon entschiedene Person meldet in allen drei Fällen „Dieser Antrag wurde bereits bearbeitet.“ (heute prüfte das Annehmen die Bestätigung nicht, und Spam schwieg).

**`p_angaben`:** `nummer` (sonst `private.naechste_mitgliedsnummer()`), `beginn` (sonst heute), `person_id` (eine bestehende Person verwenden statt eine neue anzulegen; für den Fall einer Dublette). Unbekannte Schlüssel werden abgewiesen.

**Was bei der Annahme einer Person passiert,** in einer Transaktion:

1. **Antragsteller als Person sicherstellen,** falls `mitgliedsantraege.antragsteller_id` leer ist:
   - Gibt es eine nicht gelöschte Person mit der bestätigten E-Mail-Adresse des Antrags, wird sie verknüpft. Ihre Daten werden nicht überschrieben.
   - Sonst entsteht eine Person aus der Zeile des Antragstellers.
   - `antragsteller_id` und die `person_id` seiner Zeile werden gesetzt. Hat seine Zeile `wird_mitglied = false`, wird ihr Stand `angenommen`.
2. **Person der Zeile:** `person_id` der Zeile, sonst `p_angaben.person_id`, sonst eine neue Person aus der Zeile. Eine gelöschte oder gesperrte Person wird abgewiesen. Eine neue Person bekommt `onboarding_abgeschlossen_am = null`.
3. **Mitgliedschaft** mit Nummer und Beginn. Hat die Person schon eine laufende oder künftige, wird abgewiesen: „Diese Person hat bereits eine laufende Mitgliedschaft.“
4. **Ist die Person am Tag der Annahme minderjährig** (auch wenn sie am Beginn schon 18 ist; die Vertretung endet regulär mit dem 18. Geburtstag):
   - **Vertretung:** Antragsteller vertritt die Person, `gueltig_bis` ist ihr 18. Geburtstag. Besteht schon eine gültige Vertretung durch den Antragsteller, bleibt sie. Besteht eine durch jemand anderen, wird abgewiesen: „Diese Person wird bereits von jemand anderem vertreten.“
   - **Zahler:** `zahler_id` der Mitgliedschaft ist der Antragsteller.
5. **Wiedereintritt und bestehende Personen:** Fehlt der Person etwas im Onboarding (`private.onboarding_schritte`), wird `onboarding_abgeschlossen_am` geleert, damit sie es nachholt. Fehlt nichts, bleibt es.
6. Zeile: Stand `angenommen`, `entschieden_*`, `person_id`, `mitgliedschaft_id`.
7. **`einladen`:** die Personen, die jetzt einen Zugang brauchen und keinen haben: der Antragsteller und jede angenommene erwachsene Person. Kinder nie. Den Zugang legt in Phase 2 die Edge Function an (`anmeldung_verknuepfen` aus Paket 1); die Datenbank lädt niemanden ein.
8. Benachrichtigung `antrag_angenommen` an den Antragsteller, wenn er schon einen Zugang hat.

**Entwurfsentscheidung:** Anders als heute entsteht zuerst die Person und danach der Zugang. Scheitert die Einladung, steht die Person ohne Zugang da, und die Verwaltung lädt erneut ein. Heute war es umgekehrt, mit einem Aufräumschritt in der Edge Function.

`zugang_protokollieren(p_person_id uuid, p_ereignis text)` (volle Rechte; Ereignisse `einladung`, `einladung_erneut`, `passwort_zuruecksetzen`) ersetzt `protokoll_zugang`. `private.login_pruefen` ist in `anmeldung_verknuepfen` aufgegangen.

## 5. Onboarding

### 5.1 Schritte

`private.onboarding_schritte(p_person uuid)` → table (schluessel text, pflicht boolean, erledigt boolean) ist die einzige Stelle, die die Schritte kennt.

| Schlüssel | Pflicht für | Erledigt, wenn |
|---|---|---|
| `passwort` | Personen mit eigenem Zugang | `auth.users.encrypted_password` ist nicht leer |
| `stammdaten` | alle | `onboarding_stammdaten_am` gesetzt und `private.fehlende_stammdaten` leer |
| `rechtliches` | alle | `private.offene_rechtstexte` leer |
| `notfallkontakt` | Minderjährige | Name und Telefon gesetzt |
| `einwilligungen` | niemand | zu einem der Merkmale mit `einwilligung` gibt es einen Wert |
| `tennis` | niemand | `lk` oder `nuliga_id` gesetzt |

- Der Schritt „Erziehungsberechtigte“ entfällt: Die Vertretung entsteht bei der Annahme, und die Zustimmung der Eltern ist, dass der Elternteil die Schritte des Kindes erledigt (`erteilt_von`).
- Der Schritt `sepa` kommt in Paket 4, der Schritt `einstellungen` in Paket 8.
- `private.fehlende_stammdaten` wie heute: Geburtsdatum, Geschlecht, Straße, PLZ, Ort, Telefon (Telefon oder Mobil). Bei Minderjährigen ohne eigene Angabe zählt das Telefon des Vertreters nicht; es muss eingetragen sein.
- **Für einen Elternteil ohne Mitgliedschaft** gelten dieselben Schritte; über `gilt_fuer` stimmt er nur dem Datenschutz zu.

### 5.2 RPCs

Alle für die betroffene Person. Ein Elternteil erledigt das Onboarding seines Kindes mit dem Kopf `x-tcm-person`.

| RPC | Was | Ersetzt |
|---|---|---|
| `mein_onboarding()` → jsonb | Schritte der betroffenen Person mit `pflicht`, `erledigt`; `abgeschlossen_am`; die fehlenden Stammdaten; die offenen Rechtstexte. Dazu `personen`: jede Person, für die die handelnde Person handeln darf, mit `onboarding_offen`. | `my_onboarding` |
| `onboarding_stammdaten_speichern(p_daten jsonb)` | schreibt über `private.person_schreiben` (Paket 1) und setzt `onboarding_stammdaten_am`. Verlangt, dass danach keine Stammdaten fehlen. Minderjährige nicht selbst. | `onboarding_save_stammdaten` |
| `onboarding_abschliessen()` → timestamptz | setzt `onboarding_abgeschlossen_am`. Fehlt ein Pflichtschritt: „Es fehlt noch: %.“ (`check_violation`, im `detail` die Schlüssel mit Komma). Ist es schon abgeschlossen, kommt der alte Zeitpunkt zurück. Minderjährige nicht selbst. | `complete_onboarding` |

- `onboarding_save_notfallkontakt` und `onboarding_save_guardian` entfallen: Der Notfallkontakt ist ein Teil von `person_aendern`, die Erziehungsberechtigten sind die Vertretung.
- Nach dem Abschluss ändert die Person ihre Daten über `person_aendern`. Die heutige Sperre „Geburtsdatum und Geschlecht ändert jetzt der Vorstand“ gibt es nicht mehr.
- `private.pruefe_freigeschaltet` ist `private.pruefe_mitglied` aus Paket 1.

### 5.3 `ich()` erweitern

`ich()` aus Paket 1 bekommt je Eintrag in `personen` das Feld `onboarding_offen`. Der Client führt nach der Anmeldung zuerst durch die offenen Onboardings.

## 6. Zugang für das Kind und 18. Geburtstag

| RPC | Wer | Was |
|---|---|---|
| `kind_zugang_vorbereiten(p_email text)` | Vertreter, mit dem Kopf des Kindes | trägt die E-Mail-Adresse des Kindes ein. Abgewiesen, wenn das Kind schon einen Zugang hat, wenn die Adresse vergeben ist oder der des Vertreters gleicht. Den Zugang legt in Phase 2 die Edge Function an. |
| `kind_zugang_pausieren(p_pausiert boolean)` | Vertreter, mit dem Kopf des Kindes | setzt oder leert `zugang_pausiert_am` |

„Vertreter“ heißt: Die handelnde Person ist nicht die betroffene und darf für sie handeln. Das Kind selbst und die Verwaltung rufen diese beiden nicht auf.

**Verwaltung:** `vertretung_setzen(p_vertretene_id uuid, p_vertreter_id uuid)` beendet eine bestehende gültige Vertretung und legt die neue an; die vertretene Person ist minderjährig mit bekanntem Geburtsdatum, der Vertreter volljährig und nicht gelöscht. `vertretung_beenden(p_id uuid)` setzt `beendet_am`. Beides volle Rechte. Den Zahler ändert das nicht (Paket 4).

**Täglicher Lauf `private.volljaehrigkeit_lauf()`** über `pg_cron`, morgens:

1. **Vier Wochen vorher** (18. Geburtstag in höchstens 28 Tagen, `volljaehrig_gemeldet_am` leer): Benachrichtigung `volljaehrig_bald` an die Person, wenn sie einen Zugang hat, und an den Vertreter. Hat die Person keine E-Mail-Adresse, sagt der Text an den Vertreter, dass jetzt eine gebraucht wird. Danach `volljaehrig_gemeldet_am` setzen.
2. **Am Geburtstag:** Die Vertretung endet von selbst über `gueltig_bis`. Der Lauf leert `zugang_pausiert_am`. Hat die Person Rechtstexten nicht selbst zugestimmt, leert er `onboarding_abgeschlossen_am`: Sie ist dann bis zur eigenen Zustimmung kein Mitglied im Sinn von `ist_mitglied`. Benachrichtigung `volljaehrig` an die Person und an den bisherigen Vertreter.
3. Der Zahler bleibt, wie er ist.

**Entwurfsentscheidung:** „Beim ersten Anmelden als Erwachsener eigene Einwilligungen bestätigen“ ist als offenes Onboarding umgesetzt. Bis dahin bucht die Person nicht. Das ist streng, aber es gibt nur einen Mechanismus statt zwei.

## 7. Lebenslauf der Mitgliedschaft

### 7.1 Kündigung durch die Person

| RPC | Wer | Was |
|---|---|---|
| `kuendigen(p_grund text)` | betroffene Person | `darf_selbst('kuendigen')`. Laufende Mitgliedschaft ohne Kündigung. Setzt `gekuendigt_am = now()`, `kuendigung_grund` (höchstens 500) und `ende` auf den 31.12. des laufenden Jahres. Benachrichtigung `kuendigung_eingegangen` an alle, die volle Rechte ausüben können. |
| `kuendigung_zuruecknehmen()` | betroffene Person | nur, solange `kuendigung_bestaetigt_am` leer ist. Leert `gekuendigt_am`, `kuendigung_grund`, `ende`. |
| `kuendigung_bestaetigen(p_mitgliedschaft_id uuid)` | volle Rechte | setzt `kuendigung_bestaetigt_*`. Benachrichtigung `kuendigung_bestaetigt` an die Person und, bei Minderjährigen, an den Vertreter. |

- Das Ende steht ab der Kündigung fest und hängt nicht an der Bestätigung. Bestätigt der Vorstand nie, tritt die Person trotzdem zum Jahresende aus.
- Die letzte Person mit vollen Rechten kann nicht kündigen, solange sie die letzte ist (Meldung wie bei `rolle_setzen`).
- Eine Kündigungsfrist gibt es nicht (Abschnitt 11).

### 7.2 Beenden durch den Vorstand

| RPC | Was | Ersetzt |
|---|---|---|
| `mitgliedschaft_beenden(p_id uuid, p_ende date, p_grund text)` | setzt `ende` (nicht vor `beginn`), `kuendigung_grund`, `gekuendigt_am` falls leer, und bestätigt zugleich. Nicht für die eigene Mitgliedschaft. Schutz der letzten Person mit vollen Rechten. Liegt `ende` vor heute, läuft der Austritt sofort (7.3). | `end_membership`, `archive_member` |
| `mitgliedschaft_ende_aufheben(p_id uuid)` | leert Ende und Kündigung, solange `austritt_vollzogen_am` leer ist und sich nichts überschneidet | neu |

### 7.3 Austritt

`private.austritt_vollziehen(p_mitgliedschaft_id uuid)` ist die einzige Stelle, die einen Austritt abarbeitet. In Paket 2:

1. alle Rollen der Person löschen. Rollen erlöschen immer, wenn eine Mitgliedschaft endet, auch wenn direkt eine neue anschließt.
2. Benachrichtigung `austritt` an die Person: Das Konto bleibt, Daten und Abrechnung sind weiter erreichbar
3. `austritt_vollzogen_am` setzen

Spätere Pakete ergänzen hier: künftige Belegungen und Mitspielerplätze absagen (5), Anmeldungen und Wartelistenplätze (7), Beitragsgemeinschaft auflösen (3).

`private.austritte_lauf()` läuft täglich über `pg_cron` kurz nach Mitternacht und ruft die Funktion für jede Mitgliedschaft mit `ende < private.heute()` und leerem `austritt_vollzogen_am`. Bis einschließlich des letzten Tages bleibt alles unberührt.

Was der Austritt **nicht** tut: Er sperrt nicht, löscht keine Anmeldung, widerruft kein Mandat und beendet weder Vertretungen noch die Rolle als Zahler. Wer austritt und Kinder vertritt, vertritt sie weiter.

### 7.4 Wiedereintritt

Kein eigener Weg: `antrag_aus_konto` mit `ich: true`, dann `antragsperson_annehmen`. Es entsteht eine neue Mitgliedschaft an derselben Person mit einer neuen Nummer. Die frühere Nummer bleibt an der alten Mitgliedschaft, weil Nummern eindeutig sind. Rollen von früher gibt es nicht mehr, weil der Austritt sie gelöscht hat.

`reactivate_member` entfällt: Es gibt keinen Stand „archiviert“ mehr, eine Sperre hebt `person_sperren` auf.

### 7.5 Konto löschen

| RPC | Wer | Was | Ersetzt |
|---|---|---|---|
| `konto_loeschen_pruefen()` → text[] | betroffene Person | die Hindernisse als Sätze; leer heißt: geht | neu |
| `konto_loeschen(p_bestaetigung text)` | betroffene Person | `p_bestaetigung` ist der Nachname. Erwachsene für sich, der Vertreter für sein Kind; Minderjährige nicht selbst (`darf_selbst('kuendigen')`). | `konto_loeschung_beantragen` |
| `konto_loeschen_verwaltung(p_person_id uuid, p_grund text)` | volle Rechte | nicht für sich selbst | `anonymize_member`, `delete_member` |

`account_deletion_requests` und der Löschantrag entfallen.

**`private.konto_loeschen_hindernisse(p_person uuid) → text[]`** ist die einzige Stelle für die Bedingungen. In Paket 2:

- „Die Mitgliedschaft läuft noch. Bitte zuerst kündigen.“ (laufende oder künftige Mitgliedschaft)
- „Du vertrittst noch jemanden.“ (gültige Vertretung als Vertreter)
- „Du zahlst noch für jemanden.“ (`zahler_id` einer Mitgliedschaft, deren Austritt nicht vollzogen ist)
- „Es ist noch ein Antrag offen.“ (Antragsteller eines offenen Antrags)

Paket 4 ergänzt: offene Forderungen, nicht abgeschlossene Lastschriften.

**`private.konto_loeschen_ausfuehren(p_person uuid, p_grund text)`:**

1. `personen`: `vorname = 'Gelöscht'`, `nachname = 'Person ' || <laufende Zahl>`; geleert werden Titel, Geschlecht, Anrede, Geburtsdatum, E-Mail-Adresse, Telefon, Mobil, Adresse, Staatsangehörigkeit, Notfallkontakt, LK, nuLiga-ID, `ebusy_person_id`, `altdaten`, `import_hinweise`, `eingeladen_am`, `auth_user_id`; `geloescht_am = now()`.
2. Gelöscht werden: Merkmale, Notizen über die Person, Benachrichtigungen an die Person, beendete Vertretungen, Zustimmungen.
3. Notizen, die die Person über andere geschrieben hat: `verfasst_von` und `verfasser_name` leeren.
4. `antragspersonen` der Person: Personendaten leeren, Name wie oben.
5. `protokoll`: Zeilen mit `betrifft_id` der Person behalten Zeit, Tabelle und Aktion; `aenderung` wird geleert.
6. `mitgliedschaften`: `notizen`, `altdaten`, `import_hinweise`, `kuendigung_grund` leeren. Nummer, Beginn und Ende bleiben.
7. Die Anmeldung in `auth.users` löschen. Geht das aus der Datenbank nicht mit den Rechten des Eigentümers der Funktion, gibt die RPC die `auth_user_id` zurück und die Edge Function löscht in Phase 2; die Entscheidung steht im PR.
8. Protokoll: Ereignis `konto_geloescht` mit dem Grund, ohne Namen.

Paket 4 ergänzt Bankverbindungen und Mandate.

**Erinnerung:** `private.konto_erinnerung_lauf()`, monatlich. Für jede nicht gelöschte Person ohne laufende oder künftige Mitgliedschaft, deren letzter Austritt und deren letzte Anmeldung (`auth.users.last_sign_in_at`) länger als `konto.erinnerung_monate` zurückliegen, die niemanden vertritt und für niemanden zahlt und bei der `loesch_erinnerung_am` leer ist: eine Benachrichtigung `konto_ungenutzt` an alle, die volle Rechte ausüben können, und `loesch_erinnerung_am` setzen. Von selbst wird nichts gelöscht.

## 8. Tests

**Zurückholen aus `supabase/tests/alt/`:** die Teile zu Antrag, Onboarding, Rechtstexten, Merkmalen, Notizen, Austritt, Archivieren, Anonymisieren und Löschen aus `04_mitglieder.sql`, `01_constraints.sql`, `02_rls.sql`, `29_zugang_ausgeschiedene.sql`, `38_verwaltungsprotokoll.sql` und alle weiteren Dateien, die diese Bereiche prüfen. Erwartungen bleiben, soweit die Regel bleibt.

**Neu, Pflicht für die Abnahme:**

1. **Antrag mit Familie:** ein Elternteil (wird nicht Mitglied) und zwei Kinder. Nach der Annahme beider Kinder gibt es drei Personen, zwei Mitgliedschaften, zwei Vertretungen, und beide Mitgliedschaften haben den Elternteil als Zahler. `einladen` nennt nur den Elternteil.
2. **Annahme einzeln:** ein Kind angenommen, eines abgelehnt; der Antrag ist danach nicht mehr offen. Der Elternteil entsteht genau einmal.
3. **Bestehende Person:** Der Antragsteller hat schon eine Person mit der bestätigten Adresse; sie wird verknüpft und nicht überschrieben.
4. **Regeln des Formulars:** minderjähriger Antragsteller, zwei Antragsteller, Erwachsener ohne E-Mail-Adresse, doppelte Adresse, zu viele Personen, unbekannter Schlüssel werden abgewiesen.
5. **Missbrauch:** die Grenzen 10 je Adresse des Rechners, 20 insgesamt, 10 Minuten, 5 Mails, 24 Stunden; unbestätigte Anträge sieht die Verwaltung nicht und kann sie nicht annehmen.
6. **Aus dem Konto:** Elternteil meldet ein weiteres Kind an; eine fremde bestehende Person wird abgewiesen; Wiedereintritt erzeugt eine zweite Mitgliedschaft an derselben Person.
7. **Onboarding:** Elternteil schließt für sich und für das Kind ab; das Kind kann es nicht selbst; ohne Pflichtschritt scheitert der Abschluss mit den Schlüsseln im `detail`; `erteilt_von` der Zustimmungen des Kindes ist der Elternteil.
8. **`gilt_fuer`:** Ein Elternteil ohne Mitgliedschaft braucht nur den Datenschutz.
9. **Kind-Zugang:** nur der Vertreter bereitet vor und pausiert; ein pausiertes Kind handelt nicht selbst, bleibt aber Mitglied.
10. **18. Geburtstag:** Nachricht 28 Tage vorher genau einmal; am Geburtstag ist die Pause weg, das Onboarding offen, und fremde Zustimmungen zählen nicht mehr.
11. **Kündigung:** setzt das Ende auf den 31.12.; zurücknehmen geht vor der Bestätigung und danach nicht mehr; ein Kind kündigt nicht selbst, der Elternteil schon.
12. **Austritt:** am letzten Tag noch Mitglied mit Rollen; nach dem Lauf am Folgetag ohne Rollen, mit Zugang zu den eigenen Daten; die Vertretung der Kinder besteht weiter.
13. **Konto löschen:** jedes der vier Hindernisse; nach dem Löschen sind alle genannten Felder leer, die Anmeldung ist weg, die Mitgliedschaft mit Nummer besteht, das Protokoll enthält keinen Namen mehr.
14. **Merkmale:** Ein Kind setzt eine Einwilligung nicht selbst, der Elternteil schon, und `gesetzt_von` ist der Elternteil.

## 9. Auftrag für Paket 2

1. Branch `feature/umbau-02-antrag-onboarding` von `origin/umbau`.
2. **Migrationen,** jeweils neu, nichts Bestehendes ändern:
   - `20270101000500_rechtstexte_merkmale_notizen.sql` (2.1 bis 2.4, Abschnitt 3)
   - `20270101000600_antrag.sql` (2.5, 2.6, Abschnitt 4)
   - `20270101000700_onboarding.sql` (Abschnitt 5 und 6)
   - `20270101000800_lebenslauf.sql` (2.7, Abschnitt 7)
3. **Seed** ergänzen: drei Rechtstexte, die vier Merkmale, ein bestätigter offener Antrag mit Elternteil und Kind, ein unbestätigter Antrag, eine Person mit offenem Onboarding, eine gekündigte Mitgliedschaft.
4. **Tests** nach Abschnitt 8.
5. **`docs/umbau/funktionen.md`:** Paket 2 füllen.
6. `pnpm db:reset && pnpm db:test` grün, dann PR nach `umbau` nach der Vorlage, mit dem Gestrichenen aus `alt/` und jeder Abweichung.

**Nicht anfassen:** wie in Teil 1. **Unklares:** als Frage in den PR, nicht raten.

## 10. Abnahme

- Alle 14 Pflichtpunkte aus Abschnitt 8 sind als Tests vorhanden.
- Keine Tabelle ohne RLS, keine Funktion ohne `search_path`, kein Schreibrecht für `authenticated`.
- Die drei Erweiterungsstellen (`onboarding_schritte`, `austritt_vollziehen`, `konto_loeschen_hindernisse`) sind je eine Funktion und im Kopfkommentar als solche benannt.
- In `docs/umbau/funktionen.md` ist jede Funktion des Pakets erledigt.
- Kein englischer Bezeichner in den neuen Migrationen, außer den in der Benennung erlaubten.

## 11. Entscheidungen von Lucas (08.12.2026)

| Frage | Entscheidung |
|---|---|
| Kündigungsfrist | keine Frist in der App; wer am 31.12. kündigt, tritt zum 31.12. aus |
| Rechtstexte für Eltern ohne Mitgliedschaft | für sich nur der Datenschutz; Satzung und Beitragsordnung stimmt der Elternteil für das Kind zu |
| Mit 18 | bis zur eigenen Zustimmung zu den Rechtstexten kein Buchen; die Nachricht vier Wochen vorher kündigt es an |
| Zweiter Erwachsener im Antrag | bestätigt seine Adresse nicht selbst und bekommt nach der Annahme eine eigene Einladung |
| Protokoll beim Löschen | Einträge über die Person bleiben mit Zeit und Aktion, der Inhalt wird geleert |
| Erinnerung an ungenutzte Konten | nach 12 Monaten, einstellbar |

### Nachträge zu PR #216 (08.12.2026)

| Frage | Entscheidung |
|---|---|
| Name in `antrag_neu` | keiner: „Ein neuer Mitgliedsantrag ist eingegangen.“ |
| Aufbewahrung von Anträgen | monatlicher Lauf löscht Spam 30 Tage nach `spam_am` und Anträge, deren Personen alle abgelehnt sind, 12 Monate nach der letzten Entscheidung, samt Protokollzeilen; einstellbar (`antrag.spam_tage`, `antrag.abgelehnt_monate`); Anträge mit einer angenommenen Person bleiben |
| Adresse im Kopf beim Löschen | Platzhalter `geloescht-<id>@tcm.invalid`, der Antrag bleibt |
| Gesperrte und „Konto löschen“ | löschen nicht selbst, das tut die Verwaltung |
| Unbestätigter Formularantrag mit derselben Adresse | `antrag_aus_konto` geht vor und löscht ihn; ein bestätigter offener Antrag blockiert weiter |
| Minderjährig am Beginn oder bei der Annahme | es zählt der Tag der Annahme (4.4, Schritt 4) |
| Rollen bei anschließender Mitgliedschaft | erlöschen trotzdem (7.3) |
