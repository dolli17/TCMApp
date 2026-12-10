import { istLokalerStack, sqlLokal } from "./lokale-db";

/**
 * Testanträge und Testplätze wegräumen – vor und nach dem Lauf.
 *
 * Eingegangene Anträge zählen auf die Sperren des öffentlichen Formulars
 * (antrag_beginnen, je Herkunft und Stunde). Vom Testrechner kommen sie alle
 * von derselben Adresse, und ohne Aufräumen sperrt sich der Testlauf nach ein
 * paar Durchgängen selbst aus – die Sperre tut dann genau das, wofür sie
 * gebaut ist, nur eben gegen uns.
 *
 * Deshalb läuft das hier als globalSetup UND als globalTeardown: vorher, damit
 * jeder Lauf mit einem definierten Zustand beginnt, nachher, damit er nichts
 * hinterlässt.
 *
 * Seit dem Umbau lässt sich ein Antrag über die Oberfläche nicht mehr löschen
 * (nur als Spam markieren). Gelöscht wird deshalb nur lokal, direkt in der
 * Datenbank: jeder Antrag, in dem eine Person ZZTest… heißt (hilfen.ts,
 * testName), samt seiner Personen. Personen, die aus einem angenommenen
 * Testantrag entstanden, bleiben; sie räumt der Test selbst ab.
 *
 * Fehler dürfen den Lauf nie kippen – auch nicht beim Setup.
 */
export default async function aufraeumen() {
  if (!istLokalerStack()) return;

  try {
    sqlLokal(
      `delete from public.mitgliedsantraege a
        where exists (select 1 from public.antragspersonen p
                       where p.antrag_id = a.id and p.nachname like 'ZZTest%');`,
      "Testanträge ließen sich nicht löschen",
    );
  } catch {
    // Still, wie unten.
  }

  // Testgeräte der Theke (einstellungen.spec.ts): mit dem Konto fällt das
  // Gerät weg (kiosk_geraete.anmeldung_id, on delete cascade).
  try {
    sqlLokal(
      `delete from auth.users u
        where exists (select 1 from public.kiosk_geraete g
                       where g.anmeldung_id = u.id and g.name like 'ZZTest%');`,
      "Testgeräte der Theke ließen sich nicht löschen",
    );
  } catch {
    // Still, wie oben.
  }

  // Testplätze (plaetze-serien.spec.ts) lassen sich nicht löschen, nur
  // stilllegen. Bricht der Test vor dem Stilllegen ab, stünde der Platz
  // sonst als echte Spalte im Belegungsplan.
  try {
    sqlLokal(
      "update public.plaetze set aktiv = false where name like 'ZZPlatz%' and aktiv;",
      "Testplätze ließen sich nicht stilllegen",
    );
  } catch {
    // Still: der Testlauf ist längst bewertet.
  }
}
