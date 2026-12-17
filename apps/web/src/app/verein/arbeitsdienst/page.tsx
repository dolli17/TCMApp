import Link from "next/link";
import {
  arbeitsdienstText, berlinDay, eventKartenZeit, eventMonatsGruppen, eventSchluss, eventSchlussVorbei, eventTagKurz,
  formatCents, stundenText, translateDbError, type ArbeitsdienstZeile, type ArbeitsstundenZeile, type MitgliedEvent,
} from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { vereinPerson } from "@/app/verein/mitglied";
import { FuerZeile, fuerParameter } from "@/components/FuerZeile";
import { DienstBalken } from "@/components/DienstBalken";
import { DatumsKachel } from "@/components/EventZeile";
import { VereinSegmente } from "@/components/VereinSegmente";
import { Fehlerzustand } from "@/components/Fehlerzustand";

export const dynamic = "force-dynamic";

/**
 * Arbeitsdienst, der dritte Reiter von „Verein“ (docs/design/ios-stil.md,
 * Abschnitt 4; Gegenstück zu `ArbeitsdienstAnsicht` in iOS)
 *
 * Oben der eigene Stand des Jahres mit Balken, darunter die kommenden
 * Einsätze - Veranstaltungen der Art „arbeitseinsatz“ mit den Stunden, die es
 * dafür gibt -, ganz unten, was schon gutgeschrieben ist. Ein Einsatz führt
 * ins Detail der Veranstaltung, dort meldet man sich an.
 *
 * Soll, Ist und Betrag rechnet die Datenbank (mein_arbeitsdienst), die Sätze
 * kommen aus arbeitsdienstText im Kern. Alles für die Person unter „Für“
 * (?fuer=, vorgewählt man selbst).
 * Jede Quelle lädt für sich: schlägt eine fehl, steht dort der Fehler.
 */
export default async function ArbeitsdienstSeite({ searchParams }: { searchParams: Promise<{ fuer?: string }> }) {
  const wahl = await vereinPerson((await searchParams).fuer);
  const supabase = wahl?.supabase ?? (await createServerSupabase());
  const frage = wahl ? fuerParameter(wahl.personen, wahl.person.id) : "";
  const anh = frage ? `?${frage}` : "";
  const andere = wahl?.andere ?? null;
  const standText = andere ? `Stand von ${andere}` : "Dein Stand";
  const jahr = Number(berlinDay(new Date()).slice(0, 4));

  const [standRes, eventsRes, eintraegeRes] = await Promise.all([
    supabase.rpc("mein_arbeitsdienst", { p_jahr: jahr }),
    supabase.rpc("veranstaltungen_fuer_mich"),
    supabase.rpc("meine_arbeitsstunden", { p_jahr: jahr }),
  ]);

  const jetzt = new Date();
  const dienst: ArbeitsdienstZeile | undefined = standRes.data?.[0];
  const stand = dienst ? arbeitsdienstText(dienst) : null;
  const erledigt = stand?.fall === "erfuellt" || (stand?.fall === "abgerechnet" && dienst?.fehlend === 0);
  const alle: MitgliedEvent[] = eventsRes.data ?? [];
  const einsaetze = alle.filter((e) => e.art === "arbeitseinsatz");
  // Wie im Board: kommende als Karten, vergangene als Liste darunter
  const kommende = eventMonatsGruppen(einsaetze, jetzt, false).flatMap((g) => g.events);
  const vergangene = eventMonatsGruppen(einsaetze, jetzt, true).flatMap((g) => g.events);
  const eintraege: ArbeitsstundenZeile[] = eintraegeRes.data ?? [];

  return (
    <div className="verein-arbeitsdienst verein neu">
      <VereinSegmente aktiv="arbeitsdienst" unter={`${standText} ${jahr}`} />
      {wahl && <FuerZeile personen={wahl.personen} aktiv={wahl.person.id} pfad="/verein/arbeitsdienst" />}

      <div className="ad-oben">
        {/* --- Dein Stand -------------------------------------------------- */}
        {standRes.error ? (
          <section className="ad-karte" aria-labelledby="h-stand">
            <h2 id="h-stand" className="ad-kicker">{standText}</h2>
            <Fehlerzustand kompakt titel="Der Arbeitsdienst ließ sich nicht laden." text={translateDbError(standRes.error)} />
          </section>
        ) : stand && dienst ? (
          <section className="ad-karte ad-stand" aria-labelledby="h-stand">
            <h2 id="h-stand" className="ad-kicker">{standText} {dienst.jahr}</h2>
            <p className="ad-zahl tnum">
              <b>{stundenText(dienst.ist)}</b>
              {dienst.soll > 0 && <span> / {stundenText(dienst.soll)} h</span>}
              {dienst.soll <= 0 && <span> h</span>}
              {erledigt && <span className="erledigt"><HakenKreis /> Erledigt</span>}
            </p>
            {dienst.soll > 0 && <DienstBalken ist={dienst.ist} soll={dienst.soll} />}
            {stand.fall === "fehlt" ? (
              <div className="ad-rest tnum">
                <strong>Noch {stundenText(dienst.fehlend)} h offen</strong>
                <span>Möglicher Ersatzbetrag <b>{formatCents(dienst.betrag_cent)}</b></span>
              </div>
            ) : (
              <p className="ad-text">
                {andere && stand.fall === "kein_soll"
                  ? `Für ${andere} ist ${dienst.jahr} kein Arbeitsdienst vorgesehen.`
                  : andere && stand.fall === "erfuellt"
                    ? `${andere} hat den Arbeitsdienst für ${dienst.jahr} erfüllt.`
                    : stand.satz}
              </p>
            )}
          </section>
        ) : null}

        {/* --- Geleistet --------------------------------------------------- */}
        <section className="ad-karte ad-geleistet" aria-labelledby="h-geleistet">
          <h2 id="h-geleistet">Geleistet {jahr}</h2>
          {eintraegeRes.error ? (
            <Fehlerzustand kompakt titel="Die Einsätze ließen sich nicht laden." text={translateDbError(eintraegeRes.error)} />
          ) : eintraege.length === 0 ? (
            <p className="ad-leer">Noch keine Stunden eingetragen.</p>
          ) : (
            <ul>
              {eintraege.map((e) => (
                <li key={e.id}>
                  <span className="titel">
                    <b>{e.beschreibung?.trim() || "Arbeitsdienst"}</b>
                    <small>{tagText(e.tag)}</small>
                  </span>
                  <span className="stunden tnum">{stundenText(e.stunden)} h</span>
                </li>
              ))}
            </ul>
          )}
        </section>
      </div>

      {/* --- Kommende Einsätze --------------------------------------------- */}
      <section className="ad-abschnitt" aria-labelledby="h-kommend">
        <h2 id="h-kommend">Kommende Einsätze</h2>
        {eventsRes.error ? (
          <Fehlerzustand kompakt titel="Die Einsätze ließen sich nicht laden." text={translateDbError(eventsRes.error)} />
        ) : kommende.length === 0 ? (
          <p className="ad-leer karte">Gerade ist kein Arbeitsdienst geplant.</p>
        ) : (
          <ul className="ad-einsaetze">
            {kommende.map((e) => {
              const angemeldet = e.stand !== "abgesagt" && e.mein_stand === "angemeldet";
              const zu = e.stand === "abgesagt" || eventSchlussVorbei(e, jetzt);
              return (
                <li key={e.id} className={angemeldet ? "deins" : undefined}>
                  <Link href={`/verein/veranstaltungen/${e.id}${anh}`} className="ad-einsatz-kopf">
                    <DatumsKachel beginn={e.beginn} />
                    <span className="titel"><b>{e.titel}</b><small>{eventKartenZeit(e)}</small></span>
                    {e.stunden ? <span className="stunden-marke">+{stundenText(e.stunden)} h</span> : null}
                  </Link>
                  <div className="ad-einsatz-fuss">
                    <small>
                      {e.personen} angemeldet
                      {e.mit_anmeldung ? ` · Anmeldeschluss ${eventTagKurz(eventSchluss(e))}` : ""}
                    </small>
                    {angemeldet ? (
                      <span className="dein-marker">Angemeldet</span>
                    ) : e.stand === "abgesagt" ? (
                      <span className="neben-marke rot">Abgesagt</span>
                    ) : e.mit_anmeldung && !zu ? (
                      <Link href={`/verein/veranstaltungen/${e.id}${anh}#anmeldung`} className="knopf haupt klein" aria-label={andere ? `${andere} für ${e.titel} anmelden` : `Für ${e.titel} anmelden`}>
                        Anmelden
                      </Link>
                    ) : null}
                  </div>
                </li>
              );
            })}
          </ul>
        )}
      </section>

      {/* --- Vergangene Einsätze ------------------------------------------- */}
      {vergangene.length > 0 && (
        <section className="ad-abschnitt" aria-labelledby="h-vergangen">
          <h2 id="h-vergangen">Vergangene Einsätze</h2>
          <ul className="ad-vergangen">
            {vergangene.map((e) => (
              <li key={e.id}>
                <Link href={`/verein/veranstaltungen/${e.id}${anh}`}>
                  <DatumsKachel beginn={e.beginn} leise />
                  <span className="titel">
                    <b>{e.titel}</b>
                    <small>{eventKartenZeit(e)}{e.stunden ? ` · ${stundenText(e.stunden)} Stunden` : ""}</small>
                  </span>
                  <span className="vorbei">{e.stand === "abgesagt" ? "Abgesagt" : "Vorbei"}</span>
                </Link>
              </li>
            ))}
          </ul>
        </section>
      )}
    </div>
  );
}

/**
 * "15.03." aus dem Tag der Stunden. meine_arbeitsstunden liefert nur, was der
 * Vorstand eingetragen oder bestätigt hat; einen Stand „noch nicht bestätigt“
 * gibt es nicht mehr.
 */
function tagText(tag: string): string {
  const [, monat, t] = tag.split("-");
  return t && monat ? `${t}.${monat}.` : tag;
}

function HakenKreis() {
  return (
    <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <circle cx="12" cy="12" r="10" fill="currentColor" />
      <path d="m7.5 12.5 3 3 6-6.5" fill="none" stroke="var(--surf)" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  );
}
