"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useState, useTransition } from "react";
import {
  ANTRAGSPERSONENSTAND, antragsstand, ANTRAGSSTAND, beschriftung, berlinDay, formatCents,
  type AntragAkte, type AntragAktePerson,
} from "@tcm/core";
import { antragAlsSpam, antragspersonAblehnen, antragspersonAnnehmen } from "@/app/admin/mitglieder/antraege/aktionen";
import type { Beitragsart } from "@/lib/beitragsarten";
import { HinweisFeld } from "@/components/HinweisFeld";
import { Rueckfrage } from "@/components/Rueckfrage";
import { KapselFeld } from "@/components/KapselFeld";
import { Leerzustand } from "@/components/Leerzustand";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckmeldung } from "@/components/Rueckmeldung";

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
export function AntragsAkte({ filter, antraege, akte, beitragsarten, alleArten }: {
  filter: string;
  antraege: AntragZeile[];
  akte: AntragAkte | null;
  /** Was sich zuordnen lässt (ohne Paar-Arten und Pfand). */
  beitragsarten: Beitragsart[];
  /** Alle Arten des Jahres, für den Namen des Wunsches. */
  alleArten: Beitragsart[];
}) {
  const router = useRouter();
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
      <ul className="liste-gruppe antrag-liste" aria-label="Anträge">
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
        onErledigt={() => router.refresh()}
      />
    </div>
  );
}

function AntragsInhalt({ akte, nummer, gesamt, beitragsarten, alleArten, onErledigt }: {
  akte: AntragAkte;
  nummer: number;
  gesamt: number;
  beitragsarten: Beitragsart[];
  alleArten: Beitragsart[];
  onErledigt: () => void;
}) {
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();
  const [spamOffen, setSpamOffen] = useState(false);
  const { antrag, person } = akte;
  const stand = antragsstand(antrag);
  const titel = person ? `${person.vorname} ${person.nachname}` : antrag.email;
  const offen = stand === "offen" && person?.stand === "neu" ? person : null;
  // Erledigt heißt bei einer Person: aufgenommen oder abgelehnt.
  const standText =
    stand === "spam" ? beschriftung(ANTRAGSSTAND, stand).bezeichnung
      : stand === "erledigt" && person ? beschriftung(ANTRAGSPERSONENSTAND, person.stand).bezeichnung
        : stand === "erledigt" ? beschriftung(ANTRAGSSTAND, stand).bezeichnung
          : null;

  function spam() {
    starte(async () => {
      const e = await antragAlsSpam(antrag.id);
      setSpamOffen(false);
      setMeldung({ ok: e.ok, text: e.meldung });
      if (e.ok) onErledigt();
    });
  }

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
        {meldung && <Rueckmeldung bleibt meldung={meldung} />}
        {!offen ? (
          <>
            <h2>{standText ?? beschriftung(ANTRAGSSTAND, stand).bezeichnung}</h2>
            <p className="beschreibung">Für diesen Antrag ist nichts mehr zu entscheiden.</p>
          </>
        ) : (
          <>
            <Entscheidung person={offen} beitragsarten={beitragsarten} laeuftAussen={laeuft} />
            <div className="antrag-knoepfe">
              <button data-laden type="button" className="knopf leise" disabled={laeuft} onClick={() => setSpamOffen(true)}>
                <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM9 9l6 6M15 9l-6 6" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" /></svg>
                Antrag ist Spam
              </button>
            </div>
            {spamOffen && (
              <Rueckfrage name="Antrag als Spam markieren" gefahr onAbbrechen={() => setSpamOffen(false)}>
                <p>Den Antrag von {titel} als Spam markieren? Er verschwindet aus den offenen Anträgen und wird später automatisch gelöscht.</p>
                <div className="knopfreihe">
                  <button type="button" className="knopf gefahr" disabled={laeuft} onClick={spam}>
                    <KnopfInhalt laedt={laeuft} ladetext="Wird markiert…">Als Spam markieren</KnopfInhalt>
                  </button>
                  <button type="button" className="knopf leise" disabled={laeuft} onClick={() => setSpamOffen(false)}>Abbrechen</button>
                </div>
              </Rueckfrage>
            )}
            {gesamt > 1 && <p className="tasten" aria-hidden="true"><kbd>↓</kbd> Nächster Antrag</p>}
          </>
        )}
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
function Entscheidung({ person: p, beitragsarten, laeuftAussen }: {
  person: AntragAktePerson;
  beitragsarten: Beitragsart[];
  laeuftAussen: boolean;
}) {
  const router = useRouter();
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();
  const [ablehnenOffen, setAblehnenOffen] = useState(false);
  const [grund, setGrund] = useState("");
  const [aufgenommen, setAufgenommen] = useState<string | null>(null);
  // Ein Wunsch, der sich nicht zuordnen lässt (Paar-Art), heißt hier „später festlegen“.
  const [art, setArt] = useState(
    beitragsarten.some((b) => b.id === p.gewuenschte_beitragsart_id) ? (p.gewuenschte_beitragsart_id ?? "") : "",
  );
  const beitrag = beitragsarten.find((b) => b.id === art);
  const gesperrt = laeuft || laeuftAussen;
  const name = `${p.vorname} ${p.nachname}`;

  function annehmen(fd: FormData) {
    starte(async () => {
      const e = await antragspersonAnnehmen(fd);
      setMeldung({ ok: e.ok, text: e.meldung });
      // Keine Weiterleitung: in der Meldung steht die vergebene Nummer.
      if (e.ok) setAufgenommen(e.personId ?? "");
    });
  }
  function ablehnen() {
    starte(async () => {
      const e = await antragspersonAblehnen(p.id, grund);
      setMeldung({ ok: e.ok, text: e.meldung });
      if (e.ok) router.refresh();
    });
  }

  if (aufgenommen !== null) {
    return (
      <div className="antrag-entscheidung-person">
        <h2>{name}</h2>
        {meldung && <Rueckmeldung bleibt meldung={meldung} />}
        <div className="antrag-knoepfe">
          {aufgenommen && (
            <button type="button" className="knopf haupt" onClick={() => router.push(`/admin/mitglieder/${aufgenommen}`)}>
              Zur Akte
            </button>
          )}
          <button type="button" className="knopf leise" onClick={() => router.refresh()}>Weiter</button>
        </div>
      </div>
    );
  }

  return (
    <div className="antrag-entscheidung-person">
      {meldung && <Rueckmeldung bleibt meldung={meldung} />}
      {!ablehnenOffen ? (
        <form action={annehmen}>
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
          <button className="knopf haupt breit" disabled={gesperrt}>
            <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="m5 12 5 5 9-10" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" /></svg>
            <KnopfInhalt laedt={laeuft} ladetext="Wird aufgenommen…">Aufnehmen</KnopfInhalt>
          </button>
          <div className="antrag-knoepfe">
            <button data-laden type="button" className="knopf leise gefahr-text" disabled={gesperrt} onClick={() => setAblehnenOffen(true)}>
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
          <div className="antrag-knoepfe">
            <button data-laden type="button" className="knopf leise" disabled={gesperrt} onClick={() => setAblehnenOffen(false)}>Zurück</button>
            <button type="button" className="knopf gefahr" disabled={gesperrt} onClick={ablehnen}>
              <KnopfInhalt laedt={laeuft} ladetext="Wird abgelehnt…">Wirklich ablehnen</KnopfInhalt>
            </button>
          </div>
        </div>
      )}
    </div>
  );
}
