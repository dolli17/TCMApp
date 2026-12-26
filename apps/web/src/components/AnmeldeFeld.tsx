"use client";

import { useId, useState } from "react";

/** Die Browserprüfung liefert den Grund, der Hinweis bleibt am ersten fehlerhaften Feld. */
export function useAnmeldePruefung() {
  const id = useId();
  const [fehler, setFehler] = useState<{ feld: string; text: string } | null>(null);

  function grund(feld: HTMLInputElement) {
    if (feld.validity.valid) return null;
    const text = feld.dataset.feld === "passwort"
      ? "Bitte gib dein Passwort ein."
      : feld.validity.valueMissing
        ? "Bitte gib deine E-Mail-Adresse ein."
        : "Bitte gib eine gültige E-Mail-Adresse ein.";
    return { feld: feld.dataset.feld ?? "", text };
  }

  function pruefen(form: HTMLFormElement) {
    const feld = form.querySelector<HTMLInputElement>("input:invalid");
    setFehler(feld && grund(feld));
    feld?.focus();
    return !feld;
  }

  function eingabe(name: "email" | "passwort") {
    return {
      "data-feld": name,
      "aria-invalid": fehler?.feld === name || undefined,
      "aria-describedby": fehler?.feld === name ? id : undefined,
      // Der Grund bleibt stehen, bis die Eingabe stimmt.
      onInput: (e: React.FormEvent<HTMLInputElement>) => { if (fehler?.feld === name) setFehler(grund(e.currentTarget)); },
    };
  }

  return { pruefen, eingabe, hinweis: fehler && <AnmeldeHinweis id={id}>{fehler.text}</AnmeldeHinweis> };
}

/**
 * Eingabezeile der Anmeldeseiten (TCM-56, Vorlage AnmeldeFeld in
 * apps/ios/…/Anmeldung/AnmeldeSeite.swift)
 *
 * Steht in einer .anmelde-gruppe als eigener Kasten: die Beschriftung im
 * leeren Feld groß, sonst klein oben, darunter die Eingabe (wie die Felder
 * der übrigen Seiten im neuen Design, kasten-felder.css). Mit `passwort` verdeckt das Feld die Eingabe und trägt
 * rechts ein Auge zum Anzeigen.
 */
export function AnmeldeFeld({
  beschriftung,
  passwort = false,
  ...rest
}: {
  beschriftung: string;
  passwort?: boolean;
} & Omit<React.InputHTMLAttributes<HTMLInputElement>, "placeholder">) {
  const [sichtbar, setSichtbar] = useState(false);
  const typ = passwort ? (sichtbar ? "text" : "password") : rest.type;

  return (
    <div className="anmelde-zeile">
      <label>
        <span className="anmelde-etikett">{beschriftung}</span>
        <input placeholder=" " {...rest} type={typ} />
      </label>
      {passwort && <PasswortAuge sichtbar={sichtbar} umschalten={() => setSichtbar((s) => !s)} />}
    </div>
  );
}

/** Das Auge am Passwortfeld (U31). Die Beschriftung sagt, was ein Klick tut. */
export function PasswortAuge({ sichtbar, umschalten }: { sichtbar: boolean; umschalten: () => void }) {
  return (
    <button type="button" className="passwort-auge" aria-label="Passwort anzeigen" aria-pressed={sichtbar} onClick={umschalten}>
      <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
        <path d="M2 12s3.6-7 10-7 10 7 10 7-3.6 7-10 7S2 12 2 12Z" />
        <circle cx="12" cy="12" r="3" />
        {sichtbar && <path d="M3 3l18 18" />}
      </svg>
    </button>
  );
}

/** Hinweis als Zeile der Gruppe: Fehler rot mit Warnsymbol, Erfolg grün mit Haken (AnmeldeHinweis in iOS). */
export function AnmeldeHinweis({ id, ok = false, children }: { id?: string; ok?: boolean; children: React.ReactNode }) {
  return (
    <div id={id} className={`anmelde-hinweis ${ok ? "erfolg" : "fehler"}`} role={ok ? "status" : "alert"}>
      <svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
        {ok ? (
          <path d="M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20Zm4.7 7.7-5.5 5.6a1 1 0 0 1-1.4 0l-2.5-2.5a1 1 0 1 1 1.4-1.4l1.8 1.8 4.8-4.9a1 1 0 0 1 1.4 1.4Z" />
        ) : (
          <path d="M10.3 3.9 1.8 18.5A2 2 0 0 0 3.5 21.5h17a2 2 0 0 0 1.7-3L13.7 3.9a2 2 0 0 0-3.4 0ZM12 8.5a1 1 0 0 1 1 1V14a1 1 0 0 1-2 0V9.5a1 1 0 0 1 1-1Zm0 7.5a1.2 1.2 0 1 1 0 2.4 1.2 1.2 0 0 1 0-2.4Z" />
        )}
      </svg>
      <span>{children}</span>
    </div>
  );
}
