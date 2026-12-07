import Link from "next/link";
import { mannschaftEintragSichtbar, meineMannschaftLesen } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";

export type KontoReiterName = "uebersicht" | "profil" | "abrechnung" | "mannschaft";

const UNTERZEILE: Record<KontoReiterName, string> = {
  uebersicht: "Persönliches und Einstellungen",
  profil: "Meine Daten, Tennis, Bank und Einstellungen",
  abrechnung: "Was offen ist und was schon bezahlt wurde",
  mannschaft: "Kader, Einladungen und Telefonnummern",
};

/**
 * Kopf des Kontos am Rechner (Boards Konto): Titel, Satz je Reiter und rechts
 * der Schalter Übersicht · Profil · Abrechnung · Mannschaft. „Mannschaft“ nur
 * mit Mannschaft oder offener Einladung. Am Telefon bleibt der Kopf der
 * Unterseite mit „‹ Konto“ wie in iOS; dieser hier ist dort ausgeblendet.
 */
export async function KontoReiter({ aktiv }: { aktiv: KontoReiterName }) {
  const supabase = await createServerSupabase();
  const [mannschaftRes, einladungenRes] = await Promise.all([
    supabase.rpc("meine_mannschaft"),
    supabase.rpc("meine_mannschaft_einladungen"),
  ]);
  const mannschaft = mannschaftRes.error ? null : meineMannschaftLesen(mannschaftRes.data);
  const offen = einladungenRes.error ? 0 : (einladungenRes.data ?? []).length;
  const mitMannschaft = aktiv === "mannschaft" || mannschaftEintragSichtbar(mannschaft, offen);

  const reiter: { name: KontoReiterName; href: string; label: string }[] = [
    { name: "uebersicht", href: "/konto", label: "Übersicht" },
    { name: "profil", href: "/konto/daten", label: "Profil" },
    { name: "abrechnung", href: "/konto/abrechnung", label: "Abrechnung" },
    ...(mitMannschaft ? [{ name: "mannschaft" as const, href: "/konto/mannschaft", label: "Mannschaft" }] : []),
  ];

  return (
    <header className="plan-kopf plaetze-kopf konto-kopf konto-reiter-kopf">
      <div className="kopf-text">
        <p className="pagetitle" aria-hidden={aktiv !== "uebersicht" ? undefined : true}>Konto</p>
        <p className="unterzeile">{UNTERZEILE[aktiv]}</p>
      </div>
      <nav className="segtoggle plan-segmente konto-segmente" aria-label="Konto">
        {reiter.map((r) => (
          <Link key={r.name} href={r.href} aria-current={r.name === aktiv ? "page" : undefined}>{r.label}</Link>
        ))}
      </nav>
    </header>
  );
}

/** Links neben den Seiten unter „Profil“ (Board Konto Profil). */
export function ProfilNav({ aktiv }: { aktiv: string }) {
  const eintraege = [
    { href: "/konto/daten", label: "Meine Daten", d: "M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM4 21a8 8 0 0 1 16 0" },
    { href: "/konto/notfall", label: "Notfallkontakt", d: "M5 4h4l2 5-2.5 1.5a11 11 0 0 0 5 5L15 13l5 2v4a2 2 0 0 1-2 2A16 16 0 0 1 3 6a2 2 0 0 1 2-2" },
    { href: "/konto/tennis", label: "Tennis", d: "M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM6 5.5c3 3 3 10 0 13M18 5.5c-3 3-3 10 0 13" },
    { href: "/konto/bank", label: "Bankverbindung & Mandat", d: "M3 10h18M5 10v8M9.5 10v8M14.5 10v8M19 10v8M3 20h18M12 3l9 5H3z" },
    { href: "/konto/einwilligungen", label: "Einwilligungen", d: "M12 3l8 3v6c0 5-3.5 8-8 9-4.5-1-8-4-8-9V6zM9 12l2 2 4-4" },
    { href: "/konto/profil", label: "Einstellungen", d: "M12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM19.4 15a1.7 1.7 0 0 0 .3 1.9l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-2.9 1.2v.1a2 2 0 1 1-4 0v-.2a1.7 1.7 0 0 0-3-1.1l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0-1.2-2.9H3a2 2 0 1 1 0-4h.2a1.7 1.7 0 0 0 1.1-3l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 2.9-1.2V3a2 2 0 1 1 4 0v.2a1.7 1.7 0 0 0 3 1.1l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0 1.2 2.9H21a2 2 0 1 1 0 4h-.2a1.7 1.7 0 0 0-1.5 1z" },
  ];
  return (
    <nav className="profil-nav" aria-label="Profil">
      {eintraege.map((e) => (
        <Link key={e.href} href={e.href} aria-current={aktiv === e.href ? "page" : undefined}>
          <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d={e.d} fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round" /></svg>
          {e.label}
        </Link>
      ))}
      <Link href="/konto/loeschen" className="gefahr" aria-current={aktiv === "/konto/loeschen" ? "page" : undefined}>
        <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M14 4h5v16h-5M10 8l-4 4 4 4M6 12h10" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round" /></svg>
        Mitgliedschaft kündigen
      </Link>
    </nav>
  );
}
