"use client";

import { useState, useTransition } from "react";
import {
  LASTSCHRIFTSTAND, RUECKGABEFOLGE, ZAHLUNGSWEG, beschriftung, chargeKindsText, einzugAktionen, einzugStand,
  formatCents, isoDateLabel, parseAmountToCents,
  type Einzug, type EinzugAktion, type EinzugLastschrift, type Enums,
} from "@tcm/core";
import {
  dateiErzeugen, dateiVerwerfen, einzugAbbrechen, einzugAbgelehnt, einzugEingereicht, lastschriftVerwerfen,
  rueckgabeErfassen,
} from "@/app/admin/finanzen/einzuege/aktionen";
import { rueckgabeAufloesen, type AktionsErgebnis, type HandWeg } from "@/app/admin/finanzen/aktionen";
import { ZurueckKnopf } from "@/components/ZurueckKnopf";
import { ArtMarken } from "@/components/ArtMarke";
import { FensterKnopf } from "@/components/FensterKnopf";
import { Geldweg } from "@/components/Geldweg";
import { Gruppenkopf, Listenzeile } from "@/components/Listenzeile";
import { KapselFeld } from "./KapselFeld";
import { Rueckfrage } from "./Rueckfrage";
import { Rueckmeldung } from "@/components/Rueckmeldung";
import { KnopfInhalt } from "@/components/KnopfInhalt";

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
  erneut: "Geht mit dem nächsten Einzug mit; der Zahler bekommt eine Nachricht.",
  bezahlt: "Das Geld kam auf anderem Weg.",
  storniert: "Die Forderungen gelten nicht mehr.",
  melden: "Der Vorstand klärt es mit dem Zahler; bis dahin geht nichts in einen Einzug.",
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
 * nächste Schritt; darunter je Zahler eine Lastschrift, wie sie auf dem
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
 * Anzahl, Summe und Abbuchungstag (U10).
 */
export function LastschriftLauf({
  einzug, heute, eingezogenNachTagen, nichtDabei,
}: {
  einzug: Einzug;
  heute: string;
  /** Einstellung einzug.eingezogen_nach_tagen */
  eingezogenNachTagen: number;
  nichtDabei?: NichtDabei[];
}) {
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [offen, setOffen] = useState<Offen | null>(null);
  const [alle, setAlle] = useState(false);
  const [laeuft, starte] = useTransition();

  const lastschriften = einzug.lastschriften;
  const gueltig = lastschriften.filter((l) => l.stand !== "verworfen");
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

  function melde(e: AktionsErgebnis) {
    setMeldung({ ok: e.ok, text: e.meldung });
    if (e.ok) setOffen(null);
  }

  /** Eine Aktion des Einzugs ausführen; grund nur für Abbrechen und Abgelehnt. */
  function ausfuehren(a: EinzugAktion, grund = "") {
    starte(async () => {
      switch (a.rpc) {
        case "einzug_datei_daten": melde(await dateiErzeugen(einzug.id)); break;
        case "einzug_eingereicht": melde(await einzugEingereicht(einzug.id, null)); break;
        case "einzug_datei_verwerfen": melde(await dateiVerwerfen(einzug.id)); break;
        case "einzug_abbrechen": melde(await einzugAbbrechen(einzug.id, grund)); break;
        case "einzug_abgelehnt": melde(await einzugAbgelehnt(einzug.id, grund)); break;
      }
    });
  }

  const tagLang = (iso: string) =>
    new Intl.DateTimeFormat("de-DE", { day: "numeric", month: "long", timeZone: "UTC" }).format(new Date(`${iso.slice(0, 10)}T12:00:00Z`));

  function csv() {
    const zeilen = [["Zahler", "Für", "Mandat", "Kennung", "Betrag", "Stand"]].concat(
      lastschriften.map((l) => [
        l.zahler, l.personen.join(", "), l.mandatsreferenz, l.kennung,
        (l.betrag_cent / 100).toFixed(2).replace(".", ","), beschriftung(LASTSCHRIFTSTAND, l.stand).bezeichnung,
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
            {einzug.bezeichnung} · Lastschriften für {chargeKindsText(einzug.arten)}
            {einzug.automatisch ? " · automatisch angelegt" : einzug.angelegt_von ? ` · angelegt von ${einzug.angelegt_von}` : ""}
            {" "}<span className={`statusmarke ${stand.ton}`}>{stand.label}</span>
          </p>
        </div>
        <div className="knopfreihe">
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

      {meldung && <Rueckmeldung bleibt meldung={meldung} />}

      <div className="ez-raster">
        <div className="ez-links">
          <section className="ez-karte" aria-label="Summe">
            <p className="ez-kicker">
              {einzug.stand === "abgeschlossen" ? `Am ${tagLang(einzug.einzugstag)} eingezogen` : `Am ${tagLang(einzug.einzugstag)} ziehen wir ein`}
            </p>
            <p className="ez-summe tnum">{formatCents(einzug.summe_cent)}</p>
            <p className="ez-unter">
              in {einzug.anzahl} {einzug.anzahl === 1 ? "Lastschrift" : "Lastschriften"}, je Zahler eine{" "}
              <ArtMarken arten={einzug.arten.length > 0 ? einzug.arten : [...new Set(lastschriften.flatMap((l) => l.arten))]} />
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

          <section className="ez-karte je-zahler" aria-labelledby="h-zahler">
            <Gruppenkopf
              titel="Je Zahler"
              id="h-zahler"
              neben={`${gueltig.length} · ${formatCents(einzug.summe_cent)}`}
            />
            <p className="unterzeile">
              Eine Lastschrift je Zahler, jede mit eigenem Mandat.
              {entwurf ? " Bis zur Bankdatei lässt sich eine Lastschrift noch verwerfen." : ""}
            </p>
            {lastschriften.length === 0 ? (
              <p className="leer-klein">In diesem Einzug steht keine Lastschrift.</p>
            ) : (
              <ul className="liste-gruppe" aria-label="Je Zahler">
                {zeige.map((l) => {
                  const ziel = zeilenZiel(l);
                  const marke = beschriftung(LASTSCHRIFTSTAND, l.stand);
                  const fuer = l.personen.filter((p) => p !== l.zahler);
                  return (
                    <li key={l.id}>
                      <Listenzeile
                        titel={l.zahler}
                        kontext={
                          <>
                            <ArtMarken arten={l.arten} />{" "}
                            {fuer.length > 0 ? `für ${fuer.join(", ")} · ` : ""}Mandat {l.mandatsreferenz}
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
                          ziel?.art === "verwerfen" ? `${l.zahler}: Lastschrift verwerfen`
                          : ziel?.art === "rueckgabe" ? `${l.zahler}: Rückgabe erfassen`
                          : ziel?.art === "klaeren" ? `${l.zahler}: Rückgabe klären`
                          : undefined
                        }
                        onClick={ziel && !laeuft ? () => { setMeldung(null); setOffen(ziel); } : undefined}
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
              <small>Jeder Zahler hat Betrag und Abbuchungstag bekommen</small>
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
              <button data-laden type="button" className="knopf haupt breit" disabled={laeuft} onClick={() => setOffen({ art: "frage", aktion: vorn })}>
                {vorn.titel}
              </button>
            )}
            {zurueck.map((a) => (
              <button
                key={a.rpc} type="button" className="knopf leise breit" disabled={laeuft}
                onClick={() => setOffen(a.rpc === "einzug_datei_verwerfen" ? { art: "frage", aktion: a } : { art: "grund", aktion: a })}
              >
                {a.titel}
              </button>
            ))}
          </div>
          {offen?.art === "frage" && (
            <Rueckfrage name="Rückfrage" onAbbrechen={() => setOffen(null)}>
              <span>{frageText(offen.aktion, eckdaten)}</span>
              <span className="knopfreihe">
                <button type="button" className={`knopf klein ${offen.aktion.zurueck ? "gefahr" : "haupt"}`} disabled={laeuft} onClick={() => ausfuehren(offen.aktion)}>
                  <KnopfInhalt laedt={laeuft} ladetext="Einen Moment…">{jaText(offen.aktion)}</KnopfInhalt>
                </button>
                <button type="button" className="knopf leise klein" disabled={laeuft} onClick={() => setOffen(null)}>
                  Abbrechen
                </button>
              </span>
            </Rueckfrage>
          )}
          {entwurf && (
            <p className="ez-fuss">Wer nicht mitgezogen werden soll, verwirfst du unten bei „Je Zahler“, bevor du die Datei erzeugst.</p>
          )}
        </aside>
      </div>

      {offen?.art === "grund" && (
        <GrundBlatt
          aktion={offen.aktion}
          eckdaten={eckdaten}
          laeuft={laeuft}
          meldung={meldung}
          onSchliessen={() => setOffen(null)}
          onBestaetigen={(grund) => ausfuehren(offen.aktion, grund)}
        />
      )}

      {offen?.art === "verwerfen" && (
        <FensterKnopf
          titel="Lastschrift verwerfen"
          unterzeile={`${offen.l.zahler} · ${formatCents(offen.l.betrag_cent)}`}
          offen
          onSchliessen={() => setOffen(null)}
        >
          {meldung && !meldung.ok && <Rueckmeldung meldung={meldung} />}
          <p className="unterzeile">
            Die Forderungen werden wieder offen, und {offen.l.zahler} bekommt eine Nachricht, dass die
            Lastschrift am {isoDateLabel(einzug.einzugstag)} entfällt.
          </p>
          <button data-laden
            type="button"
            className="knopf gefahr block gross"
            disabled={laeuft}
            onClick={() => { const l = offen.l; starte(async () => melde(await lastschriftVerwerfen(einzug.id, l.id))); }}
          >
            Lastschrift verwerfen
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
          onSchliessen={() => setOffen(null)}
          onErfassen={(angaben) => {
            const l = offen.l;
            starte(async () => melde(await rueckgabeErfassen({ einzugId: einzug.id, lastschriftId: l.id, ...angaben })));
          }}
        />
      )}

      {offen?.art === "klaeren" && offen.l.rueckgabe && (
        <KlaerenBlatt
          key={offen.l.id}
          l={offen.l}
          laeuft={laeuft}
          meldung={meldung}
          onSchliessen={() => setOffen(null)}
          onKlaeren={(folge, weg) => {
            const id = offen.l.rueckgabe!.id;
            starte(async () => melde(await rueckgabeAufloesen(id, folge, weg)));
          }}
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
  meldung: { ok: boolean; text: string } | null;
  onSchliessen: () => void;
  onBestaetigen: (grund: string) => void;
}) {
  const [grund, setGrund] = useState("");
  const abgelehnt = aktion.rpc === "einzug_abgelehnt";
  return (
    <FensterKnopf titel={aktion.titel} unterzeile={eckdaten} offen onSchliessen={onSchliessen}>
      {meldung && !meldung.ok && <Rueckmeldung meldung={meldung} />}
      <p className="unterzeile">
        {abgelehnt
          ? "Alle Lastschriften entfallen, die Forderungen sind wieder offen. Die Zahler bekommen keine Nachricht; ein neuer Einzug kündigt neu an."
          : "Alle Lastschriften entfallen, die Forderungen sind wieder offen. Jeder Zahler bekommt eine Nachricht, dass die Abbuchung entfällt."}
      </p>
      <div className="kasten-felder">
        <div className="formraster">
          <label>
            <span>Grund (freiwillig)</span>
            <input type="text" value={grund} onChange={(e) => setGrund(e.target.value)} placeholder={abgelehnt ? "z. B. Datei abgewiesen" : "z. B. falscher Tag"} />
          </label>
        </div>
      </div>
      <button data-laden type="button" className="knopf gefahr block gross" disabled={laeuft} onClick={() => onBestaetigen(grund)}>
        <KnopfInhalt laedt={laeuft} ladetext="Einen Moment…">{aktion.titel}</KnopfInhalt>
      </button>
    </FensterKnopf>
  );
}

/** Eine Rückgabe erfassen: Datum, Grund, Bankgebühr und die eine Folge für alle Forderungen. */
function RueckgabeBlatt({
  l, heute, laeuft, meldung, onSchliessen, onErfassen,
}: {
  l: EinzugLastschrift;
  heute: string;
  laeuft: boolean;
  meldung: { ok: boolean; text: string } | null;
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
  const [fehler, setFehler] = useState<string | null>(null);

  function erfassen() {
    let cent = 0;
    if (gebuehr.trim() !== "") {
      try {
        cent = parseAmountToCents(gebuehr);
      } catch {
        setFehler("Bitte die Bankgebühr in Euro angeben, etwa 3,50.");
        return;
      }
    }
    setFehler(null);
    onErfassen({
      folge, datum: datum || null, grund, bankgebuehrCent: cent,
      gebuehrWeitergeben: weitergeben && cent > 0, mandatSperren: sperren,
      weg: folge === "bezahlt" ? weg : undefined,
    });
  }

  return (
    <FensterKnopf titel="Rückgabe erfassen" unterzeile={`${l.zahler} · ${formatCents(l.betrag_cent)}`} offen onSchliessen={onSchliessen}>
      {fehler && <Rueckmeldung meldung={{ ok: false, text: fehler }} />}
      {meldung && !meldung.ok && <Rueckmeldung meldung={meldung} />}
      <p className="unterzeile">
        Die Folge gilt für alle Forderungen der Lastschrift
        {l.personen.length > 1 ? ` (${l.personen.join(", ")})` : ""}. Den Grund sieht nur die Verwaltung.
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
          <label className="halb">
            <span>Bankgebühr in Euro</span>
            <input inputMode="decimal" value={gebuehr} placeholder="0,00" onChange={(e) => setGebuehr(e.target.value)} />
          </label>
          <label>
            <span>Grund der Rückgabe</span>
            <input type="text" value={grund} placeholder="z. B. MD06 Rückgabe auf Verlangen des Zahlers" onChange={(e) => setGrund(e.target.value)} />
          </label>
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
          <span>Bankgebühr an {l.zahler} weitergeben</span>
        </label>
        <label className="schalter">
          <input type="checkbox" checked={sperren} onChange={(e) => setSperren(e.target.checked)} />
          <span>Mandat sperren</span>
        </label>
      </div>
      <button data-laden type="button" className="knopf gefahr block gross" disabled={laeuft} onClick={erfassen}>
        <KnopfInhalt laedt={laeuft} ladetext="Wird erfasst…">Rückgabe erfassen</KnopfInhalt>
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
  meldung: { ok: boolean; text: string } | null;
  onSchliessen: () => void;
  onKlaeren: (folge: Exclude<Folge, "melden">, weg?: HandWeg) => void;
}) {
  const [folge, setFolge] = useState<Exclude<Folge, "melden">>("erneut");
  const [weg, setWeg] = useState<HandWeg>("ueberweisung");
  return (
    <FensterKnopf titel="Rückgabe klären" unterzeile={`${l.zahler} · ${formatCents(l.betrag_cent)}`} offen onSchliessen={onSchliessen}>
      {meldung && !meldung.ok && <Rueckmeldung meldung={meldung} />}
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
      <button data-laden type="button" className="knopf haupt block gross" disabled={laeuft} onClick={() => onKlaeren(folge, folge === "bezahlt" ? weg : undefined)}>
        <KnopfInhalt laedt={laeuft} ladetext="Einen Moment…">Klärung übernehmen</KnopfInhalt>
      </button>
    </FensterKnopf>
  );
}
