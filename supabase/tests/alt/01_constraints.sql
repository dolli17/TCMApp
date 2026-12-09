-- ===========================================================================
-- Datenbank-Garantien: Doppelbuchungsschutz, Zeitraeume, Perioden-Sperre
--
-- Jede Testfunktion laeuft ueber runtests() in einer eigenen Transaktion, die
-- am Ende zurueckgerollt wird. Die Tests hinterlassen also keinen Zustand.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Hilfsdaten fuer einen Test anlegen
-- ---------------------------------------------------------------------------
create or replace function tests.fixture_court()
returns uuid
language plpgsql
as $$
declare v_id uuid;
begin
  insert into public.courts (name, short_name)
  values ('Testplatz ' || gen_random_uuid()::text, 'TP')
  returning id into v_id;
  return v_id;
end;
$$;

-- Ein Login in auth.users, so wie ihn die Edge Function member-login vor dem
-- Mitglied anlegt.
create or replace function tests.fixture_login(p_email text default null, p_id uuid default null)
returns uuid
language plpgsql
as $$
declare v_id uuid := coalesce(p_id, gen_random_uuid());
begin
  insert into auth.users (id, email, aud, role)
  values (v_id, lower(coalesce(p_email, 'login-' || v_id::text || '@example.org')),
          'authenticated', 'authenticated');
  return v_id;
end;
$$;

create or replace function tests.fixture_member(p_name text default 'Test')
returns uuid
language plpgsql
as $$
declare v_id uuid; v_email text := 'fixture-' || gen_random_uuid()::text || '@example.org';
begin
  -- Jedes Mitglied braucht eine eigene Adresse und einen Login
  -- (CHECK members_email_pflicht und members_login_pflicht).
  insert into public.members (first_name, last_name, email, auth_user_id)
  values (p_name, 'Person ' || substr(gen_random_uuid()::text, 1, 8),
          v_email, tests.fixture_login(v_email))
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function tests.type_einzel()
returns uuid
language sql
as $$ select id from public.booking_types where code = 'einzel'; $$;

-- ---------------------------------------------------------------------------
-- Weitere fachliche Constraints
-- ---------------------------------------------------------------------------
-- Jeder zahlt selbst: die Spalte billing_payer_id gibt es nicht mehr.
create or replace function tests.test_mitglied_hat_keinen_zahler()
returns setof text
language plpgsql
as $$
begin
  return next hasnt_column('public', 'members', 'billing_payer_id',
    'members.billing_payer_id ist entfernt');
end;
$$;

create or replace function tests.test_mandat_nicht_vor_unterschrift_benutzt()
returns setof text
language plpgsql
as $$
declare
  v_mem uuid := tests.fixture_member();
  v_ba  uuid;
begin
  insert into public.bank_accounts (member_id, iban_encrypted, iban_last4, holder)
  values (v_mem, '\x00'::bytea, '1234', 'Test')
  returning id into v_ba;

  return next throws_ok(
    format($q$insert into public.sepa_mandates
              (member_id, bank_account_id, reference, signed_on, last_used_on)
              values (%L, %L, 'TEST-1', current_date - 10, current_date - 20)$q$, v_mem, v_ba),
    '23514', null,
    'Mandat kann nicht vor seiner Unterschrift benutzt worden sein'
  );
end;
$$;

create or replace function tests.test_doppelte_forderung_wird_verhindert()
returns setof text
language plpgsql
as $$
declare v_mem uuid := tests.fixture_member();
begin
  insert into public.charges (member_id, payer_id, kind, period_label, amount_cents, description)
  values (v_mem, v_mem, 'fee', '2026', 19000, 'Jahresbeitrag 2026');

  return next throws_ok(
    format($q$insert into public.charges
              (member_id, payer_id, kind, period_label, amount_cents, description)
              values (%L, %L, 'fee', '2026', 19000, 'Jahresbeitrag 2026')$q$, v_mem, v_mem),
    '23505', null,
    'Zweiter Beitragslauf erzeugt keine doppelte Forderung'
  );
end;
$$;

-- Diese Datei definiert nur Testfunktionen; ausgefuehrt werden sie in
-- 99_runtests.sql. Der eine Test hier belegt, dass die Definitionen selbst
-- fehlerfrei eingespielt wurden - ohne Plan haelt pg_prove die Datei sonst
-- fuer kaputt.
select extensions.plan(1);
select extensions.pass('Constraint-Tests sind eingespielt');
select * from extensions.finish();
