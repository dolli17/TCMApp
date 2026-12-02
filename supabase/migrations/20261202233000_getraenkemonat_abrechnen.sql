-- ===========================================================================
-- Getränkemonat in einem Schritt abrechnen (TCM-66)
--
-- Bisher brauchte ein vergangener Getränkemonat zwei Klicks: erst „Monat
-- schließen“ (close_billing_period), dann „Forderungen erzeugen“
-- (charge_billing_period). Künftig ist es ein Schritt, „November abrechnen“.
--
-- Neu ist close_and_charge_billing_period(p_year, p_month, p_due_date). Sie
-- schließt einen offenen vergangenen Monat und macht daraus in derselben
-- Transaktion die Forderungen. Steht der Monat schon auf „geschlossen“
-- (Altfall), rechnet sie ihn nur noch ab; steht er auf „abgerechnet“, erzeugt
-- sie nichts mehr. Die Regeln kommen aus den beiden bestehenden RPCs, die sie
-- nacheinander aufruft: nur Administratoren, nicht der laufende Monat,
-- idempotent über den Index charges_one_per_member_kind_period. Das
-- Verwaltungsprotokoll schreibt charge_billing_period wie bisher (Sammel-
-- eintrag „monatsabrechnung“), das Schließen landet als Änderung an
-- billing_periods darin.
--
-- Die Zeile des Monats wird zu Beginn gesperrt (for update), damit zwei
-- gleichzeitige Aufrufe nicht beide schließen.
--
-- Abwärtskompatibel: Eine Funktion kommt dazu, close_billing_period und
-- charge_billing_period bleiben unverändert. Das alte Web ruft während des
-- Deploys weiter die beiden Schritte auf.
-- ===========================================================================

create or replace function public.close_and_charge_billing_period(
  p_year integer,
  p_month integer,
  p_due_date date default null
)
returns table (erzeugt integer, summe_cents integer)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_heute date := (now() at time zone 'Europe/Berlin')::date;
  v_status public.billing_period_status;
begin
  if not private.is_admin() then
    raise exception 'Getränke abrechnen dürfen nur Administratoren.'
      using errcode = 'insufficient_privilege';
  end if;

  if p_year is null or p_month is null
     or make_date(p_year, p_month, 1) >= date_trunc('month', v_heute)::date then
    raise exception
      'Der laufende Monat lässt sich noch nicht abrechnen. Bis zu seinem Ende wird an der Theke gebucht.'
      using errcode = 'invalid_parameter_value';
  end if;

  select b.status into v_status
  from public.billing_periods b
  where b.year = p_year and b.month = p_month
  for update;

  if v_status is null then
    raise exception 'Für diesen Monat gibt es keinen Abrechnungszeitraum.'
      using errcode = 'no_data_found';
  end if;

  if v_status = 'open' then
    perform public.close_billing_period(p_year, p_month);
  end if;

  return query
    select c.erzeugt, c.summe_cents
    from public.charge_billing_period(p_year, p_month, p_due_date) c;
end; $$;

comment on function public.close_and_charge_billing_period(integer, integer, date) is
  'Schließt einen vergangenen Getränkemonat und erzeugt die Forderungen in einem Schritt (TCM-66). Ein geschlossener Monat wird nur abgerechnet, ein abgerechneter erzeugt nichts mehr.';

revoke execute on function public.close_and_charge_billing_period(integer, integer, date)
  from public, anon;
grant execute on function public.close_and_charge_billing_period(integer, integer, date)
  to authenticated;
