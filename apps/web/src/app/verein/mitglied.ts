import { buchbarePersonen, fuerText, handelbarePersonen, type Ich, type IchPerson } from "@tcm/core";
import type { FuerZeilenPerson } from "@/components/FuerZeile";
import { personAusWahl, supabaseFuerIch } from "@/lib/person";
import { ichHolen } from "@/lib/supabase/server";

/**
 * Für die Seiten unter /verein, die nur Mitgliedern etwas zeigen (bisher die
 * Getränke): Wer kommt in Frage (buchbarePersonen: man selbst und vertretene
 * Kinder, jeweils mit Mitgliedschaft)? Gewählt ist die Person aus ?fuer=,
 * sonst die erste. Dazu der Client, der für sie handelt, und ein Schlüssel
 * aus Konto und Person.
 *
 * Nur Darstellung: Was jemand darf, prüft die Datenbank.
 */
export async function nurFuerMitglieder(fuer?: string | null): Promise<
  | { mitglied: false }
  | {
      mitglied: true;
      ich: Ich;
      person: IchPerson;
      /** Für die Zeile „Für“ (FuerZeile). */
      personen: FuerZeilenPerson[];
      /** Ist die gewählte Person nicht man selbst: ihr Vorname, sonst null. */
      andere: string | null;
      /** Konto und Person, etwa für den gemerkten Getränkekorb. */
      personId: string;
      supabase: Awaited<ReturnType<typeof supabaseFuerIch>>;
    }
> {
  const angemeldet = await ichHolen();
  if (!angemeldet) return { mitglied: false };
  const kandidaten = buchbarePersonen(angemeldet.ich);
  const person = personAusWahl(kandidaten, fuer);
  if (!person) return { mitglied: false };
  return {
    mitglied: true,
    ich: angemeldet.ich,
    person,
    personen: kandidaten.map((p) => ({ id: p.id, text: fuerText(angemeldet.ich, p) })),
    andere: person.id === angemeldet.ich.person?.id ? null : person.vorname,
    personId: `${angemeldet.user.id}:${person.id}`,
    supabase: await supabaseFuerIch(angemeldet.ich, person),
  };
}

/**
 * Für Veranstaltungen und Arbeitsdienst: man selbst und jedes vertretene Kind,
 * auch ohne Mitgliedschaft (was es darf, sagt veranstaltung_anmelden). Gewählt
 * ist die Person aus ?fuer=, sonst man selbst. null ohne eigene Person.
 */
export async function vereinPerson(fuer?: string | null): Promise<{
  ich: Ich;
  person: IchPerson;
  personen: FuerZeilenPerson[];
  andere: string | null;
  supabase: Awaited<ReturnType<typeof supabaseFuerIch>>;
} | null> {
  const angemeldet = await ichHolen();
  if (!angemeldet) return null;
  const kandidaten = handelbarePersonen(angemeldet.ich);
  const person = personAusWahl(kandidaten, fuer);
  if (!person) return null;
  return {
    ich: angemeldet.ich,
    person,
    personen: kandidaten.map((p) => ({ id: p.id, text: fuerText(angemeldet.ich, p) })),
    andere: person.id === angemeldet.ich.person?.id ? null : person.vorname,
    supabase: await supabaseFuerIch(angemeldet.ich, person),
  };
}
