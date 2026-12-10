/**
 * Die freiwilligen Schritte des Onboardings, die erst nach dem Abschluss
 * kommen (Seite und Assistent).
 *
 * Liegt nicht in der Client-Komponente: Eine Server-Komponente bekommt aus
 * einem Modul mit "use client" nur Verweise auf Komponenten, keine Werte.
 */
export const NACH_ABSCHLUSS = ["einwilligungen", "tennis", "einstellungen"] as const;
