/**
 * Für wen handle ich? Seit dem 13.12.2026 ohne Umschalter: Plätze und Verein
 * wählen die Person in der Aktion („Buchen für“, „Für“), das Konto zeigt eine
 * Person über seine Adresse (Konto „Familie“, /konto/familie/<id>/…).
 *
 * Ein Elternteil handelt für sein Kind, ein Zahler sieht die Abrechnung der
 * Personen, für die er zahlt. Welche Personen erlaubt sind und welcher Kopf zu
 * welchem Aufruf gehört, entscheidet der Kern (packages/core/src/ich.ts) aus
 * der Antwort von ich(); die Datenbank prüft den Kopf noch einmal.
 *
 * Die Kennung der Familie setzt die Middleware aus der Adresse in WAHL_KOPF
 * (lib/pfad.ts). Eine Kennung, die nicht (mehr) erlaubt ist, führt zurück
 * auf /konto (familienPerson), nie still auf die eigene Person: sonst stünde
 * unter „Konto von Kai“ das eigene Konto, bis hin zu „Konto löschen“. Eine
 * Person, für die man nur zahlt, hat nur ihre Abrechnung.
 *
 * Nur für Server-Komponenten, Route Handler und Server Actions.
 *
 *   supabaseFuerPerson()       Konto und Onboarding der Person aus der Adresse
 *                              (Kopf aus handelnKopf)
 *   supabaseFuerAbrechnung()   nur mein_beitrag und meine_forderungen
 *                              (Kopf aus abrechnungKopf, auch für Zahler)
 *   supabaseFuer(id)           Plätze und Verein: ausdrücklich für eine Person
 *   createServerSupabase()     ohne Kopf: Verwaltung, Theke, Anmeldung und
 *                              alles, was die eigene Person betrifft
 */

import {
  abrechnungKopf,
  abrechnungsPersonen,
  gewaehltePerson,
  handelbarePersonen,
  handelnKopf,
  istHandelnAbgelehnt,
  kopfFuer,
  type Ich,
  type IchPerson,
  type PostgresLikeError,
} from "@tcm/core";
import { headers } from "next/headers";
import { redirect } from "next/navigation";
import { PFAD_KOPF, WAHL_KOPF } from "./pfad";
import { createServerSupabase, ichHolen } from "./supabase/server";

/** Die Kennung aus der Adresse (/konto/familie/<id>), sonst null. Ungeprüft: erst der Kern entscheidet. */
export async function gewaehltePersonId(): Promise<string | null> {
  const wert = (await headers()).get(WAHL_KOPF);
  return wert ? wert : null;
}

/**
 * Die Person aus der Adresse (/konto/familie/<id>), geprüft gegen ich():
 * null für das eigene Konto. Ist die Kennung nicht (mehr) erlaubt, geht es
 * zurück auf /konto. Eine Person, für die man nur zahlt (nurAbrechnung), hat
 * nur ihre Abrechnung; jede andere Seite leitet dorthin. Seiten und Aktionen
 * erreichen das über kontoBasis, handelndePerson und die Clients unten.
 */
export async function familienPerson(ich: Ich): Promise<{ person: IchPerson; nurAbrechnung: boolean } | null> {
  const id = await gewaehltePersonId();
  if (!id || id === ich.person?.id) return null;
  const person = abrechnungsPersonen(ich).find((p) => p.id === id);
  if (!person) redirect("/konto");
  const nurAbrechnung = !handelbarePersonen(ich).some((p) => p.id === id);
  if (nurAbrechnung && (await headers()).get(PFAD_KOPF) !== "/konto/abrechnung") {
    redirect(`/konto/familie/${id}/abrechnung`);
  }
  return { person, nurAbrechnung };
}

/**
 * Wo das Konto der gezeigten Person liegt: /konto für einen selbst,
 * /konto/familie/<id> für eine andere erlaubte Person. Für Links innerhalb
 * des Kontos, damit sie bei der Person bleiben.
 */
export async function kontoBasis(ich?: Ich | null): Promise<string> {
  const i = ich ?? (await ichHolen())?.ich ?? null;
  const familie = i ? await familienPerson(i) : null;
  return familie ? `/konto/familie/${familie.person.id}` : "/konto";
}

/** Das Onboarding der gezeigten Person: /onboarding oder /konto/familie/<id>/onboarding. */
export async function onboardingBasis(ich?: Ich | null): Promise<string> {
  const basis = await kontoBasis(ich);
  return basis === "/konto" ? "/onboarding" : `${basis}/onboarding`;
}

/** Für wen gerade gehandelt wird: die gewählte Person, wenn sie erlaubt ist, sonst die eigene. */
export async function handelndePerson(ich: Ich): Promise<IchPerson | null> {
  await familienPerson(ich);
  return gewaehltePerson(ich, await gewaehltePersonId());
}

/**
 * Wessen Abrechnung gerade gezeigt wird: die gewählte Person aus
 * abrechnungsPersonen (auch eine, für die man nur zahlt), sonst die eigene.
 */
export async function abrechnungsPerson(ich: Ich): Promise<IchPerson | null> {
  await familienPerson(ich);
  const id = await gewaehltePersonId();
  const erlaubt = abrechnungsPersonen(ich);
  return erlaubt.find((p) => p.id === id) ?? erlaubt[0] ?? null;
}

/** Server-Client der Mitgliederbereiche: handelt für die gewählte Person. */
export async function supabaseFuerPerson() {
  const angemeldet = await ichHolen();
  if (angemeldet) await familienPerson(angemeldet.ich);
  const kopf = angemeldet ? handelnKopf(angemeldet.ich, await gewaehltePersonId()) : {};
  return createServerSupabase(kopf);
}

/** Server-Client für mein_beitrag und meine_forderungen: auch für Personen, für die man nur zahlt. */
export async function supabaseFuerAbrechnung() {
  const angemeldet = await ichHolen();
  if (angemeldet) await familienPerson(angemeldet.ich);
  const kopf = angemeldet ? abrechnungKopf(angemeldet.ich, await gewaehltePersonId()) : {};
  return createServerSupabase(kopf);
}

/** Meldung, wenn ein Aufruf für eine Person kommt, für die man nicht handeln darf (wie in der Datenbank). */
export const NICHT_ERLAUBT = "Für diese Person darfst du nicht handeln.";

/**
 * Server-Client, der ausdrücklich für personId handelt, ohne Umschalter
 * (Entscheidung 13.12.2026): die Plätze wählen die Person im Buchungsblatt
 * („Buchen für“) bzw. an der Buchung selbst. Ohne personId die eigene Person.
 * null, wenn man für diese Person nicht handeln darf; es gibt keinen stillen
 * Rückfall auf die eigene Person. Die Datenbank prüft den Kopf noch einmal.
 */
export async function supabaseFuer(personId?: string | null) {
  if (!(await nurAndere(personId))) return createServerSupabase();
  const angemeldet = await ichHolen();
  const kopf = angemeldet ? kopfFuer(angemeldet.ich, personId) : null;
  return kopf ? createServerSupabase(kopf) : null;
}

/**
 * Die Kennung nur, wenn sie eine andere Person als die eigene meint; sonst
 * null. Für Meldungen („Du bist eingetragen“ oder „Eingetragen“) und damit
 * die eigene Person nie mit Kopf aufgerufen wird.
 */
export async function nurAndere(personId?: string | null): Promise<string | null> {
  if (!personId) return null;
  const angemeldet = await ichHolen();
  return angemeldet?.ich.person?.id === personId ? null : personId;
}

/**
 * Lehnt die Datenbank den Kopf ab (istHandelnAbgelehnt, etwa weil die
 * Vertretung inzwischen endete), geht es zurück ins eigene Konto. Sonst
 * passiert nichts, und der Aufrufer behandelt den Fehler wie bisher.
 * Aufruf direkt nach dem RPC:
 *
 *   const { data, error } = await supabase.rpc("mein_profil");
 *   await handelnAbgelehntBehandeln(error);
 */
export async function handelnAbgelehntBehandeln(error: PostgresLikeError | null | undefined): Promise<void> {
  if (!istHandelnAbgelehnt(error)) return;
  redirect("/konto");
}

/**
 * Die Person aus ?fuer= einer Seite im Verein (Entscheidung 13.12.2026): eine
 * der Kandidaten, sonst die erste (vorgewählt ist immer die eigene Person,
 * wenn sie in Frage kommt). Eine fremde Kennung wirkt nie.
 */
export function personAusWahl(kandidaten: IchPerson[], id: string | null | undefined): IchPerson | null {
  return kandidaten.find((p) => p.id === id) ?? kandidaten[0] ?? null;
}

/**
 * Server-Client für eine Person der eigenen Wahl: ohne Kopf für die eigene,
 * mit Kopf für ein vertretenes Kind (kopfFuer). Wie supabaseFuer, nur mit dem
 * schon gelesenen ich() und ohne null: wer hier ankommt, ist eine Person aus
 * personAusWahl.
 */
export async function supabaseFuerIch(ich: Ich, person: IchPerson) {
  if (person.id === ich.person?.id) return createServerSupabase();
  return createServerSupabase(kopfFuer(ich, person.id) ?? {});
}

/**
 * Die Person aus ?fuer= einer Seite im Verein (Entscheidung 13.12.2026): eine
 * der Kandidaten, sonst die erste (vorgewählt ist immer die eigene Person,
 * wenn sie in Frage kommt). Eine fremde Kennung wirkt nie.
 */
export function personAusWahl(kandidaten: IchPerson[], id: string | null | undefined): IchPerson | null {
  return kandidaten.find((p) => p.id === id) ?? kandidaten[0] ?? null;
}

/**
 * Server-Client für eine Person der eigenen Wahl: ohne Kopf für die eigene,
 * mit Kopf für ein vertretenes Kind (kopfFuer). Wie supabaseFuer, nur mit dem
 * schon gelesenen ich() und ohne null: wer hier ankommt, ist eine Person aus
 * personAusWahl.
 */
export async function supabaseFuerIch(ich: Ich, person: IchPerson) {
  if (person.id === ich.person?.id) return createServerSupabase();
  return createServerSupabase(kopfFuer(ich, person.id) ?? {});
}
