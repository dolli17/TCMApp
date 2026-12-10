import {
  eventDatumKachel, eventKartenZeit, eventMonatsGruppen, eventVorbei, translateDbError, type MitgliedEvent,
} from "@tcm/core";
import Link from "next/link";
import { handelnAbgelehntBehandeln, supabaseFuerPerson } from "@/lib/person";
import { EventZeile } from "@/components/EventZeile";
import { Gruppe, GruppenZeile } from "@/components/Gruppe";
import { VereinSegmente } from "@/components/VereinSegmente";
import { Fehlerzustand } from "@/components/Fehlerzustand";

export const dynamic = "force-dynamic";

/**
 * Veranstaltungen für Mitglieder (docs/design/ios-stil.md, Abschnitt 4)
 *
 * Kommendes in Gruppen je Monat, darunter die Zeile „Vergangene
 * Veranstaltungen“ (?vergangen=1). Arbeitsdienste stehen wie im Board mit in
 * der Liste und zusätzlich im eigenen Reiter. Entwürfe liefert
 * veranstaltungen_fuer_mich gar nicht erst. Gelesen für die handelnde Person.
 */
export default async function VeranstaltungenSeite({
  searchParams,
}: {
  searchParams: Promise<{ vergangen?: string }>;
}) {
  const vergangen = (await searchParams).vergangen === "1";
  const supabase = await supabaseFuerPerson();
  const { data, error } = await supabase.rpc("veranstaltungen_fuer_mich");
  await handelnAbgelehntBehandeln(error);
  const jetzt = new Date();
  // Wie im Board stehen Arbeitsdienste mit in der Liste, rechts mit ihren Stunden.
  const liste: MitgliedEvent[] = data ?? [];
  const gruppen = eventMonatsGruppen(liste, jetzt, vergangen);
  // Seitenspalte am Rechner (Board Veranstaltungen): wofür ich angemeldet bin
  const meine = liste.filter((e) => e.mein_stand === "angemeldet" && e.stand !== "abgesagt" && !eventVorbei(e, jetzt));

  return (
    <div className="verein-veranstaltungen verein neu">
      <VereinSegmente aktiv="veranstaltungen" unter={vergangen ? "Vergangene Veranstaltungen" : "Kommende Veranstaltungen"} />

      <div className="verein-spalten">
      <div className="verein-haupt">
      <nav className="segtoggle plan-segmente zeitraum-segmente nur-rechner" aria-label="Zeitraum wählen">
        <Link href="/verein/veranstaltungen" aria-current={vergangen ? undefined : "page"}>Kommende</Link>
        <Link href="/verein/veranstaltungen?vergangen=1" aria-current={vergangen ? "page" : undefined}>Vergangene</Link>
      </nav>
      {error ? (
        <Fehlerzustand kompakt titel="Die Veranstaltungen ließen sich nicht laden." text={translateDbError(error)} />
      ) : gruppen.length === 0 ? (
        <Gruppe kopf={vergangen ? "Vergangene Veranstaltungen" : undefined} id="h-leer">
          <li className="gruppen-zeile leer-zeile">
            {vergangen ? "Noch keine vergangenen Veranstaltungen." : "Gerade ist nichts geplant."}
          </li>
        </Gruppe>
      ) : (
        gruppen.map((g, i) => (
          <Gruppe
            key={g.schluessel}
            kopf={vergangen && i === 0 ? `Vergangene Veranstaltungen · ${g.titel}` : g.titel}
            id={`h-${g.schluessel}`}
          >
            {g.events.map((e) => (
              <li key={e.id}><EventZeile e={e} jetzt={jetzt} /></li>
            ))}
          </Gruppe>
        ))
      )}

      <div className="nur-telefon">
      <Gruppe als="nav" label="Zeitraum">
        <GruppenZeile
          href={vergangen ? "/verein/veranstaltungen" : "/verein/veranstaltungen?vergangen=1"}
          titel={<span className="link-text">{vergangen ? "Kommende Veranstaltungen" : "Vergangene Veranstaltungen"}</span>}
        />
      </Gruppe>
      </div>
      </div>

      {!error && (
        <aside className="verein-seite" aria-labelledby="h-meine">
          <section className="seiten-karte">
            <h2 id="h-meine">Deine Anmeldungen</h2>
            {meine.length === 0 ? (
              <p className="leer-klein">Du bist für nichts angemeldet.</p>
            ) : (
              <ul className="meine-anmeldungen">
                {meine.map((e) => {
                  const k = eventDatumKachel(e.beginn);
                  return (
                    <li key={e.id}>
                      <Link href={`/verein/veranstaltungen/${e.id}`}>
                        <span className="mini-kachel" aria-hidden="true"><small>{k.monat}</small><b>{k.tag}</b></span>
                        <span className="titel"><b>{e.titel}</b><small>{eventKartenZeit(e)}</small></span>
                      </Link>
                    </li>
                  );
                })}
              </ul>
            )}
          </section>
          <ul className="va-legende" aria-label="Legende">
            <li className="gelb">Du bist angemeldet</li>
            <li className="blau">Arbeitsdienst, mit Stunden</li>
          </ul>
        </aside>
      )}
      </div>
    </div>
  );
}
