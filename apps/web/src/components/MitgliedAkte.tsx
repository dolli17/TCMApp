import Link from "next/link";
import { ZurueckKnopf } from "@/components/ZurueckKnopf";
import type { ReactNode } from "react";
import {
  beschriftung, CHARGE_KIND_LABEL, EINLADUNGS_STATUS_TEXT, formatCents, FORDERUNGSSTAND, forderungenUebersichtLesen,
  istOffeneForderung, kuendigungStand, personAkteLesen, personFinanzenLesen, protokollVorgang, rollenMarken, stundenText,
  type Forderungsart,
} from "@tcm/core";
import { ladeAnmeldungStand, ladeEinladungsstatus } from "@/lib/einladungen";
import { mitgliedschaftsMarke } from "@/lib/mitgliedschaft";
import { createServerSupabase } from "@/lib/supabase/server";
import { NotizFeld, NotizLoeschen } from "@/components/NotizFeld";
import { WiederAufnehmen } from "@/components/WiederAufnehmen";
import { ladeBeitragsarten } from "@/lib/beitragsarten";

/** Die Unterseiten eines Mitglieds (?teil=…) */
export type MitgliedTeil =
  | "stammdaten" | "mitgliedschaft" | "beitraege" | "forderungen" | "bank"
  | "merkmale" | "zugang" | "protokoll" | "austritt";

/** Woher ein Link auf das Mitglied kommt (?von=…): Ziel und Text des Zurück-Links. */
export const MITGLIED_HERKUNFT: Record<string, { href: string; text: string }> = {
  forderungen: { href: "/admin/finanzen?abschnitt=forderungen", text: "Forderungen" },
};

/** Die Reiter des Verlaufs (?verlauf=…) */
export const VERLAUF_REITER = [
  { wert: "", label: "Alles" },
  { wert: "geld", label: "Geld" },
  { wert: "buchungen", label: "Buchungen" },
  { wert: "notizen", label: "Notizen" },
  { wert: "aenderungen", label: "Änderungen" },
] as const;
export type VerlaufReiter = (typeof VERLAUF_REITER)[number]["wert"];

type Art = "buchung" | "notiz" | "getraenk" | "geld" | "aenderung" | "dienst" | "veranstaltung";
interface Eintrag {
  art: Art;
  wann: string;
  /** Nur ein Tag bekannt (Arbeitsdienst, alte Notiz): keine Uhrzeit zeigen */
  ganztags?: boolean;
  titel: string;
  text?: string;
  notiz?: string;
  /** Notiz der Verwaltung: lässt sich einzeln löschen */
  notizId?: string;
  ton?: "rot";
}

const REITER_ARTEN: Record<Exclude<VerlaufReiter, "">, Art[]> = {
  geld: ["geld", "getraenk"],
  buchungen: ["buchung"],
  notizen: ["notiz"],
  aenderungen: ["aenderung"],
};

const SPIELRECHT: Record<string, string> = { keins: "keine Teilnahme", eigener_verein: "TC Muckensturm", zweitverein: "Zweitverein" };

const ZONE = "Europe/Berlin";
const tagSchluessel = (iso: string) => new Intl.DateTimeFormat("sv-SE", { timeZone: ZONE }).format(new Date(iso));
const uhrzeit = (iso: string) => new Intl.DateTimeFormat("de-DE", { timeZone: ZONE, hour: "2-digit", minute: "2-digit" }).format(new Date(iso));
const datum = (iso: string) => new Intl.DateTimeFormat("de-DE", { timeZone: ZONE, day: "2-digit", month: "2-digit", year: "numeric" }).format(new Date(iso.length === 10 ? `${iso}T12:00:00Z` : iso));
/** Der Tag nach einem Tag "JJJJ-MM-TT", ohne Zeitzonenfalle. */
const naechsterTag = (tag: string) => new Date(Date.parse(`${tag}T12:00:00Z`) + 864e5).toISOString().slice(0, 10);
const kurzTag = (iso: string) => new Intl.DateTimeFormat("de-DE", { timeZone: ZONE, weekday: "short", day: "numeric", month: "numeric" }).format(new Date(iso));

/** Der Bereich eines Platzes aus der Range der Datenbank */
function slotGrenzen(slot: unknown): { von: string; bis: string } | null {
  const m = typeof slot === "string" ? slot.match(/^[[(]"?([^",]+)"?,"?([^")]+)"?[\])]$/) : null;
  if (!m) return null;
  const iso = (s: string) => new Date(s.trim().replace(" ", "T").replace(/([+-]\d\d)$/, "$1:00")).toISOString();
  return { von: iso(m[1]!), bis: iso(m[2]!) };
}

function tagTitel(schluessel: string, heute: string, gestern: string): string {
  if (schluessel === heute) return "Heute";
  if (schluessel === gestern) return "Gestern";
  const d = new Date(`${schluessel}T12:00:00Z`);
  const mitJahr = schluessel.slice(0, 4) !== heute.slice(0, 4);
  return new Intl.DateTimeFormat("de-DE", { weekday: "long", day: "numeric", month: "long", year: mitJahr ? "numeric" : undefined }).format(d);
}

/** Notizen der Verwaltung, je Notiz ein Eintrag (notizen). */
function notizEintraege(notizen: { id: string; text: string; verfasser_name: string | null; angelegt_am: string }[]): Eintrag[] {
  return notizen.map((n) => ({
    art: "notiz",
    wann: n.angelegt_am,
    titel: n.verfasser_name ? `Notiz von ${n.verfasser_name}` : "Notiz",
    notiz: n.text,
    notizId: n.id,
  }));
}

/**
 * Ein Mitglied in drei Spalten (Board VwMitglied): links Profil, Person,
 * Kontakt und Tennis; in der Mitte der Verlauf mit Notiz; rechts Geld, Zugang
 * zur App und das laufende Jahr. Bearbeitet wird weiter auf den Unterseiten
 * (?teil=…).
 */
export async function MitgliedAkte({ id, herkunft, reiter }: {
  id: string;
  herkunft: { href: string; text: string };
  reiter: VerlaufReiter;
}) {
  const supabase = await createServerSupabase();
  const jetzt = new Date();
  const jahr = Number(new Intl.DateTimeFormat("sv-SE", { timeZone: ZONE, year: "numeric" }).format(jetzt));
  const jahresbeginn = `${jahr}-01-01`;

  const [
    akteRes, forderungenRes, summenRes, finanzenRes, dienstRes, dienstEintraegeRes, aenderungenRes, notizenRes, spieleRes,
    eigeneRes, getraenkeRes, anmeldungenRes, stand,
  ] = await Promise.all([
    supabase.rpc("person_akte", { p_person_id: id }),
    supabase.rpc("forderungen_uebersicht", { p_filter: { person_id: id, grenze: 500 } }),
    supabase.rpc("forderungen_summen", { p_filter: { person_id: id } }),
    supabase.rpc("person_finanzen", { p_person: id }),
    supabase.rpc("arbeitsdienst_uebersicht", { p_jahr: jahr }),
    // Lesefunktion statt Tabelle (arbeitsstunden_verwaltung, Teil 21, S10/W15); die jüngsten zehn.
    supabase.rpc("arbeitsstunden_verwaltung", { p_person: id }).then((r) => ({ ...r, data: (r.data ?? []).slice(0, 10) })),
    // Notizen stehen schon als eigene Einträge im Verlauf.
    supabase.from("protokoll").select("id, tabelle, zeile_id, betrifft_id, aktion, aenderung, ereignis, kennung, gehandelt_von, gehandelt_als, geaendert_am").eq("betrifft_id", id).neq("tabelle", "notizen").neq("aktion", "gelesen").order("geaendert_am", { ascending: false }).limit(30),
    supabase.rpc("notizen", { p_person_id: id }),
    supabase.from("mitspieler").select("belegung_id, belegungen(zeit, storniert_am, sorte, titel, plaetze(name), mitspieler(person_id, gast_name, personen(vorname, nachname)))").eq("person_id", id).order("angelegt_am", { ascending: false }).limit(60),
    supabase.from("belegungen").select("id, zeit, storniert_am, sorte, titel, angelegt_am, plaetze(name)").eq("person_id", id).order("angelegt_am", { ascending: false }).limit(60),
    supabase.from("entnahmen").select("angelegt_am, menge, summe_cent, einzelpreis_cent, storniert_am, getraenke(name)").eq("person_id", id).gte("angelegt_am", jahresbeginn).order("angelegt_am", { ascending: false }).limit(200),
    supabase.from("anmeldungen").select("angemeldet_am, stand, veranstaltungen(titel, beginn)").eq("person_id", id).order("angemeldet_am", { ascending: false }).limit(30),
    ladeAnmeldungStand([id]),
  ]);

  if (akteRes.error || !akteRes.data) return <div className="hinweis fehler">Diese Person gibt es nicht.</div>;
  const akte = personAkteLesen(akteRes.data);
  const m = akte.person;

  const s = akte.mitgliedschaften[0] ?? null;
  const ende = s ? kuendigungStand(s, jetzt) : null;
  // Die heute gültige Beitragsart der Mitgliedschaft
  const { data: zuordnungen } = s ? await supabase.rpc("beitragszuordnungen", { p_mitgliedschaft_id: s.id }) : { data: [] };
  const heuteTag = tagSchluessel(jetzt.toISOString());
  const marke = mitgliedschaftsMarke(s, heuteTag);
  const art = (zuordnungen ?? []).find((z) => z.gueltig_ab <= heuteTag && (!z.gueltig_bis || z.gueltig_bis >= heuteTag));
  const forderungen = forderungenRes.error ? [] : forderungenUebersichtLesen(forderungenRes.data);
  const offen = forderungen.filter(istOffeneForderung);
  // Die Summe rechnet die Datenbank (forderungen_summen, Teil 21, S4), auch über die ersten 500 Zeilen hinaus.
  const offenSumme = (summenRes.data ?? []).filter(istOffeneForderung).reduce((x, z) => x + z.summe_cent, 0);
  const aeltesteOffen = [...offen].sort((a, b) => a.faellig_ab.localeCompare(b.faellig_ab))[0];
  const finanzen = finanzenRes.error ? null : personFinanzenLesen(finanzenRes.data);
  const mandatAktiv = Boolean(finanzen?.mandate.some((f) => f.stand === "aktiv"));
  const zahler = finanzen?.zahler ?? null;
  const dienst = (dienstRes.data ?? []).find((d) => d.person_id === id) ?? null;
  const zugang = stand.get(id) ?? null;
  const hatLogin = Boolean(zugang?.hat_zugang ?? m.auth_user_id);
  const gesperrt = Boolean(m.gesperrt_am);
  const einladung = hatLogin && !m.onboarding_abgeschlossen_am ? (await ladeEinladungsstatus([id])).get(id) ?? null : null;
  const name = `${m.vorname} ${m.nachname}`;
  const kurz = `${m.vorname.charAt(0)}${m.nachname.charAt(0)}`.toUpperCase();
  const teil = (t: string) => `/admin/mitglieder/${id}?teil=${t}`;
  const telefon = m.mobil?.trim() || m.telefon?.trim() || null;
  const alter = m.geburtsdatum ? Math.floor((jetzt.getTime() - new Date(`${m.geburtsdatum}T12:00:00Z`).getTime()) / (365.2425 * 864e5)) : null;
  const rollen = rollenMarken(akte.rollen.map((r) => r.rolle));
  const vertreten = akte.vertretungen.filter((v) => v.gueltig && v.vertretene_id === id);
  const vertritt = akte.vertretungen.filter((v) => v.gueltig && v.vertreter_id === id);

  // Buchungen: als Spieler eingetragen oder selbst gebucht (Training, Sperre)
  const buchungen = new Map<string, Eintrag>();
  let buchungenJahr = 0;
  for (const p of spieleRes.data ?? []) {
    const b = p.belegungen;
    const g = b ? slotGrenzen(b.zeit) : null;
    if (!b || !g || b.storniert_am) continue;
    if (g.von >= jahresbeginn) buchungenJahr += 1;
    const andere = (b.mitspieler ?? [])
      .filter((x) => x.person_id !== id)
      .map((x) => (x.personen ? `${x.personen.vorname} ${x.personen.nachname}` : x.gast_name ? `${x.gast_name} (Gast)` : null))
      .filter(Boolean);
    const form = (b.mitspieler ?? []).length > 2 ? "Doppel" : "Einzel";
    buchungen.set(p.belegung_id, {
      art: "buchung",
      wann: g.von,
      titel: `${b.plaetze?.name ?? "Platz"} gebucht`,
      text: `${kurzTag(g.von)}, ${uhrzeit(g.von)} · ${form}${andere.length ? ` mit ${andere.join(", ")}` : ""}`,
    });
  }
  for (const b of eigeneRes.data ?? []) {
    const g = slotGrenzen(b.zeit);
    if (!g || b.storniert_am || buchungen.has(b.id)) continue;
    buchungen.set(b.id, {
      art: "buchung",
      wann: g.von,
      titel: `${b.plaetze?.name ?? "Platz"} · ${b.titel ?? (b.sorte === "sperrung" ? "Sperre" : "Buchung")}`,
      text: `${kurzTag(g.von)}, ${uhrzeit(g.von)}–${uhrzeit(g.bis)}`,
    });
  }

  const getraenke = (getraenkeRes.data ?? []).filter((g) => !g.storniert_am);
  const getraenkSumme = (g: (typeof getraenke)[number]) => g.summe_cent ?? g.einzelpreis_cent * g.menge;
  const getraenkeSumme = getraenke.reduce((x, g) => x + getraenkSumme(g), 0);
  const anmeldungen = (anmeldungenRes.data ?? []).filter((a) => a.stand !== "abgemeldet");
  const veranstaltungenJahr = anmeldungen.filter((a) => (a.veranstaltungen?.beginn ?? "") >= jahresbeginn).length;

  // Namen für die Sätze des Protokolls: wer gehandelt hat, aus dem Verzeichnis.
  const aenderungen = aenderungenRes.data ?? [];
  const handelnde = [...new Set(aenderungen.map((a) => a.gehandelt_von).filter((x): x is string => Boolean(x)))];
  const { data: personen } = handelnde.length
    ? await supabase.from("personen").select("id, vorname, nachname").in("id", handelnde)
    : { data: [] };
  const namen = new Map((personen ?? []).map((p) => [p.id, `${p.vorname} ${p.nachname}`]));
  namen.set(id, name);

  const alle: Eintrag[] = [
    ...buchungen.values(),
    ...notizEintraege(notizenRes.data ?? []),
    ...getraenke.slice(0, 15).map((g): Eintrag => ({
      art: "getraenk",
      wann: g.angelegt_am,
      titel: "Getränk eingetragen",
      text: `${g.menge > 1 ? `${g.menge}× ` : ""}${g.getraenke?.name ?? "Getränk"} · ${formatCents(getraenkSumme(g))}`,
    })),
    ...forderungen.slice(0, 20).map((c): Eintrag => {
      const offenUndOhneMandat = istOffeneForderung(c) && !c.hat_mandat;
      return {
        art: "geld",
        wann: `${c.faellig_ab.slice(0, 10)}T12:00:00Z`,
        ganztags: true,
        titel: c.bezeichnung,
        text: `${formatCents(c.betrag_cent)} · ${CHARGE_KIND_LABEL[c.art as Forderungsart] ?? c.art} · ${
          beschriftung(FORDERUNGSSTAND, c.stand).bezeichnung.toLowerCase()
        }${offenUndOhneMandat ? ", kein Mandat" : ""}`,
        ton: c.stand === "ruecklaeufer" || c.stand === "zur_klaerung" || offenUndOhneMandat ? "rot" : undefined,
      };
    }),
    ...aenderungen.slice(0, reiter === "aenderungen" ? 30 : 8).map((a): Eintrag => {
      const satz = protokollVorgang(a, (x) => namen.get(x));
      return {
        art: "aenderung",
        wann: a.geaendert_am,
        titel: satz.charAt(0).toUpperCase() + satz.slice(1),
        text: a.gehandelt_von && a.gehandelt_von !== id ? `von ${namen.get(a.gehandelt_von) ?? "der Verwaltung"}` : undefined,
      };
    }),
    ...(dienstEintraegeRes.data ?? []).map((d): Eintrag => ({
      art: "dienst",
      wann: `${d.tag}T12:00:00Z`,
      ganztags: true,
      titel: `Arbeitsdienst: ${stundenText(Number(d.stunden))} ${Number(d.stunden) === 1 ? "Stunde" : "Stunden"}`,
      text: d.beschreibung ?? undefined,
    })),
    ...anmeldungen.slice(0, 10).map((a): Eintrag => ({
      art: "veranstaltung",
      wann: a.angemeldet_am,
      titel: `Angemeldet: ${a.veranstaltungen?.titel ?? "Veranstaltung"}`,
      text: a.veranstaltungen?.beginn ? `am ${datum(a.veranstaltungen.beginn)}${a.stand === "wartend" ? " · Warteliste" : ""}` : undefined,
    })),
  ];
  const sichtbar = alle
    .filter((e) => (reiter ? REITER_ARTEN[reiter].includes(e.art) : true))
    .sort((a, b) => b.wann.localeCompare(a.wann))
    .slice(0, 40);
  const heute = tagSchluessel(jetzt.toISOString());
  const gestern = tagSchluessel(new Date(jetzt.getTime() - 864e5).toISOString());
  const tage: { titel: string; eintraege: Eintrag[] }[] = [];
  for (const e of sichtbar) {
    const t = tagTitel(tagSchluessel(e.wann), heute, gestern);
    const letzter = tage.at(-1);
    if (letzter?.titel === t) letzter.eintraege.push(e);
    else tage.push({ titel: t, eintraege: [e] });
  }

  // Ausgetreten: das Blatt „Wieder aufnehmen“ braucht Beitragsarten und Verzeichnis.
  const ausgetreten = Boolean(s?.ende && s.ende < heuteTag && !m.geloescht_am);
  const [aufnahmeArten, aufnahmeVerzeichnis] = ausgetreten
    ? await Promise.all([ladeBeitragsarten(supabase), supabase.rpc("verzeichnis", {}).then((r) => r.data ?? [])])
    : [[], []];

  const reiterLink = (w: string) => {
    const p = new URLSearchParams();
    if (w) p.set("verlauf", w);
    if (herkunft.href !== "/admin/mitglieder") p.set("von", "forderungen");
    const q = p.toString();
    return `/admin/mitglieder/${id}${q ? `?${q}` : ""}`;
  };

  return (
    <div className="mitglied-akte">
      <header className="akte-kopf">
        <div className="titel-mit-zurueck">
          <ZurueckKnopf href={herkunft.href} label={`Zurück zu ${herkunft.text}`} />
          <h1 className="pagetitle">{name}</h1>
        </div>
        <p className="unterzeile">
          {[s?.nummer ? `Nr. ${s.nummer}` : null, s ? `Mitglied seit ${s.beginn.slice(0, 4)}` : "ohne Mitgliedschaft"].filter(Boolean).join(" · ")}
        </p>
      </header>

      <div className="akte-raster">
        <div className="akte-links">
          <section className="akte-karte mitglied-profil" aria-label="Profil">
            <span className="avatar gross" aria-hidden="true">{kurz}</span>
            <div className="marken-reihe">
              <span className={`statusmarke ${marke.laeuft ? "gruen" : ""}`}>{marke.text}</span>
              {gesperrt && <span className="statusmarke rot">gesperrt</span>}
              {ende && ende.stand !== "laeuft" && ende.stand !== "beendet" && <span className="statusmarke gelb">gekündigt</span>}
              {art && <span className="statusmarke">{art.beitragsart_name}</span>}
            </div>
            <nav className="akte-aktionen" aria-label="Aktionen">
              <Aktion href={m.email ? `mailto:${m.email}` : null} label="E-Mail" d="M4 6h16v12H4zM4 7l8 6 8-6" />
              <Aktion href={`/admin/finanzen?abschnitt=forderungen&neu=1&mitglied=${id}`} label="Forderung" d="M17 7.5A6 6 0 1 0 17 16.5M5 10.5h8M5 13.5h8" />
              <Aktion href="#notiz" label="Notiz" d="M4 20h4L19 9l-4-4L4 16zM14 6l4 4" />
              <details className="akte-mehr">
                <summary className="akte-aktion">
                  <span className="kreis" aria-hidden="true">
                    <svg viewBox="0 0 24 24" focusable="false"><path d="M6 12h.01M12 12h.01M18 12h.01" fill="none" stroke="currentColor" strokeWidth="3" strokeLinecap="round" /></svg>
                  </span>
                  <span>Mehr</span>
                </summary>
                <div className="mehr-liste">
                  <Link href={teil("stammdaten")}>Stammdaten</Link>
                  <Link href={teil("mitgliedschaft")}>Mitgliedschaft, Rollen, Vertretung</Link>
                  <Link href={teil("beitraege")}>Beitragsarten</Link>
                  <Link href={teil("forderungen")}>Forderungen</Link>
                  <Link href={teil("bank")}>Bank und Mandat</Link>
                  <Link href={teil("merkmale")}>Merkmale und Einwilligungen</Link>
                  <Link href={teil("zugang")}>Zugang</Link>
                  <Link href={teil("protokoll")}>Änderungsprotokoll</Link>
                  <Link href={teil("austritt")}>Konto löschen</Link>
                </div>
              </details>
            </nav>
          </section>

          <InfoKarte titel="Person" bearbeiten={teil("stammdaten")}>
            <Angabe label="Geburtstag" wert={m.geburtsdatum ? `${datum(m.geburtsdatum)}${alter !== null ? ` (${alter})` : ""}` : "—"} />
            {akte.minderjaehrig && (
              <Angabe label="Vertreten von" wert={vertreten.map((v) => v.vertreter_name).join(", ") || "fehlt"} />
            )}
            {vertritt.length > 0 && <Angabe label="Vertritt" wert={vertritt.map((v) => v.vertretene_name).join(", ")} />}
            {zahler && <Angabe label="Es zahlt" wert={zahler.name} />}
            <Angabe label="Notfallkontakt" wert={m.notfall_name ? `${m.notfall_name}${m.notfall_beziehung ? ` (${m.notfall_beziehung})` : ""}` : "fehlt"} />
            {rollen.length > 0 && <Angabe label="Rollen" wert={rollen.join(", ")} />}
          </InfoKarte>

          <InfoKarte titel="Kontakt" bearbeiten={teil("stammdaten")}>
            <Angabe label="E-Mail" wert={m.email ?? "—"} />
            <Angabe label="Mobil" wert={telefon ?? "—"} />
            <Angabe
              label="Adresse"
              wert={[m.strasse?.trim(), [m.plz?.trim(), m.ort?.trim()].filter(Boolean).join(" ")].filter(Boolean).join(", ") || "—"}
            />
          </InfoKarte>

          <InfoKarte titel="Tennis" bearbeiten={teil("stammdaten")}>
            <Angabe label="Leistungsklasse" wert={m.lk ?? "—"} />
            <Angabe
              label="Spielrecht"
              wert={s ? `${SPIELRECHT[s.spielrecht] ?? s.spielrecht}${s.spielrecht_seit ? ` seit ${s.spielrecht_seit.slice(0, 4)}` : ""}` : "—"}
            />
          </InfoKarte>
        </div>

        <section className="akte-karte akte-verlauf" aria-label="Verlauf">
          <nav className="verlauf-reiter" aria-label="Verlauf filtern">
            {VERLAUF_REITER.map((r) => (
              <Link key={r.wert} href={reiterLink(r.wert)} aria-current={r.wert === reiter ? "page" : undefined} scroll={false}>
                {r.label}
              </Link>
            ))}
          </nav>
          <NotizFeld mitglied={id} />
          {tage.length === 0 ? (
            <p className="verlauf-leer">Hier steht noch nichts.</p>
          ) : (
            tage.map((t) => (
              <div key={t.titel} className="verlauf-tag">
                <h3>{t.titel}</h3>
                <ol>
                  {t.eintraege.map((e, i) => (
                    <li key={i} className={`verlauf-eintrag art-${e.art}${e.ton ? ` ${e.ton}` : ""}`}>
                      <span className="verlauf-symbol" aria-hidden="true">
                        <svg viewBox="0 0 24 24" focusable="false"><path d={SYMBOL[e.art]} fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" /></svg>
                      </span>
                      <div className="verlauf-text">
                        <b>{e.titel}</b>
                        {e.text && <span>{e.text}</span>}
                        {e.notiz && <p className="verlauf-notiz">{e.notiz}</p>}
                        {e.notizId && <NotizLoeschen mitglied={id} notiz={e.notizId} text={e.notiz ?? ""} />}
                      </div>
                      {!e.ganztags && <time dateTime={e.wann}>{uhrzeit(e.wann)}</time>}
                    </li>
                  ))}
                </ol>
              </div>
            ))
          )}
          <Link className="verlauf-mehr" href={teil("protokoll")}>Ganzes Änderungsprotokoll</Link>
        </section>

        <div className="akte-rechts">
          <section className="akte-karte geld-karte" id="geld" aria-labelledby="h-akte-geld">
            <div className="karte-kopf">
              <h2 id="h-akte-geld">Geld</h2>
              <Link href={teil("forderungen")}>Alle</Link>
            </div>
            <p className={`geld-summe tnum${offenSumme > 0 ? " offen" : ""}`}>{formatCents(offenSumme)}</p>
            <p className="geld-info">
              {offenSumme > 0
                ? `offen · ${aeltesteOffen?.bezeichnung ?? ""}${aeltesteOffen ? `, fällig seit ${datum(aeltesteOffen.faellig_ab.slice(0, 10)).slice(0, 6)}` : ""}`
                : "nichts offen"}
            </p>
            {zahler ? (
              <p className="geld-mandat ok">Es zahlt {zahler.name}</p>
            ) : mandatAktiv ? (
              <p className="geld-mandat ok">SEPA-Mandat gültig</p>
            ) : (
              <>
                <p className="geld-mandat warnung" role="note">Kein SEPA-Mandat. Ohne Mandat geht nur Überweisung.</p>
                <Link className="knopf haupt breit" href={teil("bank")}>Mandat erfassen</Link>
              </>
            )}
          </section>

          <section className="akte-karte zugang-karte" id="zugang" aria-labelledby="h-akte-zugang">
            <h2 id="h-akte-zugang">Zugang zur App</h2>
            <div className="zugang-stand">
              <span className={`statusmarke ${gesperrt ? "rot" : einladung ? "gelb" : hatLogin ? "gruen" : ""}`}>
                {gesperrt ? "gesperrt" : einladung ? (einladung === "ausstehend" ? "eingeladen" : EINLADUNGS_STATUS_TEXT[einladung]) : hatLogin ? "aktiv" : "kein Zugang"}
              </span>
              <span>
                {gesperrt
                  ? "Anmelden ist gesperrt"
                  : zugang?.letzte_anmeldung
                    ? `zuletzt angemeldet ${datum(zugang.letzte_anmeldung)}`
                    : hatLogin
                      ? "noch nie angemeldet"
                      : zugang?.grund ?? "ohne Zugang"}
              </span>
            </div>
            <div className="zugang-knoepfe">
              <Link className="knopf leise klein" href={teil("zugang")}>{einladung ? "Erneut senden" : gesperrt ? "Sperre aufheben" : "Zugang verwalten"}</Link>
              <Link className="knopf leise klein" href={teil("stammdaten")}>E-Mail ändern</Link>
            </div>
          </section>

          <section className="akte-karte jahr-karte" aria-labelledby="h-akte-jahr">
            <h2 id="h-akte-jahr">Dieses Jahr</h2>
            <dl>
              <div><dt>Buchungen</dt><dd className="tnum">{buchungenJahr}</dd></div>
              <div><dt>Getränke</dt><dd className="tnum">{formatCents(getraenkeSumme)}</dd></div>
              <div>
                <dt>Arbeitsdienst</dt>
                <dd className="tnum">{dienst ? `${stundenText(Number(dienst.ist))} von ${stundenText(Number(dienst.soll))} Std` : "–"}</dd>
              </div>
              <div><dt>Veranstaltungen</dt><dd className="tnum">{veranstaltungenJahr}</dd></div>
            </dl>
          </section>

          {s && !s.ende && (
            <Link className="akte-karte beenden" href={teil("mitgliedschaft")}>Mitgliedschaft beenden …</Link>
          )}
          {ausgetreten && s?.ende && (
            <section className="akte-karte wieder-karte" aria-labelledby="h-akte-wieder">
              <h2 id="h-akte-wieder">Ausgetreten</h2>
              <p className="geld-info">Mitglied bis {datum(s.ende)}</p>
              <WiederAufnehmen
                personId={id}
                name={name}
                heute={heuteTag}
                fruehestens={naechsterTag(s.ende)}
                beitragsarten={aufnahmeArten}
                verzeichnis={aufnahmeVerzeichnis}
                bisherigerZahler={s.zahler_id}
              />
            </section>
          )}
        </div>
      </div>
    </div>
  );
}

function Aktion({ href, label, d }: { href: string | null; label: string; d: string }) {
  const inhalt = (
    <>
      <span className="kreis" aria-hidden="true">
        <svg viewBox="0 0 24 24" focusable="false"><path d={d} fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" /></svg>
      </span>
      <span>{label}</span>
    </>
  );
  return href ? (
    <a className="akte-aktion" href={href}>{inhalt}</a>
  ) : (
    <span className="akte-aktion aus" aria-disabled="true" title={`Keine ${label} hinterlegt`}>{inhalt}</span>
  );
}

function InfoKarte({ titel, bearbeiten, children }: { titel: string; bearbeiten: string; children: ReactNode }) {
  return (
    <section className="akte-karte info-karte" aria-label={titel}>
      <div className="karte-kopf">
        <h2>{titel}</h2>
        <Link href={bearbeiten} aria-label={`${titel} bearbeiten`} className="stift">
          <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M4 20h4L19 9l-4-4L4 16zM14 6l4 4" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" /></svg>
        </Link>
      </div>
      <dl>{children}</dl>
    </section>
  );
}

function Angabe({ label, wert }: { label: string; wert: string }) {
  return (
    <div>
      <dt>{label}</dt>
      <dd>{wert}</dd>
    </div>
  );
}

const SYMBOL: Record<Art, string> = {
  buchung: "M4 4h16v16H4zM12 4v16M4 12h16",
  notiz: "M4 20h4L19 9l-4-4L4 16zM14 6l4 4",
  getraenk: "M7 3h10l-1.5 18h-7zM7.5 8h9",
  geld: "M17 7.5A6 6 0 1 0 17 16.5M5 10.5h8M5 13.5h8",
  aenderung: "M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM5 21a7 7 0 0 1 14 0",
  dienst: "M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM12 7v5l3 2",
  veranstaltung: "M4 6h16v14H4zM4 10h16M9 3v4M15 3v4",
};
