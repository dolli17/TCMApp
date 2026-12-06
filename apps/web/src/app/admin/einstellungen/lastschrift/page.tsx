import { translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { EinstellungsGruppe } from "@/components/EinstellungsGruppe";
import { EinstellungenKopf } from "@/components/EinstellungenNav";
import { Fehlerzustand } from "@/components/Fehlerzustand";

export const dynamic = "force-dynamic";

/** Erst das Konto, dann das Freiwillige: nach Schlüssel käme die BIC vor der IBAN. */
const ZUERST = ["sepa.creditor_name", "sepa.creditor_id", "sepa.creditor_iban", "sepa.creditor_bic"];
const EINZUG = ["sepa.auto_collection", "sepa.collection_day", "sepa.prenotification_days", "sepa.return_deadline_days", "sepa.pain_version"];
const nach = (liste: string[]) => (a: { key: string }, b: { key: string }) => liste.indexOf(a.key) - liste.indexOf(b.key);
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
      <EinstellungenKopf titel="Lastschrift & Bank" unterzeile="Was für jeden SEPA-Einzug gilt" />
      <EinstellungsGruppe titel="Verein als Zahlungsempfänger" text="Steht so auf jeder Lastschrift und in der Bankdatei." eintraege={alle.filter((e) => rang(e.key) < ZUERST.length)} />
      <EinstellungsGruppe titel="Einzug" text="Wann und wie gesammelt eingezogen wird." eintraege={alle.filter((e) => EINZUG.includes(e.key)).sort(nach(EINZUG))} />
      <EinstellungsGruppe titel="SEPA-Mandat" text="Der Text, dem Mitglieder in der App zustimmen." eintraege={alle.filter((e) => rang(e.key) === ZUERST.length && !EINZUG.includes(e.key))} />
    </div>
  );
}
