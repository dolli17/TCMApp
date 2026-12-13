import Link from "next/link";
import { ANTRAG_BESTAETIGUNG, antragBestaetigungStand } from "@tcm/core";
import { AnmeldeBuehne } from "@/components/AnmeldeBuehne";
import { AnmeldeHinweis } from "@/components/AnmeldeFeld";
import { createServerSupabase } from "@/lib/supabase/server";
import { antragBestaetigen } from "../aktionen";

export const dynamic = "force-dynamic";

export const metadata = {
  title: "Antrag bestätigen – TC Muckensturm",
};

/**
 * Der Link aus der Bestätigungsmail (S22).
 *
 * Die Seite fragt nur nach, wo der Link steht (antrag_bestaetigung_stand),
 * und bestätigt erst auf Knopfdruck (antrag_bestaetigen): Linkprüfer in
 * Postfächern öffnen jeden Link einmal, und das soll keinen Antrag an den
 * Vorstand schicken. Nach dem Knopf lädt dieselbe Seite neu und zeigt
 * „bestätigt“ – auch bei jedem weiteren Klick auf den Link. Die Sätze stehen
 * im Kern (ANTRAG_BESTAETIGUNG).
 */
export default async function BestaetigenSeite({
  searchParams,
}: {
  searchParams: Promise<{ token?: string; fehler?: string }>;
}) {
  const { token = "", fehler } = await searchParams;

  const supabase = await createServerSupabase();
  const { data, error } = token
    ? await supabase.rpc("antrag_bestaetigung_stand", { p_token: token })
    : { data: "abgelaufen", error: null };
  // Lässt sich der Stand nicht lesen, bleibt der Knopf: ein zweiter Versuch schadet nicht.
  const stand = error ? "offen" : antragBestaetigungStand(data);
  const t = ANTRAG_BESTAETIGUNG[stand];

  if (stand === "bestaetigt" || stand === "schon_bestaetigt") {
    return (
      <AnmeldeBuehne titel={t.titel} unterzeile={t.unterzeile} karte>
          <div className="anmelde-gruppe">
            <AnmeldeHinweis ok>{t.hinweis}</AnmeldeHinweis>
          </div>
          {t.text.map((absatz) => (
            <p key={absatz} className="beschreibung">{absatz}</p>
          ))}
      </AnmeldeBuehne>
    );
  }

  if (stand === "offen") {
    return (
      <AnmeldeBuehne titel={t.titel} unterzeile={t.unterzeile} karte>
          <form action={antragBestaetigen}>
            <input type="hidden" name="token" value={token} />

            <p className="beschreibung" style={{ marginTop: 0 }}>{t.hinweis}</p>

            {(fehler || error) && (
              <div className="anmelde-gruppe">
                <AnmeldeHinweis>Das hat gerade nicht geklappt. Bitte versuch es noch einmal.</AnmeldeHinweis>
              </div>
            )}

            <button className="knopf haupt gross block">Antrag bestätigen</button>
          </form>
      </AnmeldeBuehne>
    );
  }

  return (
    <AnmeldeBuehne titel={t.titel} unterzeile={t.unterzeile} karte>
        <div className="anmelde-gruppe">
          <AnmeldeHinweis>{t.hinweis}</AnmeldeHinweis>
        </div>
        {t.text.map((absatz) => (
          <p key={absatz} className="beschreibung">{absatz}</p>
        ))}
        <Link className="knopf haupt gross block" href="/antrag">
          Antrag neu stellen
        </Link>
    </AnmeldeBuehne>
  );
}
