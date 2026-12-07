"use client";

import { useEffect, useId, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import type { NavEintrag } from "@/components/Navigation";

/**
 * „Suchen oder springen“ oben in der Seitenleiste der Verwaltung (Board
 * Verwaltung). Passt die Eingabe auf einen Bereich, springt Enter dorthin,
 * sonst sucht es unter den Mitgliedern. ⌘K oder Strg+K setzt den Fokus.
 */
export function VerwaltungSuche({ eintraege }: { eintraege: NavEintrag[] }) {
  const router = useRouter();
  const feld = useRef<HTMLInputElement>(null);
  const [text, setText] = useState("");
  // Treffer nur, solange man im Feld ist: Klick daneben oder Escape blendet sie aus.
  const [offen, setOffen] = useState(false);
  const liste = useId();

  useEffect(() => {
    function taste(e: KeyboardEvent) {
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "k") {
        e.preventDefault();
        feld.current?.focus();
        feld.current?.select();
      }
    }
    window.addEventListener("keydown", taste);
    return () => window.removeEventListener("keydown", taste);
  }, []);

  const ziele = eintraege.flatMap((e) => [
    { href: e.href, label: e.label },
    ...(e.unter ?? []).filter((u) => u.label !== e.label).map((u) => ({ href: u.href, label: u.label })),
  ]);
  const t = text.trim().toLowerCase();
  const treffer = t && offen ? ziele.filter((z) => z.label.toLowerCase().includes(t)).slice(0, 6) : [];

  return (
    <form
      className="verwaltung-suche"
      role="search"
      onBlur={(e) => {
        if (!e.currentTarget.contains(e.relatedTarget as Node | null)) setOffen(false);
      }}
      onKeyDown={(e) => {
        if (e.key === "Escape" && offen) { e.preventDefault(); setOffen(false); }
      }}
      onSubmit={(e) => {
        e.preventDefault();
        if (!t) return;
        const ziel = treffer[0]?.href ?? `/admin/mitglieder?q=${encodeURIComponent(text.trim())}`;
        setText("");
        feld.current?.blur();
        router.push(ziel);
      }}
    >
      <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
        <path d="M11 4a7 7 0 1 0 0 14a7 7 0 1 0 0-14M20 20l-4-4" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" />
      </svg>
      <input
        ref={feld}
        type="search"
        value={text}
        onChange={(e) => { setText(e.target.value); setOffen(true); }}
        onFocus={() => setOffen(true)}
        onClick={() => setOffen(true)}
        placeholder="Suchen oder springen"
        aria-label="Suchen oder springen"
        aria-controls={treffer.length ? liste : undefined}
      />
      <kbd aria-hidden="true">⌘K</kbd>
      {treffer.length > 0 && (
        <ul id={liste} className="verwaltung-suche-treffer">
          {treffer.map((z) => (
            <li key={z.href}>
              <button type="button" onMouseDown={(e) => { e.preventDefault(); setText(""); router.push(z.href); }}>
                {z.label}
              </button>
            </li>
          ))}
          <li>
            <button
              type="button"
              onMouseDown={(e) => { e.preventDefault(); const q = text.trim(); setText(""); router.push(`/admin/mitglieder?q=${encodeURIComponent(q)}`); }}
            >
              Mitglieder: „{text.trim()}“
            </button>
          </li>
        </ul>
      )}
    </form>
  );
}
