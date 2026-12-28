"use client";

import { useState, useTransition } from "react";
import { THEKE_PASSWORT_MIN, thekePasswortPruefen, type Database } from "@tcm/core";
import {
  thekeAktivSetzen, thekeAnlegen, thekePasswortSetzen, thekeSpeichern,
} from "@/app/admin/einstellungs-aktionen";
import { FensterKnopf } from "@/components/FensterKnopf";
import { HinweisFeld } from "@/components/HinweisFeld";
import { Gruppenkopf, Listenzeile } from "@/components/Listenzeile";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Leerzustand } from "@/components/Leerzustand";
import { Rueckmeldung, useMeldung } from "@/components/Rueckmeldung";
import { SperrGrund } from "@/components/SperrGrund";
import { useAbschluss } from "@/lib/abschluss";

/** Eine Zeile von kiosk_geraete(). Ort und „zuletzt gesehen“ sind oft leer. */
export type ThekenZeile = Omit<
  Database["public"]["Functions"]["kiosk_geraete"]["Returns"][number], "ort" | "zuletzt_gesehen_am"
> & { ort: string | null; zuletzt_gesehen_am: string | null };

const ZEIT = new Intl.DateTimeFormat("de-DE", {
  timeZone: "Europe/Berlin", day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit",
});

const LEER = { name: "", ort: "", email: "", passwort: "" };

/**
 * Ein Thekengerät anlegen: Name und Ort für die Verwaltung, dazu Adresse und
 * Passwort, mit denen sich das Gerät an der Theke anmeldet. Das Konto legt
 * der Anmeldedienst an (theke_anlegen).
 */
export function ThekeAnlegen() {
  const [form, setForm] = useState(LEER);
  const [meldung, setMeldung] = useMeldung();
  const [laeuft, starte] = useTransition();
  const fehlt = form.name.trim() === ""
    ? "Erst einen Namen eingeben."
    : form.email.trim() === ""
      ? "Erst eine E-Mail-Adresse eingeben."
      : thekePasswortPruefen(form.passwort);

  return (
    <>
      {meldung && <Rueckmeldung bleibt meldung={meldung} />}
      <div className="formraster">
        <label>
          <span>Name</span>
          <input type="text" value={form.name} placeholder=" " onChange={(e) => setForm({ ...form, name: e.target.value })} />
        </label>
        <label>
          <span>Ort</span>
          <input type="text" value={form.ort} placeholder=" " onChange={(e) => setForm({ ...form, ort: e.target.value })} />
        </label>
        <label className="breit">
          <span>E-Mail-Adresse zum Anmelden</span>
          <input placeholder=" " type="email" autoComplete="off" value={form.email} onChange={(e) => setForm({ ...form, email: e.target.value })} />
        </label>
        <HinweisFeld className="breit" name="Passwort" hinweis={`Mindestens ${THEKE_PASSWORT_MIN} Zeichen. Es wird nirgends angezeigt; bitte gut aufheben.`}>
          {(angaben) => (
            <input {...angaben} type="password" autoComplete="new-password" value={form.passwort} onChange={(e) => setForm({ ...form, passwort: e.target.value })} />
          )}
        </HinweisFeld>
      </div>
      <button
        type="button"
        className="knopf haupt block gross"
        disabled={laeuft || fehlt !== null}
        onClick={() =>
          starte(async () => {
            const e = await thekeAnlegen(form);
            setMeldung({ ok: e.ok, text: e.meldung, amKnopf: e.ok });
            if (e.ok) setForm(LEER);
          })
        }
      >
        <KnopfInhalt laedt={laeuft} ladetext="Wird angelegt…" erfolg={meldung} verdeckt={setMeldung}>Thekengerät anlegen</KnopfInhalt>
      </button>
      {!laeuft && <SperrGrund grund={fehlt} />}
    </>
  );
}

/**
 * Die Thekengeräte als Liste; ein Klick öffnet das Blatt mit Name, Ort,
 * neuem Passwort und Stilllegen. Ein stillgelegtes Gerät ist keine Theke
 * mehr und bucht nichts.
 */
export function ThekenGeraete({ geraete }: { geraete: ThekenZeile[] }) {
  const { meldung, setMeldung, laeuft, starte, abschicken } = useAbschluss();
  const [offen, setOffen] = useState<ThekenZeile | null>(null);
  const [form, setForm] = useState({ name: "", ort: "", passwort: "" });

  /** Steht noch ein Passwort da, das niemand gesetzt hat, bleibt das Blatt offen: Der Entwurf wäre sonst weg. */
  function speichern(g: ThekenZeile) {
    abschicken(async () => {
      const e = await thekeSpeichern(g.id, form.name, form.ort);
      return form.passwort ? { ...e, meldung: e.ok ? `${e.meldung} Das neue Passwort ist noch nicht gesetzt.` : e.meldung, sofort: true } : e;
    }, () => setOffen(form.passwort ? { ...g, name: form.name.trim(), ort: form.ort.trim() } : null));
  }

  function oeffnen(g: ThekenZeile) {
    setOffen(g);
    setForm({ name: g.name, ort: g.ort ?? "", passwort: "" });
    setMeldung(null);
  }

  return (
    <section className="liste-abschnitt" aria-labelledby="h-theken">
      <Gruppenkopf titel="Geräte" id="h-theken" />
      <p className="unterzeile">
        Ein Thekengerät meldet sich mit eigenem Konto an und bucht Getränke für Mitglieder. Es handelt für keine Person.
      </p>
      {meldung && !offen && <Rueckmeldung bleibt meldung={meldung} />}

      {geraete.length === 0 ? (
        <Leerzustand text="Noch kein Thekengerät angelegt. Das erste legst du oben über „Thekengerät anlegen“ an." />
      ) : (
        <ul className="liste-gruppe" aria-label="Thekengeräte">
          {geraete.map((g) => (
            <li key={g.id}>
              <Listenzeile
                titel={g.name}
                kontext={[
                  g.ort,
                  g.zuletzt_gesehen_am ? `zuletzt gesehen ${ZEIT.format(new Date(g.zuletzt_gesehen_am))}` : "noch nie gesehen",
                  `${g.entnahmen_30_tage} Buchungen in 30 Tagen`,
                ].filter(Boolean).join(" · ")}
                neben={!g.aktiv ? <span className="statusmarke grau">stillgelegt</span> : undefined}
                onClick={() => oeffnen(g)}
                gesperrt={laeuft}
              />
            </li>
          ))}
        </ul>
      )}

      {offen && (
        <FensterKnopf key={offen.id} titel={offen.name} offen onSchliessen={() => setOffen(null)}>
          {meldung && <Rueckmeldung bleibt meldung={meldung} />}
          <div className="formraster">
            <label>
              <span>Name</span>
              <input placeholder=" " type="text" value={form.name} onChange={(e) => setForm({ ...form, name: e.target.value })} />
            </label>
            <label>
              <span>Ort</span>
              <input placeholder=" " type="text" value={form.ort} onChange={(e) => setForm({ ...form, ort: e.target.value })} />
            </label>
          </div>
          <button
            type="button"
            className="knopf haupt block gross"
            disabled={laeuft || form.name.trim() === ""}
            onClick={() => speichern(offen)}
          >
            <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird gespeichert…">Änderungen speichern</KnopfInhalt>
          </button>

          {/* Ein eigener Teil des Blatts: „Änderungen speichern“ schickt das Passwort nicht mit (VerwerfenFrage). */}
          <section style={{ display: "contents" }}>
            <h3 className="dpl">Neues Passwort</h3>
            <div className="formraster">
              <HinweisFeld className="breit" name="Passwort" hinweis={`Mindestens ${THEKE_PASSWORT_MIN} Zeichen.`}>
                {(angaben) => (
                  <input {...angaben} type="password" autoComplete="new-password" value={form.passwort} onChange={(e) => setForm({ ...form, passwort: e.target.value })} />
                )}
              </HinweisFeld>
            </div>
            <button
              type="button"
              className="knopf leise block"
              disabled={laeuft || thekePasswortPruefen(form.passwort) !== null}
              onClick={() =>
                starte(async () => {
                  const e = await thekePasswortSetzen(offen.id, form.passwort);
                  setMeldung({ ok: e.ok, text: e.meldung });
                  if (e.ok) setForm({ ...form, passwort: "" });
                })
              }
            >
              Passwort setzen
            </button>
          </section>

          <div className="liste-gruppe">
            <Listenzeile
              titel={offen.aktiv ? "Stilllegen" : "Wieder einschalten"}
              gefahr={offen.aktiv}
              pfeil={false}
              onClick={laeuft ? undefined : () =>
                starte(async () => {
                  const e = await thekeAktivSetzen(offen.id, !offen.aktiv);
                  setMeldung({ ok: e.ok, text: e.meldung });
                  if (e.ok) setOffen(null);
                })
              }
            />
          </div>
        </FensterKnopf>
      )}
    </section>
  );
}
