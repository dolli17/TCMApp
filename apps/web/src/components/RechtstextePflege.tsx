"use client";

import { useRef, useState } from "react";
import { useRouter } from "next/navigation";
import {
  isoDateLabel, RECHTSTEXT_KREIS_TEXT, rechtstextGruppen, zustimmungenText,
  type Database, type RechtstextGruppe, type RechtstextKreis,
} from "@tcm/core";
import { rechtstextAendern, rechtstextAnlegen } from "@/app/admin/einstellungen/rechtstexte/aktionen";
import { FensterKnopf } from "@/components/FensterKnopf";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Gruppenkopf, Listenzeile } from "@/components/Listenzeile";
import { MarkdownText } from "@/components/MarkdownText";
import { Rueckfrage } from "@/components/Rueckfrage";
import { mitAntwort, Rueckmeldung } from "@/components/Rueckmeldung";
import { gesperrt, useAbschluss } from "@/lib/abschluss";

type Fassung = Database["public"]["Functions"]["rechtstexte_uebersicht"]["Returns"][number];
type Gruppe = RechtstextGruppe<Fassung>;
type Blatt =
  | { art: "lesen"; fassung: Fassung }
  | { art: "neu"; gruppe: Gruppe }
  | { art: "bearbeiten"; gruppe: Gruppe; fassung: Fassung };

const stand = (f: Fassung) => `Fassung ${f.fassung} · gültig ab ${isoDateLabel(f.gueltig_ab)}`;

/**
 * Rechtstexte pflegen (TCM-134): je Text die geltende und die früheren
 * Fassungen zum Lesen, eine neue Fassung veröffentlichen, die geltende
 * berichtigen. Berichtigen geht nur, solange niemand zugestimmt hat
 * (`aenderbar` aus der Datenbank).
 */
export function RechtstextePflege({ fassungen }: { fassungen: Fassung[] }) {
  const abschluss = useAbschluss();
  const [blatt, setBlatt] = useState<Blatt | null>(null);
  const zu = () => setBlatt(null);
  function schreiben(neu: Blatt) {
    abschluss.setMeldung(null);
    setBlatt(neu);
  }

  return (
    <>
      {rechtstextGruppen(fassungen).map((g) => (
        <section key={g.code} className="liste-abschnitt" aria-labelledby={`h-${g.code}`}>
          <Gruppenkopf titel={g.name} id={`h-${g.code}`} />
          <ul className="liste-gruppe" aria-label={g.name}>
            {g.aktiv ? (
              <li>
                <Listenzeile
                  titel={g.aktiv.titel}
                  kontext={`${stand(g.aktiv)} · ${zustimmungenText(g.aktiv.zustimmungen)}`}
                  hinweis="gilt"
                  hinweisTon="gruen"
                  onClick={() => setBlatt({ art: "lesen", fassung: g.aktiv! })}
                />
              </li>
            ) : (
              <li><Listenzeile titel="Noch kein Text" /></li>
            )}
            {g.aktiv?.aenderbar && (
              <li>
                <Listenzeile
                  titel="Text bearbeiten" label={`${g.name}: Text bearbeiten`}
                  onClick={() => schreiben({ art: "bearbeiten", gruppe: g, fassung: g.aktiv! })}
                  gesperrt={abschluss.laeuft}
                />
              </li>
            )}
            <li>
              <Listenzeile
                titel="Neue Fassung" label={`${g.name}: Neue Fassung`}
                onClick={() => schreiben({ art: "neu", gruppe: g })}
                gesperrt={abschluss.laeuft}
              />
            </li>
            {g.fruehere.map((f) => (
              <li key={f.id}>
                <Listenzeile
                  titel={f.titel}
                  kontext={`${stand(f)} · ${zustimmungenText(f.zustimmungen)}`}
                  hinweis="früher"
                  onClick={() => setBlatt({ art: "lesen", fassung: f })}
                />
              </li>
            ))}
          </ul>
        </section>
      ))}

      {blatt?.art === "lesen" && (
        <FensterKnopf titel={blatt.fassung.titel} unterzeile={stand(blatt.fassung)} offen breit onSchliessen={zu}>
          <article className="rechtstext"><MarkdownText md={blatt.fassung.text_md} ohneTitel /></article>
        </FensterKnopf>
      )}
      {blatt?.art === "neu" && <RechtstextBlatt gruppe={blatt.gruppe} abschluss={abschluss} onSchliessen={zu} />}
      {blatt?.art === "bearbeiten" && (
        <RechtstextBlatt gruppe={blatt.gruppe} bearbeitet={blatt.fassung} abschluss={abschluss} onSchliessen={zu} />
      )}
    </>
  );
}

/** Neue Fassung (mit Rückfrage vor dem Veröffentlichen) oder die geltende berichtigen. */
function RechtstextBlatt({ gruppe, bearbeitet, abschluss: { meldung, setMeldung, laeuft, starte, abschicken }, onSchliessen }: {
  gruppe: Gruppe;
  bearbeitet?: Fassung;
  abschluss: ReturnType<typeof useAbschluss>;
  onSchliessen: () => void;
}) {
  const router = useRouter();
  const [titel, setTitel] = useState(gruppe.aktiv?.titel ?? gruppe.name);
  const [text, setText] = useState(gruppe.aktiv?.text_md ?? "");
  const [giltFuer, setGiltFuer] = useState<RechtstextKreis>(gruppe.gilt_fuer);
  const [frage, setFrage] = useState(false);
  const frageZu = () => setFrage(false);
  const abgeschickt = useRef(false);

  const veroeffentlichen = () => abschicken(() => mitAntwort(
    rechtstextAnlegen({ code: gruppe.code, titel, text, giltFuer }),
    "Die neue Fassung kann trotzdem schon gelten: Sieh in einem neuen Tab nach, bevor du sie noch einmal veröffentlichst.",
  ), onSchliessen, (fehler) => { frageZu(); setMeldung(fehler); });

  return (
    <FensterKnopf
      titel={bearbeitet ? "Text bearbeiten" : "Neue Fassung"}
      unterzeile={gruppe.name}
      offen
      breit
      onSchliessen={() => {
        onSchliessen();
        // Auch nach einem Fehler kann es gespeichert sein. Bis der neue Stand da ist, geht kein Blatt mehr auf (gesperrt).
        if (abgeschickt.current) starte(() => router.refresh());
      }}
    >
      <form
        onSubmit={(e) => {
          e.preventDefault();
          abgeschickt.current = true;
          if (bearbeitet) return abschicken(() => mitAntwort(
            rechtstextAendern(bearbeitet.id, bearbeitet.fassung, titel, text),
            "Der Text kann trotzdem schon gespeichert sein: Sieh in einem neuen Tab nach, bevor du ihn noch einmal speicherst.",
          ), onSchliessen);
          // Abgeschickt wird erst in der Rückfrage. Das Fenster hielte die Eingaben sonst für gespeichert und schlösse
          // nach einem Abbruch ohne Rückfrage (useVerwerfenFrage).
          e.stopPropagation();
          setMeldung(null);
          setFrage(true);
        }}
      >
        <div className="formraster">
          <label className="breit">
            <span>Titel</span>
            <input placeholder=" " type="text" required maxLength={200} value={titel} onChange={(e) => setTitel(e.target.value)} />
          </label>
          {!bearbeitet && (
            <label className="breit">
              <span>Gilt für</span>
              <select value={giltFuer} onChange={(e) => setGiltFuer(e.target.value as RechtstextKreis)}>
                {(Object.keys(RECHTSTEXT_KREIS_TEXT) as RechtstextKreis[]).map((k) => (
                  <option key={k} value={k}>{RECHTSTEXT_KREIS_TEXT[k]}</option>
                ))}
              </select>
            </label>
          )}
          <label className="breit">
            <span>Text</span>
            <textarea placeholder=" " required rows={16} aria-describedby="h-textregeln" value={text} onChange={(e) => setText(e.target.value)} />
          </label>
        </div>
        <p className="blatt-erklaerung" id="h-textregeln">
          Überschriften mit ##, Aufzählungen mit -, fett mit **Sternchen**.
        </p>
        {bearbeitet ? (
          <p className="blatt-erklaerung">Der geänderte Text bekommt die nächste Fassungsnummer und gilt ab heute.</p>
        ) : (
          <p className="blatt-erklaerung">
            Der neue Text gilt sofort. Zustimmen muss ihm, wer das Onboarding noch vor sich hat. Wer es
            abgeschlossen hat, wird nicht neu gefragt.
          </p>
        )}
        <div className="fenster-fuss haftend">
          {meldung && <Rueckmeldung meldung={meldung} />}
          <button className="knopf haupt block" disabled={laeuft}>
            <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext={bearbeitet ? "Wird gespeichert…" : "Wird veröffentlicht…"}>
              {bearbeitet ? "Speichern" : "Veröffentlichen"}
            </KnopfInhalt>
          </button>
        </div>
      </form>
      {frage && (
        <Rueckfrage name="Neue Fassung veröffentlichen?" onAbbrechen={frageZu}>
          <span>
            <strong>Neue Fassung veröffentlichen?</strong>{" "}
            {gruppe.aktiv
              ? `Sie ersetzt sofort Fassung ${gruppe.aktiv.fassung}.`
              : "Sie ist danach sofort öffentlich lesbar."}
          </span>
          <span className="knopfreihe">
            <button type="button" className="knopf haupt klein" disabled={laeuft} onClick={veroeffentlichen}>
              <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird veröffentlicht…">Veröffentlichen</KnopfInhalt>
            </button>
            <button type="button" className="knopf leise klein" onClick={frageZu} {...gesperrt(laeuft, meldung)}>
              Abbrechen
            </button>
          </span>
        </Rueckfrage>
      )}
    </FensterKnopf>
  );
}
