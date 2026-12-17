import { ichHolen } from "@/lib/supabase/server";
import { supabaseFuer } from "@/lib/person";
import { MeineBuchungen, type MeineBuchung } from "@/components/MeineBuchungen";
import { OffeneSpiele } from "@/components/OffeneSpiele";
import { PlanSegmente } from "@/components/PlanSegmente";
import { buchbarePersonen, buchungsregelnLesen, fuerText, kreisSicht, translateDbError, vorbelegtePerson } from "@tcm/core";
import type { BuchbarePerson } from "@/components/Belegungsplan";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { Leerzustand } from "@/components/Leerzustand";

export const dynamic = "force-dynamic";

/**
 * Meine & offene Spiele (Entwurf AppSpiele, wie in der App)
 *
 * Frueher zwei Seiten, /plan/meine und /plan/offen. Zusammen, weil beides
 * dieselbe Frage beantwortet: wann spiele ich, und wo fehlt noch jemand? Die
 * alten Adressen leiten hierher.
 */
export default async function SpieleSeite() {
  // Wie /plan: ohne Umschalter. Die Termine kommen aus dem ganzen Kreis (die
  // eigenen und die der Kinder), offene Spiele für die vorgewählte Person.
  const angemeldet = await ichHolen();
  const ich = angemeldet?.ich ?? null;
  const buchbar = ich ? buchbarePersonen(ich) : [];
  const person = ich ? vorbelegtePerson(ich) : null;
  if (!ich || !person) {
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

  const supabase = (await supabaseFuer(person.id))!;
  const jetzt = new Date().toISOString();
  const [kreis, offenRes, regelnRes, quotaRes, plaetzeRes] = await Promise.all([
    Promise.all(buchbar.map(async (p) => ({ person: p, res: await (await supabaseFuer(p.id))!.rpc("meine_buchungen", {}) }))),
    supabase.rpc("offene_spiele", {}),
    supabase.rpc("buchungsregeln"),
    supabase.rpc("mein_kontingent"),
    supabase.rpc("plaetze_aktiv"),
  ]);

  // Je Termin ein Eintrag: die eigene Sicht vor der eines Kindes (buchbar
  // beginnt mit der eigenen Person). Termine der Kinder tragen ihren Namen.
  const meineFehler = kreis.find((k) => k.res.error)?.res.error ?? null;
  const gesehen = new Set<string>();
  const meine: MeineBuchung[] = kreis
    .flatMap((k) => (k.res.data ?? []).map((b) => ({
      ...b,
      fuer: k.person.id === ich.person?.id
        ? null
        : { personId: k.person.id, vorname: k.person.vorname, name: `${k.person.vorname} ${k.person.nachname}`.trim() },
    })))
    .filter((b) => (gesehen.has(b.belegung_id) ? false : (gesehen.add(b.belegung_id), true)))
    .sort((a, b) => a.beginn.localeCompare(b.beginn));
  const meineRes = { data: meine, error: meineFehler };

  // Offene Spiele der Kinder gelten wie eigene; wer schon eingetragen ist, ist dabei.
  // Ist nur ein Kind beteiligt, steht sein Name statt „Du“. Maßgeblich sind
  // die Termine des Kreises (die eigene Sicht geht dort vor), nicht ist_eigene
  // und bin_dabei: die gelten für die vorgewählte Person, und das kann bei
  // einem Elternteil ohne Mitgliedschaft das Kind sein.
  const fuerJe = new Map(meine.map((b) => [b.belegung_id, b.fuer ?? null]));
  const offen = (offenRes.data ?? []).map((s) => {
    const kind = fuerJe.get(s.belegung_id) ?? null;
    return {
      ...s,
      ist_eigene: s.ist_eigene || kreisSicht(ich, s.bucher_id, []).istEigene,
      bin_dabei: s.bin_dabei || gesehen.has(s.belegung_id),
      dabeiFuer: kind?.name ? { vorname: kind.vorname, name: kind.name } : null,
    };
  });
  const personen: BuchbarePerson[] = buchbar.map((p) => ({ id: p.id, text: fuerText(ich, p), kontingentFrei: null }));

  // Dieselbe Unterzeile wie in der Belegung (Board Spiele)
  const einstellungen = buchungsregelnLesen(regelnRes.data);
  const quota = quotaRes.data?.[0];
  const erlaubt = quota?.erlaubt ?? einstellungen?.maxOpenBookings ?? 0;
  // Wie /plan: das Kontingent ist das der vorgewählten Person, bei einem Kind mit Namen.
  const kontingentVon = person.id === ich.person?.id ? null : fuerText(ich, person);
  const eckdaten = einstellungen
    ? `${plaetzeRes.data?.length ?? 0} Plätze · ${einstellungen.openingTime.slice(0, 2)} bis ${einstellungen.closingTime.slice(0, 2)} Uhr` +
      (erlaubt > 0 ? ` · Kontingent${kontingentVon ? ` von ${kontingentVon}` : ""}: ${quota?.belegt ?? 0} von ${erlaubt} offenen Buchungen` : "")
    : null;
  const ichName = ich.person ? `${ich.person.vorname} ${ich.person.nachname}`.trim() || null : null;
  const anzahl = (meineRes.data ?? []).length;

  return (
    <div className="plaetze neu mitglieder-plaetze">
      {/* Wie in iOS (SpieleBildschirm.swift): derselbe Titel wie die Belegung,
          die Sicht wählt das Segment. Am Rechner zwei Spalten (Board Plätze). */}
      <header className="plan-kopf plaetze-kopf">
        <div className="kopf-text">
          <h1 className="pagetitle">Plätze</h1>
          {eckdaten && <p className="unterzeile plan-eckdaten">{eckdaten}</p>}
        </div>
        <PlanSegmente aktiv="spiele" />
      </header>

      <div className="spiele-spalten">

      <section className="spiele-abschnitt meine gruppen-abschnitt" aria-labelledby="h-meine">
        {/* Board Spiele: links der Titel, rechts klein die Zahl */}
        <div className="spiele-kopf">
          <h2 id="h-meine" className="gruppen-kopf">
            Deine Termine
            {!meineRes.error && anzahl > 0 && (
              <span className="sr-only"> · {anzahl} {anzahl === 1 ? "Buchung" : "Buchungen"}</span>
            )}
          </h2>
          {!meineRes.error && anzahl > 0 && (
            <span className="kopf-zusatz" aria-hidden="true">{anzahl} {anzahl === 1 ? "Buchung" : "Buchungen"}</span>
          )}
        </div>
        {meineRes.error ? (
          <Fehlerzustand kompakt titel="Deine Buchungen konnten nicht geladen werden." text={translateDbError(meineRes.error)} />
        ) : (
          <MeineBuchungen
            buchungen={meineRes.data ?? []}
            jetzt={jetzt}
            ich={ichName}
            gesucht={(offenRes.data ?? []).map((o) => o.belegung_id)}
          />
        )}
      </section>

      <section className="spiele-abschnitt offen gruppen-abschnitt" aria-labelledby="h-offen">
        <div className="spiele-kopf">
          <h2 id="h-offen" className="gruppen-kopf">Offene Spiele</h2>
          <span className="kopf-zusatz" aria-hidden="true">Mitspieler gesucht</span>
        </div>
        {offenRes.error ? (
          <Fehlerzustand kompakt titel="Die offenen Spiele konnten nicht geladen werden." text={translateDbError(offenRes.error)} />
        ) : (
          <OffeneSpiele
            spiele={offen}
            jetzt={jetzt}
            ich={ichName}
            personen={personen}
          />
        )}
      </section>
      </div>
    </div>
  );
}
