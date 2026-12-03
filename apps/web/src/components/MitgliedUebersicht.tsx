import Link from "next/link";
import { berlinDay, CHARGE_KIND_LABEL, EINLADUNGS_STATUS_TEXT, formatCents, isoDateLabel, rollenMarken } from "@tcm/core";
import { ladeEinladungsstatus } from "@/lib/einladungen";
import { createServerSupabase } from "@/lib/supabase/server";
import { Gruppenkopf, Listenzeile } from "@/components/Listenzeile";

/** Die Unterseiten eines Mitglieds (?teil=…) */
export type MitgliedTeil =
  | "stammdaten" | "mitgliedschaft" | "beitraege" | "forderungen" | "bank"
  | "merkmale" | "zugang" | "protokoll" | "austritt";

const OFFEN = ["open", "notified", "returned"] as const;
/** Erledigt aus Sicht des Mitglieds: bezahlt oder schon im Einzug. */
const BISHER = ["settled", "submitted"] as const;

const MANDAT_STAND: Record<string, { text: string; ton: "gruen" | "rot" | "leise" }> = {
  active: { text: "gültig", ton: "gruen" },
  revoked: { text: "widerrufen", ton: "rot" },
  expired: { text: "abgelaufen", ton: "rot" },
};

/** Woher ein Link auf das Mitglied kommt (?von=…): Ziel und Text des Zurück-Links. */
export const MITGLIED_HERKUNFT: Record<string, { href: string; text: string }> = {
  forderungen: { href: "/admin/finanzen?abschnitt=forderungen", text: "Forderungen" },
};

/**
 * Ein Mitglied, aufgebaut wie das eigene Konto
 * (docs/design/clubhaus/verwaltung, Regel 6, Entwürfe VwMitglied und
 * VwDeskMitglieder).
 *
 * Kopf mit Avatar, Name, Nummer und Marken, zwei Schnellaktionen, darunter
 * vier Abschnitte (TCM-68): Person, Mitgliedschaft, Geld, Zugang & Verlauf.
 * Jede Zeile führt auf eine Unterseite (?teil=…), dort stehen die Formulare
 * wie bisher. Jeder Abschnitt hat einen Anker (#person, #mitgliedschaft,
 * #geld, #zugang), damit ein Link von außen ihn direkt öffnen kann.
 *
 * `kompakt` ist die rechte Spalte am Desktop (Liste + Detail).
 */
export async function MitgliedUebersicht({ id, kompakt = false }: { id: string; kompakt?: boolean }) {
  const supabase = await createServerSupabase();
  const jahr = Number(new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin", year: "numeric" }).format(new Date()));

  const [
    mitgliedRes,
    mitgliedschaftRes,
    beitraegeRes,
    offenRes,
    bisherRes,
    finanzenRes,
    merkmaleRes,
    dienstRes,
    letzterRes,
    zugangRes,
    verlaufRes,
  ] = await Promise.all([
    supabase
      .from("members")
      .select("id, first_name, last_name, birthday, email, phone, mobile, street, postcode, city, status, auth_user_id, login_disabled_at, onboarding_completed_at, emergency_contact_name, is_trainer, is_team_captain, teams(name), member_roles!member_roles_member_id_fkey(role)")
      .eq("id", id)
      .maybeSingle(),
    supabase
      .from("memberships")
      .select("number, started_on, ended_on")
      .eq("member_id", id)
      .order("started_on", { ascending: false })
      .limit(1)
      .maybeSingle(),
    supabase.from("member_fees").select("fee_types(name)").eq("member_id", id).eq("year", jahr),
    supabase
      .from("charges")
      .select("id, description, kind, amount_cents, due_date, created_at")
      .eq("member_id", id)
      .in("status", OFFEN)
      .order("due_date", { ascending: true, nullsFirst: false })
      .order("created_at", { ascending: true }),
    // Die letzten erledigten Forderungen, mit dem Einzug, in dem sie waren.
    supabase
      .from("charges")
      .select("id, description, kind, amount_cents, status, due_date, created_at, debit_items(created_at, debit_batches(id, title))")
      .eq("member_id", id)
      .in("status", BISHER)
      .order("created_at", { ascending: false })
      .limit(5),
    supabase.rpc("member_finances", { p_member_id: id }),
    supabase.rpc("member_attributes", { p_member_id: id }),
    supabase.rpc("work_duty_overview", { p_year: jahr }),
    supabase
      .from("work_duty_entries")
      .select("worked_on")
      .eq("member_id", id)
      .order("worked_on", { ascending: false })
      .limit(1)
      .maybeSingle(),
    supabase.rpc("member_login_state", { p_member_id: id }),
    supabase.from("change_log").select("id", { count: "exact", head: true }).eq("member_id", id),
  ]);

  const m = mitgliedRes.data;
  if (!m) return <div className="hinweis fehler">Dieses Mitglied gibt es nicht.</div>;

  const s = mitgliedschaftRes.data;
  const arten = (beitraegeRes.data ?? []).map((b) => b.fee_types?.name).filter(Boolean) as string[];
  const offen = offenRes.data ?? [];
  const offenSumme = offen.reduce((x, f) => x + f.amount_cents, 0);
  const bisher = bisherRes.data ?? [];
  const finanzen = finanzenRes.data ?? [];
  const konto = finanzen.find((f) => f.konto_aktiv) ?? null;
  // Jedes Mitglied zahlt selbst, auch ein Kind: das Mandat liegt am Mitglied.
  // Gezeigt wird das gültige Mandat, sonst das zuletzt unterschriebene.
  const mandat =
    finanzen.find((f) => f.mandat_status === "active" && f.mandate_id) ??
    finanzen
      .filter((f) => f.mandate_id)
      .sort((a, b) => (b.signed_on ?? "").localeCompare(a.signed_on ?? ""))[0] ??
    null;
  const mandatStand = mandat ? (MANDAT_STAND[mandat.mandat_status] ?? { text: mandat.mandat_status, ton: "leise" as const }) : null;
  const merkmale = merkmaleRes.data ?? [];
  const einwilligungen = merkmale.filter((x) => x.value_kind === "boolean");
  const erteilt = einwilligungen.filter((x) => x.set_at && x.option_value !== "false").length;
  const sonstigeMerkmale = merkmale.filter((x) => x.value_kind !== "boolean" && x.set_at).length;
  const dienst = (dienstRes.data ?? []).find((d) => d.member_id === id) ?? null;
  const zugang = zugangRes.data?.[0] ?? null;
  const verlauf = verlaufRes.count ?? 0;
  // Jedes Mitglied hat einen Login. Ohne sind nur Archivierte (anonymisiert).
  const hatLogin = Boolean(m.auth_user_id);
  const gesperrt = hatLogin && Boolean(m.login_disabled_at);
  // Neue Mitglieder: wo hängt die Einladung bzw. das Onboarding? (O24)
  const einladung = m.onboarding_completed_at ? null : (await ladeEinladungsstatus([id])).get(id) ?? null;
  // Leere Felder zählen nicht als Nummer.
  const telefon = m.mobile?.trim() || m.phone?.trim() || null;
  const name = `${m.first_name} ${m.last_name}`;
  const kurz = (m.first_name[0] ?? "") + (m.last_name[0] ?? "");
  const teil = (t: MitgliedTeil) => `/admin/mitglieder/${id}?teil=${t}`;
  const datum = (iso: string) => new Intl.DateTimeFormat("de-DE").format(new Date(iso));
  const anschrift = [m.street?.trim(), [m.postcode?.trim(), m.city?.trim()].filter(Boolean).join(" ")]
    .filter(Boolean)
    .join(", ");

  const schnell = [
    { name: "Anrufen", href: telefon ? `tel:${telefon.replace(/\s/g, "")}` : null, fehlt: "Keine Nummer", d: TELEFON },
    { name: kompakt ? "E-Mail schreiben" : "E-Mail", href: m.email ? `mailto:${m.email}` : null, fehlt: "Keine E-Mail", d: POST },
  ];

  const betrag = (cents: number) => (
    <span className="neben">
      <span className="betrag tnum">{formatCents(cents)}</span>
    </span>
  );

  return (
    <div className={`mitglied-uebersicht${kompakt ? " kompakt" : ""}`}>
      <header className="mitglied-profil">
        <span className="avatar gross" aria-hidden="true">{kurz}</span>
        <div className="text">
          {kompakt ? <h2 id="detail-name">{name}</h2> : <h1>{name}</h1>}
          <div className="meta">
            {[s?.number ? `Nr. ${s.number}` : null, s?.started_on ? `Mitglied seit ${s.started_on.slice(0, 4)}` : null, kompakt ? m.email : null]
              .filter(Boolean)
              .join(" · ")}
          </div>
          <div className="marken-reihe">
            {m.status !== "active" && (
              <span className="statusmarke rot">{m.status === "archived" ? "archiviert" : "inaktiv"}</span>
            )}
            {arten[0] && <span className="statusmarke">{arten[0]}</span>}
            {m.teams?.name && <span className="statusmarke">{m.teams.name}</span>}
            <span className={`statusmarke ${hatLogin && !gesperrt ? "gruen" : gesperrt ? "rot" : ""}`}>
              {gesperrt ? "App-Zugang gesperrt" : hatLogin ? "App-Zugang aktiv" : "kein Zugang"}
            </span>
            {einladung && (
              <span className={`statusmarke ${einladung === "abgelaufen" ? "rot" : "gelb"}`}>
                {EINLADUNGS_STATUS_TEXT[einladung]}
              </span>
            )}
          </div>
        </div>
        <div className="schnell">
          {schnell.map((x) =>
            x.href ? (
              <a key={x.name} href={x.href} className="schnellaktion" aria-label={kompakt ? x.name : undefined}>
                <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
                  <path d={x.d} fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" />
                </svg>
                <span>{x.name}</span>
              </a>
            ) : (
              // Aus nur mit Grund: der steht statt des Namens da, kompakt im Titel.
              <span
                key={x.name}
                className="schnellaktion aus"
                aria-disabled="true"
                aria-label={`${x.name}: ${x.fehlt} hinterlegt`}
                title={`${x.fehlt} hinterlegt`}
              >
                <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
                  <path d={x.d} fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" />
                </svg>
                <span>{x.fehlt}</span>
              </span>
            ),
          )}
          {kompakt && (
            <Link href={teil("stammdaten")} className="knopf leise">
              Bearbeiten
            </Link>
          )}
        </div>
      </header>

      <div className="mitglied-gruppen">
        <section className="liste-abschnitt" id="person" aria-labelledby={`h-person-${id}`}>
          <Gruppenkopf titel="Person" id={`h-person-${id}`} />
          <nav className="liste-gruppe" aria-label="Person">
            <Listenzeile href={teil("stammdaten")} titel="Name" hinweis={name} />
            <Listenzeile href={teil("stammdaten")} titel="Geburtstag" hinweis={m.birthday ? datum(m.birthday) : "—"} />
            <Listenzeile href={teil("stammdaten")} titel="E-Mail" hinweis={m.email ?? "—"} />
            <Listenzeile href={teil("stammdaten")} titel="Mobil" hinweis={telefon ?? "—"} />
            <Listenzeile href={teil("stammdaten")} titel="Anschrift" hinweis={anschrift || "—"} />
            <Listenzeile
              href={teil("stammdaten")}
              titel="Notfallkontakt"
              hinweis={m.emergency_contact_name ?? "fehlt"}
              hinweisTon={m.emergency_contact_name ? "leise" : "gold"}
            />
            <Listenzeile
              href={teil("merkmale")}
              titel="Einwilligungen"
              hinweis={`${erteilt} von ${einwilligungen.length}`}
            />
          </nav>
        </section>

        <section className="liste-abschnitt" id="mitgliedschaft" aria-labelledby={`h-ms-${id}`}>
          <Gruppenkopf titel="Mitgliedschaft" id={`h-ms-${id}`} />
          <nav className="liste-gruppe" aria-label="Mitgliedschaft">
            <Listenzeile href={teil("beitraege")} titel="Beitragsart" hinweis={arten.join(" + ") || "keine"} />
            <Listenzeile
              href={teil("mitgliedschaft")}
              titel="Eintritt"
              hinweis={s?.started_on ? datum(s.started_on) : "—"}
            />
            <Listenzeile
              href={teil("mitgliedschaft")}
              titel="Rollen"
              hinweis={
                rollenMarken({
                  roles: m.member_roles.map((r) => r.role),
                  is_trainer: m.is_trainer,
                  is_team_captain: m.is_team_captain,
                }).join(", ") || "Spieler"
              }
            />
            <Listenzeile href={teil("mitgliedschaft")} titel="Mannschaften" hinweis={m.teams?.name ?? "keine"} />
            <Listenzeile href={teil("merkmale")} titel="Merkmale" hinweis={String(sonstigeMerkmale)} />
            <Listenzeile
              href="/admin/arbeitsdienst"
              titel={`Arbeitsdienst ${jahr}`}
              kontext={
                dienst
                  ? letzterRes.data
                    ? `Letzter Eintrag ${datum(letzterRes.data.worked_on)}`
                    : "Noch kein Eintrag"
                  : undefined
              }
              hinweis={
                dienst
                  ? `${Number(dienst.completed_hours)} / ${Number(dienst.required_hours)} h`
                  : "nicht vorgesehen"
              }
            />
            <Listenzeile href={teil("austritt")} titel="Austritt erfassen" gefahr pfeil={false} />
          </nav>
        </section>

        <section className="liste-abschnitt" id="geld" aria-labelledby={`h-geld-${id}`}>
          <Gruppenkopf
            titel="Geld"
            id={`h-geld-${id}`}
            neben={
              <span className={offenSumme > 0 ? "gold-ink" : undefined}>
                {offenSumme > 0 ? `${formatCents(offenSumme)} offen` : "nichts offen"}
              </span>
            }
          />

          <h3 className="unterkopf">Bank und Mandat</h3>
          <nav className="liste-gruppe" aria-label="Bank und Mandat">
            <Listenzeile href={teil("bank")} titel="Kontoinhaber" hinweis={konto?.holder ?? "kein Konto"} />
            <Listenzeile href={teil("bank")} titel="IBAN" hinweis={konto ? `•• ${konto.iban_last4}` : "—"} />
            <Listenzeile
              href={teil("bank")}
              titel="Mandat"
              kontext={
                mandat
                  ? [mandat.reference, mandat.signed_on ? `vom ${datum(mandat.signed_on)}` : null].filter(Boolean).join(" · ")
                  : undefined
              }
              hinweis={mandatStand?.text ?? "fehlt"}
              hinweisTon={mandatStand?.ton ?? "rot"}
            />
          </nav>

          <h3 className="unterkopf">Offen</h3>
          <nav className="liste-gruppe" aria-label="Offene Forderungen">
            {offen.length === 0 ? (
              <Listenzeile href={teil("forderungen")} titel="Keine offene Forderung" />
            ) : (
              offen.slice(0, 5).map((f) => (
                <Listenzeile
                  key={f.id}
                  href={teil("forderungen")}
                  titel={f.description}
                  kontext={[
                    isoDateLabel(f.due_date ?? berlinDay(new Date(f.created_at))),
                    CHARGE_KIND_LABEL[f.kind] ?? f.kind,
                  ].join(" · ")}
                  neben={betrag(f.amount_cents)}
                />
              ))
            )}
            {offen.length > 5 && (
              <Listenzeile href={teil("forderungen")} titel={`Alle ${offen.length} offenen ansehen`} />
            )}
          </nav>

          <h3 className="unterkopf">Bisher</h3>
          <nav className="liste-gruppe" aria-label="Bisherige Forderungen">
            {bisher.length === 0 ? (
              <Listenzeile href={teil("forderungen")} titel="Noch nichts bezahlt" />
            ) : (
              bisher.map((f) => {
                // Eine zurückgebuchte Forderung kann in mehreren Einzügen
                // gewesen sein: es zählt der letzte.
                const einzug = [...(f.debit_items ?? [])]
                  .sort((a, b) => a.created_at.localeCompare(b.created_at))
                  .at(-1)?.debit_batches;
                return (
                  <Listenzeile
                    key={f.id}
                    href={teil("forderungen")}
                    titel={f.description}
                    kontext={[
                      CHARGE_KIND_LABEL[f.kind] ?? f.kind,
                      einzug ? `Einzug ${einzug.title}` : f.status === "settled" ? "bezahlt" : "im Einzug",
                    ].join(" · ")}
                    neben={betrag(f.amount_cents)}
                  />
                );
              })
            )}
          </nav>

          <nav className="liste-gruppe" aria-label="Beitragsarten">
            <Listenzeile href={teil("beitraege")} titel="Beitragsarten" hinweis={String(arten.length)} />
          </nav>
        </section>

        <section className="liste-abschnitt" id="zugang" aria-labelledby={`h-zugang-${id}`}>
          <Gruppenkopf titel="Zugang & Verlauf" id={`h-zugang-${id}`} />
          <nav className="liste-gruppe" aria-label="Zugang und Verlauf">
            <Listenzeile
              href={teil("zugang")}
              titel="App-Zugang"
              kontext={
                hatLogin
                  ? zugang?.last_sign_in
                    ? `Zuletzt angemeldet ${datum(zugang.last_sign_in)}`
                    : "Noch nie angemeldet"
                  : undefined
              }
              hinweis={gesperrt ? "gesperrt" : hatLogin ? "eingerichtet" : "kein Zugang"}
              hinweisTon={gesperrt ? "rot" : hatLogin ? "gruen" : "leise"}
            />
            {hatLogin && (
              <Listenzeile
                href={teil("zugang")}
                titel={gesperrt ? "Sperre aufheben" : "Zugang sperren"}
                gefahr={!gesperrt}
                pfeil={false}
              />
            )}
            <Listenzeile
              href={teil("protokoll")}
              titel="Verlauf"
              hinweis={verlauf === 1 ? "1 Eintrag ansehen" : `${verlauf} Einträge ansehen`}
            />
          </nav>
        </section>
      </div>
    </div>
  );
}

const TELEFON =
  "M22 16.9v3a2 2 0 0 1-2.2 2 19.8 19.8 0 0 1-8.6-3.1 19.5 19.5 0 0 1-6-6A19.8 19.8 0 0 1 2.1 4.2 2 2 0 0 1 4.1 2h3a2 2 0 0 1 2 1.7c.1.9.4 1.8.7 2.7a2 2 0 0 1-.5 2.1L8 9.8a16 16 0 0 0 6 6l1.3-1.3a2 2 0 0 1 2.1-.4c.9.3 1.8.6 2.7.7a2 2 0 0 1 1.7 2z";
const POST = "M3 5h18v14H3zM3 6l9 7 9-7";
