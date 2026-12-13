/**
 * "Nachname, Vorname" -> "Vorname Nachname" (Liste des Arbeitsdienstes).
 *
 * Liegt nicht in der Client-Komponente: Eine Server-Komponente bekommt aus
 * einem Modul mit "use client" nur Verweise auf Komponenten, keine Werte.
 */
export function dienstName(name: string): string {
  const [nach, vor] = name.split(",").map((x) => x.trim());
  return vor ? `${vor} ${nach}` : name;
}
