import Link from "next/link";
import { berlinDay, formatCents } from "@tcm/core";
import { dienstName } from "@/lib/arbeitsdienst";
import { createServerSupabase } from "@/lib/supabase/server";
import { Leerzustand } from "@/components/Leerzustand";
import { LiveSuche } from "@/components/LiveSuche";
import {
  DienstMitglied, JahrAbrechnen, type DienstEintrag, type DienstZeile,
} from "@/components/ArbeitsdienstTeile";

export const dynamic = "force-dynamic";

const JE_SEITE = 50;

/** Die Ansichten über der Tabelle (Board VwArbeitsdienst) */
const STAENDE = [
  { wert: "", label: "Noch offen" },
  { wert: "erfuellt", label: "Erfüllt" },
  { wert: "alle", label: "Alle" },
] as const;
/** Alte Adressen: ?stand=offen|erledigt */
const ALT: Record<string, string> = { offen: "", erledigt: "erfuellt" };

const std = (h: number) => `${new Intl.NumberFormat("de-DE", { maximumFractionDigits: 2 }).format(h)} Std`;

/**
 * Der Arbeitsdienst eines Jahres (Board VwArbeitsdienst).
 *
 * Kopf mit Jahr und „Soll je Beitragsart“, darunter der Hinweis zum
 * Jahresende mit „Jahr abrechnen …“, vier Kennzahlen und die Tabelle; rechts
 * das gewählte Mitglied (?id=) mit „Stunden eintragen“ und seinen Einsätzen.
 * Erst der Jahresausgleich macht aus fehlenden Stunden Geld.
 */
export default async function ArbeitsdienstSeite({
  searchParams,
}: {
  searchParams: Promise<{ jahr?: string; q?: string; stand?: string; seite?: string; id?: string }>;
}) {
  const { jahr: jahrParam, q, stand: standParam, seite, id } = await searchParams;
  const suche = (q ?? "").trim().slice(0, 60);
  const stand = STAENDE.find((s) => s.wert === (ALT[standParam ?? ""] ?? standParam))?.wert ?? "";
  const heute = berlinDay(new Date());
  const aktuell = Number(heute.slice(0, 4));
  const jahr = Number(jahrParam) || aktuell;

  const supabase = await createServerSupabase();
  // Der Stundensatz steht nur in den Einstellungen; die Einträge einer Person
  // liest die Verwaltung aus arbeitsstunden (keine RPC dafür, RLS: volle Rechte).
  const [standRes, satzRes] = await Promise.all([
    supabase.rpc("arbeitsdienst_uebersicht", { p_jahr: jahr }),
    supabase.from("einstellungen").select("wert").eq("schluessel", "arbeitsdienst.stundensatz_cent").maybeSingle(),
  ]);
  const satz = Number(satzRes.data?.wert ?? 1500);

  const zeilen: DienstZeile[] = [...(standRes.data ?? [])]
    .sort((a, b) => a.name.localeCompare(b.name, "de"));

  const offen = (z: DienstZeile) => !z.abgerechnet && z.fehlend > 0;
  const nadel = suche.toLocaleLowerCase("de");
  const passt = (z: DienstZeile) => !nadel || `${z.name} ${dienstName(z.name)}`.toLocaleLowerCase("de").includes(nadel);
  const inStand = (z: DienstZeile, s: string) => (s === "alle" ? true : s === "erfuellt" ? !offen(z) : offen(z));
  const gefiltert = zeilen.filter((z) => inStand(z, stand) && passt(z));
  const seiten = Math.max(1, Math.ceil(gefiltert.length / JE_SEITE));
  const seiteNr = Math.min(seiten, Math.max(1, Number(seite) || 1));
  const sichtbar = gefiltert.slice((seiteNr - 1) * JE_SEITE, seiteNr * JE_SEITE);

  const gewaehlt = zeilen.find((z) => z.person_id === id) ?? sichtbar[0] ?? null;
  const eintraegeRes = gewaehlt
    ? await supabase
        .from("arbeitsstunden")
        .select("id, tag, stunden, beschreibung")
        .eq("person_id", gewaehlt.person_id)
        .gte("tag", `${jahr}-01-01`)
        .lte("tag", `${jahr}-12-31`)
        .order("tag", { ascending: false })
    : null;

  const soll = zeilen.reduce((s, z) => s + z.soll, 0);
  const geleistet = zeilen.reduce((s, z) => s + Math.min(z.ist, z.soll), 0);
  const nichtAbgerechnet = zeilen.filter((z) => !z.abgerechnet);
  const schuldner = nichtAbgerechnet.filter((z) => z.fehlend > 0);
  const fehlt = schuldner.reduce((s, z) => s + z.fehlend, 0);
  const summe = schuldner.reduce((s, z) => s + z.betrag_cent, 0);
  const tageBisEnde = Math.max(0, Math.ceil((Date.parse(`${jahr}-12-31T23:59:59+01:00`) - Date.now()) / 864e5));

  function link(aenderung: { stand?: string; seite?: number; id?: string; jahr?: number }): string {
    const p = new URLSearchParams();
    const j = aenderung.jahr ?? jahr;
    const st = aenderung.stand ?? stand;
    if (j !== aktuell) p.set("jahr", String(j));
    if (st) p.set("stand", st);
    if (suche && aenderung.jahr === undefined) p.set("q", suche);
    if (aenderung.seite && aenderung.seite > 1) p.set("seite", String(aenderung.seite));
    if (aenderung.id) p.set("id", aenderung.id);
    const s = p.toString();
    return `/admin/arbeitsdienst${s ? `?${s}` : ""}`;
  }

  return (
    <div className="verwaltung arbeitsdienst-neu">
      <header className="verwaltung-kopf">
        <div>
          <div className="titelzeile"><h1 className="pagetitle">Arbeitsdienst {jahr}</h1></div>
          <p className="unterzeile">Stunden je Mitglied, gegen das Soll der Beitragsart</p>
        </div>
        <div className="kopf-aktionen">
          <details className="filter-menue jahr-menue">
            <summary><span>{jahr}</span><svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="m7 10 5 5 5-5" fill="currentColor" /></svg></summary>
            <nav className="filter-liste" aria-label="Jahr">
              {[aktuell + 1, aktuell, aktuell - 1, aktuell - 2, aktuell - 3].map((j) => (
                <Link key={j} href={link({ jahr: j, stand: "" })} aria-current={j === jahr ? "true" : undefined}>{j}</Link>
              ))}
            </nav>
          </details>
          {/* Wie viel Arbeitsdienst Pflicht ist, steht in den Einstellungen (Board VwArbeitsdienst) */}
          <Link className="knopf leise" href={`/admin/einstellungen/arbeitsdienst?jahr=${jahr}`}>
            <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
              <path d="M12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinejoin="round" />
            </svg>
            Soll je Beitragsart
          </Link>
        </div>
      </header>

      {zeilen.length > 0 && (
        <section className="jahres-band" aria-label={`Jahresausgleich ${jahr}`}>
          <span className="band-symbol" aria-hidden="true">
            <svg viewBox="0 0 24 24" focusable="false"><path d="M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM12 7v5l3 2" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" /></svg>
          </span>
          <div className="band-text">
            <b>
              {nichtAbgerechnet.length === 0
                ? `Für ${jahr} ist bereits alles abgerechnet.`
                : jahr < aktuell
                  ? `Das Jahr ${jahr} ist vorbei`
                  : jahr === aktuell
                    ? `Das Jahr ${jahr} endet in ${tageBisEnde} ${tageBisEnde === 1 ? "Tag" : "Tagen"}`
                    : `${jahr} hat noch nicht begonnen`}
            </b>
            {nichtAbgerechnet.length > 0 && (
              <span>
                Wer bis 31.12. nicht genug Stunden hat, zahlt {formatCents(satz)} je fehlender Stunde.{" "}
                {jahr < aktuell ? "Abzurechnen sind" : "Das wären heute"} <strong>{std(fehlt).replace("Std", "Stunden")} · {formatCents(summe)}</strong> bei {schuldner.length} {schuldner.length === 1 ? "Mitglied" : "Mitgliedern"}.
              </span>
            )}
          </div>
          {nichtAbgerechnet.length > 0 && (
            <Link className="knopf leise" href={link({ stand: "" })}>Vorschau</Link>
          )}
          <JahrAbrechnen
            jahr={jahr}
            anzahl={schuldner.length}
            summeCents={summe}
            moeglich={jahr < aktuell}
            erledigt={nichtAbgerechnet.length === 0}
          />
        </section>
      )}

      <div className="eingang-kennzahlen dienst-kennzahlen">
        <div className="kennzahl"><span className="label">Soll {jahr}</span><span className="wert tnum">{std(soll)}</span><span className="info">{zeilen.length} Mitglieder mit Pflicht</span></div>
        <div className="kennzahl"><span className="label">Geleistet</span><span className="wert tnum">{std(geleistet)}</span><span className="info">{soll > 0 ? Math.round((geleistet / soll) * 100) : 0} % vom Soll</span></div>
        <div className="kennzahl"><span className="label">Fehlt noch</span><span className="wert tnum">{std(fehlt)}</span><span className="info">{schuldner.length} Mitglieder</span></div>
        <div className="kennzahl"><span className="label">Wäre zu zahlen</span><span className="wert tnum">{formatCents(summe)}</span><span className="info">{formatCents(satz)} je Stunde</span></div>
      </div>

      {zeilen.length === 0 ? (
        <Leerzustand text={`Für ${jahr} ist keine Beitragsart mit Soll-Stunden hinterlegt. Solange das so ist, schuldet niemand Arbeitsdienst.`} />
      ) : (
        <div className="dienst-raster">
          <section className="dienst-tabelle" aria-label={`Stand ${jahr}`}>
            <div className="dienst-leiste">
              <nav className="ansichten" aria-label="Stand">
                {STAENDE.map((s) => (
                  <Link key={s.label} href={link({ stand: s.wert })} aria-current={s.wert === stand ? "true" : undefined}>
                    {s.label}
                    <span className="zahl tnum">{zeilen.filter((z) => inStand(z, s.wert)).length}</span>
                  </Link>
                ))}
              </nav>
              <form className="mitglieder-filter" role="search">
                {jahr !== aktuell && <input type="hidden" name="jahr" value={jahr} />}
                {stand && <input type="hidden" name="stand" value={stand} />}
                <label className="suchfeld">
                  <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M11 18a7 7 0 1 0 0-14 7 7 0 0 0 0 14zM20 20l-4-4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" /></svg>
                  <LiveSuche defaultValue={suche} placeholder="Mitglied suchen" aria-label="Arbeitsdienst durchsuchen" />
                </label>
              </form>
            </div>
            {sichtbar.length === 0 ? (
              <Leerzustand text="Niemand passt zu dieser Ansicht." aktion={{ href: link({ stand: "alle" }), label: "Alle zeigen" }} />
            ) : (
              <>
                <div className="tabellen-kopf" aria-hidden="true">
                  <span>Mitglied</span><span>Beitragsart</span><span>Geleistet von Soll</span><span className="rechts">Fehlt</span><span className="rechts">Stand</span>
                </div>
                <ul className="liste-gruppe" aria-label={`Arbeitsdienst ${jahr}`}>
                  {sichtbar.map((z) => {
                    const anteil = z.soll > 0 ? Math.min(100, (z.ist / z.soll) * 100) : 100;
                    const anzeige = dienstName(z.name);
                    const n = anzeige.split(" ");
                    return (
                      <li key={z.person_id} className={z.person_id === gewaehlt?.person_id ? "gewaehlt" : undefined}>
                        <Link href={link({ id: z.person_id, seite: seiteNr })} scroll={false} aria-current={z.person_id === gewaehlt?.person_id ? "true" : undefined}>
                          <span className="person">
                            <span className="avatar" aria-hidden="true">{`${n[0]?.charAt(0) ?? ""}${n.at(-1)?.charAt(0) ?? ""}`.toUpperCase()}</span>
                            <b className="titel">{anzeige}</b>
                          </span>
                          <span className="spalte">{z.beitragsarten}</span>
                          <span className="fortschritt">
                            <span className="dienst-balken" aria-hidden="true"><i style={{ width: `${anteil}%` }} /></span>
                            <b className="tnum">{z.ist} / {std(z.soll)}</b>
                            {z.eintraege > 0 && <span className="sr-only"> · {z.eintraege} {z.eintraege === 1 ? "Einsatz" : "Einsätze"}</span>}
                          </span>
                          <span className={`rechts tnum betrag${z.fehlend > 0 && !z.abgerechnet ? " rot" : ""}`}>
                            {z.fehlend > 0 ? std(z.fehlend) : "–"}
                          </span>
                          <span className="rechts">
                            <span className={`statusmarke ${z.abgerechnet ? "gruen" : offen(z) ? "gelb" : "gruen"}`}>
                              {z.abgerechnet ? "abgerechnet" : offen(z) ? "offen" : "erfüllt"}
                            </span>
                          </span>
                        </Link>
                      </li>
                    );
                  })}
                </ul>
                <div className="tabellenfuss">
                  <span>{sichtbar.length} von {gefiltert.length} angezeigt</span>
                  {seiten > 1 && (
                    <div className="blaettern">
                      {seiteNr > 1 ? <Link className="knopf leise klein" href={link({ seite: seiteNr - 1 })}>Zurück</Link> : <span className="knopf leise klein" aria-disabled="true">Zurück</span>}
                      {seiteNr < seiten ? <Link className="knopf leise klein" href={link({ seite: seiteNr + 1 })}>Weiter</Link> : <span className="knopf leise klein" aria-disabled="true">Weiter</span>}
                    </div>
                  )}
                </div>
              </>
            )}
          </section>

          {gewaehlt && (
            <DienstMitglied
              key={`${gewaehlt.person_id}-${jahr}`}
              zeile={gewaehlt}
              vorname={dienstName(gewaehlt.name)}
              eintraege={(eintraegeRes?.data ?? []) satisfies DienstEintrag[]}
              jahr={jahr}
            />
          )}
        </div>
      )}
    </div>
  );
}
