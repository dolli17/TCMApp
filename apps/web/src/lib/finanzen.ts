import { finanzenNeuLaden } from "@/app/admin/finanzen/aktionen";
import { mitAntwort, type Ergebnis } from "@/components/Rueckmeldung";

/** Holt den neuen Stand. Als Aktion, nicht mit router.refresh(): Ohne Netz landete man damit auf der Fehlerseite des Browsers. */
export const neuLaden = () => finanzenNeuLaden().catch(() => {});

/** Wie `mitAntwort`. Nach einem Fehler kommt gleich der neue Stand: Gebucht sein kann es trotzdem. Nicht mit einem Entwurf im Blatt. */
export async function mitNeuemStand(aktion: Promise<Ergebnis>, pruefen: string): Promise<Ergebnis> {
  const e = await mitAntwort(aktion, pruefen);
  if (!e.ok) await neuLaden();
  return e;
}
