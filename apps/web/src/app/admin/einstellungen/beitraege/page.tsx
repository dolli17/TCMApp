import { translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { BeitragsartenPflege } from "@/components/BeitragsartenPflege";
import { EinstellungenKopf } from "@/components/EinstellungenNav";
import { Fehlerzustand } from "@/components/Fehlerzustand";

export const dynamic = "force-dynamic";

/**
 * Beitragsarten mit ihren Preisen je Jahr. Wann der Beitrag fällig ist,
 * steht nicht mehr hier: Der Beitragslauf legt die Forderungen mit dem
 * Monatslauf an, eingezogen wird mit dem nächsten Einzug (Lastschrift & Bank).
 */
export default async function BeitraegeSeite({ searchParams }: { searchParams: Promise<{ jahr?: string }> }) {
  const { jahr: jahrParam } = await searchParams;
  const heute = new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date());
  const jahr = Number(jahrParam) || Number(heute.slice(0, 4));
  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("beitragsarten_uebersicht", { p_jahr: jahr });
  if (error) return <Fehlerzustand text={translateDbError(error)} />;

  return (
    <div className="verwaltung einstellungen-seite">
      <EinstellungenKopf titel="Beiträge & Preise" unterzeile={`Beitragsarten und ihre Preise für ${jahr}.`} />
      <BeitragsartenPflege arten={data ?? []} jahr={jahr} />
    </div>
  );
}
