import Link from "next/link";
import { headers } from "next/headers";
import { darfPlaetze, getCurrentMember, isAdmin } from "@/lib/supabase/server";
import { PFAD_KOPF } from "@/lib/pfad";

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
 * unverändert in den RPCs, die selbst `private.is_admin()` bzw.
 * `private.darf_plaetze()` prüfen – wer die Adresse einer Server Action
 * kennt, kommt an diesem Layout ohnehin vorbei.
 *
 * Navigation und Theme stehen nicht mehr hier (docs/design/clubhaus/
 * verwaltung, Regeln 1 und 2): die Seitenleiste bzw. der Tab „Verwaltung“ führt,
 * und es gilt das Theme, das das Mitglied gewählt hat.
 */
export default async function AdminLayout({ children }: { children: React.ReactNode }) {
  const angemeldet = await getCurrentMember();
  const rollen = angemeldet?.roles ?? [];
  const pfad = (await headers()).get(PFAD_KOPF) ?? "";
  const imPlatzBereich = pfad === PLATZ_BEREICH || pfad.startsWith(`${PLATZ_BEREICH}/`);

  if (angemeldet && (isAdmin(rollen) || (darfPlaetze(rollen) && imPlatzBereich))) {
    return (
      <>
        {/* Die Verwaltung ist für den Schreibtisch gebaut. Unter 1024 px steht
            statt ihrer ein Hinweis (die CSS entscheidet). Ausgenommen sind die
            Plätze: der Platzwart sperrt vor Ort am Handy. Nur Darstellung - die
            Rechte prüfen weiter die RPCs. */}
        {!imPlatzBereich && (
          <section className="verwaltung-handy" aria-labelledby="h-verwaltung-handy">
            <h1 id="h-verwaltung-handy">Verwaltung</h1>
            <p>Die Verwaltung ist für größere Bildschirme gebaut. Öffne sie am Computer oder am Tablet im Querformat.</p>
            <p>Plätze sperren und die Belegung ansehen geht auch hier.</p>
            <span className="knopfreihe">
              <Link href={PLATZ_BEREICH} className="knopf haupt">Zu den Plätzen</Link>
              <Link href="/" className="knopf leise">Zur App</Link>
            </span>
          </section>
        )}
        <div className={`verwaltung-rahmen neu${imPlatzBereich ? " ueberall" : ""}`}>{children}</div>
      </>
    );
  }

  return <div className="hinweis fehler">Dieser Bereich der Verwaltung ist dem Vorstand und den App Admins vorbehalten.</div>;
}
