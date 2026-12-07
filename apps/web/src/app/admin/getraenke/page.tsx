import Link from "next/link";
import { createServerSupabase } from "@/lib/supabase/server";
import { GetraenkemonatKarte, type MonatZeile } from "@/components/GetraenkemonatKarte";
import { VerwaltungsKopf } from "@/components/VerwaltungsKopf";
import { translateDbError } from "@tcm/core";
import { Fehlerzustand } from "@/components/Fehlerzustand";

const MONAT = new Intl.DateTimeFormat("de-DE", { month: "long", year: "numeric" });

/**
 * Was bei der Abrechnung als Naechstes dran ist - abgelesen am Stand der
 * Monate (open -> closed -> charged -> angekuendigt), aeltester zuerst. Die
 * Knoepfe dazu stehen unveraendert in der Monatskarte.
 */
function naechsterSchritt(monate: MonatZeile[], heute: string): { titel: string; text: string } {
  const jetzt = Number(heute.slice(0, 4)) * 12 + Number(heute.slice(5, 7));
  const name = (m: MonatZeile) => MONAT.format(new Date(m.year, m.month - 1, 1));
  const aelteste = [...monate].sort((a, b) => a.year * 12 + a.month - (b.year * 12 + b.month));
  for (const m of aelteste) {
    // Ein Schritt (TCM-66): Abrechnen schließt einen offenen Monat gleich mit.
    if ((m.status === "open" && m.year * 12 + m.month < jetzt) || m.status === "closed") {
      return { titel: `${name(m)} abrechnen`, text: "Der Monat ist vorbei. Abrechnen macht daraus Forderungen je Mitglied; danach nimmt die Theke für ihn nichts mehr an." };
    }
    if (m.status === "charged" && m.offen > 0) {
      return { titel: `${name(m)} einziehen`, text: `${m.offen} Forderungen sind noch nicht eingezogen. Als Nächstes: Einzug vorbereiten – er kündigt an und legt die Lastschrift an.` };
    }
  }
  return { titel: "Alles abgerechnet", text: "Der laufende Monat wird nach seinem Ende abgerechnet." };
}

export const dynamic = "force-dynamic";

/**
 * Die Getränkemonate unter Finanzen: was die Theke gebucht hat, abrechnen und
 * einziehen. Die Karte mit ihren Preisen steht in den Einstellungen.
 */
export default async function GetraenkemonateSeite() {
  const supabase = await createServerSupabase();
  const monateRes = await supabase.rpc("billing_period_overview", { p_limit: 12 });

  const monate = (monateRes.data ?? []) as unknown as MonatZeile[];
  const heute = new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date());
  const schritt = naechsterSchritt(monate, heute);

  return (
    <div className="verwaltung">
      <VerwaltungsKopf
        titel="Getränkemonate"
        unterzeile="Was an der Theke gebucht wurde, Monat für Monat abgerechnet"
      >
        <Link className="knopf leise" href="/admin/einstellungen/getraenke">Getränkekarte</Link>
      </VerwaltungsKopf>

      {monateRes.error ? (
        <Fehlerzustand kompakt titel="Die Getränkemonate konnten nicht geladen werden." text={translateDbError(monateRes.error)} />
      ) : (
        <>
          <section className="naechster-schritt quer" aria-labelledby="h-abrechnung">
            <div>
              <div className="kicker" id="h-abrechnung">Nächster Schritt · Abrechnung</div>
              <b className="titel">{schritt.titel}</b>
              <p>{schritt.text}</p>
            </div>
          </section>
          <GetraenkemonatKarte monate={monate} />
        </>
      )}
    </div>
  );
}
