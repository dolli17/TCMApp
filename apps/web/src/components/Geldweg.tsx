import type { EinzugSchritt } from "@tcm/core";

/** Ein Schritt, wie ihn einzugStand liefert. */
export type GeldwegSchritt = Pick<EinzugSchritt, "name" | "info" | "state"> & { key: string };

/**
 * Der Weg des Geldes durch die vier Schritte eines Einzugs (Angekündigt,
 * Bankdatei, Eingereicht, Abgeschlossen): erledigt grün mit Häkchen, aktuell
 * gelb, offen grau umrandet. Am Telefon senkrecht mit dem Satz darunter, ab
 * 768 px waagerecht. Welcher Schritt erreicht ist, rechnet @tcm/core
 * (einzugStand); ein abgebrochener Einzug hat keinen aktuellen Schritt.
 */
export function Geldweg({ schritte }: { schritte: readonly GeldwegSchritt[] }) {
  return (
    <ol className={`geldweg${schritte.length === 4 ? " vier" : ""}`}>
      {schritte.map((s, i) => (
        <li key={s.key} className={s.state} aria-current={s.state === "aktuell" ? "step" : undefined}>
          <i aria-hidden="true" />
          <div className="kopf">
            <span className="nr" aria-hidden="true">{s.state === "erledigt" ? "✓" : i + 1}</span>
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
