import Link from "next/link";
import { createServerSupabase } from "@/lib/supabase/server";
import { FensterKnopf } from "@/components/FensterKnopf";
import { VerwaltungsKopf } from "@/components/VerwaltungsKopf";
import { AufstellungKarte, type Aufstellungszeile } from "@/components/AufstellungKarte";
import { MannschaftsFormular, type Mannschaft } from "@/components/MannschaftsFormular";
import type { Person } from "@/components/Personensuche";
import { translateDbError } from "@tcm/core";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { Leerzustand } from "@/components/Leerzustand";

export const dynamic = "force-dynamic";

export default async function MannschaftenSeite({
  searchParams,
}: {
  searchParams: Promise<{ bearbeiten?: string }>;
}) {
  const { bearbeiten } = await searchParams;
  // Das Rollenschloss steht im Layout - siehe app/admin/layout.tsx.

  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("team_overview");

  if (error) {
    return <Fehlerzustand text={translateDbError(error)} />;
  }

  const mannschaften = (data ?? []) as Mannschaft[];
  const inBearbeitung = mannschaften.find((m) => m.id === bearbeiten);

  // Aufstellung und Verzeichnis nur laden, wenn eine Mannschaft offen ist.
  let aufstellung: Aufstellungszeile[] = [];
  let verzeichnis: Person[] = [];
  if (inBearbeitung) {
    const [rosterRes, verzeichnisRes] = await Promise.all([
      supabase.rpc("team_roster", { p_team_id: inBearbeitung.id }),
      supabase.rpc("member_directory", { p_query: "" }),
    ]);
    aufstellung = (rosterRes.data ?? []) as Aufstellungszeile[];
    verzeichnis = (verzeichnisRes.data ?? []) as Person[];
  }

  return (
    <div className="verwaltung mannschaften-neu">
      <VerwaltungsKopf
        titel="Mannschaften"
        unterzeile="Wer spielt in welcher Mannschaft, und wer führt sie. Ein Spieler steht in höchstens einer Mannschaft – die meisten Mitglieder in keiner."
      >
        <FensterKnopf titel="Mannschaft anlegen" knopf="Mannschaft anlegen">
          <MannschaftsFormular key="neu" />
        </FensterKnopf>
      </VerwaltungsKopf>

      {mannschaften.length === 0 ? (
        <Leerzustand text="Noch keine Mannschaften angelegt. Die erste legst du oben über „Mannschaft anlegen“ an." />
      ) : (
        <div className="mannschaften-tabelle">
          <div className="mannschaften-spalten" aria-hidden="true">
            <span>Mannschaft</span>
            <span>Spieler</span>
            <span>Mannschaftsführer</span>
            <span />
          </div>
          <ul className="liste-gruppe" aria-label="Mannschaften">
            {mannschaften.map((m) => (
              <li key={m.id}>
                <Link className="mannschaft-zeile" href={`/admin/mitglieder/mannschaften?bearbeiten=${m.id}`}>
                  <span className="mannschaft-name">
                    <span className="mannschaft-zeichen" aria-hidden="true">
                      {m.name.replace(/[^A-ZÄÖÜ0-9]/g, "").slice(0, 3) || m.name.slice(0, 2)}
                    </span>
                    <b>{m.name}</b>
                    {!m.active && <span className="marke-klein">stillgelegt</span>}
                  </span>
                  <span className="mannschaft-zahl">
                    {m.member_count} Spieler
                  </span>
                  <span className={`mannschaft-fuehrer${m.captain_name ? "" : " ohne"}`}>
                    {m.captain_name ? <><span className="sr-only">Führer: </span>{m.captain_name}</> : "Noch niemand"}
                  </span>
                  <svg className="mannschaft-pfeil" viewBox="0 0 24 24" width="18" height="18" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="m9 18 6-6-6-6" /></svg>
                </Link>
              </li>
            ))}
          </ul>
        </div>
      )}

      {inBearbeitung && (
        // Der key baut das Formular beim Wechsel der Mannschaft neu auf.
        <FensterKnopf
          key={inBearbeitung.id}
          titel="Mannschaft bearbeiten"
          offen
          zurueck="/admin/mitglieder/mannschaften"
          breit
        >
          <MannschaftsFormular vorhanden={inBearbeitung} />
          <AufstellungKarte
            mannschaftId={inBearbeitung.id}
            aktiv={inBearbeitung.active}
            zeilen={aufstellung}
            verzeichnis={verzeichnis}
          />
        </FensterKnopf>
      )}
    </div>
  );
}
