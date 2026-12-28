import { ZurueckKnopf } from "@/components/ZurueckKnopf";
import { notFound, redirect } from "next/navigation";
import {
  beschriftung,
  FORDERUNGSSTAND,
  forderungenUebersichtLesen,
  formatCents,
  isoDateLabel,
  kuendigungStand,
  LK_FELD_LABEL,
  personAkteLesen,
  personFinanzenLesen,
  protokollAenderungen,
  protokollHandelnde,
  protokollVorgang,
  rollenMarken,
  type AkteMitgliedschaft,
  translateDbError,
} from "@tcm/core";
import { createServerSupabase, ichHolen } from "@/lib/supabase/server";
import { BankUndMandatKarte } from "@/components/BankUndMandatKarte";
import { BeitragsartenKarte } from "@/components/BeitragsartenKarte";
import { GefahrenzoneKarte } from "@/components/GefahrenzoneKarte";
import { RollenKarte } from "@/components/RollenKarte";
import { LoginKarte } from "@/components/LoginKarte";
import { ladeAnmeldungStand, ladeEinladungsstatus } from "@/lib/einladungen";
import { MitgliedschaftsKarte } from "@/components/MitgliedschaftsKarte";
import { SchluesselKarte } from "@/components/SchluesselKarte";
import { Gruppenkopf, Listenzeile } from "@/components/Listenzeile";
import { Leerzustand } from "@/components/Leerzustand";
import { Stammdatenkarte, type Feld } from "@/components/Stammdatenkarte";
import { mitgliedHerkunft, MitgliedAkte, VERLAUF_REITER, type MitgliedTeil, type VerlaufReiter } from "@/components/MitgliedAkte";
import { ladeBeitragsarten } from "@/lib/beitragsarten";
import { stammdatenSpeichern } from "./aktionen";
import { MerkmaleTeil } from "./MerkmaleTeil";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { mitgliedschaftsMarke } from "@/lib/mitgliedschaft";

export const dynamic = "force-dynamic";

/** Die Unterseiten einer Person (docs/design/clubhaus/verwaltung, Regel 6) */
const TEILE: Record<MitgliedTeil, string> = {
  stammdaten: "Stammdaten",
  mitgliedschaft: "Mitgliedschaft",
  beitraege: "Beitrag",
  forderungen: "Forderungen",
  bank: "Bank & Mandat",
  merkmale: "Merkmale & Einwilligungen",
  zugang: "Zugang",
  protokoll: "Änderungsprotokoll",
  austritt: "Konto löschen",
};

/** Die Reiter von früher (?abschnitt=…) führen auf die neuen Unterseiten. */
const ALT: Record<string, MitgliedTeil> = {
  stammdaten: "stammdaten",
  mitgliedschaft: "mitgliedschaft",
  finanzen: "bank",
  bank: "bank",
  forderungen: "forderungen",
  merkmale: "merkmale",
  zugang: "zugang",
  protokoll: "protokoll",
};

const ANREDE = [
  { wert: "", label: "—" },
  { wert: "frau", label: "Frau" },
  { wert: "herr", label: "Herr" },
  { wert: "keine", label: "keine" },
];

const GESCHLECHT = [
  { wert: "", label: "—" },
  { wert: "weiblich", label: "weiblich" },
  { wert: "maennlich", label: "männlich" },
  { wert: "divers", label: "divers" },
];

const SPIELRECHT = [
  { wert: "keins", label: "keine Teilnahme" },
  { wert: "eigener_verein", label: "für unseren Verein" },
  { wert: "zweitverein", label: "Zweitverein" },
];

export default async function MitgliedSeite({
  params,
  searchParams,
}: {
  params: Promise<{ id: string }>;
  searchParams: Promise<{ abschnitt?: string; teil?: string; jahr?: string; von?: string; forderung?: string; verlauf?: string }>;
}) {
  const { id } = await params;
  const { abschnitt: alt, teil: gewaehlt, jahr: jahrParam, von, forderung, verlauf } = await searchParams;
  if (alt && ALT[alt]) {
    redirect(`/admin/mitglieder/${id}?teil=${ALT[alt]}${jahrParam ? `&jahr=${jahrParam}` : ""}`);
  }
  const teil = gewaehlt && gewaehlt in TEILE ? (gewaehlt as MitgliedTeil) : null;

  const herkunft = mitgliedHerkunft(id, von, forderung);

  // Ohne Unterseite: das Mitglied als Übersicht, aufgebaut wie das eigene Konto.
  if (!teil) {
    const reiter = (VERLAUF_REITER.find((r) => r.wert === verlauf)?.wert ?? "") as VerlaufReiter;
    return (
      <div className="verwaltung mitglied-detail akte">
        <MitgliedAkte id={id} herkunft={herkunft} reiter={reiter} />
      </div>
    );
  }

  // Das Rollenschloss steht im Layout - siehe app/admin/layout.tsx. Wer
  // angemeldet ist, wird hier trotzdem gebraucht: niemand darf sich selbst
  // die Rechte entziehen, und dafür muss die Seite ihn erkennen.
  const [angemeldet, supabase] = await Promise.all([ichHolen(), createServerSupabase()]);

  const [akteRes, volleRes] = await Promise.all([
    supabase.rpc("person_akte", { p_person_id: id }),
    supabase.from("rollen").select("person_id").in("rolle", ["vorstand", "app_admin"]),
  ]);
  if (akteRes.error || !akteRes.data) notFound();

  const akte = personAkteLesen(akteRes.data);
  const m = akte.person;
  const ms = akte.mitgliedschaften[0] ?? null;
  const rollen = akte.rollen.map((r) => r.rolle as string);
  // Wer außer dieser Person hat noch volle Rechte (Vorstand oder App Admin)?
  const andereMitVollenRechten = new Set(
    (volleRes.data ?? []).map((r) => r.person_id).filter((pid) => pid !== id),
  );
  const istSelbst = angemeldet?.ich.person?.id === id;
  const geloescht = Boolean(m.geloescht_am);
  const ende = ms ? kuendigungStand(ms) : null;
  const heute = new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date());
  const marke = mitgliedschaftsMarke(ms, heute);
  const versteckt: Record<string, string> = ms ? { person: id, mitgliedschaft: ms.id } : { person: id };

  const stammfelder: Feld[] = [
    { name: "vorname", label: "Vorname", art: "text", wert: m.vorname },
    { name: "nachname", label: "Nachname", art: "text", wert: m.nachname },
    { name: "titel", label: "Titel", art: "text", wert: m.titel },
    { name: "anrede", label: "Anrede", art: "auswahl", wert: m.anrede ?? "", optionen: ANREDE },
    { name: "geschlecht", label: "Geschlecht", art: "auswahl", wert: m.geschlecht ?? "", optionen: GESCHLECHT },
    { name: "geburtsdatum", label: "Geburtstag", art: "datum", wert: m.geburtsdatum },
    { name: "email", label: "E-Mail", art: "email", wert: m.email },
    { name: "telefon", label: "Telefon", art: "tel", wert: m.telefon },
    { name: "mobil", label: "Mobil", art: "tel", wert: m.mobil },
    { name: "strasse", label: "Straße und Hausnummer", art: "text", wert: m.strasse, breit: true },
    { name: "plz", label: "PLZ", art: "text", wert: m.plz },
    { name: "ort", label: "Ort", art: "text", wert: m.ort },
    { name: "land", label: "Land", art: "text", wert: m.land },
  ];

  const notfallfelder: Feld[] = [
    { name: "notfall_name", label: "Name", art: "text", wert: m.notfall_name },
    { name: "notfall_telefon", label: "Telefon", art: "tel", wert: m.notfall_telefon },
    {
      name: "notfall_beziehung",
      label: "Verhältnis",
      art: "text",
      wert: m.notfall_beziehung,
      hinweis: "z. B. Mutter, Partner",
    },
  ];

  const sportfelder: Feld[] = [
    {
      name: "lk",
      label: LK_FELD_LABEL,
      art: "text",
      wert: m.lk,
      hinweis: "Zahl von 1 (beste) bis 25, z. B. 18,5. Ohne offizielle LK eine Schätzung.",
    },
    { name: "nuliga_id", label: "nuLiga-Id", art: "text", wert: m.nuliga_id },
    ...(ms
      ? ([
          { name: "nummer", label: "Mitgliedsnummer", art: "text", wert: ms.nummer },
          { name: "spielrecht", label: "Spielberechtigung", art: "auswahl", wert: ms.spielrecht, optionen: SPIELRECHT },
          { name: "spielrecht_seit", label: "Berechtigt seit", art: "datum", wert: ms.spielrecht_seit },
        ] satisfies Feld[])
      : []),
    {
      name: "staatsangehoerigkeit",
      label: "Nationalität",
      art: "text",
      wert: m.staatsangehoerigkeit,
      hinweis: "Zwei Buchstaben, z. B. DE",
    },
  ];

  return (
    <div className={`verwaltung mitglied-detail${teil === "stammdaten" ? " kasten-felder" : ""}`}>
      <header className="unterseite-kopf">
        <div className="titel-mit-zurueck">
          <ZurueckKnopf href={`/admin/mitglieder/${id}${herkunft.parameter ? `?${herkunft.parameter}` : ""}`} label={`Zurück zu ${m.vorname} ${m.nachname}`} />
          <h1 className="pagetitle">{TEILE[teil]}</h1>
        </div>
        {/* Auf jeder Unterseite: um wen es geht, besonders vor dem Löschen. */}
        <p className="unterzeile">{m.vorname} {m.nachname}</p>
        <div className="marken-reihe">
          <span className={`statusmarke ${marke.laeuft ? "gruen" : ""}`}>{marke.text}</span>
          {m.gesperrt_am && <span className="statusmarke rot">gesperrt</span>}
          {ende && (ende.stand === "eingereicht" || (ende.stand === "bestaetigt" && ms?.gekuendigt_am)) && (
            <span className="statusmarke gelb">gekündigt</span>
          )}
          {ms?.nummer && <span className="statusmarke">Nr. {ms.nummer}</span>}
          {rollenMarken(rollen).map((r) => (
            <span key={r} className="statusmarke gelb">
              {r}
            </span>
          ))}
        </div>
      </header>

      {teil === "stammdaten" && (
        <>
          <Stammdatenkarte
            titel="Person und Kontakt"
            felder={stammfelder}
            versteckt={versteckt}
            aktion={stammdatenSpeichern}
          />
          <Stammdatenkarte
            titel="Notfallkontakt"
            text="Wen rufen wir an, wenn auf der Anlage etwas passiert?"
            felder={notfallfelder}
            versteckt={versteckt}
            aktion={stammdatenSpeichern}
            zweitknopf
          />
          <Stammdatenkarte
            titel="Sport"
            text="Leistungsklasse, Nummer und Spielberechtigung für die Verbandsmeldung."
            felder={sportfelder}
            versteckt={versteckt}
            aktion={stammdatenSpeichern}
            zweitknopf
          />
        </>
      )}

      {teil === "mitgliedschaft" && (
        <>
          <MitgliedschaftsKarte
            personId={id}
            mitgliedschaften={akte.mitgliedschaften}
          />

          {ms && <SchluesselKarte personId={id} mitgliedschaft={ms} pfandCent={akte.pfand_cent} />}
          {/* Nach einer Wiederaufnahme kann an der alten Mitgliedschaft noch ein Hinweis zum Pfand offen sein. */}
          {akte.mitgliedschaften.filter((x) => x !== ms).map((x) => (
            <SchluesselKarte key={x.id} personId={id} mitgliedschaft={x} pfandCent={akte.pfand_cent} frueher />
          ))}

          <RollenKarte
            mitgliedId={id}
            name={`${m.vorname} ${m.nachname}`}
            vorname={m.vorname}
            hatLogin={Boolean(m.auth_user_id)}
            rollen={rollen}
            einzigeVolleRechte={andereMitVollenRechten.size === 0}
            selbst={istSelbst}
          />

          {akte.mitgliedschaften.length > 1 && (
            <section className="liste-abschnitt" aria-label="Frühere Mitgliedschaften">
              <Gruppenkopf titel="Verlauf" />
              <ul className="liste-gruppe">
                {akte.mitgliedschaften.map((s) => (
                  <li key={s.id}>
                    <Listenzeile
                      titel={s.nummer ? `Nr. ${s.nummer}` : "Ohne Nummer"}
                      kontext={`${isoDateLabel(s.beginn)} – ${s.ende ? isoDateLabel(s.ende) : "heute"}${
                        s.kuendigung_grund ? ` · ${s.kuendigung_grund}` : ""
                      }`}
                      hinweis={s.ende && s.ende < heute ? "beendet" : s.ende ? "endet" : s.beginn > heute ? "künftig" : "laufend"}
                      hinweisTon={s.ende && s.ende < heute ? "leise" : "gruen"}
                    />
                  </li>
                ))}
              </ul>
            </section>
          )}
        </>
      )}

      {teil === "austritt" && (
        <GefahrenzoneKarte mitgliedId={id} name={`${m.vorname} ${m.nachname}`} nachname={m.nachname} selbst={istSelbst} geloescht={geloescht} />
      )}

      {teil === "bank" && <BankUndMandat id={id} />}

      {teil === "beitraege" && (
        <Beitraege id={id} ms={ms} heute={heute} />
      )}

      {teil === "forderungen" && <Forderungen id={id} />}

      {teil === "merkmale" && <MerkmaleTeil id={id} />}

      {teil === "zugang" && (
        <Zugang id={id} name={`${m.vorname} ${m.nachname}`} vorname={m.vorname} email={m.email} selbst={istSelbst} onboardingOffen={!m.onboarding_abgeschlossen_am} />
      )}

      {teil === "protokoll" && <Protokoll id={id} />}
    </div>
  );
}

async function Zugang({ id, name, vorname, email, selbst, onboardingOffen }: {
  id: string;
  name: string;
  vorname: string;
  email: string | null;
  selbst: boolean;
  onboardingOffen: boolean;
}) {
  const stand = (await ladeAnmeldungStand([id])).get(id);
  if (!stand) return <Fehlerzustand text="Der Stand des Zugangs ließ sich nicht laden." />;

  // Offenes Onboarding: Stand der Einladung, und erneut senden geht (O24).
  const einladung = stand.hat_zugang && onboardingOffen ? (await ladeEinladungsstatus([id])).get(id) ?? null : null;

  return (
    <LoginKarte
      mitgliedId={id}
      name={name}
      vorname={vorname}
      zustand={{ ...stand, email }}
      selbst={selbst}
      einladung={einladung}
    />
  );
}

/** Bankverbindungen und Mandate (person_finanzen). */
async function BankUndMandat({ id }: { id: string }) {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("person_finanzen", { p_person: id });

  if (error) return <Fehlerzustand text={translateDbError(error)} />;

  return <BankUndMandatKarte personId={id} finanzen={personFinanzenLesen(data)} />;
}

/** Die Beitragsarten der Mitgliedschaft mit Zeitraum (beitragszuordnungen) und die Beitragsgemeinschaft. */
async function Beitraege({ id, ms, heute }: { id: string; ms: AkteMitgliedschaft | null; heute: string }) {
  const supabase = await createServerSupabase();
  const besteht = ms?.beitragsgemeinschaft_id && ms.partner ? { id: ms.beitragsgemeinschaft_id, partner: ms.partner } : null;
  const moeglich = ms !== null && !ms.beitragsgemeinschaft_id && !(ms.ende && ms.ende < heute);
  const [zuordnungen, beitragsarten, paarArten, personen] = await Promise.all([
    ms
      ? supabase.rpc("beitragszuordnungen", { p_mitgliedschaft_id: ms.id })
      : Promise.resolve({ data: [], error: null }),
    ladeBeitragsarten(supabase),
    moeglich ? ladeBeitragsarten(supabase, undefined, "paar") : Promise.resolve([]),
    moeglich
      ? supabase.rpc("personen_uebersicht", { p_filter: "mitglieder", p_limit: 5000 })
      : Promise.resolve({ data: [], error: null }),
  ]);
  if (personen.error) return <Fehlerzustand text={translateDbError(personen.error)} />;
  if (zuordnungen.error) return <Fehlerzustand text={translateDbError(zuordnungen.error)} />;
  return (
    <BeitragsartenKarte
      personId={id}
      mitgliedschaftId={ms?.id ?? null}
      zeilen={(zuordnungen.data ?? []).map((z) => ({ ...z, anteil_prozent: z.anteil_prozent as number | null }))}
      beitragsarten={beitragsarten}
      gemeinschaft={{
        besteht,
        moeglich,
        paarArten,
        // Die Nummer unterscheidet zwei Mitglieder gleichen Namens.
        personen: (personen.data ?? [])
          .filter((p) => p.id !== id)
          .map((p) => ({ id: p.id, name: `${p.vorname} ${p.nachname}${p.nummer ? ` (Nr. ${p.nummer})` : ""}` })),
      }}
    />
  );
}

/** Was an Forderungen für diese Person entstanden ist (forderungen_uebersicht). */
async function Forderungen({ id }: { id: string }) {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("forderungen_uebersicht", { p_filter: { person_id: id, grenze: 200 } });
  const forderungen = error ? [] : forderungenUebersichtLesen(data);

  return (
    // Die Seite heißt schon „Forderungen“: keine zweite Überschrift (U63)
    <section className="liste-abschnitt" aria-label="Forderungen">
      {error ? (
        <Fehlerzustand text={translateDbError(error)} />
      ) : forderungen.length === 0 ? (
        <Leerzustand text="Noch keine Forderung." />
      ) : (
        <ul className="liste-gruppe" aria-label="Forderungen">
          {forderungen.map((f) => {
            const stand = beschriftung(FORDERUNGSSTAND, f.stand);
            return (
              <li key={f.id}>
                <Listenzeile
                  // Verlauf und Handgriffe stehen bei den Finanzen (TCM-134).
                  href={`/admin/finanzen?abschnitt=forderungen&forderung=${f.id}&von=${id}`}
                  titel={f.bezeichnung}
                  kontext={[
                    `fällig ab ${isoDateLabel(f.faellig_ab.slice(0, 10))}`,
                    f.einzugstag ? `Einzug ${isoDateLabel(f.einzugstag)}` : null,
                  ].filter(Boolean).join(" · ")}
                  neben={
                    <span className="neben">
                      <span className="betrag tnum">{formatCents(f.betrag_cent)}</span>
                      <span className={`statusmarke ${stand.ton === "grau" ? "" : stand.ton}`}>{stand.bezeichnung}</span>
                    </span>
                  }
                />
              </li>
            );
          })}
        </ul>
      )}
    </section>
  );
}

/** Das Protokoll zu dieser Person (Tabelle protokoll, betrifft_id). */
async function Protokoll({ id }: { id: string }) {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase
    .from("protokoll")
    .select("id, tabelle, zeile_id, betrifft_id, aktion, aenderung, ereignis, kennung, gehandelt_von, gehandelt_als, geaendert_am")
    .eq("betrifft_id", id)
    .neq("aktion", "gelesen")
    .order("geaendert_am", { ascending: false })
    .limit(200);

  if (error) return <Fehlerzustand text={translateDbError(error)} />;

  const eintraege = data ?? [];
  if (eintraege.length === 0) {
    return <p className="leer">Noch keine Änderungen aufgezeichnet.</p>;
  }

  // Die Namen der Handelnden in einem Rutsch nachladen statt je Zeile.
  const urheber = [...new Set(eintraege.flatMap((e) => [e.gehandelt_von, e.betrifft_id]).filter(Boolean))] as string[];
  const { data: personen } = await supabase.from("personen").select("id, vorname, nachname").in("id", urheber);
  const namen = new Map((personen ?? []).map((p) => [p.id, `${p.vorname} ${p.nachname}`]));
  const name = (x: string) => namen.get(x);

  return (
    <section className="karte protokoll" aria-label="Änderungsprotokoll">
      <h2 className="dpl">Änderungen</h2>
      <p className="unterzeile">
        Jede Änderung an dieser Person und alles, was die Verwaltung für sie getan hat – Stammdaten auch dann, wenn
        sie sie selbst geändert hat.
      </p>

      <div className="tabellenhuelle">
        <table className="liste">
          <thead>
            <tr>
              <th>Wann</th>
              <th>Wer</th>
              <th>Was</th>
            </tr>
          </thead>
          <tbody>
            {eintraege.map((e) => {
              const felder = e.aktion === "geaendert" ? protokollAenderungen(e.aenderung) : [];
              const satz = protokollVorgang(e, name);
              return (
                <tr key={e.id}>
                  <td style={{ whiteSpace: "nowrap" }}>
                    {new Intl.DateTimeFormat("de-DE", {
                      dateStyle: "short",
                      timeStyle: "short",
                      timeZone: "Europe/Berlin",
                    }).format(new Date(e.geaendert_am))}
                  </td>
                  <td>{protokollHandelnde(e, name)}</td>
                  <td>
                    {satz.charAt(0).toUpperCase() + satz.slice(1)}
                    {/* Beim Anlegen stehen sämtliche Felder in der Änderung;
                        sie alle aufzuführen sagt nichts. Nur beim Ändern. */}
                    {felder.map((f) => (
                      <div key={f.feld}>
                        <span className="feld">{f.bezeichnung}</span>: <span className="alt">{f.alt}</span>{" "}
                        <span className="neu">{f.neu}</span>
                      </div>
                    ))}
                  </td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>
    </section>
  );
}
