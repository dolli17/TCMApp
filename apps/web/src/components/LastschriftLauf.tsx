"use client";

import { useEffect, useRef, useState } from "react";
import {
  EINZUGSSTAND, LASTSCHRIFTSTAND, RUECKGABEFOLGE, ZAHLUNGSWEG, beschriftung, chargeKindsText, einzugAktionen, einzugStand,
  formatCents, formatCentsZahl, isoDateLabel, parseAmountToCents,
  type Einzug, type EinzugAktion, type EinzugLastschrift, type Enums,
} from "@tcm/core";
import {
  dateiErzeugen, dateiVerwerfen, einzugAbbrechen, einzugAbgelehnt, einzugEingereicht, lastschriftVerwerfen,
  rueckgabeErfassen, type Gezeigt,
} from "@/app/admin/finanzen/einzuege/aktionen";
import { rueckgabeAufloesen, type HandWeg } from "@/app/admin/finanzen/aktionen";
import { ZurueckKnopf } from "@/components/ZurueckKnopf";
import { ArtMarken } from "@/components/ArtMarke";
import { FensterKnopf } from "@/components/FensterKnopf";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { Geldweg } from "@/components/Geldweg";
import { HinweisFeld } from "@/components/HinweisFeld";
import { Gruppenkopf, Listenzeile } from "@/components/Listenzeile";
import { KapselFeld } from "./KapselFeld";
import { Rueckfrage } from "./Rueckfrage";
import { Rueckmeldung, type Ergebnis, type Meldung } from "@/components/Rueckmeldung";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { gesperrt, undToast, useAbschluss, useGehalten } from "@/lib/abschluss";
import { istAlt, mitNeuemStand, useStand } from "@/lib/finanzen";

const AUSSCHNITT = 25;

/** Was nicht im Einzug steckt und warum (Board VwEinzug „Nicht dabei“) */
export interface NichtDabei {
  text: string;
  anzahl: number;
  summe_cent: number;
  ton: "gelb" | "rot" | "grau";
  href: string;
}

type Folge = Enums<"rueckgabefolge">;
const FOLGEN: readonly Folge[] = ["erneut", "bezahlt", "storniert", "melden"];
const FOLGE_TEXT: Record<Folge, string> = {
  erneut: "Geht mit dem nächsten Einzug mit; die Person bekommt eine Nachricht.",
  bezahlt: "Das Geld kam auf anderem Weg.",
  storniert: "Die Forderungen gelten nicht mehr.",
  melden: "Der Vorstand klärt es mit der Person; bis dahin geht nichts in einen Einzug.",
};

/** Was der Schritt schickt. */
const SCHRITT: Record<EinzugAktion["rpc"], (g: Gezeigt, grund: string) => Promise<Ergebnis>> = {
  einzug_datei_daten: dateiErzeugen, einzug_eingereicht: einzugEingereicht, einzug_datei_verwerfen: dateiVerwerfen,
  einzug_abbrechen: einzugAbbrechen, einzug_abgelehnt: einzugAbgelehnt,
};

/** Blätter und Rückfragen der Seite. */
type Offen =
  | { art: "frage"; aktion: EinzugAktion }
  | { art: "grund"; aktion: EinzugAktion }
  | { art: "verwerfen"; l: EinzugLastschrift }
  | { art: "rueckgabe"; l: EinzugLastschrift }
  | { art: "klaeren"; l: EinzugLastschrift };

/**
 * Ein Einzug (Entwurf Kasse neu, Ansicht 3; einzug()).
 *
 * Oben die vier Schritte (Geldweg, einzugStand aus dem Kern), daneben der
 * nächste Schritt; darunter je Person eine Lastschrift, wie sie auf dem
 * Kontoauszug steht.
 *
 * Ein Einzug entsteht angekündigt. Die Bankdatei darf sofort erzeugt werden:
 * der Abbuchungstag steht in ihr, und die Bank bucht erst dann ab. Welche
 * Schritte gehen, sagt einzugAktionen; die Datenbank prüft es noch einmal.
 * Abgeschlossen wird nicht von Hand: Die Lastschriften gelten einige
 * Bankarbeitstage nach dem Abbuchungstag als eingezogen, dann schließt sich
 * der Einzug selbst. Eine Rückgabe lässt sich auch danach erfassen.
 *
 * Datei, Einreichen und jeder Weg zurück gehen erst nach einer Rückfrage mit
 * Anzahl, Summe und Abbuchungstag (U10). Erst zeigt der Knopf den Haken, dann wechselt die Seite auf den neuen Stand.
 */
export function LastschriftLauf({
  id, fehler, heute, eingezogenNachTagen, ...geladen
}: {
  id: string;
  /** Warum sich der Einzug nicht laden ließ */
  fehler?: string;
  einzug: Einzug | null;
  heute: string;
  /** Einstellung einzug.eingezogen_nach_tagen */
  eingezogenNachTagen: number;
  nichtDabei?: NichtDabei[];
}) {
  const [offen, setOffen] = useState<Offen | null>(null);
  const [alle, setAlle] = useState(false);
  /**
   * Was nach dem Haken noch zu lesen ist („Jetzt herunterladen …“). Bleibt bis zum nächsten Ergebnis, anders als ein Toast,
   * und nur, solange der Einzug so ist wie danach (`fuer`): Reicht ein anderes Fenster ein, wäre die Aufforderung falsch.
   */
  const [zuLesen, setZuLesen] = useState<(Meldung & { fuer?: string }) | null>(null);
  const { meldung, setMeldung, laeuft, abschicken } = useAbschluss(`Einzug ${id}`);
  const letzter = useRef(geladen.einzug), stehtDa = geladen.einzug ?? letzter.current;
  useEffect(() => { letzter.current = stehtDa; });
  useStand(stehtDa ?? letzter);
  // `laeuft` endet mit dem neuen Stand. Kam er ohne den Einzug, weiß nach einem Erfolg niemand, was inzwischen gilt: Dann
  // passt sie zu keinem mehr. Nach einem Nein ist er, wie er war, und die Mängel gehören zu ihm.
  useEffect(() => { if (!laeuft) setZuLesen((z) => z && { fuer: JSON.stringify(geladen.einzug ?? (z.ok ? null : stehtDa)), ...z }); }, [laeuft]);
  const { nichtDabei, hinweis, ...halt } = useGehalten({ ...geladen, einzug: stehtDa, hinweis: zuLesen }, meldung);

  // Scheitert nach einem Schritt das Nachladen, bleibt ein offenes Blatt mit seinen Eingaben. Ist es zu, sagt es die Seite.
  if (!halt.einzug || (fehler && !offen)) {
    return <div className="verwaltung"><Fehlerzustand titel="Der Einzug ließ sich nicht laden." text={fehler} /></div>;
  }

  const einzug = halt.einzug, lastschriften = einzug.lastschriften;
  const gueltig = lastschriften.filter((l) => l.stand !== "verworfen");
  /** Was wirklich eingezogen wird, abgebrochen: worum es ging. In `einzug.arten` steht, was angehakt war, auch ohne eine Lastschrift dazu. */
  const arten = [...new Set((gueltig.length ? gueltig : lastschriften).flatMap((l) => l.arten))];
  const stand = einzugStand({
    stand: einzug.stand,
    einzugstag: einzug.einzugstag,
    anzahl: einzug.anzahl,
    rueckgaben: lastschriften.filter((l) => l.rueckgabe).length,
    angelegt_am: einzug.angelegt_am,
    abbruch_grund: einzug.abbruch_grund,
    heute,
    eingezogen_nach_tagen: eingezogenNachTagen,
  });
  const aktionen = einzugAktionen(einzug);
  const entwurf = einzug.stand === "entwurf";
  const eckdaten = `${gueltig.length} ${gueltig.length === 1 ? "Lastschrift" : "Lastschriften"}, ${formatCents(
    einzug.summe_cent,
  )}, Abbuchung am ${isoDateLabel(einzug.einzugstag)}`;
  const zeige = alle ? lastschriften : lastschriften.slice(0, AUSSCHNITT);
  const gezeigt: Gezeigt = { id, stand: einzug.stand, datei_pfad: einzug.datei_pfad, anzahl: einzug.anzahl, summe_cent: einzug.summe_cent };

  const zu = () => setOffen(null);
  function oeffnen(was: Offen) {
    if (istAlt()) return;
    setMeldung(null); // gehört zum vorigen Blatt
    setOffen(was);
  }

  /** Jede Meldung sagt, um wen es geht: Sie kann auf einer anderen Seite ankommen. Nach einem Nein behält das Blatt seine Eingaben. */
  function senden(wer: string, aktion: () => Promise<Ergebnis>, pruefen: string, sonst: Parameters<typeof abschicken>[2] = setMeldung) {
    setZuLesen((z) => (z?.ok ? z : null)); // Mängel gelten nur für den Versuch davor
    abschicken(async () => {
      const { mehr, ...e } = await mitNeuemStand(aktion(), `${pruefen}, bevor du es noch einmal versuchst.`);
      const text = `${wer}: ${e.meldung}`;
      setZuLesen(mehr ? { ok: e.ok, text } : null);
      return { ...e, meldung: text };
    }, zu, sonst);
  }

  /** Eine Aktion des Einzugs ausführen; grund nur für Abbrechen und Abgelehnt. */
  function ausfuehren(a: EinzugAktion, grund = "", sonst?: Parameters<typeof abschicken>[2]) {
    senden(
      // Die Summe unterscheidet zwei am selben Tag. Abgebrochen ist sie 0.
      `Einzug am ${isoDateLabel(einzug.einzugstag)}${einzug.summe_cent ? ` über ${formatCents(einzug.summe_cent)}` : ""}`, () => SCHRITT[a.rpc](gezeigt, grund),
      `Sieh nach, ob der Einzug noch auf „${beschriftung(EINZUGSSTAND, einzug.stand).bezeichnung}“ steht`, sonst,
    );
  }
  /** Aus dem neuesten Stand: Nach einem Nein kann der Betrag ein anderer sein. */
  const jetzt = (l: EinzugLastschrift) => lastschriften.find((z) => z.id === l.id) ?? l;
  const fuer = (l: EinzugLastschrift) => `${l.name}, ${formatCents(jetzt(l).betrag_cent)}`;

  const tagLang = (iso: string) =>
    new Intl.DateTimeFormat("de-DE", { day: "numeric", month: "long", timeZone: "UTC" }).format(new Date(`${iso.slice(0, 10)}T12:00:00Z`));

  function csv() {
    const zeilen = [["Person", "Mandat", "Kennung", "Betrag", "Stand"]].concat(
      lastschriften.map((l) => [
        l.name, l.mandatsreferenz, l.kennung,
        formatCentsZahl(l.betrag_cent), beschriftung(LASTSCHRIFTSTAND, l.stand).bezeichnung,
      ]),
    );
    const text = zeilen.map((z) => z.map((w) => `"${String(w).replace(/"/g, '""')}"`).join(";")).join("\n");
    const url = URL.createObjectURL(new Blob(["﻿" + text], { type: "text/csv;charset=utf-8" }));
    const a = document.createElement("a");
    a.href = url;
    a.download = `einzug-${einzug.einzugstag}.csv`;
    a.click();
    URL.revokeObjectURL(url);
  }

  /** Was ein Klick auf die Zeile öffnet, oder nichts. */
  function zeilenZiel(l: EinzugLastschrift): Offen | null {
    if (l.rueckgabe) {
      return l.rueckgabe.folge === "melden" && !l.rueckgabe.aufloesung ? { art: "klaeren", l } : null;
    }
    if (entwurf && l.stand === "geplant") return { art: "verwerfen", l };
    // Rückgabe erst nach dem Einreichen: vorher ist nichts unterwegs, das
    // zurückkommen könnte. Auch nach dem Abschluss noch (U9).
    if (l.stand === "eingereicht" || l.stand === "eingezogen") return { art: "rueckgabe", l };
    return null;
  }

  const vorn = aktionen.find((a) => !a.zurueck);
  const zurueck = aktionen.filter((a) => a.zurueck);

  return (
    <div className="verwaltung lastschriftlauf ez">
      <header className="verwaltung-kopf ez-kopf">
        <div>
          <div className="titel-mit-zurueck">
            <ZurueckKnopf href="/admin/finanzen?abschnitt=einzuege" label="Zurück zu den Einzügen" />
            <h1 className="pagetitle">Einzug am {tagLang(einzug.einzugstag)}</h1>
          </div>
          <p className="unterzeile lauf-arten">
            {einzug.bezeichnung} · Lastschriften für {chargeKindsText(arten)}
            {einzug.automatisch ? " · automatisch angelegt" : einzug.angelegt_von ? ` · angelegt von ${einzug.angelegt_von}` : ""}
            {" "}<span className={`statusmarke ${stand.ton}`}>{stand.label}</span>
          </p>
        </div>
        <div className="aktionen">
          {einzug.datei_pfad && (
            <a className="knopf leise" href={`/admin/finanzen/einzuege/${einzug.id}/datei`}>Bankdatei herunterladen</a>
          )}
          {lastschriften.length > 0 && (
            <button type="button" className="knopf leise" onClick={csv}>
              <svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true" focusable="false"><path d="M12 4v11M7 10l5 5 5-5M5 20h14" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" /></svg>
              Liste als CSV
            </button>
          )}
        </div>
      </header>

      <Geldweg schritte={stand.schritte} />

      {/* Angesagt ist es schon mit dem Haken oder als Toast. */}
      {hinweis && hinweis.fuer === JSON.stringify(einzug) && <div className={`hinweis ${hinweis.ok ? "erfolg" : "fehler"} einblenden`} style={{ whiteSpace: "pre-line" }}>{hinweis.text}</div>}

      <div className="ez-raster">
        <div className="ez-links">
          <section className="ez-karte" aria-label="Summe">
            <p className="ez-kicker">
              {einzug.stand === "abgeschlossen" ? `Am ${tagLang(einzug.einzugstag)} eingezogen` : `Am ${tagLang(einzug.einzugstag)} ziehen wir ein`}
            </p>
            <p className="ez-summe tnum">{formatCents(einzug.summe_cent)}</p>
            <p className="ez-unter">
              in {einzug.anzahl} {einzug.anzahl === 1 ? "Lastschrift" : "Lastschriften"}, je Person eine{" "}
              <ArtMarken arten={arten} />
            </p>
          </section>

          {entwurf && nichtDabei && nichtDabei.length > 0 && (
            <section className="ez-karte" aria-labelledby="h-nicht-dabei">
              <h2 id="h-nicht-dabei">Nicht dabei</h2>
              <ul className="ez-nicht">
                {nichtDabei.map((n) => (
                  <li key={n.text}>
                    <a href={n.href}>
                      <span className={`ez-zahl ${n.ton}`}>{n.anzahl}</span>
                      <span>{n.text}</span>
                      <b className="tnum">{formatCents(n.summe_cent)}</b>
                      <span aria-hidden="true" className="pfeil">›</span>
                    </a>
                  </li>
                ))}
              </ul>
            </section>
          )}

          <section className="ez-karte ez-lastschriften" aria-labelledby="h-lastschriften">
            <Gruppenkopf
              titel="Lastschriften"
              id="h-lastschriften"
              neben={`${gueltig.length} · ${formatCents(einzug.summe_cent)}`}
            />
            <p className="unterzeile">
              Eine Lastschrift je Person, jede mit eigenem Mandat.
              {entwurf ? " Bis zur Bankdatei lässt sich eine Lastschrift noch verwerfen." : ""}
            </p>
            {lastschriften.length === 0 ? (
              <p className="leer-klein">In diesem Einzug steht keine Lastschrift.</p>
            ) : (
              <ul className="liste-gruppe" aria-label="Lastschriften">
                {zeige.map((l) => {
                  const ziel = zeilenZiel(l);
                  const marke = beschriftung(LASTSCHRIFTSTAND, l.stand);
                  return (
                    <li key={l.id}>
                      <Listenzeile
                        titel={l.name}
                        kontext={
                          <>
                            <ArtMarken arten={l.arten} />{" "}
                            Mandat {l.mandatsreferenz}
                            {l.rueckgabe && (
                              <>
                                <br />
                                Zurück am {isoDateLabel(l.rueckgabe.datum)}
                                {l.rueckgabe.grund ? ` · ${l.rueckgabe.grund}` : ""} ·{" "}
                                {beschriftung(RUECKGABEFOLGE, l.rueckgabe.aufloesung ?? l.rueckgabe.folge).bezeichnung}
                              </>
                            )}
                            <br />
                            <span className="kennung">{l.kennung}</span>
                          </>
                        }
                        neben={
                          <span className="neben">
                            <span className="betrag tnum">{formatCents(l.betrag_cent)}</span>
                            <span className={`statusmarke ${marke.ton}`}>{marke.bezeichnung}</span>
                          </span>
                        }
                        label={
                          ziel?.art === "verwerfen" ? `${l.name}: Lastschrift verwerfen`
                          : ziel?.art === "rueckgabe" ? `${l.name}: Rückgabe erfassen`
                          : ziel?.art === "klaeren" ? `${l.name}: Rückgabe klären`
                          : undefined
                        }
                        onClick={ziel ? () => oeffnen(ziel) : undefined}
                        gesperrt={laeuft}
                      />
                    </li>
                  );
                })}
                {lastschriften.length > zeige.length && (
                  <li>
                    <Listenzeile
                      titel={`Alle ${lastschriften.length} zeigen`}
                      hinweis={`${lastschriften.length - zeige.length} weitere`}
                      onClick={() => setAlle(true)}
                    />
                  </li>
                )}
              </ul>
            )}
          </section>
        </div>

        <aside className="ez-karte ez-bereit" aria-labelledby="h-naechster">
          <h2 id="h-naechster">
            {stand.naechster ? stand.naechster.titel : einzug.stand === "abgebrochen" ? "Abgebrochen" : "Abgeschlossen"}
          </h2>
          <p className="ez-text">
            {stand.naechster
              ? stand.naechster.text
              : einzug.stand === "abgebrochen"
                ? stand.grund ? `Grund: ${stand.grund}` : "Die Forderungen sind wieder offen."
                : "Die Bankdatei bleibt als Beleg am Einzug. Eine Rückgabe lässt sich weiter erfassen."}
          </p>
          <ul className="ez-pruefung">
            <li className="ok">
              <b>Angekündigt am {tagLang(einzug.angelegt_am)}</b>
              <small>Nachricht mit Betrag und Abbuchungstag an jede Person</small>
            </li>
            {einzug.eingereicht_am && (
              <li className="ok"><b>Eingereicht am {tagLang(einzug.eingereicht_am)}</b><small>bei der Bank</small></li>
            )}
            {einzug.stand !== "abgebrochen" && (
              <li className={einzug.stand === "abgeschlossen" ? "ok" : "warte"}>
                <b>Gilt {eingezogenNachTagen} {eingezogenNachTagen === 1 ? "Bankarbeitstag" : "Bankarbeitstage"} nach der Abbuchung als eingezogen</b>
                <small>Danach schließt sich der Einzug von selbst ab</small>
              </li>
            )}
          </ul>
          <div className="ez-knoepfe">
            {vorn && (
              <button data-laden type="button" className="knopf haupt breit" onClick={() => oeffnen({ art: "frage", aktion: vorn })} {...gesperrt(laeuft)}>
                {vorn.titel}
              </button>
            )}
            {zurueck.map((a) => (
              <button
                key={a.rpc} type="button" className="knopf leise breit"
                onClick={() => oeffnen({ art: a.rpc === "einzug_datei_verwerfen" ? "frage" : "grund", aktion: a })}
                {...gesperrt(laeuft)}
              >
                {a.titel}
              </button>
            ))}
          </div>
          {offen?.art === "frage" && (
            <Rueckfrage name="Rückfrage" onAbbrechen={zu}>
              <span>{frageText(offen.aktion, eckdaten)}</span>
              <span className="knopfreihe">
                <button type="button" className={`knopf klein ${offen.aktion.zurueck ? "gefahr" : "haupt"}`} disabled={laeuft} onClick={() => ausfuehren(offen.aktion, "", undToast(zu))}>
                  <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Einen Moment…">{jaText(offen.aktion)}</KnopfInhalt>
                </button>
                <button type="button" className="knopf leise klein" onClick={zu} {...gesperrt(laeuft, meldung)}>Abbrechen</button>
              </span>
            </Rueckfrage>
          )}
          {entwurf && (
            <p className="ez-fuss">Wer nicht mitgezogen werden soll, verwirfst du unten bei „Lastschriften“, bevor du die Datei erzeugst.</p>
          )}
        </aside>
      </div>

      {offen?.art === "grund" && (
        <GrundBlatt
          aktion={offen.aktion}
          eckdaten={`${stand.label} · ${eckdaten}`} // nach einem Nein der neue Stand: Ihm gilt der nächste Klick
          laeuft={laeuft}
          meldung={meldung}
          onSchliessen={zu}
          onBestaetigen={(grund) => ausfuehren(offen.aktion, grund)}
        />
      )}

      {offen?.art === "verwerfen" && (
        <FensterKnopf
          titel="Lastschrift verwerfen"
          unterzeile={`${offen.l.name} · ${formatCents(jetzt(offen.l).betrag_cent)}`}
          offen
          onSchliessen={zu}
        >
          <p className="unterzeile">
            Die Forderungen werden wieder offen, und {offen.l.name} bekommt eine Nachricht, dass die
            Lastschrift am {isoDateLabel(einzug.einzugstag)} entfällt.
          </p>
          <Rueckmeldung meldung={meldung} />
          <button
            type="button"
            className="knopf gefahr block gross"
            disabled={laeuft}
            onClick={() => senden(
              fuer(offen.l), () => lastschriftVerwerfen(gezeigt, offen.l.id),
              `Sieh in der Liste nach, ob sie schon auf „${LASTSCHRIFTSTAND.verworfen.bezeichnung}“ steht`,
            )}
          >
            <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird verworfen…">Lastschrift verwerfen</KnopfInhalt>
          </button>
        </FensterKnopf>
      )}

      {offen?.art === "rueckgabe" && (
        <RueckgabeBlatt
          key={offen.l.id}
          l={offen.l}
          heute={heute}
          laeuft={laeuft}
          meldung={meldung}
          setMeldung={setMeldung}
          onSchliessen={zu}
          onErfassen={(angaben) => senden(
            fuer(offen.l), () => rueckgabeErfassen({ einzugId: einzug.id, lastschriftId: offen.l.id, ...angaben }),
            "Sieh in der Liste nach, ob sie schon auf „Zurückgegeben“ steht",
          )}
        />
      )}

      {offen?.art === "klaeren" && offen.l.rueckgabe && (
        <KlaerenBlatt
          key={offen.l.id}
          l={offen.l}
          laeuft={laeuft}
          meldung={meldung}
          onSchliessen={zu}
          onKlaeren={(folge, weg) => senden(
            fuer(offen.l), () => rueckgabeAufloesen(offen.l.rueckgabe!.id, folge, weg),
            "Sieh in der Liste nach, ob sie noch „Zur Klärung“ steht",
          )}
        />
      )}
    </div>
  );
}

function frageText(a: EinzugAktion, eckdaten: string): string {
  switch (a.rpc) {
    case "einzug_datei_daten":
      return `${eckdaten} – Bankdatei jetzt erzeugen? Danach lässt sich keine Lastschrift mehr verwerfen, ohne die Datei zu verwerfen.`;
    case "einzug_eingereicht":
      return `${eckdaten} – wirklich als eingereicht vermerken? Erst bestätigen, wenn die Bankdatei im Onlinebanking hochgeladen ist.`;
    case "einzug_datei_verwerfen":
      return "Die Datei verwerfen? Der Einzug steht danach wieder auf „Angekündigt“; die alte Datei bleibt als Beleg liegen. Nur verwerfen, wenn sie nicht bei der Bank ist.";
    default:
      return eckdaten;
  }
}

function jaText(a: EinzugAktion): string {
  switch (a.rpc) {
    case "einzug_datei_daten": return "Ja, Bankdatei erzeugen";
    case "einzug_eingereicht": return "Ja, eingereicht";
    case "einzug_datei_verwerfen": return "Ja, Datei verwerfen";
    default: return a.titel;
  }
}

/** Abbrechen und „Bank hat die Datei abgelehnt“: mit freiwilligem Grund. */
function GrundBlatt({
  aktion, eckdaten, laeuft, meldung, onSchliessen, onBestaetigen,
}: {
  aktion: EinzugAktion;
  eckdaten: string;
  laeuft: boolean;
  meldung: Meldung | null;
  onSchliessen: () => void;
  onBestaetigen: (grund: string) => void;
}) {
  const [grund, setGrund] = useState("");
  const abgelehnt = aktion.rpc === "einzug_abgelehnt";
  return (
    <FensterKnopf titel={aktion.titel} unterzeile={eckdaten} offen onSchliessen={onSchliessen}>
      <p className="unterzeile">
        {abgelehnt
          ? "Alle Lastschriften entfallen, die Forderungen sind wieder offen. Niemand bekommt eine Nachricht; ein neuer Einzug kündigt neu an."
          : "Alle Lastschriften entfallen, die Forderungen sind wieder offen. Jede Person bekommt eine Nachricht, dass die Abbuchung entfällt."}
      </p>
      <div className="kasten-felder">
        <div className="formraster">
          <label>
            <span>Grund (freiwillig)</span>
            <input type="text" value={grund} onChange={(e) => setGrund(e.target.value)} placeholder=" " />
          </label>
        </div>
      </div>
      <Rueckmeldung meldung={meldung} />
      <button type="button" className="knopf gefahr block gross" disabled={laeuft} onClick={() => onBestaetigen(grund)}>
        <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Einen Moment…">{aktion.titel}</KnopfInhalt>
      </button>
    </FensterKnopf>
  );
}

/** Eine Rückgabe erfassen: Datum, Grund, Bankgebühr und die eine Folge für alle Forderungen. */
function RueckgabeBlatt({
  l, heute, laeuft, meldung, setMeldung, onSchliessen, onErfassen,
}: {
  l: EinzugLastschrift;
  heute: string;
  laeuft: boolean;
  meldung: Meldung | null;
  setMeldung: (meldung: Meldung) => void;
  onSchliessen: () => void;
  onErfassen: (angaben: {
    folge: Folge; datum: string | null; grund: string; bankgebuehrCent: number;
    gebuehrWeitergeben: boolean; mandatSperren: boolean; weg?: HandWeg;
  }) => void;
}) {
  const [folge, setFolge] = useState<Folge>("erneut");
  const [datum, setDatum] = useState(heute);
  const [grund, setGrund] = useState("");
  const [gebuehr, setGebuehr] = useState("");
  const [weitergeben, setWeitergeben] = useState(false);
  const [sperren, setSperren] = useState(false);
  const [weg, setWeg] = useState<HandWeg>("ueberweisung");

  function erfassen() {
    let cent = 0;
    if (gebuehr.trim() !== "") {
      try {
        cent = parseAmountToCents(gebuehr);
      } catch {
        return setMeldung({ ok: false, text: "Bitte die Bankgebühr in Euro angeben, etwa 3,50." });
      }
    }
    onErfassen({
      folge, datum: datum || null, grund, bankgebuehrCent: cent,
      gebuehrWeitergeben: weitergeben && cent > 0, mandatSperren: sperren,
      weg: folge === "bezahlt" ? weg : undefined,
    });
  }

  return (
    <FensterKnopf titel="Rückgabe erfassen" unterzeile={`${l.name} · ${formatCents(l.betrag_cent)}`} offen onSchliessen={onSchliessen}>
      <p className="unterzeile">
        Die Folge gilt für alle Forderungen der Lastschrift. Den Grund sieht nur die Verwaltung.
      </p>
      <fieldset className="fz-weiter rot">
        <legend>Wie geht es weiter?</legend>
        {FOLGEN.map((f) => (
          <label key={f} className={folge === f ? "an" : undefined}>
            <input type="radio" name="folge" checked={folge === f} onChange={() => setFolge(f)} />
            <span><b>{RUECKGABEFOLGE[f].bezeichnung}</b><small>{FOLGE_TEXT[f]}</small></span>
          </label>
        ))}
      </fieldset>
      <div className="kasten-felder">
        <div className="formraster">
          <label className="halb">
            <span>Zurück am</span>
            <KapselFeld type="date" value={datum} max={heute} onChange={(e) => setDatum(e.target.value)} />
          </label>
          <HinweisFeld className="halb" name="Bankgebühr in Euro" hinweis="Leer: keine Gebühr.">
            {(angaben) => <input {...angaben} inputMode="decimal" value={gebuehr} onChange={(e) => setGebuehr(e.target.value)} />}
          </HinweisFeld>
          <HinweisFeld name="Grund der Rückgabe" hinweis="z. B. MD06 Rückgabe auf Verlangen des Zahlers">
            {(angaben) => <input {...angaben} type="text" value={grund} onChange={(e) => setGrund(e.target.value)} />}
          </HinweisFeld>
          {folge === "bezahlt" && (
            <label>
              <span>Wie bezahlt</span>
              <select value={weg} onChange={(e) => setWeg(e.target.value as HandWeg)}>
                <option value="ueberweisung">{ZAHLUNGSWEG.ueberweisung.bezeichnung}</option>
                <option value="bar">{ZAHLUNGSWEG.bar.bezeichnung}</option>
              </select>
            </label>
          )}
        </div>
        <label className="schalter">
          <input type="checkbox" checked={weitergeben} onChange={(e) => setWeitergeben(e.target.checked)} />
          <span>Bankgebühr an {l.name} weitergeben</span>
        </label>
        <label className="schalter">
          <input type="checkbox" checked={sperren} onChange={(e) => setSperren(e.target.checked)} />
          <span>Mandat sperren</span>
        </label>
      </div>
      <Rueckmeldung meldung={meldung} />
      <button type="button" className="knopf gefahr block gross" disabled={laeuft} onClick={erfassen}>
        <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird erfasst…">Rückgabe erfassen</KnopfInhalt>
      </button>
    </FensterKnopf>
  );
}

/** Eine Rückgabe „Zur Klärung“ auflösen. */
function KlaerenBlatt({
  l, laeuft, meldung, onSchliessen, onKlaeren,
}: {
  l: EinzugLastschrift;
  laeuft: boolean;
  meldung: Meldung | null;
  onSchliessen: () => void;
  onKlaeren: (folge: Exclude<Folge, "melden">, weg?: HandWeg) => void;
}) {
  const [folge, setFolge] = useState<Exclude<Folge, "melden">>("erneut");
  const [weg, setWeg] = useState<HandWeg>("ueberweisung");
  return (
    <FensterKnopf titel="Rückgabe klären" unterzeile={`${l.name} · ${formatCents(l.betrag_cent)}`} offen onSchliessen={onSchliessen}>
      <fieldset className="fz-weiter rot">
        <legend>Was ist herausgekommen?</legend>
        {(["erneut", "bezahlt", "storniert"] as const).map((f) => (
          <label key={f} className={folge === f ? "an" : undefined}>
            <input type="radio" name="klaerung" checked={folge === f} onChange={() => setFolge(f)} />
            <span><b>{RUECKGABEFOLGE[f].bezeichnung}</b><small>{FOLGE_TEXT[f]}</small></span>
          </label>
        ))}
      </fieldset>
      {folge === "bezahlt" && (
        <div className="kasten-felder">
          <div className="formraster">
            <label>
              <span>Wie bezahlt</span>
              <select value={weg} onChange={(e) => setWeg(e.target.value as HandWeg)}>
                <option value="ueberweisung">{ZAHLUNGSWEG.ueberweisung.bezeichnung}</option>
                <option value="bar">{ZAHLUNGSWEG.bar.bezeichnung}</option>
              </select>
            </label>
          </div>
        </div>
      )}
      <Rueckmeldung meldung={meldung} />
      <button type="button" className="knopf haupt block gross" disabled={laeuft} onClick={() => onKlaeren(folge, folge === "bezahlt" ? weg : undefined)}>
        <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Einen Moment…">Klärung übernehmen</KnopfInhalt>
      </button>
    </FensterKnopf>
  );
}
