"use client";

import Image from "next/image";
import Link from "next/link";
import logo from "@tcm/ui/logo.png";
import logoWeiss from "@tcm/ui/logo-weiss.png";
import { usePathname, useSearchParams } from "next/navigation";
import { Fragment, type ReactNode } from "react";
import { VerwaltungSuche } from "@/components/VerwaltungSuche";

/**
 * Dieselben Einträge in Seitenleiste und schwebender Leiste. Welche davon
 * sichtbar ist, entscheidet allein die CSS - so kann es keine zwei
 * Menüzustände geben, die auseinanderlaufen.
 *
 * Die Seitenleiste (ab 768 px) zeigt die Bereiche der Verwaltung einzeln in
 * einem eigenen Abschnitt; die schwebende Leiste hat mit vollen Rechten oder
 * Platzrechten einen fünften Tab „Verwaltung“ (docs/design/web.md, Abschnitt 2).
 * Welche Einträge es gibt, entscheidet das Layout aus ich().
 *
 * Der Umschalter (PersonUmschalter) steht in der Seitenleiste über dem
 * Eintrag „Konto“, nicht in der Verwaltung: die sendet den Kopf nie.
 */

export interface NavEintrag {
  href: string;
  label: string;
  kurz: string;
  symbol: keyof typeof SYMBOLE;
  /** Kleine Zahl daneben, etwa offene Anträge */
  zahl?: number;
  /** Aktiv für alles unter href, auch für href selbst (der Tab „Verwaltung“) */
  bereich?: boolean;
  /** Unterpunkte in der Seitenleiste der Verwaltung, sichtbar im aktiven Bereich */
  unter?: Unterpunkt[];
  /** Weitere Pfade, unter denen der Eintrag aktiv ist */
  auch?: string[];
}

export interface Unterpunkt {
  href: string;
  label: string;
  zahl?: number;
}

export interface Nutzer {
  initialen: string;
  name: string;
  rolle: string;
}

const SYMBOLE = {
  home: (
    <path d="M3 10.5 12 3l9 7.5V20a1 1 0 0 1-1 1h-5v-6h-6v6H4a1 1 0 0 1-1-1z" strokeWidth="1.8" fill="none" strokeLinecap="round" strokeLinejoin="round" />
  ),
  platz: (
    <path d="M4 4h16v16H4zM4 12h16M8 8h8v8H8zM12 8v8" strokeWidth="1.8" fill="none" strokeLinecap="round" strokeLinejoin="round" />
  ),
  getraenk: (
    <path d="M6 3h12l-1.5 5.5a5 5 0 0 1-9 0zM12 14v7M8 21h8" strokeWidth="1.8" fill="none" strokeLinecap="round" strokeLinejoin="round" />
  ),
  verein: (
    <path d="M5 21V4h11l-2 4 2 4H5" strokeWidth="1.8" fill="none" strokeLinecap="round" strokeLinejoin="round" />
  ),
  konto: (
    <path d="M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM4 21a8 8 0 0 1 16 0" strokeWidth="1.8" fill="none" strokeLinecap="round" />
  ),
  admin: (
    <path d="M12 3l8 3v6c0 5-3.5 8-8 9-4.5-1-8-4-8-9V6z" strokeWidth="1.8" fill="none" strokeLinejoin="round" />
  ),
  dienst: (
    <path d="M9 4h6v3H9zM7 5H5v16h14V5h-2M9 14l2 2 4-4" strokeWidth="1.8" fill="none" strokeLinecap="round" strokeLinejoin="round" />
  ),
  veranstaltung: (
    <path d="M5 5h14a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2zM3 10h18M8 3v4M16 3v4M12 13l1.2 2.4 2.6.4-1.9 1.8.5 2.6-2.4-1.3-2.4 1.3.5-2.6-1.9-1.8 2.6-.4z" strokeWidth="1.6" fill="none" strokeLinecap="round" strokeLinejoin="round" />
  ),
  uebersicht: (
    <path d="M4 4h7v7H4zM13 4h7v7h-7zM4 13h7v7H4zM13 13h7v7h-7z" strokeWidth="1.8" fill="none" strokeLinejoin="round" />
  ),
  serie: (
    <path d="M8 2v4M16 2v4M3 9h18M5 5h14a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2z" strokeWidth="1.8" fill="none" strokeLinecap="round" />
  ),
  mitglieder: (
    <path d="M16 20v-1a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v1M9 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM22 20v-1a4 4 0 0 0-3-3.87M16 3.13a4 4 0 0 1 0 7.75" strokeWidth="1.8" fill="none" strokeLinecap="round" />
  ),
  kasse: (
    <path d="M2 7h20v12H2zM2 11h20M6 15h4" strokeWidth="1.8" fill="none" strokeLinecap="round" />
  ),
  system: (
    <path d="M4 21v-7M4 10V3M12 21v-9M12 8V3M20 21v-5M20 12V3M1 14h6M9 8h6M17 16h6" strokeWidth="1.8" fill="none" strokeLinecap="round" />
  ),
  einstellung: (
    <path d="M12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM19.4 15a1.7 1.7 0 0 0 .3 1.9l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-2.9 1.2v.1a2 2 0 1 1-4 0v-.2a1.7 1.7 0 0 0-3-1.1l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0-1.2-2.9H3a2 2 0 1 1 0-4h.2a1.7 1.7 0 0 0 1.1-3l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 2.9-1.2V3a2 2 0 1 1 4 0v.2a1.7 1.7 0 0 0 3 1.1l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0 1.2 2.9H21a2 2 0 1 1 0 4h-.2a1.7 1.7 0 0 0-1.5 1z" strokeWidth="1.6" fill="none" strokeLinecap="round" strokeLinejoin="round" />
  ),
  plus: <path d="M12 5v14M5 12h14" strokeWidth="2.4" fill="none" strokeLinecap="round" />,
  // Board „TCM Web – neues Design“: Verein als zwei Personen, Plätze als
  // geteiltes Feld, Verwaltung als Regler, Eingang als Ablage, Geld als Euro.
  vereinNeu: (
    <path d="M6 8a3 3 0 1 0 6 0a3 3 0 1 0-6 0M3 20c0-3.3 2.7-6 6-6s6 2.7 6 6M15 14.5c3 0 6 1.8 6 5.5M14.5 9a2.5 2.5 0 1 0 5 0a2.5 2.5 0 1 0-5 0" strokeWidth="1.8" fill="none" strokeLinecap="round" strokeLinejoin="round" />
  ),
  platzNeu: (
    <path d="M6 3h12a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2zM4 12h16M12 3v18" strokeWidth="1.8" fill="none" strokeLinecap="round" strokeLinejoin="round" />
  ),
  homeNeu: (
    <path d="M3 11l9-7 9 7v9a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z" strokeWidth="1.8" fill="none" strokeLinecap="round" strokeLinejoin="round" />
  ),
  kontoNeu: (
    <path d="M8 8a4 4 0 1 0 8 0a4 4 0 1 0-8 0M4 21c0-4.4 3.6-8 8-8s8 3.6 8 8" strokeWidth="1.8" fill="none" strokeLinecap="round" strokeLinejoin="round" />
  ),
  regler: (
    <path d="M4 6h16M4 12h16M4 18h16M8 4v4M16 10v4M10 16v4" strokeWidth="1.8" fill="none" strokeLinecap="round" strokeLinejoin="round" />
  ),
  eingang: (
    <path d="M4 13l2.5-8h11L20 13M4 13v6h16v-6M4 13h5l1 2h4l1-2h5" strokeWidth="1.8" fill="none" strokeLinecap="round" strokeLinejoin="round" />
  ),
  kalender: (
    <path d="M5 5h14a1 1 0 0 1 1 1v14a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1zM4 10h16M8 3v4M16 3v4" strokeWidth="1.8" fill="none" strokeLinecap="round" strokeLinejoin="round" />
  ),
  euro: (
    <path d="M17 6.5A7 7 0 1 0 17 17.5M4 10h9M4 14h9" strokeWidth="1.8" fill="none" strokeLinecap="round" strokeLinejoin="round" />
  ),
} as const;

export function Symbol({ name }: { name: keyof typeof SYMBOLE }) {
  return (
    <svg viewBox="0 0 24 24" stroke="currentColor" aria-hidden="true" focusable="false">
      {SYMBOLE[name]}
    </svg>
  );
}

/**
 * Aktiv ist auch, wer auf einer Unterseite steht. Die Übersicht der
 * Verwaltung ist der Sonderfall: sie ist Präfix aller Bereiche und darf nur
 * bei genauer Übereinstimmung gewinnen - sonst leuchteten zwei Einträge.
 */
function istAktiv(pfad: string, e: NavEintrag): boolean {
  if (e.href === "/admin" && !e.bereich) return pfad === "/admin";
  if (e.auch?.some((a) => pfad === a || pfad.startsWith(a + "/"))) return true;
  return pfad === e.href || pfad.startsWith(e.href + "/");
}

/**
 * Ein Unterpunkt ist aktiv, wenn Pfad und alle seine Parameter passen. Unter
 * mehreren Treffern gewinnt der genaueste (mit den meisten Parametern).
 */
function aktiverUnterpunkt(pfad: string, suche: URLSearchParams, unter: Unterpunkt[]): string | null {
  let bester: { href: string; gewicht: number } | null = null;
  for (const u of unter) {
    const [p = "", q = ""] = u.href.split("?");
    const params = new URLSearchParams(q);
    const pfadPasst = pfad === p || (p !== "/admin/finanzen" && pfad.startsWith(p + "/"));
    if (!pfadPasst) continue;
    if ([...params].some(([k, v]) => suche.get(k) !== v)) continue;
    const gewicht = p.length * 10 + [...params].length;
    if (!bester || gewicht > bester.gewicht) bester = { href: u.href, gewicht };
  }
  return bester?.href ?? null;
}

function Eintraege({ eintraege, kurz, vorKonto }: { eintraege: NavEintrag[]; kurz?: boolean; vorKonto?: ReactNode }) {
  const pfad = usePathname();
  return eintraege.map((e) => (
    <Fragment key={e.href}>
      {e.href === "/konto" && vorKonto}
      <Link href={e.href} aria-current={istAktiv(pfad, e) ? "page" : undefined}>
        <Symbol name={e.symbol} />
        {kurz ? e.kurz : e.label}
        {!kurz && e.zahl ? (
          <span className="menue-zahl" aria-label={`${e.zahl} offen`}>{e.zahl}</span>
        ) : null}
      </Link>
    </Fragment>
  ));
}

export function Seitenmenue({
  eintraege, verwaltung, verwaltungHref, nutzer, umschalter,
}: {
  eintraege: NavEintrag[];
  verwaltung: NavEintrag[];
  /** Ziel des einen Eintrags „Verwaltung“ im Hauptmenü, null ohne Rechte */
  verwaltungHref: string | null;
  nutzer: Nutzer;
  /** Der Umschalter über dem Eintrag „Konto“, nur mit mehr als einer Person */
  umschalter?: ReactNode;
}) {
  const pfad = usePathname();
  const suche = useSearchParams();
  // Board Verwaltung: in der Verwaltung hat die Seitenleiste nur ihre
  // Bereiche, oben der Weg zurück in die App und die Suche, unten
  // Einstellungen und wer angemeldet ist.
  if (verwaltung.length > 0 && (pfad === "/admin" || pfad.startsWith("/admin/"))) {
    const haupt = verwaltung.filter((e) => e.href !== "/admin/einstellungen");
    const einstellungen = verwaltung.find((e) => e.href === "/admin/einstellungen");
    return (
      <>
        <Link href="/" className="zur-app">
          <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
            <path d="M15 6l-6 6 6 6" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" />
          </svg>
          Zur App
        </Link>
        <p className="marke-neu marke-logo verwaltung-titel">
          <Image src={logo} alt="TC Muckensturm" width={92} priority className="logo-hell" />
          <Image src={logoWeiss} alt="TC Muckensturm" width={92} priority className="logo-dunkel" />
          <span className="marke-bereich">Verwaltung</span>
        </p>
        {haupt.length > 1 && <VerwaltungSuche eintraege={verwaltung} />}
        <nav className="menue verwaltung-menue" aria-label="Verwaltungsmenü">
          {haupt.map((e) => {
            const aktiv = istAktiv(pfad, e);
            const aktivUnter = aktiv && e.unter ? aktiverUnterpunkt(pfad, suche, e.unter) : null;
            return (
              <div key={e.href} className="menue-gruppe">
                <Link href={e.href} aria-current={aktiv && !aktivUnter ? "page" : undefined} className={aktiv ? "im-bereich" : undefined}>
                  <Symbol name={e.symbol} />
                  <span className="text">{e.label}</span>
                  {e.zahl ? <span className="menue-zahl" aria-label={`${e.zahl} offen`}>{e.zahl}</span> : null}
                </Link>
                {aktiv && e.unter && e.unter.length > 0 && (
                  <div className="menue-unter">
                    {e.unter.map((u) => (
                      <Link key={u.href} href={u.href} aria-current={aktivUnter === u.href ? "page" : undefined}>
                        <span className="text">{u.label}</span>
                        {u.zahl ? <span className="menue-zahl" aria-label={`${u.zahl} offen`}>{u.zahl}</span> : null}
                      </Link>
                    ))}
                  </div>
                )}
              </div>
            );
          })}
        </nav>
        <span className="menue-luecke" aria-hidden="true" />
        {einstellungen && (
          <nav className="menue verwaltung-fuss" aria-label="Einstellungen">
            <Link href={einstellungen.href} aria-current={istAktiv(pfad, einstellungen) ? "page" : undefined}>
              <Symbol name="einstellung" />
              <span className="text">Einstellungen</span>
            </Link>
          </nav>
        )}
        <div className="nutzer-zeile">
          <span className="avatar" aria-hidden="true">{nutzer.initialen}</span>
          <span className="wer">
            <b>{nutzer.name}</b>
            <span>{nutzer.rolle}</span>
          </span>
        </div>
      </>
    );
  }
  const haupt: NavEintrag[] = verwaltungHref
    ? [...eintraege, { href: verwaltungHref, label: "Verwaltung", kurz: "Verwaltung", symbol: "regler", bereich: true }]
    : eintraege;
  return (
    <>
      <Link href="/" className="marke-neu marke-logo" aria-label="TC Muckensturm, zur Startseite">
        {/* Das Vereinslogo statt „TC“ und Name; im Dunkeln die weiße Fassung. */}
        <Image src={logo} alt="" width={112} priority className="logo-hell" />
        <Image src={logoWeiss} alt="" width={112} priority className="logo-dunkel" />
      </Link>
      <nav className="menue" aria-label="Hauptmenü">
        <Eintraege eintraege={haupt} vorKonto={umschalter} />
      </nav>
    </>
  );
}

/**
 * Schwebende Leiste unter 768 px. Die Haupteintraege wie in der App, mit
 * Rechten dazu der Tab "Verwaltung". Ohne runden Buchen-Knopf (U43). Der
 * Umschalter steht am Telefon oben auf der Seite "Konto".
 */
export function Fussmenue({ eintraege }: { eintraege: NavEintrag[] }) {
  return (
    <nav className="schwebeleiste" aria-label="Hauptmenü">
      <Eintraege eintraege={eintraege} kurz />
    </nav>
  );
}
