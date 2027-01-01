-- ===========================================================================
-- Ausfuehrung der gesamten Suite mit "supabase test db supabase/tests/*.sql"
--
-- "pnpm db:test" braucht diese Datei nicht: scripts/db-test.mjs verteilt die
-- Funktionen auf mehrere Kopien der Datenbank.
--
-- Die Dateien davor definieren ausschliesslich Funktionen - dort steht kein
-- einziger Testaufruf. Ohne diese Datei laeuft "supabase test db" deshalb ins
-- Leere: pg_prove findet keinen Plan und meldet "No subtests run".
--
-- runtests() sammelt alles, was im Schema tests mit test_ beginnt, und fuehrt
-- jede Funktion in einer eigenen Transaktion aus, die danach zurueckgerollt
-- wird. Die Tests hinterlassen also keinen Zustand - auch nicht die
-- auth.users-Eintraege, die sie fuer die Rollentests anlegen.
--
-- Die Datei heisst 99_, weil pg_prove alphabetisch laeuft: erst definieren,
-- dann ausfuehren.
--
-- Ohne Pfad ginge die CLI auch in Unterordner.
-- ===========================================================================

set search_path = extensions, public, tests;

select * from runtests('tests'::name);
