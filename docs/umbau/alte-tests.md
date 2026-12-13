# Alte Tests: was aus ihnen geworden ist

Bis Paket 1 lagen die pgTAP-Tests vor dem Umbau unter `supabase/tests/alt/`. Jedes Paket hat seinen Teil übersetzt zurückgeholt. Paket 8 hat den Rest eingeordnet und den Ordner gelöscht. Den alten Stand zeigt `origin/main`.

Diese Tabelle nennt die 307 Testfunktionen, die zu Beginn von Paket 8 noch in `alt/` lagen. Jede ist genau einer von drei Fällen zugeordnet:

| Ergebnis | Bedeutung | Anzahl |
|---|---|---|
| schon getestet | Ein Test aus den Paketen 1 bis 8 prüft dieselbe Regel. | 162 |
| übernommen | Paket 8 hat einen Test ergänzt oder einen vorhandenen erweitert. | 69 |
| entfällt | Die Regel gibt es nach der Spezifikation nicht mehr; der Grund steht in der Zeile. | 76 |

Die Zahl vor dem Testnamen ist die Nummer der neuen Testdatei, etwa 28 für `28_benachrichtigungen.sql`. „Teil 4, 2.1“ verweist auf `docs/umbau/04-geld.md`, Abschnitt 2.1.

| alt | Testfunktion | Ergebnis | wo jetzt, oder warum nicht |
|---|---|---|---|
| 01 | `test_doppelte_forderung_wird_verhindert` | schon getestet | 08 `test_doppelte_forderung_wird_verhindert` |
| 01 | `test_mandat_nicht_vor_unterschrift_benutzt` | schon getestet | 13 `test_einzug_vorschau_gruende` („Das Mandat ist erst nach dem Abbuchungstag erteilt.“). Die alte Tabellenregel `last_used_on >= signed_on` gibt es nicht mehr. Die Regel steckt jetzt in `private.gueltiges_mandat` (`erteilt_am <= tag`, Teil 4, 2.2) |
| 01 | `test_mitglied_hat_keinen_zahler` | entfällt | Zahler gibt es wieder: `mitgliedschaften.zahler_id` (Zielbild Tabelle `mitgliedschaften`; Teil 1, 2.3 und 3.3); geprüft in 02 `test_zahler` und 11 `test_zahler_setzen` |
| 02 | `test_kiosk_kann_buchen_aber_nichts_lesen` | übernommen | 26 `test_theke_liest`, `test_theke_verzeichnis_kuenftiger_austritt` |
| 02 | `test_mitglied_kann_login_nicht_loesen` | schon getestet | 01 `test_kein_direkter_schreibzugriff` (update personen), 03 `test_person_aendern` (`auth_user_id` → 22023) |
| 02 | `test_mitglied_kann_sich_keine_rolle_geben` | schon getestet | 01 `test_kein_direkter_schreibzugriff` (rollen), 03 `test_rolle_setzen` („Ein Mitglied gibt sich keine Rolle“) |
| 02 | `test_rls_admin_sieht_bankdaten` | schon getestet | 11 `test_mandate_tabellen_lesen` |
| 02 | `test_rls_anon_sieht_nichts` | schon getestet | 01 `test_anon_sieht_nichts`, 15 `test_tabellen_anon_und_schreiben` |
| 02 | `test_rls_auf_allen_tabellen` | schon getestet | 01 `test_rls_auf_allen_tabellen` |
| 02 | `test_rls_decrypt_iban_nicht_aufrufbar` | schon getestet | 01 `test_private_nur_fuer_policies`: Die Liste der erlaubten Funktionen enthält `iban_entschluesseln` nicht |
| 02 | `test_rls_eltern_sehen_kind_nicht` | entfällt | Umgekehrt entschieden: Über die Vertretung sieht der Elternteil das Kind, als Zahler auch dessen Abrechnung (Teil 1, 2.5, 3.3 und 5). Das Gegenteil prüfen 02 `test_sichtbarkeit_personen` und `test_zahler` |
| 02 | `test_rls_fremde_mitgliedsdaten_unsichtbar` | schon getestet | 02 `test_sichtbarkeit_personen` |
| 02 | `test_rls_iban_spalte_gesperrt` | schon getestet | 11 `test_mandate_tabellen_lesen` (`iban_verschluesselt`, `iban_fingerabdruck` → 42501) |
| 04 | `test_admin_braucht_rpc_fuer_trainerflag` | entfällt | `is_trainer` entfällt (Teil 1, 2.4). Kein direktes Schreiben auch für den Vorstand: 01 `test_kein_direkter_schreibzugriff` |
| 04 | `test_admin_kann_merkmal_setzen` | schon getestet | 04 `test_merkmale_verwaltung` |
| 04 | `test_admin_kann_sich_nicht_selbst_archivieren` | übernommen | 03 `test_person_sperren`, 07 `test_eigene_mitgliedschaft_nicht_beenden` |
| 04 | `test_admin_kann_sich_nicht_selbst_loeschen` | schon getestet | 07 `test_konto_loeschen_verwaltung` („Das eigene Konto nicht über die Verwaltung“) |
| 04 | `test_admin_ohne_login_nicht_moeglich` | schon getestet | 03 `test_rolle_setzen` („Ohne Zugang wird niemand Vorstand“) |
| 04 | `test_aenderungsprotokoll_erfasst_adminaenderung` | schon getestet | 01 `test_protokoll_haelt_urheber_fest` |
| 04 | `test_aenderungsprotokoll_erfasst_selbstpflege` | schon getestet | 01 `test_protokoll_haelt_urheber_fest`. Derselbe Trigger, dort als Vorstand. Den Urheber liest der Trigger aus `handelnde_person()`, unabhängig davon, wer aufruft |
| 04 | `test_aenderungsprotokoll_ohne_iban` | schon getestet | 11 `test_protokoll_ohne_iban` |
| 04 | `test_alter_antrag_uebertraegt_alles` | entfällt | Das neue Antragsmodell hat diese Spalten nicht. Vertretung und Einwilligungen entstehen bei der Annahme bzw. im Onboarding (Teil 2, 2.5 und Abschnitt 4) |
| 04 | `test_anon_kann_antrag_stellen` | schon getestet | 03 `test_rpcs_rechte` (`antrag_beginnen` nur für `service_role`), 05 `test_antrag_regeln` („Nur der Antragsdienst…“), 05 `test_antrag_familie`. `submit_membership_application` entfällt (`funktionen.md`) |
| 04 | `test_anon_kommt_nicht_an_die_tabelle` | schon getestet | 01 `test_kein_schreibrecht_fuer_clients` (anon hat nur SELECT auf `rechtstexte`) |
| 04 | `test_anonymisieren_behaelt_forderung` | schon getestet | 07 `test_konto_loeschen`, 14 `test_konto_loeschen_geld`. „Archiviert“ ist E (Zielbild „Sperre“) |
| 04 | `test_anonymisieren_loescht_merkmale` | schon getestet | 07 `test_konto_loeschen` |
| 04 | `test_antraege_nur_fuer_admins` | übernommen | 05 `test_antraege_lesen` |
| 04 | `test_antrag_ablehnen_und_spam` | schon getestet | 05 `test_antrag_einzeln_entscheiden` (Hinweis), `test_antrag_spam`, `test_antraege_aufraeumen` (Spam bleibt 30 Tage) |
| 04 | `test_antrag_annehmen_erzeugt_mitglied` | schon getestet | 05 `test_antrag_familie`, `test_antrag_annehmen_angaben`, `test_antrag_regeln` (Anrede). Den Notfallkontakt nimmt das Formular als unbekanntes Feld nicht an |
| 04 | `test_antrag_braucht_pflichtangaben` | übernommen | 05 `test_antrag_name_und_adresse` |
| 04 | `test_antrag_ignoriert_fremde_felder` | entfällt | Umgekehrt: Ein unbekannter Schlüssel wird abgewiesen (Teil 2, Pflichtpunkt 4; 05 `test_antrag_regeln`) |
| 04 | `test_antrag_nimmt_einwilligungen_nicht_mehr_an` | schon getestet | 05 `test_antrag_regeln` (unbekanntes Feld wird abgewiesen) |
| 04 | `test_antrag_verraet_keine_bestehende_mail` | übernommen | 05 `test_antrag_adresse_eines_mitglieds` |
| 04 | `test_antrag_zweimal_annehmen_wird_abgewiesen` | schon getestet | 05 `test_antrag_einzeln_entscheiden` („Zweimal entscheiden geht nicht“) |
| 04 | `test_archivieren_beendet_und_widerruft_mandat` | entfällt | Einen Stand „archiviert“ gibt es nicht mehr (Zielbild „Sperre“; Teil 2, 7.4). Der Austritt widerruft kein Mandat (Teil 2, 7.3; Teil 4, Abschnitt „Austritt“). Beenden selbst: 07 `test_mitgliedschaft_beenden` |
| 04 | `test_archivieren_laesst_forderungen_stehen` | entfällt | `mitgliedschaft_beenden` hat keine Bestätigung. Offene Forderungen gehen in den nächsten Einzug (Teil 4, „Austritt“). Forderungen werden nie gelöscht (Teil 4) |
| 04 | `test_bank_rpcs_nur_fuer_admins` | schon getestet | Fremde Finanzen: 14 `test_geld_rpcs_nur_volle_rechte` (`person_finanzen`), `test_lesen_zahler_und_fremder`. „Nicht selbst eintragen“ ist E: Die Person erteilt ihr Mandat selbst (`mandat_erteilen`, Teil 4, 4.3) |
| 04 | `test_bankverbindung_anlegen` | schon getestet | 11 `test_mandat_erteilen`. Eine Bankverbindung entsteht nur noch mit einem Mandat (`funktionen.md`) |
| 04 | `test_beitragsart_entfernen` | schon getestet | 08 `test_zuordnen_wechsel` (`beitragszuordnung_entfernen`, nur künftige) |
| 04 | `test_beitragsart_zuordnen_mit_preis` | schon getestet | 08 `test_zuordnen_erste`, `test_beitragszuordnungen_und_mein_beitrag` |
| 04 | `test_benutzte_option_wird_deaktiviert_nicht_geloescht` | übernommen | 04 `test_merkmale_mehrfach_und_pflege` |
| 04 | `test_eltern_duerfen_merkmal_fuers_kind_nicht_setzen` | entfällt | Umgekehrt entschieden: Der Elternteil setzt die Einwilligung für das Kind (Teil 2, Pflichtpunkt 14; 04 `test_merkmal_einwilligung_kind`) |
| 04 | `test_familienkonto_bei_zwei_mitgliedern_erlaubt` | übernommen | 11 `test_mandat_konto_je_person`, 13 `test_gleiche_iban_zwei_zahler` |
| 04 | `test_gleiche_iban_zweimal_wird_erkannt` | schon getestet | 11 `test_mandat_ersetzen` („dieselbe Bankverbindung“). Statt eines Fehlers wird die vorhandene genommen (Teil 4, 4.3 Schritt 6) |
| 04 | `test_ip_wird_nur_gehasht_abgelegt` | schon getestet | 05 `test_antrag_grenze_rechner` („nicht im Klartext“) |
| 04 | `test_kern_rpcs_nur_fuer_admins` | schon getestet | 03 `test_person_aendern_verwaltung`, `test_rolle_setzen`; 07 `test_mitgliedschaft_beenden`, `test_konto_loeschen_verwaltung`. Die Vorschau `konto_loeschen_pruefen` gilt nur für die betroffene Person (07 `test_konto_loeschen_hindernisse`) |
| 04 | `test_konto_mit_aktivem_mandat_nicht_stilllegbar` | entfällt | `deactivate_bank_account` entfällt. Stillgelegt wird nur, wenn ein neues Mandat die Bankverbindung ersetzt (`funktionen.md`; Teil 4, 2.1 und 4.3) |
| 04 | `test_letzter_admin_behaelt_rolle` | schon getestet | 03 `test_rolle_letzte_person_mit_vollen_rechten` |
| 04 | `test_loeschen_braucht_richtigen_nachnamen` | schon getestet | 07 `test_konto_loeschen` („Ohne Nachnamen nicht“). `konto_loeschen_verwaltung` verlangt stattdessen einen Grund (Teil 2, 7.5) |
| 04 | `test_loeschen_hinterlaesst_protokolleintrag` | schon getestet | 07 `test_konto_loeschen`, `test_konto_loeschen_verwaltung` (Ereignis `konto_geloescht` mit Grund und Urheber). Der Name bleibt bewusst nicht stehen (Teil 2, 7.5 Schritte 5 und 8, Entscheidung „Protokoll beim Löschen“) |
| 04 | `test_loeschen_mit_forderung_wird_abgewiesen` | schon getestet | 14 `test_konto_loeschen_hindernisse_geld` (offene Forderungen hindern). Bezahlte bleiben als Belege: 14 `test_konto_loeschen_geld` (Teil 4, „Konto löschen“) |
| 04 | `test_loeschen_ohne_historie_funktioniert` | entfällt | Es wird nichts mehr hart gelöscht. `delete_member` und `anonymize_member` gehen in `konto_loeschen_verwaltung` auf (Teil 2, 7.5; `funktionen.md`) |
| 04 | `test_login_state_erklaert_warum_nicht` | schon getestet | 03 `test_person_fuer_anmeldung_und_stand` („Ohne E-Mail-Adresse gibt es keinen Zugang.“) |
| 04 | `test_login_verwaltung_nur_fuer_admins` | schon getestet | 03 `test_anmeldung_verknuepfen`, `test_person_fuer_anmeldung_und_stand` (jetzt nur `service_role`), `test_person_sperren` |
| 04 | `test_mandat_erteilen_und_widerrufen` | schon getestet | 11 `test_mandat_erteilen`, `test_mandat_widerrufen_sperren`. FRST entfällt (Teil 4, 2.2 „Kein Sequenztyp“) |
| 04 | `test_mandat_fuer_fremdes_konto_abgewiesen` | übernommen | 11 `test_mandat_konto_je_person` (Fremdschlüssel, 23503) |
| 04 | `test_merkmal_braucht_beschreibung` | übernommen | 04 `test_merkmalsarten_pflegen`, `test_merkmale_mehrfach_und_pflege` (Form des Schlüssels) |
| 04 | `test_merkmal_mit_multiple_false_ersetzt_wert` | schon getestet | 04 `test_merkmal_setzen` („Ein einzelnes Merkmal wird ersetzt“) |
| 04 | `test_merkmal_mit_multiple_haelt_beide` | übernommen | 04 `test_merkmale_mehrfach_und_pflege` |
| 04 | `test_merkmal_ungueltiger_wert_wird_abgewiesen` | schon getestet | 04 `test_merkmal_setzen` |
| 04 | `test_merkmale_nur_fuer_admins_pflegbar` | schon getestet | 04 `test_merkmalsarten_pflegen` |
| 04 | `test_merkmalsart_nicht_aenderbar_wenn_benutzt` | übernommen | 04 `test_merkmale_mehrfach_und_pflege` |
| 04 | `test_mitglied_anlegen_braucht_namen` | schon getestet | 03 `test_person_anlegen` |
| 04 | `test_mitglied_anlegen_erzeugt_mitgliedschaft_und_rolle` | schon getestet | 03 `test_person_anlegen`. Die Rolle `member` entfällt (Teil 1, 2.4), dort wird deshalb „keine Rolle“ geprüft |
| 04 | `test_mitglied_anlegen_nur_admin` | schon getestet | 03 `test_person_anlegen` |
| 04 | `test_mitglied_darf_einwilligung_selbst_setzen` | übernommen | 04 `test_einwilligung_widerrufen` |
| 04 | `test_mitglied_darf_lk_nicht_setzen` | schon getestet | Direktes UPDATE: 01 `test_kein_direkter_schreibzugriff`. Spielrecht nur mit vollen Rechten: 03 `test_mitgliedschaft_aendern` („…auch seine eigene Mitgliedschaft nicht“). LK selbst über eine RPC ging schon bisher (`save_my_tennis`) und geht jetzt über `person_aendern` (Teil 1, 4.1) |
| 04 | `test_mitglied_darf_notfallkontakt_aendern` | schon getestet | 03 `test_person_aendern` |
| 04 | `test_mitglied_darf_trainerflag_nicht_setzen` | entfällt | `is_trainer` entfällt ersatzlos (Teil 1, 2.4) |
| 04 | `test_mitglied_kann_fremdes_merkmal_nicht_setzen` | schon getestet | 04 `test_merkmal_setzen` (Fremder mit Kopf, `t_intern`) |
| 04 | `test_mitglied_sieht_eigene_finanzen` | schon getestet | 11 `test_mein_mandat` (iban_ende) |
| 04 | `test_mitgliedschaft_beenden_und_wieder_aufnehmen` | schon getestet | 07 `test_mitgliedschaft_beenden`, `test_austritt`, `test_zugang_wiedereintritt_ohne_alte_rollen`, 05 `test_antrag_wiedereintritt`. Den Status aktiv/inaktiv gibt es nicht mehr (Teil 1, 2.3) |
| 04 | `test_mitgliedsnummer_ist_eindeutig` | schon getestet | 03 `test_mitgliedsnummer_ist_eindeutig` |
| 04 | `test_moddatetime_erzeugt_keinen_leereintrag` | schon getestet | 01 `test_protokoll_ohne_leereintrag` |
| 04 | `test_protokoll_fuer_mitglieder_gesperrt` | schon getestet | 01 `test_protokoll_nur_volle_rechte` |
| 04 | `test_protokoll_ist_fuer_mitglieder_nicht_schreibbar` | schon getestet | 01 `test_kein_direkter_schreibzugriff` (protokoll) |
| 04 | `test_ratelimit_greift_bei_gleicher_herkunft` | schon getestet | 05 `test_antrag_grenze_rechner` |
| 04 | `test_rolle_mitglied_nicht_entziehbar` | entfällt | Die Rolle `member` entfällt (Teil 1, 2.4) |
| 04 | `test_sonderbetrag_ueberschreibt_preis` | entfällt | Entfällt (Teil 3, Tabelle „bisher/neu“ und Abschnitt „Abweichender Betrag“; Zielbild `beitragszuordnungen`) |
| 04 | `test_startwerte_ueberleben_das_zuruecksetzen` | übernommen | 30 `test_gelesene_einstellungen_vorhanden` |
| 04 | `test_ungueltige_iban_wird_abgewiesen` | schon getestet | 11 `test_iban_gueltig`, `test_mandat_erteilen_abgewiesen` |
| 04 | `test_update_member_leert_bei_leerem_text` | schon getestet | 03 `test_person_aendern` („leer wird null“). Derselbe Code `private.person_schreiben` wie in der Verwaltung |
| 04 | `test_update_member_lehnt_unbekanntes_feld_ab` | schon getestet | 03 `test_person_aendern_verwaltung`. Der Trainer-Teil ist E (Teil 1, 2.4) |
| 04 | `test_vorletzter_admin_darf_abgeben` | schon getestet | 03 `test_rolle_letzte_person_mit_vollen_rechten` |
| 04 | `test_zahler_zuweisen_gibt_es_nicht_mehr` | entfällt | Den Zahler gibt es wieder (Teil 1, 2.3; Teil 4, `zahler_setzen`), getestet in 11 `test_zahler_setzen` |
| 04 | `test_zugang_nicht_selbst_sperren` | schon getestet | 03 `test_person_sperren` |
| 04 | `test_zugang_nicht_zweimal_vergeben` | schon getestet | 03 `test_anmeldung_verknuepfen` |
| 04 | `test_zugang_verbinden` | schon getestet | 03 `test_anmeldung_verknuepfen` |
| 04 | `test_zweite_laufende_mitgliedschaft_abgewiesen` | schon getestet | 02 `test_mitgliedschaften_ohne_ueberschneidung` |
| 04 | `test_zweiter_antrag_gleicher_mail_still` | schon getestet | 05 `test_antrag_bestaetigen` (letzter Punkt) |
| 04 | `test_zweites_aktives_mandat_per_insert_abgewiesen` | schon getestet | 11 `test_mandat_und_bankverbindung_unveraenderlich` (23505) |
| 04 | `test_zweites_aktives_mandat_wird_abgewiesen` | schon getestet | 11 `test_mandat_ersetzen` (das neue ersetzt das alte, Teil 4, 4.3), `test_mandat_widerrufen_sperren` |
| 05 | `test_my_notifications_nur_eigene` | übernommen | 28 `test_meine_benachrichtigungen`, `test_gelesen` |
| 05 | `test_ungelesen_zaehler_nur_eigene` | übernommen | 28 `test_meine_benachrichtigungen`, `test_gelesen` |
| 09 | `test_mail_admin_darf_anstossen` | entfällt | Teil 8, 6.1 und 12: nur der Dienst; der Handanstoß geht über die Edge Function (Phase 2) |
| 09 | `test_mail_altes_bleibt_ungesendet` | schon getestet | 28 `test_mail_zustellbar`, 29 `test_alte_pflichtmail_verfaellt_nicht` |
| 09 | `test_mail_freigeben_erlaubt_neuen_versuch` | schon getestet | 29 `test_mails_freigeben` (neu nur innerhalb einer Stunde) |
| 09 | `test_mail_kein_doppelversand` | schon getestet | 29 `test_mails_abholen` („Ein zweiter Lauf …“) |
| 09 | `test_mail_nicht_an_testadresse` | schon getestet | 28 `test_mail_zustellbar`, 29 `test_mails_abholen` |
| 09 | `test_mail_nur_dienst_oder_admin` | schon getestet | 29 `test_abholen_rechte`; der Admin ist jetzt abgewiesen (Teil 8, 6.1) |
| 09 | `test_mail_ohne_adresse_wird_abgehakt` | schon getestet | 28 `test_mail_zustellbar` („ohne Adresse: nie“), 29 `test_unzustellbare_pflichtmail` |
| 09 | `test_mail_unwichtige_art_bleibt_liegen` | schon getestet | 29 `test_mails_abholen`, `test_unzustellbares_belegt_keinen_platz`. Neu wird sie verworfen statt liegen gelassen (Teil 8, 6.1) |
| 09 | `test_mail_wahl_keine_und_alle` | schon getestet | 28 `test_mail_zustellbar` |
| 09 | `test_mail_wichtige_art_wird_geliefert` | schon getestet | 29 `test_mails_abholen` |
| 09 | `test_mail_wird_je_empfaenger_gebuendelt` | schon getestet | 29 `test_mails_abholen` |
| 09 | `test_testadressen_erkannt` | schon getestet | 28 `test_ist_testadresse` |
| 11 | `test_beitragsart_code_nur_einmal` | schon getestet | `test_beitragsart_speichern` (08) |
| 11 | `test_beitragsforderung_geht_an_das_mitglied` | entfällt | 04-geld §1 („jeder zahlt selbst → der Elternteil zahlt“), §3 (Zahler einer Forderung). Die neue Regel prüft `test_zahler_der_lastschrift` (13) |
| 11 | `test_beitragslauf_nur_admin` | schon getestet | `test_beitraege_rpcs_nur_volle_rechte` (08, `beitraege_nachziehen_jetzt`) |
| 11 | `test_eingereichte_forderung_nicht_erlassbar` | schon getestet | `test_von_hand_lastschrift` (13, „im_einzug: Erlass“) |
| 11 | `test_erlassene_forderung_kann_neu_entstehen` | entfällt | 04-geld §1 („Erlass ist eine Zahlung“), Entscheidung 3; 03-beitraege Z. 298 |
| 11 | `test_fee_type_overview_zeigt_folgejahr` | schon getestet | `test_beitragsarten_uebersicht` (08) |
| 11 | `test_fehlender_preis_bricht_den_lauf_ab` | entfällt | 03-beitraege §1 Z. 30 und §8 Nr. 5: die Zuordnung wird übersprungen. Neu geprüft in `test_lauf_fehlender_preis` (10) |
| 11 | `test_manuelle_forderung_braucht_beschreibung` | schon getestet | `test_forderung_anlegen` (12) |
| 11 | `test_manuelle_forderung_geht_an_das_mitglied` | entfällt | wie oben, 04 §1 und §3. `person_id` prüft `test_forderung_anlegen` (12) |
| 11 | `test_mitglied_sieht_eigene_forderung` | schon getestet | `test_ruecklastschrift_grund_nicht_beim_mitglied`, `test_lesen_zahler_und_fremder` (14, `meine_forderungen`) |
| 11 | `test_preis_nach_berechnung_gesperrt` | schon getestet | `test_preissperre`, `test_preissperre_erlaubt` (08) |
| 11 | `test_sonderbetrag_gilt_im_beitragslauf` | entfällt | 03-beitraege §1 Z. 27: „Sonderbetrag entfällt; Beitragsart mit Preis 0“ |
| 11 | `test_zweiter_beitragslauf_erzeugt_nichts` | schon getestet | `test_lauf_je_mitgliedschaft_eine_forderung` (10_beitragslauf) und `test_doppelte_forderung_wird_verhindert` (08_beitraege, der Index) |
| 12 | `test_ankuendigung_braucht_eine_auswahl` | entfällt | 04 §13: „Einzug von Hand: Tag und auf Wunsch Arten; die Auswahl nach Gruppen entfällt“; leere Arten heißen alle (§2.4) |
| 12 | `test_ankuendigung_buendelt_je_mitglied` | schon getestet | `test_vorabankuendigung` (13: 55,50 € in einer Nachricht), `test_einzug_anlegen` (13) |
| 12 | `test_ankuendigung_ist_eine_mailart` | übernommen | 28 `test_katalog_kanaele` (Pflichtmail), `test_mail_zustellbar` |
| 12 | `test_ankuendigung_nur_admin` | schon getestet | `test_einzug_rpcs_nur_volle_rechte` (13, `einzug_vorbereiten`) |
| 12 | `test_ankuendigung_setzt_die_felder` | übernommen | 13 `test_ankuendigung_fest` |
| 12 | `test_bezahlte_forderung_wird_nicht_angekuendigt` | übernommen | 13 `test_einzug_nur_einziehbare` |
| 12 | `test_zu_frueher_einzug_abgewiesen` | schon getestet | `test_einzugstag_abgewiesen` (13) |
| 12 | `test_zweite_ankuendigung_ist_folgenlos` | schon getestet | `test_einzug_anlegen` (13, „Ein zweiter Einzug findet nichts“), `test_eine_lebende_lastschrift` (13). Dass `angekuendigt_am` fest bleibt, prüft `test_ankuendigung_fest` (13) |
| 13 | `test_arbeitsdienst_wird_angekuendigt_und_eingezogen` | übernommen | 13 `test_einzug_nach_arten` |
| 13 | `test_drei_kinder_gleiche_iban_ergeben_drei_lastschriften` | übernommen | 13 `test_gleiche_iban_zwei_zahler` (Kinder zahlen nicht selbst, Teil 4, 1) |
| 13 | `test_einreichen_haelt_das_mandat_am_leben` | entfällt | Entscheidung 7 (04 §13): erst mit „eingezogen“. Neu geprüft in `test_zuletzt_genutzt_erst_eingezogen` (14) |
| 13 | `test_einzug_nicht_vor_angekuendigtem_tag` | entfällt | Ankündigung und Einzug sind dieselbe Lastschrift mit dem Einzugstag des Einzugs (04 §6.2; „zwei Einzugswege → einer“) |
| 13 | `test_entwurf_nicht_einreichbar` | schon getestet | `test_datei_vermerken_verwerfen` (13) |
| 13 | `test_erloschenes_mandat_faellt_heraus` | übernommen | 14 `test_erloschenes_mandat_im_einzug` |
| 13 | `test_erzeugter_lauf_ist_unveraenderlich` | schon getestet | `test_datei_vermerken_verwerfen` (13). Die Forderung bleibt bis „eingereicht“ angekündigt (04 §1, Teil der alten Regel entfällt) |
| 13 | `test_faelligkeit_nicht_vorziehbar` | entfällt | Keine RPC ändert `einzugstag`, und Clients schreiben nicht in die Tabelle (Entscheidung 12 in Teil 8) |
| 13 | `test_falsche_summe_wird_abgewiesen` | schon getestet | `test_datei_vermerken_verwerfen` (13) |
| 13 | `test_frist_ist_nicht_zu_umgehen` | schon getestet | `test_einzugstag_abgewiesen`, `test_einzug_tabellen_lesen` (13: kein Schreibrecht); Entscheidung 12 in Teil 8 |
| 13 | `test_keine_direkten_schreibrechte` | schon getestet | `test_einzug_tabellen_lesen` (13), `test_kein_schreibrecht_fuer_clients` (01) |
| 13 | `test_kennung_bleibt_kurz_und_eindeutig` | schon getestet | `test_einzug_anlegen` (Regex `TCM-<12>-<12>`, also 29 Zeichen) und der eindeutige Index auf `kennung` |
| 13 | `test_lauf_nur_fuer_beitraege` | übernommen | 13 `test_einzug_nach_arten` |
| 13 | `test_lauf_ohne_arten_abgewiesen` | entfällt | 04 §2.4: `arten` leer heißt alle |
| 13 | `test_leerer_lauf_ergibt_keine_datei` | schon getestet | `test_einzug_anlegen` (ohne Lastschrift kein Einzug), `test_datei_mandat_ungueltig` (ein leerer Einzug wird abgebrochen) |
| 13 | `test_mandat_traegt_beitrag_und_getraenke` | schon getestet | `test_einzug_anlegen` (13, Beitrag und Veranstaltung, 5500 in einer Lastschrift) |
| 13 | `test_mehrere_posten_ergeben_eine_lastschrift` | schon getestet | `test_einzug_anlegen` (13) |
| 13 | `test_mindestbetrag_gilt_je_mitglied` | übernommen | 13 `test_mindestbetrag_je_zahler` |
| 13 | `test_ohne_mandat_kein_einzug` | schon getestet | `test_einzug_anlegen`, `test_einzug_vorschau_gruende` (13) |
| 13 | `test_payload_liefert_alles_fuer_die_datei` | übernommen | 13 `test_datei_daten_vollstaendig` |
| 13 | `test_payload_nur_admin` | schon getestet | `test_datei_daten`, `test_einzug_rpcs_nur_volle_rechte` (13) |
| 13 | `test_zweites_aufnehmen_nimmt_nichts_doppelt` | schon getestet | `test_eine_lebende_lastschrift` (13) |
| 14 | `test_abschluss_laesst_ruecklaeufer_stehen` | übernommen | 14 `test_einziehen_laesst_rueckgabe_stehen` (Abschluss von Hand entfällt) |
| 14 | `test_nach_ruecklaeufer_wieder_aufnehmbar` | schon getestet | `test_ruecklaeufer_naechster_einzug` (14) |
| 14 | `test_nur_eingereichtes_abschliessbar` | entfällt | 04 §1 und §6.3: kein Abschluss von Hand, der Einzug schließt sich selbst ab |
| 14 | `test_ruecklaeufer_benachrichtigt_das_mitglied` | übernommen | 14 `test_rueckgabe_ganze_lastschrift` (eine Nachricht je Lastschrift; der Grund steht nicht mehr darin) |
| 14 | `test_ruecklaeufer_braucht_einen_grund` | entfällt | 04 §7.3: `grund` ist freiwillig, `folge` Pflicht (`test_rueckgabe_abgewiesen`) |
| 14 | `test_ruecklaeufer_ist_eine_mailart` | übernommen | 28 `test_katalog_kanaele` (Pflichtmail), `test_mail_zustellbar` |
| 14 | `test_ruecklaeufer_nur_admin` | schon getestet | `test_einzug_rpcs_nur_volle_rechte` (13, `rueckgabe_erfassen`) |
| 14 | `test_ruecklaeufer_nur_einmal` | schon getestet | `test_rueckgabe_abgewiesen` (14) |
| 14 | `test_ruecklaeufer_trifft_alle_forderungen` | übernommen | 14 `test_rueckgabe_ganze_lastschrift` |
| 14 | `test_unbekannte_kennung_abgewiesen` | übernommen | 14 `test_rueckgabe_unbekannt` |
| 16 | `test_push_kein_doppelversand` | schon getestet | 29 `test_pushes_abholen` („danach nichts doppelt“) |
| 16 | `test_push_nur_gewaehlte_arten` | schon getestet | 28 `test_push_zustellbar` (Art ohne Push, Push im Katalog abgeschaltet) |
| 16 | `test_push_ohne_geraet_wird_abgehakt` | schon getestet | 28 `test_push_zustellbar`, 29 `test_pushes_abholen` („Ohne Gerät nichts“) |
| 16 | `test_push_stillgelegtes_geraet_wird_uebersprungen` | schon getestet | 28 `test_push_zustellbar`, 29 `test_pushes_abholen`, `test_push_geraet_stilllegen` |
| 16 | `test_push_token_umzug` | schon getestet | 28 `test_push_geraet_anmelden` |
| 16 | `test_push_und_mail_stoeren_sich_nicht` | schon getestet | 29 `test_mails_abholen`, `test_pushes_abholen`, `test_pushes_freigeben` |
| 16 | `test_push_wird_geliefert_und_abgehakt` | schon getestet | 29 `test_pushes_abholen` |
| 16 | `test_rls_push_tokens_fremd_unsichtbar` | schon getestet | 28 `test_push_geraete_lesen` (auch der Vorstand liest keine fremden Token mehr) |
| 17 | `test_admin_legt_mannschaft_an_und_ordnet_zu` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 17 | `test_archivierung_verlaesst_die_mannschaft` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 17 | `test_austragen_setzt_kennzeichen_zurueck` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 17 | `test_kennzeichen_ohne_mannschaft_wird_abgewiesen` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 17 | `test_mannschaft_loeschen_nimmt_spieler_heraus` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 17 | `test_mannschaftsname_ist_eindeutig` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 17 | `test_mitglied_aendert_seine_mannschaft_nicht_selbst` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 17 | `test_mitglied_liest_mannschaften_schreibt_sie_aber_nicht` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 17 | `test_mitglied_sieht_fremde_zuordnung_nicht` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 17 | `test_nur_aktive_mitglieder_in_mannschaft` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 17 | `test_nur_ein_mannschaftsfuehrer_je_mannschaft` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 17 | `test_stillgelegte_mannschaft_nimmt_niemanden_auf` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 17 | `test_umhaengen_in_andere_mannschaft` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 17 | `test_zuordnung_landet_im_protokoll` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 20 | `test_platzwart_keine_verwaltung` | übernommen | 27 `test_einstellungen_lesen_nur_verwaltung`, `test_einstellungen_setzen_rechte` |
| 21 | `test_umsetzen_ist_mail_und_push` | übernommen | 28 `test_katalog_kanaele` (`buchung_verlegt` mit Mail und Push) |
| 23 | `test_onboarding_abgeschlossen_schaltet_frei` | schon getestet | `test_ist_mitglied` (02), `test_onboarding_elternteil_fuer_sich_und_kind` (06) |
| 23 | `test_onboarding_abschluss_erwachsen` | schon getestet | `test_onboarding_elternteil_fuer_sich_und_kind`, `test_onboarding_schon_abgeschlossen` und `test_onboarding_schritte` (06) |
| 23 | `test_onboarding_abschluss_kind` | schon getestet | `test_onboarding_elternteil_fuer_sich_und_kind` und `test_onboarding_schritte` (06). Der Schritt „Erziehungsberechtigte“ entfällt (Spez. 02 §5.1) |
| 23 | `test_onboarding_admin_und_kiosk_unberuehrt` | übernommen | 02 `test_volle_rechte_mit_offenem_onboarding` (Entscheidung 14 in Teil 8), 26 `test_theke_liest` |
| 23 | `test_onboarding_antrag_beitragswahl` | schon getestet | `test_antrag_annahme_zuordnung` (08); „keine“ ist jetzt `beitragsart_id: null`, Zeile 798 |
| 23 | `test_onboarding_antrag_pflichtfelder` | übernommen | 05 `test_antrag_regeln`, `test_antrag_geschlecht_pflicht` |
| 23 | `test_onboarding_bestand_ist_freigeschaltet` | entfällt | Es gibt keinen Standardwert mehr, und das Flag des Seeds ist keine Regel. Der Import kommt erst in Phase 5 (Zielbild, Zeile 398) |
| 23 | `test_onboarding_create_member_laesst_es_offen` | übernommen | 03 `test_person_anlegen`, 06 `test_onboarding_anrede_divers` |
| 23 | `test_onboarding_create_member_pflichtfelder` | entfällt | `person_anlegen` verlangt keine Stammdaten (Spez. 01 §6 Pkt. 8: ein Kind ohne alles lässt sich anlegen). Die Pflicht steckt im Onboarding-Schritt `stammdaten` (Spez. 02 §5.1). „Telefon oder Mobil“ prüft schon `test_fehlende_stammdaten` (06) |
| 23 | `test_onboarding_erziehungsberechtigte` | entfällt | Der Schritt entfällt, die Erziehungsberechtigten sind die Vertretung (Spez. 02 §5.1 und §5.2; funktionen.md `onboarding_save_guardian`) |
| 23 | `test_onboarding_mandat_bei_kindern` | entfällt | Ein Kind erteilt kein Mandat, der Elternteil zahlt über sein eigenes (Spez. 04). Die neue Regel prüft `test_mandat_erteilen_abgewiesen` (11) |
| 23 | `test_onboarding_mandat_erteilen` | schon getestet | `test_mandat_erteilen`, `test_mandat_erteilen_abgewiesen` und `test_mandat_ersetzen` (11), `test_onboarding_schritt_mandat` (14). FRST entfällt (Zielbild, Zeile 239: kein Sequenztyp). „Ein zweites aktives Mandat wird abgewiesen“ wird zum Ersetzen |
| 23 | `test_onboarding_mandat_vorhanden_oder_ohne_glaeubiger` | schon getestet | `test_onboarding_schritt_mandat` (14), `test_mandat_vorschau` und `test_mandat_erteilen_abgewiesen` (11). „Vorhandenes Mandat wird nicht ersetzt“ ist jetzt Ersetzen (`test_mandat_ersetzen`, `test_mandat_gesperrt_nicht_selbst_ersetzen`) |
| 23 | `test_onboarding_mandatstext` | übernommen | 11 `test_mandatstext_wortgleich` |
| 23 | `test_onboarding_notfallkontakt` | übernommen | `test_onboarding_schritte` (06), 03 `test_notfallkontakt_zusammen` (Name und Telefon nur zusammen, Entscheidung 15 in Teil 8) |
| 23 | `test_onboarding_offen_sperrt` | übernommen | 06 `test_onboarding_offen_was_geht`, 28 `test_meine_benachrichtigungen` |
| 23 | `test_onboarding_passwort_ist_pflicht` | schon getestet | `test_onboarding_schritte` (06) |
| 23 | `test_onboarding_rechtstexte` | übernommen | 04 `test_rechtstexte_neue_fassung` |
| 23 | `test_onboarding_stammdaten` | schon getestet | `test_onboarding_elternteil_fuer_sich_und_kind` und `test_onboarding_schritte` (06), `test_person_aendern` (03, Zukunft), `test_kein_direkter_schreibzugriff` (01). Die Sperre nach dem Abschluss entfällt (Spez. 02 §5.2) |
| 23 | `test_onboarding_zustimmungen_nur_eigene` | schon getestet | `test_zustimmungen_sichtbarkeit` (04), `test_kein_schreibrecht_fuer_clients` (01) |
| 24 | `test_einzug_frist_und_rechte` | schon getestet | `test_einzugstag_abgewiesen`, `test_einzug_rpcs_nur_volle_rechte` (13) |
| 24 | `test_einzug_holt_ruecklaeufer_neu` | schon getestet | `test_ruecklaeufer_naechster_einzug`, `test_stand_rueckgabe` (14) |
| 24 | `test_einzug_mitglied_herausnehmen` | schon getestet | `test_einzug_abbrechen`, `test_datei_mandat_ungueltig`, `test_datei_vermerken_verwerfen`, `test_uebergaenge_erlaubt` (13). „Löschen“ entfällt (04 §6.3: nie gelöscht, `einzug_abbrechen`) |
| 24 | `test_einzug_nimmt_genau_die_auswahl` | entfällt | 04 §13: die Auswahl nach Gruppen entfällt. Ankündigung und Tag prüfen `test_einzug_anlegen`/`test_vorabankuendigung`, den Filter nach Arten `test_einzug_nach_arten` (13) |
| 24 | `test_einzug_ohne_mandat_wird_nicht_angekuendigt` | schon getestet | `test_einzug_anlegen`, `test_einzug_vorschau_gruende` (13). Die Benachrichtigung entsteht nur je Lastschrift |
| 29 | `test_archivieren_nimmt_aus_dem_einzug` | entfällt | `archive_member` entfällt. Austritt und Sperre lassen Mandat und Forderungen unberührt (Spez. 02 §7.3 „Was der Austritt nicht tut“, Spez. 05 Z. 272) |
| 29 | `test_zugang_aktive_unberuehrt` | schon getestet | `test_hat_rolle` (02), `test_platzverwaltung_rechte` (18) |
| 29 | `test_zugang_archivieren_sperrt_login` | entfällt | `archive_member` entfällt (funktionen.md). Die Sperre setzt `person_sperren`, geprüft in `test_person_sperren` (03) |
| 29 | `test_zugang_archiviert_hat_keine_rechte` | entfällt | Den Stand „archiviert“ gibt es nicht mehr, ihn ersetzt die Sperre (Zielbild, Zeile 177) |
| 29 | `test_zugang_austritt_nimmt_rollen` | übernommen | 07 `test_eigene_mitgliedschaft_nicht_beenden`; Rollen schon getestet |
| 29 | `test_zugang_endet_nach_dem_austrittsdatum` | schon getestet | `test_zugang_nach_dem_austritt` und `test_hat_rolle` (02) |
| 29 | `test_zugang_gesperrt_hat_keine_rechte` | schon getestet | `test_hat_rolle` und `test_sperre_legt_im_verein_still` (02), `test_ich_ohne_zugang` (03), `test_gesperrter_platzwart` (18) |
| 31 | `test_b1_abhaken_im_entwurf` | schon getestet | `test_von_hand_lastschrift`, `test_storno_aus_paket_3_im_einzug`, `test_datei_mandat_ungueltig` (13) |
| 31 | `test_b1_datei_ueberschreibt_nicht` | entfällt | Der Stand wird berechnet, es gibt keine Statusspalte mehr (Zielbild „Stand berechnet“, 04 §1 und §3). Der Posten-Trigger prüft „einziehbar“ (`test_posten_nur_einziehbar`) |
| 31 | `test_b1_erlassen_im_entwurf` | schon getestet | `test_von_hand_lastschrift` (13) |
| 31 | `test_b1_nach_dem_einreichen_gesperrt` | schon getestet | `test_von_hand_lastschrift` (13, „im_einzug“) |
| 31 | `test_b1_nach_der_datei_gesperrt` | schon getestet | `test_von_hand_lastschrift` (13, „Datei erzeugt“) |
| 32 | `test_welle3_austritt_kuenftig_im_verzeichnis_und_am_kiosk` | übernommen | 03 `test_verzeichnis_kuenftiger_austritt`, 26 `test_theke_verzeichnis_kuenftiger_austritt` |
| 32 | `test_welle3_mandat_mit_berliner_datum` | übernommen | 11 `test_mandat_berliner_datum` |
| 32 | `test_welle3_update_member_archiviert_nicht` | entfällt | Kein Stand „archiviert“, kein Feld `status` (Zielbild, Zeile 177) |
| 32 | `test_welle3_verzeichnis_ohne_archivierte_und_gesperrte` | schon getestet | `test_verzeichnis_ohne_gesperrte_und_geloeschte` (03); „archiviert“ entfällt |
| 34 | `test_welle4_antrag_herkunft_aus_dem_kopf` | übernommen | 05 `test_antrag_herkunft_nur_aus_p_ip` |
| 34 | `test_welle4_freitext_hat_grenzen` | übernommen | 30 `test_freitext_laengen` |
| 34 | `test_welle4_lastschriftdatei_neuer_pfad_je_versuch` | schon getestet | `test_einzug_tabellen_lesen` (13: Policies nur INSERT und SELECT) |
| 34 | `test_welle4_notizen_nur_fuer_admins` | schon getestet | `test_sichtbarkeit_personen` (02, `import_hinweise`, `altdaten`), `test_notizen` (04) |
| 34 | `test_welle4_private_nicht_fuer_public` | übernommen | 01 `test_private_nur_fuer_policies`, 30 `test_kuenftige_objekte_ohne_rechte` |
| 34 | `test_welle4_push_token_nicht_fremd_umhaengen` | übernommen | 28 `test_push_geraet_anmelden` |
| 34 | `test_welle4_rls_greift_weiter` | schon getestet | `test_stammdaten_lesen` (15), `test_sichtbarkeit_personen` (02), `test_mandate_tabellen_lesen` (11), `test_rechtstexte_sichtbarkeit` (04) |
| 35 | `test_kein_current_date_als_heute` | übernommen | 30 `test_kein_current_date` |
| 35 | `test_letzter_admin_zaehlt_nur_mit_zugang` | übernommen | 03 `test_letzte_volle_rechte_nur_mit_zugang` |
| 35 | `test_reaktivieren` | entfällt | `reactivate_member` entfällt (Spez. 02 §7.4; funktionen.md). Wiedereintritt: `test_zugang_wiedereintritt_ohne_alte_rollen` (07) |
| 35 | `test_rechtstext_mit_zustimmung_unveraenderlich` | schon getestet | `test_rechtstext_aendern_geschuetzt` (04; Trigger `rechtstexte_fassung_schuetzen`) |
| 36 | `test_beitragslauf_vorschau` | schon getestet | `test_vorschau_gleich_lauf` und `test_vorschau_wechsel` (10), `test_beitraege_vorschau_ohne_mandat` (14), `test_beitraege_rpcs_nur_volle_rechte` (08) |
| 36 | `test_geraet_abmelden` | übernommen | 28 `test_push_geraet_abmelden_und_aktiv` |
| 36 | `test_lastschrift_posten_lesen` | übernommen | 14 `test_einzug_lesen` |
| 36 | `test_mitgliedschaft_aendern` | schon getestet | `test_mitgliedschaft_aendern` (03). Die Kündigung läuft jetzt über `kuendigen`; eine leere Nummer ist jetzt ein Fehler (Spez. 01 §4.2) |
| 36 | `test_posten_aus_lauf_nehmen` | entfällt | `remove_charge_from_debit_batch` entfällt (funktionen.md, Spez. 04) |
| 36 | `test_posten_aus_lauf_nur_entwurf_und_admin` | entfällt | dto. |
| 36 | `test_selbstpflege_nur_freigegebene_felder` | schon getestet | `test_person_aendern` (03), `test_kein_schreibrecht_fuer_clients` (01) |
| 36 | `test_selbstpflege_umgehung_bleibt_in_der_rpc` | übernommen | 30 `test_sammelmodus_nur_in_laeufen` (kein `set_config` mit frei gewähltem Namen) |
| 37 | `test_keine_umschreibungen_in_funktionen` | übernommen | 30 `test_keine_umschreibungen` |
| 37 | `test_umlaute_stichproben` | übernommen | 30 `test_keine_umschreibungen` (Stichproben) |
| 38 | `test_protokoll_antrag_nur_entscheidung` | übernommen | 05 `test_antrag_protokoll_nur_entscheidung` |
| 38 | `test_protokoll_forderung_fremd_und_eigen` | schon getestet | `test_forderung_protokoll_fremd_und_eigen` (09) |
| 38 | `test_protokoll_fuer_mitglieder_unsichtbar` | schon getestet | `test_protokoll_nur_volle_rechte` (01) |
| 38 | `test_protokoll_iban_maskiert` | schon getestet | `test_protokoll_einstellung_iban_maskiert` (01). Über `einstellungen_setzen` verlangt es ohnehin Paket 8 (`27`, Pflicht 10.5) |
| 38 | `test_protokoll_ohne_konto_nicht_in_modus_tabellen` | schon getestet | `test_protokoll_ohne_konto` (16), `test_protokoll_nur_volle_rechte` (01) |
| 38 | `test_protokoll_ohne_notizen` | schon getestet | `test_protokoll_ohne_notizen` (01) |
| 38 | `test_protokoll_sammeleintrag_beitragslauf` | schon getestet | `test_lauf_sammeleintrag` (10) |
| 38 | `test_protokoll_sammeln_nicht_vom_client` | übernommen | 30 `test_sammelmodus_nur_in_laeufen` |
| 38 | `test_protokoll_zugang` | schon getestet | `test_zugang_protokollieren` (05) |
| 41 | `test_alte_benachrichtigungen_loeschen` | schon getestet | 29 `test_benachrichtigungen_aufraeumen` |
| 41 | `test_alte_benachrichtigungen_nur_intern` | schon getestet | 29 `test_benachrichtigungen_aufraeumen` |
| 42 | `test_app_ich` | schon getestet | `test_ich_mitglied_und_vorstand`, `test_ich_ohne_zugang` und `test_ich_elternteil` (03); die Platzrechte folgen aus `rollen` |
| 42 | `test_app_mein_mandat` | schon getestet | `test_mein_mandat` (11) |
| 42 | `test_app_mein_profil` | schon getestet | `test_mein_profil` (03). Die Mannschaftsfelder entfallen (Zielbild) |
| 42 | `test_app_push_provider` | übernommen | 28 `test_push_geraet_anmelden`, 29 `test_pushes_abholen` |
| 42 | `test_app_push_token_aktiv` | übernommen | 28 `test_push_geraet_abmelden_und_aktiv` |
| 42 | `test_app_save_my_notfallkontakt` | schon getestet | `test_person_aendern` (03) |
| 42 | `test_app_save_my_profile` | schon getestet | `test_person_aendern` (03). „Läuft als Aufrufer“ entfällt: Alle RPCs sind `security definer` (`test_funktionen_mit_search_path`, 01) |
| 43 | `test_audit_alte_vorabankuendigung_geht_noch_raus` | übernommen | 29 `test_alte_pflichtmail_verfaellt_nicht` |
| 43 | `test_audit_flut_haelt_vorabankuendigung_nicht_auf` | übernommen | 29 `test_flut_haelt_pflichtmail_nicht_auf` |
| 43 | `test_audit_push_fair_und_verworfen` | übernommen | 29 `test_pushes_abholen` |
| 43 | `test_audit_unzustellbares_belegt_keinen_platz` | übernommen | 29 `test_unzustellbares_belegt_keinen_platz` |
| 45 | `test_mf_ablehnen_und_mf_sperre` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 45 | `test_mf_admin_austragen_und_zurueckziehen` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 45 | `test_mf_admin_zuordnung_schliesst_einladungen` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 45 | `test_mf_annehmen` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 45 | `test_mf_austragen` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 45 | `test_mf_austreten` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 45 | `test_mf_einladen_und_kandidaten` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 45 | `test_mf_einladungen_nur_ueber_rpcs` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 45 | `test_mf_einladungen_rls_lesen` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 45 | `test_mf_fremde_einladung_beantworten` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 45 | `test_mf_ist_mannschaftsfuehrer` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 45 | `test_mf_kader_sortierung` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 45 | `test_mf_nur_mf_darf_einladen` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 45 | `test_mf_telefon_nur_mit_zustimmung` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 45 | `test_mf_verfall` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 45 | `test_mf_zurueckziehen` | entfällt | Mannschaften entfallen (Zielbild; Teil 8, 9.1) |
| 46 | `test_alte_antragseinreichung_nimmt_nichts_an` | entfällt | Die Funktion entfällt (funktionen.md). Nicht mehr aufrufbar: `test_rpcs_rechte` (03) |
| 46 | `test_beitragsart_stilllegen` | schon getestet | `test_beitragsart_aktiv_setzen` (08) |
| 46 | `test_beitragsart_stilllegen_rechte_und_fehler` | schon getestet | `test_beitragsart_aktiv_setzen` und `test_beitraege_rpcs_nur_volle_rechte` (08) |
| 46 | `test_iban_pruefziffern` | entfällt | Entfällt, die Rechnung steckt jetzt in `private.iban_gueltig` (funktionen.md). Die Logik prüft `test_iban_gueltig` (11) |
| 46 | `test_konto_stilllegen` | entfällt | `deactivate_bank_account` entfällt (funktionen.md: ein neues Mandat setzt die alte Bankverbindung inaktiv) |
| 46 | `test_konto_stilllegen_rechte_und_fehler` | entfällt | dto. |
| 46 | `test_push_freigeben_erlaubt_neuen_versuch` | übernommen | 29 `test_pushes_freigeben` |
| 46 | `test_push_freigeben_nur_dienst_oder_admin` | übernommen | 29 `test_abholen_rechte`: der Admin ist jetzt abgewiesen (Teil 8, 6.1) |
| 46 | `test_push_geraet_stilllegen` | übernommen | 29 `test_push_geraet_stilllegen` |
| 46 | `test_push_geraet_stilllegen_nur_dienst_oder_admin` | übernommen | 29 `test_push_geraet_stilllegen`, `test_abholen_rechte`: der Admin ist jetzt abgewiesen (Teil 8, 6.1; Entscheidung 13) |
| 48 | `test_einzug_automatisch_achtet_ankuendigung_von_hand` | entfällt | Eine Ankündigung ohne Einzug gibt es nicht mehr (04 §6.2, „zwei Einzugswege → einer“). Nichts doppelt: `test_eine_lebende_lastschrift` |
| 48 | `test_einzug_automatisch_aus_tut_nichts` | schon getestet | `test_monatslauf` (14) |
| 48 | `test_einzug_automatisch_kuendigt_an_und_legt_an` | schon getestet | `test_monatslauf` (14), dazu `test_einzug_anlegen` und `test_ruecklaeufer_naechster_einzug` (gleiche Funktion `einzug_anlegen`). „Tag der Ankündigung“ entfällt (Monatslauf am 1., 04 §7.1) |
| 48 | `test_einzug_automatisch_nicht_fuer_clients` | schon getestet | `test_laeufe_nicht_fuer_clients` (14). Dass jeder Angemeldete den Tag liest, entfällt: 04 §6.2 verlangt volle Rechte (`test_einzug_rpcs_nur_volle_rechte`), nur die Verwaltung nutzt ihn |
| 48 | `test_einzug_automatisch_schliesst_nach_frist_ab` | übernommen | 14 `test_einziehen_laesst_rueckgabe_stehen`; „ausgeschaltet nichts“ entfällt (Teil 4, 7.2) |
| 48 | `test_einzug_automatisch_wartet_auf_faelligkeit` | schon getestet | `test_einzug_anlegen` (noch nicht fällig, unter Mindestbetrag, Sammeleintrag), `test_monatslauf` (`angelegt_von` leer) |
| 48 | `test_einzug_automatisch_zeitgeber` | schon getestet | `test_laeufe_nicht_fuer_clients` (14: `monatslauf`, `geld-taeglich`) |
| 48 | `test_einzug_naechster_einzugstag` | übernommen | 13 `test_einzugstag_im_monat` |
| 49 | `test_forderungen_stapel_abhaken` | übernommen | 12 `test_stapel_alles_oder_nichts`, `test_stapel_notiz`, `test_stapel_doppelte_id`; kein Sammeleintrag (Entscheidung 11 in Teil 8) |
| 49 | `test_forderungen_stapel_erlassen` | schon getestet | `test_stapel_alles_oder_nichts` (12) |
| 49 | `test_forderungen_stapel_rechte` | schon getestet | Rechte: `test_forderung_rpcs_nur_volle_rechte` (12). Eine leere Auswahl gibt jetzt 0 zurück statt eines Fehlers (Entscheidung 11 in Teil 8) |
| 49 | `test_notizen_anonymisieren` | übernommen | 07 `test_konto_loeschen`, `test_konto_loeschen_verfasser_name`; der Vermerk entfällt (Teil 2) |
| 49 | `test_notizen_eintraege` | übernommen | 04 `test_notizen`, `test_notizen_einzelheiten` |
| 49 | `test_notizen_uebernahme_zeit` | entfällt | `funktionen.md` Z. 90: `notizzeile_zeit` entfällt (diente nur der Übernahme), 02 Z. 82 |
