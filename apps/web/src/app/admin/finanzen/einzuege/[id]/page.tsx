import { notFound } from "next/navigation";
import { einzugLesen, klaerungenLesen, ohneMandatLesen, translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { LastschriftLauf, type NichtDabei } from "@/components/LastschriftLauf";

export const dynamic = "force-dynamic";

const BERLIN = new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" });

/** Vorgabe von einzug.eingezogen_nach_tagen, falls die Einstellung fehlt. */
const EINGEZOGEN_NACH_TAGEN = 5;

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/**
 * Ein Einzug: Kopf und Lastschriften aus einzug(p_id). Im Entwurf dazu, was
 * nicht dabei ist (ohne_mandat, klaerungen).
 */
export default async function EinzugSeite({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (!UUID.test(id)) notFound();
  const supabase = await createServerSupabase();

  const [einzugRes, einstellungRes, ohneRes, klaerungRes] = await Promise.all([
    supabase.rpc("einzug", { p_id: id }),
    supabase.from("einstellungen").select("wert").eq("schluessel", "einzug.eingezogen_nach_tagen").maybeSingle(),
    supabase.rpc("ohne_mandat"),
    supabase.rpc("klaerungen"),
  ]);

  // no_data_found: „Diesen Einzug gibt es nicht.“
  if (einzugRes.error?.code === "P0002") notFound();
  if (einzugRes.error) {
    return (
      <div className="verwaltung">
        <Fehlerzustand titel="Der Einzug ließ sich nicht laden." text={translateDbError(einzugRes.error)} />
      </div>
    );
  }
  const einzug = einzugLesen(einzugRes.data);

  const ohne = ohneRes.error ? [] : ohneMandatLesen(ohneRes.data);
  const klaerungen = klaerungRes.error ? [] : klaerungenLesen(klaerungRes.data);
  const summe = (z: readonly { summe_cent?: number; betrag_cent?: number }[]) =>
    z.reduce((s, x) => s + (x.summe_cent ?? x.betrag_cent ?? 0), 0);
  const nichtDabei: NichtDabei[] = [
    {
      text: "Personen ohne gültiges Mandat – die Forderungen warten",
      anzahl: ohne.length, summe_cent: summe(ohne), ton: "gelb" as const,
      href: "/admin/finanzen?abschnitt=forderungen&stand=offen",
    },
    {
      text: "Rückgaben zur Klärung – gehen erst nach der Klärung mit",
      anzahl: klaerungen.length, summe_cent: summe(klaerungen), ton: "rot" as const,
      href: "/admin/finanzen?abschnitt=forderungen&stand=zur_klaerung",
    },
  ].filter((n) => n.anzahl > 0);

  const nachTagen = Number(einstellungRes.data?.wert ?? EINGEZOGEN_NACH_TAGEN);

  return (
    <LastschriftLauf
      einzug={einzug}
      heute={BERLIN.format(new Date())}
      eingezogenNachTagen={Number.isFinite(nachTagen) ? nachTagen : EINGEZOGEN_NACH_TAGEN}
      nichtDabei={nichtDabei}
    />
  );
}
