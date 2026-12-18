import { translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { KontoUnterseite } from "@/components/KontoUnterseite";
import { MerkmaleKarte } from "@/components/MerkmaleKarte";

export const dynamic = "force-dynamic";

/**
 * Einwilligungen und was die Person sonst selbst pflegt, etwa die
 * E-Mail-Benachrichtigungen (meine_merkmale).
 */
export default async function EinwilligungenSeite() {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("meine_merkmale");

  return (
    <KontoUnterseite pfad="/konto/einwilligungen"
      zuProfil
      titel="Einwilligungen"
      text="Jede Angabe gilt sofort und lässt sich jederzeit widerrufen."
    >
      {error ? (
        <Fehlerzustand kompakt titel="Die Einwilligungen ließen sich nicht laden." text={translateDbError(error)} />
      ) : (
        <MerkmaleKarte zeilen={data ?? []} titel="Einwilligungen" ohneTitel nurSelbstpflege />
      )}
      <p className="beschreibung">Jede Änderung wird protokolliert und ist für den Vorstand einsehbar.</p>
    </KontoUnterseite>
  );
}
