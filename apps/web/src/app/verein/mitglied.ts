import type { Ich, IchPerson } from "@tcm/core";
import { handelndePerson, supabaseFuerPerson } from "@/lib/person";
import { ichHolen } from "@/lib/supabase/server";

/**
 * Für die Seiten unter /verein, die nur Mitgliedern etwas zeigen (Getränke,
 * Arbeitsdienst): Ist die handelnde Person Mitglied? Dann der Client, der für
 * sie handelt (Kopf x-tcm-person), und ein Schlüssel aus Konto und Person.
 *
 * Nur Darstellung: Was jemand darf, prüft die Datenbank.
 */
export async function nurFuerMitglieder(): Promise<
  | { mitglied: false }
  | {
      mitglied: true;
      ich: Ich;
      person: IchPerson;
      /** Konto und Person, etwa für den gemerkten Getränkekorb. */
      personId: string;
      supabase: Awaited<ReturnType<typeof supabaseFuerPerson>>;
    }
> {
  const angemeldet = await ichHolen();
  if (!angemeldet) return { mitglied: false };
  const person = await handelndePerson(angemeldet.ich);
  if (!person?.mitglied) return { mitglied: false };
  return {
    mitglied: true,
    ich: angemeldet.ich,
    person,
    personId: `${angemeldet.user.id}:${person.id}`,
    supabase: await supabaseFuerPerson(),
  };
}
