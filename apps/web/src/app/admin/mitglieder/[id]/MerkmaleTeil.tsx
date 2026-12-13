import Link from "next/link";
import { translateDbError } from "@tcm/core";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { MerkmaleKarte } from "@/components/MerkmaleKarte";
import { createServerSupabase } from "@/lib/supabase/server";
import { merkmalEntfernenVerwaltung, merkmalSetzenVerwaltung } from "./aktionen";

/**
 * Merkmale und Einwilligungen einer Person in der Verwaltung
 * (merkmale_verwaltung). Die Karte gehört zum Konto (W3); hier bekommt sie
 * die Fassungen der Verwaltung, an die Person gebunden.
 */
export async function MerkmaleTeil({ id }: { id: string }) {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("merkmale_verwaltung", { p_person_id: id });

  if (error) return <Fehlerzustand text={translateDbError(error)} />;

  return (
    <>
      <MerkmaleKarte
        zeilen={data ?? []}
        setzen={merkmalSetzenVerwaltung.bind(null, id)}
        entfernen={merkmalEntfernenVerwaltung.bind(null, id)}
        text="Frei definierbare Angaben. Neue Merkmale legt der Vorstand unter Einstellungen an."
      />
      <p className="beschreibung">
        <Link href="/admin/einstellungen/mitgliederfelder">Mitgliederfelder verwalten →</Link>
      </p>
    </>
  );
}
