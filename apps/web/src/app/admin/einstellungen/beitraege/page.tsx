import { translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { BeitragsartenPflege, type BeitragsartZeile } from "@/components/BeitragsartenPflege";
import { EinstellungsGruppe } from "@/components/EinstellungsGruppe";
import { EinstellungenKopf } from "@/components/EinstellungenNav";
import { Fehlerzustand } from "@/components/Fehlerzustand";

export const dynamic = "force-dynamic";

/** Beitragsarten mit ihren Preisen je Jahr und wann der Jahresbeitrag fällig ist. */
export default async function BeitraegeSeite({ searchParams }: { searchParams: Promise<{ jahr?: string }> }) {
  const { jahr: jahrParam } = await searchParams;
  const heute = new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date());
  const jahr = Number(jahrParam) || Number(heute.slice(0, 4));
  const supabase = await createServerSupabase();
  const [artenRes, einstellungRes] = await Promise.all([
    supabase.rpc("fee_type_overview", { p_year: jahr }),
    supabase.from("settings").select("key, value, value_type, label, description, updated_at").like("key", "fees.%").order("key"),
  ]);
  const fehler = artenRes.error ?? einstellungRes.error;
  if (fehler) return <Fehlerzustand text={translateDbError(fehler)} />;

  return (
    <div className="verwaltung einstellungen-seite">
      <EinstellungenKopf titel="Beiträge & Preise" unterzeile={`Beitragsarten und ihre Preise für ${jahr}, dazu die Fälligkeit des Jahresbeitrags.`} />
      <BeitragsartenPflege arten={(artenRes.data ?? []) as unknown as BeitragsartZeile[]} jahr={jahr} />
      <EinstellungsGruppe titel="Fälligkeit" text="Wann der Jahresbeitrag eingezogen wird." eintraege={einstellungRes.data ?? []} />
    </div>
  );
}
