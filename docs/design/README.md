# Design – hier anfangen

Wer eine Oberfläche baut oder ändert, liest zuerst diese Übersicht und dann die passende Detaildatei. Für das Web führt der Skill `.agents/skills/webdesign` durch die Arbeit.

## Was gilt

| Oberfläche | Maßstab | Datei |
|---|---|---|
| Web am Schreibtisch (Mitglieder, Verwaltung, Einstellungen, Kiosk, öffentliche Seiten) | Webdesign | [`web.md`](web.md) |
| Web am Telefon | Gliederung/Bedienung wie iOS, Aussehen wie `web.md` | [`ios-stil.md`](ios-stil.md) und [`web.md`](web.md) |
| iOS | die App selbst | [`ios-stil.md`](ios-stil.md) |
| Android | wie iOS, mit Android-Bedienung | [`ios-stil.md`](ios-stil.md) |
| Bewegung von Knöpfen und Eingabefeldern (Web, iOS, Android) | überall dieselben Werte | [`bewegung.md`](bewegung.md) |
| Texte der Oberfläche | überall dieselben | [`../begriffe.md`](../begriffe.md) |
| Farben, Schriften, Radien | eine Quelle für alle | `packages/ui/src/tokens.ts` |

Für das Web am Telefon gibt es keine eigenen Entwürfe; im Zweifel gilt der passende iOS-Bildschirm (`apps/ios`).

## Neue Muster

1. **Erst Vorhandenes nutzen:** Bestehende Bausteine (`web.md`, Abschnitt 3) und Seitentypen (Abschnitt 4) übernehmen statt neu erfinden.
2. **Neue Muster im eigenen Stil bauen:** Bei Bedarf an guten Vorbildern (Web für Schreibtisch, iOS für Telefon) orientieren und in den Formen von `web.md` umsetzen.
3. **Im selben PR festhalten:** Neue Bausteine/Seitentypen in `web.md`, Design-Entscheidungen mit Datum in Abschnitt 8 („Entschieden“).
