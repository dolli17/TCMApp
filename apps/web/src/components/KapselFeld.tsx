"use client";

import { useEffect, useRef, useState, type ChangeEvent, type InputHTMLAttributes, type MouseEvent, type Ref } from "react";

type Art = "date" | "time" | "datetime-local" | "month";

type Props = Omit<InputHTMLAttributes<HTMLInputElement>, "type"> & { type: Art; ref?: Ref<HTMLInputElement> };

const MONATE = [
  "Januar", "Februar", "März", "April", "Mai", "Juni",
  "Juli", "August", "September", "Oktober", "November", "Dezember",
];

const LEER: Record<Art, string> = {
  date: "Datum wählen",
  time: "Uhrzeit wählen",
  "datetime-local": "Datum wählen",
  month: "Monat wählen",
};

/**
 * Wert eines Datums- oder Zeitfelds in deutscher Schreibweise
 * („18.11.2026“, „18:30“, „18.11.2026, 18:30“, „November 2026“).
 * Leer oder unlesbar: null.
 */
export function deutscherWert(art: Art, wert: string): string | null {
  if (!wert) return null;
  const datum = (d: string) => {
    const t = /^(\d{4})-(\d{2})-(\d{2})$/.exec(d);
    return t ? `${t[3]}.${t[2]}.${t[1]}` : null;
  };
  const zeit = (z: string) => (/^\d{2}:\d{2}/.test(z) ? z.slice(0, 5) : null);
  switch (art) {
    case "date":
      return datum(wert);
    case "time":
      return zeit(wert);
    case "datetime-local": {
      const [d, z] = wert.split("T");
      const dd = datum(d ?? "");
      const zz = zeit(z ?? "");
      return dd && zz ? `${dd}, ${zz}` : dd;
    }
    case "month": {
      const t = /^(\d{4})-(\d{2})$/.exec(wert);
      const name = t ? MONATE[Number(t[2]) - 1] : undefined;
      return t && name ? `${name} ${t[1]}` : null;
    }
  }
}

/**
 * Datum und Uhrzeit wie der kompakte DatePicker in iOS: eine graue Kapsel mit
 * dem Wert in deutscher Schreibweise (docs/design/ios-stil.md, Abschnitt 2).
 *
 * Darunter liegt das native Feld, unsichtbar über der ganzen Kapsel. Es nimmt
 * Klick, Tastatur und Formularwert entgegen; der Browser zeigt sein Feld je
 * nach Spracheinstellung sonst als „mm/dd/yyyy“. Ein Klick öffnet den
 * Kalender bzw. die Uhrzeit (showPicker), wo der Browser das kann.
 *
 * Gesteuert (value) und ungesteuert (defaultValue) gehen beide; die Props
 * gehen unverändert an das native Feld, auch className und name.
 */
export function KapselFeld({ type, value, defaultValue, onChange, onClick, ref, ...rest }: Props) {
  const gesteuert = value !== undefined;
  const [eigen, setEigen] = useState(defaultValue === undefined ? "" : String(defaultValue));
  const wert = gesteuert ? String(value ?? "") : eigen;
  const text = deutscherWert(type, wert);
  const feld = useRef<HTMLInputElement | null>(null);

  // Ungesteuert ändert sich das native Feld auch ohne change-Ereignis: React
  // setzt ein Formular mit action nach dem Absenden zurück, und bei einer
  // Navigation auf dieselbe Seite („Zurücksetzen“ im Protokoll) ändert sich
  // nur defaultValue. Die Kapsel liest den Wert dann neu aus dem Feld.
  useEffect(() => {
    const f = feld.current;
    if (gesteuert || !f) return;
    setEigen(f.value);
    const formular = f.form;
    if (!formular) return;
    const zurueckgesetzt = () => setTimeout(() => setEigen(f.value), 0);
    formular.addEventListener("reset", zurueckgesetzt);
    return () => formular.removeEventListener("reset", zurueckgesetzt);
  }, [gesteuert, defaultValue]);

  function setzeRef(el: HTMLInputElement | null) {
    feld.current = el;
    if (typeof ref === "function") ref(el);
    else if (ref) (ref as { current: HTMLInputElement | null }).current = el;
  }

  function geaendert(e: ChangeEvent<HTMLInputElement>) {
    if (!gesteuert) setEigen(e.target.value);
    onChange?.(e);
  }

  function geklickt(e: MouseEvent<HTMLInputElement>) {
    onClick?.(e);
    if (e.defaultPrevented || e.currentTarget.disabled || e.currentTarget.readOnly) return;
    try {
      e.currentTarget.showPicker?.();
    } catch {
      // Ohne Nutzergeste oder in alten Browsern: das Feld bleibt per Tastatur bedienbar.
    }
  }

  return (
    // Der Wert steht als data-wert und erscheint über CSS (::before), nicht als
    // Text im label: sonst hieße das Feld „Beginn18.12.2026“ statt „Beginn“,
    // und getByLabel(…, { exact: true }) fände es nicht mehr. Vorgelesen wird
    // der Wert des nativen Felds.
    <span className="kapsel-feld" data-wert={text ?? LEER[type]} data-leer={text ? undefined : ""}>
      <input
        {...rest}
        ref={setzeRef}
        type={type}
        {...(gesteuert ? { value } : { defaultValue })}
        onChange={geaendert}
        onClick={geklickt}
      />
    </span>
  );
}
