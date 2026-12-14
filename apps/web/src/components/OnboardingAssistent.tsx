"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import {
  LK_FELD_FEHLER,
  LK_FELD_HINWEIS,
  LK_FELD_LABEL,
  NULIGA_ID_MAX,
  fehlendeStammdaten,
  isValidIban,
  LASTSCHRIFT_NICHT_EINGERICHTET_TEXT,
  lkNormalisieren,
  normalizeIban,
  type MeinOnboarding,
  type MeinProfil,
  type OnboardingSchritt,
  type OnboardingSchrittKey,
} from "@tcm/core";
import {
  einwilligungenSpeichern,
  mailbenachrichtigungSpeichern,
  mandatErteilen,
  notfallkontaktSpeichern,
  onboardingAbschliessen,
  rechtstexteZustimmen,
  stammdatenSpeichern,
  tennisSpeichern,
  type AktionsErgebnis,
  type StammdatenEingabe,
} from "@/app/onboarding/aktionen";
import { AbmeldeKnopf } from "@/components/AbmeldeKnopf";
import { KapselFeld } from "@/components/KapselFeld";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { NACH_ABSCHLUSS } from "@/lib/onboarding";

type Schritt = OnboardingSchritt & { erreichbar: boolean };


/** Was die Seite für den Assistenten zusammenträgt. */
export interface OnboardingDaten {
  onboarding: MeinOnboarding;
  profil: MeinProfil;
  /** Richtet die angemeldete Person das Konto für jemand anderen ein (ihr Kind)? */
  fuerAndere: boolean;
  zustimmungen: { code: string; titel: string; fassung: string | number; offen: boolean }[];
  einwilligungen: { code: string; name: string; beschreibung: string | null; gesetzt: boolean; darfIch: boolean }[];
  /** Das Merkmal mailbenachrichtigung mit seinen Optionen; null, wenn es fehlt. */
  mail: { code: string; optionen: unknown; gewaehlt: string } | null;
  /** Name der Beitragsart, wenn bekannt. */
  beitrag: string | null;
}

const RECHTSTEXT_PFAD: Record<string, string> = {
  satzung: "/satzung",
  beitragsordnung: "/beitragsordnung",
  datenschutz: "/datenschutz",
};

/** Die Optionen eines Merkmals, wie meine_merkmale sie liefert: [{wert, bezeichnung}]. */
function optionenLesen(json: unknown): { wert: string; bezeichnung: string }[] {
  if (!Array.isArray(json)) return [];
  return json.flatMap((o) =>
    o && typeof o === "object" && typeof (o as { wert?: unknown }).wert === "string"
      ? [{ wert: (o as { wert: string }).wert, bezeichnung: String((o as { bezeichnung?: unknown }).bezeichnung ?? (o as { wert: string }).wert) }]
      : [],
  );
}

/**
 * Der Assistent des Onboardings (Seite app/onboarding).
 *
 * Jeder Schritt speichert für sich über seine RPC und geht dann zum nächsten.
 * Mit dem SEPA-Mandat (oder, ohne Mandat, mit dem letzten Pflichtschritt)
 * schließt der Assistent das Onboarding ab (onboarding_abschliessen). Danach
 * kommen die freiwilligen Schritte, die sich überspringen lassen, und am Ende
 * geht es in die App.
 */
export function OnboardingAssistent({
  daten,
  schritte,
  aktuell,
  basis = "/onboarding",
  fertig = "/",
}: {
  daten: OnboardingDaten;
  schritte: Schritt[];
  aktuell: OnboardingSchrittKey;
  /** /onboarding, für ein Kind /konto/familie/<id>/onboarding (Konto „Familie“) */
  basis?: string;
  /** Wohin es nach dem Abschluss geht: Start, für ein Kind sein Konto */
  fertig?: string;
}) {
  const router = useRouter();
  const [meldung, setMeldung] = useState<string | null>(null);
  const [laeuft, starte] = useTransition();

  const abgeschlossen = Boolean(daten.onboarding.abgeschlossen_am);
  const nachher = (key: string) => (NACH_ABSCHLUSS as readonly string[]).includes(key);
  const sichtbar = schritte.filter((s) => (abgeschlossen ? nachher(s.schluessel) : !nachher(s.schluessel)));
  const position = sichtbar.findIndex((s) => s.schluessel === aktuell) + 1;
  const schritt = sichtbar[position - 1] ?? schritte.find((s) => s.schluessel === aktuell)!;
  const naechster = sichtbar[position]?.schluessel ?? null;
  // Der letzte Pflichtteil schließt ab; danach geht es zum ersten freiwilligen Schritt.
  const ersterNachher = schritte.find((s) => nachher(s.schluessel))?.schluessel ?? null;
  const name = `${daten.profil.vorname} ${daten.profil.nachname}`.trim();

  function weiter(ziel: string | null = naechster) {
    if (ziel) router.push(`${basis}?schritt=${ziel}`);
    else router.push(fertig);
    router.refresh();
  }

  /** Speichern, bei Erfolg weiter; sonst die Meldung zeigen. */
  function speichere(aktion: () => Promise<AktionsErgebnis>, ziel: string | null = naechster) {
    setMeldung(null);
    starte(async () => {
      const e = await aktion();
      if (!e.ok) {
        setMeldung(e.meldung);
        // Ist schon etwas gespeichert (das Mandat), zeigt die Seite den neuen Stand.
        if (e.mandatErteilt) router.refresh();
        return;
      }
      weiter(ziel);
    });
  }

  /**
   * Ein Pflichtschritt ohne Nachfolger schließt ab: dann erst die Aktion,
   * dann onboarding_abschliessen, dann weiter zum ersten freiwilligen Schritt.
   */
  function speichereOderAbschliessen(aktion: () => Promise<AktionsErgebnis>) {
    if (naechster) return speichere(aktion);
    speichere(async () => {
      const e = await aktion();
      return e.ok ? onboardingAbschliessen() : e;
    }, ersterNachher);
  }

  // "Zurück" führt zum vorigen Schritt, wenn er erreichbar ist (wie in iOS).
  const vorher = position > 1 ? sichtbar[position - 2] : undefined;
  const zurueck = vorher?.erreichbar ? `${basis}?schritt=${vorher.schluessel}` : null;

  const unterzeile = daten.fuerAndere
    ? `Du richtest das Konto für ${name} ein.`
    : abgeschlossen
      ? "Freiwillig – du kannst jeden Schritt überspringen."
      : "Ein paar Angaben, dann kannst du loslegen.";

  const anteil = sichtbar.length > 1 ? position / sichtbar.length : 1;

  return (
    /* Wie der Assistent in iOS (OnboardingRahmen): oben rund "Zurück", die
       Fortschrittslinie mit einem Stück je Schritt und rechts "Abmelden";
       darunter klein und blau "Konto einrichten · Schritt n von m", der
       Titel groß links. Felder sind Kästen, die Knöpfe stehen unten fest. */
    <div className="onboarding-seite">
      <header className="onboarding-leiste">
        {zurueck ? (
          <Link className="onboarding-zurueck" href={zurueck} aria-label="Zurück">
            <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round"><path d="m15 18-6-6 6-6" /></svg>
          </Link>
        ) : null}
        <ol className="onboarding-schritte" aria-label="Fortschritt" style={{ "--anteil": anteil } as React.CSSProperties}>
          {sichtbar.map((s) => {
            const klasse = s.schluessel === aktuell ? "aktuell" : s.erledigt ? "erledigt" : "";
            const inhalt = (
              <span className="sr-only">
                {s.titel}
                {!s.pflicht && " (optional)"}
                {s.erledigt && s.schluessel !== aktuell && " – erledigt"}
              </span>
            );
            return (
              <li key={s.schluessel} className={klasse} aria-current={s.schluessel === aktuell ? "step" : undefined}>
                {s.erreichbar && s.schluessel !== aktuell ? (
                  <Link href={`${basis}?schritt=${s.schluessel}`} title={s.titel}>{inhalt}</Link>
                ) : (
                  <span>{inhalt}</span>
                )}
              </li>
            );
          })}
        </ol>
        {basis === "/onboarding" ? (
          <AbmeldeKnopf alsText />
        ) : (
          // Für ein Kind: zurück ins eigene Konto, nicht abmelden (das träfe den Elternteil).
          <Link href="/konto" className="knopf leise klein">Zum Konto</Link>
        )}
      </header>
      <div className="onboarding-inhalt kasten-felder">
        <div className="onboarding-titel">
          <p className="onboarding-kicker">
            Konto einrichten · <span className="onboarding-leiste-titel">Schritt {position} von {sichtbar.length}</span>
          </p>
          <h1>{`${schritt.titel}.`}</h1>
          <p className="onboarding-unterzeile">{unterzeile}</p>
        </div>
      {meldung && (
        <div className="hinweis fehler" role="alert">
          {meldung}
        </div>
      )}

      {aktuell === "stammdaten" && (
        <Stammdaten daten={daten} laeuft={laeuft} speichere={(d) => speichereOderAbschliessen(() => stammdatenSpeichern(d))} />
      )}
      {aktuell === "rechtliches" && (
        <Rechtliches daten={daten} laeuft={laeuft} speichere={(c) => speichereOderAbschliessen(() => rechtstexteZustimmen(c))} />
      )}
      {aktuell === "notfallkontakt" && (
        <Notfallkontakt
          daten={daten}
          laeuft={laeuft}
          pflicht={schritt.pflicht}
          speichere={(d) => speichereOderAbschliessen(() => notfallkontaktSpeichern(d))}
          ueberspringen={naechster ? () => weiter() : () => speichere(onboardingAbschliessen, ersterNachher)}
        />
      )}
      {aktuell === "mandat" && (
        <Mandat
          daten={daten}
          laeuft={laeuft}
          noetig={schritt.pflicht && !schritt.erledigt}
          erteilen={(d) => speichere(() => mandatErteilen(d), ersterNachher)}
          abschliessen={() => speichere(onboardingAbschliessen, ersterNachher)}
        />
      )}
      {aktuell === "einwilligungen" && (
        <Einwilligungen
          daten={daten}
          laeuft={laeuft}
          speichere={(g, b, a) => speichere(() => einwilligungenSpeichern(g, b, a))}
          ueberspringen={() => weiter()}
        />
      )}
      {aktuell === "tennis" && (
        <Tennis
          daten={daten}
          laeuft={laeuft}
          speichere={(d) => speichere(() => tennisSpeichern(d))}
          ueberspringen={() => weiter()}
        />
      )}
      {aktuell === "einstellungen" && (
        <Einstellungen
          daten={daten}
          laeuft={laeuft}
          speichere={(w) => speichere(() => mailbenachrichtigungSpeichern(w), null)}
          ueberspringen={() => weiter(null)}
        />
      )}
        <p className="onboarding-rechtliches">
          <Link href="/datenschutz">Datenschutz</Link>
          <Link href="/impressum">Impressum</Link>
        </p>
      </div>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Die Schritte
// ---------------------------------------------------------------------------

interface SchrittProps {
  daten: OnboardingDaten;
  laeuft: boolean;
}

/** Ein Formular, das nicht neu lädt, sondern die Aktion aufruft. */
function Formular({ onSubmit, children }: { onSubmit: () => void; children: React.ReactNode }) {
  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        onSubmit();
      }}
    >
      {children}
    </form>
  );
}

function Feld({
  label,
  beschreibung,
  halb = false,
  ...rest
}: { label: string; beschreibung?: string; halb?: boolean } & React.InputHTMLAttributes<HTMLInputElement>) {
  return (
    <label className={halb ? "halb" : undefined}>
      <span>{label}</span>
      <input {...rest} />
      {beschreibung && <span className="beschreibung">{beschreibung}</span>}
    </label>
  );
}

/**
 * Die Aktionen eines Schritts: der breite Haupt-Knopf, darunter
 * "Überspringen" als Textknopf (OnboardingAktionen in iOS). "Zurück" steht
 * wie dort rund oben links.
 */
function Knoepfe({
  laeuft,
  text,
  ueberspringen,
  deaktiviert = false,
}: {
  laeuft: boolean;
  text: string;
  ueberspringen?: () => void;
  deaktiviert?: boolean;
}) {
  return (
    <div className="onboarding-knoepfe">
      <button className="knopf haupt gross block" disabled={laeuft || deaktiviert}>
        <KnopfInhalt laedt={laeuft} ladetext="Wird gespeichert…">{text}</KnopfInhalt>
      </button>
      {ueberspringen && (
        <button type="button" className="leiser-verweis" disabled={laeuft} onClick={ueberspringen}>
          Überspringen
        </button>
      )}
    </div>
  );
}

function Stammdaten({
  daten,
  laeuft,
  speichere,
}: SchrittProps & { speichere: (d: StammdatenEingabe) => void }) {
  const p = daten.profil;
  const [d, setD] = useState({
    vorname: p.vorname ?? "",
    nachname: p.nachname ?? "",
    geburtsdatum: p.geburtsdatum ?? "",
    geschlecht: p.geschlecht ?? "",
    telefon: p.telefon ?? "",
    mobil: p.mobil ?? "",
    strasse: p.strasse ?? "",
    plz: p.plz ?? "",
    ort: p.ort ?? "",
  });
  const feld = (k: keyof typeof d) => ({
    value: d[k],
    onChange: (e: React.ChangeEvent<HTMLInputElement | HTMLSelectElement>) => setD({ ...d, [k]: e.target.value }),
  });
  const fehlt = fehlendeStammdaten(daten.onboarding).map((f) => f.bezeichnung);

  return (
    <Formular onSubmit={() => speichere(d)}>
      <p className="unterzeile">
        So hat der Verein {daten.fuerAndere ? "die Daten" : "deine Daten"} erfasst. Bitte prüfen und
        bei Bedarf korrigieren.
      </p>
      {fehlt.length > 0 && <p className="beschreibung">Es fehlt noch: {fehlt.join(", ")}.</p>}
      <div className="formraster">
        <Feld label="Vorname" halb required autoComplete="given-name" {...feld("vorname")} />
        <Feld label="Nachname" halb required autoComplete="family-name" {...feld("nachname")} />
        <label className="halb">
          <span>Geburtstag</span>
          <KapselFeld type="date" required {...feld("geburtsdatum")} />
        </label>
        {/* Drei Möglichkeiten sind Pillen, kein Auswahlfeld (Entwurf "Deine Daten") */}
        <fieldset className="segmente geschlecht halb">
          <legend>Geschlecht</legend>
          <div className="segment-leiste">
            {([["weiblich", "weiblich"], ["maennlich", "männlich"], ["divers", "divers"]] as const).map(([wert, text]) => (
              <label key={wert} className="segment">
                <input
                  type="radio" name="geschlecht" value={wert} required
                  checked={d.geschlecht === wert} onChange={() => setD({ ...d, geschlecht: wert })}
                />
                <span>{text}</span>
              </label>
            ))}
          </div>
        </fieldset>
        <Feld label="Mobil" halb type="tel" autoComplete="tel" {...feld("mobil")} />
        <Feld label="Festnetz" halb type="tel" {...feld("telefon")} beschreibung="Eine der beiden Nummern genügt." />
        <Feld label="Straße und Hausnummer" required autoComplete="street-address" {...feld("strasse")} />
        <Feld label="PLZ" halb required autoComplete="postal-code" inputMode="numeric" {...feld("plz")} />
        <Feld label="Ort" halb required autoComplete="address-level2" {...feld("ort")} />
        {p.email && (
          <label>
            <span>E-Mail</span>
            <input value={p.email} readOnly aria-readonly="true" />
            <span className="beschreibung">Mit dieser Adresse meldest du dich an. Ändern kann sie der Vorstand.</span>
          </label>
        )}
      </div>
      <Knoepfe laeuft={laeuft} text="Daten bestätigen" />
    </Formular>
  );
}

function Rechtliches({ daten, laeuft, speichere }: SchrittProps & { speichere: (codes: string[]) => void }) {
  const texte = daten.zustimmungen;
  const [gewaehlt, setGewaehlt] = useState<string[]>(texte.filter((t) => !t.offen).map((t) => t.code));
  const alle = texte.every((t) => gewaehlt.includes(t.code));
  // Gesendet werden nur die offenen; die übrigen sind schon zugestimmt.
  const offen = gewaehlt.filter((c) => texte.find((t) => t.code === c)?.offen);

  return (
    <Formular onSubmit={() => speichere(offen)}>
      <p className="unterzeile">
        Die Texte öffnen sich in einem neuen Tab. Gespeichert wird, welcher Fassung {daten.fuerAndere ? "zugestimmt wurde" : "du zugestimmt hast"} und wann.
      </p>
      <div className="formraster">
      {texte.map((t) => {
        const pfad = RECHTSTEXT_PFAD[t.code];
        const link = pfad ? (
          <a href={pfad} target="_blank" rel="noreferrer">
            {t.titel}
          </a>
        ) : (
          t.titel
        );
        return (
          <label key={t.code} className="schalter">
            <input
              type="checkbox"
              checked={gewaehlt.includes(t.code)}
              disabled={!t.offen}
              onChange={(e) =>
                setGewaehlt(e.target.checked ? [...gewaehlt, t.code] : gewaehlt.filter((c) => c !== t.code))
              }
            />
            <span>
              {t.code === "datenschutz" ? (
                <>Ich habe die {link} zur Kenntnis genommen.</>
              ) : (
                <>Ich akzeptiere die {link}.</>
              )}
              <small>Fassung {t.fassung}</small>
            </span>
          </label>
        );
      })}
      </div>
      <Knoepfe laeuft={laeuft} text="Zustimmen und weiter" deaktiviert={!alle} />
    </Formular>
  );
}

function Notfallkontakt({
  daten,
  laeuft,
  pflicht,
  speichere,
  ueberspringen,
}: SchrittProps & {
  pflicht: boolean;
  speichere: (d: Parameters<typeof notfallkontaktSpeichern>[0]) => void;
  ueberspringen: () => void;
}) {
  const p = daten.profil;
  const [d, setD] = useState({
    notfall_name: p.notfall_name ?? "",
    notfall_telefon: p.notfall_telefon ?? "",
    notfall_beziehung: p.notfall_beziehung ?? "",
  });

  return (
    <Formular onSubmit={() => speichere(d)}>
      <p className="unterzeile">
        Wen rufen wir an, wenn auf der Anlage etwas passiert?
        {pflicht ? " Bei Minderjährigen ist das Pflicht." : " Freiwillig, aber hilfreich."}
      </p>
      <div className="formraster">
      <Feld label="Name" required={pflicht} value={d.notfall_name} onChange={(x) => setD({ ...d, notfall_name: x.target.value })} />
      <Feld label="Telefon" type="tel" required={pflicht} value={d.notfall_telefon} onChange={(x) => setD({ ...d, notfall_telefon: x.target.value })} />
      <Feld label="Beziehung" value={d.notfall_beziehung} onChange={(x) => setD({ ...d, notfall_beziehung: x.target.value })} placeholder="z. B. Mutter, Partner" />
      </div>
      <Knoepfe laeuft={laeuft} text="Speichern und weiter" ueberspringen={pflicht ? undefined : ueberspringen} />
    </Formular>
  );
}

function Mandat({
  daten,
  laeuft,
  noetig,
  erteilen,
  abschliessen,
}: SchrittProps & {
  noetig: boolean;
  erteilen: (d: Parameters<typeof mandatErteilen>[0]) => void;
  abschliessen: () => void;
}) {
  const v = daten.onboarding.mandat_vorschau;
  const [iban, setIban] = useState("");
  const [geprueft, setGeprueft] = useState(false);
  const [inhaber, setInhaber] = useState(v?.inhaber ?? "");
  const [zustimmung, setZustimmung] = useState(false);

  // Kein Mandat nötig (es liegt schon eins vor, oder jemand anderes zahlt):
  // dann schließt dieser Schritt nur ab.
  if (!noetig) {
    return (
      <Formular onSubmit={abschliessen}>
        <div className="hinweis erfolg">Ein neues SEPA-Lastschriftmandat ist nicht nötig.</div>
        <Knoepfe laeuft={laeuft} text="Einrichtung abschließen" />
      </Formular>
    );
  }

  if (!v?.moeglich || !v.mandatstext) {
    return (
      <div className="hinweis fehler">
        {/* Teil 21, W10; docs/begriffe.md */}
        {LASTSCHRIFT_NICHT_EINGERICHTET_TEXT}
      </div>
    );
  }

  // mandat_erteilen gilt immer für das angemeldete Konto: für eine andere
  // Person lässt sich hier kein Mandat erteilen.
  if (daten.fuerAndere) {
    return (
      <div className="hinweis">
        Das Mandat erteilt die Person selbst, wenn sie sich anmeldet, oder der Vorstand legt es an.
      </div>
    );
  }

  if (!v.volljaehrig) {
    return (
      <div className="hinweis">
        Das Mandat erteilt ein Elternteil. Bitte melde dich mit dem Zugang deiner Eltern an oder wende dich an den Vorstand.
      </div>
    );
  }

  const ibanOk = isValidIban(iban);

  return (
    <Formular onSubmit={() => erteilen({ iban: normalizeIban(iban), inhaber, zustimmung })}>
      <p className="unterzeile">
        Beiträge und Getränke zieht der Verein per Lastschrift ein. Eine Überweisung gibt es nicht.
      </p>
      <dl className="gruppe angaben">
        <div>
          <dt>Beitragsart</dt>
          <dd>{daten.beitrag || "legt der Vorstand fest"}</dd>
        </div>
      </dl>
      <div className="formraster">
      <Feld
        label="Kontoinhaber"
        required
        maxLength={70}
        autoComplete="name"
        value={inhaber}
        onChange={(e) => setInhaber(e.target.value)}
        beschreibung="So, wie er bei der Bank steht."
      />
      <label>
        <span>IBAN</span>
        <input
          required
          value={iban}
          onChange={(e) => setIban(e.target.value)}
          onBlur={() => setGeprueft(true)}
          autoComplete="off"
          spellCheck={false}
          placeholder="DE00 0000 0000 0000 0000 00"
          aria-invalid={geprueft && iban !== "" && !ibanOk}
        />
        {geprueft && iban !== "" && !ibanOk && (
          <span className="beschreibung fehlertext">Diese IBAN ist nicht gültig. Bitte die Ziffern prüfen.</span>
        )}
      </label>
      </div>
      <pre className="mandatstext" aria-label="Mandatstext">
        {v.mandatstext}
      </pre>
      <div className="formraster">
      <label className="schalter">
        <input type="checkbox" checked={zustimmung} onChange={(e) => setZustimmung(e.target.checked)} />
        <span>Ich erteile dieses SEPA-Lastschriftmandat.</span>
      </label>
      </div>
      <Knoepfe
        laeuft={laeuft}
        text="Mandat erteilen und Konto freischalten"
        deaktiviert={!ibanOk || !zustimmung || !inhaber.trim()}
      />
    </Formular>
  );
}

function Einwilligungen({
  daten,
  laeuft,
  speichere,
  ueberspringen,
}: SchrittProps & { speichere: (gewaehlt: string[], bisher: string[], angeboten: string[]) => void; ueberspringen: () => void }) {
  const angeboten = daten.einwilligungen.filter((m) => m.darfIch);
  const bisher = angeboten.filter((m) => m.gesetzt).map((m) => m.code);
  // Nichts vorausgewählt: freiwillig heißt, man muss es selbst ankreuzen.
  const [gewaehlt, setGewaehlt] = useState<string[]>(bisher);
  return (
    <Formular onSubmit={() => speichere(gewaehlt, bisher, angeboten.map((m) => m.code))}>
      <p className="unterzeile">Alles freiwillig. Du kannst es jederzeit im Konto unter „Einwilligungen“ ändern.</p>
      <div className="formraster">
      {angeboten.map((m) => (
        <label key={m.code} className="schalter">
          <input
            type="checkbox"
            role="switch"
            className="schalter-feld"
            checked={gewaehlt.includes(m.code)}
            onChange={(e) => setGewaehlt(e.target.checked ? [...gewaehlt, m.code] : gewaehlt.filter((c) => c !== m.code))}
          />
          <span>
            {m.name}
            {m.beschreibung && <small>{m.beschreibung}</small>}
          </span>
        </label>
      ))}
      </div>
      <Knoepfe laeuft={laeuft} text="Speichern und weiter" ueberspringen={ueberspringen} />
    </Formular>
  );
}

function Tennis({
  daten,
  laeuft,
  speichere,
  ueberspringen,
}: SchrittProps & { speichere: (d: Parameters<typeof tennisSpeichern>[0]) => void; ueberspringen: () => void }) {
  const p = daten.profil;
  const [d, setD] = useState({ lk: p.lk ?? "", nuliga_id: p.nuliga_id ?? "" });
  const [lkGeprueft, setLkGeprueft] = useState(false);
  const lkOk = lkNormalisieren(d.lk).ok;
  return (
    <Formular onSubmit={() => (lkOk ? speichere(d) : setLkGeprueft(true))}>
      <p className="unterzeile">Hilft dem Sportwart bei Mannschaften und Turnieren und bei der Suche nach Mitspielern.</p>
      <div className="formraster">
      <label>
        <span>{LK_FELD_LABEL}</span>
        <input
          inputMode="decimal"
          maxLength={10}
          value={d.lk}
          onChange={(e) => setD({ ...d, lk: e.target.value })}
          onBlur={() => setLkGeprueft(true)}
          placeholder="z. B. 18,4"
          aria-invalid={lkGeprueft && !lkOk}
        />
        {lkGeprueft && !lkOk ? (
          <span className="beschreibung fehlertext">{LK_FELD_FEHLER}</span>
        ) : (
          <span className="beschreibung">{LK_FELD_HINWEIS}</span>
        )}
      </label>
      <Feld label="nuLiga-ID" maxLength={NULIGA_ID_MAX} value={d.nuliga_id} onChange={(e) => setD({ ...d, nuliga_id: e.target.value })} />
      </div>
      <Knoepfe laeuft={laeuft} text="Speichern und weiter" ueberspringen={ueberspringen} />
    </Formular>
  );
}

function Einstellungen({
  daten,
  laeuft,
  speichere,
  ueberspringen,
}: SchrittProps & { speichere: (wert: string) => void; ueberspringen: () => void }) {
  const optionen = optionenLesen(daten.mail?.optionen);
  const [wert, setWert] = useState(daten.mail?.gewaehlt ?? "wichtige");
  return (
    <Formular onSubmit={() => (daten.mail ? speichere(wert) : ueberspringen())}>
      {/* Entwurf "App-Einstellungen": jede Möglichkeit eine Karte, die gewählte hellblau */}
      {optionen.length > 0 && (
        <fieldset className="segmente wahlkarten" aria-describedby="onb-mail-hinweis">
          <legend>Benachrichtigungen per E-Mail</legend>
          {optionen.map((o) => (
            <label key={o.wert} className="wahlkarte">
              <span>{o.bezeichnung}</span>
              <input type="radio" name="mailbenachrichtigung" value={o.wert} checked={wert === o.wert} onChange={() => setWert(o.wert)} />
            </label>
          ))}
          <p className="beschreibung" id="onb-mail-hinweis">Etwa wenn ein Platz gesperrt oder du aus einem Spiel ausgetragen wirst.</p>
        </fieldset>
      )}
      <p className="beschreibung">
        Push-Nachrichten schaltest du in der App unter „Konto“ ein, sobald du dich dort anmeldest.
      </p>
      <Knoepfe laeuft={laeuft} text="Speichern und loslegen" ueberspringen={ueberspringen} />
    </Formular>
  );
}
