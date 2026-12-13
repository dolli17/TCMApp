/** Links im Konto: "/konto/daten" wird für ein Kind zu "/konto/familie/<id>/daten" (Konto „Familie“). */
export function kontoLink(basis: string, pfad: string): string {
  return basis + pfad.slice("/konto".length);
}
