"use client";

import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { useEffect, useLayoutEffect, useRef, useState, type FormEvent } from "react";
import {
  ANTRAGSPERSONENSTAND, antragsstand, ANTRAGSSTAND, beschriftung, berlinDay, formatCents,
  type AntragAkte, type AntragAktePerson,
} from "@tcm/core";
import {
  antragAlsSpam, antragspersonAblehnen, antragspersonAnnehmen, type AntragsErgebnis,
} from "@/app/admin/mitglieder/antraege/aktionen";
import type { Beitragsart } from "@/lib/beitragsarten";
import { HinweisFeld } from "@/components/HinweisFeld";
import { Rueckfrage } from "@/components/Rueckfrage";
import { KapselFeld } from "@/components/KapselFeld";
import { Leerzustand } from "@/components/Leerzustand";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { mitAntwort, Rueckmeldung, toast } from "@/components/Rueckmeldung";
import { gesperrt, undToast, useAbschluss, useGehalten } from "@/lib/abschluss";
import { weitergegangen } from "@/instrumentation-client";
import { neuLaden } from "@/lib/finanzen";

/** Eine Zeile aus antraege_uebersicht(p_filter): ein Antrag, eine Person. */
export interface AntragZeile {
  antrag_id: string;
  antragsteller: string;
  email: string;
  eingegangen_am: string;
  /** Stand der Person (antragsstand). */
  stand: string;
  spam: boolean;
}

const GESCHLECHT: Record<string, string> = { weiblich: "weiblich", maennlich: "männlich", divers: "divers" };
const DUBLETTE_STAND: Record<string, string> = {
  mitglied: "Mitglied", kuenftig: "Eintritt folgt", ausgetreten: "ausgetreten", ohne_mitgliedschaft: "ohne Mitgliedschaft",
};

const datum = (w: string) => new Intl.DateTimeFormat("de-DE", { timeZone: "Europe/Berlin", day: "2-digit", month: "2-digit", year: "numeric" }).format(new Date(w.length === 10 ? `${w}T12:00:00Z` : w));
const langDatum = (w: string) => new Intl.DateTimeFormat("de-DE", { timeZone: "Europe/Berlin", day: "numeric", month: "long" }).format(new Date(w));

function vorTagen(w: string): string {
  const tage = Math.floor((Date.now() - new Date(w).getTime()) / 864e5);
  return tage <= 0 ? "heute" : tage === 1 ? "gestern" : `vor ${tage} Tagen`;
}

function kuerzel(name: string): string {
  return name.split(/\s+/).filter(Boolean).slice(0, 2).map((t) => t.charAt(0)).join("").toUpperCase();
}

/**
 * Die Anträge in drei Spalten (Board VwAntraege): links die Liste, in der
 * Mitte der gewählte Antrag mit seiner Person, rechts „Aufnehmen“ mit
 * Nummer, Eintritt und Beitragsart, darunter Ablehnen und Spam. Ein Antrag
 * gilt für genau eine Person (TCM-128); bei Minderjährigen steht die
 * erziehungsberechtigte Person mit ihrer Zustimmung dabei. Pfeil runter
 * (oder J) springt zum nächsten Antrag.
 */
export function AntragsAkte({ filter, beitragsarten, alleArten, ...neu }: {
  filter: string;
  antraege: AntragZeile[];
  akte: AntragAkte | null;
  /** Was sich zuordnen lässt (ohne Paar-Arten und Pfand). */
  beitragsarten: Beitragsart[];
  /** Alle Arten des Jahres, für den Namen des Wunsches. */
  alleArten: Beitragsart[];
}) {
  const router = useRouter();
  const wahl = useSearchParams().toString();
  const abschluss = useAbschluss("Anträge");
  /** Der Antrag, der gerade unterwegs ist. Jeder andere bleibt frei. */
  const [gesendet, setGesendet] = useState<{ id: string; wahl: string } | null>(null);
  // Entschieden fällt der Antrag aus der Liste, und der nächste steht da. Bis der Haken stand, bleibt beides, wie es war,
  // es sei denn, jemand hat inzwischen selbst einen anderen Antrag oder eine andere Ansicht gewählt.
  const { antraege, akte } = useGehalten(neu, gesendet?.wahl === wahl ? abschluss.meldung : null);
  const index = akte ? antraege.findIndex((a) => a.antrag_id === akte.antrag.id) : -1;
  const link = (id: string) => `/admin/mitglieder/antraege?filter=${filter}&antrag=${id}`;

  // Tastatur wie im Board: Pfeil runter (oder J) zeigt den nächsten Antrag.
  useEffect(() => {
    function taste(e: KeyboardEvent) {
      const ziel = e.target as HTMLElement;
      if (e.metaKey || e.ctrlKey || e.altKey || ziel.closest("dialog, input, select, textarea, [contenteditable]")) return;
      if (e.key === "ArrowDown" || e.key === "j") {
        const n = antraege[index + 1] ?? antraege[0];
        if (n && n.antrag_id !== akte?.antrag.id) {
          e.preventDefault();
          router.push(link(n.antrag_id), { scroll: false });
        }
      }
    }
    window.addEventListener("keydown", taste);
    return () => window.removeEventListener("keydown", taste);
  });

  if (!akte) return <Leerzustand text="Keine Anträge in dieser Ansicht." />;

  return (
    <div className="antrag-raster">
      <ul key={filter} className="liste-gruppe antrag-liste" aria-label="Anträge">
        {antraege.map((a) => (
          <li key={a.antrag_id}>
            <Link
              href={link(a.antrag_id)}
              scroll={false}
              className="listenzeile"
              aria-current={a.antrag_id === akte.antrag.id ? "true" : undefined}
            >
              <span className="avatar" aria-hidden="true">{kuerzel(a.antragsteller)}</span>
              <span className="text">
                <b className="titel">{a.antragsteller}</b>
                <small>
                  {vorTagen(a.eingegangen_am)}
                  <span className="sr-only"> · {a.email}</span>
                </small>
              </span>
              {a.spam ? (
                <span className="antrag-marke">Spam</span>
              ) : a.stand !== "neu" ? (
                <span className="antrag-marke">{beschriftung(ANTRAGSPERSONENSTAND, a.stand).bezeichnung}</span>
              ) : null}
            </Link>
          </li>
        ))}
      </ul>

      <AntragsInhalt
        key={akte.antrag.id}
        akte={akte}
        nummer={index + 1}
        gesamt={antraege.length}
        beitragsarten={beitragsarten}
        alleArten={alleArten}
        abschluss={abschluss}
        laedt={abschluss.laeuft && gesendet?.id === akte.antrag.id}
        onSenden={() => setGesendet({ id: akte.antrag.id, wahl })}
      />
    </div>
  );
}

function AntragsInhalt({ akte, nummer, gesamt, beitragsarten, alleArten, abschluss, laedt, onSenden }: {
  akte: AntragAkte;
  nummer: number;
  gesamt: number;
  beitragsarten: Beitragsart[];
  alleArten: Beitragsart[];
  abschluss: ReturnType<typeof useAbschluss>;
  laedt: boolean;
  onSenden: () => void;
}) {
  const router = useRouter();
  const { meldung, setMeldung, abschicken, gezeigt } = abschluss;
  const [spamOffen, setSpamOffen] = useState(false);
  const [aufgenommen, setAufgenommen] = useState<AntragsErgebnis | null>(null);
  useLayoutEffect(() => setMeldung(null), []); // gehört zum vorigen Antrag
  const { antrag, person } = akte;
  const stand = antragsstand(antrag);
  const titel = person ? `${person.vorname} ${person.nachname}` : antrag.email;
  const offen = stand === "offen" && person?.stand === "neu" ? person : null;
  /** Eine gewählte bestehende Person heißt womöglich anders als im Antrag. Der steht in der Liste unter seinem eigenen. */
  const nameZu = (id: unknown) => {
    const d = person?.dubletten.find((x) => x.person_id === id);
    return d ? `${d.vorname} ${d.nachname}` : titel;
  };
  // Ein Link wartet auf die Antwort. Was dann nur in dieser Karte stünde, sähe niemand mehr: Dafür gibt es den Toast.
  const ungesehen = useRef<{ e: AntragsErgebnis; text: string; gesagt?: boolean } | null>(null);
  function gegangen() {
    const u = ungesehen.current;
    if (!u) return;
    if (!u.gesagt) gezeigt.current = toast({ ok: u.e.ok, text: u.text });
    void neuLaden(); // die Liste daneben ist womöglich noch von vorher
  }
  useEffect(() => {
    if (laedt) return;
    if (!offen) gegangen(); // derselbe Antrag, aber schon unter „Erledigt“
    // Ohne Haken: Es sollte einer kommen, aber KnopfBewegung hörte beim Klick noch nicht zu.
    else if (ungesehen.current?.e.personId && !meldung) setAufgenommen(ungesehen.current.e);
    ungesehen.current = null;
  }, [laedt]);
  useEffect(() => gegangen, []);
  // Erledigt heißt bei einer Person: aufgenommen oder abgelehnt.
  const standText =
    stand === "spam" ? beschriftung(ANTRAGSSTAND, stand).bezeichnung
      : stand === "erledigt" && person ? beschriftung(ANTRAGSPERSONENSTAND, person.stand).bezeichnung
        : stand === "erledigt" ? beschriftung(ANTRAGSSTAND, stand).bezeichnung
          : null;

  /**
   * Ein Nein zu den Angaben steht am Formular. Sonst ist der Antrag womöglich schon entschieden: Dann kommt der Grund als
   * Toast, denn die Karte ist mit dem neuen Stand vielleicht weg. Bis der da ist, ruht sie. Kommt er nicht, geht es auf
   * dem alten weiter: Die Datenbank prüft selbst, ob noch offen ist. Immer mit Namen, daneben steht oft ein anderer.
   */
  function entscheiden(aktion: () => Promise<AntragsErgebnis>, pruefen: string, danach: (e: AntragsErgebnis) => void = () => {}, gewaehlt?: unknown) {
    onSenden();
    const vorher = weitergegangen;
    let e: AntragsErgebnis;
    abschicken(async () => {
      e = await mitAntwort(aktion(), pruefen);
      const text = `${nameZu(e.zurEingabe ? gewaehlt : e.personId)}: ${e.meldung}`;
      if (e.personId || e.zurEingabe) ungesehen.current = { e, text };
      else if (!e.ok || weitergegangen > vorher) void neuLaden(); // wie mitNeuemStand
      return { ...e, meldung: text };
    }, () => {
      const u = ungesehen.current;
      if (u && (!e.sofort || weitergegangen > vorher)) {
        if (e.sofort) gezeigt.current = toast({ ok: true, text: u.text }); // die Karte ist womöglich gleich wieder weg
        u.gesagt = true; // sonst mit dem Haken
        e = { ...e, sofort: false };
      }
      danach(e);
    }, (fehler) => (e.zurEingabe ? setMeldung(fehler) : undToast(() => { setMeldung(null); setSpamOffen(false); })(fehler)));
  }

  const spam = () => entscheiden(
    () => antragAlsSpam(antrag.id),
    "Sieh unter „Spam“ nach, bevor du es noch einmal versuchst.",
    () => setSpamOffen(false),
  );

  return (
    <>
      <section className="antrag-akte antrag-detail" aria-label={`Antrag von ${titel}`}>
        <header className="antrag-kopf">
          <span className="avatar gross" aria-hidden="true">{kuerzel(titel)}</span>
          <div>
            <h2>{titel}</h2>
            <p>
              Eingegangen am {langDatum(antrag.eingegangen_am)} ·{" "}
              {antrag.bestaetigt_am ? "E-Mail bestätigt" : "E-Mail noch nicht bestätigt"}
              {standText ? ` · ${standText}` : ""}
            </p>
          </div>
          <span className="antrag-zaehler">{nummer} von {gesamt}</span>
        </header>

        {antrag.nachricht && <blockquote className="antrag-nachricht">„{antrag.nachricht}“</blockquote>}

        {person && <PersonAngaben person={person} kontakt={antrag.email} beitragsarten={alleArten} />}
      </section>

      <aside className="antrag-akte antrag-entscheidung" aria-label="Entscheidung">
        {!offen ? (
          <>
            <h2>{standText ?? beschriftung(ANTRAGSSTAND, stand).bezeichnung}</h2>
            <p className="beschreibung">Für diesen Antrag ist nichts mehr zu entscheiden.</p>
          </>
        ) : aufgenommen ? (
          <div>
            <h2>{nameZu(aufgenommen.personId)}</h2>
            {/* Mit dem Haken ist es schon angesagt. */}
            <div className="hinweis erfolg einblenden" role={aufgenommen.sofort ? "status" : undefined}>{aufgenommen.meldung}</div>
            <div className="antrag-knoepfe">
              <button type="button" className="knopf haupt" onClick={() => router.push(`/admin/mitglieder/${aufgenommen.personId}`)}>
                Zur Akte
              </button>
              <button type="button" className="knopf leise" onClick={() => router.refresh()}>Weiter</button>
            </div>
          </div>
        ) : (
          <section>
            <Entscheidung
              person={offen} beitragsarten={beitragsarten} abschluss={abschluss} laedt={laedt}
              entscheiden={entscheiden} onAufgenommen={setAufgenommen}
            />
            <div className="antrag-knoepfe">
              <button data-laden type="button" className="knopf leise" onClick={() => setSpamOffen(true)} {...gesperrt(laedt)}>
                <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM9 9l6 6M15 9l-6 6" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" /></svg>
                Antrag ist Spam
              </button>
            </div>
            {spamOffen && (
              <Rueckfrage name="Antrag als Spam markieren" gefahr onAbbrechen={() => setSpamOffen(false)}>
                <p>Den Antrag von {titel} als Spam markieren? Er verschwindet aus den offenen Anträgen und wird später automatisch gelöscht.</p>
                <div className="knopfreihe">
                  <button type="button" className="knopf gefahr" disabled={laedt} onClick={spam}>
                    <KnopfInhalt laedt={laedt} erfolg={meldung} ladetext="Wird markiert…">Als Spam markieren</KnopfInhalt>
                  </button>
                  <button type="button" className="knopf leise" onClick={() => setSpamOffen(false)} {...gesperrt(laedt, meldung)}>Abbrechen</button>
                </div>
              </Rueckfrage>
            )}
          </section>
        )}
        {offen && gesamt > 1 && <p className="tasten" aria-hidden="true"><kbd>↓</kbd> Nächster Antrag</p>}
      </aside>
    </>
  );
}

/**
 * Die Angaben der Person. Die Kontaktadresse des Antrags steht nur dabei,
 * wenn sie nicht die eigene der Person ist (bei Minderjährigen oft die der
 * Eltern).
 */
function PersonAngaben({ person: p, kontakt, beitragsarten }: {
  person: AntragAktePerson;
  kontakt: string;
  beitragsarten: Beitragsart[];
}) {
  const anschrift = [p.strasse, [p.plz, p.ort].filter(Boolean).join(" ")].filter(Boolean).join(", ");
  return (
    <>
      {p.moegliches_duplikat && (
        <div className="hinweis">
          {/* Ein Satz: Ohne eigenen Block würde jeder Name zu einer Spalte des Hinweises. */}
          <div>
            Diese Person gibt es womöglich schon:{" "}
            {p.dubletten.map((d, i) => (
              <span key={d.person_id}>
                {i > 0 ? ", " : ""}
                <Link href={`/admin/mitglieder/${d.person_id}`} target="_blank">{d.vorname} {d.nachname}</Link>
                {` (${DUBLETTE_STAND[d.stand] ?? d.stand})`}
              </span>
            ))}
            . Bei der Aufnahme lässt sich die bestehende Person wählen.
          </div>
        </div>
      )}
      <dl className="antrag-angaben">
        <div>
          <dt>Geburtstag</dt>
          <dd>{p.geburtsdatum ? datum(p.geburtsdatum) : "—"}{p.minderjaehrig ? " (minderjährig)" : ""}</dd>
        </div>
        {p.geschlecht && <div><dt>Geschlecht</dt><dd>{GESCHLECHT[p.geschlecht] ?? p.geschlecht}</dd></div>}
        <div><dt>E-Mail</dt><dd>{p.email ?? "—"}</dd></div>
        {kontakt && kontakt !== p.email && <div><dt>Kontakt</dt><dd>{kontakt}</dd></div>}
        <div><dt>Mobil</dt><dd>{p.mobil ?? p.telefon ?? "—"}</dd></div>
        <div><dt>Adresse</dt><dd>{anschrift || "—"}</dd></div>
        {p.erziehungsberechtigt_name && (
          <div>
            <dt>Erziehungsberechtigt</dt>
            <dd>
              {p.erziehungsberechtigt_name}
              {p.erziehungsberechtigt_zugestimmt_am ? `, stimmt zu (${datum(p.erziehungsberechtigt_zugestimmt_am)})` : ""}
            </dd>
          </div>
        )}
        <div>
          <dt>Gewünschte Beitragsart</dt>
          <dd>{beitragsarten.find((b) => b.id === p.gewuenschte_beitragsart_id)?.name ?? "keine Angabe"}</dd>
        </div>
        {p.hinweis && <div><dt>Hinweis</dt><dd>{p.hinweis}</dd></div>}
      </dl>
    </>
  );
}

/** Aufnehmen oder ablehnen, für die Person des Antrags. */
function Entscheidung({ person: p, beitragsarten, abschluss: { meldung, setMeldung }, laedt, entscheiden, onAufgenommen }: {
  person: AntragAktePerson;
  beitragsarten: Beitragsart[];
  abschluss: ReturnType<typeof useAbschluss>;
  laedt: boolean;
  entscheiden: (aktion: () => Promise<AntragsErgebnis>, pruefen: string, danach?: (e: AntragsErgebnis) => void, gewaehlt?: unknown) => void;
  onAufgenommen: (e: AntragsErgebnis) => void;
}) {
  const [ablehnenOffen, setAblehnenOffen] = useState(false);
  const [grund, setGrund] = useState("");
  // Ein Wunsch, der sich nicht zuordnen lässt (Paar-Art), heißt hier „später festlegen“.
  const [art, setArt] = useState(
    beitragsarten.some((b) => b.id === p.gewuenschte_beitragsart_id) ? (p.gewuenschte_beitragsart_id ?? "") : "",
  );
  const beitrag = beitragsarten.find((b) => b.id === art);
  const name = `${p.vorname} ${p.nachname}`;

  function annehmen(ev: FormEvent<HTMLFormElement>) {
    ev.preventDefault();
    const fd = new FormData(ev.currentTarget);
    entscheiden(
      () => antragspersonAnnehmen(fd),
      "Sieh unter „Erledigt“ nach, bevor du es noch einmal versuchst. Steht der Antrag dort als aufgenommen, prüfe in der Akte, ob die Einladung raus ist.",
      onAufgenommen,
      fd.get("person"),
    );
  }
  const ablehnen = () => entscheiden(
    () => antragspersonAblehnen(p.id, grund),
    "Sieh unter „Erledigt“ nach, ob der Antrag schon abgelehnt ist, bevor du es noch einmal versuchst.",
  );
  function wechseln(zumAblehnen: boolean) {
    setMeldung(null);
    setAblehnenOffen(zumAblehnen);
  }

  return (
    <div className="antrag-entscheidung-person">
      {!ablehnenOffen ? (
        // method="dialog" schickt ohne Dialog nichts ab: Ein Klick vor dem Start der App verließe sonst den Antrag.
        <form method="dialog" onSubmit={annehmen}>
          <input type="hidden" name="antragsperson" value={p.id} />
          <h2>{name} aufnehmen</h2>
          <p className="beschreibung">
            Legt die Mitgliedschaft an. Wer eine eigene E-Mail-Adresse und noch keinen Zugang hat, bekommt die
            Einladung zur App.
          </p>
          {p.dubletten.length > 0 && (
            <label className="antrag-feld">
              <span>Person</span>
              <select name="person" defaultValue="">
                <option value="">neu anlegen</option>
                {p.dubletten.map((d) => (
                  <option key={d.person_id} value={d.person_id}>
                    {d.vorname} {d.nachname}{d.geburtsdatum ? `, ${datum(d.geburtsdatum)}` : ""} ({DUBLETTE_STAND[d.stand] ?? d.stand})
                  </option>
                ))}
              </select>
            </label>
          )}
          <HinweisFeld className="antrag-feld" name="Mitgliedsnummer" hinweis="Leer: automatisch vergeben.">
            {(angaben) => <input {...angaben} name="nummer" />}
          </HinweisFeld>
          <label className="antrag-feld">
            <span>Mitglied ab</span>
            <KapselFeld type="date" name="beginn" defaultValue={berlinDay(new Date())} />
          </label>
          <label className="antrag-feld">
            <span>Beitragsart</span>
            <select name="beitragsart" value={art} onChange={(e) => setArt(e.target.value)}>
              <option value="">später festlegen</option>
              {beitragsarten.map((b) => (
                <option key={b.id} value={b.id}>{b.name}</option>
              ))}
            </select>
          </label>
          {beitrag?.preis_cent != null && (
            <p className="beschreibung">Beitrag dieses Jahr: <b>{formatCents(beitrag.preis_cent)}</b>, im nächsten Beitragslauf.</p>
          )}
          {meldung && <Rueckmeldung bleibt meldung={meldung} />}
          <button className="knopf haupt breit" disabled={laedt}>
            <KnopfInhalt laedt={laedt} erfolg={meldung} ladetext="Wird aufgenommen…">
              <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="m5 12 5 5 9-10" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" /></svg>
              Aufnehmen
            </KnopfInhalt>
          </button>
          <div className="antrag-knoepfe">
            <button data-laden type="button" className="knopf leise gefahr-text" disabled={laedt} onClick={() => wechseln(true)}>
              Ablehnen …
            </button>
          </div>
        </form>
      ) : (
        <div>
          <h2>{name} ablehnen</h2>
          <label className="antrag-feld">
            <span>Grund (nur für die Akte)</span>
            <input placeholder=" " value={grund} onChange={(e) => setGrund(e.target.value)} />
          </label>
          <p className="beschreibung klein">Es geht keine automatische Absage raus – die schreibt der Vorstand persönlich.</p>
          {meldung && <Rueckmeldung bleibt meldung={meldung} />}
          <div className="antrag-knoepfe">
            <button data-laden type="button" className="knopf leise" disabled={laedt} onClick={() => wechseln(false)}>Zurück</button>
            <button type="button" className="knopf gefahr" disabled={laedt} onClick={ablehnen}>
              <KnopfInhalt laedt={laedt} erfolg={meldung} ladetext="Wird abgelehnt…">Wirklich ablehnen</KnopfInhalt>
            </button>
          </div>
        </div>
      )}
    </div>
  );
}
