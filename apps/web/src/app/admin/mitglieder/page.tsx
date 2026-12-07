import Link from "next/link";
import { EINLADUNGS_STATUS_TEXT, formatCents, memberCategory, rollenMarken, translateDbError, type MemberCategory } from "@tcm/core";
import { ladeEinladungsstatus } from "@/lib/einladungen";
import { createServerSupabase } from "@/lib/supabase/server";
import { MitgliederKopf } from "@/components/MitgliederKopf";
import { MitgliederExport, MitgliederTabelle, type MitgliedZeile } from "@/components/MitgliederTabelle";
import { FilterMenue } from "@/components/FilterMenue";
import { ladeBeitragsarten } from "@/lib/beitragsarten";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { Leerzustand } from "@/components/Leerzustand";
import { LiveSuche } from "@/components/LiveSuche";

export const dynamic = "force-dynamic";

/** Welche Datensaetze die Datenbank liefert (member_overview) */
const BESTAND = ["aktiv", "archiviert", "alle"] as const;

/** Rollen-Filter aus früheren Chips (?art=trainer) - alte Links wirken weiter. */
const ROLLEN = ["trainer", "vorstand", "platzwart", "admins"] as const;
type Rolle = (typeof ROLLEN)[number];

/**
 * Die Ansichten über der Tabelle (Board VwMitglieder): fest vorgegeben, je
 * mit Anzahl. „Ausgetreten“ zeigt archivierte Datensätze.
 */
type Ansicht = "" | "ohne-mandat" | "offen" | "ohne-login" | "neu" | "ausgetreten" | "onboarding" | MemberCategory | Rolle;
const ANSICHTEN: { wert: Ansicht; label: string }[] = [
  { wert: "", label: "Alle aktiven" },
  { wert: "ohne-mandat", label: "Ohne Mandat" },
  { wert: "offen", label: "Offener Betrag" },
  { wert: "ohne-login", label: "Ohne Login" },
  { wert: "neu", label: "Neu seit 30 Tagen" },
  { wert: "ausgetreten", label: "Ausgetreten" },
];
const WEITERE_ANSICHTEN: Ansicht[] = ["onboarding", "aktiv", "jugend", "passiv", ...ROLLEN];

const JE_SEITE = 50;

type Parameter = {
  q?: string; filter?: string; art?: string; seite?: string; sort?: string; neu?: string;
  beitrag?: string | string[]; mannschaft?: string | string[]; mandat?: string; login?: string;
  eintritt?: string | string[]; alter?: string | string[];
};
const liste = (w: string | string[] | undefined) => (w === undefined ? [] : Array.isArray(w) ? w : [w]);

/** Altersgruppe aus dem Geburtstag am heutigen Tag */
function altersgruppe(geburtstag: string | null, heute: Date): string | null {
  if (!geburtstag) return null;
  const g = new Date(`${geburtstag}T12:00:00Z`);
  let jahre = heute.getUTCFullYear() - g.getUTCFullYear();
  const m = heute.getUTCMonth() - g.getUTCMonth();
  if (m < 0 || (m === 0 && heute.getUTCDate() < g.getUTCDate())) jahre -= 1;
  return jahre < 18 ? "unter18" : jahre < 30 ? "18-29" : jahre < 60 ? "30-59" : "60plus";
}
const ALTER = [
  { wert: "unter18", label: "unter 18" },
  { wert: "18-29", label: "18 bis 29" },
  { wert: "30-59", label: "30 bis 59" },
  { wert: "60plus", label: "60 und älter" },
];

/**
 * Die Mitgliederliste (Board VwMitglieder)
 *
 * Kopf mit Zahl der Aktiven und wartenden Anträge, rechts Export und „Neues
 * Mitglied“. Darunter die Ansichten mit Anzahl, Suche und Filtermenüs, dann
 * die Tabelle; eine Zeile führt zur Seite des Mitglieds.
 *
 * Die Liste selbst kommt weiter aus member_overview; Mitgliedschaft,
 * Mannschaft, Mandat und offener Betrag werden daneben gelesen und hier nur
 * zusammengestellt.
 */
export default async function MitgliederSeite({
  searchParams,
}: {
  searchParams: Promise<Parameter>;
}) {
  const p = await searchParams;
  const { q, filter, seite } = p;
  // Ohne ?art= entscheidet die Rolle aus ?filter= (Trainer, Vorstand, …);
  // die leere Ansicht „Alle aktiven“ darf sie nicht verdecken.
  const ansichtWahl: Ansicht = p.art && ([...ANSICHTEN.map((a) => a.wert), ...WEITERE_ANSICHTEN] as string[]).includes(p.art)
    ? (p.art as Ansicht)
    : ROLLEN.find((r) => r === filter) ?? "";
  // „Ausgetreten“ braucht die archivierten Datensätze, sonst gilt der Bestand.
  const gewaehlt = ansichtWahl === "ausgetreten" ? "archiviert" : (BESTAND as readonly string[]).includes(filter ?? "") ? filter! : "aktiv";
  const suche = (q ?? "").trim().slice(0, 60);
  const beitragWahl = liste(p.beitrag);
  const mannschaftWahl = liste(p.mannschaft);
  const eintrittWahl = liste(p.eintritt);
  const alterWahl = liste(p.alter);
  const mandatWahl = p.mandat === "gueltig" || p.mandat === "fehlt" ? p.mandat : "";
  const loginWahl = p.login === "aktiv" || p.login === "eingeladen" || p.login === "kein" ? p.login : "";
  const absteigend = p.sort === "za";
  const jetzt = new Date();
  const jahr = Number(new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin", year: "numeric" }).format(jetzt));
  const supabase = await createServerSupabase();

  // Eine Abfrage statt drei verschachtelter: member_overview filtert, sortiert
  // und begrenzt in der Datenbank. Der Suchbegriff geht als Parameter hinein
  // und nicht in einen Filterausdruck - ein Komma im Namen kann ihn deshalb
  // nicht zerlegen.
  const [{ data, error }, beitraegeRes, zuordnungRes, mannschaftenRes, mandateRes, offenRes, beitragsarten, antraegeRes] =
    await Promise.all([
      supabase.rpc("member_overview", {
        p_filter: gewaehlt,
        p_query: suche || undefined,
        p_limit: 1000,
      }),
      supabase.from("member_fees").select("member_id, fee_types(code, name, sort_order)").eq("year", jahr),
      supabase.from("members").select("id, team_id, is_team_captain, onboarding_completed_at, created_at"),
      supabase.from("teams").select("id, name").order("name"),
      supabase.from("sepa_mandates").select("member_id").eq("status", "active"),
      supabase
        .from("charges")
        .select("member_id, amount_cents")
        .in("status", ["open", "notified", "returned"]),
      ladeBeitragsarten(supabase),
      supabase.from("membership_applications").select("id", { count: "exact", head: true }).eq("status", "new"),
    ]);

  if (error) {
    return <Fehlerzustand text={translateDbError(error)} />;
  }

  // Mehrere Beitragsarten je Jahr sind moeglich, etwa Beitrag und Pfand.
  const beitrag = new Map<string, { code: string; name: string; sort_order: number }[]>();
  for (const b of beitraegeRes.data ?? []) {
    if (b.fee_types) beitrag.set(b.member_id, [...(beitrag.get(b.member_id) ?? []), b.fee_types]);
  }
  const zuordnung = new Map((zuordnungRes.data ?? []).map((m) => [m.id, m]));
  const mannschaft = new Map((mannschaftenRes.data ?? []).map((t) => [t.id, t.name]));
  const mitMandat = new Set((mandateRes.data ?? []).map((m) => m.member_id));
  const offen = new Map<string, number>();
  for (const c of offenRes.data ?? []) offen.set(c.member_id, (offen.get(c.member_id) ?? 0) + c.amount_cents);
  const nebenFehler = beitraegeRes.error ?? zuordnungRes.error ?? mannschaftenRes.error ?? mandateRes.error ?? offenRes.error;

  // Neue Mitglieder, deren Onboarding offen ist: Stand der Einladung (O24).
  const offeneIds = (data ?? [])
    .filter((m) => { const z = zuordnung.get(m.id); return z && !z.onboarding_completed_at; })
    .map((m) => m.id);
  const einladungen = await ladeEinladungsstatus(offeneIds);

  const zeilen = (data ?? []).map((m) => {
    const fees = (beitrag.get(m.id) ?? []).sort((a, b) => a.sort_order - b.sort_order);
    const z = zuordnung.get(m.id);
    return {
      ...m,
      beitragsart: fees.map((f) => f.name).join(" + ") || null,
      kategorie: memberCategory(fees),
      mannschaft: z?.team_id ? mannschaft.get(z.team_id) ?? null : null,
      is_team_captain: z?.is_team_captain ?? false,
      mandat: mitMandat.has(m.id),
      offenCents: offen.get(m.id) ?? 0,
      einladung: einladungen.get(m.id) ?? null,
      beitragCodes: fees.map((f) => f.code),
      teamId: z?.team_id ?? null,
      angelegt: z?.created_at ?? null,
    };
  });

  const vor30 = new Date(jetzt.getTime() - 30 * 24 * 3600_000).toISOString().slice(0, 10);
  const login = (z: (typeof zeilen)[number]): "aktiv" | "eingeladen" | "kein" =>
    z.einladung ? "eingeladen" : z.has_login ? "aktiv" : "kein";

  /** Passt die Zeile zur Ansicht? */
  function inAnsicht(z: (typeof zeilen)[number], a: Ansicht): boolean {
    switch (a) {
      case "": case "ausgetreten": return true;
      case "ohne-mandat": return !z.mandat;
      case "offen": return z.offenCents > 0;
      case "ohne-login": return login(z) === "kein";
      case "neu": return (z.started_on ?? z.angelegt ?? "") >= vor30;
      case "onboarding": return z.einladung !== null;
      case "trainer": return z.is_trainer;
      case "admins": return z.is_admin;
      case "vorstand": return z.roles.includes("board");
      case "platzwart": return z.roles.includes("groundskeeper");
      default: return z.kategorie === a;
    }
  }
  /** Passt die Zeile zu den Filtermenüs? */
  function inFiltern(z: (typeof zeilen)[number]): boolean {
    if (beitragWahl.length > 0 && !z.beitragCodes.some((c) => beitragWahl.includes(c))) return false;
    if (mannschaftWahl.length > 0 && !mannschaftWahl.includes(z.teamId ?? "ohne")) return false;
    if (mandatWahl && (mandatWahl === "gueltig") !== z.mandat) return false;
    if (loginWahl && login(z) !== loginWahl) return false;
    if (eintrittWahl.length > 0 && !eintrittWahl.includes((z.started_on ?? "").slice(0, 4))) return false;
    if (alterWahl.length > 0 && !alterWahl.includes(altersgruppe(z.birthday, jetzt) ?? "")) return false;
    return true;
  }

  const gefiltert = zeilen
    .filter((z) => inAnsicht(z, ansichtWahl) && inFiltern(z))
    .sort((a, b) => {
      const v = `${a.last_name} ${a.first_name}`.localeCompare(`${b.last_name} ${b.first_name}`, "de");
      return absteigend ? -v : v;
    });
  const seiten = Math.max(1, Math.ceil(gefiltert.length / JE_SEITE));
  const seiteNr = Math.min(seiten, Math.max(1, Number(seite) || 1));
  const sichtbar = gefiltert.slice((seiteNr - 1) * JE_SEITE, seiteNr * JE_SEITE);

  // Anzahlen in den Menüs: innerhalb der Ansicht, ohne den eigenen Filter
  const basis = zeilen.filter((z) => inAnsicht(z, ansichtWahl));
  const zaehle = (f: (z: (typeof zeilen)[number]) => boolean) => basis.filter(f).length;
  const eintrittsjahre = [...new Set(zeilen.map((z) => (z.started_on ?? "").slice(0, 4)).filter(Boolean))].sort().reverse().slice(0, 8);
  // Die Beitragsarten dieses Jahres, in ihrer Reihenfolge
  const arten = [...new Map(
    (beitraegeRes.data ?? []).flatMap((b) => (b.fee_types ? [[b.fee_types.code, b.fee_types] as const] : [])),
  ).values()].sort((a, b) => a.sort_order - b.sort_order);
  const aktiveAnzahl = zeilen.filter((z) => z.status === "active").length;
  const antraege = antraegeRes.count ?? 0;

  /** Alle Parameter behalten, einzelne ändern. */
  function link(aenderung: Partial<Record<"art" | "seite" | "sort", string>>): string {
    const u = new URLSearchParams();
    const art = aenderung.art ?? ansichtWahl;
    if (art) u.set("art", art);
    if (filter && filter !== "aktiv" && (BESTAND as readonly string[]).includes(filter) && art !== "ausgetreten") u.set("filter", filter);
    if (suche) u.set("q", suche);
    for (const b of beitragWahl) u.append("beitrag", b);
    for (const m of mannschaftWahl) u.append("mannschaft", m);
    if (mandatWahl) u.set("mandat", mandatWahl);
    if (loginWahl) u.set("login", loginWahl);
    for (const e of eintrittWahl) u.append("eintritt", e);
    for (const a of alterWahl) u.append("alter", a);
    const sort = aenderung.sort ?? (absteigend ? "za" : "");
    if (sort) u.set("sort", sort);
    if (aenderung.seite && aenderung.seite !== "1") u.set("seite", aenderung.seite);
    const s = u.toString();
    return `/admin/mitglieder${s ? `?${s}` : ""}`;
  }

  const tabelle: MitgliedZeile[] = sichtbar.map((m) => ({
    id: m.id,
    vorname: m.first_name,
    nachname: m.last_name,
    nummer: m.number || null,
    email: m.email || null,
    beitragsart: m.beitragsart,
    mannschaft: m.mannschaft,
    mandat: m.mandat,
    login: login(m),
    loginText: m.einladung ? EINLADUNGS_STATUS_TEXT[m.einladung].replace("Einladung ausstehend", "eingeladen") : m.has_login ? "aktiv" : "kein Login",
    offen: m.offenCents > 0 ? formatCents(m.offenCents) : null,
    zusatz: [
      m.status === "archived" ? "archiviert" : m.status === "inactive" ? "inaktiv" : null,
      ...rollenMarken(m),
    ].filter(Boolean).join(" · ") || null,
  }));
  const exportZeilen: MitgliedZeile[] = gefiltert.map((m) => ({
    id: m.id, vorname: m.first_name, nachname: m.last_name, nummer: m.number || null, email: m.email || null,
    beitragsart: m.beitragsart, mannschaft: m.mannschaft, mandat: m.mandat, login: login(m),
    loginText: login(m) === "aktiv" ? "aktiv" : login(m) === "eingeladen" ? "eingeladen" : "kein Login",
    offen: m.offenCents > 0 ? formatCents(m.offenCents) : null, zusatz: null,
  }));
  const filterAktiv = beitragWahl.length + mannschaftWahl.length + eintrittWahl.length + alterWahl.length > 0
    || mandatWahl !== "" || loginWahl !== "" || suche !== "";

  return (
    <div className="verwaltung mitglieder mitglieder-neu">
      <header className="verwaltung-kopf">
        <div>
          <div className="titelzeile"><h1 className="pagetitle">Mitglieder</h1></div>
          <p className="unterzeile">
            {aktiveAnzahl} aktiv{antraege > 0 && <> · <Link href="/admin/mitglieder/antraege">{antraege} {antraege === 1 ? "Antrag wartet" : "Anträge warten"}</Link></>}
          </p>
        </div>
        <div className="kopf-aktionen">
          <MitgliederExport zeilen={exportZeilen} />
          <MitgliederKopf beitragsarten={beitragsarten} offen={p.neu === "1"} />
        </div>
      </header>

      <nav className="ansichten" aria-label="Ansichten">
        {ANSICHTEN.map((a) => (
          <Link key={a.label} href={link({ art: a.wert, seite: "1" })} aria-current={a.wert === ansichtWahl ? "true" : undefined}>
            {a.label}
            {a.wert !== "ausgetreten" && <span className="zahl tnum">{zeilen.filter((z) => inAnsicht(z, a.wert)).length}</span>}
          </Link>
        ))}
      </nav>

      <form className="mitglieder-filter" role="search">
        {ansichtWahl && <input type="hidden" name="art" value={ansichtWahl} />}
        {absteigend && <input type="hidden" name="sort" value="za" />}
        <label className="suchfeld">
          <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
            <path d="M11 18a7 7 0 1 0 0-14 7 7 0 0 0 0 14zM20 20l-4-4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" />
          </svg>
          <LiveSuche defaultValue={suche} placeholder="Name, Nummer oder E-Mail" aria-label="Mitglieder durchsuchen" />
        </label>
        <FilterMenue
          name="beitrag"
          titel="Beitragsart"
          gewaehlt={beitragWahl}
          werte={arten.map((b) => ({ wert: b.code, label: b.name, anzahl: zaehle((z) => z.beitragCodes.includes(b.code)) }))}
        />
        <FilterMenue
          name="mannschaft"
          titel="Mannschaft"
          gewaehlt={mannschaftWahl}
          werte={[
            ...(mannschaftenRes.data ?? []).map((t) => ({ wert: t.id, label: t.name, anzahl: zaehle((z) => z.teamId === t.id) })),
            { wert: "ohne", label: "ohne Mannschaft", anzahl: zaehle((z) => z.teamId === null) },
          ]}
        />
        <FilterMenue
          name="mandat"
          titel="Mandat"
          einzeln
          gewaehlt={mandatWahl ? [mandatWahl] : []}
          werte={[
            { wert: "gueltig", label: "gültig", anzahl: zaehle((z) => z.mandat) },
            { wert: "fehlt", label: "fehlt", anzahl: zaehle((z) => !z.mandat) },
          ]}
        />
        <FilterMenue
          name="login"
          titel="Login"
          einzeln
          gewaehlt={loginWahl ? [loginWahl] : []}
          werte={[
            { wert: "aktiv", label: "aktiv", anzahl: zaehle((z) => login(z) === "aktiv") },
            { wert: "eingeladen", label: "eingeladen", anzahl: zaehle((z) => login(z) === "eingeladen") },
            { wert: "kein", label: "kein Login", anzahl: zaehle((z) => login(z) === "kein") },
          ]}
        />
        <FilterMenue
          name="eintritt"
          titel="Eintritt"
          gewaehlt={eintrittWahl}
          werte={eintrittsjahre.map((j) => ({ wert: j, label: j, anzahl: zaehle((z) => (z.started_on ?? "").startsWith(j)) }))}
        />
        <FilterMenue
          name="alter"
          titel="Alter"
          gewaehlt={alterWahl}
          werte={ALTER.map((a) => ({ ...a, anzahl: zaehle((z) => altersgruppe(z.birthday, jetzt) === a.wert) }))}
        />
        <span className="filter-luecke" />
        {filterAktiv && (
          <Link className="textknopf" href={ansichtWahl ? `/admin/mitglieder?art=${ansichtWahl}` : "/admin/mitglieder"}>Zurücksetzen</Link>
        )}
      </form>

      {nebenFehler && (
        <div className="hinweis fehler">
          Mitgliedschaft, Mandat oder offene Beträge konnten nicht vollständig geladen werden.
        </div>
      )}

      {sichtbar.length === 0 ? (
        <Leerzustand
          text="Keine Mitglieder gefunden."
          aktion={filterAktiv || ansichtWahl || gewaehlt !== "aktiv" ? { href: "/admin/mitglieder", label: "Filter zurücksetzen" } : undefined}
        />
      ) : (
        <>
          <MitgliederTabelle zeilen={tabelle} sortLink={link({ sort: absteigend ? "" : "za", seite: "1" })} absteigend={absteigend} />
          <div className="tabellenfuss">
            <span>
              {gefiltert.length} Mitglieder · {sichtbar.length} angezeigt
            </span>
            {seiten > 1 && (
              <div className="blaettern">
                {seiteNr > 1 ? (
                  <Link className="knopf leise klein" href={link({ seite: String(seiteNr - 1) })}>Zurück</Link>
                ) : (
                  <span className="knopf leise klein" aria-disabled="true">Zurück</span>
                )}
                {seiteNr < seiten ? (
                  <Link className="knopf leise klein" href={link({ seite: String(seiteNr + 1) })}>Weiter</Link>
                ) : (
                  <span className="knopf leise klein" aria-disabled="true">Weiter</span>
                )}
              </div>
            )}
          </div>
        </>
      )}
    </div>
  );
}
