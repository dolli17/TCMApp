import Link from "next/link";
import { redirect } from "next/navigation";
import { headers } from "next/headers";
import { hatPlatzRechte } from "@tcm/core";
import { ichHolen } from "@/lib/supabase/server";
import { PFAD_KOPF } from "@/lib/pfad";
import { VerwaltungRahmen } from "@/components/VerwaltungRahmen";

/** Was der Platzwart unter /admin sehen darf: Plaetze & Serien. */
const PLATZ_BEREICH = "/admin/plaetze";

/**
 * Die Klammer um alles, was der Vorstand verwaltet: das Rollenschloss.
 *
 * Vorher prüfte jede Adminseite selbst, ob der Aufrufer Administrator ist –
 * und die nächste Seite hätte es vergessen können. Hier gilt es für alles
 * unter /admin, auch für Seiten, die es noch nicht gibt.
 *
 * Volle Rechte (Vorstand, App Admin) öffnen alles. Mit Platzrechten allein
 * (Platzwart) bleibt nur /admin/plaetze offen; welcher Pfad gerade
 * angefragt ist, setzt die Middleware als Kopfzeile (lib/pfad.ts).
 *
 * Das ist ausdrücklich nur die Oberfläche. Die eigentliche Absicherung liegt
 * in den RPCs, die selbst `private.hat_volle_rechte()` bzw. die Platzrechte
 * prüfen – wer die Adresse einer Server Action
 * kennt, kommt an diesem Layout ohnehin vorbei.
 *
 * Navigation und Theme stehen nicht mehr hier (docs/design/clubhaus/
 * verwaltung, Regeln 1 und 2): die Seitenleiste bzw. der Tab „Verwaltung“ führt,
 * und es gilt das Theme, das die Person gewählt hat.
 */
export default async function AdminLayout({ children }: { children: React.ReactNode }) {
  // Volle Rechte rechnet die Datenbank (ich().volle_rechte); hier wird nichts nachgebaut.
  const ich = (await ichHolen())?.ich ?? null;
  const pfad = (await headers()).get(PFAD_KOPF) ?? "";
  const imPlatzBereich = pfad === PLATZ_BEREICH || pfad.startsWith(`${PLATZ_BEREICH}/`);

  const platzwart = !!ich && !ich.volle_rechte && hatPlatzRechte(ich.rollen);
  if (platzwart && pfad === "/admin") redirect(PLATZ_BEREICH);

  const erlaubt = ich?.volle_rechte || (platzwart && imPlatzBereich);
  return (
    <VerwaltungRahmen platzBereich={PLATZ_BEREICH} platzwart={platzwart} gesperrt={!erlaubt}>
      {erlaubt ? children : (
        <>
          <h1 className="pagetitle">Verwaltung</h1>
          <div className="hinweis fehler">Dieser Bereich der Verwaltung ist dem Vorstand und den App Admins vorbehalten.</div>
          <Link className="knopf haupt" href="/">Zum Start</Link>
        </>
      )}
    </VerwaltungRahmen>
  );
}
