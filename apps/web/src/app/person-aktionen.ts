"use server";

import { abrechnungsPersonen } from "@tcm/core";
import { revalidatePath } from "next/cache";
import { cookies } from "next/headers";
import { PERSON_COOKIE, personCookieOptionen } from "@/lib/person";
import { ichHolen } from "@/lib/supabase/server";

/**
 * Der Umschalter (lib/person.ts): für welche Person diese Sitzung handelt.
 *
 * Erlaubt ist jede Person aus abrechnungsPersonen(ich): die eigene, die
 * Vertretenen und die, für die man nur zahlt. Für Letztere wirkt die Wahl nur
 * in der Abrechnung (abrechnungKopf); handelnKopf übergeht sie. Eine fremde
 * Kennung wird stumm verworfen, die eigene Person löscht das Cookie.
 */
export async function personWaehlen(personId: string): Promise<void> {
  const angemeldet = await ichHolen();
  if (!angemeldet) return;
  const { ich } = angemeldet;
  if (!abrechnungsPersonen(ich).some((p) => p.id === personId)) return;

  const store = await cookies();
  if (personId === ich.person?.id) store.delete(PERSON_COOKIE);
  else store.set(PERSON_COOKIE, personId, await personCookieOptionen());
  revalidatePath("/", "layout");
}

/**
 * Vor dem Abmelden und nach einem Kontowechsel: die Wahl gehört zur Sitzung
 * des bisherigen Kontos. Das Cookie ist httpOnly, der Browser kann es nicht
 * selbst löschen.
 */
export async function personVergessen(): Promise<void> {
  const store = await cookies();
  if (store.has(PERSON_COOKIE)) store.delete(PERSON_COOKIE);
}
