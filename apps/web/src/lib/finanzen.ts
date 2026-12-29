import { useEffect } from "react";
import { finanzenNeuLaden } from "@/app/admin/finanzen/aktionen";
import { mitAntwort, type Ergebnis } from "@/components/Rueckmeldung";

/** Wie oft der neue Stand ausblieb, und wie oft das schon war, als die Daten kamen, die gerade zu sehen sind. */
let ausgeblieben = 0, gezeigt = 0;
const kamBei = new WeakMap<object, number>();

/** Holt den neuen Stand. Als Aktion, nicht mit router.refresh(): Ohne Netz landete man damit auf der Fehlerseite des Browsers. */
export const neuLaden = () => finanzenNeuLaden().catch(() => false).then((neu) => { if (!neu) ausgeblieben++; });

/**
 * Für jede Seite, die `neuLaden` benutzt, mit ihren Daten vom Server: Erst neue heben `istAlt` auf. Alte tun es nicht,
 * wenn der Browser sie beim Zurückblättern noch einmal zeigt.
 */
export function useStand(daten: object) {
  useEffect(() => {
    if (!kamBei.has(daten)) kamBei.set(daten, ausgeblieben);
    gezeigt = kamBei.get(daten)!;
  }, [daten]);
}

/** Vor allem, was auf Tabelle oder Liste aufbaut: Kam der neue Stand nicht, holt der Klick die ganze Seite. */
export function istAlt() {
  const alt = gezeigt < ausgeblieben;
  if (alt) location.reload();
  return alt;
}

/** Wie `mitAntwort`. Nach einem Fehler kommt gleich der neue Stand: Gebucht sein kann es trotzdem. Nicht mit einem Entwurf im Blatt. */
export async function mitNeuemStand(aktion: Promise<Ergebnis>, pruefen: string): Promise<Ergebnis> {
  const e = await mitAntwort(aktion, pruefen);
  if (!e.ok) await neuLaden();
  return e;
}

/**
 * Dasselbe für die beiden Läufe. Auch nach einem Erfolg, aber der Haken wartet darauf nicht: Ging derweil jemand weiter,
 * verwirft Next die Seite aus der Antwort. Nicht nach einem Nein: Geändert hat der Lauf dann nichts, und die Vorschau
 * wartete womöglich auf denselben Lauf, an dem er gescheitert ist.
 */
export async function laufMitNeuemStand(lauf: Promise<Ergebnis>, pruefen: string): Promise<Ergebnis> {
  const e = await mitAntwort(lauf, pruefen);
  if (e.ok) void neuLaden();
  else if (e.meldung.endsWith(pruefen)) await neuLaden();
  return e;
}
