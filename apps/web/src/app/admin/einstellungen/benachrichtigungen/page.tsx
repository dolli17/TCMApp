import { translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { BenachrichtigungsFormular } from "@/components/EinstellungsGruppe";
import { EinstellungenKopf } from "@/components/EinstellungenNav";
import { Fehlerzustand } from "@/components/Fehlerzustand";

export const dynamic = "force-dynamic";

/**
 * Welche Benachrichtigung zusätzlich per E-Mail oder Push geht. Grundlage ist
 * der Katalog benachrichtigungsarten; es gibt keine RPC, die ihn liest, alle
 * Angemeldeten dürfen die Tabelle lesen. Geschrieben wird über
 * benachrichtigungsart_setzen.
 */
export default async function BenachrichtigungenSeite() {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase
    .from("benachrichtigungsarten")
    .select("art, gruppe, bezeichnung, mail, push, pflichtmail, rang")
    .order("rang")
    .order("bezeichnung");
  if (error) return <Fehlerzustand text={translateDbError(error)} />;

  return (
    <div className="verwaltung einstellungen-seite">
      <EinstellungenKopf
        titel="Benachrichtigungen"
        unterzeile="In der App erscheint jede Benachrichtigung. Hier steht, welche zusätzlich per E-Mail oder als Push gehen."
      />
      <BenachrichtigungsFormular arten={data ?? []} />
    </div>
  );
}
