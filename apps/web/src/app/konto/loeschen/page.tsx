import { KONTO_LOESCHEN_TEXT, KUENDIGUNG_TEXT, kuendigungStand, meinProfilLesen, translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { KontoUnterseite } from "@/components/KontoUnterseite";
import { KontoLoeschenKarte, KuendigungKarte } from "@/components/KontoloeschungFormular";

export const dynamic = "force-dynamic";

/**
 * Kündigen und Konto löschen (Apple-Regel 5.1.1(v), U44). Solange eine
 * Mitgliedschaft nicht beendet ist, steht oben die Kündigung mit ihrem
 * Stand (kuendigungStand); das Löschen steht immer darunter, mit dem, was
 * dagegen steht (konto_loeschen_pruefen).
 */
export default async function KontoLoeschenSeite() {
  const supabase = await createServerSupabase();
  const [profilRes, hindernisseRes] = await Promise.all([
    supabase.rpc("mein_profil"),
    supabase.rpc("konto_loeschen_pruefen"),
  ]);

  const profil = profilRes.error ? null : meinProfilLesen(profilRes.data);
  const kuendigung = kuendigungStand(profil?.mitgliedschaft ?? null);
  const mitKuendigung = kuendigung !== null && kuendigung.stand !== "beendet";
  const fehler = profilRes.error ?? hindernisseRes.error;

  return (
    <KontoUnterseite zuProfil pfad="/konto/loeschen" titel={mitKuendigung ? KUENDIGUNG_TEXT.titel : KONTO_LOESCHEN_TEXT.titel}>
      {fehler ? (
        <Fehlerzustand kompakt titel="Das ließ sich gerade nicht laden." text={translateDbError(fehler)} />
      ) : (
        <>
          {mitKuendigung && kuendigung && <KuendigungKarte stand={kuendigung} />}
          {mitKuendigung && <h2 className="gruppen-kopf">{KONTO_LOESCHEN_TEXT.titel}</h2>}
          <KontoLoeschenKarte hindernisse={hindernisseRes.data ?? []} />
        </>
      )}
    </KontoUnterseite>
  );
}
