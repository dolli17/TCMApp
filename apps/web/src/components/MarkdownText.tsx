import type { ReactNode } from "react";

/** **fett** im Fließtext; mehr Auszeichnung brauchen die Texte nicht. */
function inline(text: string): ReactNode[] {
  return text.split(/(\*\*[^*]+\*\*)/g).map((teil, i) =>
    teil.startsWith("**") && teil.endsWith("**") ? <strong key={i}>{teil.slice(2, -2)}</strong> : teil,
  );
}

type Block = { art: "h2" | "h3"; text: string } | { art: "liste" | "absatz"; zeilen: string[] };

/**
 * Zeile für Zeile: Eine Überschrift gilt nur für ihre Zeile, und eine
 * Aufzählung beginnt auch direkt unter einem Satz. Leerzeilen trennen Absätze.
 */
function bloecke(md: string, ohneTitel: boolean): Block[] {
  const liste: Block[] = [];
  let leer = true;
  let anfang = true;
  for (const zeile of md.replace(/\r\n/g, "\n").split("\n").map((z) => z.trim())) {
    const ueberschrift = /^(#{1,6})\s+(.*)$/.exec(zeile);
    const punkt = /^[-*]\s+(.*)$/.exec(zeile);
    const letzter = leer ? undefined : liste.at(-1);
    leer = zeile === "";
    if (leer) continue;
    // Die erste Überschrift wiederholt den Titel der Bühne.
    const titel = anfang && ueberschrift?.[1] === "#";
    anfang = false;
    if (ueberschrift) {
      if (!titel || !ohneTitel) liste.push({ art: ueberschrift[1]!.length <= 2 ? "h2" : "h3", text: ueberschrift[2]! });
    } else if (letzter && "zeilen" in letzter && letzter.art === (punkt ? "liste" : "absatz")) {
      letzter.zeilen.push(punkt ? punkt[1]! : zeile);
    } else {
      liste.push({ art: punkt ? "liste" : "absatz", zeilen: [punkt ? punkt[1]! : zeile] });
    }
  }
  return liste;
}

/**
 * Ein schmaler Markdown-Leser für die Rechtstexte: Überschriften (#, ##),
 * Aufzählungen (- ) und Absätze. Die Texte schreibt der Vorstand, keine
 * Fremden – trotzdem kein dangerouslySetInnerHTML, alles geht als Text durch
 * React.
 */
export function MarkdownText({ md, ohneTitel = false }: { md: string; ohneTitel?: boolean }) {
  return (
    <>
      {bloecke(md, ohneTitel).map((b, i) => {
        if ("text" in b) return b.art === "h2" ? <h2 key={i}>{inline(b.text)}</h2> : <h3 key={i}>{inline(b.text)}</h3>;
        if (b.art === "liste") return <ul key={i}>{b.zeilen.map((z, j) => <li key={j}>{inline(z)}</li>)}</ul>;
        return (
          <p key={i}>
            {b.zeilen.map((z, j) => (
              <span key={j}>
                {j > 0 && <br />}
                {inline(z)}
              </span>
            ))}
          </p>
        );
      })}
    </>
  );
}
