import Link from "next/link";
import { translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { einstellungenLaden } from "@/lib/einstellungen";
import { EinstellungsGruppe } from "@/components/EinstellungsGruppe";
import { EinstellungenKopf } from "@/components/EinstellungenNav";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { FensterKnopf } from "@/components/FensterKnopf";
import { GetraenkFormular, GetraenkeVerwaltung } from "@/components/GetraenkeVerwaltung";

export const dynamic = "force-dynamic";

/**
 * Die Getränkekarte mit Preisen und die Regeln der Strichliste. Abgerechnet
 * wird je Monat vom Monatslauf (Finanzen → Getränkemonate). Der Mindestbetrag
 * gilt für jeden Einzug und steht deshalb unter Lastschrift & Bank.
 */
export default async function GetraenkeEinstellungen() {
  const supabase = await createServerSupabase();
  const [karteRes, einstellungen] = await Promise.all([
    supabase.rpc("getraenke_uebersicht"),
    einstellungenLaden(supabase, ["getraenke"]),
  ]);
  if (einstellungen.error) return <Fehlerzustand text={translateDbError(einstellungen.error)} />;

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
        <GetraenkeVerwaltung getraenke={karteRes.data ?? []} />
      )}
      <EinstellungsGruppe
        titel="Strichliste"
        text="Was Mitglieder an der Theke selbst korrigieren dürfen."
        eintraege={einstellungen.zeilen}
      />
      <p className="einstellungen-verweis"><Link href="/admin/getraenke">Zu den Getränkemonaten</Link> – was je Monat abgerechnet und eingezogen ist.</p>
    </div>
  );
}
