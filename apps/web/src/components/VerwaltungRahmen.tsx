"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";

/**
 * Die Verwaltung ist für den Schreibtisch gebaut. Unter 1024 px steht statt
 * ihrer ein Hinweis (die CSS entscheidet). Ausgenommen sind die Plätze: der
 * Platzwart sperrt vor Ort am Handy.
 *
 * Der Pfad kommt aus dem Browser, nicht aus dem Layout: ein Layout rendert
 * beim Wechsel innerhalb von /admin nicht neu, der Hinweis bliebe sonst
 * nach „Zu den Plätzen“ stehen.
 */
export function VerwaltungRahmen({ platzBereich, children }: { platzBereich: string; children: React.ReactNode }) {
  const pfad = usePathname() ?? "";
  const imPlatzBereich = pfad === platzBereich || pfad.startsWith(`${platzBereich}/`);
  return (
    <>
      {!imPlatzBereich && (
        <section className="verwaltung-handy" aria-labelledby="h-verwaltung-handy">
          <h1 id="h-verwaltung-handy">Verwaltung</h1>
          <p>Die Verwaltung ist für größere Bildschirme gebaut. Öffne sie am Computer oder am Tablet im Querformat.</p>
          <p>Plätze sperren und die Belegung ansehen geht auch hier.</p>
          <span className="knopfreihe">
            <Link href={platzBereich} className="knopf haupt">Zu den Plätzen</Link>
            <Link href="/" className="knopf leise">Zur App</Link>
          </span>
        </section>
      )}
      <div className={`verwaltung-rahmen neu${imPlatzBereich ? " ueberall" : ""}`}>{children}</div>
    </>
  );
}
