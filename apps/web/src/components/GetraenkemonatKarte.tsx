"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { formatCents, type Database } from "@tcm/core";
import { FensterKnopf } from "@/components/FensterKnopf";
import { Gruppenkopf, Listenzeile } from "@/components/Listenzeile";

/** Zeile von getraenkemonate(p_anzahl). monat ist der Erste des Monats ("2026-09-01"). */
export type MonatZeile = Omit<
  Database["public"]["Functions"]["getraenkemonate"]["Returns"][number],
  "abgerechnet_am"
> & { abgerechnet_am: string | null };

const MONAT = new Intl.DateTimeFormat("de-DE", { month: "long", year: "numeric", timeZone: "UTC" });

/** "2026-09-01" -> Zahl der Monate, zum Vergleichen ohne Zeitzone. */
const monatsZahl = (monat: string) => Number(monat.slice(0, 4)) * 12 + Number(monat.slice(5, 7));
const monatsName = (m: MonatZeile) => MONAT.format(new Date(`${m.monat.slice(0, 10)}T12:00:00Z`));

/** Der Stand eines Monats: läuft, wartet auf den Monatslauf, abgerechnet. */
export function monatStand(m: MonatZeile, jetzt: number): { text: string; ton: string } {
  if (m.abgerechnet_am) return { text: "abgerechnet", ton: "gruen" };
  if (monatsZahl(m.monat) >= jetzt) return { text: "läuft", ton: "" };
  return { text: "wartet auf den Monatslauf", ton: "gelb" };
}

/**
 * Was bei einem Monat als Nächstes zu tun ist. Abgerechnet wird nicht mehr von
 * Hand: Der Monatslauf rechnet jeden vergangenen Monat ab und macht aus den
 * Entnahmen eine Forderung je Person. Danach bleibt das Einziehen; die
 * offenen Forderungen gehen mit dem nächsten Einzug.
 */
function naechsterSchritt(m: MonatZeile) {
  if (!m.abgerechnet_am || m.offen === 0) return null;
  return {
    marke: "Einziehen",
    knopf: "Einzug vorbereiten",
    text: `${m.offen} ${m.offen === 1 ? "Forderung ist" : "Forderungen sind"} über ${formatCents(m.offen_cent)} noch nicht eingezogen.`,
    href: "/admin/finanzen/einzuege/neu?art=getraenke",
  };
}

/**
 * Die Getränkemonate (getraenkemonate): Entnahmen, Personen, Summe und
 * Forderungen je Monat. Ein Klick auf einen Monat mit offenen Forderungen
 * öffnet das Blatt mit dem Weg zum Einzug.
 */
export function GetraenkemonatKarte({
  monate,
  vorgewaehlt,
}: {
  monate: MonatZeile[];
  /** „2026-09“: das Blatt dieses Monats steht gleich offen */
  vorgewaehlt?: string;
}) {
  const router = useRouter();
  const heute = new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date());
  const jetzt = monatsZahl(heute);

  const [gewaehlt, setGewaehlt] = useState<MonatZeile | null>(() => {
    const m = monate.find((z) => z.monat.slice(0, 7) === vorgewaehlt);
    return m && naechsterSchritt(m) ? m : null;
  });

  function schliessen() {
    setGewaehlt(null);
    // Sonst öffnet ein Neuladen das Blatt wieder
    if (vorgewaehlt) router.replace("/admin/getraenke", { scroll: false });
  }

  return (
    <section className="liste-abschnitt" id="getraenkemonate" aria-labelledby="h-getraenkemonate">
      <Gruppenkopf titel="Getränkemonate" id="h-getraenkemonate" />
      <p className="unterzeile">
        Ein vergangener Monat wird mit dem Monatslauf abgerechnet. Danach lässt er sich an der Theke nicht mehr
        verändern – so steht der Betrag fest, bevor er eingezogen wird.
      </p>

      {monate.length === 0 ? (
        <p className="leer-klein">Es gibt noch keine Abrechnungszeiträume.</p>
      ) : (
        <ul className="liste-gruppe" aria-label="Getränkemonate">
          {monate.map((m) => {
            const schritt = naechsterSchritt(m);
            const stand = monatStand(m, jetzt);
            return (
              <li key={m.monat}>
                <Listenzeile
                  symbol={m.monat.slice(5, 7)}
                  titel={monatsName(m)}
                  kontext={`${m.entnahmen} Entnahmen · ${m.personen} Mitglieder${m.forderungen ? ` · ${m.forderungen} Forderungen` : ""}`}
                  neben={
                    <span className="neben">
                      <span className="betrag tnum">{formatCents(m.summe_cent)}</span>
                      {/* Der nächste Schritt sieht aus wie ein Knopf, der Stand wie eine Marke (U51). */}
                      {schritt ? (
                        <span className="knopf leise klein">{schritt.marke}</span>
                      ) : (
                        <span className={`statusmarke ${stand.ton}`}>{stand.text}</span>
                      )}
                    </span>
                  }
                  pfeil={false}
                  /* Kein eigenes aria-label: der Name ist der sichtbare Text samt
                     Schritt, sonst widerspricht er ihm (WCAG 2.5.3). */
                  onClick={schritt ? () => setGewaehlt(m) : undefined}
                />
              </li>
            );
          })}
        </ul>
      )}

      {/* Der eine Schritt eines Monats steht im Blatt, nicht in der Zeile (Regel 4) */}
      {gewaehlt && (() => {
        const schritt = naechsterSchritt(gewaehlt);
        return (
          <FensterKnopf
            titel={monatsName(gewaehlt)}
            unterzeile={monatStand(gewaehlt, jetzt).text}
            offen
            onSchliessen={schliessen}
          >
            <dl className="angaben gruppe">
              <div><dt>Entnahmen</dt><dd className="tnum">{gewaehlt.entnahmen}</dd></div>
              <div><dt>Mitglieder</dt><dd className="tnum">{gewaehlt.personen}</dd></div>
              <div><dt>Summe</dt><dd className="tnum">{formatCents(gewaehlt.summe_cent)}</dd></div>
              <div><dt>Forderungen</dt><dd className="tnum">{gewaehlt.forderungen || "—"}</dd></div>
            </dl>
            {schritt && <p className="unterzeile">{schritt.text}</p>}
            {schritt && <Link className="knopf haupt block" href={schritt.href}>{schritt.knopf}</Link>}
          </FensterKnopf>
        );
      })()}
    </section>
  );
}
