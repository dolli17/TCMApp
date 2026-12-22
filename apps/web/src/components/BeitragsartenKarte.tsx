"use client";

import { useState, useTransition } from "react";
import { berlinDay, formatCents, isoDateLabel, type AktePartner } from "@tcm/core";
import {
  beitragsartZuordnen, beitragsgemeinschaftAufloesen, beitragszuordnungEntfernen,
} from "@/app/admin/mitglieder/[id]/finanz-aktionen";
import { BeitragsgemeinschaftBlatt } from "@/components/BeitragsgemeinschaftBlatt";
import type { PersonWahl } from "@/components/ForderungAnlegen";
import type { Beitragsart } from "@/lib/beitragsarten";
import { Listenzeile } from "@/components/Listenzeile";
import { KapselFeld } from "./KapselFeld";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckfrage } from "@/components/Rueckfrage";
import { meldungZeigen, Rueckmeldung } from "@/components/Rueckmeldung";

/** Eine Zeile aus beitragszuordnungen(p_mitgliedschaft_id). */
export interface BeitragsZeile {
  id: string;
  beitragsart_name: string;
  gemeinschaft: string;
  gueltig_ab: string;
  gueltig_bis: string | null;
  hinweis: string | null;
  jahr: number | null;
  betrag_cent: number | null;
  anteil_prozent: number | null;
}

/**
 * Beitragsarten einer Mitgliedschaft, mit Zeitraum.
 *
 * Eine Mitgliedschaft hat zu jedem Tag höchstens eine Beitragsart. Ein
 * Wechsel gilt ab einem Tag (in der Regel dem 1. Januar); eine Korrektur
 * ersetzt die laufende Art von Anfang an, etwa nach einem Tippfehler. Was
 * erlaubt ist und was es kostet, rechnet die Datenbank.
 *
 * Zwei Mitglieder können eine Beitragsgemeinschaft bilden (TCM-134). Solange
 * sie besteht, lässt sich die Beitragsart nicht einzeln wechseln.
 */
export function BeitragsartenKarte({
  personId,
  mitgliedschaftId,
  zeilen,
  beitragsarten,
  gemeinschaft,
}: {
  personId: string;
  mitgliedschaftId: string | null;
  zeilen: BeitragsZeile[];
  beitragsarten: Beitragsart[];
  gemeinschaft: {
    /** Die bestehende Gemeinschaft, sonst null. */
    besteht: { id: string; partner: AktePartner } | null;
    /** Beendete Mitgliedschaften bilden keine mehr. */
    moeglich: boolean;
    personen: PersonWahl[];
    paarArten: Beitragsart[];
  };
}) {
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();
  const [offen, setOffen] = useState(false);
  const [korrektur, setKorrektur] = useState(false);
  const [gemeinschaftOffen, setGemeinschaftOffen] = useState<"bilden" | "aufloesen" | null>(null);
  const { besteht } = gemeinschaft;

  const heute = berlinDay(new Date());
  const naechsterJanuar = `${Number(heute.slice(0, 4)) + 1}-01-01`;
  const laufend = zeilen.find((z) => z.gueltig_ab <= heute && (!z.gueltig_bis || z.gueltig_bis >= heute));

  function abschicken(fd: FormData) {
    starte(async () => {
      const e = await beitragsartZuordnen(fd);
      setMeldung({ ok: e.ok, text: e.meldung });
      if (e.ok) setOffen(false);
    });
  }

  function entfernen(id: string) {
    starte(async () => {
      const e = await beitragszuordnungEntfernen(personId, id);
      setMeldung({ ok: e.ok, text: e.meldung });
    });
  }

  function aufloesen() {
    if (!besteht) return;
    starte(async () => {
      const e = await beitragsgemeinschaftAufloesen(personId, besteht.partner.person_id, besteht.id);
      setGemeinschaftOffen(null);
      meldungZeigen({ ok: e.ok, text: e.meldung });
    });
  }

  if (!mitgliedschaftId) {
    return (
      <section className="karte einstellungen" aria-label="Beitragsarten">
        <h2 className="dpl">Beitrag</h2>
        <p className="unterzeile">Ohne Mitgliedschaft gibt es keinen Beitrag.</p>
      </section>
    );
  }

  return (
    <>
      <section className="karte einstellungen" aria-label="Beitragsarten">
        <h2 className="dpl">Beitrag</h2>
        <p className="unterzeile">
          {laufend
            ? `Heute: ${laufend.beitragsart_name}${laufend.betrag_cent !== null ? `, ${formatCents(laufend.betrag_cent)} im Jahr` : ""}.`
            : "Heute gilt keine Beitragsart – es entsteht kein Jahresbeitrag."}
        </p>

        {meldung && <Rueckmeldung meldung={meldung} />}

        {zeilen.length > 0 && (
          <ul className="liste-gruppe" aria-label="Zuordnungen">
            {zeilen.map((z) => {
              const kuenftig = z.gueltig_ab > heute;
              return (
                <li key={z.id}>
                  <Listenzeile
                    titel={z.beitragsart_name}
                    kontext={[
                      `ab ${isoDateLabel(z.gueltig_ab)}${z.gueltig_bis ? ` bis ${isoDateLabel(z.gueltig_bis)}` : ""}`,
                      z.gemeinschaft !== "keine" ? "mit Beitragsgemeinschaft" : null,
                      z.anteil_prozent !== null && z.anteil_prozent !== 100 ? `${z.anteil_prozent} % im Eintrittsjahr` : null,
                      z.hinweis,
                    ].filter(Boolean).join(" · ")}
                    hinweis={z.betrag_cent !== null ? formatCents(z.betrag_cent) : undefined}
                    hinweisTon={z === laufend ? "gruen" : "leise"}
                  />
                  {/* In einer Gemeinschaft lehnt die Datenbank das ab. */}
                  {kuenftig && !besteht && (
                    <Listenzeile
                      titel="Geplanten Wechsel entfernen"
                      label="Geplanten Wechsel entfernen"
                      gefahr
                      pfeil={false}
                      onClick={laeuft ? undefined : () => entfernen(z.id)}
                    />
                  )}
                </li>
              );
            })}
          </ul>
        )}

        {besteht && (
          <div className="einstellung">
            <span className="titel">Beitragsgemeinschaft mit {besteht.partner.name}</span>
            <span className="beschreibung">
              Um die Beitragsart zu wechseln, erst die Gemeinschaft auflösen.
            </span>
            <button type="button" className="knopf leise klein" disabled={laeuft} onClick={() => setGemeinschaftOffen("aufloesen")}>
              Beitragsgemeinschaft auflösen
            </button>
          </div>
        )}

        {besteht ? null : !offen ? (
          <button data-laden className="knopf" disabled={laeuft} onClick={() => setOffen(true)}>
            {laufend ? "Beitragsart wechseln" : "Beitragsart zuordnen"}
          </button>
        ) : (
          <form action={abschicken}>
            <input type="hidden" name="person" value={personId} />
            <input type="hidden" name="mitgliedschaft" value={mitgliedschaftId} />
            <div className="formraster">
              <label>
                <span>Beitragsart</span>
                <select name="beitragsart" required defaultValue="">
                  <option value="" disabled>Bitte wählen</option>
                  {beitragsarten.map((b) => (
                    <option key={b.id} value={b.id}>
                      {b.name}{b.preis_cent !== null ? ` – ${formatCents(b.preis_cent)}` : ""}
                    </option>
                  ))}
                </select>
              </label>
              {/* Die erste Art gilt ab dem Beginn der Mitgliedschaft, ohne Tag;
                  ein Wechsel gilt ab einem 1. Januar (beitragsart_zuordnen). */}
              {!korrektur && zeilen.length > 0 && (
                <label>
                  <span>Gilt ab</span>
                  <KapselFeld type="date" name="ab" defaultValue={naechsterJanuar} />
                </label>
              )}
              <label className="breit">
                <span>Hinweis <small className="freiwillig">(freiwillig)</small></span>
                <input type="text" name="hinweis" placeholder="z. B. Ehrenmitglied seit 2020" />
              </label>
              {laufend && (
                <label className="breit schalter-zeile">
                  <input
                    type="checkbox"
                    name="korrektur"
                    className="schalter-feld"
                    checked={korrektur}
                    onChange={(e) => setKorrektur(e.target.checked)}
                  />
                  <span>Korrektur: ersetzt „{laufend.beitragsart_name}“ von Anfang an</span>
                </label>
              )}
            </div>
            <div className="detailkopf aktionen">
              <button type="button" className="knopf leise" disabled={laeuft} onClick={() => setOffen(false)}>
                Abbrechen
              </button>
              <button className="knopf haupt" disabled={laeuft}>
                <KnopfInhalt laedt={laeuft} ladetext="Wird gespeichert…" erfolg={meldung?.ok}>Speichern</KnopfInhalt>
              </button>
            </div>
          </form>
        )}

        {!besteht && !offen && gemeinschaft.moeglich && (
          <button type="button" className="knopf leise" disabled={laeuft} onClick={() => setGemeinschaftOffen("bilden")}>
            Beitragsgemeinschaft bilden
          </button>
        )}
      </section>

      {/* Neben der Karte: Sonst gälten im Blatt deren Regeln für Formulare. */}
      {gemeinschaftOffen === "bilden" && (
        <BeitragsgemeinschaftBlatt
          personId={personId}
          mitgliedschaftId={mitgliedschaftId}
          personen={gemeinschaft.personen}
          paarArten={gemeinschaft.paarArten}
          onSchliessen={() => setGemeinschaftOffen(null)}
        />
      )}
      {gemeinschaftOffen === "aufloesen" && (
        <Rueckfrage name="Beitragsgemeinschaft auflösen?" onAbbrechen={() => setGemeinschaftOffen(null)}>
          <span>
            <strong>Beitragsgemeinschaft auflösen?</strong> Ab dem nächsten 01.01. zahlen beide wieder einzeln.
            Beide bekommen eine Nachricht.
          </span>
          <span className="knopfreihe">
            <button data-laden type="button" className="knopf gefahr klein" disabled={laeuft} onClick={aufloesen}>
              Auflösen
            </button>
            <button type="button" className="knopf leise klein" disabled={laeuft} onClick={() => setGemeinschaftOffen(null)}>
              Abbrechen
            </button>
          </span>
        </Rueckfrage>
      )}
    </>
  );
}
