import { eventMonatsGruppen, translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { alsMitgliedEvent } from "@/lib/veranstaltungen";
import { EventZeile } from "@/components/EventZeile";
import { Gruppe, GruppenZeile } from "@/components/Gruppe";
import { VereinSegmente } from "@/components/VereinSegmente";
import { Fehlerzustand } from "@/components/Fehlerzustand";

export const dynamic = "force-dynamic";

/**
 * Veranstaltungen für Mitglieder (docs/design/ios-stil.md, Abschnitt 4)
 *
 * Kommendes in Gruppen je Monat, darunter die Zeile „Vergangene
 * Veranstaltungen“ (?vergangen=1). Arbeitsdienste stehen im eigenen Reiter,
 * wie in iOS. Entwürfe liefert events_fuer_mitglied gar nicht erst.
 */
export default async function VeranstaltungenSeite({
  searchParams,
}: {
  searchParams: Promise<{ vergangen?: string }>;
}) {
  const vergangen = (await searchParams).vergangen === "1";
  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("events_fuer_mitglied");
  const jetzt = new Date();
  const liste = (data ?? []).map(alsMitgliedEvent).filter((e) => e.kind !== "arbeitsdienst");
  const gruppen = eventMonatsGruppen(liste, jetzt, vergangen);

  return (
    <div className="verein-veranstaltungen listenbreite">
      <VereinSegmente aktiv="veranstaltungen" />

      {error ? (
        <Fehlerzustand kompakt titel="Die Veranstaltungen ließen sich nicht laden." text={translateDbError(error)} />
      ) : gruppen.length === 0 ? (
        <Gruppe kopf={vergangen ? "Vergangene Veranstaltungen" : undefined} id="h-leer">
          <li className="gruppen-zeile leer-zeile">
            {vergangen ? "Noch keine vergangenen Veranstaltungen." : "Gerade ist nichts geplant."}
          </li>
        </Gruppe>
      ) : (
        gruppen.map((g, i) => (
          <Gruppe
            key={g.schluessel}
            kopf={vergangen && i === 0 ? `Vergangene Veranstaltungen · ${g.titel}` : g.titel}
            id={`h-${g.schluessel}`}
          >
            {g.events.map((e) => (
              <li key={e.id}><EventZeile e={e} jetzt={jetzt} /></li>
            ))}
          </Gruppe>
        ))
      )}

      <Gruppe als="nav" label="Zeitraum">
        <GruppenZeile
          href={vergangen ? "/verein/veranstaltungen" : "/verein/veranstaltungen?vergangen=1"}
          titel={<span className="link-text">{vergangen ? "Kommende Veranstaltungen" : "Vergangene Veranstaltungen"}</span>}
        />
      </Gruppe>
    </div>
  );
}
