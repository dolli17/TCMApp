import { translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { EinstellungenKopf } from "@/components/EinstellungenNav";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { FensterKnopf } from "@/components/FensterKnopf";
import { ThekeAnlegen, ThekenGeraete } from "@/components/ThekenGeraete";

export const dynamic = "force-dynamic";

/**
 * Thekengeräte (kiosk_geraete): anlegen über den Anmeldedienst
 * (theke_anlegen, darin kiosk_geraet_anlegen), Name und Ort ändern,
 * stilllegen, neues Passwort (theke_passwort).
 */
export default async function ThekeSeite() {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("kiosk_geraete");
  if (error) return <Fehlerzustand text={translateDbError(error)} />;

  return (
    <div className="verwaltung einstellungen-seite">
      <EinstellungenKopf titel="Thekengeräte" unterzeile="Die Geräte, an denen Mitglieder Getränke buchen">
        <FensterKnopf titel="Thekengerät anlegen" knopf="Thekengerät anlegen" knopfKurz="Anlegen">
          <ThekeAnlegen />
        </FensterKnopf>
      </EinstellungenKopf>
      <ThekenGeraete geraete={data ?? []} />
    </div>
  );
}
