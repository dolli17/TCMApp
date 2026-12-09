-- ===========================================================================
-- Buchung umsetzen: anderer Platz, andere Zeit
--
-- Die Platzverwaltung legt eine Buchung auf einen freien Platz oder eine
-- andere Zeit. Wer drin steht, wird benachrichtigt; Sperrungen, Serien,
-- Vergangenes und belegte Plaetze werden abgewiesen.
--
-- Wie in den anderen Dateien werden hier nur Funktionen definiert; ausgefuehrt
-- werden sie in 99_runtests.sql. Nach tests.act_as() besteht kein Zugriff mehr
-- auf das Schema tests - Zeiten und Namen deshalb vorher in Variablen holen.
-- ===========================================================================

/** Eine Buchung, die gerade laeuft oder schon vorbei ist - am RPC vorbei angelegt. */
create or replace function tests.buchung_direkt(
  p_court_id uuid, p_member_id uuid, p_von timestamptz, p_bis timestamptz
)
returns uuid language sql as $f$
  insert into public.bookings (court_id, slot, kind, booking_type_id, member_id, created_by)
  values (p_court_id, tstzrange(p_von, p_bis, '[)'), 'booking',
          (select id from public.booking_types where code = 'einzel'), p_member_id, p_member_id)
  returning id;
$f$;

-- ---------------------------------------------------------------------------
-- Was gelingt
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- Rechte
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- Belegt
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- Abweisungen
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- Folgen: Benachrichtigung und Gastgebuehr
-- ---------------------------------------------------------------------------

create or replace function tests.test_umsetzen_ist_mail_und_push()
returns setof text language plpgsql as $f$
begin
  return next ok('booking_moved' = any (private.notification_mail_kinds()),
    'booking_moved geht per Mail');
  return next ok('booking_moved' = any (private.notification_push_kinds()),
    'booking_moved geht als Push');
  return next ok('charge_returned' = any (private.notification_mail_kinds()),
    'Die bisherigen Mailarten bleiben erhalten');
end; $f$;

-- Diese Datei definiert nur Testfunktionen; ausgefuehrt werden sie in
-- 99_runtests.sql. Ohne Plan haelt pg_prove die Datei fuer kaputt.
select extensions.plan(1);
select extensions.pass('Tests fuer das Umsetzen sind eingespielt');
select * from extensions.finish();
