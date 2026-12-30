import Link from "next/link";
import { berlinDay, buchungsregelnLesen, hatPlatzRechte, translateDbError } from "@tcm/core";
import { createServerSupabase, ichHolen } from "@/lib/supabase/server";
import { PlanSegmente } from "@/components/PlanSegmente";
import { TagesPlan } from "@/components/TagesPlan";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { Leerzustand } from "@/components/Leerzustand";

export const dynamic = "force-dynamic";

export default async function PlanSeite({
  searchParams,
}: {
  searchParams: Promise<{ tag?: string }>;
}) {
  const { tag } = await searchParams;
  const datum = tag && /^\d{4}-\d{2}-\d{2}$/.test(tag) ? tag : berlinDay(new Date());

  // Buchen dürfen nur Mitglieder.
  const angemeldet = await ichHolen();
  const ich = angemeldet?.ich ?? null;
  if (!ich?.mitglied) {
    return (
      <div className="plaetze neu mitglieder-plaetze">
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

  const supabase = await createServerSupabase();
  const [plaetzeRes, planRes, artenRes, regelnRes, verzeichnisRes, blockungsartenRes, quotaRes, meineRes] =
    await Promise.all([
      supabase.rpc("plaetze_aktiv"),
      supabase.rpc("tagesplan", { p_tag: datum }),
      supabase.rpc("belegungsarten_aktiv", { p_sorte: "buchung" }),
      supabase.rpc("buchungsregeln"),
      supabase.rpc("verzeichnis", { p_suche: "" }),
      supabase.rpc("belegungsarten_aktiv", { p_sorte: "sperrung" }),
      supabase.rpc("mein_kontingent"),
      supabase.rpc("meine_buchungen", {}),
    ]);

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
  const aktiv = (meineRes.data ?? []).filter((b) => new Date(b.ende).getTime() > jetzt).length;

  const dauer = artenRes.data?.[0]?.dauer_minuten ?? 60;
  const anzahlPlaetze = plaetzeRes.data?.length ?? 0;
  const oeffnet = einstellungen.openingTime.slice(0, 5).replace(/:00$/, "");
  const schliesst = einstellungen.closingTime.slice(0, 5).replace(/:00$/, "");

  return (
    <div className="plaetze neu mitglieder-plaetze">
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
        <PlanSegmente aktiv="plan" />
      </header>

      <TagesPlan
        // Ein anderes Konto fängt von vorn an, auch wenn die Seite stehen bleibt.
        key={ich.person?.id}
        heute={heute}
        meine={meineRes.data ?? undefined}
        datum={datum}
        jetzt={new Date().toISOString()}
        plaetze={plaetzeRes.data ?? []}
        belegungen={planRes.data ?? []}
        arten={artenRes.data ?? []}
        blockungsarten={blockungsartenRes.data ?? []}
        verzeichnis={verzeichnisRes.data ?? []}
        meineId={ich.person?.id ?? null}
        oeffnung={einstellungen.openingTime}
        schluss={einstellungen.closingTime}
        rasterMinuten={einstellungen.slotMinutes}
        anzeigeMinuten={einstellungen.anzeigeMinuten}
        dauerMinuten={dauer}
        vorlaufTage={einstellungen.leadDays}
        kontingentFrei={unbegrenzt ? null : Math.max(erlaubt - belegt, 0)}
        gastgebuehrCents={einstellungen.gastgebuehrCent}
        darfPlaetze={hatPlatzRechte(ich.rollen)}
      >
        {!unbegrenzt && (
          <p className="unterzeile plan-kontingent plan-klein">
            Kontingent: {belegt} von {erlaubt} offenen Buchungen.
            Buchungen, bei denen du als Mitspieler eingetragen bist, zählen mit.
          </p>
        )}

        {!unbegrenzt && belegt >= erlaubt && (
          <div className="hinweis fehler">
            Dein Kontingent ist ausgeschöpft. Storniere eine Buchung, um neu zu buchen.
            Buchungen, bei denen du als Mitspieler eingetragen bist, zählen mit.
          </div>
        )}
      </TagesPlan>
    </div>
  );
}
