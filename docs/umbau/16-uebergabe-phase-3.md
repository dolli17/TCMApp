# Umbau, Teil 16: Übergabe an Phase 3

Stand: 10.12.2026, nach Paket 5 (`15-abschluss-phase-2.md`). Aus diesem Dokument arbeiten die Sitzungen der Phase 3: Web, iOS und Android ziehen auf das neue Datenmodell nach. Die Datenbank und der Kern (`packages/core`) sind fertig; Phase 3 ändert keine Migration und keine Regel des Kerns, außer ein Bereich stößt auf einen Fehler darin (dann eigenes Ticket, eigener PR).

Quellen: `docs/umbau/funktionen.md` (Spalte „Neu“), die Migrationen (Vermerke „bisher …“), `pnpm --filter @tcm/web typecheck` auf dem Stand dieses Branches, der Agent `gleichstand` für die Apps und die PRs #230, #232, #233, #235, #236, #238 der Phase 2.

## 1. Zuordnung alt → neu

### 1.1 RPCs

Alle RPCs, die Web oder Apps heute aufrufen. „Genannt in“: Web mit der Zahl der Aufrufe, Apps, wenn iOS oder Android sie ruft. Jeder neue Name ist gegen `packages/core/src/database.types.ts` geprüft und existiert (`arbeitsdienst_regeln` ist eine Tabelle, `pflichtstunden_erstes_jahr` ein Feld). Parameter und Rückgaben stehen in `database.types.ts`, für die Apps auch in `docs/native/app-api.json`.

| Alt | Genannt in | Neu |
|---|---|---|
| `add_bank_account` | Web (1) | `mandat_erteilen` (Konto), `mandat_erfassen` (Verwaltung); eine Bankverbindung entsteht nur mit einem Mandat |
| `add_member_note` | Web (1) | `notiz_anlegen` |
| `application_form_options` | Web (1) | `antrag_optionen` (Paket 3) |
| `archive_member` | Web (1) | `mitgliedschaft_beenden` (Paket 2; was am Austritt hängt, ergänzen die Pakete 3, 5, 7 in `private.austritt_vollziehen`) |
| `billing_period_overview` | Web (1) | `getraenkemonate` (aus Paket 4 hierher verschoben; Forderungen über `entnahmen.forderung_id`, auch offene Monate) |
| `booking_settings` | Web (4), Apps | `public.buchungsregeln` (auch für die Theke) |
| `booking_types_aktiv` | Apps | `public.belegungsarten_aktiv` |
| `cancel_booking` | Web (3), Apps | `public.buchung_stornieren` (nur Buchungen) und `public.sperrung_aufheben` (Sperrungen) |
| `cancel_series_occurrence` | Web (1), Apps | `public.serientermin_absagen` |
| `charge_overview` | Web (2) | `forderungen_uebersicht` |
| `close_and_charge_billing_period` | Web (1) | entfällt (aus Paket 4 hierher verschoben; `private.getraenke_abrechnen` über `private.monatslauf_vorab`, von Hand `monatslauf_jetzt`) |
| `complete_debit_batch` | Web (1) | entfällt (der Einzug schließt sich selbst ab: `private.lastschrift_schalten`, `private.lastschriften_einziehen`) |
| `complete_onboarding` | Web (1), Apps | `onboarding_abschliessen` |
| `confirm_membership_application` | Web (1) | `antrag_bestaetigen` |
| `court_overview` | Web (2), Apps | `public.plaetze_uebersicht` |
| `courts_aktiv` | Apps | `public.plaetze_aktiv` |
| `create_blocking` | Web (2), Apps | `public.sperrung_anlegen` |
| `create_booking` | Web (1), Apps | `public.buchung_anlegen` |
| `create_manual_charge` | Web (1) | `forderung_anlegen` |
| `create_my_sepa_mandate` | Web (1), Apps | `mandat_erteilen` |
| `create_sepa_mandate` | Web (1) | `mandat_erfassen` |
| `create_series` | Web (1), Apps | `public.serie_anlegen` |
| `day_schedule` | Web (6), Apps | `public.tagesplan` |
| `deactivate_bank_account` | Web (1) | entfällt (ein neues Mandat setzt die alte Bankverbindung inaktiv; `mandat_widerrufen`) |
| `debit_batch_items` | Web (1) | `einzug` |
| `debit_batch_kinds` | Web (1) | entfällt (Arten als Parameter von `einzug_vorschau` und `einzug_vorbereiten`) |
| `debit_batch_overview` | Web (2) | `einzuege_uebersicht` |
| `debit_batch_payload` | Web (1) | `einzug_datei_daten` |
| `decline_membership_application` | Web (1) | `antragsperson_ablehnen` |
| `delete_member_attribute_type` | Web (1) | `merkmalsart_loeschen` |
| `delete_member_note` | Web (1) | `notiz_loeschen` |
| `delete_team` | Web (1) | entfällt (Mannschaften) |
| `delete_work_duty` | Web (1) | `arbeitsstunden_loeschen` |
| `drink_item_overview` | Web (1) | `getraenke_uebersicht` |
| `drink_menu` | Web (2), Apps | `getraenkekarte` |
| `drink_void_window_minutes` | Apps | entfällt (`stornierbar_bis` je Zeile in `meine_entnahmen`; Einstellung `getraenke.storno_minuten` über `private.getraenke_storno_minuten`) |
| `einzug_gruppen` | Web (3) | entfällt (die Auswahl nach Gruppen entfällt, Abschnitt 13) |
| `einzug_loeschen` | Web (1) | `einzug_abbrechen` (ein Einzug wird nie gelöscht) |
| `einzug_mitglied_entfernen` | Web (1) | `lastschrift_verwerfen` |
| `einzug_vorbereiten` | Web (1) | `einzug_vorbereiten` (Tag und Arten statt Gruppen) |
| `einzug_vorschau` | Web (1) | `einzug_vorschau` |
| `end_membership` | Web (1) | `mitgliedschaft_beenden` (Paket 2) |
| `end_series` | Web (1), Apps | `public.serie_beenden` |
| `event_abmelden` | Web (1), Apps | `veranstaltung_abmelden` |
| `event_absagen` | Web (1) | `veranstaltung_absagen` (Gebühren über `private.veranstaltung_gebuehren_absagen`) (aus Paket 4 hierher verschoben) |
| `event_admin_abmelden` | Web (1) | `anmeldung_abmelden` |
| `event_admin_aendern` | Web (1) | `anmeldung_setzen` |
| `event_admin_anmelden` | Web (1) | `anmeldung_anlegen` |
| `event_anmelden` | Web (1), Apps | `veranstaltung_anmelden` |
| `event_anmeldung_aendern` | Web (1), Apps | `anmeldung_aendern` |
| `event_anwesenheit_setzen` | Web (1) | entfällt (`arbeitseinsatz_bestaetigen`, `arbeitseinsatz_bestaetigung_zuruecknehmen`) |
| `event_loeschen` | Web (1) | `veranstaltung_loeschen` |
| `event_mein_wartelistenplatz` | Web (1), Apps | `mein_wartelistenplatz` |
| `event_mitglieder_benachrichtigen` | Web (1) | `veranstaltung_ankuendigen` (Empfänger über `private.veranstaltung_rundnachricht`) |
| `event_speichern` | Web (1) | `veranstaltung_speichern` |
| `event_stunden_gutschreiben` | Web (1) | entfällt (`arbeitseinsatz_bestaetigen`, `arbeitseinsatz_nachtragen`) |
| `event_teilnehmer` | Web (2) | `veranstaltung_teilnehmer` (aus Paket 4 hierher verschoben) |
| `event_veroeffentlichen` | Web (1) | `veranstaltung_veroeffentlichen` |
| `event_verwaltung` | Web (4) | `veranstaltungen_uebersicht` (aus Paket 4 hierher verschoben) |
| `events_fuer_mitglied` | Web (4), Apps | `veranstaltungen_fuer_mich` (aus Paket 4 hierher verschoben) |
| `fee_run_execute` | Web (1) | `beitraege_nachziehen_jetzt` (der Lauf selbst ist `private.beitraege_nachziehen`, täglich über pg_cron) |
| `fee_run_preview` | Web (1) | `beitraege_vorschau` (führt den Lauf aus und rollt ihn zurück; „ohne Mandat“ ergänzt Paket 4) |
| `fee_type_overview` | Web (2) | `beitragsarten_uebersicht` (mit den Pflichtstunden: geltende und nächste Regel aus `arbeitsdienst_regeln`, ergänzt in Paket 7; gepflegt über `arbeitsdienst_regel_speichern` und `arbeitsdienst_regel_entfernen`) |
| `ich` | Apps | `ich` |
| `join_booking` | Web (1), Apps | `public.buchung_mitspielen` |
| `konto_loeschung_beantragen` | Apps | `konto_loeschen` (kein Antrag mehr, die Person löscht selbst) |
| `leave_booking` | Web (1), Apps | `public.buchung_austragen` |
| `mannschaft_austragen` | Web (1), Apps | entfällt (Mannschaften) |
| `mannschaft_einladen` | Web (1), Apps | entfällt (Mannschaften) |
| `mannschaft_einladung_beantworten` | Web (1), Apps | entfällt (Mannschaften) |
| `mannschaft_einladung_zurueckziehen` | Web (1), Apps | entfällt (Mannschaften) |
| `mannschaft_kandidaten` | Web (1), Apps | entfällt (Mannschaften) |
| `mark_application_spam` | Web (1) | `antrag_als_spam` |
| `mark_debit_batch_generated` | Web (1) | `einzug_datei_vermerken` |
| `mark_debit_batch_submitted` | Web (1) | `einzug_eingereicht` |
| `mark_notifications_read` | Web (1), Apps | `benachrichtigungen_gelesen` |
| `mein_mandat` | Apps | `mein_mandat` |
| `mein_profil` | Apps | `mein_profil` (ohne die Mannschaftsfelder, für die betroffene Person) |
| `mein_zugang` | Web (1), Apps | `ich` |
| `meine_mannschaft` | Web (5), Apps | entfällt (Mannschaften) |
| `meine_mannschaft_einladungen` | Web (4), Apps | entfällt (Mannschaften) |
| `member_attributes` | Web (2), Apps | `meine_merkmale`, `merkmale_verwaltung` |
| `member_delete_impact` | Web (1) | `konto_loeschen_pruefen` (Paket 2; Belege verhindern das Löschen nicht mehr, sie bleiben ohne Personenbezug; offene Forderungen ergänzt Paket 4 in `private.konto_loeschen_hindernisse`) |
| `member_directory` | Web (4), Apps | `verzeichnis` |
| `member_fee_overview` | Web (1) | `beitragszuordnungen` |
| `member_finances` | Web (2) | `person_finanzen` |
| `member_login_state` | Web (2) | `anmeldung_stand` |
| `member_overview` | Web (1) | `personen_uebersicht` |
| `membership_application_confirmation_state` | Web (1) | `antrag_bestaetigung_stand` |
| `move_booking` | Web (1), Apps | Paket 5: `public.buchung_umsetzen` |
| `my_booking_quota` | Web (2), Apps | `public.mein_kontingent` |
| `my_bookings` | Web (3), Apps | `public.meine_buchungen` |
| `my_charges` | Web (2), Apps | `meine_forderungen`, `meine_lastschriften` |
| `my_drink_purchases` | Web (3), Apps | `meine_entnahmen` |
| `my_drink_summary` | Web (1) | `meine_getraenke_summe` |
| `my_notifications` | Web (1), Apps | `meine_benachrichtigungen` |
| `my_onboarding` | Web (4), Apps | `mein_onboarding` (Paket 2; `mandat_vorschau` ergänzt Paket 4) |
| `my_unread_notification_count` | Web (1), Apps | `meine_ungelesenen` |
| `my_work_duty` | Web (2), Apps | `mein_arbeitsdienst` |
| `my_work_duty_entries` | Web (1), Apps | `meine_arbeitsstunden` |
| `naechster_einzugstag` | Web (1) | `naechster_einzugstag` (immer ein Bankarbeitstag) |
| `onboarding_accept_documents` | Web (1), Apps | `rechtstexte_zustimmen` |
| `onboarding_save_guardian` | Web (1), Apps | entfällt (die Erziehungsberechtigten sind die Vertretung) |
| `onboarding_save_notfallkontakt` | Web (1), Apps | entfällt (Teil von `person_aendern`) |
| `onboarding_save_stammdaten` | Web (1), Apps | `onboarding_stammdaten_speichern` |
| `open_matches` | Web (2), Apps | `public.offene_spiele` |
| `preview_series` | Web (1), Apps | `public.serie_vorschau` |
| `push_token_aktiv` | Apps | `push_geraet_aktiv` |
| `reactivate_member` | Web (1) | entfällt (kein Stand „archiviert“ mehr; eine Sperre hebt `person_sperren` auf) |
| `reactivate_membership` | Web (1) | `antragsperson_annehmen` (Wiedereintritt über `antrag_aus_konto`) |
| `record_debit_return` | Web (1) | `rueckgabe_erfassen`; Klärung auflösen: `rueckgabe_aufloesen` |
| `record_drink_purchase` | Web (1), Apps | `entnahme_buchen` |
| `record_drink_purchase_for` | Web (1) | `entnahme_buchen_fuer` (Theke und volle Rechte) |
| `record_work_duty` | Web (1) | `arbeitsstunden_eintragen` |
| `register_push_token` | Apps | `push_geraet_anmelden` |
| `remove_drink_price` | Web (1) | `getraenkepreis_entfernen` |
| `remove_member_attribute` | Web (3), Apps | `merkmal_entfernen`, `merkmal_entfernen_verwaltung` |
| `remove_member_fee` | Web (2) | `beitragszuordnung_entfernen` (nur künftige Zuordnungen) |
| `remove_push_token` | Apps | `push_geraet_abmelden` |
| `reorder_courts` | Web (1) | `public.plaetze_sortieren` |
| `reorder_drink_items` | Web (1) | `getraenke_sortieren` |
| `revoke_sepa_mandate` | Web (1) | `mandat_widerrufen` |
| `save_my_notfallkontakt` | Apps | `person_aendern` |
| `save_my_profile` | Apps | `person_aendern` |
| `save_my_tennis` | Web (2), Apps | `person_aendern` |
| `series_overview` | Web (2), Apps | `public.serien_uebersicht` |
| `set_court_active` | Web (1) | `public.platz_aktiv_setzen` |
| `set_drink_item_active` | Web (1) | `getraenk_aktiv_setzen` |
| `set_drink_price` | Web (1) | `getraenkepreis_setzen` |
| `set_fee_price` | Web (1) | `beitragspreis_setzen` |
| `set_fee_type_active` | Web (1) | `beitragsart_aktiv_setzen` |
| `set_member_attribute` | Web (3), Apps | `merkmal_setzen`, `merkmal_setzen_verwaltung` |
| `set_member_attribute_options` | Web (1) | `merkmalsoptionen_setzen` |
| `set_member_fee` | Web (2) | `beitragsart_zuordnen` (erste Zuordnung, Wechsel zum 01.01., Korrektur), `beitragszuordnung_aendern` (Hinweis) |
| `set_member_role` | Web (1) | `rolle_setzen` |
| `set_member_team` | Web (3) | entfällt (Mannschaften) |
| `set_partner_wanted` | Web (1), Apps | `public.buchung_suche_setzen` |
| `set_setting` | Web (1) | `einstellungen_setzen` (mehrere auf einmal, alles oder nichts, mit Grenzen) |
| `set_team_phone_visible` | Web (1), Apps | entfällt (Mannschaften) |
| `settle_charge_manually` | Web (1) | `zahlung_erfassen` |
| `settle_charges_manually` | Web (1) | `zahlungen_erfassen` |
| `team_overview` | Web (1) | entfällt (Mannschaften) |
| `team_roster` | Web (1) | entfällt (Mannschaften) |
| `update_blocking` | Web (1), Apps | `public.sperrung_aendern` |
| `update_booking_players` | Web (1), Apps | `public.buchung_mitspieler_setzen` |
| `update_member` | Web (2) | `person_aendern_verwaltung` |
| `update_membership` | Web (1) | `mitgliedschaft_aendern` |
| `update_series` | Web (1), Apps | `public.serie_aendern` |
| `upsert_booking_type` | Web (1) | `public.belegungsart_speichern` |
| `upsert_court` | Web (1) | `public.platz_speichern` |
| `upsert_drink_item` | Web (1) | `getraenk_speichern` |
| `upsert_fee_type` | Web (1) | `beitragsart_speichern` |
| `upsert_member_attribute_type` | Web (1) | `merkmalsart_speichern` |
| `upsert_team` | Web (1) | entfällt (Mannschaften) |
| `upsert_work_duty_rule` | Web (1) | `arbeitsdienst_regel_speichern` (dazu `pflichtstunden_erstes_jahr`) |
| `void_drink_purchase` | Web (1), Apps | `entnahme_stornieren` |
| `waive_charge` | Web (1) | `forderung_erlassen`; Storno getrennt: `forderung_stornieren` |
| `waive_charges` | Web (1) | `forderungen_erlassen` |
| `work_duty_overview` | Web (2) | `arbeitsdienst_uebersicht` |
| `work_duty_settle_year` | Web (1) | `arbeitsdienst_abrechnen` (aus Paket 4 hierher verschoben) |

### 1.2 Tabellen

Clients schreiben in keine Tabelle mehr (`authenticated` hat nur `select` auf freigegebene Spalten). Wo das Web heute direkt liest, nimmt es künftig die RPC des Bereichs; die Tabelle nur, wenn es keine gibt.

| Alt | Web | Neu |
|---|---|---|
| `members` | 18 | `personen` (lesen über `ich`, `mein_profil`, `person_akte`, `personen_uebersicht`, `verzeichnis`) |
| `settings` | 11 | `einstellungen` (lesen über `buchungsregeln` und die Seiten der Einstellungen, schreiben über `einstellungen_setzen`) |
| `booking_types` | 7 | `belegungsarten` (`belegungsarten_aktiv`) |
| `courts` | 7 | `plaetze` (`plaetze_aktiv`, `plaetze_uebersicht`) |
| `charges` | 5 | `forderungen` (`meine_forderungen`, `forderungen_uebersicht`, `forderung_akte`) |
| `member_roles` | 5 | `rollen` (`ich`, `rolle_setzen`) |
| `membership_applications` | 5 | `mitgliedsantraege`, `antragspersonen` (`antraege_uebersicht`, `antrag_akte`) |
| `sepa_mandates` | 5 | `mandate` (`mein_mandat`, `person_finanzen`) |
| `memberships` | 4 | `mitgliedschaften` (`mein_profil`, `person_akte`) |
| `debit_batches` | 4 | `einzuege` (`einzuege_uebersicht`, `einzug`) |
| `change_log` | 3 | `protokoll` |
| `teams` | 3 | entfällt (Mannschaften) |
| `billing_periods` | 2 | `abrechnungsmonate` (`getraenkemonate`) |
| `bookings` | 2 | `belegungen` (`tagesplan`) |
| `drink_purchases` | 2 | `entnahmen` (`meine_entnahmen`) |
| `events` | 2 | `veranstaltungen` (`veranstaltungen_fuer_mich`, `veranstaltungen_uebersicht`) |
| `member_fees` | 2 | `beitragszuordnungen` (`beitragszuordnungen`) |
| `work_duty_entries` | 2 | `arbeitsstunden` (`meine_arbeitsstunden`, `arbeitsdienst_uebersicht`) |
| `booking_players` | 1 | `mitspieler` (in `tagesplan`, `meine_buchungen`) |
| `debit_items` | 1 | `lastschrift_posten` (in `einzug`) |
| `event_registrations` | 1 | `anmeldungen` (`veranstaltung_teilnehmer`) |
| `fee_types` | 1 | `beitragsarten` (`beitragsarten_uebersicht`) |
| `legal_documents` | 1 | `rechtstexte` |
| `member_attribute_types`, `member_attribute_options`, `member_attribute_values` | je 1 | `merkmalsarten`, `merkmalsoptionen`, `merkmale` (`meine_merkmale`, `merkmale_verwaltung`) |
| `member_note_entries` | 1 | `notizen` (`notizen`, `notiz_anlegen`) |

`supabase.storage.from("sepa")` (Bankdateien) ist ein Bucket, keine Tabelle, und bleibt.

### 1.3 Spalten

Die Felder heißen wie in der Datenbank (Regel der Phase 2). Die Tabelle nennt die alten Feldnamen, die der Typecheck des Webs als fehlend meldet (TS2339, mit Zahl), und den neuen Namen; jeder neue Name ist als Spalte in `database.types.ts` nachgewiesen. Sie ist nicht vollständig: Namen mit weniger als vier Fundstellen und Namen, die nur in den Apps stehen, fehlen. Für alles Weitere gilt der Typ der RPC in `database.types.ts` bzw. der Leser des Kerns (`xLesen`, Beispiel unter `packages/core/src/beispiele/`).

| Alt | Web | Neu |
|---|---|---|
| `status` | 93 | `stand` (Forderung, Einzug, Veranstaltung, Anmeldung) |
| `first_name`, `last_name` | 46, 44 | `vorname`, `nachname` |
| `key`, `value` | 35, 24 | `schluessel`, `wert` (Einstellungen) |
| `title` | 26 | `titel` |
| `kind` | 25 | `art`; bei Belegungen `sorte` (`buchung`, `sperrung`) |
| `member_id` | 20 | `person_id` |
| `teams`, `team_id`, `is_team_captain` | 18, 8, 14 | entfällt (Mannschaften) |
| `due_date` | 18 | `faellig_ab` (Forderungen) |
| `starts_at`, `ends_at` | 17, 9 | `beginn`, `ende` |
| `changed_by`, `changed_at` | 16, 10 | `gehandelt_von`, `geaendert_am` (Protokoll) |
| `table_name`, `action`, `diff` | 12, 12, 10 | `tabelle`, `aktion`, `aenderung` (Protokoll) |
| `work_hours` | 14 | `stunden` |
| `amount_cents` | 14 | `betrag_cent` |
| `max_participants`, `fee_cents`, `registration_enabled` | 13, 13, 11 | `plaetze`, `gebuehr_cent`, `mit_anmeldung` |
| `mein_status` | 9 | `mein_stand` |
| `started_on`, `ended_on` | 12, 12 | `beginn`, `ende` (Mitgliedschaft) |
| `emergency_contact_name`, `emergency_contact_relation` | 12, 8 | `notfall_name`, `notfall_beziehung`; `emergency_contact_phone` → `notfall_telefon` |
| `birthday` | 12 | `geburtsdatum` |
| `street`, `postcode`, `city`, `phone`, `mobile` | je 7 | `strasse`, `plz`, `ort`, `telefon`, `mobil` |
| `bank_accounts` | 12 | `bankverbindungen` (in `mein_mandat`, `person_finanzen`) |
| `description` | 11 | `beschreibung` |
| `created_at` | 11 | `angelegt_am` |
| `total_cents`, `unit_price_cents`, `quantity` | 10, 4, 8 | `summe_cent`, `einzelpreis_cent`, `menge` (Entnahmen) |
| `number` | 10 | `nummer` |
| `fee_types` | 10 | `beitragsarten` |
| `booking_id` | 7 | `belegung_id` |
| `tennis_lk` | 6 | `lk` |
| `role` | 6 | `rolle` |
| `playing_right`, `playing_right_since` | 6, 6 | `spielrecht`, `spielrecht_seit` |
| `onboarding_completed_at` | 6 | `onboarding_abgeschlossen_am` |
| `duration_minutes` | 6 | `dauer_minuten` |
| `attribute_type_id` | 6 | `merkmalsart_id` |
| `storage_path` | 6 | `datei_pfad` (Einzüge) |
| `is_trainer` | 7 | entfällt als Spalte; Trainer ist eine Beitragsart (`trainer`) |
| `location` | 4 | `ort` (Veranstaltung) |
| `event_id` | – | `veranstaltung_id` |

## 2. Web

`pnpm --filter @tcm/web typecheck` meldet auf diesem Stand **1409 Fehler in 101 Dateien** (davon 682 × TS2339 „Property does not exist“, 339 × TS2345, 98 × TS2769). Je Bereich die Dateien mit ihrer Zahl und die RPCs, die der Bereich künftig ruft (abgeleitet aus seinen heutigen Aufrufen). Die gekürzte Ausgabe steht im Anhang.

#### Anmeldung und Onboarding

75 Fehler in 10 Dateien.

| Datei | Fehler |
|---|---|
| `src/components/OnboardingAssistent.tsx` | 26 |
| `src/app/onboarding/aktionen.ts` | 15 |
| `src/app/onboarding/page.tsx` | 8 |
| `src/app/layout.tsx` | 6 |
| `src/components/Rechtstext.tsx` | 6 |
| `src/lib/supabase/server.ts` | 6 |
| `src/middleware.ts` | 4 |
| `src/app/antrag/page.tsx` | 2 |
| `src/app/antrag/aktionen.ts` | 1 |
| `src/app/antrag/bestaetigen/page.tsx` | 1 |

Künftig gerufen: `antrag_bestaetigen`, `antrag_bestaetigung_stand`, `antrag_optionen`, `ich`, `mandat_erteilen`, `mandat_vorschau`, `mein_onboarding`, `meine_ungelesenen`, `merkmal_entfernen`, `merkmal_entfernen_verwaltung`, `merkmal_setzen`, `merkmal_setzen_verwaltung`, `onboarding_abschliessen`, `onboarding_stammdaten_speichern`, `person_aendern`, `rechtstexte_zustimmen`

#### Startseite

44 Fehler in 1 Datei.

| Datei | Fehler |
|---|---|
| `src/app/page.tsx` | 44 |

Künftig gerufen: `buchungsregeln`, `meine_buchungen`, `meine_getraenke_summe`, `offene_spiele`, `tagesplan`, `veranstaltungen_fuer_mich`

#### Plätze

70 Fehler in 6 Dateien.

| Datei | Fehler |
|---|---|
| `src/app/plan/page.tsx` | 22 |
| `src/app/plan/aktionen.ts` | 15 |
| `src/app/plan/spiele/page.tsx` | 15 |
| `src/components/Belegungsplan.tsx` | 10 |
| `src/components/BuchungsFenster.tsx` | 7 |
| `src/components/OffeneSpiele.tsx` | 1 |

Künftig gerufen: `buchung_anlegen`, `buchung_austragen`, `buchung_mitspielen`, `buchung_mitspieler_setzen`, `buchung_stornieren`, `buchung_suche_setzen`, `buchung_umsetzen`, `buchungsregeln`, `mein_kontingent`, `meine_buchungen`, `offene_spiele`, `serientermin_absagen`, `sperrung_aendern`, `sperrung_anlegen`, `sperrung_aufheben`, `tagesplan`, `verzeichnis`

#### Verein: Getränke, Veranstaltungen, Arbeitsdienst

142 Fehler in 11 Dateien.

| Datei | Fehler |
|---|---|
| `src/app/verein/veranstaltungen/[id]/page.tsx` | 46 |
| `src/app/verein/arbeitsdienst/page.tsx` | 35 |
| `src/components/EventAnmeldung.tsx` | 13 |
| `src/components/EventZeile.tsx` | 12 |
| `src/app/verein/getraenke/page.tsx` | 10 |
| `src/components/EventKarte.tsx` | 7 |
| `src/app/verein/veranstaltungen/page.tsx` | 6 |
| `src/components/Getraenkekarte.tsx` | 5 |
| `src/app/verein/getraenke/aktionen.ts` | 3 |
| `src/app/verein/veranstaltungen/aktionen.ts` | 3 |
| `src/lib/veranstaltungen.ts` | 2 |

Künftig gerufen: `anmeldung_aendern`, `entnahme_buchen`, `entnahme_buchen_fuer`, `entnahme_stornieren`, `getraenkekarte`, `mein_arbeitsdienst`, `mein_wartelistenplatz`, `meine_arbeitsstunden`, `meine_entnahmen`, `veranstaltung_abmelden`, `veranstaltung_anmelden`, `veranstaltungen_fuer_mich`

#### Konto

174 Fehler in 19 Dateien.

| Datei | Fehler |
|---|---|
| `src/app/konto/page.tsx` | 38 |
| `src/app/konto/abrechnung/page.tsx` | 23 |
| `src/app/konto/aktionen.ts` | 22 |
| `src/app/konto/mannschaft/page.tsx` | 18 |
| `src/app/konto/daten/page.tsx` | 13 |
| `src/app/konto/bank/page.tsx` | 10 |
| `src/app/konto/profil/page.tsx` | 10 |
| `src/app/konto/mannschaft/aktionen.ts` | 7 |
| `src/app/konto/tennis/page.tsx` | 7 |
| `src/app/konto/notfall/page.tsx` | 6 |
| `src/components/KontoReiter.tsx` | 5 |
| `src/app/konto/einwilligungen/page.tsx` | 3 |
| `src/components/KontoloeschungFormular.tsx` | 3 |
| `src/app/merkmale-aktionen.ts` | 2 |
| `src/components/KontoUnterseite.tsx` | 2 |
| `src/components/ZugehoerigkeitKarte.tsx` | 2 |
| `src/app/konto/loeschen/page.tsx` | 1 |
| `src/components/ForderungsListe.tsx` | 1 |
| `src/components/MannschaftKarte.tsx` | 1 |

Künftig gerufen: `konto_loeschen`, `mandat_vorschau`, `mein_arbeitsdienst`, `mein_onboarding`, `meine_entnahmen`, `meine_forderungen`, `meine_lastschriften`, `meine_merkmale`, `merkmal_entfernen`, `merkmal_entfernen_verwaltung`, `merkmal_setzen`, `merkmal_setzen_verwaltung`, `merkmale_verwaltung`, `person_aendern`

#### Nachrichten

11 Fehler in 2 Dateien.

| Datei | Fehler |
|---|---|
| `src/components/Benachrichtigungen.tsx` | 8 |
| `src/app/benachrichtigungen-aktionen.ts` | 3 |

Künftig gerufen: `benachrichtigungen_gelesen`, `meine_benachrichtigungen`

#### Verwaltung Mitglieder und Anträge

446 Fehler in 11 Dateien.

| Datei | Fehler |
|---|---|
| `src/components/MitgliedAkte.tsx` | 144 |
| `src/app/admin/mitglieder/[id]/page.tsx` | 118 |
| `src/app/admin/page.tsx` | 79 |
| `src/app/admin/mitglieder/page.tsx` | 61 |
| `src/app/admin/mitglieder/[id]/aktionen.ts` | 17 |
| `src/app/admin/mitglieder/[id]/finanz-aktionen.ts` | 7 |
| `src/app/admin/mitglieder/mannschaften/page.tsx` | 6 |
| `src/app/admin/mitglieder/mannschaften/aktionen.ts` | 5 |
| `src/app/admin/mitglieder/antraege/page.tsx` | 4 |
| `src/components/MannschaftAktionen.tsx` | 3 |
| `src/app/admin/mitglieder/antraege/aktionen.ts` | 2 |

Künftig gerufen: `anmeldung_stand`, `antrag_als_spam`, `antrag_aus_konto`, `antragsperson_ablehnen`, `antragsperson_annehmen`, `arbeitsdienst_uebersicht`, `beitragsart_zuordnen`, `beitragszuordnung_aendern`, `beitragszuordnung_entfernen`, `beitragszuordnungen`, `einzuege_uebersicht`, `konto_loeschen_pruefen`, `mandat_erfassen`, `mandat_erteilen`, `mandat_widerrufen`, `meine_merkmale`, `merkmale_verwaltung`, `mitgliedschaft_aendern`, `mitgliedschaft_beenden`, `notiz_anlegen`, `notiz_loeschen`, `person_aendern_verwaltung`, `person_finanzen`, `personen_uebersicht`, `rolle_setzen`, `tagesplan`, `veranstaltungen_uebersicht`, `verzeichnis`

#### Verwaltung Finanzen

139 Fehler in 13 Dateien.

| Datei | Fehler |
|---|---|
| `src/app/admin/finanzen/page.tsx` | 30 |
| `src/app/admin/finanzen/einzuege/aktionen.ts` | 23 |
| `src/app/admin/finanzen/einzuege/[id]/page.tsx` | 19 |
| `src/app/admin/finanzen/aktionen.ts` | 13 |
| `src/lib/beitragsarten.ts` | 11 |
| `src/components/EinzugVorbereiten.tsx` | 9 |
| `src/app/admin/finanzen/einzuege/neu/page.tsx` | 8 |
| `src/components/KassenKennzahlen.tsx` | 8 |
| `src/app/admin/finanzen/einzuege/[id]/datei/route.ts` | 5 |
| `src/components/LastschriftLauf.tsx` | 4 |
| `src/components/ForderungAnlegen.tsx` | 3 |
| `src/components/ForderungsTabelle.tsx` | 3 |
| `src/components/LaufListe.tsx` | 3 |

Künftig gerufen: `beitraege_nachziehen_jetzt`, `beitraege_vorschau`, `beitragsart_aktiv_setzen`, `beitragsart_speichern`, `beitragspreis_setzen`, `einzuege_uebersicht`, `einzug`, `einzug_abbrechen`, `einzug_datei_daten`, `einzug_datei_vermerken`, `einzug_eingereicht`, `einzug_vorbereiten`, `einzug_vorschau`, `forderung_anlegen`, `forderung_erlassen`, `forderung_stornieren`, `forderungen_erlassen`, `forderungen_uebersicht`, `lastschrift_verwerfen`, `naechster_einzugstag`, `rueckgabe_aufloesen`, `rueckgabe_erfassen`, `zahlung_erfassen`, `zahlungen_erfassen`

#### Verwaltung Plätze

64 Fehler in 2 Dateien.

| Datei | Fehler |
|---|---|
| `src/app/admin/plaetze/page.tsx` | 47 |
| `src/app/admin/plaetze/aktionen.ts` | 17 |

Künftig gerufen: `belegungsart_speichern`, `buchung_stornieren`, `buchungsregeln`, `plaetze_sortieren`, `plaetze_uebersicht`, `platz_aktiv_setzen`, `platz_speichern`, `serie_aendern`, `serie_anlegen`, `serie_beenden`, `serie_vorschau`, `serien_uebersicht`, `sperrung_anlegen`, `sperrung_aufheben`, `tagesplan`, `verzeichnis`

#### Verwaltung Veranstaltungen

142 Fehler in 9 Dateien.

| Datei | Fehler |
|---|---|
| `src/app/admin/veranstaltungen/[id]/page.tsx` | 46 |
| `src/app/admin/veranstaltungen/aktionen.ts` | 27 |
| `src/components/TeilnehmerVerwaltung.tsx` | 17 |
| `src/app/admin/veranstaltungen/[id]/bearbeiten/page.tsx` | 16 |
| `src/app/admin/arbeitsdienst/page.tsx` | 13 |
| `src/app/admin/veranstaltungen/page.tsx` | 9 |
| `src/app/admin/veranstaltungen/[id]/export/route.ts` | 7 |
| `src/app/admin/arbeitsdienst/aktionen.ts` | 5 |
| `src/components/VeranstaltungsFormular.tsx` | 2 |

Künftig gerufen: `anmeldung_abmelden`, `anmeldung_anlegen`, `anmeldung_setzen`, `arbeitsdienst_abrechnen`, `arbeitsdienst_regel_speichern`, `arbeitsdienst_uebersicht`, `arbeitsstunden_eintragen`, `arbeitsstunden_loeschen`, `veranstaltung_absagen`, `veranstaltung_ankuendigen`, `veranstaltung_loeschen`, `veranstaltung_speichern`, `veranstaltung_teilnehmer`, `veranstaltung_veroeffentlichen`, `veranstaltungen_uebersicht`

#### Einstellungen

92 Fehler in 14 Dateien.

| Datei | Fehler |
|---|---|
| `src/app/admin/einstellungen/protokoll/page.tsx` | 24 |
| `src/app/admin/einstellungen/mitgliederfelder/page.tsx` | 12 |
| `src/app/admin/einstellungen/buchen/page.tsx` | 11 |
| `src/app/admin/einstellungen/lastschrift/page.tsx` | 7 |
| `src/app/admin/getraenke/aktionen.ts` | 6 |
| `src/components/EinstellungsGruppe.tsx` | 6 |
| `src/app/admin/einstellungen/getraenke/page.tsx` | 4 |
| `src/app/admin/einstellungen/rollen/page.tsx` | 4 |
| `src/app/admin/einstellungs-aktionen.ts` | 4 |
| `src/components/EinstellungsSeite.tsx` | 4 |
| `src/app/admin/einstellungen/arbeitsdienst/page.tsx` | 3 |
| `src/app/admin/einstellungen/beitraege/page.tsx` | 3 |
| `src/app/admin/einstellungen/mitgliederfelder/aktionen.ts` | 3 |
| `src/app/admin/getraenke/page.tsx` | 1 |

Künftig gerufen: `beitragsarten_uebersicht`, `einstellungen_setzen`, `getraenk_aktiv_setzen`, `getraenk_speichern`, `getraenke_sortieren`, `getraenke_uebersicht`, `getraenkemonate`, `getraenkepreis_entfernen`, `getraenkepreis_setzen`, `merkmalsart_loeschen`, `merkmalsart_speichern`, `merkmalsoptionen_setzen`, `plaetze_uebersicht`, `tagesplan`

#### Theke

9 Fehler in 2 Dateien.

| Datei | Fehler |
|---|---|
| `src/components/KioskOberflaeche.tsx` | 5 |
| `src/app/kiosk/page.tsx` | 4 |

Künftig gerufen: `getraenkekarte`, `verzeichnis`

#### Ohne Bereich

1 Fehler in 1 Datei.

| Datei | Fehler |
|---|---|
| `src/app/datenschutz/page.tsx` | 1 |

Künftig gerufen: –

## 3. Der Kopf `x-tcm-person`

Ein Elternteil handelt für ein Kind, indem jeder Aufruf den Kopf `x-tcm-person: <uuid>` trägt. Das Web braucht dafür:

- **Den Umschalter:** `ich()` liefert in `personen` die eigene Person (`art` `selbst`), die vertretenen (`vertretung`) und die, für die man zahlt (`zahler`). Die Auswahl merkt sich das Web (Cookie), die Logik steht in `packages/core/src/ich.ts`: `handelbarePersonen`, `gewaehltePerson`, `umschalterText` (Golden File `umschalter.json`).
- **Den Client:** `createServerSupabase(kopfzeilen)` in `apps/web/src/lib/supabase/server.ts` nimmt schon Kopfzeilen an. Seiten und Aktionen, die für die gewählte Person handeln, geben `handelnKopf(ich, personId)` mit; `mein_beitrag` und `meine_forderungen` nehmen `abrechnungKopf(ich, personId)` (auch Zahler-Personen). `ich()` selbst läuft immer ohne Kopf.
- **Den Rückfall:** Lehnt die Datenbank den Kopf ab (`istHandelnAbgelehnt` in `errors.ts`, Satz „Für diese Person darfst du nicht handeln.“), setzt das Web den Umschalter auf die eigene Person zurück und lädt neu.

Den Kopf lesen (`private.betroffene_person`, `private.abrechnung_fuer`):

`anmeldung_aendern`, `buchung_anlegen`, `buchung_austragen`, `buchung_mitspielen`, `buchung_mitspieler_setzen`, `buchung_stornieren`, `buchung_suche_setzen`, `entnahme_buchen`, `entnahme_stornieren`, `kind_zugang_pausieren`, `kind_zugang_vorbereiten`, `konto_loeschen`, `konto_loeschen_pruefen`, `kuendigen`, `kuendigung_zuruecknehmen`, `mein_arbeitsdienst`, `mein_beitrag`, `mein_kontingent`, `mein_onboarding`, `mein_profil`, `mein_wartelistenplatz`, `meine_arbeitsstunden`, `meine_buchungen`, `meine_entnahmen`, `meine_forderungen`, `meine_getraenke_summe`, `meine_merkmale`, `meine_zustimmungen`, `merkmal_entfernen`, `merkmal_setzen`, `offene_spiele`, `onboarding_abschliessen`, `onboarding_stammdaten_speichern`, `person_aendern`, `rechtstexte_zustimmen`, `tagesplan`, `veranstaltung_abmelden`, `veranstaltung_anmelden`, `veranstaltungen_fuer_mich`.

`buchung_umsetzen` (Platzrechte) liest den Kopf nur für den Wortlaut einer Meldung („Du spielst …“) und braucht ihn nicht.

Ausdrücklich **ohne** Kopf: `mandat_erteilen` und `zahlen_beenden` (lehnen ihn ab), alle Aufrufe der Verwaltung (sie nennen die Person als Parameter), `kind_zugang_vorbereiten` und `kind_zugang_pausieren` verlangen dagegen den Kopf eines Kindes. Die Edge Function `member-login` (`kind_einladen`) bekommt die Person im Körper, nicht im Kopf.

## 4. iOS und Android

Die Apps sind gegenüber `main` unverändert und sprechen noch das alte Schema. Was nachzuziehen ist (erhoben mit dem Agenten `gleichstand`):

### 4.1 Golden Files

Gegenüber `main`: 7 neu, 33 geändert, keine entfallen; 15 unverändert (`basketAfterBatch`, `basketReminder`, `berlinTime`, `bookingActions`, `changeBasket`, `drinkBatchReport`, `eventPersonenText`, `formatCents`, `minutesOf`, `minutesToTime`, `missingPlayers`, `otherPlayersLabel`, `sichererWeiterPfad`, `startInGap`, `timeToMinutes`).

| Bereich | Datei | Stand | Was sich ändert |
|---|---|---|---|
| geld | `CHARGE_KIND_LABEL` | geändert | Forderungsarten deutsch (`beitrag`, `schluesselpfand`, `getraenke`, `gastgebuehr`, `veranstaltung`, `arbeitsdienst`, `bankgebuehr`, `sonstiges`), `bankgebuehr` neu, andere Reihenfolge |
| getraenke | `basketSummary` | geändert | `price_cents` → `preis_cent` |
| getraenke | `canVoidSelf` | geändert | **Logik:** Eingabe `entnahme { storniert_am, stornierbar_bis }` statt Fenster in Minuten; die Grenze kommt vom Server, genau auf der Grenze `false` |
| grundlage | `translateDbError` | geändert | neue Constraint-Namen, neue Sätze für `22023`, `23514`, `23505`, Mannschaft entfällt |
| grundlage | `umschalter` | neu | Umschalter aus `ich.ts` (Kopfzeilen, Beschriftungen) |
| grundlage | `zugangsGrund` | geändert | neue Gründe `keine_person`, `geloescht`, `pausiert`; `archiviert`, `ausgetreten` → `unbekannt` |
| konto | `arbeitsdienstText` | neu | Text zum Stand aus `mein_arbeitsdienst` |
| konto | `merkmalBeschreibung` | geändert | „Erziehungsberechtigte“ → „Elternteil“, Fälle zu `booking_mail` entfallen |
| konto | `onboardingSchritte` | neu | Schritte als Liste aus `mein_onboarding` (`schluessel`, `pflicht`, `erledigt`) |
| plaetze | `blockingLabel`, `canStartAt`, `freeCourtsNow`, `courtStatusAt`, `freeSlotsOfDay`, `freeGaps`, `occupancyLabel`, `occupancyKind`, `offenesSpielText`, `umsetzZiele`, `upcomingBookings`, `sumOpenDrinks` | geändert | Feldnamen (`platz_id`, `beginn`, `ende`, `sorte` mit `buchung`/`sperrung`, `art_name`, `ist_eigene`, `sucht_mitspieler`, `serie_id`, `titel`, `bucher_name`, `spieler`, `belegung_id`, `summe_cent`, `storniert_am`); Ausgaben gleich |
| plaetze | `checkPlayers` | geändert | **Wortlaut** wie die Datenbank: ohne Mitspieler „Für „X“ musst du mindestens einen Mitspieler angeben.“, sonst „„X“ braucht mindestens N Spieler.“ |
| veranstaltungen | alle `event*` | geändert | Feldnamen der Veranstaltung (`titel`, `art`, `stand`, `mein_stand`, `beginn`, `ende`, `anmeldeschluss`, `gebuehr_cent`, …), Werte `veroeffentlicht`/`abgesagt`/`angemeldet`; `eventGebuehrHinweis` und `eventWartelisteText` mit neuem Wortlaut (Forderung nach dem Anmeldeschluss) |
| versand | `benachrichtigungTitel`, `notificationSymbol`, `notificationZiel`, `pushMeldung` | neu | Titel mit Vorname der betroffenen Person, Symbol nach `art`/`gruppe`, Ziel nach `veranstaltung_id`, Sammeltitel im Push |
| zeit | `dayLabel`, `dayTag` | geändert | `startsAt` → `beginn` |

### 4.2 Module der Apps

| Modul | iOS (`apps/ios/TCMuckensturm/`) | Android (`apps/android/`) |
|---|---|---|
| Getränke | `Kern/Getraenke.swift` | `kern/…/Getraenke.kt` |
| Geld, Merkmale | `Kern/Merkmaltexte.swift` | `kern/…/Merkmaltexte.kt` |
| DB-Fehler | `Kern/DbFehler.swift` | `kern/…/DbFehler.kt` |
| Zugang | `Daten/Zugang.swift`, `App/StartLogik.swift` | `kern/…/Zugang.kt` |
| Platzplan, Belegung | `Kern/Platzplan.swift`, `Kern/Belegung.swift`, `Kern/Suchfilter.swift` | `kern/…/Platzplan.kt`, `Belegung.kt`, `Suchfilter.kt` |
| Startseite, Nachrichten | `Kern/Startseite.swift` (`notificationSymbol` nach `kind` – neu nach Golden File bauen) | `kern/…/Startseite.kt` |
| Offene Spiele | `Bildschirme/Plaetze/SpieleLogik.swift` | `kern/…/OffeneSpiele.kt`, `app/…/plaetze/SpieleLogik.kt` |
| Veranstaltungen | `Kern/Veranstaltungen.swift` | `kern/…/Veranstaltungen.kt` |
| Onboarding | `Kern/Onboarding.swift`, `Daten/Onboardingdaten.swift` (eigene Liste der Schritte, künftig aus `mein_onboarding`) | `kern/…/Onboarding.kt`, `app/daten/Onboardingdaten.kt` |
| Arbeitsdienst | `Bildschirme/Verein/ArbeitsdienstAnsicht.swift`, `Bildschirme/Konto/KontoBildschirm.swift` | `app/…/konto/KontoLogik.kt`, `app/…/verein/ArbeitsdienstAnsicht.kt` |
| Umschalter | fehlt | fehlt |
| Profil | `Kern/Profil.swift` | `kern/…/Profil.kt` |
| Datenmodelle | `Daten/Startdaten.swift`, `Platzdaten.swift`, `Vereinsdaten.swift`, `Kontodaten.swift`, `Bildschirme/Verwaltung/Verwaltungsdaten.swift` | `app/daten/Startdaten.kt`, `Platzdaten.kt`, `Vereinsdaten.kt`, `Kontodaten.kt`, `Verwaltungsdaten.kt` |
| Mannschaft (entfällt) | `Daten/Mannschaftsdaten.swift`, `Bildschirme/Konto/MannschaftLogik.swift` | `app/daten/Mannschaftsdaten.kt`, `app/…/konto/MannschaftLogik.kt` |

Golden-Tests: iOS `KernGoldenTests`, `PlatzplanGoldenTests`, `VereinGoldenTests`, `KontoTests`; Android `KernGoldenTest`, `PlatzplanGoldenTest`, `StartseiteGoldenTest`, `VereinGoldenTest`, `KontoGoldenTest`. iOS prüft `zugangsGrund` und `sichererWeiterPfad` heute nicht gegen die Golden Files; für die neuen Dateien (`umschalter`, `onboardingSchritte`, `arbeitsdienstText`, `benachrichtigungTitel`, `notificationSymbol`, `notificationZiel`, `pushMeldung`) gibt es noch keinen Test.

### 4.3 Daten im Push

`pushDaten` (`packages/core/src/pushvorlage.ts`) schickt `ziel` immer, `art`, `gruppe`, `veranstaltung_id` und `belegung_id` nur, wenn alle Einträge dasselbe haben. Bisher kamen `ziel`, `kind`, `event_id`.

- iOS `App/PushZiel.swift` (`PushZiel.aus`) und Android `app/…/push/PushZiel.kt` lesen `ziel`, `kind`, `event_id`; Android filtert in `PushFirebase.kt` die FCM-Daten auf genau diese Schlüssel. Das Antippen führt weiter richtig, weil `ziel` dieselben Pfade liefert; die Zweige über `kind` (Mannschaft) und `event_id` greifen nicht mehr und entfallen.
- Der Titel trägt den Vornamen der vertretenen Person davor (`betrifft_vorname`, sonst `betrifft_name`).

### 4.4 `istMinderjaehrig`

Der Kern (`onboarding.ts`, `istMinderjaehrig`) rechnet wie `private.ist_minderjaehrig`: Wer am 29. Februar geboren ist, wird in Nicht-Schaltjahren am **28. Februar** volljährig (bisher 1. März). Die Apps rechnen nicht selbst, sie übernehmen `minderjaehrig` aus der Antwort (`mein_onboarding`, `mein_profil`, `ich`). Ein Golden File dazu gibt es nicht; die Apps brauchen keins, solange sie nicht selbst rechnen.

### 4.5 RPCs

Die RPCs der Apps stehen in `docs/native/app-api.json` (Lesefassung `app-api.md`), die Zuordnung der heutigen Aufrufe in Abschnitt 1.1 (Spalte „Apps“). Neu ohne Gegenstück in den Apps: `meine_getraenke_summe`, `konto_loeschen_pruefen`, `mandat_vorschau`, `mein_beitrag` und `member-login` mit `kind_einladen`. `belegungsarten_aktiv` nimmt `p_sorte` (`buchung`, `sperrung`) statt `p_applies_to`. Die Mannschafts-RPCs entfallen.

## 5. Vorschlag für den Schnitt der Phase 3

Die Pakete teilen sich keine Dateien. Paket A kommt zuerst, weil alle Bereiche den Umschalter und den Client brauchen. Danach laufen B bis G nebeneinander; H und I (Apps) laufen jederzeit daneben.

| Paket | Inhalt | Dateien (Auswahl) | Lokale Datenbank |
|---|---|---|---|
| A Grundlage Web | Client mit Kopf, Umschalter, Middleware, Layout, Anmeldung, Onboarding, Antrag | `apps/web/src/lib/supabase/*`, `src/middleware.ts`, `src/app/layout.tsx`, `src/app/onboarding/*`, `src/app/antrag/*`, `src/components/OnboardingAssistent.tsx`, `Rechtstext.tsx` | E2E |
| B Plätze | Startseite, Platzplan, offene Spiele, Verwaltung Plätze | `src/app/page.tsx`, `src/app/plan/*`, `src/app/admin/plaetze/*`, `Belegungsplan.tsx`, `BuchungsFenster.tsx`, `OffeneSpiele.tsx` | E2E |
| C Verein | Getränke, Veranstaltungen, Arbeitsdienst, Verwaltung Veranstaltungen, Theke | `src/app/verein/*`, `src/app/admin/veranstaltungen/*`, `src/app/admin/arbeitsdienst/*`, `src/app/kiosk/*`, `Event*.tsx`, `TeilnehmerVerwaltung.tsx`, `Kiosk*.tsx` | E2E |
| D Konto | Konto, Nachrichten, Merkmale | `src/app/konto/*`, `Konto*.tsx`, `Benachrichtigungen.tsx`, `src/app/benachrichtigungen-aktionen.ts`, `src/app/merkmale-aktionen.ts` | E2E |
| E Verwaltung Mitglieder | Mitglieder, Akte, Anträge, Übersicht der Verwaltung | `src/app/admin/mitglieder/*`, `src/app/admin/page.tsx`, `MitgliedAkte.tsx` | E2E |
| F Verwaltung Finanzen | Finanzen, Einzüge, Forderungen | `src/app/admin/finanzen/*`, `Einzug*.tsx`, `Lastschrift*.tsx`, `Forderung*.tsx`, `src/lib/beitragsarten.ts` | E2E |
| G Einstellungen | Einstellungen, Getränke der Verwaltung, Protokoll | `src/app/admin/einstellungen/*`, `src/app/admin/getraenke/*`, `Einstellungs*.tsx` | E2E |
| H iOS | Datenmodelle, Kern-Module, Golden-Tests, Push, Umschalter | `apps/ios/**` | nein |
| I Android | wie H | `apps/android/**` | nein |
| J Abschluss | CI auf Phase 3, volle E2E-Suite, Merge von `umbau` nach `main` vorbereiten | `scripts/ci-lokal.sh`, `.github/workflows/ci.yml` (Freigabe durch Lucas) | ja |

Die lokale Supabase gibt es nur einmal. A bis G brauchen sie für `pnpm e2e` und laufen deshalb in der Prüfung **nacheinander**: Das Schreiben des Codes kann parallel laufen, `db:reset` und E2E führt immer nur eine Sitzung aus. Die Mannschaften (`src/app/konto/mannschaft/*`, `src/app/admin/mitglieder/mannschaften/*`, `Mannschaft*.tsx`) entfallen; das Löschen gehört in D und E.

## 6. Was Phase 3 an der CI braucht

Nur genannt, nicht geändert:

- `scripts/ci-lokal.sh` setzt `UMBAU_PHASE` mit der Vorgabe 2 (Zeile `UMBAU_PHASE="${UMBAU_PHASE:-2}"`). In Stufe 3 läuft alles wie auf `main` (`pnpm verify` mit Typecheck und Lint des Webs, `next build`). Phase 3 stellt die Vorgabe auf 3, sobald das Web typecheckt; bis dahin lokal mit `UMBAU_PHASE=2`.
- `.github/workflows/ci.yml` überspringt für PRs nach `umbau` die Jobs `e2e` (Zeile `if: github.base_ref != 'umbau'`), `android` und `ios` (`github.base_ref != 'umbau' && needs.native-aenderungen.outputs.…`). Phase 3 nimmt die Bedingung bei `android` und `ios` heraus, sobald H und I so weit sind; `e2e` läuft laut Kopfkommentar erst im Schluss-PR von `umbau` nach `main`.
- Nach dem Merge von `umbau` nach `main` entfallen `UMBAU_PHASE` und die Bedingungen ganz. Änderungen an `.github/` gibt Lucas frei.

## Anhang: Typecheck des Webs (gekürzt)

Je Datei die erste Meldung (101 Dateien), gekürzt auf 200 Zeichen; insgesamt 1409 Fehler.

```
src/app/admin/arbeitsdienst/aktionen.ts(27,40): error TS2345: Argument of type '"record_work_duty"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "anmel
src/app/admin/arbeitsdienst/page.tsx(47,18): error TS2345: Argument of type '"work_duty_overview"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "anmeld
src/app/admin/einstellungen/arbeitsdienst/page.tsx(22,18): error TS2345: Argument of type '"fee_type_overview"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notiz
src/app/admin/einstellungen/beitraege/page.tsx(17,18): error TS2345: Argument of type '"fee_type_overview"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" 
src/app/admin/einstellungen/buchen/page.tsx(19,18): error TS2345: Argument of type '"court_overview"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "anm
src/app/admin/einstellungen/getraenke/page.tsx(20,18): error TS2345: Argument of type '"drink_item_overview"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen
src/app/admin/einstellungen/lastschrift/page.tsx(29,11): error TS2769: No overload matches this call.
src/app/admin/einstellungen/mitgliederfelder/aktionen.ts(33,50): error TS2345: Argument of type '"upsert_member_attribute_type"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuor
src/app/admin/einstellungen/mitgliederfelder/page.tsx(32,13): error TS2769: No overload matches this call.
src/app/admin/einstellungen/protokoll/page.tsx(70,11): error TS2769: No overload matches this call.
src/app/admin/einstellungen/rollen/page.tsx(16,11): error TS2769: No overload matches this call.
src/app/admin/einstellungs-aktionen.ts(5,30): error TS2305: Module '"@tcm/core"' has no exported member 'einstellungsText'.
src/app/admin/finanzen/aktionen.ts(44,40): error TS2345: Argument of type '"upsert_fee_type"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "anmeldung_a
src/app/admin/finanzen/einzuege/[id]/datei/route.ts(28,11): error TS2769: No overload matches this call.
src/app/admin/finanzen/einzuege/[id]/page.tsx(20,11): error TS2769: No overload matches this call.
src/app/admin/finanzen/einzuege/aktionen.ts(5,17): error TS2305: Module '"@tcm/core"' has no exported member 'einzugAbschliessbarAb'.
src/app/admin/finanzen/einzuege/neu/page.tsx(2,10): error TS2305: Module '"@tcm/core"' has no exported member 'einzugGruppeSchluessel'.
src/app/admin/finanzen/page.tsx(4,17): error TS2305: Module '"@tcm/core"' has no exported member 'einzugGruppeSchluessel'.
src/app/admin/getraenke/aktionen.ts(40,40): error TS2345: Argument of type '"upsert_drink_item"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "anmeldun
src/app/admin/getraenke/page.tsx(39,40): error TS2345: Argument of type '"billing_period_overview"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "anmel
src/app/admin/mitglieder/[id]/aktionen.ts(4,63): error TS2305: Module '"@tcm/core"' has no exported member 'AppRole'.
src/app/admin/mitglieder/[id]/finanz-aktionen.ts(30,40): error TS2345: Argument of type '"add_bank_account"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen"
src/app/admin/mitglieder/[id]/page.tsx(206,15): error TS2769: No overload matches this call.
src/app/admin/mitglieder/antraege/aktionen.ts(63,40): error TS2345: Argument of type '"decline_membership_application"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" 
src/app/admin/mitglieder/antraege/page.tsx(33,13): error TS2769: No overload matches this call.
src/app/admin/mitglieder/mannschaften/aktionen.ts(34,46): error TS2345: Argument of type '"upsert_team"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "
src/app/admin/mitglieder/mannschaften/page.tsx(23,46): error TS2345: Argument of type '"team_overview"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "a
src/app/admin/mitglieder/page.tsx(105,20): error TS2345: Argument of type '"member_overview"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "anmeldung_a
src/app/admin/page.tsx(3,41): error TS2305: Module '"@tcm/core"' has no exported member 'einzugGruppeTitel'.
src/app/admin/plaetze/aktionen.ts(36,40): error TS2345: Argument of type '"upsert_court"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "anmeldung_abmel
src/app/admin/plaetze/page.tsx(44,20): error TS2345: Argument of type '"series_overview"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "anmeldung_abmel
src/app/admin/veranstaltungen/[id]/bearbeiten/page.tsx(13,39): error TS2345: Argument of type '"event_verwaltung"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "no
src/app/admin/veranstaltungen/[id]/export/route.ts(22,18): error TS2345: Argument of type '"event_teilnehmer"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notize
src/app/admin/veranstaltungen/[id]/page.tsx(5,21): error TS2305: Module '"@tcm/core"' has no exported member 'einzugGruppeSchluessel'.
src/app/admin/veranstaltungen/aktionen.ts(30,46): error TS2345: Argument of type '"event_mitglieder_benachrichtigen"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | 
src/app/admin/veranstaltungen/page.tsx(20,5): error TS2820: Type '"arbeitsdienst"' is not assignable to type '"" | "fest" | "termin" | "arbeitseinsatz"'. Did you mean '"arbeitseinsatz"'?
src/app/antrag/aktionen.ts(146,40): error TS2345: Argument of type '"confirm_membership_application"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "anm
src/app/antrag/bestaetigen/page.tsx(31,26): error TS2345: Argument of type '"membership_application_confirmation_state"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen"
src/app/antrag/page.tsx(23,39): error TS2345: Argument of type '"application_form_options"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "anmeldung_abm
src/app/benachrichtigungen-aktionen.ts(29,46): error TS2345: Argument of type '"my_notifications"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "anmeld
src/app/datenschutz/page.tsx(32,35): error TS2345: Argument of type 'SelectQueryError<"column 'code' does not exist on 'personen'."> | SelectQueryError<"column 'code' does not exist on 'veranstaltunge
src/app/kiosk/page.tsx(20,18): error TS2345: Argument of type '"member_directory"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "anmeldung_abmelden" | 
src/app/konto/abrechnung/page.tsx(8,8): error TS2724: '"@tcm/core"' has no exported member named 'ChargeKind'. Did you mean 'CHARGE_KINDS'?
src/app/konto/aktionen.ts(5,3): error TS2305: Module '"@tcm/core"' has no exported member 'kontoloeschungMeldung'.
src/app/konto/bank/page.tsx(16,39): error TS2339: Property 'id' does not exist on type 'SelectQueryError<"column 'id' does not exist on 'personen'."> | SelectQueryError<"column 'id' does not exist on 
src/app/konto/daten/page.tsx(12,39): error TS2339: Property 'id' does not exist on type 'SelectQueryError<"column 'id' does not exist on 'personen'."> | SelectQueryError<"column 'id' does not exist on
src/app/konto/einwilligungen/page.tsx(11,39): error TS2339: Property 'id' does not exist on type 'SelectQueryError<"column 'id' does not exist on 'personen'."> | SelectQueryError<"column 'id' does not
src/app/konto/loeschen/page.tsx(1,10): error TS2724: '"@tcm/core"' has no exported member named 'KONTOLOESCHUNG_TEXT'. Did you mean 'KONTO_LOESCHEN_TEXT'?
src/app/konto/mannschaft/aktionen.ts(24,29): error TS2339: Property 'id' does not exist on type 'SelectQueryError<"column 'id' does not exist on 'personen'."> | SelectQueryError<"column 'id' does not 
src/app/konto/mannschaft/page.tsx(2,3): error TS2305: Module '"@tcm/core"' has no exported member 'einladungTitel'.
src/app/konto/notfall/page.tsx(12,39): error TS2339: Property 'id' does not exist on type 'SelectQueryError<"column 'id' does not exist on 'personen'."> | SelectQueryError<"column 'id' does not exist 
src/app/konto/page.tsx(8,3): error TS2724: '"@tcm/core"' has no exported member named 'KONTOLOESCHUNG_TEXT'. Did you mean 'KONTO_LOESCHEN_TEXT'?
src/app/konto/profil/page.tsx(2,3): error TS2305: Module '"@tcm/core"' has no exported member 'mannschaftEintragSichtbar'.
src/app/konto/tennis/page.tsx(5,3): error TS2305: Module '"@tcm/core"' has no exported member 'MANNSCHAFT_INTERESSE_HINWEIS'.
src/app/layout.tsx(73,41): error TS2345: Argument of type '"my_unread_notification_count"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "anmeldung_abme
src/app/merkmale-aktionen.ts(34,40): error TS2345: Argument of type '"set_member_attribute"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "anmeldung_ab
src/app/onboarding/aktionen.ts(42,40): error TS2345: Argument of type '"onboarding_save_stammdaten"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "anme
src/app/onboarding/page.tsx(2,105): error TS2305: Module '"@tcm/core"' has no exported member 'OnboardingZustand'.
src/app/page.tsx(51,20): error TS2345: Argument of type '"my_bookings"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "anmeldung_abmelden" | "anmeldung_
src/app/plan/aktionen.ts(44,40): error TS2345: Argument of type '"create_booking"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "anmeldung_abmelden" | 
src/app/plan/page.tsx(46,21): error TS2769: No overload matches this call.
src/app/plan/spiele/page.tsx(21,18): error TS2345: Argument of type '"my_bookings"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "anmeldung_abmelden" |
src/app/verein/arbeitsdienst/page.tsx(32,18): error TS2345: Argument of type '"my_work_duty"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "anmeldung_a
src/app/verein/getraenke/aktionen.ts(10,46): error TS2345: Argument of type '"record_drink_purchase"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "anm
src/app/verein/getraenke/page.tsx(23,18): error TS2345: Argument of type '"drink_menu"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "anmeldung_abmelde
src/app/verein/veranstaltungen/[id]/page.tsx(41,18): error TS2345: Argument of type '"events_fuer_mitglied"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen"
src/app/verein/veranstaltungen/aktionen.ts(23,46): error TS2345: Argument of type '"event_anmelden"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "anme
src/app/verein/veranstaltungen/page.tsx(27,46): error TS2345: Argument of type '"events_fuer_mitglied"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "a
src/components/Belegungsplan.tsx(209,7): error TS2322: Type 'Belegung[]' is not assignable to type 'readonly OccupiedSlot[]'.
src/components/Benachrichtigungen.tsx(135,34): error TS2345: Argument of type 'Benachrichtigung[]' is not assignable to parameter of type 'readonly { angelegt_am: string; }[]'.
src/components/BuchungsFenster.tsx(420,36): error TS2345: Argument of type 'Buchungsart' is not assignable to parameter of type 'BookingTypeRow'.
src/components/EinstellungsGruppe.tsx(4,27): error TS2305: Module '"@tcm/core"' has no exported member 'einstellungsText'.
src/components/EinstellungsSeite.tsx(25,11): error TS2769: No overload matches this call.
src/components/EinzugVorbereiten.tsx(6,22): error TS2305: Module '"@tcm/core"' has no exported member 'einzugGruppeAuswahl'.
src/components/EventAnmeldung.tsx(34,19): error TS2339: Property 'status' does not exist on type 'MitgliedEventZeile'.
src/components/EventKarte.tsx(20,32): error TS2339: Property 'starts_at' does not exist on type 'MitgliedEventZeile'.
src/components/EventZeile.tsx(16,45): error TS2339: Property 'status' does not exist on type 'MitgliedEventZeile'.
src/components/ForderungAnlegen.tsx(5,61): error TS2724: '"@tcm/core"' has no exported member named 'ChargeKind'. Did you mean 'CHARGE_KINDS'?
src/components/ForderungsListe.tsx(120,35): error TS7053: Element implicitly has an 'any' type because expression of type '"fee" | "drinks" | "deposit" | "work_duty" | "misc" | "guest"' can't be used 
src/components/ForderungsTabelle.tsx(4,61): error TS2724: '"@tcm/core"' has no exported member named 'ChargeKind'. Did you mean 'CHARGE_KINDS'?
src/components/Getraenkekarte.tsx(88,80): error TS2345: Argument of type 'Artikel[]' is not assignable to parameter of type 'readonly { id: string; preis_cent: number | null; }[]'.
src/components/KassenKennzahlen.tsx(12,18): error TS2345: Argument of type '"einzug_gruppen"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "anmeldung_a
src/components/KioskOberflaeche.tsx(142,66): error TS2345: Argument of type 'Artikel[]' is not assignable to parameter of type 'readonly { id: string; preis_cent: number | null; }[]'.
src/components/KontoloeschungFormular.tsx(5,10): error TS2305: Module '"@tcm/core"' has no exported member 'KONTOLOESCHUNG_NACHRICHT_MAX'.
src/components/KontoReiter.tsx(2,10): error TS2305: Module '"@tcm/core"' has no exported member 'mannschaftEintragSichtbar'.
src/components/KontoUnterseite.tsx(31,37): error TS2339: Property 'first_name' does not exist on type 'SelectQueryError<"column 'id' does not exist on 'personen'."> | SelectQueryError<"column 'id' doe
src/components/LastschriftLauf.tsx(103,5): error TS2353: Object literal may only specify known properties, and 'status' does not exist in type 'EinzugStandInput'.
src/components/LaufListe.tsx(1,55): error TS2305: Module '"@tcm/core"' has no exported member 'DebitBatchStatus'.
src/components/MannschaftAktionen.tsx(4,10): error TS2305: Module '"@tcm/core"' has no exported member 'einladungHinweis'.
src/components/MannschaftKarte.tsx(4,10): error TS2305: Module '"@tcm/core"' has no exported member 'mannschaftsfuehrerHinweis'.
src/components/MitgliedAkte.tsx(121,13): error TS2769: No overload matches this call.
src/components/OffeneSpiele.tsx(80,41): error TS2345: Argument of type 'OffenesSpiel' is not assignable to parameter of type '{ bucher_name: string | null; spieler: readonly string[]; frei: number; }'
src/components/OnboardingAssistent.tsx(12,3): error TS2305: Module '"@tcm/core"' has no exported member 'MANNSCHAFT_INTERESSE_HINWEIS'.
src/components/Rechtstext.tsx(13,11): error TS2769: No overload matches this call.
src/components/TeilnehmerVerwaltung.tsx(61,43): error TS2367: This comparison appears to be unintentional because the types '"angemeldet" | "wartend" | "abgemeldet"' and '"registered"' have no overlap
src/components/VeranstaltungsFormular.tsx(79,75): error TS2367: This comparison appears to be unintentional because the types '"fest" | "termin" | "arbeitseinsatz"' and '"arbeitsdienst"' have no overl
src/components/ZugehoerigkeitKarte.tsx(4,39): error TS2305: Module '"@tcm/core"' has no exported member 'AppRole'.
src/lib/beitragsarten.ts(26,26): error TS2589: Type instantiation is excessively deep and possibly infinite.
src/lib/supabase/server.ts(67,11): error TS2769: No overload matches this call.
src/lib/veranstaltungen.ts(6,58): error TS2339: Property 'event_verwaltung' does not exist on type '{ anmeldung_abmelden: { Args: { p_anmeldung: string; }; Returns: undefined; }; anmeldung_aendern: { 
src/middleware.ts(143,49): error TS2345: Argument of type '"mein_zugang"' is not assignable to parameter of type '"kiosk_geraete" | "beitragszuordnungen" | "notizen" | "anmeldung_abmelden" | "anmeldun
```
