import {
  eventDatumKachel, eventKartenZeit, eventMonatsGruppen, translateDbError, type MitgliedEvent,
} from "@tcm/core";
import Link from "next/link";
import { createServerSupabase } from "@/lib/supabase/server";
import { vereinPerson } from "@/app/verein/mitglied";
import { FuerZeile, fuerParameter } from "@/components/FuerZeile";
import { EventZeile } from "@/components/EventZeile";
import { Gruppe, GruppenZeile } from "@/components/Gruppe";
import { VereinSegmente } from "@/components/VereinSegmente";
import { Fehlerzustand } from "@/components/Fehlerzustand";

export const dynamic = "force-dynamic";

const DATUM = new Intl.DateTimeFormat("de-DE", { dateStyle: "long", timeZone: "Europe/Berlin" });

/**
 * Veranstaltungen für Mitglieder (docs/design/ios-stil.md, Abschnitt 4)
 *
 * Kommendes in Gruppen je Monat, darunter die Zeile „Vergangene
 * Veranstaltungen“ (?vergangen=1). Arbeitsdienste stehen nur im eigenen Reiter
 * (/verein/arbeitsdienst), weder in der Liste noch bei den Anmeldungen, wie in
 * iOS und Android. Entwürfe liefert
 * veranstaltungen_fuer_mich gar nicht erst. Gelesen für die Person unter „Für“
 * (?fuer=, vorgewählt man selbst).
 */
export default async function VeranstaltungenSeite({
  searchParams,
}: {
  searchParams: Promise<{ vergangen?: string; fuer?: string }>;
}) {
  const parameter = await searchParams;
  const vergangen = parameter.vergangen === "1";
  const wahl = await vereinPerson(parameter.fuer);
  const supabase = wahl?.supabase ?? (await createServerSupabase());
  const frage = wahl ? fuerParameter(wahl.personen, wahl.person.id) : "";
  const andere = wahl?.andere ?? null;
  const { data, error } = await supabase.rpc("veranstaltungen_fuer_mich");
  const jetzt = new Date();
  // Arbeitsdienste haben ihren eigenen Reiter.
  const liste: MitgliedEvent[] = (data ?? []).filter((e) => e.art !== "arbeitseinsatz");
  const aktive = liste.filter((e) => e.stand !== "abgesagt");
  const kommende = eventMonatsGruppen(aktive, jetzt);
  const gruppen = vergangen ? eventMonatsGruppen(aktive, jetzt, true) : kommende;
  const abgesagt = eventMonatsGruppen(liste.filter((e) => e.stand === "abgesagt"), jetzt, vergangen);
  const meine = kommende.flatMap((g) => g.events).filter((e) => e.mein_stand === "angemeldet");
  const kopf = andere ? `Anmeldungen von ${andere}` : "Deine Anmeldungen";
  const anmeldungen = (
    <ul className="meine-anmeldungen">
      {meine.map((e) => {
        const k = eventDatumKachel(e.beginn);
        return (
          <li key={e.id}>
            <Link href={`/verein/veranstaltungen/${e.id}${frage ? `?${frage}` : ""}`}>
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

      {wahl && (
        <FuerZeile personen={wahl.personen} aktiv={wahl.person.id} pfad={vergangen ? "/verein/veranstaltungen?vergangen=1" : "/verein/veranstaltungen"} />
      )}

      <div className="verein-spalten">
      <div className="verein-haupt">
      {!error && !vergangen && meine.length > 0 && (
        <details className="anmeldungen-kurz nur-einspaltig">
          <summary>{kopf} ({meine.length})</summary>
          {anmeldungen}
        </details>
      )}
      <nav className="segtoggle plan-segmente zeitraum-segmente nur-rechner" aria-label="Zeitraum wählen">
        <Link href={`/verein/veranstaltungen${frage ? `?${frage}` : ""}`} aria-current={vergangen ? undefined : "page"}>Kommende</Link>
        <Link href={`/verein/veranstaltungen?vergangen=1${frage ? `&${frage}` : ""}`} aria-current={vergangen ? "page" : undefined}>Vergangene</Link>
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
              <li key={e.id}><EventZeile e={e} jetzt={jetzt} frage={frage} /></li>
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
            <li key={e.id}><EventZeile e={e} jetzt={jetzt} frage={frage} /></li>
          ))}
        </Gruppe>
      ))}

      <div className="nur-einspaltig">
      <Gruppe als="nav" label="Zeitraum">
        <GruppenZeile
          href={vergangen ? `/verein/veranstaltungen${frage ? `?${frage}` : ""}` : `/verein/veranstaltungen?vergangen=1${frage ? `&${frage}` : ""}`}
          titel={<span className="link-text">{vergangen ? "Kommende Veranstaltungen" : "Vergangene Veranstaltungen"}</span>}
        />
      </Gruppe>
      </div>
      </div>

      {!error && (
        <aside className="verein-seite" aria-labelledby="h-meine">
          <section className="seiten-karte">
            <h2 id="h-meine">{kopf}</h2>
            {meine.length === 0 ? (
              <p className="leer-klein">{andere ? `${andere} ist für nichts angemeldet.` : "Du bist für nichts angemeldet."}</p>
            ) : (
              anmeldungen
            )}
          </section>
          <ul className="va-legende" aria-label="Legende">
            <li className="gelb">{andere ? `${andere} ist angemeldet` : "Du bist angemeldet"}</li>
          </ul>
        </aside>
      )}
      </div>
    </div>
  );
}
