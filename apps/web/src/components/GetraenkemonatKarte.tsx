"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import { formatCents } from "@tcm/core";
import { monatAbrechnen, monatSchliessen } from "@/app/admin/finanzen/aktionen";
import { FensterKnopf } from "@/components/FensterKnopf";
import { Gruppenkopf, Listenzeile } from "@/components/Listenzeile";

export interface MonatZeile {
  id: string;
  year: number;
  month: number;
  status: "open" | "closed" | "charged";
  buchungen: number;
  mitglieder: number;
  summe_cents: number;
  forderungen: number;
  offen: number;
  offen_cents: number;
  closed_at: string | null;
  charged_at: string | null;
}

const MONAT = new Intl.DateTimeFormat("de-DE", { month: "long", year: "numeric" });

const STAND: Record<MonatZeile["status"], string> = {
  open: "offen",
  closed: "geschlossen",
  charged: "abgerechnet",
};
const STAND_TON: Record<MonatZeile["status"], string> = { open: "", closed: "gelb", charged: "gruen" };

/**
 * Was bei einem Monat als Naechstes zu tun ist: erst schliessen, dann
 * abrechnen, dann einziehen. Der laufende Monat hat noch nichts zu tun.
 */
function naechsterSchritt(m: MonatZeile, jetzt: number) {
  if (m.status === "open") {
    return m.year * 12 + m.month >= jetzt
      ? null
      : { marke: "Schließen", knopf: "Monat schließen", text: "Schließen friert die Summe ein; danach nimmt die Theke für diesen Monat nichts mehr an." };
  }
  if (m.status === "closed") {
    return { marke: "Abrechnen", knopf: "Forderungen erzeugen", text: "Die Summe steht fest. Das Abrechnen macht daraus Forderungen je Mitglied." };
  }
  if (m.offen > 0) {
    // Angekuendigt wird mit dem Einzug, nicht hier: dort steht der Tag fest,
    // an dem abgebucht wird, und wer mitgeht.
    const gruppe = `drinks|${m.year}-${String(m.month).padStart(2, "0")}|`;
    return {
      marke: "Einziehen",
      knopf: "Einzug vorbereiten",
      text: `${m.offen} ${m.offen === 1 ? "Forderung ist" : "Forderungen sind"} noch nicht eingezogen.`,
      href: `/admin/finanzen/einzuege/neu?gruppe=${encodeURIComponent(gruppe)}`,
    };
  }
  return null;
}

/**
 * Der Getränkemonat in zwei Schritten.
 *
 * Schließen und Abrechnen sind bewusst getrennt: das Schließen friert die
 * Summe ein (ab da nimmt die Theke für diesen Monat nichts mehr an), erst das
 * Abrechnen macht Forderungen daraus. Dazwischen kann der Vorstand die Zahlen
 * ansehen — was nach dem Abrechnen niemandem mehr hilft.
 */
export function GetraenkemonatKarte({
  monate,
  vorgewaehlt,
}: {
  monate: MonatZeile[];
  /** „2026-09“: das Blatt dieses Monats steht gleich offen (Hauptaktion der Kasse) */
  vorgewaehlt?: string;
}) {
  const router = useRouter();
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();

  // Numerisch vergleichen statt über Date: `new Date("2026-08-01")` ist
  // UTC-Mitternacht, `new Date(2026, 7, 1)` Ortszeit-Mitternacht — der laufende
  // Monat rutschte damit zwei Stunden lang durch und bekam einen Knopf, den die
  // Datenbank ohnehin abweist.
  const heute = new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date());
  const jetzt = Number(heute.slice(0, 4)) * 12 + Number(heute.slice(5, 7));

  const [gewaehlt, setGewaehlt] = useState<MonatZeile | null>(() => {
    const m = monate.find((z) => `${z.year}-${String(z.month).padStart(2, "0")}` === vorgewaehlt);
    return m && naechsterSchritt(m, jetzt) ? m : null;
  });

  function schliessen() {
    setGewaehlt(null);
    // Sonst öffnet ein Neuladen das Blatt wieder
    if (vorgewaehlt) router.replace("/admin/finanzen?abschnitt=uebersicht", { scroll: false });
  }

  return (
    <section className="liste-abschnitt" id="getraenkemonate" aria-labelledby="h-getraenkemonate">
      <Gruppenkopf titel="Getränkemonate" id="h-getraenkemonate" />
      <p className="unterzeile">
        Erst schließen, dann abrechnen. Ein geschlossener Monat lässt sich an der Theke nicht
        mehr verändern – nur so steht der Betrag fest, bevor er eingezogen wird.
      </p>

      {meldung && (
        <div className={`hinweis ${meldung.ok ? "erfolg" : "fehler"}`} role="status">
          {meldung.text}
        </div>
      )}

      {monate.length === 0 ? (
        <p className="leer-klein">Es gibt noch keine Abrechnungszeiträume.</p>
      ) : (
        <ul className="liste-gruppe" aria-label="Getränkemonate">
          {monate.map((m) => {
            const schritt = naechsterSchritt(m, jetzt);
            return (
              <li key={m.id}>
                <Listenzeile
                  symbol={String(m.month).padStart(2, "0")}
                  titel={MONAT.format(new Date(m.year, m.month - 1, 1))}
                  kontext={`${m.buchungen} Entnahmen · ${m.mitglieder} Mitglieder${m.forderungen ? ` · ${m.forderungen} Forderungen` : ""}`}
                  neben={
                    <span className="neben">
                      <span className="betrag tnum">{formatCents(m.summe_cents)}</span>
                      {/* Der nächste Schritt sieht aus wie ein Knopf, der Stand wie eine
                          Marke - vorher lagen „schließen“ und „offen“ gleich da (U51). */}
                      {schritt ? (
                        <span className="knopf leise klein" aria-hidden="true">{schritt.marke}</span>
                      ) : (
                        <span className={`statusmarke ${STAND_TON[m.status]}`}>{STAND[m.status]}</span>
                      )}
                    </span>
                  }
                  pfeil={false}
                  label={schritt ? `${MONAT.format(new Date(m.year, m.month - 1, 1))}, ${formatCents(m.summe_cents)}: ${schritt.knopf}` : undefined}
                  onClick={schritt ? () => setGewaehlt(m) : undefined}
                />
              </li>
            );
          })}
        </ul>
      )}

      {/* Der eine Schritt eines Monats steht im Blatt, nicht in der Zeile (Regel 4) */}
      {gewaehlt && (() => {
        const schritt = naechsterSchritt(gewaehlt, jetzt);
        return (
          <FensterKnopf
            titel={MONAT.format(new Date(gewaehlt.year, gewaehlt.month - 1, 1))}
            unterzeile={STAND[gewaehlt.status]}
            offen
            onSchliessen={schliessen}
          >
            <dl className="angaben gruppe">
              <div><dt>Entnahmen</dt><dd className="tnum">{gewaehlt.buchungen}</dd></div>
              <div><dt>Mitglieder</dt><dd className="tnum">{gewaehlt.mitglieder}</dd></div>
              <div><dt>Summe</dt><dd className="tnum">{formatCents(gewaehlt.summe_cents)}</dd></div>
              <div><dt>Forderungen</dt><dd className="tnum">{gewaehlt.forderungen || "—"}</dd></div>
            </dl>
            {schritt && <p className="unterzeile">{schritt.text}</p>}
            {schritt?.href && (
              <Link className="knopf haupt block" href={schritt.href}>{schritt.knopf}</Link>
            )}
            {schritt && !schritt.href && (
              <button
                type="button"
                className="knopf haupt block"
                disabled={laeuft}
                onClick={() =>
                  starte(async () => {
                    const e =
                      gewaehlt.status === "open"
                        ? await monatSchliessen(gewaehlt.year, gewaehlt.month)
                        : await monatAbrechnen(gewaehlt.year, gewaehlt.month, null);
                    setMeldung({ ok: e.ok, text: e.meldung });
                    if (e.ok) schliessen();
                  })
                }
              >
                {schritt.knopf}
              </button>
            )}
          </FensterKnopf>
        );
      })()}
    </section>
  );
}
