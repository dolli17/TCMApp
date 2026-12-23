import {
  eventDatumKachel, eventKartenZeit, eventMonatsGruppen, translateDbError, type MitgliedEvent,
} from "@tcm/core";
import Link from "next/link";
import { createServerSupabase, ichHolen } from "@/lib/supabase/server";
import { EventZeile } from "@/components/EventZeile";
import { Gruppe, GruppenZeile } from "@/components/Gruppe";
import { VereinSegmente } from "@/components/VereinSegmente";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { Leerzustand } from "@/components/Leerzustand";

export const dynamic = "force-dynamic";

const DATUM = new Intl.DateTimeFormat("de-DE", { dateStyle: "long", timeZone: "Europe/Berlin" });

/**
 * Veranstaltungen für Mitglieder (docs/design/ios-stil.md, Abschnitt 4)
 *
 * Kommendes in Gruppen je Monat, darunter die Zeile „Vergangene
 * Veranstaltungen“ (?vergangen=1). Arbeitsdienste stehen nur im eigenen Reiter
 * (/verein/arbeitsdienst), weder in der Liste noch bei den Anmeldungen, wie in
 * iOS und Android. Entwürfe liefert
 * veranstaltungen_fuer_mich gar nicht erst.
 */
export default async function VeranstaltungenSeite({
  searchParams,
}: {
  searchParams: Promise<{ vergangen?: string }>;
}) {
  const vergangen = (await searchParams).vergangen === "1";

  // Veranstaltungen gibt es nur für Mitglieder. Nur Darstellung: die Datenbank
  // prüft es. Ohne Person ist ich() gescheitert, dann folgt unten der Ladefehler.
  const ich = (await ichHolen())?.ich;
  if (ich?.person && !ich.mitglied) {
    return (
      <div className="verein-veranstaltungen verein neu">
        <VereinSegmente aktiv="veranstaltungen" unter="Veranstaltungen" />
        <Leerzustand
          text="Veranstaltungen ansehen können nur Mitglieder."
          aktion={{ href: "/antrag", label: "Mitglied werden" }}
        />
      </div>
    );
  }
  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("veranstaltungen_fuer_mich");
  const jetzt = new Date();
  // Arbeitsdienste haben ihren eigenen Reiter.
  const liste: MitgliedEvent[] = (data ?? []).filter((e) => e.art !== "arbeitseinsatz");
  const aktive = liste.filter((e) => e.stand !== "abgesagt");
  const kommende = eventMonatsGruppen(aktive, jetzt);
  const gruppen = vergangen ? eventMonatsGruppen(aktive, jetzt, true) : kommende;
  const abgesagt = eventMonatsGruppen(liste.filter((e) => e.stand === "abgesagt"), jetzt, vergangen);
  const meine = kommende.flatMap((g) => g.events).filter((e) => e.mein_stand === "angemeldet");
  const anmeldungen = (
    <ul className="meine-anmeldungen">
      {meine.map((e) => {
        const k = eventDatumKachel(e.beginn);
        return (
          <li key={e.id}>
            <Link href={`/verein/veranstaltungen/${e.id}`}>
              <span className="sr-only">{DATUM.format(new Date(e.beginn))}</span>
              <span className="mini-kachel" aria-hidden="true"><small>{k.monat}</small><b>{k.tag}</b></span>
              <span className="titel"><b>{e.titel}</b><small>{eventKartenZeit(e)}</small></span>
            </Link>
          </li>
        );
      })}
    </ul>
  );

  return (
    <div className="verein-veranstaltungen verein neu">
      <VereinSegmente aktiv="veranstaltungen" unter={vergangen ? "Vergangene Veranstaltungen" : "Kommende Veranstaltungen"} />

      <div className="verein-spalten">
      <div className="verein-haupt">
      {!error && !vergangen && meine.length > 0 && (
        <details className="anmeldungen-kurz nur-einspaltig">
          <summary>Deine Anmeldungen ({meine.length})</summary>
          {anmeldungen}
        </details>
      )}
      <nav className="segtoggle plan-segmente zeitraum-segmente nur-rechner" aria-label="Zeitraum wählen">
        <Link href="/verein/veranstaltungen" aria-current={vergangen ? undefined : "page"}>Kommende</Link>
        <Link href="/verein/veranstaltungen?vergangen=1" aria-current={vergangen ? "page" : undefined}>Vergangene</Link>
      </nav>
      {error ? (
        <Fehlerzustand kompakt titel="Die Veranstaltungen ließen sich nicht laden." text={translateDbError(error)} />
      ) : gruppen.length === 0 && abgesagt.length === 0 ? (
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

      {!error && abgesagt.map((g, i) => (
        <Gruppe
          key={g.schluessel}
          kopf={`${vergangen && !gruppen.length && i === 0 ? "Vergangene Veranstaltungen · " : ""}Abgesagt · ${g.titel}`}
          id={`h-abgesagt-${g.schluessel}`}
        >
          {g.events.map((e) => (
            <li key={e.id}><EventZeile e={e} jetzt={jetzt} /></li>
          ))}
        </Gruppe>
      ))}

      <div className="nur-einspaltig">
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
              anmeldungen
            )}
          </section>
          <ul className="va-legende" aria-label="Legende">
            <li className="gelb">Du bist angemeldet</li>
          </ul>
        </aside>
      )}
      </div>
    </div>
  );
}
