import { stundenText } from "@tcm/core";

/**
 * Kleine Lesehilfen für Konto und Arbeitsdienst, wie `KontoLogik` in iOS
 * (docs/design/ios-stil.md, Abschnitt 4; TCM-42). Keine Geschäftsregeln:
 * die stehen in der Datenbank.
 */

/** Der Stand des Arbeitsdienstes aus my_work_duty. */
export function dienstStand(d: { completed_hours: number | null; required_hours: number | null }) {
  const ist = Number(d.completed_hours ?? 0);
  const soll = Number(d.required_hours ?? 0);
  return {
    ist,
    soll,
    /** "5 / 8 h" bzw. "5 h" ohne Soll */
    wert: soll > 0 ? `${stundenText(ist)} / ${stundenText(soll)} h` : `${stundenText(ist)} h`,
    erledigt: soll > 0 && ist >= soll,
    text:
      soll === 0
        ? "Für dieses Jahr ist kein Arbeitsdienst vorgesehen."
        : ist >= soll
          ? "Erledigt – danke für deinen Einsatz."
          : "Fehlende Stunden werden zum Jahresende als Ausgleich berechnet.",
  };
}

/**
 * Offen ist, was noch eingezogen oder bezahlt werden muss. "returned" zählt
 * mit: eine zurückgebuchte Lastschrift ist Geld, das der Verein nicht
 * bekommen hat - die Forderung steht wieder offen.
 */
export function istOffen(f: { status: string }): boolean {
  return f.status === "open" || f.status === "notified" || f.status === "returned";
}

/** "1 Posten" / "3 Posten" */
export function postenText(n: number): string {
  return `${n} Posten`;
}
