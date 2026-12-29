import { useEffect, useRef } from "react";
import { finanzenNeuLaden } from "@/app/admin/finanzen/aktionen";
import { mitAntwort, type Ergebnis } from "@/components/Rueckmeldung";
import { weitergegangen } from "@/instrumentation-client";

/** Wie oft der neue Stand ausblieb, und wie oft das schon war, als die Daten kamen, die gerade zu sehen sind. */
let ausgeblieben = 0, gezeigt = 0;
const kamBei = new WeakMap<object, number>();

/** Holt den neuen Stand. Als Aktion, nicht mit router.refresh(): Ohne Netz landete man damit auf der Fehlerseite des Browsers. */
export const neuLaden = () => finanzenNeuLaden().catch(() => false).then((neu) => { if (!neu) ausgeblieben++; });

/**
 * Für jede Seite, die `istAlt` benutzt, mit ihren Daten vom Server: Erst neue heben es auf. Alte tun es nicht,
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

/**
 * Wie `mitAntwort`. Nach einem Fehler lädt gleich der neue Stand: Gebucht sein kann es trotzdem. Nach einem Erfolg kam er mit
 * der Antwort, außer derweil ging jemand weiter: Dann verwirft Next ihn. Nicht mit einem Entwurf im Blatt.
 *
 * Darauf wartet niemand, auf eine andere zweite Aktion in `abschicken` nur, solange niemand weiterging. Lädt gerade die
 * nächste Seite, startet Next sie nie (`dispatchAction`), und die ganze Oberfläche hinge daran. Neu lädt es dann von
 * selbst. `laeuft` endet auch ohne Warten erst mit dem neuen Stand.
 *
 * `nachNein`: auch wenn die Datenbank ablehnt. Bei einem Lauf nicht: Geändert hat er dann nichts, und die Vorschau
 * wartete womöglich auf denselben Lauf, an dem er gescheitert ist.
 *
 * `laden`: ein eigenes, wo jemand tippt. Es lädt nur, was gerade auch zu lesen ist: Sonst ersetzte die Fehlerseite das
 * Formular samt den Eingaben. Ging jemand weiter, kennt die andere Seite es nicht (`Bewegung`): Dann gilt `neuLaden`.
 */
export async function mitNeuemStand(
  aktion: Promise<Ergebnis>, pruefen: string, nachNein = true, laden: () => Promise<unknown> = neuLaden,
): Promise<Ergebnis> {
  const vorher = weitergegangen, e = await mitAntwort(aktion, pruefen), weg = weitergegangen > vorher;
  if (e.ok ? weg : nachNein || e.meldung.endsWith(pruefen)) void (weg ? neuLaden : laden)().catch(() => {});
  return e;
}

/** Für Formulare, die nicht neu laden, solange jemand tippt: Steht das hier beim Weggehen auf true, kommt der neue Stand dann. */
export function useNachladen() {
  const noetig = useRef(false);
  useEffect(() => () => { if (noetig.current) void neuLaden(); }, []);
  return noetig;
}
