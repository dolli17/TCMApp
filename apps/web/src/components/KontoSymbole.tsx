/**
 * Symbole für die Symbol-Kacheln im Konto (IconKachel), in der Art der
 * SF Symbols, die iOS dort zeigt. Weiß auf der Kachel, 15 groß.
 */

const PFADE = {
  person: "M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM4 21a8 8 0 0 1 16 0",
  notfall: "M9 3h6v6h6v6h-6v6H9v-6H3V9h6z",
  tennis: "M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM5.6 5.6a9 9 0 0 1 0 12.8M18.4 5.6a9 9 0 0 0 0 12.8",
  mannschaft: "M9 11a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM3 20a6 6 0 0 1 12 0M16 11a2.5 2.5 0 1 0 0-5M17 14.5a5 5 0 0 1 4 5.5",
  karte: "M3 6h18v12H3zM3 10h18M7 15h3",
  hand: "M8 13V5.5a1.5 1.5 0 0 1 3 0V11M11 10V4.5a1.5 1.5 0 0 1 3 0V11M14 10.5V6a1.5 1.5 0 0 1 3 0v8a7 7 0 0 1-7 7 6 6 0 0 1-5.2-3L3 14.5a1.5 1.5 0 0 1 2.6-1.5L8 16",
  euro: "M17 6.5A6 6 0 1 0 17 17.5M4 10h9M4 14h9",
  hammer: "M14 4l6 6-2 2-6-6zM12 6l-9 9 3 3 9-9",
  schloss: "M6 11h12v9H6zM8.5 11V8a3.5 3.5 0 0 1 7 0v3",
  info: "M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM12 11v5M12 8h.01",
  halbkreis: "M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM12 3v18",
  /** Ideen (TCM-101) */
  idee: "M9 18h6M10 21h4M12 3a6 6 0 0 0-3.5 10.9c.6.5 1 1.2 1 2.1h5c0-.9.4-1.6 1-2.1A6 6 0 0 0 12 3z",
  /** Fehler melden (TCM-101) */
  kaefer: "M9 7a3 3 0 0 1 6 0M8 9h8v6a4 4 0 0 1-8 0zM12 9v10M4 13h4M16 13h4M5 8l3 2M19 8l-3 2M5 19l3-2M19 19l-3-2",
} as const;

export type KontoSymbolName = keyof typeof PFADE;

export function KontoSymbol({ name }: { name: KontoSymbolName }) {
  return (
    <svg
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="2.2"
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
      focusable="false"
    >
      <path d={PFADE[name]} />
    </svg>
  );
}
