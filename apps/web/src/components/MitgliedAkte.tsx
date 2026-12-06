import Link from "next/link";
import type { ReactNode } from "react";
import { CHARGE_KIND_LABEL, EINLADUNGS_STATUS_TEXT, formatCents, PROTOKOLL_BEREICHE, protokollBereich, rollenMarken } from "@tcm/core";
import { ladeEinladungsstatus } from "@/lib/einladungen";
import { createServerSupabase } from "@/lib/supabase/server";
import { NotizFeld } from "@/components/NotizFeld";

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
  ton?: "rot";
}

const REITER_ARTEN: Record<Exclude<VerlaufReiter, "">, Art[]> = {
  geld: ["geld", "getraenk"],
  buchungen: ["buchung"],
  notizen: ["notiz"],
  aenderungen: ["aenderung"],
};

const TABELLE: Record<string, string> = {
  members: "Stammdaten",
  memberships: "Mitgliedschaft",
  member_roles: "Rolle",
  member_fees: "Beitragsart",
  bank_accounts: "Bankverbindung",
  sepa_mandates: "SEPA-Mandat",
  member_attribute_values: "Merkmal",
};
const FELD: Record<string, string> = {
  first_name: "Vorname", last_name: "Nachname", birthday: "Geburtstag", email: "E-Mail", phone: "Telefon",
  mobile: "Mobil", street: "Straße", postcode: "PLZ", city: "Ort", status: "Status", team_id: "Mannschaft",
  tennis_lk: "LK", is_team_captain: "Mannschaftsführer", notes: "Notizen", playing_right: "Spielrecht",
  emergency_contact_name: "Notfallkontakt", role: "Rolle", started_on: "Eintritt", ended_on: "Austritt",
};
const SPIELRECHT: Record<string, string> = { none: "keine Teilnahme", own_club: "TC Muckensturm", second_club: "Zweitverein" };

const ZONE = "Europe/Berlin";
const tagSchluessel = (iso: string) => new Intl.DateTimeFormat("sv-SE", { timeZone: ZONE }).format(new Date(iso));
const uhrzeit = (iso: string) => new Intl.DateTimeFormat("de-DE", { timeZone: ZONE, hour: "2-digit", minute: "2-digit" }).format(new Date(iso));
const datum = (iso: string) => new Intl.DateTimeFormat("de-DE", { timeZone: ZONE, day: "2-digit", month: "2-digit", year: "numeric" }).format(new Date(iso.length === 10 ? `${iso}T12:00:00Z` : iso));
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

/** Notizen: jede Zeile „TT.MM.JJJJ HH:MM · Name: Text“ wird ein Eintrag (notizAnhaengen). */
function notizEintraege(notes: string | null, angelegt: string): Eintrag[] {
  if (!notes?.trim()) return [];
  const aus: Eintrag[] = [];
  const rest: string[] = [];
  for (const zeile of notes.split("\n")) {
    const m = zeile.match(/^(\d\d)\.(\d\d)\.(\d{4}) (\d\d):(\d\d) · ([^:]+): (.*)$/);
    if (m) {
      const wann = new Date(`${m[3]}-${m[2]}-${m[1]}T${m[4]}:${m[5]}:00`);
      // Die Zeit steht in Berliner Zeit; ein Versatz von einer Stunde fällt im Verlauf nicht auf.
      aus.push({ art: "notiz", wann: wann.toISOString(), titel: `Notiz von ${m[6]}`, notiz: m[7] });
    } else if (zeile.trim()) {
      rest.push(zeile.trim());
    }
  }
  if (rest.length) aus.push({ art: "notiz", wann: angelegt, ganztags: true, titel: "Notiz", notiz: rest.join(" ") });
  return aus;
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
    mitgliedRes, mitgliedschaftRes, beitraegeRes, chargesRes, finanzenRes, dienstRes, dienstEintraegeRes,
    zugangRes, aenderungenRes, notizenRes, spieleRes, eigeneRes, getraenkeRes, anmeldungenRes,
  ] = await Promise.all([
    supabase
      .from("members")
      .select("id, first_name, last_name, birthday, email, phone, mobile, street, postcode, city, status, auth_user_id, login_disabled_at, onboarding_completed_at, emergency_contact_name, emergency_contact_relation, tennis_lk, playing_right, playing_right_since, is_trainer, is_team_captain, created_at, teams(name), member_roles!member_roles_member_id_fkey(role)")
      .eq("id", id)
      .maybeSingle(),
    supabase.from("memberships").select("number, started_on, ended_on").eq("member_id", id).order("started_on", { ascending: false }).limit(1).maybeSingle(),
    supabase.from("member_fees").select("fee_types(name, code)").eq("member_id", id).eq("year", jahr),
    supabase.from("charges").select("id, description, kind, amount_cents, status, due_date, created_at").eq("member_id", id).order("created_at", { ascending: false }).limit(40),
    supabase.rpc("member_finances", { p_member_id: id }),
    supabase.rpc("work_duty_overview", { p_year: jahr }),
    supabase.from("work_duty_entries").select("worked_on, hours, description").eq("member_id", id).order("worked_on", { ascending: false }).limit(10),
    supabase.rpc("member_login_state", { p_member_id: id }),
    supabase.from("change_log").select("id, table_name, action, diff, changed_at").eq("member_id", id).order("changed_at", { ascending: false }).limit(30),
    supabase.rpc("member_notes", { p_member_id: id }),
    supabase.from("booking_players").select("booking_id, bookings(slot, status, kind, title, courts(name), booking_players(member_id, guest_name, members(first_name, last_name)))").eq("member_id", id).order("created_at", { ascending: false }).limit(60),
    supabase.from("bookings").select("id, slot, status, kind, title, created_at, courts(name)").eq("member_id", id).order("created_at", { ascending: false }).limit(60),
    supabase.from("drink_purchases").select("created_at, quantity, total_cents, unit_price_cents, voided_at, drink_items(name)").eq("member_id", id).gte("created_at", jahresbeginn).order("created_at", { ascending: false }).limit(200),
    supabase.from("event_registrations").select("registered_at, status, events(title, starts_at)").eq("member_id", id).order("registered_at", { ascending: false }).limit(30),
  ]);

  const m = mitgliedRes.data;
  if (!m) return <div className="hinweis fehler">Dieses Mitglied gibt es nicht.</div>;

  const s = mitgliedschaftRes.data;
  const arten = (beitraegeRes.data ?? []).map((b) => b.fee_types?.name).filter(Boolean) as string[];
  const charges = chargesRes.data ?? [];
  const offen = charges.filter((c) => ["open", "notified", "returned"].includes(c.status));
  const offenSumme = offen.reduce((x, c) => x + c.amount_cents, 0);
  const aeltesteOffen = [...offen].sort((a, b) => (a.due_date ?? a.created_at).localeCompare(b.due_date ?? b.created_at))[0];
  const finanzen = finanzenRes.data ?? [];
  const mandatAktiv = finanzen.some((f) => f.mandat_status === "active" && f.mandate_id);
  const dienst = (dienstRes.data ?? []).find((d) => d.member_id === id) ?? null;
  const zugang = zugangRes.data?.[0] ?? null;
  const hatLogin = Boolean(m.auth_user_id);
  const gesperrt = hatLogin && Boolean(m.login_disabled_at);
  const einladung = m.onboarding_completed_at ? null : (await ladeEinladungsstatus([id])).get(id) ?? null;
  const name = `${m.first_name} ${m.last_name}`;
  const kurz = `${m.first_name.charAt(0)}${m.last_name.charAt(0)}`.toUpperCase();
  const teil = (t: string) => `/admin/mitglieder/${id}?teil=${t}`;
  const telefon = m.mobile?.trim() || m.phone?.trim() || null;
  const alter = m.birthday ? Math.floor((jetzt.getTime() - new Date(`${m.birthday}T12:00:00Z`).getTime()) / (365.2425 * 864e5)) : null;
  const rollen = rollenMarken({ roles: m.member_roles.map((r) => r.role), is_trainer: m.is_trainer, is_team_captain: m.is_team_captain });

  // Buchungen: als Spieler eingetragen oder selbst gebucht (Training, Sperre)
  const buchungen = new Map<string, Eintrag>();
  let buchungenJahr = 0;
  for (const p of spieleRes.data ?? []) {
    const b = p.bookings;
    const g = b ? slotGrenzen(b.slot) : null;
    if (!b || !g || b.status === "cancelled") continue;
    if (g.von >= jahresbeginn) buchungenJahr += 1;
    const andere = (b.booking_players ?? [])
      .filter((x) => x.member_id !== id)
      .map((x) => (x.members ? `${x.members.first_name} ${x.members.last_name}` : x.guest_name ? `${x.guest_name} (Gast)` : null))
      .filter(Boolean);
    const form = (b.booking_players ?? []).length > 2 ? "Doppel" : "Einzel";
    buchungen.set(p.booking_id, {
      art: "buchung",
      wann: g.von,
      titel: `${b.courts?.name ?? "Platz"} gebucht`,
      text: `${kurzTag(g.von)}, ${uhrzeit(g.von)} · ${form}${andere.length ? ` mit ${andere.join(", ")}` : ""}`,
    });
  }
  for (const b of eigeneRes.data ?? []) {
    const g = slotGrenzen(b.slot);
    if (!g || b.status === "cancelled" || buchungen.has(b.id)) continue;
    buchungen.set(b.id, {
      art: "buchung",
      wann: g.von,
      titel: `${b.courts?.name ?? "Platz"} · ${b.title ?? (b.kind === "blocking" ? "Sperre" : "Buchung")}`,
      text: `${kurzTag(g.von)}, ${uhrzeit(g.von)}–${uhrzeit(g.bis)}`,
    });
  }

  const getraenke = (getraenkeRes.data ?? []).filter((g) => !g.voided_at);
  const getraenkeSumme = getraenke.reduce((x, g) => x + (g.total_cents ?? g.unit_price_cents * g.quantity), 0);
  const anmeldungen = (anmeldungenRes.data ?? []).filter((a) => a.status !== "cancelled");
  const veranstaltungenJahr = anmeldungen.filter((a) => (a.events?.starts_at ?? "") >= jahresbeginn).length;

  const alle: Eintrag[] = [
    ...buchungen.values(),
    ...notizEintraege(notizenRes.data ?? null, m.created_at),
    ...getraenke.slice(0, 15).map((g): Eintrag => ({
      art: "getraenk",
      wann: g.created_at,
      titel: "Getränk eingetragen",
      text: `${g.quantity > 1 ? `${g.quantity}× ` : ""}${g.drink_items?.name ?? "Getränk"} · ${formatCents(g.total_cents ?? g.unit_price_cents * g.quantity)}`,
    })),
    ...charges.slice(0, 20).map((c): Eintrag => ({
      art: "geld",
      wann: c.created_at,
      titel: c.description,
      text: `${formatCents(c.amount_cents)} · ${CHARGE_KIND_LABEL[c.kind] ?? c.kind} · ${
        { open: "offen", notified: "angekündigt", submitted: "im Einzug", settled: "bezahlt", returned: "zurückgebucht", waived: "erlassen" }[c.status] ?? c.status
      }${c.status !== "settled" && c.status !== "waived" && !mandatAktiv ? ", kein Mandat" : ""}`,
      ton: c.status === "returned" || (c.status === "open" && !mandatAktiv) ? "rot" : undefined,
    })),
    ...(aenderungenRes.data ?? []).slice(0, reiter === "aenderungen" ? 30 : 8).map((a): Eintrag => {
      const felder = a.diff && typeof a.diff === "object" && !Array.isArray(a.diff)
        ? Object.keys(a.diff).filter((k) => !k.startsWith("_")).map((k) => FELD[k] ?? null).filter(Boolean)
        : [];
      const bereich = protokollBereich(a.table_name);
      const was = TABELLE[a.table_name] ?? (bereich ? PROTOKOLL_BEREICHE[bereich].titel : "Datensatz");
      return {
        art: "aenderung",
        wann: a.changed_at,
        titel: `${was} ${a.action === "INSERT" ? "angelegt" : a.action === "DELETE" ? "entfernt" : "geändert"}`,
        text: felder.length ? felder.slice(0, 4).join(", ") : undefined,
      };
    }),
    ...(dienstEintraegeRes.data ?? []).map((d): Eintrag => ({
      art: "dienst",
      wann: `${d.worked_on}T12:00:00Z`,
      ganztags: true,
      titel: `Arbeitsdienst: ${String(Number(d.hours)).replace(".", ",")} ${Number(d.hours) === 1 ? "Stunde" : "Stunden"}`,
      text: d.description ?? undefined,
    })),
    ...anmeldungen.slice(0, 10).map((a): Eintrag => ({
      art: "veranstaltung",
      wann: a.registered_at,
      titel: `Angemeldet: ${a.events?.title ?? "Veranstaltung"}`,
      text: a.events?.starts_at ? `am ${datum(a.events.starts_at)}${a.status === "waitlisted" ? " · Warteliste" : ""}` : undefined,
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
        <nav className="kopfleiste brotkrumen" aria-label="Pfad">
          <Link href={herkunft.href} className="zurueck">{herkunft.text}</Link>
          <span aria-hidden="true"> / </span>
          <span>{name}</span>
        </nav>
        <h1 className="pagetitle">{name}</h1>
        <p className="unterzeile">
          {[s?.number ? `Nr. ${s.number}` : null, s?.started_on ? `Mitglied seit ${s.started_on.slice(0, 4)}` : null].filter(Boolean).join(" · ")}
        </p>
      </header>

      <div className="akte-raster">
        <div className="akte-links">
          <section className="akte-karte mitglied-profil" aria-label="Profil">
            <span className="avatar gross" aria-hidden="true">{kurz}</span>
            <div className="marken-reihe">
              <span className={`statusmarke ${m.status === "active" ? "gruen" : "rot"}`}>
                {m.status === "active" ? "aktiv" : m.status === "archived" ? "archiviert" : "inaktiv"}
              </span>
              {arten[0] && <span className="statusmarke">{arten[0]}</span>}
              {m.teams?.name && <span className="statusmarke">{m.teams.name}</span>}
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
                  <Link href={teil("mitgliedschaft")}>Mitgliedschaft und Rollen</Link>
                  <Link href={teil("beitraege")}>Beitragsarten</Link>
                  <Link href={teil("forderungen")}>Forderungen</Link>
                  <Link href={teil("bank")}>Bank und Mandat</Link>
                  <Link href={teil("merkmale")}>Merkmale und Einwilligungen</Link>
                  <Link href={teil("zugang")}>Zugang</Link>
                  <Link href={teil("protokoll")}>Änderungsprotokoll</Link>
                </div>
              </details>
            </nav>
          </section>

          <InfoKarte titel="Person" bearbeiten={teil("stammdaten")}>
            <Angabe label="Geburtstag" wert={m.birthday ? `${datum(m.birthday)}${alter !== null ? ` (${alter})` : ""}` : "—"} />
            {(alter ?? 99) < 18 ? (
              <Angabe label="Erziehungsberechtigt" wert={m.emergency_contact_name ?? "fehlt"} />
            ) : (
              <Angabe label="Notfallkontakt" wert={m.emergency_contact_name ? `${m.emergency_contact_name}${m.emergency_contact_relation ? ` (${m.emergency_contact_relation})` : ""}` : "fehlt"} />
            )}
            {rollen.length > 0 && <Angabe label="Rollen" wert={rollen.join(", ")} />}
          </InfoKarte>

          <InfoKarte titel="Kontakt" bearbeiten={teil("stammdaten")}>
            <Angabe label="E-Mail" wert={m.email ?? "—"} />
            <Angabe label="Mobil" wert={telefon ?? "—"} />
            <Angabe
              label="Adresse"
              wert={[m.street?.trim(), [m.postcode?.trim(), m.city?.trim()].filter(Boolean).join(" ")].filter(Boolean).join(", ") || "—"}
            />
          </InfoKarte>

          <InfoKarte titel="Tennis" bearbeiten={teil("stammdaten")}>
            <Angabe label="Leistungsklasse" wert={m.tennis_lk != null ? `LK ${String(m.tennis_lk).replace(".", ",")}` : "—"} />
            <Angabe
              label="Spielrecht"
              wert={`${SPIELRECHT[m.playing_right] ?? m.playing_right}${m.playing_right_since ? ` seit ${m.playing_right_since.slice(0, 4)}` : ""}`}
            />
            <Angabe label="Mannschaft" wert={m.teams?.name ?? "keine"} />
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
                ? `offen · ${aeltesteOffen?.description ?? ""}${aeltesteOffen?.due_date ? `, fällig seit ${datum(aeltesteOffen.due_date).slice(0, 6)}` : ""}`
                : "nichts offen"}
            </p>
            {mandatAktiv ? (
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
                  : zugang?.last_sign_in
                    ? `zuletzt angemeldet ${datum(zugang.last_sign_in)}`
                    : hatLogin
                      ? "noch nie angemeldet"
                      : "ohne Login"}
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
                <dd className="tnum">{dienst ? `${Number(dienst.completed_hours)} von ${Number(dienst.required_hours)} Std` : "–"}</dd>
              </div>
              <div><dt>Veranstaltungen</dt><dd className="tnum">{veranstaltungenJahr}</dd></div>
            </dl>
          </section>

          {m.status !== "archived" && (
            <Link className="akte-karte beenden" href={teil("austritt")}>Mitgliedschaft beenden …</Link>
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
