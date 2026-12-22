"use client";

import type { ReactNode } from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";

/** Die zweite Navigation der Einstellungen (Board VwBuchen) */
export const EINSTELLUNGEN = [
  { gruppe: "Verein", eintraege: [
    { href: "/admin/einstellungen/allgemein", label: "Allgemein" },
    { href: "/admin/einstellungen/rollen", label: "Rollen & Zugang" },
    // Nach den Rollen, weil es um Zugänge geht (Lucas, 10.12.2026)
    { href: "/admin/einstellungen/theke", label: "Thekengeräte" },
    { href: "/admin/einstellungen/mitgliederfelder", label: "Mitgliederfelder" },
    { href: "/admin/einstellungen/rechtstexte", label: "Rechtstexte" },
  ] },
  { gruppe: "Plätze", eintraege: [{ href: "/admin/einstellungen/buchen", label: "Buchen & Plätze" }] },
  { gruppe: "Geld", eintraege: [
    { href: "/admin/einstellungen/beitraege", label: "Beiträge & Preise" },
    { href: "/admin/einstellungen/lastschrift", label: "Lastschrift & Bank" },
    { href: "/admin/einstellungen/getraenke", label: "Getränke" },
    { href: "/admin/einstellungen/arbeitsdienst", label: "Arbeitsdienst" },
  ] },
  { gruppe: "Kommunikation", eintraege: [{ href: "/admin/einstellungen/benachrichtigungen", label: "Benachrichtigungen" }] },
  { gruppe: "System", eintraege: [
    { href: "/admin/einstellungen/protokoll", label: "Protokoll" },
    { href: "/admin/einstellungen/ideen-fehler", label: "Ideen & Fehler" },
  ] },
] as const;

export function EinstellungenNav() {
  const pfad = usePathname();
  return (
    <nav className="einstellungen-nav" aria-label="Einstellungen">
      <p className="einstellungen-titel" aria-hidden="true">Einstellungen</p>
      {EINSTELLUNGEN.map((g) => (
        <div key={g.gruppe} className="einstellungen-gruppe">
          <h2>{g.gruppe}</h2>
          {g.eintraege.map((e) => (
            <Link key={e.href} href={e.href} aria-current={pfad.startsWith(e.href) ? "page" : undefined}>{e.label}</Link>
          ))}
        </div>
      ))}
    </nav>
  );
}

/** Der Kopf einer Einstellungsseite: Pfad, Titel, Unterzeile */
export function EinstellungenKopf({ titel, unterzeile, children }: { titel: string; unterzeile?: string; children?: ReactNode }) {
  return (
    <header className="einstellungen-kopf">
      <div>
        <h1 className="pagetitle">{titel}</h1>
        {unterzeile && <p className="unterzeile">{unterzeile}</p>}
      </div>
      {children && <div className="kopf-aktionen">{children}</div>}
    </header>
  );
}
