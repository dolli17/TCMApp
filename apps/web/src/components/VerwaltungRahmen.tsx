"use client";

import Link from "next/link";
import { useEffect } from "react";
import { usePathname, useRouter } from "next/navigation";

/**
 * Die Verwaltung ist für den Schreibtisch gebaut. Unter 1024 px steht statt
 * ihrer ein Hinweis (die CSS entscheidet). Ausgenommen sind die Plätze: der
 * Platzwart sperrt vor Ort am Handy. Fremde Buchungen verwaltet er auch dort
 * erst ab 1024 px (`VerwaltenInhalt` in `BuchungsFenster`).
 *
 * Der Pfad kommt aus dem Browser, nicht aus dem Layout: ein Layout rendert
 * beim Wechsel innerhalb von /admin nicht neu, der Hinweis bliebe sonst
 * nach „Zu den Plätzen“ stehen.
 */
export function VerwaltungRahmen({ platzBereich, platzwart, gesperrt, children }: {
  platzBereich: string;
  platzwart: boolean;
  gesperrt: boolean;
  children: React.ReactNode;
}) {
  const pfad = usePathname() ?? "";
  const imPlatzBereich = pfad === platzBereich || pfad.startsWith(`${platzBereich}/`);
  // Beim Wechsel über die Grenze des Platzbereichs das Rollenschloss
  // auf dem Server erneut prüfen lassen, bevor wir den Inhalt zeigen.
  const router = useRouter();
  const neuPruefen = platzwart && imPlatzBereich === gesperrt;
  useEffect(() => {
    if (neuPruefen) router.refresh();
  }, [neuPruefen, router]);
  if (neuPruefen) return null;
  if (gesperrt) return <div className="verwaltung-rahmen neu ueberall">{children}</div>;

  return (
    <>
      {!imPlatzBereich && (
        <section className="verwaltung-handy" aria-labelledby="h-verwaltung-handy">
          <h1 id="h-verwaltung-handy">Verwaltung</h1>
          <p>Die Verwaltung ist für größere Bildschirme gebaut. Öffne sie am Computer oder am Tablet im Querformat.</p>
          <p>Plätze sperren, Serien verwalten und die Belegung ansehen kannst du auch hier.</p>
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
