"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useTransition, type ReactNode } from "react";
import { personWaehlen } from "@/app/person-aktionen";

/**
 * Ein Link an einem Termin der Startseite (Teil 21, W13). Gehört der Termin
 * einer anderen Person aus dem Kreis als der, für die gerade gehandelt wird,
 * wechselt der Klick zuerst den Umschalter auf sie und öffnet dann das Ziel.
 * Sonst ein gewöhnlicher Link.
 */
export function TerminLink({ href, wechselZu, className, children }: {
  href: string;
  /** Kennung der Person, auf die der Umschalter wechselt; null: kein Wechsel */
  wechselZu: string | null;
  className?: string;
  children: ReactNode;
}) {
  const router = useRouter();
  const [laeuft, starte] = useTransition();
  if (!wechselZu) return <Link href={href} className={className}>{children}</Link>;
  return (
    <Link
      href={href}
      className={className}
      aria-busy={laeuft || undefined}
      onClick={(e) => {
        if (e.metaKey || e.ctrlKey || e.shiftKey || e.button !== 0) return;
        e.preventDefault();
        starte(async () => {
          await personWaehlen(wechselZu);
          router.push(href);
        });
      }}
    >
      {children}
    </Link>
  );
}
