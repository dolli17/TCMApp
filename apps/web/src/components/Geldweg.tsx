/** Ein Stand, wie ihn einzugStand liefert. */
export interface GeldwegSchritt {
  key: string;
  name: string;
  info: string;
  state: "erledigt" | "aktuell" | "offen";
}

/**
 * Der Weg des Geldes durch die Staende eines Einzugs: erledigt gruen mit Haekchen,
 * aktuell gelb, offen grau umrandet. Am Telefon senkrecht mit dem Satz
 * darunter, ab 768 px waagerecht (docs/design/clubhaus/verwaltung, Regel 8).
 * Welcher Stand erreicht ist, rechnet @tcm/core (einzugStand).
 *
 * `senkrecht` (Seite eines Einzugs, TCM-70): immer untereinander, erledigt mit
 * Haken, aktuell als farbiger Punkt, offen als grauer Punkt.
 */
export function Geldweg({
  schritte, senkrecht = false,
}: {
  schritte: readonly GeldwegSchritt[];
  senkrecht?: boolean;
}) {
  return (
    <ol className={`geldweg${schritte.length === 4 ? " vier" : ""}${senkrecht ? " senkrecht" : ""}`}>
      {schritte.map((s, i) => (
        <li key={s.key} className={s.state} aria-current={s.state === "aktuell" ? "step" : undefined}>
          <i aria-hidden="true" />
          <div className="kopf">
            <span className="nr" aria-hidden="true">{s.state === "erledigt" ? "✓" : senkrecht ? "" : i + 1}</span>
            <b>{s.name}</b>
            <span className="sr-only">
              {s.state === "erledigt" ? " (erledigt)" : s.state === "aktuell" ? " (jetzt dran)" : " (offen)"}
            </span>
          </div>
          <small>{s.info}</small>
        </li>
      ))}
    </ol>
  );
}
