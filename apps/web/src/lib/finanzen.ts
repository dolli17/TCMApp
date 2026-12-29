import { finanzenNeuLaden } from "@/app/admin/finanzen/aktionen";
import { mitAntwort, type Ergebnis } from "@/components/Rueckmeldung";

let alt = false;

/** Holt den neuen Stand. Als Aktion, nicht mit router.refresh(): Ohne Netz landete man damit auf der Fehlerseite des Browsers. */
export const neuLaden = () => finanzenNeuLaden().then((neu) => { alt = !neu; }, () => { alt = true; });

/** Vor dem Öffnen und Buchen: Kam der neue Stand nicht, holt der Klick die ganze Seite. Mit alten Werten geht es nicht weiter. */
export function istAlt() {
  if (alt) location.reload();
  return alt;
}

/** Wie `mitAntwort`. Nach einem Fehler kommt gleich der neue Stand: Gebucht sein kann es trotzdem. Nicht mit einem Entwurf im Blatt. */
export async function mitNeuemStand(aktion: Promise<Ergebnis>, pruefen: string): Promise<Ergebnis> {
  const e = await mitAntwort(aktion, pruefen);
  if (!e.ok) await neuLaden();
  return e;
}
