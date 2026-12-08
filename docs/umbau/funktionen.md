# Umbau: Verbleib der alten Funktionen

Alle 293 Funktionen der Schemas `public` und `private` auf `main` (Stand ee1ddb7). Jedes Arbeitspaket füllt für seine Funktionen die Spalte „Neu“: der neue Name oder „entfällt“ mit Grund. Der Umbau ist erst vollständig, wenn keine Zeile mehr leer ist.

Die Spalte „Paket“ ist eine erste Zuordnung nach den Tabellen, die eine Funktion anfasst. Sie ist vorläufig; die Spezifikation des jeweiligen Pakets entscheidet.

| Paket | Bereich |
|---|---|
| 1 | Grundlagen, Personen, Rechte |
| 2 | Vertretung, Antrag, Onboarding, Lebenslauf der Mitgliedschaft, Merkmale, Notizen |
| 3 | Beiträge |
| 4 | Geld |
| 5 | Belegungen |
| 6 | Getränke |
| 7 | Veranstaltungen und Arbeitsdienst |
| 8 | Übriges: Benachrichtigungen, Einstellungen, Protokoll, Theke |

Art: R = RPC für angemeldete Nutzer, A = auch unangemeldet, T = Trigger, H = Hilfsfunktion.

## Paket 1

| Alt | Art | Tabellen | Neu |
|---|---|---|---|
| `private.aktive_admins_ohne` | H | person | `private.aktive_admins_ohne` |
| `private.can_view_member` | H |  | `private.darf_handeln_fuer` |
| `private.current_member_id` | H | person | `private.handelnde_person`, `private.betroffene_person` |
| `private.has_full_rights` | H | person | `private.hat_volle_rechte` |
| `private.has_role` | H | person | `private.hat_rolle` |
| `private.hat_zugang` | H | person | entfällt (aufgegangen in `handelnde_person` und `ist_mitglied`) |
| `private.heute` | H |  | `private.heute` |
| `private.is_admin` | H | person | `private.hat_volle_rechte` |
| `private.is_kiosk` | H | sonstiges | `private.ist_theke` (bis Paket 8 Platzhalter, liefert `false`) |
| `private.is_member` | H | person | `private.ist_mitglied` |
| `private.ist_mannschaftsfuehrer` | H | mannschaft, person | entfällt (Mannschaften) |
| `private.ist_minderjaehrig` | H |  | `private.ist_minderjaehrig` |
| `private.leave_team_on_archive` | T |  | entfällt (Mannschaften) |
| `private.log_change` | T | person, sonstiges | `private.protokollieren` |
| `private.mannschaftswechsel` | T | mannschaft | entfällt (Mannschaften) |
| `private.meine_mf_mannschaft` | H | person | entfällt (Mannschaften) |
| `private.member_label` | H | person | `private.person_name` |
| `private.next_membership_number` | H | person | `private.naechste_mitgliedsnummer` |
| `private.rollen_bei_aenderung_entziehen` | T | person | entfällt (`hat_rolle` verlangt die laufende Mitgliedschaft) |
| `private.team_captain` | H | person | entfällt (Mannschaften) |
| `private.team_label` | H | mannschaft | entfällt (Mannschaften) |
| `public.am_i_admin` | R |  | `ich` |
| `public.create_member` | R | beitrag, person | `person_anlegen` (Beitragsarten kommen in Paket 3) |
| `public.delete_team` | R | mannschaft, person | entfällt (Mannschaften) |
| `public.guard_member_self_update` | T |  | entfällt (kein direktes Schreiben mehr; `person_aendern`) |
| `public.ich` | R | person | `ich` |
| `public.link_auth_user` | R | person | `anmeldung_verknuepfen` |
| `public.mannschaft_austragen` | R | person, sonstiges | entfällt (Mannschaften) |
| `public.mannschaft_einladen` | R | mannschaft, person, sonstiges | entfällt (Mannschaften) |
| `public.mannschaft_einladung_beantworten` | R | mannschaft, person, sonstiges | entfällt (Mannschaften) |
| `public.mannschaft_einladung_zurueckziehen` | R | mannschaft | entfällt (Mannschaften) |
| `public.mannschaft_kandidaten` | R | mannschaft, person | entfällt (Mannschaften) |
| `public.mein_profil` | R | mannschaft, person | `mein_profil` (ohne die Mannschaftsfelder, für die betroffene Person) |
| `public.mein_zugang` | R | person | `ich` |
| `public.meine_mannschaft` | R | mannschaft, person | entfällt (Mannschaften) |
| `public.meine_mannschaft_einladungen` | R | mannschaft, person | entfällt (Mannschaften) |
| `public.member_directory` | R | person | `verzeichnis` |
| `public.member_for_login_admin` | R | person | `person_fuer_anmeldung` |
| `public.member_login_state` | R | person | `anmeldung_stand` |
| `public.member_overview` | R | person | `personen_uebersicht` |
| `public.save_my_notfallkontakt` | R | person | `person_aendern` |
| `public.save_my_profile` | R | person | `person_aendern` |
| `public.save_my_tennis` | R | person | `person_aendern` |
| `public.set_login_disabled` | R | person | `person_sperren` (Wartelisten räumen kommt mit Paket 7) |
| `public.set_member_role` | R | person | `rolle_setzen` |
| `public.set_member_team` | R | mannschaft, person | entfällt (Mannschaften) |
| `public.set_team_phone_visible` | R | person | entfällt (Mannschaften) |
| `public.team_overview` | R | mannschaft, person | entfällt (Mannschaften) |
| `public.team_roster` | R | person | entfällt (Mannschaften) |
| `public.update_member` | R | person | `person_aendern_verwaltung` |
| `public.update_membership` | R | person | `mitgliedschaft_aendern` |
| `public.upsert_team` | R | mannschaft | entfällt (Mannschaften) |

Neu in Paket 1, ohne Vorgänger: `private.anmeldung` (das angemeldete Konto, nur für `ich()` und das Protokoll), `private.pruefe_darf_handeln_fuer`, `private.mitgliedschaft_am`, `private.pruefe_mitglied`, `private.pruefe_volle_rechte`, `private.personen_mit_vollen_rechten`, `private.zahler_von`, `private.sieht_abrechnung_von`, `private.darf_selbst`, `private.benachrichtigen`, `private.vertretung_nachfuehren` (Trigger), `private.email_uebernehmen` (Trigger auf `auth.users`), `private.person_eingabe`, `private.person_fehler`, `private.person_schreiben`, `private.geburtsdatum_melden`, `public.person_akte`.

## Paket 2

| Alt | Art | Tabellen | Neu |
|---|---|---|---|
| `private.anrede_aus_geschlecht` | H |  | `private.anrede_aus_geschlecht` |
| `private.darf_merkmal_setzen` | H |  | `private.darf_merkmal_selbst` |
| `private.fehlende_stammdaten` | H |  | `private.fehlende_stammdaten` |
| `private.guard_single_attribute_value` | T | person | `private.merkmal_einzeln` |
| `private.login_pruefen` | H | person, sonstiges | entfällt (aufgegangen in `anmeldung_verknuepfen`, Paket 1) |
| `private.mail_zustellbar` | H | person | Paket 8 (Zustellbarkeit von Mails) |
| `private.notification_mail_preference` | H | person | Paket 8 (Mail-Vorliebe; das Merkmal `buchungsmail` liegt schon im Seed) |
| `private.notizzeile_zeit` | H |  | entfällt (diente nur der Übernahme) |
| `private.onboarding_pflicht_fehlt` | H | person | `private.onboarding_fehlt`, Schritte in `private.onboarding_schritte` |
| `private.pruefe_freigeschaltet` | H |  | `private.pruefe_mitglied` (Paket 1) |
| `private.rechtstext_fassung_schuetzen` | T | person | `private.rechtstext_fassung_schuetzen` |
| `private.unbestaetigte_antraege_loeschen` | H | person | `private.unbestaetigte_antraege_loeschen` |
| `public.accept_membership_application` | R | person | `antragsperson_annehmen` |
| `public.add_member_note` | R | person | `notiz_anlegen` |
| `public.application_form_options` | A | beitrag, person | `antrag_optionen` (Paket 3) |
| `public.begin_membership_application` | H | person | `antrag_beginnen` |
| `public.complete_onboarding` | R | person | `onboarding_abschliessen` |
| `public.confirm_membership_application` | A | person, sonstiges | `antrag_bestaetigen` |
| `public.decline_membership_application` | R | person | `antragsperson_ablehnen` |
| `public.delete_member` | R | person | `konto_loeschen_verwaltung` |
| `public.delete_member_attribute_type` | R | person | `merkmalsart_loeschen` |
| `public.delete_member_note` | R | person | `notiz_loeschen` |
| `public.ist_testadresse` | R |  | Paket 8 |
| `public.konto_loeschung_beantragen` | R | person, sonstiges | `konto_loeschen` (kein Antrag mehr, die Person löscht selbst) |
| `public.mark_application_spam` | R | person | `antrag_als_spam` |
| `public.member_attributes` | R | person | `meine_merkmale`, `merkmale_verwaltung` |
| `public.member_notes` | R | person | `notizen` |
| `public.membership_application_confirmation_state` | A | person | `antrag_bestaetigung_stand` |
| `public.onboarding_accept_documents` | R | person | `rechtstexte_zustimmen` |
| `public.onboarding_save_guardian` | R | person | entfällt (die Erziehungsberechtigten sind die Vertretung) |
| `public.onboarding_save_notfallkontakt` | R | person | entfällt (Teil von `person_aendern`) |
| `public.onboarding_save_stammdaten` | R | person | `onboarding_stammdaten_speichern` |
| `public.protokoll_zugang` | R | person, sonstiges | `zugang_protokollieren` |
| `public.reactivate_member` | R | person | entfällt (kein Stand „archiviert“ mehr; eine Sperre hebt `person_sperren` auf) |
| `public.reactivate_membership` | R | beitrag, person | `antragsperson_annehmen` (Wiedereintritt über `antrag_aus_konto`) |
| `public.release_membership_application_mail` | H | person | `antrag_mail_freigeben` |
| `public.remove_member_attribute` | R | person | `merkmal_entfernen`, `merkmal_entfernen_verwaltung` |
| `public.set_member_attribute` | R | person | `merkmal_setzen`, `merkmal_setzen_verwaltung` |
| `public.set_member_attribute_options` | R | person | `merkmalsoptionen_setzen` |
| `public.submit_membership_application` | A |  | entfällt (ersetzt durch `antrag_beginnen` und `antrag_bestaetigen`) |
| `public.upsert_member_attribute_type` | R | person | `merkmalsart_speichern` |

Neu in Paket 2, ohne Vorgänger: `meine_zustimmungen`, `rechtstext_aendern`, `antrag_aus_konto`, `meine_antraege`, `antrag_zurueckziehen`, `antraege_uebersicht`, `antrag_akte`, `mein_onboarding` (ersetzt auch `my_onboarding`, Paket 4), `kind_zugang_vorbereiten`, `kind_zugang_pausieren`, `vertretung_setzen`, `vertretung_beenden`, `kuendigen`, `kuendigung_zuruecknehmen`, `kuendigung_bestaetigen`, `mitgliedschaft_ende_aufheben`, `konto_loeschen_pruefen`; in `private`: `offene_rechtstexte`, `hat_mitgliedschaft_ab_heute`, `merkmale_von`, `merkmal_schreiben`, `merkmal_loeschen`, `ip_hash`, `einstellung_zahl`, `volljaehrig_am`, `mitgliedsstand`, die Hilfen für den Antrag (`antrag_fehler`, `antragsperson_eingabe`, `antragsperson_pruefen`, `antragsperson_praefix`, `antragsperson_anlegen`, `moegliches_duplikat`, `antrag_neu_melden`, `antrag_offen_nachfuehren` mit seinen Triggern, `antrag_fuer_entscheidung`, `person_aus_antrag`), `onboarding_schritte`, `onboarding_fehlt`, `pruefe_vertreter`, `verwaltung_benachrichtigen`, `vertreter_von`, `pruefe_nicht_letzte_volle_rechte`, `austritt_vollziehen`, `konto_loeschen_hindernisse`, `konto_loeschen_ausfuehren` und die Läufe `volljaehrigkeit_lauf`, `austritte_lauf`, `konto_erinnerung_lauf`, `antraege_aufraeumen_lauf`.

## Paket 3

| Alt | Art | Tabellen | Neu |
|---|---|---|---|
| `public.fee_run_execute` | R | beitrag, geld, person | `beitraege_nachziehen_jetzt` (der Lauf selbst ist `private.beitraege_nachziehen`, täglich über pg_cron) |
| `public.fee_run_preview` | R | beitrag, geld, person | `beitraege_vorschau` (führt den Lauf aus und rollt ihn zurück; „ohne Mandat“ ergänzt Paket 4) |
| `public.fee_type_overview` | R | arbeitsdienst, beitrag | `beitragsarten_uebersicht` (ohne Arbeitsdienst; den ergänzt Paket 7) |
| `public.member_fee_overview` | R | beitrag | `beitragszuordnungen` |
| `public.remove_member_fee` | R | beitrag | `beitragszuordnung_entfernen` (nur künftige Zuordnungen) |
| `public.set_fee_price` | R | beitrag, geld | `beitragspreis_setzen` |
| `public.set_fee_type_active` | R | beitrag | `beitragsart_aktiv_setzen` |
| `public.set_member_fee` | R | beitrag, geld | `beitragsart_zuordnen` (erste Zuordnung, Wechsel zum 01.01., Korrektur), `beitragszuordnung_aendern` (Hinweis) |
| `public.upsert_fee_type` | R | beitrag | `beitragsart_speichern` |

Neu in Paket 3, ohne Vorgänger: `beitragsstaffel_setzen`, `mein_beitrag`, `antrag_optionen` (ersetzt `application_form_options` aus Paket 2), `beitragsgemeinschaft_bilden`, `beitragsgemeinschaft_aufloesen`, `schluessel_setzen`, `pfand_erledigen`, `pfand_hinweise`; in `private`: `beitragspreis`, `staffel_von`, `euro`, `zuordnung_am`, `zuordnung_setzen`, `zu_alt_fuer` (Altersgrenze beim Zuordnen), `sieht_abrechnung_der_mitgliedschaft`, `abrechnung_fuer`, `json_ganzzahl`, `beitragsart_nachfolge_pruefen` (Trigger), `forderung_bezahlt` und `forderung_stornieren` (Paket 4 erweitert beide), `beitrag_berechnen`, `wechsel_faellig`, `beitragsarten_wechsel`, `beitraege_nachziehen` (täglich über pg_cron), `austritte_bis` (Austritte zum Stichtag des Laufs), `beitragsgemeinschaft_aufloesen`, `pfand_zurueck`. Ersetzt per `create or replace`: `private.antragsperson_pruefen` (Beitragsart wählbar), `public.antragsperson_annehmen` (erste Zuordnung, Schlüssel `beitragsart_id`), `private.austritt_vollziehen` (Gemeinschaft auflösen, Zuordnungen enden mit der Mitgliedschaft, Pfand).

## Paket 4

| Alt | Art | Tabellen | Neu |
|---|---|---|---|
| `private.cent_text` | H |  |  |
| `private.decrypt_iban` | H |  |  |
| `private.einziehbar` | H | events, geld, plaetze |  |
| `private.einzuege_automatisch_abschliessen` | H | geld |  |
| `private.einzug_automatisch_an` | H | sonstiges |  |
| `private.einzug_automatisch_anlegen` | H | geld, sonstiges |  |
| `private.einzug_forderungen` | H | geld |  |
| `private.einzug_protokoll` | H | geld, sonstiges |  |
| `private.einzug_pruefe_posten` | H | geld, person |  |
| `private.einzug_pruefung` | H | geld, person |  |
| `private.einzug_taeglich` | H |  |  |
| `private.encrypt_iban` | H |  |  |
| `private.event_aenderung_melden` | T | events, geld, sonstiges |  |
| `private.event_forderung_abgleichen` | H | events, geld |  |
| `private.fingerprint_iban` | H |  |  |
| `private.forderung_aus_entwurf` | H | geld |  |
| `private.forderung_gesperrt` | H | geld |  |
| `private.forderung_wem` | H | geld, person |  |
| `private.gastgebuehr_entfallen` | H | geld |  |
| `private.guard_collection_date` | T | geld |  |
| `private.guard_prenotification` | T | geld |  |
| `private.next_mandate_reference` | H | geld, person |  |
| `private.onboarding_status` | H | geld, person, sonstiges | `private.onboarding_schritte` (Paket 2; den Schritt sepa ergänzt Paket 4) |
| `private.sepa_mandatstext` | H |  |  |
| `private.sync_guest_charges` | H | geld |  |
| `private.waive_guest_charges` | H | geld |  |
| `public.add_bank_account` | R | geld, person |  |
| `public.add_charges_to_debit_batch` | R | geld |  |
| `public.announce_charges` | R | geld, sonstiges |  |
| `public.announceable_charges` | R | geld |  |
| `public.anonymize_member` | R | geld, person | `konto_loeschen_verwaltung` (Paket 2; Bankverbindungen und Mandate ergänzt Paket 4) |
| `public.archive_member` | R | events, geld, person, plaetze, sonstiges | `mitgliedschaft_beenden` (Paket 2; was am Austritt hängt, ergänzen die Pakete 3, 5, 7 in `private.austritt_vollziehen`) |
| `public.billing_period_overview` | R | geld, getraenke |  |
| `public.charge_billing_period` | R | geld, getraenke |  |
| `public.charge_overview` | R | geld, person |  |
| `public.close_and_charge_billing_period` | R | getraenke |  |
| `public.complete_debit_batch` | R | geld |  |
| `public.create_debit_batch` | R | geld |  |
| `public.create_manual_charge` | R | geld, person |  |
| `public.create_my_sepa_mandate` | R | geld, person |  |
| `public.create_sepa_mandate` | R | geld |  |
| `public.deactivate_bank_account` | R | geld |  |
| `public.debit_batch_candidates` | R | geld, person |  |
| `public.debit_batch_items` | R | geld, person |  |
| `public.debit_batch_kinds` | R | geld |  |
| `public.debit_batch_overview` | R | geld |  |
| `public.debit_batch_payload` | R | geld, person, sonstiges |  |
| `public.einzug_gruppen` | R | events, geld |  |
| `public.einzug_loeschen` | R | geld |  |
| `public.einzug_mitglied_entfernen` | R | geld |  |
| `public.einzug_vorbereiten` | R | geld |  |
| `public.einzug_vorschau` | R |  |  |
| `public.end_membership` | R | geld, person, plaetze | `mitgliedschaft_beenden` (Paket 2) |
| `public.event_absagen` | R | events, geld |  |
| `public.event_teilnehmer` | R | arbeitsdienst, events, geld, person |  |
| `public.event_verwaltung` | R | arbeitsdienst, events, geld |  |
| `public.events_fuer_mitglied` | R | events, geld |  |
| `public.iban_check_digits` | H |  |  |
| `public.iban_is_valid` | R |  |  |
| `public.iban_to_numeric` | H |  |  |
| `public.mark_debit_batch_generated` | R | geld |  |
| `public.mark_debit_batch_submitted` | R | geld |  |
| `public.mein_mandat` | R | geld |  |
| `public.member_delete_impact` | R | arbeitsdienst, geld, getraenke, plaetze | `konto_loeschen_pruefen` (Paket 2; Belege verhindern das Löschen nicht mehr, sie bleiben ohne Personenbezug; offene Forderungen ergänzt Paket 4 in `private.konto_loeschen_hindernisse`) |
| `public.member_finances` | R | geld |  |
| `public.mod97` | H |  |  |
| `public.move_booking` | R | geld, plaetze, sonstiges |  |
| `public.my_charges` | R | geld, person |  |
| `public.my_onboarding` | R | beitrag, geld, person | `mein_onboarding` (Paket 2; den Schritt sepa ergänzt Paket 4) |
| `public.naechster_einzugstag` | R | sonstiges |  |
| `public.record_debit_return` | R | geld, sonstiges |  |
| `public.remove_charge_from_debit_batch` | R | geld |  |
| `public.revoke_sepa_mandate` | R | geld |  |
| `public.settle_charge_manually` | R | geld |  |
| `public.settle_charges_manually` | R |  |  |
| `public.waive_charge` | R | geld |  |
| `public.waive_charges` | R |  |  |
| `public.work_duty_settle_year` | R | arbeitsdienst, geld |  |
| `public.work_duty_settlement_preview` | R | arbeitsdienst, geld |  |

## Paket 5

| Alt | Art | Tabellen | Neu |
|---|---|---|---|
| `private.booking_label` | H | plaetze |  |
| `private.bookings_spielt_schon` | T | plaetze |  |
| `private.buchung_sichtbar` | H | plaetze |  |
| `private.buchung_stornieren` | H | plaetze, sonstiges |  |
| `private.darf_plaetze` | H | person |  |
| `private.lk_zahl` | H |  |  |
| `private.open_booking_count` | H | plaetze |  |
| `private.passt_zur_suche` | H | person |  |
| `private.pruefe_spielt_schon` | H |  |  |
| `private.series_occurrences` | H |  |  |
| `private.spielt_schon` | H | plaetze |  |
| `private.suchfilter_leeren` | T |  |  |
| `private.suchfilter_pruefen` | H |  |  |
| `public.booking_settings` | R |  |  |
| `public.booking_types_aktiv` | R | plaetze |  |
| `public.cancel_booking` | R | plaetze |  |
| `public.cancel_series_occurrence` | R | plaetze |  |
| `public.court_overview` | R | plaetze |  |
| `public.courts_aktiv` | R | plaetze |  |
| `public.create_blocking` | R | plaetze, sonstiges |  |
| `public.create_booking` | R | person, plaetze, sonstiges |  |
| `public.create_series` | R | plaetze, sonstiges |  |
| `public.day_schedule` | R | person, plaetze |  |
| `public.end_series` | R | plaetze |  |
| `public.join_booking` | R | plaetze, sonstiges |  |
| `public.leave_booking` | R | plaetze, sonstiges |  |
| `public.my_booking_quota` | R |  |  |
| `public.my_bookings` | R | person, plaetze |  |
| `public.open_matches` | R | person, plaetze |  |
| `public.preview_series` | R | person, plaetze |  |
| `public.reorder_courts` | R | plaetze |  |
| `public.series_overview` | R | plaetze |  |
| `public.set_court_active` | R | plaetze |  |
| `public.set_partner_wanted` | R | plaetze |  |
| `public.update_blocking` | R | plaetze, sonstiges |  |
| `public.update_booking_players` | R | person, plaetze, sonstiges |  |
| `public.update_series` | R | plaetze, sonstiges |  |
| `public.upsert_booking_type` | R | plaetze |  |
| `public.upsert_court` | R | plaetze |  |

## Paket 6

| Alt | Art | Tabellen | Neu |
|---|---|---|---|
| `private.current_drink_price` | H | getraenke |  |
| `private.record_purchase` | H | getraenke, person |  |
| `public.assign_billing_period` | T | getraenke |  |
| `public.close_billing_period` | R | getraenke |  |
| `public.drink_item_overview` | R | getraenke |  |
| `public.drink_menu` | R | getraenke |  |
| `public.drink_price_history` | R | getraenke |  |
| `public.drink_void_window_minutes` | R | sonstiges |  |
| `public.guard_closed_billing_period` | T | getraenke |  |
| `public.my_drink_purchases` | R | getraenke |  |
| `public.my_drink_summary` | R | getraenke |  |
| `public.record_drink_purchase` | R |  |  |
| `public.record_drink_purchase_for` | R | sonstiges |  |
| `public.remove_drink_price` | R | getraenke |  |
| `public.reorder_drink_items` | R | getraenke |  |
| `public.set_drink_item_active` | R | getraenke |  |
| `public.set_drink_price` | R | getraenke |  |
| `public.upsert_drink_item` | R | getraenke |  |
| `public.void_drink_purchase` | R | getraenke |  |

## Paket 7

| Alt | Art | Tabellen | Neu |
|---|---|---|---|
| `private.event_belegt` | H | events |  |
| `private.event_erinnerung_bei_neuem_schluss` | T |  |  |
| `private.event_erinnerungen` | H | events, person, sonstiges |  |
| `private.event_nachgerueckt_melden` | T | events, sonstiges |  |
| `private.event_nachruecken` | H | events, person |  |
| `private.event_schluss` | H |  |  |
| `private.event_wann` | H |  |  |
| `private.pruefe_event_admin` | H |  |  |
| `private.stunden_text` | H |  |  |
| `private.wartelisten_raeumen` | H | events |  |
| `public.delete_work_duty` | R | arbeitsdienst |  |
| `public.event_abmelden` | R | events |  |
| `public.event_admin_abmelden` | R | arbeitsdienst, events |  |
| `public.event_admin_aendern` | R | events |  |
| `public.event_admin_anmelden` | R | events, person |  |
| `public.event_anmelden` | R | events |  |
| `public.event_anmeldung_aendern` | R | events |  |
| `public.event_anwesenheit_setzen` | R | arbeitsdienst, events |  |
| `public.event_loeschen` | R | events |  |
| `public.event_mein_wartelistenplatz` | R | events |  |
| `public.event_mitglieder_benachrichtigen` | R | events, person, sonstiges |  |
| `public.event_speichern` | R | events |  |
| `public.event_stunden_gutschreiben` | R | arbeitsdienst, events |  |
| `public.event_veroeffentlichen` | R | events |  |
| `public.my_work_duty` | R | arbeitsdienst, beitrag |  |
| `public.my_work_duty_entries` | R | arbeitsdienst |  |
| `public.record_work_duty` | R | arbeitsdienst, person |  |
| `public.remove_work_duty_rule` | R | arbeitsdienst |  |
| `public.upsert_work_duty_rule` | R | arbeitsdienst, beitrag |  |
| `public.work_duty_entries_for` | R | arbeitsdienst |  |
| `public.work_duty_overview` | R | arbeitsdienst, beitrag, person |  |

## Paket 8

| Alt | Art | Tabellen | Neu |
|---|---|---|---|
| `private.alte_benachrichtigungen_loeschen` | H | sonstiges |  |
| `private.anfrage_ip` | H |  |  |
| `private.benachrichtigung_rang` | H |  |  |
| `private.hash_ip` | H |  | `private.ip_hash` (Paket 2) |
| `private.notification_mail_kinds` | H |  |  |
| `private.notification_push_kinds` | H |  |  |
| `private.push_zustellbar` | H | person, sonstiges |  |
| `public.claim_notification_mails` | R | person, sonstiges |  |
| `public.claim_notification_pushes` | R | person, sonstiges |  |
| `public.disable_push_token` | R | sonstiges |  |
| `public.ensure_default_settings` | H | sonstiges |  |
| `public.mark_notifications_read` | R | sonstiges |  |
| `public.my_notifications` | R | sonstiges |  |
| `public.my_unread_notification_count` | R | sonstiges |  |
| `public.push_token_aktiv` | R | sonstiges |  |
| `public.register_push_token` | R | person, sonstiges |  |
| `public.release_notification_mails` | R | sonstiges |  |
| `public.release_notification_pushes` | R | sonstiges |  |
| `public.remove_push_token` | R | sonstiges |  |
| `public.set_setting` | R | sonstiges |  |
| `public.setting_int` | H | sonstiges |  |
| `public.setting_text` | H | sonstiges |  |
| `public.setting_time` | H | sonstiges |  |
