import { ROLLEN } from "@tcm/core";
import { VerwaltungsKopf } from "@/components/VerwaltungsKopf";
import { Gruppenkopf, Listenzeile } from "@/components/Listenzeile";

/**
 * Rollen und Rechte (TCM-72): was jede Rolle darf, aus ROLLEN in @tcm/core.
 * Nur Erklärung. Vergeben wird eine Rolle beim Mitglied; was sie darf,
 * entscheidet die Datenbank.
 */
export default function RollenSeite() {
  return (
    <div className="verwaltung">
      <VerwaltungsKopf
        titel="Rollen und Rechte"
        zurueck={{ href: "/admin/einstellungen", text: "Einstellungen" }}
        unterzeile="Eine Rolle vergibt man beim Mitglied. Wer keine hat, ist Mitglied."
      />

      <section className="liste-abschnitt" aria-labelledby="h-rollen">
        <Gruppenkopf titel="Rollen" id="h-rollen" />
        <ul className="liste-gruppe" aria-label="Rollen">
          {ROLLEN.map((r) => (
            <li key={r.rolle}>
              <Listenzeile titel={r.label} kontext={r.beschreibung} />
            </li>
          ))}
          <li>
            <Listenzeile titel="Mitglied" kontext="Ohne besondere Rolle: bucht Plätze, sieht den Verein und das eigene Konto." />
          </li>
        </ul>
      </section>

      <section className="liste-abschnitt" aria-labelledby="h-vergeben">
        <Gruppenkopf titel="Vergeben" id="h-vergeben" />
        <ul className="liste-gruppe" aria-label="Vergeben">
          <li>
            <Listenzeile href="/admin/mitglieder" titel="Zur Mitgliederliste" kontext="Mitglied öffnen, dort die Rolle setzen" />
          </li>
        </ul>
      </section>
    </div>
  );
}
