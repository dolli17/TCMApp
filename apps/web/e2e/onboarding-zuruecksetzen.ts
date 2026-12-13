import { istLokalerStack, sqlLokal } from "./lokale-db";

/**
 * Die Person mit offenem Onboarding aus dem Seed zurücksetzen: Nora Neu
 * (nora@tcm.local, NUTZER.neu).
 *
 * Die Onboarding-Tests schließen die Einrichtung wirklich ab, und auch die
 * nativen Apps (apps/ios, apps/android) testen mit demselben Konto gegen
 * dieselbe lokale Datenbank. Statt sich auf den Seed-Zustand zu verlassen,
 * stellt dieser Schritt ihn vor jedem Lauf wieder her: kein Mandat, keine
 * Bankverbindung, keine Zustimmungen, keine Merkmale, Stammdaten wie im
 * Seed, Onboarding offen.
 *
 * Ein minderjähriges Konto mit offenem Onboarding (früher kind@) hat der
 * neue Seed nicht; Kai hat sein Onboarding abgeschlossen.
 *
 * Über psql im Datenbank-Container, als postgres: Testvorbereitung, keine
 * Anwendungslogik. Nur gegen den lokalen Stack.
 */

const NORA = "00000000-0000-4000-a000-000000000012";

const SQL = `
begin;
-- Mandate und Bankverbindungen werden in der App nie gelöscht (Trigger
-- mandat_schuetzen, bankverbindung_schuetzen). Für den Testbestand nur hier
-- und nur in dieser Transaktion abgeschaltet, wie in kasse-geld.spec.ts.
set local session_replication_role = replica;
delete from public.mandate where person_id = '${NORA}';
delete from public.bankverbindungen where person_id = '${NORA}';
set local session_replication_role = origin;
delete from public.zustimmungen where person_id = '${NORA}';
delete from public.merkmale where person_id = '${NORA}';
update public.personen set
  onboarding_abgeschlossen_am = null, onboarding_stammdaten_am = null,
  titel = null, mobil = null, telefon = null, staatsangehoerigkeit = null,
  strasse = 'Teststraße 12', plz = '77777', ort = 'Musterstadt', land = 'DE',
  notfall_name = null, notfall_telefon = null, notfall_beziehung = null,
  lk = null, nuliga_id = null
 where id = '${NORA}';
commit;
`;

export default async function onboardingZuruecksetzen(): Promise<void> {
  if (!istLokalerStack()) return;
  sqlLokal(SQL, "Das Onboarding-Konto ließ sich nicht zurücksetzen");
}
