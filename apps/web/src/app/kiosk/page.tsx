import { createServerSupabase } from "@/lib/supabase/server";
import { KioskOberflaeche } from "@/components/KioskOberflaeche";
// Nur der Kiosk braucht diese Regeln (TCM-45); sie laden mit der Seite.
import "../ios-stil-kiosk.css";

export const dynamic = "force-dynamic";

/**
 * Kiosk-Ansicht für das Tablet an der Theke.
 *
 * Das Gerät ist als Thekengerät angemeldet (ich.theke), ohne eigene Person
 * und ohne den Kopf x-tcm-person.
 * Es sieht deshalb weder Buchungen noch Beitragsdaten - nur die Namensliste
 * und die Getränkekarte, beides über Funktionen, die genau das herausgeben und
 * sonst nichts.
 */
export default async function KioskSeite() {
  const supabase = await createServerSupabase();

  const [mitgliederRes, karteRes] = await Promise.all([
    supabase.rpc("verzeichnis", { p_suche: "" }),
    supabase.rpc("getraenkekarte"),
  ]);

  if (mitgliederRes.error || karteRes.error) {
    return (
      <div className="hinweis fehler">
        Dieses Gerät ist nicht als Kiosk freigeschaltet. Jemand aus dem Vorstand oder ein App Admin
        muss es unter Kiosk-Geräte eintragen.
      </div>
    );
  }

  return (
    <KioskOberflaeche
      mitglieder={mitgliederRes.data ?? []}
      artikel={karteRes.data ?? []}
    />
  );
}
