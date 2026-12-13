import Link from "next/link";
import { TagImBlick } from "@/components/TagImBlick";
import { berlinDay, buchungsregelnLesen, hatPlatzRechte, translateDbError } from "@tcm/core";
import { handelndePerson, handelnAbgelehntBehandeln, supabaseFuerPerson } from "@/lib/person";
import { ichHolen } from "@/lib/supabase/server";
import { Belegungsplan, Legende } from "@/components/Belegungsplan";
import { PlanAbo } from "@/components/PlanAbo";
import { PlanSegmente } from "@/components/PlanSegmente";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { Leerzustand } from "@/components/Leerzustand";

export const dynamic = "force-dynamic";

function verschiebe(datum: string, tage: number): string {
  const [j, m, t] = datum.split("-").map(Number);
  const d = new Date(Date.UTC(j!, (m ?? 1) - 1, t));
  d.setUTCDate(d.getUTCDate() + tage);
  return d.toISOString().slice(0, 10);
}

const KURZ = new Intl.DateTimeFormat("de-DE", { weekday: "short" });

function lesbaresDatum(datum: string): string {
  const [j, m, t] = datum.split("-").map(Number);
  return new Intl.DateTimeFormat("de-DE", {
    weekday: "long",
    day: "2-digit",
    month: "long",
  }).format(new Date(j!, (m ?? 1) - 1, t));
}

export default async function PlanSeite({
  searchParams,
}: {
  searchParams: Promise<{ tag?: string }>;
}) {
  const { tag } = await searchParams;
  const datum = tag && /^\d{4}-\d{2}-\d{2}$/.test(tag) ? tag : berlinDay(new Date());

  // Buchen dürfen nur Mitglieder. Maßgeblich ist, für wen gerade gehandelt
  // wird: ein Elternteil ohne Mitgliedschaft bucht für sein Kind.
  const angemeldet = await ichHolen();
  const person = angemeldet ? await handelndePerson(angemeldet.ich) : null;
  if (!person?.mitglied) {
    return (
      <div className="plaetze neu">
        <header className="plan-kopf plaetze-kopf">
          <div className="kopf-text">
            <h1 className="pagetitle">Plätze</h1>
          </div>
        </header>
        <Leerzustand
          text="Plätze buchen können nur Mitglieder."
          aktion={{ href: "/antrag", label: "Mitglied werden" }}
        />
      </div>
    );
  }

  const supabase = await supabaseFuerPerson();
  const [plaetzeRes, planRes, artenRes, regelnRes, quotaRes, verzeichnisRes, meineRes, blockungsartenRes] =
    await Promise.all([
      supabase.rpc("plaetze_aktiv"),
      supabase.rpc("tagesplan", { p_tag: datum }),
      supabase.rpc("belegungsarten_aktiv", { p_sorte: "buchung" }),
      supabase.rpc("buchungsregeln"),
      supabase.rpc("mein_kontingent"),
      supabase.rpc("verzeichnis", { p_suche: "" }),
      supabase.rpc("meine_buchungen", {}),
      supabase.rpc("belegungsarten_aktiv", { p_sorte: "sperrung" }),
    ]);
  for (const r of [planRes, quotaRes, meineRes]) await handelnAbgelehntBehandeln(r.error);

  const einstellungen = buchungsregelnLesen(regelnRes.data);
  const quota = quotaRes.data?.[0];

  if (!einstellungen) {
    return (
      <Fehlerzustand
        titel="Die Buchungseinstellungen konnten nicht geladen werden."
        text={regelnRes.error ? translateDbError(regelnRes.error) : undefined}
      />
    );
  }

  // Ohne Plätze oder Belegung sähe der Plan leer und frei aus (B14) - und
  // jemand buchte auf einen Platz, der längst belegt ist.
  const ladefehler = plaetzeRes.error ?? planRes.error ?? artenRes.error;
  if (ladefehler) {
    return (
      <Fehlerzustand titel="Die Belegung ließ sich nicht laden." text={translateDbError(ladefehler)} />
    );
  }

  // 0 heisst unbegrenzt. Die Regel bleibt in der Datenbank erhalten, damit der
  // Vorstand sie in knappen Zeiten wieder einschalten kann.
  const belegt = quota?.belegt ?? 0;
  const erlaubt = quota?.erlaubt ?? einstellungen.maxOpenBookings;
  const unbegrenzt = erlaubt <= 0;
  const heute = berlinDay(new Date());

  // Solange das Kontingent unbegrenzt ist, sagt die verbrauchte Menge nichts -
  // sie waere dauerhaft eine Zahl ohne Bezugsgroesse. Stattdessen steht unter
  // dem Kopf, wie viele eigene Termine noch bevorstehen.
  //
  // Bewusst nicht quota.belegt: das zaehlt nur Belegungsarten mit
  // zaehlt_kontingent. Fuer die Frage "was habe ich noch vor?" ist eine
  // Buchung eine Buchung.
  const jetzt = Date.now();
  const aktiv = (meineRes.data ?? []).filter(
    (b) => new Date(b.ende).getTime() > jetzt,
  ).length;

  // Die Kacheln reichen von heute bis zum letzten buchbaren Tag - dieselbe
  // Zahl, gegen die buchung_anlegen prueft. Ein Tag ausserhalb (ueber die
  // Adresse erreicht) kommt dazu, damit die Auswahl sichtbar bleibt.
  const tage = Array.from({ length: einstellungen.leadDays + 1 }, (_, i) => verschiebe(heute, i));
  if (!tage.includes(datum)) tage.unshift(datum);
  const dauer = artenRes.data?.[0]?.dauer_minuten ?? 60;
  const anzahlPlaetze = plaetzeRes.data?.length ?? 0;
  const oeffnet = einstellungen.openingTime.slice(0, 2);
  const schliesst = einstellungen.closingTime.slice(0, 2);

  return (
    <div className="plaetze neu">
      {/* Neues Webdesign (Board Plätze), am Telefon wie PlaetzeBildschirm.swift:
          Titel mit Unterzeile, rechts das Segment; Datumsleiste, Kontingent,
          Legende, Raster. */}
      <header className="plan-kopf plaetze-kopf">
        <div className="kopf-text">
          <h1 className="pagetitle">Plätze</h1>
          <p className="unterzeile plan-eckdaten">
            {anzahlPlaetze} Plätze · {oeffnet} bis {schliesst} Uhr
            {!unbegrenzt && <span className="plan-gross"> · Kontingent: {belegt} von {erlaubt} offenen Buchungen</span>}
          </p>
        </div>
        <PlanSegmente aktiv="plan" />
      </header>

      <div className="plan-leiste">
      <div className="tag-wahl">
        {datum > heute ? (
          <Link className="tag-pfeil" href={verschiebe(datum, -1) === heute ? "/plan" : `/plan?tag=${verschiebe(datum, -1)}`} aria-label="Vorheriger Tag">
            <Pfeil links />
          </Link>
        ) : (
          <span className="tag-pfeil" aria-hidden="true"><Pfeil links /></span>
        )}
      <nav className="datums-kacheln" aria-label="Tag wählen">
        {tage.map((t) => {
          const [j, m, d] = t.split("-").map(Number);
          const tag = new Date(j!, (m ?? 1) - 1, d);
          return (
            <Link
              key={t}
              href={t === heute ? "/plan" : `/plan?tag=${t}`}
              aria-current={t === datum ? "date" : undefined}
              className={t === heute ? "heute" : undefined}
            >
              {/* Vorgelesen wird das ganze Datum statt „DO 22“ - als Text und
                  nicht als aria-label, sonst weicht der Name vom Sichtbaren ab. */}
              <small aria-hidden="true">{KURZ.format(tag).replace(".", "")}</small>
              <b className="tnum" aria-hidden="true">{tag.getDate()}</b>
              <span className="sr-only">{lesbaresDatum(t)}{t === heute ? ", heute" : ""}</span>
            </Link>
          );
        })}
      </nav>
      <TagImBlick datum={datum} />
        {datum < verschiebe(heute, einstellungen.leadDays) ? (
          <Link className="tag-pfeil" href={`/plan?tag=${verschiebe(datum, 1)}`} aria-label="Nächster Tag">
            <Pfeil />
          </Link>
        ) : (
          <span className="tag-pfeil" aria-hidden="true"><Pfeil /></span>
        )}
      </div>
      <div className="plan-gross plan-legende"><Legende /></div>
      </div>

      <PlanAbo datum={datum} />

      {aktiv > 0 && unbegrenzt && (
        <Link href="/plan/spiele" className="plan-anstehend">
          <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
            <rect x="3.5" y="5" width="17" height="15" rx="3" fill="none" stroke="currentColor" strokeWidth="2" />
            <path d="M3.5 10h17M8 3v4M16 3v4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" />
          </svg>
          <span>
            {aktiv === 1 ? "Eine Buchung steht an" : `${aktiv} Buchungen stehen an`}
            <span className="sr-only"> – zu deinen Spielen</span>
          </span>
          <svg className="pfeil" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
            <path d="m9 6 6 6-6 6" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" />
          </svg>
        </Link>
      )}
      {!unbegrenzt && (
        <p className="unterzeile plan-kontingent plan-klein">
          Kontingent: {belegt} von {erlaubt} offenen Buchungen. Buchungen, bei denen du als
          Mitspieler eingetragen bist, zählen mit.
        </p>
      )}

      {!unbegrenzt && belegt >= erlaubt && (
        <div className="hinweis fehler">
          Dein Kontingent ist ausgeschöpft. Storniere eine Buchung, um neu zu buchen.
          Buchungen, bei denen du als Mitspieler eingetragen bist, zählen mit.
        </div>
      )}

      <Belegungsplan
        datum={datum}
        jetzt={new Date().toISOString()}
        plaetze={plaetzeRes.data ?? []}
        belegungen={planRes.data ?? []}
        arten={artenRes.data ?? []}
        blockungsarten={blockungsartenRes.data ?? []}
        verzeichnis={verzeichnisRes.data ?? []}
        meineId={person.id}
        oeffnung={einstellungen.openingTime}
        schluss={einstellungen.closingTime}
        rasterMinuten={einstellungen.slotMinutes}
        anzeigeMinuten={einstellungen.anzeigeMinuten}
        dauerMinuten={dauer}
        vorlaufTage={einstellungen.leadDays}
        kontingentFrei={unbegrenzt ? null : Math.max(erlaubt - belegt, 0)}
        gastgebuehrCents={einstellungen.gastgebuehrCent}
        darfPlaetze={hatPlatzRechte(angemeldet?.ich.rollen ?? [])}
      />
    </div>
  );
}

function Pfeil({ links }: { links?: boolean }) {
  return (
    <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path d={links ? "m15 6-6 6 6 6" : "m9 6 6 6-6 6"} fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  );
}
