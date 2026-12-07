import { translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { EinstellungsGruppe, type Einstellung } from "@/components/EinstellungsGruppe";
import { EinstellungenKopf } from "@/components/EinstellungenNav";
import { Fehlerzustand } from "@/components/Fehlerzustand";

export const dynamic = "force-dynamic";

/**
 * Die Reihenfolge des Boards (VwLastschrift). Der Mindestbetrag heißt in der
 * Datenbank noch nach den Getränken, gilt aber für jeden Einzug je Zahler.
 * „Einzug automatisch“ fehlt im Board; ohne ihn ließe sich die Automatik
 * nicht abschalten, deshalb steht er über dem Einzugstag.
 */
const EMPFAENGER = ["sepa.creditor_name", "sepa.creditor_id", "sepa.creditor_iban", "sepa.creditor_bic"];
const EINZUG = [
  "sepa.auto_collection", "sepa.collection_day", "sepa.prenotification_days", "drinks.min_debit_cents",
  "sepa.return_deadline_days", "sepa.pain_version",
];
const MANDAT = ["sepa.mandate_text_version"];

function auswahl(alle: Einstellung[], schluessel: string[]): Einstellung[] {
  return schluessel.flatMap((k) => alle.filter((e) => e.key === k));
}

export default async function LastschriftSeite() {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase
    .from("settings")
    .select("key, value, value_type, label, description, updated_at")
    .or("key.like.sepa.%,key.eq.drinks.min_debit_cents")
    .order("key");
  if (error) return <Fehlerzustand text={translateDbError(error)} />;
  const alle = data ?? [];
  const bekannt = new Set([...EMPFAENGER, ...EINZUG]);

  return (
    <div className="verwaltung einstellungen-seite">
      <EinstellungenKopf titel="Lastschrift & Bank" unterzeile="Was für jeden SEPA-Einzug gilt" />
      <EinstellungsGruppe titel="Verein als Zahlungsempfänger" text="Steht so auf jeder Lastschrift und in der Bankdatei." eintraege={auswahl(alle, EMPFAENGER)} />
      <EinstellungsGruppe titel="Einzug" text="Wann und wie gesammelt eingezogen wird." eintraege={auswahl(alle, EINZUG)} />
      <EinstellungsGruppe
        titel="SEPA-Mandat"
        text="Der Text, dem Mitglieder in der App zustimmen."
        eintraege={[...auswahl(alle, MANDAT), ...alle.filter((e) => !bekannt.has(e.key) && !MANDAT.includes(e.key))]}
      />
    </div>
  );
}
