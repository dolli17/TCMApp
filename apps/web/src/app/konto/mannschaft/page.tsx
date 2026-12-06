import {
  einladungTitel,
  kandidatMarken,
  meineMannschaftLesen,
  spielerName,
  telefonHref,
  translateDbError,
  verfallText,
  MANNSCHAFT_TEXT,
  type MannschaftsKandidat,
  type MeineMannschaftsEinladung,
} from "@tcm/core";
import { createServerSupabase, getCurrentMember } from "@/lib/supabase/server";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { KontoUnterseite } from "@/components/KontoUnterseite";
import { Leerzustand } from "@/components/Leerzustand";
import { LiveSuche } from "@/components/LiveSuche";
import {
  AktionsKnopf,
  BestaetigterKnopf,
  EinladungAntwort,
  MannschaftRahmen,
} from "@/components/MannschaftAktionen";
import { austragen, einladen, einladungZurueckziehen } from "./aktionen";

export const dynamic = "force-dynamic";

/** Ohne Suchbegriff nur die ersten paar Vorschläge (Interessenten zuerst). */
const OHNE_SUCHE = 8;

/**
 * Konto › Mannschaft (Vereinsentscheidung vom 02.11.2026)
 *
 * Oben die Einladungen an mich, darunter der Kader. Der Mannschaftsführer
 * sieht zusätzlich die Telefonnummern (nur mit Zustimmung), seine offenen
 * Einladungen und "Spieler hinzufügen". Wer was darf, entscheidet die
 * Datenbank; die Seite zeigt nur, was die RPCs liefern.
 */
export default async function MannschaftSeite({ searchParams }: { searchParams: Promise<{ q?: string }> }) {
  const { q } = await searchParams;
  const suche = (q ?? "").trim().slice(0, 80);
  const supabase = await createServerSupabase();
  const angemeldet = await getCurrentMember();
  const meineId = angemeldet?.member?.id;

  const [mannschaftRes, einladungenRes] = await Promise.all([
    supabase.rpc("meine_mannschaft"),
    supabase.rpc("meine_mannschaft_einladungen"),
  ]);

  const m = mannschaftRes.error ? null : meineMannschaftLesen(mannschaftRes.data);
  const einladungen = (einladungenRes.data ?? []) as MeineMannschaftsEinladung[];

  // Kandidaten nur für den MF; die RPC weist alle anderen ab.
  const kandidatenRes = m?.ich_bin_mf
    ? await supabase.rpc("mannschaft_kandidaten", suche ? { p_suche: suche } : {})
    : null;
  const kandidatenAlle = (kandidatenRes?.data ?? []) as MannschaftsKandidat[];
  const kandidaten = suche ? kandidatenAlle : kandidatenAlle.slice(0, OHNE_SUCHE);

  const ladefehler = mannschaftRes.error ?? einladungenRes.error;

  return (
    <KontoUnterseite reiter="mannschaft"
      titel={MANNSCHAFT_TEXT.titel}
      text={m ? (m.ich_bin_mf ? `${m.name} · du bist Mannschaftsführer` : m.name) : undefined}
    >
      <MannschaftRahmen>
        {ladefehler && (
          <Fehlerzustand kompakt titel="Deine Mannschaft ließ sich nicht laden." text={translateDbError(ladefehler)} />
        )}

        {/* --- Einladungen an mich ---------------------------------------- */}
        {einladungen.length > 0 && (
          <section aria-labelledby="h-einladungen" className="mannschaft-abschnitt">
            <div className="sectionlabel"><h2 id="h-einladungen">{MANNSCHAFT_TEXT.einladungenTitel}</h2></div>
            <ul className="gruppe">
              {einladungen.map((e) => (
                <li key={e.id} className="mannschaft-zeile einladung" data-testid="einladung">
                  <div className="wer">
                    <b>{einladungTitel(e)}</b>
                    <small>{verfallText(e.expires_at)}</small>
                  </div>
                  <EinladungAntwort einladung={e} />
                </li>
              ))}
            </ul>
          </section>
        )}

        {!ladefehler && !m && einladungen.length === 0 && (
          <Leerzustand text="Du bist in keiner Mannschaft. Der Mannschaftsführer kann dich einladen; Interesse meldest du unter Konto › Tennis." />
        )}

        {m && (
          <div className="mannschaft-raster">
            <div className="mannschaft-haupt">
              <div className="mannschaft-kopf">
                <div>
                  <h2>{m.name}</h2>
                  <p>
                    {m.kader.length} Spieler
                    {m.ich_bin_mf ? ` · ${m.offene_einladungen.length} ${m.offene_einladungen.length === 1 ? "Einladung" : "Einladungen"} offen` : ""}
                  </p>
                </div>
                {m.ich_bin_mf && (
                  <a className="knopf haupt" href="#h-hinzufuegen">
                    <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true" focusable="false"><path d="M10 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM3 21a7 7 0 0 1 12-5M19 14v6M16 17h6" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" /></svg>
                    Spieler einladen
                  </a>
                )}
              </div>

              {/* --- Kader: erst der Mannschaftsführer, dann die Spieler ------ */}
              {[
                { titel: "Mannschaftsführer", zeilen: m.kader.filter((s) => s.is_team_captain), zahl: false },
                { titel: "Spieler", zeilen: m.kader.filter((s) => !s.is_team_captain), zahl: true },
              ].filter((g) => g.zeilen.length > 0).map((g) => (
                <section key={g.titel} aria-labelledby={`h-${g.titel}`} className="mannschaft-abschnitt mannschaft-karte">
                  <div className="karte-kopf"><h2 id={`h-${g.titel}`}>{g.titel}</h2>{g.zahl && <span className="tnum">{g.zeilen.length}</span>}</div>
                  <ul className="gruppe" aria-label={g.titel === "Spieler" ? `Kader ${m.name}` : g.titel}>
                    {g.zeilen.map((s) => {
                      const name = spielerName(s);
                      const ich = s.member_id === meineId;
                      const tel = telefonHref(s.telefon);
                      return (
                        <li key={s.member_id} className="mannschaft-zeile" data-testid="kader-zeile">
                          <span className={`avatar${s.is_team_captain ? " mf" : ""}`} aria-hidden="true">{initialen(name)}</span>
                          <div className="wer">
                            <b>
                              {name}
                              {ich && (
                                <span className="dein-marker">
                                  <span className="sr-only"> (</span>du<span className="sr-only">)</span>
                                </span>
                              )}
                            </b>
                            <small>
                              {s.tennis_lk ? `LK ${s.tennis_lk}` : "ohne LK"}
                              {s.is_team_captain && <> · {MANNSCHAFT_TEXT.mfMarke}</>}
                            </small>
                          </div>
                          {m.ich_bin_mf && !ich && s.telefon && tel && (
                            <a href={tel} className="telefon-knopf" aria-label={`${name} anrufen: ${s.telefon}`} title={s.telefon}>
                              <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M5 4h4l2 5-2.5 1.5a11 11 0 0 0 5 5L15 13l5 2v4a2 2 0 0 1-2 2A16 16 0 0 1 3 6a2 2 0 0 1 2-2" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinejoin="round" /></svg>
                            </a>
                          )}
                          {m.ich_bin_mf && !ich && !s.is_team_captain && (
                            <BestaetigterKnopf
                              label="Austragen"
                              rot
                              frage={MANNSCHAFT_TEXT.austragenFrage(name, m.name)}
                              bestaetigen="Austragen"
                              aktion={austragen.bind(null, s.member_id)}
                            />
                          )}
                        </li>
                      );
                    })}
                  </ul>
                </section>
              ))}

              {/* --- Nur für den MF: offene Einladungen ----------------------- */}
              {m.ich_bin_mf && (
                <section aria-labelledby="h-offen" className="mannschaft-abschnitt mannschaft-karte">
                  <div className="karte-kopf"><h2 id="h-offen">Eingeladen</h2><span className="tnum">{m.offene_einladungen.length}</span></div>
                  <ul className="gruppe" aria-label={MANNSCHAFT_TEXT.offeneTitel}>
                    {m.offene_einladungen.length === 0 && <li className="leer-zeile">{MANNSCHAFT_TEXT.keineOffenen}</li>}
                    {m.offene_einladungen.map((e) => (
                      <li key={e.id} className="mannschaft-zeile" data-testid="offene-einladung">
                        <span className="avatar" aria-hidden="true">{initialen(spielerName(e))}</span>
                        <div className="wer">
                          <b>{spielerName(e)}</b>
                          <small>offen · {verfallText(e.expires_at)}</small>
                        </div>
                        <AktionsKnopf label="Zurückziehen" rot aktion={einladungZurueckziehen.bind(null, e.id)} />
                      </li>
                    ))}
                  </ul>
                </section>
              )}

              {!m.ich_bin_mf && meineId && (
                <div className="mannschaft-austreten">
                  <BestaetigterKnopf
                    label={MANNSCHAFT_TEXT.austretenKnopf}
                    frage={MANNSCHAFT_TEXT.austretenFrage(m.name)}
                    bestaetigen="Austreten"
                    aktion={austragen.bind(null, meineId)}
                  />
                </div>
              )}
              {m.ich_bin_mf && <p className="beschreibung">{MANNSCHAFT_TEXT.mfGesperrt}</p>}
            </div>

            {/* --- Nur für den MF: Spieler einladen (Board: Fenster rechts) --- */}
            {m.ich_bin_mf && (
              <section aria-labelledby="h-hinzufuegen" className="mannschaft-abschnitt mannschaft-einladen">
                <h2 id="h-hinzufuegen">Spieler einladen</h2>
                <form className="mannschaft-suche" role="search">
                  <label className="suchfeld">
                    <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
                      <path d="M11 18a7 7 0 1 0 0-14 7 7 0 0 0 0 14zM20 20l-4-4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" />
                    </svg>
                    <LiveSuche defaultValue={suche} placeholder="Name suchen" aria-label={MANNSCHAFT_TEXT.sucheLabel} />
                  </label>
                </form>
                {kandidatenRes?.error ? (
                  <Fehlerzustand kompakt titel="Die Vorschläge ließen sich nicht laden." text={translateDbError(kandidatenRes.error)} />
                ) : (
                  <ul className="gruppe" aria-label="Vorschläge">
                    {kandidaten.length === 0 && <li className="leer-zeile">{MANNSCHAFT_TEXT.sucheLeer}</li>}
                    {kandidaten.map((k) => (
                      <li
                        key={k.member_id}
                        className={`mannschaft-zeile${k.eingeladen ? " ausgegraut" : ""}`}
                        data-testid="kandidat"
                      >
                        <span className="avatar" aria-hidden="true">{initialen(spielerName(k))}</span>
                        <div className="wer">
                          <b>
                            {spielerName(k)}
                            {kandidatMarken(k).map((mk) => (
                              <span key={mk.text} className={`marke-klein ${mk.ton}`}>{mk.text}</span>
                            ))}
                          </b>
                          <small>{k.tennis_lk ? `LK ${k.tennis_lk}` : "ohne LK"}</small>
                        </div>
                        <AktionsKnopf
                          label={k.eingeladen ? "Eingeladen" : "Einladen"}
                          gesperrt={k.eingeladen}
                          aktion={einladen.bind(null, k.member_id)}
                        />
                      </li>
                    ))}
                  </ul>
                )}
                {!suche && kandidatenAlle.length > OHNE_SUCHE && (
                  <p className="beschreibung">Weitere findest du über die Suche.</p>
                )}
              </section>
            )}
          </div>
        )}
      </MannschaftRahmen>
    </KontoUnterseite>
  );
}

/** Anfangsbuchstaben für den Avatar: erster und letzter Namensteil. */
function initialen(name: string): string {
  const teile = name.trim().split(/\s+/);
  return `${teile[0]?.charAt(0) ?? ""}${teile.length > 1 ? teile[teile.length - 1]!.charAt(0) : ""}`.toUpperCase();
}
