"use client";

import Link from "next/link";
import { useMemo, useRef, useState } from "react";

export interface MitgliedZeile {
  id: string;
  vorname: string;
  nachname: string;
  nummer: string | null;
  email: string | null;
  beitragsart: string | null;
  /** Beginn der laufenden oder letzten Mitgliedschaft (ISO), sonst null. */
  beginn: string | null;
  mandat: boolean;
  login: "aktiv" | "eingeladen" | "kein";
  loginText: string;
  offen: string | null;
  /** Stand (ausgetreten, gesperrt …) und Rollen - steht klein unter dem Namen */
  zusatz: string | null;
}

/** Ein Feld für die CSV: Anführungszeichen verdoppeln, Semikolon als Trenner (Excel in Deutsch). */
const feld = (s: string | null) => `"${(s ?? "").replaceAll('"', '""')}"`;

function csv(zeilen: MitgliedZeile[]): string {
  const kopf = ["Nr.", "Vorname", "Nachname", "E-Mail", "Beitragsart", "Eintritt", "Mandat", "Zugang", "Offen"];
  const daten = zeilen.map((z) => [
    z.nummer, z.vorname, z.nachname, z.email, z.beitragsart, z.beginn ? datum(z.beginn) : null,
    z.mandat ? "gültig" : "fehlt", z.loginText, z.offen,
  ].map(feld).join(";"));
  return `\uFEFF${[kopf.map(feld).join(";"), ...daten].join("\r\n")}`;
}

/** "2026-04-01" -> "01.04.2026" */
const datum = (iso: string) => iso.slice(0, 10).split("-").reverse().join(".");

function herunterladen(zeilen: MitgliedZeile[]) {
  const url = URL.createObjectURL(new Blob([csv(zeilen)], { type: "text/csv;charset=utf-8" }));
  const a = document.createElement("a");
  a.href = url;
  a.download = `mitglieder-${new Date().toISOString().slice(0, 10)}.csv`;
  a.click();
  URL.revokeObjectURL(url);
}

/** „Exportieren“ im Kopf: die ganze Ansicht als CSV. */
export function MitgliederExport({ zeilen }: { zeilen: MitgliedZeile[] }) {
  return (
    <button type="button" className="knopf leise" onClick={() => herunterladen(zeilen)}>
      <DownloadSymbol />
      Exportieren
    </button>
  );
}

/**
 * Die Mitgliedertabelle (Board VwMitglieder): Häkchen, Avatar, Name mit
 * Nummer, Beitragsart, Eintritt, Mandat, Zugang und offener Betrag. Wer
 * Häkchen setzt, bekommt unten die schwebende Leiste mit E-Mail und Export.
 */
export function MitgliederTabelle({ zeilen, sortLink, absteigend }: {
  zeilen: MitgliedZeile[];
  sortLink: string;
  absteigend: boolean;
}) {
  const alleFeld = useRef<HTMLInputElement>(null);
  const [wahl, setWahl] = useState<Set<string>>(new Set());
  const gewaehlt = useMemo(() => zeilen.filter((z) => wahl.has(z.id)), [zeilen, wahl]);
  const alle = zeilen.length > 0 && gewaehlt.length === zeilen.length;

  function umschalten(id: string) {
    setWahl((w) => {
      const n = new Set(w);
      if (n.has(id)) n.delete(id); else n.add(id);
      return n;
    });
  }

  const adressen = gewaehlt.map((z) => z.email).filter(Boolean).join(",");

  return (
    <>
      <div className="mitglieder-tabelle" role="region" aria-label="Mitgliedertabelle">
        <div className="tabellen-kopf">
          <span>
            <input
              type="checkbox"
              ref={(feld) => {
                alleFeld.current = feld;
                if (feld) feld.indeterminate = !alle && gewaehlt.length > 0;
              }}
              aria-label={`Alle ${zeilen.length} auf dieser Seite auswählen`}
              checked={alle}
              onChange={() => setWahl(alle ? new Set() : new Set(zeilen.map((z) => z.id)))}
            />
          </span>
          <Link href={sortLink} aria-label={`Mitglied, nach Nachname ${absteigend ? "absteigend" : "aufsteigend"} sortiert. ${absteigend ? "Aufsteigend" : "Absteigend"} sortieren`}>
            Mitglied <span aria-hidden="true">{absteigend ? "↓" : "↑"}</span>
          </Link>
          <span>Beitragsart</span>
          <span>Eintritt</span>
          <span>Mandat</span>
          <span>Zugang</span>
          <span className="rechts">Offen</span>
        </div>
        <ul className="liste-gruppe" aria-label="Mitglieder">
          {zeilen.map((z) => (
            <li key={z.id} className={wahl.has(z.id) ? "gewaehlt" : undefined}>
              <span className="wahl">
                <input
                  type="checkbox"
                  checked={wahl.has(z.id)}
                  onChange={() => umschalten(z.id)}
                  aria-label={`${z.vorname} ${z.nachname} auswählen`}
                />
              </span>
              <Link href={`/admin/mitglieder/${z.id}`} className="person">
                <span className="avatar" aria-hidden="true">{`${z.vorname.charAt(0)}${z.nachname.charAt(0)}`.toUpperCase()}</span>
                <span className="wer">
                  <b className="titel">{z.vorname} {z.nachname}</b>
                  <small>
                    {z.nummer ? `Nr. ${z.nummer}` : "ohne Nummer"}
                    {z.zusatz ? ` · ${z.zusatz}` : ""}
                    {z.email && <span className="sr-only"> · {z.email}</span>}
                  </small>
                </span>
              </Link>
              <span className="spalte">{z.beitragsart ?? "–"}</span>
              <span className="spalte tnum">{z.beginn ? datum(z.beginn) : "–"}</span>
              <span className="spalte">
                <span className={`mandat-marke ${z.mandat ? "gueltig" : "fehlt"}`}>{z.mandat ? "gültig" : "fehlt"}</span>
              </span>
              <span className={`spalte login-${z.login}`}>{z.loginText}</span>
              <span className="spalte rechts tnum">{z.offen ?? "–"}</span>
            </li>
          ))}
        </ul>
      </div>

      {gewaehlt.length > 0 && (
        <div className="sammel-leiste" role="region" aria-label="Auswahl">
          <b role="status" aria-atomic="true">
            {gewaehlt.length} {gewaehlt.length === 1 ? "Mitglied" : "Mitglieder"}
            {alle ? " auf dieser Seite" : " gewählt"}
          </b>
          <a className="knopf leise klein" href={adressen ? `mailto:?bcc=${encodeURIComponent(adressen)}` : undefined} aria-disabled={!adressen || undefined}>
            <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M4 6h16v12H4zM4 7l8 6 8-6" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinejoin="round" /></svg>
            E-Mail
          </a>
          <button type="button" className="knopf leise klein" onClick={() => herunterladen(gewaehlt)}>
            <DownloadSymbol />
            Exportieren
          </button>
          <button type="button" className="textknopf" onClick={() => { setWahl(new Set()); alleFeld.current?.focus(); }}>Auswahl aufheben</button>
        </div>
      )}
    </>
  );
}

function DownloadSymbol() {
  return (
    <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path d="M12 4v11M7.5 10.5 12 15l4.5-4.5M5 20h14" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  );
}
