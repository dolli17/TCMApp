"use client";

import { useRouter } from "next/navigation";
import { useEffect, useRef, useState } from "react";
import { LINK_ABGELAUFEN_TEXT, PASSWORT_OHNE_ANTWORT_TEXT, ohneAuthAntwort, passwortFehlerText } from "@tcm/core";
import { AnmeldeBuehne } from "@/components/AnmeldeBuehne";
import { AnmeldeHinweis, PasswortAuge } from "@/components/AnmeldeFeld";
import { aktivitaetVergessen } from "@/lib/inaktivitaet";
import { kontoGewechselt } from "@/lib/konto-kanal";
import { createClient } from "@/lib/supabase/client";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { KnopfMitGrund, useFehlschlag } from "@/components/KnopfMitGrund";

/**
 * Passwort festlegen.
 *
 * Hier landet, wer eine Einladung angenommen oder „Passwort vergessen“ benutzt
 * hat. Der Link aus der E-Mail bringt ein kurzlebiges Token mit, das der
 * Supabase-Client selbst aus der Adresse liest und in eine Sitzung verwandelt –
 * deshalb wartet die Seite kurz, bevor sie über den Zustand urteilt.
 *
 * Der Verein sieht das Passwort an keiner Stelle: es geht von hier direkt an
 * Supabase.
 */
export default function PasswortSetzenSeite() {
  const router = useRouter();
  const [bereit, setBereit] = useState(false);
  const [gueltig, setGueltig] = useState(false);
  const [passwort, setPasswort] = useState("");
  const [wiederholung, setWiederholung] = useState("");
  const erstes = useRef<HTMLInputElement>(null);
  const zweites = useRef<HTMLInputElement>(null);
  // Was die Seite selbst prüft, steht am Feld; was der Server ablehnt, am Knopf.
  const [ungueltig, setUngueltig] = useState<{ feld: "erstes" | "zweites"; text: string } | null>(null);
  const [zeigen, setZeigen] = useState(false);
  const { fehler, geaendert, versuch } = useFehlschlag();
  const [laeuft, setLaeuft] = useState(false);
  const [fertig, setFertig] = useState(false);
  // Für welches Konto das Passwort gilt - wer schon als Mitglied angemeldet
  // ist und den Link fürs Admin-Konto öffnet, soll sehen, welches er setzt.
  const [konto, setKonto] = useState<string | null>(null);
  // Meldet sich in einem anderen Tab jemand an, gilt dessen Sitzung auch hier.
  // Der Client speichert deshalb nur für dieses Konto.
  const kontoId = useRef<string | undefined>(undefined);
  const client = useRef<ReturnType<typeof createClient> | null>(null);

  useEffect(() => {
    const supabase = createClient({ passwortFuer: () => kontoId.current });
    client.current = supabase;
    let aktiv = true;
    const nennen = (nutzer?: { id: string; email?: string } | null) => {
      kontoId.current = nutzer?.id;
      setKonto(nutzer?.email ?? null);
    };

    (async () => {
      // Die Mailvorlagen (supabase/templates) schicken einen Einmal-Hash als
      // ?token_hash=…&type=…, gleich für Web und App. Erst verifyOtp macht
      // daraus eine Sitzung - ein Link-Scanner im Postfach, der die Seite nur
      // abruft, verbraucht ihn nicht.
      const abfrage = new URLSearchParams(window.location.search);
      const tokenHash = abfrage.get("token_hash");
      const typ = abfrage.get("type");
      if (tokenHash) {
        const {
          data: { session: bisher },
        } = await supabase.auth.getSession();
        if (bisher) {
          await supabase.auth.signOut({ scope: "local" });
          aktivitaetVergessen();
        }

        const { data: neu, error } =
          typ === "invite" || typ === "recovery"
            ? await supabase.auth.verifyOtp({ token_hash: tokenHash, type: typ })
            : { data: { user: null }, error: true };
        window.history.replaceState(null, "", window.location.pathname);
        if (!aktiv) return;
        if (!error) kontoGewechselt();
        setGueltig(!error);
        nennen(neu.user);
        setBereit(true);
        return;
      }

      // Übergang: Mails, die noch mit der alten Vorlage verschickt wurden
      // (oder solange die Cloud-Vorlage nicht umgestellt ist), bringen die
      // Sitzung im Fragment mit. Die App nimmt sie ebenso an. Beide Zweige
      // fallen gemeinsam weg, sobald überall token_hash ankommt (S20,
      // docs/goLive.md).
      // Einladung und Zurücksetzen durch den Vorstand entstehen auf dem Server
      // (Edge Function member-login) und kommen im impliziten Verfahren an: die
      // Sitzung steht im Fragment (#access_token=…&refresh_token=…). Der
      // Browser-Client arbeitet mit PKCE (?code=…) und übergeht das Fragment –
      // ohne diesen Schritt meldete die Seite jeden Einladungslink als
      // abgelaufen, obwohl Supabase ihn gerade bestätigt hatte.
      const fragment = new URLSearchParams(window.location.hash.slice(1));
      const access = fragment.get("access_token");
      const refresh = fragment.get("refresh_token");
      if (access && refresh) {
        // Nie zwei Konten zugleich: wer schon angemeldet ist - etwa mit dem
        // Mitgliedskonto, bevor er den Link fürs Admin-Konto öffnet -, wird
        // erst abgemeldet. "local" beendet genau diese Sitzung auch bei
        // Supabase; andere Geräte bleiben angemeldet.
        const {
          data: { session: bisher },
        } = await supabase.auth.getSession();
        if (bisher) {
          await supabase.auth.signOut({ scope: "local" });
          aktivitaetVergessen();
        }

        const { data: neu, error } = await supabase.auth.setSession({
          access_token: access,
          refresh_token: refresh,
        });
        // Die Token nicht in Adresszeile und Verlauf stehen lassen.
        window.history.replaceState(null, "", window.location.pathname);
        if (!aktiv) return;
        // Kein Rückgriff auf eine schon bestehende Anmeldung: sonst änderte,
        // wer als Mitglied angemeldet ist, mit einem kaputten Admin-Link das
        // Passwort des Mitgliedskontos.
        if (!error) kontoGewechselt();
        setGueltig(!error);
        nennen(neu.user);
        setBereit(true);
        return;
      }
      // Der Link meldet selbst einen Fehler, etwa einen abgelaufenen Code.
      if (fragment.get("error")) {
        window.history.replaceState(null, "", window.location.pathname);
        setGueltig(false);
        setBereit(true);
        return;
      }

      // „Passwort vergessen“ aus der Web-App kommt mit ?code=… (PKCE). Den Code
      // lösen wir selbst ein, damit eine bisherige Anmeldung danach beendet
      // werden kann - vorher abmelden ginge nicht, denn signOut verwirft den
      // PKCE-Schlüssel, den der Code braucht.
      const code = new URLSearchParams(window.location.search).get("code");
      if (code) {
        const {
          data: { session: bisher },
        } = await supabase.auth.getSession();
        const { data: neu, error } = await supabase.auth.exchangeCodeForSession(code);
        window.history.replaceState(null, "", window.location.pathname);
        if (!error && bisher && bisher.user.id !== neu.user?.id) {
          // Die alte Sitzung bei Supabase beenden, mit ihrem eigenen Token.
          await fetch(`${process.env.NEXT_PUBLIC_SUPABASE_URL}/auth/v1/logout?scope=local`, {
            method: "POST",
            headers: {
              apikey: process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "",
              Authorization: `Bearer ${bisher.access_token}`,
            },
          }).catch(() => undefined);
          aktivitaetVergessen();
        }
        if (!aktiv) return;
        if (!error) kontoGewechselt();
        setGueltig(!error);
        nennen(neu.user);
        setBereit(true);
        return;
      }

      // Ohne Link: wer angemeldet ist, ändert hier sein eigenes Passwort.
      const {
        data: { session },
      } = await supabase.auth.getSession();
      if (!aktiv) return;
      setGueltig(Boolean(session));
      nennen(session?.user);
      setBereit(true);
    })();

    return () => {
      aktiv = false;
    };
  }, []);

  // Ein angezeigter Fehler bleibt stehen, bis die Eingabe stimmt.
  function nachpruefen() {
    geaendert();
    const a = erstes.current?.value ?? "", b = zweites.current?.value ?? "";
    if (ungueltig && (ungueltig.feld === "erstes" ? a.length >= 8 : a === b)) setUngueltig(null);
  }

  async function speichern(e: React.FormEvent) {
    e.preventDefault();

    setUngueltig(null);
    if (passwort.length < 8) {
      setUngueltig({ feld: "erstes", text: "Bitte mindestens acht Zeichen wählen." });
      erstes.current?.focus();
      return;
    }
    if (passwort !== wiederholung) {
      setUngueltig({ feld: "zweites", text: "Die beiden Eingaben stimmen nicht überein." });
      zweites.current?.focus();
      return;
    }

    const gescheitert = versuch();
    setLaeuft(true);
    const senden = () => client.current!.auth.updateUser({ password: passwort });
    let { error } = await senden();
    // Ein anderer Tab hat die Sitzung gewechselt, während auth-js sie erneuerte. Das Passwort ging noch nicht hinaus.
    if (error?.name === "AuthRefreshDiscardedError") ({ error } = await senden());

    if (error) {
      const ohneAntwort = ohneAuthAntwort(error);
      gescheitert({ text: ohneAntwort ? PASSWORT_OHNE_ANTWORT_TEXT : passwortFehlerText(error) }, ohneAntwort);
      setLaeuft(false);
      return;
    }

    setFertig(true);
    setLaeuft(false);
    // Kurz stehen lassen, damit die Bestätigung ankommt.
    setTimeout(() => {
      router.push("/");
      router.refresh();
    }, 1500);
  }

  return (
    <AnmeldeBuehne karte bild={bereit && !gueltig ? "abgelaufen" : undefined} titel="Passwort festlegen">
      {!bereit ? (
        <p className="leer">Einen Moment…</p>
      ) : !gueltig ? (
        <>
          <div className="anmelde-gruppe">
            <AnmeldeHinweis>
              Dieser Link ist abgelaufen oder wurde schon benutzt.
            </AnmeldeHinweis>
          </div>
          <div className="anmelde-knoepfe">
            <a className="knopf haupt gross block" href="/passwort-vergessen">
              Neuen Link anfordern
            </a>
          </div>
        </>
      ) : fertig ? (
        <div className="anmelde-gruppe">
          <AnmeldeHinweis ok>
            Passwort gespeichert. Es geht gleich weiter…
          </AnmeldeHinweis>
        </div>
      ) : (
        <form noValidate onSubmit={speichern} onInput={nachpruefen}>
          {konto && (
            <p className="anmelde-kopf">
              Für das Konto <strong>{konto}</strong>
            </p>
          )}
          <div className="anmelde-gruppe">
            <div className="anmelde-zeile">
              <label>
                <span className="anmelde-etikett">Neues Passwort</span>
                <input
                  placeholder=" "
                  type={zeigen ? "text" : "password"}
                  value={passwort}
                  onChange={(e) => setPasswort(e.target.value)}
                  autoComplete="new-password"
                  ref={erstes}
                  aria-invalid={ungueltig?.feld === "erstes" || undefined}
                  aria-describedby={ungueltig?.feld === "erstes" ? "passwort-fehler" : "passwort-hinweis"}
                  required
                  minLength={8}
                />
              </label>
              {/* Ein Auge für beide Felder: wer nachsehen will, will beide sehen. */}
              <PasswortAuge sichtbar={zeigen} umschalten={() => setZeigen((z) => !z)} />
            </div>
            <div className="anmelde-zeile">
              <label>
                <span className="anmelde-etikett">Noch einmal</span>
                <input
                  placeholder=" "
                  type={zeigen ? "text" : "password"}
                  ref={zweites}
                  aria-invalid={ungueltig?.feld === "zweites" || undefined}
                  aria-describedby={ungueltig?.feld === "zweites" ? "passwort-fehler" : undefined}
                  value={wiederholung}
                  onChange={(e) => setWiederholung(e.target.value)}
                  autoComplete="new-password"
                  required
                />
              </label>
            </div>
            {ungueltig && <AnmeldeHinweis id="passwort-fehler">{ungueltig.text}</AnmeldeHinweis>}
          </div>
          <p className="anmelde-fuss" id="passwort-hinweis">Mindestens acht Zeichen.</p>

          <div className="anmelde-knoepfe">
            <KnopfMitGrund fehler={fehler}>
              <button className="knopf haupt gross block" disabled={laeuft}>
                <KnopfInhalt laedt={laeuft} ladetext="Wird gespeichert…" fehler={fehler}>Passwort speichern</KnopfInhalt>
              </button>
            </KnopfMitGrund>
            {fehler?.text === LINK_ABGELAUFEN_TEXT && (
              <a className="leiser-verweis" href="/passwort-vergessen">Neuen Link anfordern</a>
            )}
          </div>
        </form>
      )}
    </AnmeldeBuehne>
  );
}
