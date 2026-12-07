import Link from "next/link";
import { translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { EinstellungsGruppe } from "@/components/EinstellungsGruppe";
import { EinstellungenKopf } from "@/components/EinstellungenNav";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { FensterKnopf } from "@/components/FensterKnopf";
import { GetraenkFormular, GetraenkeVerwaltung, type GetraenkZeile } from "@/components/GetraenkeVerwaltung";

export const dynamic = "force-dynamic";

/**
 * Die Getränkekarte mit Preisen und die Regeln der Strichliste. Abgerechnet
 * wird je Monat unter Finanzen → Getränkemonate. Der Mindestbetrag gilt für
 * jeden Einzug und steht deshalb unter Lastschrift & Bank.
 */
export default async function GetraenkeEinstellungen() {
  const supabase = await createServerSupabase();
  const [karteRes, einstellungRes] = await Promise.all([
    supabase.rpc("drink_item_overview"),
    supabase.from("settings").select("key, value, value_type, label, description, updated_at").like("key", "drinks.%").order("key"),
  ]);
  if (einstellungRes.error) return <Fehlerzustand text={translateDbError(einstellungRes.error)} />;

  return (
    <div className="verwaltung einstellungen-seite">
      <EinstellungenKopf titel="Getränke" unterzeile="Die Karte an der Theke mit ihren Preisen">
        <FensterKnopf titel="Getränk anlegen" knopf="Getränk anlegen" knopfKurz="Anlegen">
          <GetraenkFormular />
        </FensterKnopf>
      </EinstellungenKopf>
      {karteRes.error ? (
        <Fehlerzustand kompakt titel="Die Getränkekarte konnte nicht geladen werden." text={translateDbError(karteRes.error)} />
      ) : (
        <GetraenkeVerwaltung getraenke={(karteRes.data ?? []) as unknown as GetraenkZeile[]} />
      )}
      <EinstellungsGruppe
        titel="Strichliste"
        text="Was Mitglieder an der Theke selbst korrigieren dürfen."
        eintraege={(einstellungRes.data ?? []).filter((e) => e.key !== "drinks.min_debit_cents")}
      />
      <p className="einstellungen-verweis"><Link href="/admin/getraenke">Zu den Getränkemonaten</Link> – abrechnen und einziehen.</p>
    </div>
  );
}
