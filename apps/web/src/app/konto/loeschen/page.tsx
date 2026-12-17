import { KONTO_LOESCHEN_TEXT, KUENDIGUNG_TEXT, kuendigungStand, meinProfilLesen, translateDbError } from "@tcm/core";
import { handelnAbgelehntBehandeln, kontoBasis, supabaseFuerPerson } from "@/lib/person";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { KontoUnterseite } from "@/components/KontoUnterseite";
import { KontoLoeschenKarte, KuendigungKarte } from "@/components/KontoloeschungFormular";

export const dynamic = "force-dynamic";

/**
 * Kündigen und Konto löschen (Apple-Regel 5.1.1(v), U44), für die gewählte
 * Person; ein Elternteil geht beide Wege für sein Kind. Solange eine
 * Mitgliedschaft nicht beendet ist, steht oben die Kündigung mit ihrem
 * Stand (kuendigungStand); das Löschen steht immer darunter, mit dem, was
 * dagegen steht (konto_loeschen_pruefen).
 */
export default async function KontoLoeschenSeite() {
  const supabase = await supabaseFuerPerson();
  const basis = await kontoBasis();
  const [profilRes, hindernisseRes] = await Promise.all([
    supabase.rpc("mein_profil"),
    supabase.rpc("konto_loeschen_pruefen"),
  ]);
  await handelnAbgelehntBehandeln(profilRes.error);
  await handelnAbgelehntBehandeln(hindernisseRes.error);

  const profil = profilRes.error ? null : meinProfilLesen(profilRes.data);
  const name = basis !== "/konto" && profil ? `${profil.vorname} ${profil.nachname}` : null;
  const kuendigung = kuendigungStand(profil?.mitgliedschaft ?? null);
  const mitKuendigung = kuendigung !== null && kuendigung.stand !== "beendet";
  const fehler = profilRes.error ?? hindernisseRes.error;

  return (
    <KontoUnterseite zuProfil pfad="/konto/loeschen" titel={mitKuendigung ? KUENDIGUNG_TEXT.titel : KONTO_LOESCHEN_TEXT.titel}>
      {fehler ? (
        <Fehlerzustand kompakt titel="Das ließ sich gerade nicht laden." text={translateDbError(fehler)} />
      ) : (
        <>
          {mitKuendigung && kuendigung && <KuendigungKarte name={name} stand={kuendigung} zurueck={basis} />}
          {mitKuendigung && <h2 className="gruppen-kopf">{KONTO_LOESCHEN_TEXT.titel}</h2>}
          <KontoLoeschenKarte name={name} hindernisse={hindernisseRes.data ?? []} zurueck="/konto" />
        </>
      )}
    </KontoUnterseite>
  );
}
