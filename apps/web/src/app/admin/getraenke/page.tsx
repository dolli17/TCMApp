import Link from "next/link";
import { createServerSupabase } from "@/lib/supabase/server";
import { GetraenkemonatKarte, type MonatZeile } from "@/components/GetraenkemonatKarte";
import { VerwaltungsKopf } from "@/components/VerwaltungsKopf";
import { MonatslaufStarten } from "@/components/MonatslaufStarten";
import { translateDbError } from "@tcm/core";
import { Fehlerzustand } from "@/components/Fehlerzustand";

const MONAT = new Intl.DateTimeFormat("de-DE", { month: "long", year: "numeric", timeZone: "UTC" });

/**
 * Was bei der Abrechnung als Nächstes dran ist, ältester Monat zuerst. Das
 * Abrechnen selbst übernimmt der Monatslauf; von Hand bleibt das Einziehen.
 */
function naechsterSchritt(monate: MonatZeile[], heute: string): { titel: string; text: string } {
  const zahl = (monat: string) => Number(monat.slice(0, 4)) * 12 + Number(monat.slice(5, 7));
  const jetzt = zahl(heute);
  const name = (m: MonatZeile) => MONAT.format(new Date(`${m.monat.slice(0, 10)}T12:00:00Z`));
  const aelteste = [...monate].sort((a, b) => zahl(a.monat) - zahl(b.monat));
  for (const m of aelteste) {
    if (!m.abgerechnet_am && zahl(m.monat) < jetzt) {
      return { titel: `${name(m)} wird abgerechnet`, text: "Der Monat ist vorbei. Der Monatslauf macht daraus Forderungen je Mitglied; danach nimmt die Theke für ihn nichts mehr an." };
    }
    if (m.abgerechnet_am && m.offen > 0) {
      return { titel: `${name(m)} einziehen`, text: `${m.offen} Forderungen sind noch nicht eingezogen. Sie gehen mit dem nächsten Einzug.` };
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
  const monateRes = await supabase.rpc("getraenkemonate", { p_anzahl: 12 });

  const monate: MonatZeile[] = monateRes.data ?? [];
  const heute = new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date());
  const schritt = naechsterSchritt(monate, heute);

  return (
    <div className="verwaltung getraenkemonate-seite">
      <VerwaltungsKopf
        titel="Getränkemonate"
        unterzeile="Was an der Theke gebucht wurde, Monat für Monat abgerechnet"
      >
        <Link className="knopf leise" href="/admin/einstellungen/getraenke">Getränkekarte</Link>
        <MonatslaufStarten stand={monate} />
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
