import Link from "next/link";
import { AnmeldeBuehne } from "@/components/AnmeldeBuehne";
import { createServerSupabase } from "@/lib/supabase/server";
import { Antragsformular, type FormularOption } from "@/components/Antragsformular";

export const dynamic = "force-dynamic";

export const metadata = {
  title: "Mitglied werden – TC Muckensturm",
  description: "Aufnahmeantrag beim TC Muckensturm",
};

/**
 * Aufnahmeantrag, ohne Anmeldung erreichbar.
 *
 * Die Auswahllisten kommen über eine eigene Funktion, die `anon` aufrufen
 * darf – Beitragsarten und die Einwilligungen, die im Antrag abgefragt werden
 * sollen. Auf die Tabellen selbst hat ein nicht angemeldeter Besucher keinen
 * Zugriff.
 */
export default async function AntragSeite() {
  const supabase = await createServerSupabase();
  const { data } = await supabase.rpc("application_form_options");

  return (
    <AnmeldeBuehne titel="Mitglied werden." unterzeile="Acht Sandplätze, rund 300 Mitglieder und ein Platz für dich." breit karte>
        <p className="antrag-einleitung">
          Fülle den Antrag aus – der Vorstand meldet sich bei dir. Es ist noch nichts verbindlich.
          Alle Angaben brauchen wir, außer denen mit „freiwillig“.
        </p>

        <Antragsformular optionen={(data ?? []) as FormularOption[]} />

        <p className="anmelde-fusszeile">
          Schon Mitglied? <Link href="/login">Hier geht es zur Anmeldung.</Link>
        </p>
    </AnmeldeBuehne>
  );
}
