import { einstellungenGruppieren, translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { einstellungenLaden } from "@/lib/einstellungen";
import { EinstellungsGruppe } from "@/components/EinstellungsGruppe";
import { EinstellungenKopf } from "@/components/EinstellungenNav";
import { Fehlerzustand } from "@/components/Fehlerzustand";

export const dynamic = "force-dynamic";

/**
 * Lastschrift & Bank (Board VwLastschrift): der Verein als Gläubiger und
 * wann eingezogen wird, in der Reihenfolge des Kerns (EINSTELLUNGS_GRUPPEN).
 * Das Format der Bankdatei steht beim Gläubiger, weil es zur Bank gehört.
 */
export default async function LastschriftSeite() {
  const supabase = await createServerSupabase();
  const { zeilen, error } = await einstellungenLaden(supabase, ["sepa", "einzug"]);
  if (error) return <Fehlerzustand text={translateDbError(error)} />;
  const gruppe = (id: string) => einstellungenGruppieren(zeilen).find((g) => g.id === id)?.zeilen ?? [];

  return (
    <div className="verwaltung einstellungen-seite">
      <EinstellungenKopf titel="Lastschrift & Bank" unterzeile="Was für jeden SEPA-Einzug gilt" />
      <EinstellungsGruppe titel="Verein als Zahlungsempfänger" text="Steht so auf jeder Lastschrift und in der Bankdatei." eintraege={gruppe("sepa")} />
      <EinstellungsGruppe titel="Einzug" text="Wann und wie gesammelt eingezogen wird." eintraege={gruppe("einzug")} />
    </div>
  );
}
