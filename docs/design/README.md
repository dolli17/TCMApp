# Design – hier anfangen

Stand 07.12.2026. Wer eine Oberfläche baut oder ändert, liest zuerst diese Seite
und dann die Datei, die für die Oberfläche gilt. Für das Web führt der Skill
`.claude/skills/webdesign` Schritt für Schritt durch die Arbeit.

## Was gilt

| Oberfläche | Maßstab | Datei |
|---|---|---|
| Web am Schreibtisch (Mitgliederseiten, Verwaltung, Einstellungen, Kiosk, öffentliche Seiten) | das neue Webdesign | [`web.md`](web.md) |
| Web am Telefon | Gliederung und Bedienung wie die iOS-App, Aussehen (Schrift, Farben, Karten, Knöpfe) wie `web.md` | [`ios-stil.md`](ios-stil.md) und [`web.md`](web.md) |
| iOS | die App selbst | [`ios-stil.md`](ios-stil.md) |
| Android | wie iOS, mit der Bedienung von Android | [`ios-stil.md`](ios-stil.md) |
| Wörter der Oberfläche | überall dieselben | [`../begriffe.md`](../begriffe.md) |
| Farben, Schriften, Radien | eine Quelle für alle | `packages/ui/src/tokens.ts` |

Für das Web am Telefon gibt es keine eigenen Entwürfe. Fehlt dort eine Antwort,
gilt der passende Bildschirm der iOS-App (`apps/ios`, Fotos aus den UI-Tests).

## Woher das neue Design kommt

Vorlage war der Canvas „TCM Web – neues Design“ (Dezember 2026), umgesetzt in
#206 und #207. Er ist nicht im Repo, und er ist nicht mehr nötig: Maßstab ist
das, was `web.md` beschreibt und die gebauten Seiten zeigen. Kommentare im Code,
die ein „Board …“ nennen (etwa „Board VwMitglieder“), meinen einen Entwurf aus
diesem Canvas.

## Ältere Entwürfe

Die Konzepte „Clubhaus“ (`docs/design/clubhaus/`) und „Stitch“
(`docs/design/stitch/`) sind gelöscht. Ältere Kommentare im Code verweisen noch
auf sie, etwa „docs/design/clubhaus/verwaltung, Regel 3“. Diese Verweise gelten
nicht mehr; wer die Datei braucht, findet sie in der Git-Geschichte vor dem
Commit, der diese README eingeführt hat. Maßstab ist `web.md`.

## Neue Ideen

1. **Erst das Vorhandene.** Gibt es den Baustein schon (`web.md`, Abschnitt 3)
   oder eine Seite derselben Art (Abschnitt 4), wird er übernommen, nicht neu
   erfunden.
2. **Dann Vorlagen von außen.** Für ein Muster, das es noch nicht gibt, mehrere
   Lösungen anderer Apps ansehen (Mobbin: Web für den Schreibtisch, iOS für das
   Telefon) und eine eigene Lösung in den Formen von `web.md` bauen. Nie das
   Aussehen einer fremden App übernehmen.
3. **Festhalten.** Ein neuer Baustein oder ein neuer Seitentyp kommt im selben
   PR in `web.md`. Eine Entscheidung von Lucas zum Design kommt mit Datum in
   Abschnitt 8 („Entschieden“).
