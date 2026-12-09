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
| `private.is_kiosk` | H | sonstiges | `private.ist_theke` (Paket 8: angemeldet mit einem aktiven Gerät aus `kiosk_geraete`) |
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
| `public.set_login_disabled` | R | person | `person_sperren` (Wartelisten räumen entfällt mit Paket 7: Gesperrte rücken nicht nach) |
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
| `private.mail_zustellbar` | H | person | `private.mail_zustellbar` (Paket 8) |
| `private.notification_mail_preference` | H | person | `private.mail_vorliebe` (Paket 8; Merkmal `mailbenachrichtigung` in der Migration) |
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
| `public.ist_testadresse` | R |  | `ist_testadresse` (Paket 8, für den Dienst und die Edge Functions) |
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
| `public.fee_type_overview` | R | arbeitsdienst, beitrag | `beitragsarten_uebersicht` (mit den Pflichtstunden: geltende und nächste Regel aus `arbeitsdienst_regeln`, ergänzt in Paket 7; gepflegt über `arbeitsdienst_regel_speichern` und `arbeitsdienst_regel_entfernen`) |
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
| `private.cent_text` | H |  | `private.betrag_text` |
| `private.decrypt_iban` | H |  | `private.iban_entschluesseln` |
| `private.einziehbar` | H | events, geld, plaetze | `private.forderung_einziehbar` (die Frist einer Veranstaltung oder Buchung kommt über `faellig_ab` aus `private.forderung_anlegen`, Pakete 5 und 7) |
| `private.einzuege_automatisch_abschliessen` | H | geld | `private.lastschriften_einziehen` (eingezogen fünf Bankarbeitstage nach dem Einzugstag statt Abschluss nach 56 Tagen) |
| `private.einzug_automatisch_an` | H | sonstiges | entfällt (Einstellung `einzug.automatisch` über `private.einstellung_wahr`) |
| `private.einzug_automatisch_anlegen` | H | geld, sonstiges | `private.monatslauf_einzug` |
| `private.einzug_forderungen` | H | geld | entfällt (die Auswahl nach Gruppen entfällt, Abschnitt 13; die Forderungen wählt `private.einzug_gruppen`) |
| `private.einzug_protokoll` | H | geld, sonstiges | entfällt (Sammeleintrag über `tcm.protokoll_sammel` in `private.einzug_anlegen` und `private.lastschriften_einziehen`) |
| `private.einzug_pruefe_posten` | H | geld, person | entfällt (von Hand nach der Datei gesperrt in `private.forderung_hand_pruefen`; im Entwurf verlässt die Forderung die Lastschrift) |
| `private.einzug_pruefung` | H | geld, person | `private.einzug_gruppen` |
| `private.einzug_taeglich` | H |  | `private.geld_taeglich` |
| `private.encrypt_iban` | H |  | `private.iban_verschluesseln` |
| `private.fingerprint_iban` | H |  | `private.iban_fingerabdruck` |
| `private.forderung_aus_entwurf` | H | geld | `private.forderung_aus_lastschrift` |
| `private.forderung_gesperrt` | H | geld | `private.forderung_einzugsstand` mit `private.forderung_hand_pruefen` |
| `private.forderung_wem` | H | geld, person | `private.forderung_person_name` |
| `private.gastgebuehr_entfallen` | H | geld | Paket 5: entfällt; die Gastgebühr entsteht erst mit Spielbeginn (`private.gastgebuehren_erzeugen`), danach berichtigt `private.gastgebuehr_abgleichen` |
| `private.guard_collection_date` | T | geld | `private.einzug_schuetzen` (Einzugstag und Stände) |
| `private.guard_prenotification` | T | geld | `private.einzugstag_pruefen` (Frist der Vorabankündigung beim Anlegen) |
| `private.next_mandate_reference` | H | geld, person | `private.naechste_mandatsreferenz` |
| `private.onboarding_status` | H | geld, person, sonstiges | `private.onboarding_schritte` (Paket 2; den Schritt `mandat` ergänzt Paket 4) |
| `private.sepa_mandatstext` | H |  | `private.mandatstext` |
| `private.sync_guest_charges` | H | geld | Paket 5: Lauf `private.gastgebuehren_erzeugen` (ab Spielbeginn) und `private.gastgebuehr_abgleichen` (Berichtigung mit vollen Rechten) |
| `private.waive_guest_charges` | H | geld | Paket 5: entfällt; vor Spielbeginn gibt es keine Gebühr, danach `private.gastgebuehr_abgleichen` |
| `public.add_bank_account` | R | geld, person | `mandat_erteilen` (Konto), `mandat_erfassen` (Verwaltung); eine Bankverbindung entsteht nur mit einem Mandat |
| `public.add_charges_to_debit_batch` | R | geld | entfällt (Einzug von Hand über `einzug_vorbereiten` mit Tag und Arten) |
| `public.announce_charges` | R | geld, sonstiges | `einzug_vorbereiten` (die Vorabankündigung entsteht mit dem Einzug) |
| `public.announceable_charges` | R | geld | `einzug_vorschau` |
| `public.anonymize_member` | R | geld, person | `konto_loeschen_verwaltung` (Paket 2; Bankverbindungen und Mandate leert Paket 4 in `private.konto_loeschen_ausfuehren`) |
| `public.archive_member` | R | events, geld, person, plaetze, sonstiges | `mitgliedschaft_beenden` (Paket 2; was am Austritt hängt, ergänzen die Pakete 3, 5, 7 in `private.austritt_vollziehen`) |
| `public.charge_overview` | R | geld, person | `forderungen_uebersicht` |
| `public.complete_debit_batch` | R | geld | entfällt (der Einzug schließt sich selbst ab: `private.lastschrift_schalten`, `private.lastschriften_einziehen`) |
| `public.create_debit_batch` | R | geld | `einzug_vorbereiten` |
| `public.create_manual_charge` | R | geld, person | `forderung_anlegen` |
| `public.create_my_sepa_mandate` | R | geld, person | `mandat_erteilen` |
| `public.create_sepa_mandate` | R | geld | `mandat_erfassen` |
| `public.deactivate_bank_account` | R | geld | entfällt (ein neues Mandat setzt die alte Bankverbindung inaktiv; `mandat_widerrufen`) |
| `public.debit_batch_candidates` | R | geld, person | `einzug_vorschau` |
| `public.debit_batch_items` | R | geld, person | `einzug` |
| `public.debit_batch_kinds` | R | geld | entfällt (Arten als Parameter von `einzug_vorschau` und `einzug_vorbereiten`) |
| `public.debit_batch_overview` | R | geld | `einzuege_uebersicht` |
| `public.debit_batch_payload` | R | geld, person, sonstiges | `einzug_datei_daten` |
| `public.einzug_gruppen` | R | events, geld | entfällt (die Auswahl nach Gruppen entfällt, Abschnitt 13) |
| `public.einzug_loeschen` | R | geld | `einzug_abbrechen` (ein Einzug wird nie gelöscht) |
| `public.einzug_mitglied_entfernen` | R | geld | `lastschrift_verwerfen` |
| `public.einzug_vorbereiten` | R | geld | `einzug_vorbereiten` (Tag und Arten statt Gruppen) |
| `public.einzug_vorschau` | R |  | `einzug_vorschau` |
| `public.end_membership` | R | geld, person, plaetze | `mitgliedschaft_beenden` (Paket 2) |
| `public.iban_check_digits` | H |  | entfällt (in `private.iban_gueltig`) |
| `public.iban_is_valid` | R |  | `private.iban_gueltig` (kein RPC mehr; `mandat_erteilen` und `mandat_erfassen` prüfen selbst) |
| `public.iban_to_numeric` | H |  | entfällt (in `private.iban_gueltig`) |
| `public.mark_debit_batch_generated` | R | geld | `einzug_datei_vermerken` |
| `public.mark_debit_batch_submitted` | R | geld | `einzug_eingereicht` |
| `public.mein_mandat` | R | geld | `mein_mandat` |
| `public.member_delete_impact` | R | arbeitsdienst, geld, getraenke, plaetze | `konto_loeschen_pruefen` (Paket 2; Belege verhindern das Löschen nicht mehr, sie bleiben ohne Personenbezug; offene Forderungen ergänzt Paket 4 in `private.konto_loeschen_hindernisse`) |
| `public.member_finances` | R | geld | `person_finanzen` |
| `public.mod97` | H |  | entfällt (in `private.iban_gueltig`) |
| `public.move_booking` | R | geld, plaetze, sonstiges | Paket 5: `public.buchung_umsetzen` |
| `public.my_charges` | R | geld, person | `meine_forderungen`, `meine_lastschriften` |
| `public.my_onboarding` | R | beitrag, geld, person | `mein_onboarding` (Paket 2; `mandat_vorschau` ergänzt Paket 4) |
| `public.naechster_einzugstag` | R | sonstiges | `naechster_einzugstag` (immer ein Bankarbeitstag) |
| `public.record_debit_return` | R | geld, sonstiges | `rueckgabe_erfassen`; Klärung auflösen: `rueckgabe_aufloesen` |
| `public.remove_charge_from_debit_batch` | R | geld | entfällt (im Entwurf verlässt eine Forderung die Lastschrift durch Zahlung, Erlass oder Storno; ganze Zahler über `lastschrift_verwerfen`) |
| `public.revoke_sepa_mandate` | R | geld | `mandat_widerrufen` |
| `public.settle_charge_manually` | R | geld | `zahlung_erfassen` |
| `public.settle_charges_manually` | R |  | `zahlungen_erfassen` |
| `public.waive_charge` | R | geld | `forderung_erlassen`; Storno getrennt: `forderung_stornieren` |
| `public.waive_charges` | R |  | `forderungen_erlassen` |

Neu in Paket 4, ohne Vorgänger: `mandat_vorschau`, `zahlen_beenden`, `mandat_sperren`, `mandat_entsperren`, `zahler_setzen`, `forderung_stornieren`, `zahlung_zuruecknehmen`, `lastschrift_verwerfen`, `einzug_datei_verwerfen`, `einzug_abbrechen`, `einzug_abgelehnt`, `rueckgabe_aufloesen`, `monatslauf_jetzt`, `forderung_akte`, `ohne_mandat`, `klaerungen`; in `private`: die Hilfen für IBAN und Mandat (`iban_normalisieren`, `iban_schluessel`, `glaeubiger_vollstaendig`, `laufendes_mandat`, `gueltiges_mandat`, `mandat_anlegen`, `mandat_zum_aendern`, `mandat_ersetzt`, `mandat_lastschriften_beenden`, `mandat_sperren`, `pruefe_ohne_kopf`, `braucht_mandat`, `forderung_zahler`), `einstellung_text`, `einstellung_wahr`, `forderung_anlegen` (auch für die Pakete 5 bis 7), der berechnete Stand (`forderung_stand`, `forderung_einzugsstand`), die Zahlungen (`zahlung_buchen`, `zahlung_von_hand`, `erlass_von_hand`, `zahlung_eingabe_pruefen`, `pflichttext`, `klaerung_nach_hand`), die Bankarbeitstage (`ostersonntag`, `ist_bankarbeitstag`, `naechster_bankarbeitstag`, `bankarbeitstage_nach`, `einzugstag_im_monat`, `fruehester_einzugstag`), der Einzug (`einzug_anlegen`, `einzug_im_stand`, `einzug_summen`, `einzugsstand_wort`, `tag_text`, `lastschrift_schalten`, `lastschrift_entfaellt`, `lastschrift_posten_text`, `verwendungszweck`), die Rückgabe (`rueckgabe_folge_anwenden`, `rueckgabe_weg_pruefen`), die Läufe (`monatslauf`, `monatslauf_vorab` als Erweiterungsstelle für Paket 6, `monatslauf_einzug`, `monatslauf_erinnerung`, `lauf_fehler`, `mandate_erloeschen`, `pflichtmail_arten`), das Lesen (`laufende_lastschrift`, `forderung_zeile`) und die Schutz-Trigger `bankverbindung_schuetzen`, `mandat_schuetzen`, `zahlung_nur_anlegen`, `zahlung_pruefen`, `einzug_schuetzen`, `lastschrift_schuetzen`, `posten_schuetzen`, `rueckgabe_schuetzen`. Ersetzt per `create or replace`: `private.forderung_bezahlt` und `private.forderung_stornieren` (aus Paket 3, jetzt über Zahlungen), `private.onboarding_schritte` (Schritt `mandat`), `public.onboarding_abschliessen` (Name des Schritts), `public.mein_onboarding` (`mandat_vorschau`), `public.ich` (`braucht_mandat`, `hat_mandat`), `private.konto_loeschen_hindernisse` (offene Forderungen), `private.konto_loeschen_ausfuehren` (Mandate widerrufen, IBAN leeren, Verweise auf die Person leeren), `public.beitraege_vorschau` (`ohne_mandat`), `private.zuordnung_setzen` (Korrektur der Beitragsart bei bezahltem Beitrag, mit der neuen Hilfe `private.beitrag_korrektur_melden`). Dazu die Trigger `private.nicht_leeren`, `private.posten_einziehbar` und `private.forderung_betrag_fest`.

## Paket 5

| Alt | Art | Tabellen | Neu |
|---|---|---|---|
| `private.booking_label` | H | plaetze | `private.belegung_text` |
| `private.bookings_spielt_schon` | T | plaetze | `private.belegung_spielt_schon` (Trigger `belegungen_spielt_schon`) |
| `private.buchung_sichtbar` | H | plaetze | `private.belegung_sichtbar` (Mitglieder sehen Mitspieler über die betroffene Person) |
| `private.buchung_stornieren` | H | plaetze, sonstiges | `private.belegung_stornieren` (die eine Stelle für jedes Storno) |
| `private.darf_plaetze` | H | person | `private.darf_plaetze` |
| `private.lk_zahl` | H |  | `private.lk_zahl` |
| `private.open_booking_count` | H | plaetze | `private.offene_buchungen` |
| `private.passt_zur_suche` | H | person | `private.passt_zur_suche` |
| `private.pruefe_spielt_schon` | H |  | `private.pruefe_spielt_schon` |
| `private.series_occurrences` | H |  | `private.serientermine` |
| `private.spielt_schon` | H | plaetze | `private.spielt_schon` |
| `private.suchfilter_leeren` | T |  | `private.suchfilter_leeren` |
| `private.suchfilter_pruefen` | H |  | `private.suchfilter_pruefen` (nur noch `weiblich` und `maennlich`) |
| `public.booking_settings` | R |  | `public.buchungsregeln` (auch für die Theke) |
| `public.booking_types_aktiv` | R | plaetze | `public.belegungsarten_aktiv` |
| `public.cancel_booking` | R | plaetze | `public.buchung_stornieren` (nur Buchungen) und `public.sperrung_aufheben` (Sperrungen) |
| `public.cancel_series_occurrence` | R | plaetze | `public.serientermin_absagen` |
| `public.court_overview` | R | plaetze | `public.plaetze_uebersicht` |
| `public.courts_aktiv` | R | plaetze | `public.plaetze_aktiv` |
| `public.create_blocking` | R | plaetze, sonstiges | `public.sperrung_anlegen` |
| `public.create_booking` | R | person, plaetze, sonstiges | `public.buchung_anlegen` |
| `public.create_series` | R | plaetze, sonstiges | `public.serie_anlegen` |
| `public.day_schedule` | R | person, plaetze | `public.tagesplan` |
| `public.end_series` | R | plaetze | `public.serie_beenden` |
| `public.join_booking` | R | plaetze, sonstiges | `public.buchung_mitspielen` |
| `public.leave_booking` | R | plaetze, sonstiges | `public.buchung_austragen` |
| `public.my_booking_quota` | R |  | `public.mein_kontingent` |
| `public.my_bookings` | R | person, plaetze | `public.meine_buchungen` |
| `public.open_matches` | R | person, plaetze | `public.offene_spiele` |
| `public.preview_series` | R | person, plaetze | `public.serie_vorschau` |
| `public.reorder_courts` | R | plaetze | `public.plaetze_sortieren` |
| `public.series_overview` | R | plaetze | `public.serien_uebersicht` |
| `public.set_court_active` | R | plaetze | `public.platz_aktiv_setzen` |
| `public.set_partner_wanted` | R | plaetze | `public.buchung_suche_setzen` |
| `public.update_blocking` | R | plaetze, sonstiges | `public.sperrung_aendern` |
| `public.update_booking_players` | R | person, plaetze, sonstiges | `public.buchung_mitspieler_setzen` |
| `public.update_series` | R | plaetze, sonstiges | `public.serie_aendern` |
| `public.upsert_booking_type` | R | plaetze | `public.belegungsart_speichern` |
| `public.upsert_court` | R | plaetze | `public.platz_speichern` |

Neu in Paket 5, ohne Vorgänger: `sperrung_aufheben` (Teil von `cancel_booking`); in `private`: `pruefe_platzverwaltung`, `belegung_melden` (die eine Stelle für Benachrichtigungen des Pakets), `belegungen_verdraengen` (die eine Stelle fürs Verdrängen), `einstellung_uhrzeit`, `pruefe_platz_aktiv`, `sperrart`, `plaetze_der_sperrung`, `pruefe_darf_buchen`, `mitspieler_pruefen`, `gaeste_pruefen`, `pruefe_kontingent`, `pruefe_spielzeit`, `pruefe_mindestbesetzung`, `besetzung_vermerken`, `gastgebuehren_erzeugen` (Lauf, pg_cron `gastgebuehren` alle 15 Minuten, Entscheidung vom 09.12.2026), `gastgebuehren_anlegen`, `gastgebuehr_abgleichen` (zusammen ersetzen sie `sync_guest_charges`, `waive_guest_charges`, `gastgebuehr_entfallen`). Ersetzt per `create or replace`: `private.protokollieren` (Sammelmodus nur bei `fremd_oder_sperre`, Tabelle `belegungen`), `private.austritt_vollziehen` (künftige eigene Buchungen stornieren, aus fremden austragen).

## Paket 6

| Alt | Art | Tabellen | Neu |
|---|---|---|---|
| `private.current_drink_price` | H | getraenke | `private.getraenkepreis` (Preis am Berliner Tag) |
| `private.record_purchase` | H | getraenke, person | `private.entnahme_anlegen` (die eine Stelle; Person mit laufender Mitgliedschaft, nicht gesperrt) |
| `public.assign_billing_period` | T | getraenke | entfällt (den Monat setzt `private.entnahme_pruefen` aus `angelegt_am`) |
| `public.close_billing_period` | R | getraenke | entfällt (der Monatslauf rechnet ab: `private.getraenke_abrechnen` über `private.monatslauf_vorab`, von Hand `monatslauf_jetzt`) |
| `public.drink_item_overview` | R | getraenke | `getraenke_uebersicht` |
| `public.drink_menu` | R | getraenke | `getraenkekarte` |
| `public.drink_price_history` | R | getraenke | `getraenkepreis_verlauf` |
| `public.drink_void_window_minutes` | R | sonstiges | entfällt (`stornierbar_bis` je Zeile in `meine_entnahmen`; Einstellung `getraenke.storno_minuten` über `private.getraenke_storno_minuten`) |
| `public.guard_closed_billing_period` | T | getraenke | `private.entnahme_pruefen` (Sperre des abgerechneten Monats, auch beim Verschieben heraus; geteilte Sperre des Monats) |
| `public.my_drink_purchases` | R | getraenke | `meine_entnahmen` |
| `public.my_drink_summary` | R | getraenke | `meine_getraenke_summe` |
| `public.record_drink_purchase` | R |  | `entnahme_buchen` |
| `public.record_drink_purchase_for` | R | sonstiges | `entnahme_buchen_fuer` (Theke und volle Rechte) |
| `public.remove_drink_price` | R | getraenke | `getraenkepreis_entfernen` |
| `public.reorder_drink_items` | R | getraenke | `getraenke_sortieren` |
| `public.set_drink_item_active` | R | getraenke | `getraenk_aktiv_setzen` |
| `public.set_drink_price` | R | getraenke | `getraenkepreis_setzen` |
| `public.upsert_drink_item` | R | getraenke | `getraenk_speichern` |
| `public.void_drink_purchase` | R | getraenke | `entnahme_stornieren` |
| `public.billing_period_overview` | R | geld, getraenke | `getraenkemonate` (aus Paket 4 hierher verschoben; Forderungen über `entnahmen.forderung_id`, auch offene Monate) |
| `public.charge_billing_period` | R | geld, getraenke | entfällt (aus Paket 4 hierher verschoben; `private.getraenkemonat_abrechnen` je Monat im Monatslauf) |
| `public.close_and_charge_billing_period` | R | getraenke | entfällt (aus Paket 4 hierher verschoben; `private.getraenke_abrechnen` über `private.monatslauf_vorab`, von Hand `monatslauf_jetzt`) |

Neu in Paket 6, ohne Vorgänger: `entnahmen_zur_forderung`; in `private`: `monat_text`, `getraenke_storno_minuten`, `getraenkemonat_sperren` (Advisory-Lock je Monat, geteilt beim Schreiben, ausschließlich beim Abrechnen), `entnahme_protokollieren` (Nachtrag und fremdes Storno, ohne Trigger, damit die Theke nicht im Protokoll landet), `entnahmen_leser`, `entnahmen_offen`, `getraenkemonat_abrechnen` (ein Monat) und die Schutz-Trigger `abrechnungsmonat_schuetzen` und `nicht_leeren` auf `entnahmen` und `abrechnungsmonate`. Ersetzt per `create or replace`: `private.monatslauf_vorab` (ruft `private.getraenke_abrechnen`), `private.konto_loeschen_hindernisse` (nicht abgerechnete Entnahmen).

## Paket 7

| Alt | Art | Tabellen | Neu |
|---|---|---|---|
| `private.event_belegt` | H | events | `private.veranstaltung_belegt` |
| `private.event_erinnerung_bei_neuem_schluss` | T |  | `private.veranstaltung_erinnerung_zuruecksetzen` |
| `private.event_erinnerungen` | H | events, person, sonstiges | `private.veranstaltungen_erinnern` (stündlich über pg_cron; nimmt aus, wer in den letzten 24 Stunden `veranstaltung_neu` bekam) |
| `private.event_nachgerueckt_melden` | T | events, sonstiges | `private.anmeldung_nachgerueckt_melden` (kein Trigger mehr; nur aus `private.veranstaltung_nachruecken`) |
| `private.event_nachruecken` | H | events, person | `private.veranstaltung_nachruecken` (nur wer nachrücken kann: laufende Mitgliedschaft, nicht gesperrt) |
| `private.event_schluss` | H |  | `private.veranstaltung_schluss` |
| `private.event_wann` | H |  | `private.veranstaltung_wann` |
| `private.pruefe_event_admin` | H |  | entfällt (die Verwaltung prüft `private.pruefe_volle_rechte`, beim Arbeitseinsatz `private.pruefe_platzverwaltung`; die Mitglieder `private.pruefe_darf_veranstaltungen`: Mitglied und Erlaubnis `veranstaltungen`) |
| `private.stunden_text` | H |  | `private.stunden_text` |
| `private.wartelisten_raeumen` | H | events | entfällt (die Sperre lässt Anmeldungen stehen, Gesperrte rücken nicht nach; der Austritt meldet in `private.austritt_vollziehen` ab) |
| `public.delete_work_duty` | R | arbeitsdienst | `arbeitsstunden_loeschen` |
| `public.event_abmelden` | R | events | `veranstaltung_abmelden` |
| `public.event_admin_abmelden` | R | arbeitsdienst, events | `anmeldung_abmelden` |
| `public.event_admin_aendern` | R | events | `anmeldung_setzen` |
| `public.event_admin_anmelden` | R | events, person | `anmeldung_anlegen` |
| `public.event_anmelden` | R | events | `veranstaltung_anmelden` |
| `public.event_anmeldung_aendern` | R | events | `anmeldung_aendern` |
| `public.event_anwesenheit_setzen` | R | arbeitsdienst, events | entfällt (`arbeitseinsatz_bestaetigen`, `arbeitseinsatz_bestaetigung_zuruecknehmen`) |
| `public.event_loeschen` | R | events | `veranstaltung_loeschen` |
| `public.event_mein_wartelistenplatz` | R | events | `mein_wartelistenplatz` |
| `public.event_mitglieder_benachrichtigen` | R | events, person, sonstiges | `veranstaltung_ankuendigen` (Empfänger über `private.veranstaltung_rundnachricht`) |
| `public.event_speichern` | R | events | `veranstaltung_speichern` |
| `public.event_stunden_gutschreiben` | R | arbeitsdienst, events | entfällt (`arbeitseinsatz_bestaetigen`, `arbeitseinsatz_nachtragen`) |
| `public.event_veroeffentlichen` | R | events | `veranstaltung_veroeffentlichen` |
| `public.my_work_duty` | R | arbeitsdienst, beitrag | `mein_arbeitsdienst` |
| `public.my_work_duty_entries` | R | arbeitsdienst | `meine_arbeitsstunden` |
| `public.record_work_duty` | R | arbeitsdienst, person | `arbeitsstunden_eintragen` |
| `public.remove_work_duty_rule` | R | arbeitsdienst | `arbeitsdienst_regel_entfernen` |
| `public.upsert_work_duty_rule` | R | arbeitsdienst, beitrag | `arbeitsdienst_regel_speichern` (dazu `pflichtstunden_erstes_jahr`) |
| `public.work_duty_entries_for` | R | arbeitsdienst | entfällt (die Verwaltung und die Platzverwaltung lesen `arbeitsstunden`) |
| `public.work_duty_overview` | R | arbeitsdienst, beitrag, person | `arbeitsdienst_uebersicht` |
| `private.event_aenderung_melden` | T | events, geld, sonstiges | `private.veranstaltung_aenderung_melden` (aus Paket 4 hierher verschoben) |
| `private.event_forderung_abgleichen` | H | events, geld | `private.anmeldung_gebuehr_abgleichen` (erst ab dem Schluss, davor gibt es keine Gebühr; bezahlte und in einer Bankdatei bleiben, Nachtrag oder Erstatten über den Unterschied) (aus Paket 4 hierher verschoben) |
| `public.event_absagen` | R | events, geld | `veranstaltung_absagen` (Gebühren über `private.veranstaltung_gebuehren_absagen`) (aus Paket 4 hierher verschoben) |
| `public.event_teilnehmer` | R | arbeitsdienst, events, geld, person | `veranstaltung_teilnehmer` (aus Paket 4 hierher verschoben) |
| `public.event_verwaltung` | R | arbeitsdienst, events, geld | `veranstaltungen_uebersicht` (aus Paket 4 hierher verschoben) |
| `public.events_fuer_mitglied` | R | events, geld | `veranstaltungen_fuer_mich` (aus Paket 4 hierher verschoben) |
| `public.work_duty_settle_year` | R | arbeitsdienst, geld | `arbeitsdienst_abrechnen` (aus Paket 4 hierher verschoben) |
| `public.work_duty_settlement_preview` | R | arbeitsdienst, geld | entfällt (`arbeitsdienst_uebersicht` zeigt den Betrag) (aus Paket 4 hierher verschoben) |

Neu in Paket 7, ohne Vorgänger: `arbeitseinsatz_bestaetigen`, `arbeitseinsatz_bestaetigung_zuruecknehmen`, `arbeitseinsatz_nachtragen`, `arbeitseinsaetze`; in `private`: `anmeldung_pruefen` (Trigger: Stunden nur beim Arbeitseinsatz), `anmeldung_person_pruefen`, `veranstaltung_melden`, `veranstaltung_rundnachricht` (Empfänger der Rundnachrichten), `anmeldung_protokollieren` (ausdrückliche Einträge statt Trigger; eigene Stunden mit `p_auch_selbst`), `veranstaltung_gebuehr_text`, `veranstaltung_erstatten_melden`, `veranstaltungsgebuehren_erzeugen` (Lauf alle 15 Minuten), `veranstaltung_gebuehren_nachholen` (die Gebühren einer Veranstaltung, für den Lauf und für Abmelden oder Austritt zwischen Schluss und Lauf), `veranstaltung_gebuehren_absagen`, `anmeldung_gebuehren` (Gebühren einer Anmeldung mit Klasse bezahlt, einzug, erlassen, offen für den Abgleich), `arbeitsdienst_soll` und `arbeitsdienst_ist` (die einen Stellen), `arbeitsdienst_abgerechnet`, `arbeitsdienst_jahr_sperren` (Advisory-Lock je Jahr für Abrechnung und alle schreibenden RPCs), `arbeitsdienst_regel_pruefen`, `arbeitsdienst_offene_jahre`, `mitgliedschaft_im_jahr`, `dieses_jahr` und der Schutz-Trigger `arbeitsdienst_abrechnung_schuetzen`. Ersetzt per `create or replace`: `private.austritt_vollziehen` (meldet von künftigen Veranstaltungen ab), `private.konto_loeschen_hindernisse` (nicht abgerechneter Arbeitsdienst). Neu angelegt (drop und create, weil der Rückgabetyp wächst): `public.beitragsarten_uebersicht` mit den Pflichtstunden.

## Paket 8

| Alt | Art | Tabellen | Neu |
|---|---|---|---|
| `private.alte_benachrichtigungen_loeschen` | H | sonstiges | `private.benachrichtigungen_aufraeumen` (drei Monate, täglich über pg_cron) |
| `private.anfrage_ip` | H |  | entfällt (die Herkunft kommt nur aus `p_ip` der Edge Function, Paket 2; ein Kopf zählt nicht) |
| `private.benachrichtigung_rang` | H |  | entfällt (Spalte `rang` in `benachrichtigungsarten`) |
| `private.hash_ip` | H |  | `private.ip_hash` (Paket 2) |
| `private.notification_mail_kinds` | H |  | entfällt (Spalte `mail` in `benachrichtigungsarten`) |
| `private.notification_push_kinds` | H |  | entfällt (Spalte `push` in `benachrichtigungsarten`) |
| `private.push_zustellbar` | H | person, sonstiges | `private.push_zustellbar` |
| `public.claim_notification_mails` | R | person, sonstiges | `mails_abholen` (nur der Dienst) |
| `public.claim_notification_pushes` | R | person, sonstiges | `pushes_abholen` (nur der Dienst) |
| `public.disable_push_token` | R | sonstiges | `push_geraet_stilllegen` (nur der Dienst) |
| `public.ensure_default_settings` | H | sonstiges | entfällt (Startwerte stehen in den Migrationen; der Seed leert `einstellungen` nicht) |
| `public.mark_notifications_read` | R | sonstiges | `benachrichtigungen_gelesen` |
| `public.my_notifications` | R | sonstiges | `meine_benachrichtigungen` |
| `public.my_unread_notification_count` | R | sonstiges | `meine_ungelesenen` |
| `public.push_token_aktiv` | R | sonstiges | `push_geraet_aktiv` |
| `public.register_push_token` | R | person, sonstiges | `push_geraet_anmelden` |
| `public.release_notification_mails` | R | sonstiges | `mails_freigeben` (nur der Dienst, innerhalb einer Stunde) |
| `public.release_notification_pushes` | R | sonstiges | `pushes_freigeben` (nur der Dienst, innerhalb einer Stunde) |
| `public.remove_push_token` | R | sonstiges | `push_geraet_abmelden` |
| `public.set_setting` | R | sonstiges | `einstellungen_setzen` (mehrere auf einmal, alles oder nichts, mit Grenzen) |
| `public.setting_int` | H | sonstiges | `private.einstellung_zahl` (Paket 1) |
| `public.setting_text` | H | sonstiges | `private.einstellung_text` (Paket 1) |
| `public.setting_time` | H | sonstiges | `private.einstellung_uhrzeit` (Paket 1) |

Neu in Paket 8, ohne Vorgänger: die Tabellen `kiosk_geraete`, `benachrichtigungsarten` und `push_geraete`; `kiosk_geraet_anlegen`, `kiosk_geraet_speichern`, `kiosk_geraet_aktiv_setzen`, `kiosk_geraete`, `theke_melden`, `benachrichtigungsart_setzen`; in `private`: `theke_geraet` (das Gerät der Anmeldung), `kiosk_geraet_pruefen` (Name und Ort eines Geräts; dass ein Konto nicht zugleich Gerät und Person ist, sichern `kiosk_geraet_anlegen` und `anmeldung_verknuepfen` mit einer gemeinsamen Sperre), `einstellung_pruefen`, `protokoll_aufraeumen` (monatlich, Aufbewahrung `protokoll.aufbewahrung_tage`), `mail_vorliebe`, `push_geraete_beim_loeschen` (Trigger: mit `geloescht_am` gehen die Geräte), `versand_anstossen` (pg_net an die Edge Functions, Ziel und Schlüssel aus dem Vault), `nachricht_empfaenger` (Umleitung an den Vertreter). Ersetzt per `create or replace`: `private.ist_theke`, `private.pflichtmail_arten` (liest den Katalog), `private.benachrichtigen` (Umleitung an den Vertreter; keine Doppel in einer Transaktion; handelt der Vertreter selbst, entsteht nichts, außer bei der Pflichtmail), `private.belegung_melden`, `private.veranstaltung_melden`, `private.veranstaltung_rundnachricht`, `private.entnahme_anlegen` und `public.entnahme_stornieren` (Gerät an der Entnahme), `private.onboarding_schritte` und `public.mein_onboarding` (Schritt `einstellungen`), `public.anmeldung_verknuepfen` (weist Thekenanmeldungen ab). Neu angelegt (drop und create): `public.entnahmen_zur_forderung` (mit dem Gerät).

Nachbesserungen (`20270101002800_nachbesserungen.sql`, Entscheidungen vom 09.12.2026): neu `private.ohne_doppel`; per `create or replace` `public.zahlungen_erfassen` und `public.forderungen_erlassen` (eine doppelte Id zählt einmal), `private.person_eingabe` (Notfallkontakt nur mit Name und Telefon), `private.vertreter_von` (feste Reihenfolge).

Damit hat jede der 293 alten Funktionen einen Nachfolger oder den Vermerk „entfällt“.
