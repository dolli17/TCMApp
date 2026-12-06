import { translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { EinstellungsGruppe } from "@/components/EinstellungsGruppe";
import { EinstellungenKopf } from "@/components/EinstellungenNav";
import { Fehlerzustand } from "@/components/Fehlerzustand";

export const dynamic = "force-dynamic";

/** Erst das Konto, dann das Freiwillige: nach Schlüssel käme die BIC vor der IBAN. */
const ZUERST = ["sepa.creditor_name", "sepa.creditor_iban", "sepa.creditor_bic", "sepa.creditor_id"];
const rang = (k: string) => (ZUERST.includes(k) ? ZUERST.indexOf(k) : ZUERST.length);

export default async function LastschriftSeite() {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase
    .from("settings")
    .select("key, value, value_type, label, description, updated_at")
    .like("key", "sepa.%")
    .order("key");
  if (error) return <Fehlerzustand text={translateDbError(error)} />;
  const alle = (data ?? []).sort((a, b) => rang(a.key) - rang(b.key));

  return (
    <div className="verwaltung einstellungen-seite">
      <EinstellungenKopf titel="Lastschrift & Bank" unterzeile="Das Vereinskonto, die Gläubiger-ID und wie eingezogen wird." />
      <EinstellungsGruppe titel="Vereinskonto" text="Auf dieses Konto gehen alle Einzüge." eintraege={alle.filter((e) => rang(e.key) < ZUERST.length)} />
      <EinstellungsGruppe titel="Einzug" text="Format, Vorabankündigung und Fristen." eintraege={alle.filter((e) => rang(e.key) === ZUERST.length)} />
    </div>
  );
}
