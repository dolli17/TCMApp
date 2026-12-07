"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import { formatCents } from "@tcm/core";
import { monatAbrechnen } from "@/app/admin/finanzen/aktionen";
import { FensterKnopf } from "@/components/FensterKnopf";
import { Gruppenkopf, Listenzeile } from "@/components/Listenzeile";
import { Rueckfrage } from "@/components/Rueckfrage";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckmeldung } from "@/components/Rueckmeldung";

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
const MONATSNAME = new Intl.DateTimeFormat("de-DE", { month: "long" });

const STAND: Record<MonatZeile["status"], string> = {
  open: "offen",
  closed: "geschlossen",
  charged: "abgerechnet",
};
const STAND_TON: Record<MonatZeile["status"], string> = { open: "", closed: "gelb", charged: "gruen" };

/**
 * Was bei einem Monat als Naechstes zu tun ist: abrechnen, dann einziehen.
 * Abrechnen ist ein Schritt (TCM-66): ein offener vergangener Monat wird
 * dabei auch geschlossen, ein schon geschlossener (Altfall) nur abgerechnet.
 * Der laufende Monat hat noch nichts zu tun.
 */
function naechsterSchritt(m: MonatZeile, jetzt: number) {
  if (m.status !== "charged") {
    if (m.status === "open" && m.year * 12 + m.month >= jetzt) return null;
    const name = MONATSNAME.format(new Date(m.year, m.month - 1, 1));
    return {
      marke: "Abrechnen",
      knopf: `${name} abrechnen`,
      text: "Abrechnen macht aus den Entnahmen eine Forderung je Mitglied.",
      frage: `Mit dem Abrechnen nimmt die Theke für ${name} nichts mehr an, und für jedes Mitglied entsteht eine Forderung. Abgebucht wird erst mit dem Einzug.`,
    };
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
      frage: undefined,
    };
  }
  return null;
}

/**
 * Der Getränkemonat in einem Schritt (TCM-66).
 *
 * „<Monat> abrechnen“ schließt den Monat (ab da nimmt die Theke für ihn nichts
 * mehr an) und macht in derselben Transaktion Forderungen daraus. Vorher
 * kommt eine Rückfrage mit Mitgliedern und Summe; früher waren das zwei
 * Knöpfe, „Monat schließen“ und „Forderungen erzeugen“.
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
  const [frage, setFrage] = useState(false);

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
    setFrage(false);
    setGewaehlt(null);
    // Sonst öffnet ein Neuladen das Blatt wieder
    if (vorgewaehlt) router.replace("/admin/finanzen?abschnitt=uebersicht", { scroll: false });
  }

  return (
    <section className="liste-abschnitt" id="getraenkemonate" aria-labelledby="h-getraenkemonate">
      <Gruppenkopf titel="Getränkemonate" id="h-getraenkemonate" />
      <p className="unterzeile">
        Ein vergangener Monat wird abgerechnet. Danach lässt er sich an der Theke nicht mehr
        verändern – so steht der Betrag fest, bevor er eingezogen wird.
      </p>

      {meldung && (
        <Rueckmeldung meldung={meldung} />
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
                        <span className="knopf leise klein">{schritt.marke}</span>
                      ) : (
                        <span className={`statusmarke ${STAND_TON[m.status]}`}>{STAND[m.status]}</span>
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
            {schritt?.frage && (
              <button data-laden type="button" className="knopf haupt block" disabled={laeuft} onClick={() => setFrage(true)}>
                {schritt.knopf}
              </button>
            )}
            {schritt?.frage && frage && (
              <Rueckfrage name={schritt.knopf} onAbbrechen={() => setFrage(false)}>
                <span>
                  {gewaehlt.mitglieder} {gewaehlt.mitglieder === 1 ? "Mitglied" : "Mitglieder"},{" "}
                  {formatCents(gewaehlt.summe_cents)}. {schritt.frage}
                </span>
                <span className="knopfreihe">
                  <button
                    type="button"
                    className="knopf haupt klein"
                    disabled={laeuft}
                    onClick={() =>
                      starte(async () => {
                        const e = await monatAbrechnen(gewaehlt.year, gewaehlt.month, null);
                        setMeldung({ ok: e.ok, text: e.meldung });
                        setFrage(false);
                        if (e.ok) schliessen();
                      })
                    }
                  >
                    <KnopfInhalt laedt={laeuft} ladetext="Wird abgerechnet…">Ja, abrechnen</KnopfInhalt>
                  </button>
                  <button type="button" className="knopf leise klein" disabled={laeuft} onClick={() => setFrage(false)}>
                    Abbrechen
                  </button>
                </span>
              </Rueckfrage>
            )}
          </FensterKnopf>
        );
      })()}
    </section>
  );
}
