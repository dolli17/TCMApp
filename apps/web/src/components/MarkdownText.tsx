import type { ReactNode } from "react";

/** **fett** im Fließtext; mehr Auszeichnung brauchen die Texte nicht. */
function inline(text: string): ReactNode[] {
  return text.split(/(\*\*[^*]+\*\*)/g).map((teil, i) =>
    teil.startsWith("**") && teil.endsWith("**") ? <strong key={i}>{teil.slice(2, -2)}</strong> : teil,
  );
}

/**
 * Ein schmaler Markdown-Leser für die Rechtstexte: Überschriften (#, ##),
 * Aufzählungen (- ) und Absätze. Die Texte schreibt der Vorstand, keine
 * Fremden – trotzdem kein dangerouslySetInnerHTML, alles geht als Text durch
 * React.
 */
export function MarkdownText({ md, ohneTitel = false }: { md: string; ohneTitel?: boolean }) {
  const bloecke = md.replace(/\r\n/g, "\n").split(/\n{2,}/).map((b) => b.trim()).filter(Boolean);
  return (
    <>
      {bloecke.map((block, i) => {
        if (/^#{1,6}\s/.test(block)) {
          const ebene = /^#+/.exec(block)![0].length;
          // Die erste Überschrift wiederholt den Titel der Bühne.
          if (ohneTitel && i === 0 && ebene === 1) return null;
          const text = block.replace(/^#+\s*/, "");
          return ebene <= 2 ? <h2 key={i}>{inline(text)}</h2> : <h3 key={i}>{inline(text)}</h3>;
        }
        const zeilen = block.split("\n");
        if (zeilen.every((z) => /^[-*]\s/.test(z))) {
          return (
            <ul key={i}>
              {zeilen.map((z, j) => (
                <li key={j}>{inline(z.replace(/^[-*]\s+/, ""))}</li>
              ))}
            </ul>
          );
        }
        return (
          <p key={i}>
            {zeilen.map((z, j) => (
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
