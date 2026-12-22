import { translateDbError } from "@tcm/core";
import { EinstellungenKopf } from "@/components/EinstellungenNav";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { RechtstextePflege } from "@/components/RechtstextePflege";
import { createServerSupabase } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

/** Satzung, Beitragsordnung und Datenschutz mit allen Fassungen (rechtstexte_uebersicht, TCM-134). */
export default async function RechtstexteSeite() {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("rechtstexte_uebersicht");

  return (
    <div className="verwaltung einstellungen-seite">
      <EinstellungenKopf
        titel="Rechtstexte"
        unterzeile="Satzung, Beitragsordnung und Datenschutz. Neue Mitglieder stimmen ihnen im Onboarding zu."
      />
      {error ? <Fehlerzustand text={translateDbError(error)} /> : <RechtstextePflege fassungen={data ?? []} />}
    </div>
  );
}
