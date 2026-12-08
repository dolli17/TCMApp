-- ===========================================================================
-- Umbau Paket 2: Rechtstexte, Zustimmungen, Merkmale, Notizen
--
-- Spezifikation: docs/umbau/02-antrag-onboarding-lebenslauf.md, Abschnitte
-- 2.1 bis 2.4 und 3.
--
--   rechtstexte     bisher legal_documents; beliebige Codes statt der festen
--                   drei, dazu gilt_fuer (alle oder nur Mitglieder)
--   zustimmungen    bisher member_consents; neu erteilt_von: wer zugestimmt
--                   hat, bei Minderjährigen der Elternteil
--   merkmalsarten, merkmalsoptionen, merkmale
--                   bisher member_attribute_*; neu einwilligung, ohne
--                   in_application und ohne mannschaft_interesse
--   notizen         bisher member_note_entries
--
-- Wer handelt und für wen, kommt aus private.handelnde_person() und
-- private.betroffene_person() (20270101000300_rechte.sql).
--
-- Nicht abwärtskompatibel, gewollt (Zielbild, "Abweichung von den
-- Projektregeln"). Die Inhalte (drei Rechtstexte, vier Merkmale) legt
-- seed.sql an, wie es die Spezifikation verlangt.
-- ===========================================================================

create type public.rechtstext_kreis as enum ('alle', 'mitglieder');
create type public.wertart as enum ('liste', 'text', 'datum', 'ja_nein', 'zahl');

-- ---------------------------------------------------------------------------
-- 2.1 rechtstexte (bisher legal_documents)
-- ---------------------------------------------------------------------------
create table public.rechtstexte (
  id          uuid primary key default gen_random_uuid(),
  code        text not null,
  fassung     integer not null,
  titel       text not null,
  text_md     text not null,
  gilt_fuer   public.rechtstext_kreis not null default 'mitglieder',
  gueltig_ab  date not null default private.heute(),
  aktiv       boolean not null default true,
  angelegt_am timestamptz not null default now(),
  constraint rechtstexte_code_format check (code ~ '^[a-z0-9_]+$' and char_length(code) <= 40),
  constraint rechtstexte_fassung_positiv check (fassung > 0),
  constraint rechtstexte_titel_laenge check (btrim(titel) <> '' and char_length(titel) <= 200),
  constraint rechtstexte_text_laenge check (btrim(text_md) <> '' and char_length(text_md) <= 200000),
  constraint rechtstexte_fassung_eindeutig unique (code, fassung)
);

comment on table public.rechtstexte is
  'Rechtstexte mit Fassung. Je Code höchstens eine aktive Fassung. Zustimmungen verweisen auf (code, fassung).';
comment on column public.rechtstexte.gilt_fuer is
  'alle: auch Personen ohne Mitgliedschaft (Eltern) stimmen zu. mitglieder: nur wer eine laufende oder künftige Mitgliedschaft hat.';

create unique index rechtstexte_eine_aktive on public.rechtstexte (code) where aktiv;

create trigger rechtstexte_protokollieren
  after insert or update or delete on public.rechtstexte
  for each row execute function private.protokollieren('', 'text_md', 'code,fassung,titel');

alter table public.rechtstexte enable row level security;

-- ---------------------------------------------------------------------------
-- 2.2 zustimmungen (bisher member_consents)
-- ---------------------------------------------------------------------------
create table public.zustimmungen (
  id          uuid primary key default gen_random_uuid(),
  person_id   uuid not null references public.personen (id) on delete cascade,
  code        text not null,
  fassung     integer not null,
  erteilt_am  timestamptz not null default now(),
  erteilt_von uuid references public.personen (id) on delete set null,
  constraint zustimmungen_eindeutig unique (person_id, code, fassung),
  constraint zustimmungen_rechtstext_fkey foreign key (code, fassung)
    references public.rechtstexte (code, fassung)
);

comment on table public.zustimmungen is
  'Nachweis, wer wann welcher Fassung eines Rechtstexts zugestimmt hat.';
comment on column public.zustimmungen.erteilt_von is
  'Wer zugestimmt hat. Bei Minderjährigen der Elternteil. Ab dem 18. Geburtstag zählen nur Zustimmungen, die die Person selbst erteilt hat.';

create index zustimmungen_rechtstext_idx on public.zustimmungen (code, fassung);
create index zustimmungen_erteilt_von_idx on public.zustimmungen (erteilt_von);

create trigger zustimmungen_protokollieren
  after insert or update or delete on public.zustimmungen
  for each row execute function private.protokollieren('person_id', '', 'code,fassung');

alter table public.zustimmungen enable row level security;

/**
 * Titel und Text einer Fassung lassen sich nicht mehr ändern, sobald jemand
 * ihr zugestimmt hat (bisher private.rechtstext_fassung_schuetzen).
 */
create function private.rechtstext_fassung_schuetzen()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (new.titel is distinct from old.titel or new.text_md is distinct from old.text_md)
     and exists (select 1 from public.zustimmungen z
                  where z.code = old.code and z.fassung = old.fassung) then
    raise exception 'Dieser Fassung haben Mitglieder bereits zugestimmt. Für einen neuen Text bitte eine neue Fassung anlegen.'
      using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

create trigger rechtstexte_fassung_schuetzen
  before update on public.rechtstexte
  for each row execute function private.rechtstext_fassung_schuetzen();

-- ---------------------------------------------------------------------------
-- 2.3 Merkmale (bisher member_attribute_*)
-- ---------------------------------------------------------------------------
create table public.merkmalsarten (
  id               uuid primary key default gen_random_uuid(),
  code             text not null unique,
  name             text not null,
  beschreibung     text not null,
  wertart          public.wertart not null default 'liste',
  mehrfach         boolean not null default false,
  selbst_aenderbar boolean not null default false,
  einwilligung     boolean not null default false,
  aktiv            boolean not null default true,
  reihenfolge      integer not null default 0,
  angelegt_am      timestamptz not null default now(),
  geaendert_am     timestamptz not null default now(),
  constraint merkmalsarten_code_format check (code ~ '^[a-z0-9_]+$' and char_length(code) <= 40),
  constraint merkmalsarten_name_laenge check (btrim(name) <> '' and char_length(name) <= 100),
  -- Pflicht mit Absicht: Wer ein Merkmal anlegt, benennt den Zweck.
  constraint merkmalsarten_beschreibung_laenge check (btrim(beschreibung) <> '' and char_length(beschreibung) <= 2000)
);

comment on table public.merkmalsarten is
  'Frei definierbare Merkmale an der Person. Die Beschreibung ist die Zweckbindung.';
comment on column public.merkmalsarten.einwilligung is
  'Eine Zeile in merkmale heißt "erteilt", gesetzt_am ist der Zeitpunkt, gesetzt_von wer erteilt hat, Löschen ist der Widerruf. Minderjährige erteilen sie nicht selbst.';

create trigger merkmalsarten_geaendert_am
  before update on public.merkmalsarten
  for each row execute function extensions.moddatetime(geaendert_am);

create trigger merkmalsarten_protokollieren
  after insert or update or delete on public.merkmalsarten
  for each row execute function private.protokollieren('', 'geaendert_am', 'code,name');

alter table public.merkmalsarten enable row level security;

create table public.merkmalsoptionen (
  id             uuid primary key default gen_random_uuid(),
  merkmalsart_id uuid not null references public.merkmalsarten (id) on delete cascade,
  wert           text not null,
  bezeichnung    text not null,
  reihenfolge    integer not null default 0,
  aktiv          boolean not null default true,
  constraint merkmalsoptionen_eindeutig unique (merkmalsart_id, wert),
  constraint merkmalsoptionen_wert_laenge check (btrim(wert) <> '' and char_length(wert) <= 100),
  constraint merkmalsoptionen_bezeichnung_laenge check (btrim(bezeichnung) <> '' and char_length(bezeichnung) <= 200)
);

create index merkmalsoptionen_art_idx on public.merkmalsoptionen (merkmalsart_id, reihenfolge);

alter table public.merkmalsoptionen enable row level security;

create table public.merkmale (
  id             uuid primary key default gen_random_uuid(),
  person_id      uuid not null references public.personen (id) on delete cascade,
  merkmalsart_id uuid not null references public.merkmalsarten (id) on delete restrict,
  option_id      uuid references public.merkmalsoptionen (id) on delete restrict,
  textwert       text,
  gesetzt_am     timestamptz not null default now(),
  gesetzt_von    uuid references public.personen (id) on delete set null,
  constraint merkmale_ein_wert check (num_nonnulls(option_id, textwert) = 1),
  constraint merkmale_textwert_laenge check (textwert is null or char_length(textwert) <= 500)
);

comment on table public.merkmale is
  'Werte der Merkmale je Person: ein Wert aus der Liste oder ein Text, nie beides.';

create unique index merkmale_eindeutig
  on public.merkmale (person_id, merkmalsart_id, coalesce(option_id::text, textwert));
create index merkmale_art_idx on public.merkmale (merkmalsart_id, option_id);
create index merkmale_option_idx on public.merkmale (option_id);
create index merkmale_gesetzt_von_idx on public.merkmale (gesetzt_von);

/** Ein Wert je Merkmal, wo mehrfach aus ist (bisher guard_single_attribute_value). */
create function private.merkmal_einzeln()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_art public.merkmalsarten;
begin
  select * into v_art from public.merkmalsarten where id = new.merkmalsart_id;

  if not found then
    raise exception 'Dieses Merkmal gibt es nicht.' using errcode = 'no_data_found';
  end if;

  if not v_art.mehrfach and exists (
    select 1 from public.merkmale m
    where m.person_id = new.person_id
      and m.merkmalsart_id = new.merkmalsart_id
      and m.id is distinct from new.id
  ) then
    raise exception 'Für "%" ist nur ein Wert vorgesehen.', v_art.name
      using errcode = 'check_violation';
  end if;

  return new;
end;
$$;

create trigger merkmale_einzeln
  before insert or update on public.merkmale
  for each row execute function private.merkmal_einzeln();

create trigger merkmale_protokollieren
  after insert or update or delete on public.merkmale
  for each row execute function private.protokollieren('person_id', '', 'merkmalsart_id');

alter table public.merkmale enable row level security;

-- ---------------------------------------------------------------------------
-- 2.4 notizen (bisher member_note_entries)
-- ---------------------------------------------------------------------------
create table public.notizen (
  id             uuid primary key default gen_random_uuid(),
  person_id      uuid not null references public.personen (id) on delete cascade,
  text           text not null,
  verfasst_von   uuid references public.personen (id) on delete set null,
  verfasser_name text,
  angelegt_am    timestamptz not null default now(),
  constraint notizen_text_laenge check (char_length(btrim(text)) between 1 and 2000),
  constraint notizen_verfasser_name_laenge check (char_length(verfasser_name) <= 200)
);

comment on table public.notizen is
  'Notizen der Verwaltung zu einer Person. Nur volle Rechte lesen sie. Das Protokoll hält Anlegen und Löschen fest, nie den Text.';
comment on column public.notizen.verfasser_name is
  'Name des Verfassers zum Zeitpunkt der Notiz.';

create index notizen_person_idx on public.notizen (person_id, angelegt_am desc);
create index notizen_verfasst_von_idx on public.notizen (verfasst_von);

-- Nur dass es die Notiz gibt, nie ihr Text: Nur id, person_id und
-- angelegt_am stehen im Protokoll ("="-Liste).
create trigger notizen_protokollieren
  after insert or update or delete on public.notizen
  for each row execute function private.protokollieren('person_id', '=id,person_id,angelegt_am', '');

alter table public.notizen enable row level security;

-- ---------------------------------------------------------------------------
-- Hilfsfunktionen
-- ---------------------------------------------------------------------------

/** Hat die Person eine laufende oder künftige Mitgliedschaft? */
create function private.hat_mitgliedschaft_ab_heute(p_person uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.mitgliedschaften m
    where m.person_id = p_person
      and (m.ende is null or m.ende >= private.heute()));
$$;

/**
 * Die Codes der aktiven Rechtstexte, denen p_person noch zustimmen muss.
 *
 * Es gelten alle aktiven Texte mit gilt_fuer = 'alle', dazu die mit
 * 'mitglieder', wenn die Person eine laufende oder künftige Mitgliedschaft
 * hat. Offen ist ein Text ohne Zustimmung zur aktiven Fassung. Ab dem 18.
 * Geburtstag zählen nur Zustimmungen, die die Person selbst erteilt hat.
 */
create function private.offene_rechtstexte(p_person uuid)
returns text[]
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(array_agg(r.code order by r.angelegt_am, r.code), '{}'::text[])
  from public.rechtstexte r
  where r.aktiv
    and (r.gilt_fuer = 'alle' or private.hat_mitgliedschaft_ab_heute(p_person))
    and not exists (
      select 1 from public.zustimmungen z
      where z.person_id = p_person
        and z.code = r.code
        and z.fassung = r.fassung
        and (private.ist_minderjaehrig(p_person) or z.erteilt_von = p_person));
$$;

-- ---------------------------------------------------------------------------
-- 3.1 Rechtstexte: RPCs
-- ---------------------------------------------------------------------------

/**
 * Legt die nächste Fassung zu p_code an und macht sie aktiv; die bisherige
 * wird inaktiv. gilt_fuer gilt für den Code: Ein abweichender Wert gilt für
 * alle Fassungen. Ohne Angabe bleibt der bisherige Wert, sonst 'mitglieder'.
 */
create function public.rechtstext_anlegen(
  p_code      text,
  p_titel     text,
  p_text_md   text,
  p_gilt_fuer public.rechtstext_kreis default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_code    text := btrim(coalesce(p_code, ''));
  v_titel   text := btrim(coalesce(p_titel, ''));
  v_fassung integer;
  v_kreis   public.rechtstext_kreis;
  v_id      uuid;
begin
  perform private.pruefe_volle_rechte();

  if v_code !~ '^[a-z0-9_]+$' or char_length(v_code) > 40 then
    raise exception 'Der Code darf nur Kleinbuchstaben, Ziffern und Unterstriche enthalten (höchstens 40 Zeichen).'
      using errcode = 'invalid_parameter_value';
  end if;
  if v_titel = '' or char_length(v_titel) > 200 then
    raise exception 'Bitte einen Titel mit höchstens 200 Zeichen angeben.'
      using errcode = 'invalid_parameter_value';
  end if;
  if btrim(coalesce(p_text_md, '')) = '' then
    raise exception 'Der Text fehlt.' using errcode = 'invalid_parameter_value';
  end if;

  -- Zwei gleichzeitige neue Fassungen desselben Codes reihen sich hier.
  perform pg_advisory_xact_lock(hashtext('rechtstext:' || v_code));

  select coalesce(max(r.fassung), 0) + 1,
         coalesce(p_gilt_fuer,
                  (select r2.gilt_fuer from public.rechtstexte r2
                    where r2.code = v_code order by r2.fassung desc limit 1),
                  'mitglieder')
    into v_fassung, v_kreis
  from public.rechtstexte r
  where r.code = v_code;

  update public.rechtstexte r
     set aktiv = false
   where r.code = v_code and r.aktiv;

  update public.rechtstexte r
     set gilt_fuer = v_kreis
   where r.code = v_code and r.gilt_fuer is distinct from v_kreis;

  begin
    insert into public.rechtstexte (code, fassung, titel, text_md, gilt_fuer)
    values (v_code, v_fassung, v_titel, p_text_md, v_kreis)
    returning id into v_id;
  exception when check_violation then
    raise exception 'Der Text ist zu lang.' using errcode = 'invalid_parameter_value';
  end;

  return v_id;
end;
$$;

/** Ändert Titel und Text einer Fassung, solange niemand ihr zugestimmt hat. */
create function public.rechtstext_aendern(p_id uuid, p_titel text, p_text_md text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_titel text := nullif(btrim(coalesce(p_titel, '')), '');
  v_text  text := nullif(btrim(coalesce(p_text_md, '')), '');
begin
  perform private.pruefe_volle_rechte();

  if v_titel is null or v_text is null then
    raise exception 'Titel und Text sind Pflicht.' using errcode = 'invalid_parameter_value';
  end if;

  begin
    update public.rechtstexte r
       set titel = v_titel, text_md = p_text_md
     where r.id = p_id;
  exception when check_violation then
    if sqlerrm like 'Dieser Fassung%' then
      raise;
    end if;
    raise exception 'Titel oder Text sind zu lang.' using errcode = 'invalid_parameter_value';
  end;

  if not found then
    raise exception 'Diesen Text gibt es nicht.' using errcode = 'no_data_found';
  end if;
end;
$$;

/**
 * Stimmt für die betroffene Person den aktiven Fassungen der genannten Texte
 * zu (bisher onboarding_accept_documents). erteilt_von ist die handelnde
 * Person. Minderjährige stimmen nicht selbst zu, das tut der Elternteil.
 *
 * Gibt es zur Fassung schon eine Zustimmung, die jemand anderes erteilt hat
 * (der Elternteil, bevor die Person 18 wurde), tritt die eigene an ihre
 * Stelle. Die frühere steht im Protokoll.
 */
create function public.rechtstexte_zustimmen(p_codes text[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_person  uuid := private.betroffene_person();
  v_ich     uuid := private.handelnde_person();
  v_code    text;
  v_fassung integer;
begin
  if v_person is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;

  if not private.darf_selbst('einwilligungen') then
    raise exception 'Den Rechtstexten stimmt dein Elternteil für dich zu.'
      using errcode = 'insufficient_privilege';
  end if;

  if coalesce(cardinality(p_codes), 0) = 0 then
    raise exception 'Es wurde kein Text ausgewählt.' using errcode = 'invalid_parameter_value';
  end if;

  foreach v_code in array p_codes loop
    select r.fassung into v_fassung
    from public.rechtstexte r
    where r.code = v_code and r.aktiv;

    if v_fassung is null then
      raise exception 'Den Text "%" gibt es nicht.', v_code using errcode = 'invalid_parameter_value';
    end if;

    insert into public.zustimmungen (person_id, code, fassung, erteilt_von)
    values (v_person, v_code, v_fassung, v_ich)
    on conflict (person_id, code, fassung) do update
      set erteilt_am = now(), erteilt_von = excluded.erteilt_von
      where public.zustimmungen.erteilt_von is distinct from excluded.erteilt_von;
  end loop;
end;
$$;

/**
 * Je aktivem Rechtstext, der für die betroffene Person gilt: Fassung, wann
 * und von wem zugestimmt, und ob die Zustimmung noch offen ist.
 */
create function public.meine_zustimmungen()
returns table (
  code text, titel text, fassung integer, gilt_fuer public.rechtstext_kreis,
  zugestimmt_am timestamptz, zugestimmt_von text, offen boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_person uuid := private.betroffene_person();
  v_offen  text[];
begin
  if v_person is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;

  v_offen := private.offene_rechtstexte(v_person);

  return query
    select r.code, r.titel, r.fassung, r.gilt_fuer,
           z.erteilt_am,
           case when z.erteilt_von is not null then private.person_name(z.erteilt_von) end,
           r.code = any (v_offen)
    from public.rechtstexte r
    left join public.zustimmungen z
           on z.person_id = v_person and z.code = r.code and z.fassung = r.fassung
    where r.aktiv
      and (r.gilt_fuer = 'alle' or private.hat_mitgliedschaft_ab_heute(v_person))
    order by r.angelegt_am, r.code;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3.2 Merkmale: RPCs
-- ---------------------------------------------------------------------------

/**
 * Darf die handelnde Person dieses Merkmal für die betroffene Person selbst
 * setzen? Nur selbst änderbare; Einwilligungen nicht als Minderjähriger.
 */
create function private.darf_merkmal_selbst(p_art public.merkmalsarten)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_art.selbst_aenderbar
     and (not p_art.einwilligung or private.darf_selbst('einwilligungen'));
$$;

/** Die aktiven Merkmale einer Person mit Werten und Optionen. */
create function private.merkmale_von(p_person uuid, p_verwaltung boolean)
returns table (
  code text, name text, beschreibung text, wertart public.wertart,
  mehrfach boolean, selbst_aenderbar boolean, einwilligung boolean, darf_ich boolean,
  option_wert text, option_bezeichnung text, textwert text,
  gesetzt_am timestamptz, gesetzt_von uuid, optionen jsonb
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    a.code, a.name, a.beschreibung, a.wertart, a.mehrfach, a.selbst_aenderbar, a.einwilligung,
    p_verwaltung or private.darf_merkmal_selbst(a),
    o.wert, o.bezeichnung, m.textwert, m.gesetzt_am, m.gesetzt_von,
    (select coalesce(jsonb_agg(jsonb_build_object('wert', x.wert, 'bezeichnung', x.bezeichnung)
                               order by x.reihenfolge, x.bezeichnung), '[]'::jsonb)
       from public.merkmalsoptionen x
      where x.merkmalsart_id = a.id and x.aktiv)
  from public.merkmalsarten a
  left join public.merkmale m on m.merkmalsart_id = a.id and m.person_id = p_person
  left join public.merkmalsoptionen o on o.id = m.option_id
  where a.aktiv
  order by a.reihenfolge, a.name, o.reihenfolge;
$$;

/**
 * Setzt einen Wert. p_verwaltung: volle Rechte, jedes Merkmal. Sonst nur
 * selbst änderbare und Einwilligungen nicht als Minderjähriger.
 */
create function private.merkmal_schreiben(
  p_person uuid, p_code text, p_option text, p_textwert text, p_verwaltung boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_art    public.merkmalsarten;
  v_option uuid;
  v_text   text;
begin
  select * into v_art from public.merkmalsarten where code = p_code;
  if not found then
    raise exception 'Dieses Merkmal gibt es nicht.' using errcode = 'no_data_found';
  end if;

  if not v_art.aktiv then
    raise exception 'Das Merkmal "%" ist stillgelegt.', v_art.name using errcode = 'check_violation';
  end if;

  if not p_verwaltung then
    if not v_art.selbst_aenderbar then
      raise exception 'Dieses Merkmal kann nur der Vorstand setzen.' using errcode = 'insufficient_privilege';
    end if;
    if v_art.einwilligung and not private.darf_selbst('einwilligungen') then
      raise exception 'Einwilligungen erteilt dein Elternteil für dich.' using errcode = 'insufficient_privilege';
    end if;
  end if;

  if not exists (select 1 from public.personen where id = p_person) then
    raise exception 'Diese Person gibt es nicht.' using errcode = 'no_data_found';
  end if;

  if v_art.wertart = 'ja_nein' then
    -- Die Zeile selbst ist die Aussage.
    v_text := 'ja';

  elsif v_art.wertart = 'liste' then
    select o.id into v_option
    from public.merkmalsoptionen o
    where o.merkmalsart_id = v_art.id
      and o.wert = btrim(coalesce(p_option, ''))
      and o.aktiv;

    if v_option is null then
      raise exception '"%" ist kein gültiger Wert für %.', coalesce(p_option, ''), v_art.name
        using errcode = 'invalid_parameter_value';
    end if;

  else
    v_text := nullif(btrim(coalesce(p_textwert, '')), '');
    if v_text is null then
      raise exception 'Für % fehlt der Wert.', v_art.name using errcode = 'invalid_parameter_value';
    end if;
    if char_length(v_text) > 500 then
      raise exception 'Der Wert für % ist zu lang (höchstens 500 Zeichen).', v_art.name
        using errcode = 'invalid_parameter_value';
    end if;

    -- Datum und Zahl vorab prüfen, damit die Meldung das Merkmal nennt.
    begin
      if v_art.wertart = 'datum' then perform v_text::date; end if;
      if v_art.wertart = 'zahl'  then perform v_text::numeric; end if;
    exception when others then
      raise exception '"%" passt nicht zu %.', v_text, v_art.name using errcode = 'invalid_parameter_value';
    end;
  end if;

  -- Ohne mehrfach ersetzt der neue Wert den alten.
  if not v_art.mehrfach then
    delete from public.merkmale m
    where m.person_id = p_person and m.merkmalsart_id = v_art.id
      and (m.option_id is distinct from v_option or m.textwert is distinct from v_text);
  end if;

  insert into public.merkmale (person_id, merkmalsart_id, option_id, textwert, gesetzt_von)
  values (p_person, v_art.id, v_option, v_text, private.handelnde_person())
  on conflict do nothing;
end;
$$;

/** Entfernt Werte. Ohne Option alle Werte des Merkmals. Rechte wie beim Setzen. */
create function private.merkmal_loeschen(
  p_person uuid, p_code text, p_option text, p_verwaltung boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_art public.merkmalsarten;
begin
  select * into v_art from public.merkmalsarten where code = p_code;
  if not found then
    raise exception 'Dieses Merkmal gibt es nicht.' using errcode = 'no_data_found';
  end if;

  -- Neu gegenüber remove_member_attribute: auch hier gilt die Stilllegung.
  if not v_art.aktiv then
    raise exception 'Das Merkmal "%" ist stillgelegt.', v_art.name using errcode = 'check_violation';
  end if;

  if not p_verwaltung then
    if not v_art.selbst_aenderbar then
      raise exception 'Dieses Merkmal kann nur der Vorstand ändern.' using errcode = 'insufficient_privilege';
    end if;
    if v_art.einwilligung and not private.darf_selbst('einwilligungen') then
      raise exception 'Einwilligungen widerruft dein Elternteil für dich.' using errcode = 'insufficient_privilege';
    end if;
  end if;

  if p_option is null then
    delete from public.merkmale m
    where m.person_id = p_person and m.merkmalsart_id = v_art.id;
  else
    delete from public.merkmale m
    using public.merkmalsoptionen o
    where m.person_id = p_person
      and m.merkmalsart_id = v_art.id
      and o.id = m.option_id
      and o.wert = btrim(p_option);
  end if;
end;
$$;

/** Die aktiven Merkmale der betroffenen Person (bisher member_attributes). */
create function public.meine_merkmale()
returns table (
  code text, name text, beschreibung text, wertart public.wertart,
  mehrfach boolean, selbst_aenderbar boolean, einwilligung boolean, darf_ich boolean,
  option_wert text, option_bezeichnung text, textwert text,
  gesetzt_am timestamptz, gesetzt_von uuid, optionen jsonb
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_person uuid := private.betroffene_person();
begin
  -- Neu: wirft, statt leer zu antworten, wenn niemand angemeldet ist.
  if v_person is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;

  return query select * from private.merkmale_von(v_person, false);
end;
$$;

/** Setzt ein Merkmal der betroffenen Person (bisher set_member_attribute). */
create function public.merkmal_setzen(p_code text, p_option text default null, p_textwert text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_person uuid := private.betroffene_person();
begin
  if v_person is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;
  perform private.merkmal_schreiben(v_person, p_code, p_option, p_textwert, false);
end;
$$;

/** Entfernt ein Merkmal der betroffenen Person (bisher remove_member_attribute). */
create function public.merkmal_entfernen(p_code text, p_option text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_person uuid := private.betroffene_person();
begin
  if v_person is null then
    raise exception 'Bitte melde dich an.' using errcode = 'insufficient_privilege';
  end if;
  perform private.merkmal_loeschen(v_person, p_code, p_option, false);
end;
$$;

/** Wie meine_merkmale, für eine beliebige Person. Volle Rechte. */
create function public.merkmale_verwaltung(p_person_id uuid)
returns table (
  code text, name text, beschreibung text, wertart public.wertart,
  mehrfach boolean, selbst_aenderbar boolean, einwilligung boolean, darf_ich boolean,
  option_wert text, option_bezeichnung text, textwert text,
  gesetzt_am timestamptz, gesetzt_von uuid, optionen jsonb
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();

  if not exists (select 1 from public.personen where id = p_person_id) then
    raise exception 'Diese Person gibt es nicht.' using errcode = 'no_data_found';
  end if;

  return query select * from private.merkmale_von(p_person_id, true);
end;
$$;

create function public.merkmal_setzen_verwaltung(
  p_person_id uuid, p_code text, p_option text default null, p_textwert text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  perform private.merkmal_schreiben(p_person_id, p_code, p_option, p_textwert, true);
end;
$$;

create function public.merkmal_entfernen_verwaltung(p_person_id uuid, p_code text, p_option text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();
  perform private.merkmal_loeschen(p_person_id, p_code, p_option, true);
end;
$$;

/** Legt eine Merkmalsart an oder ändert sie (bisher upsert_member_attribute_type). */
create function public.merkmalsart_speichern(
  p_code             text,
  p_name             text,
  p_beschreibung     text,
  p_wertart          public.wertart default 'liste',
  p_mehrfach         boolean default false,
  p_selbst_aenderbar boolean default false,
  p_einwilligung     boolean default false,
  p_aktiv            boolean default true,
  p_reihenfolge      integer default 0
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_code    text := btrim(coalesce(p_code, ''));
  v_bisher  public.merkmalsarten;
  v_benutzt integer;
  v_id      uuid;
begin
  perform private.pruefe_volle_rechte();

  if v_code !~ '^[a-z0-9_]+$' or char_length(v_code) > 40 then
    raise exception 'Der Schlüssel darf nur Kleinbuchstaben, Ziffern und Unterstriche enthalten.'
      using errcode = 'invalid_parameter_value';
  end if;

  if btrim(coalesce(p_name, '')) = '' then
    raise exception 'Bitte einen Namen angeben.' using errcode = 'invalid_parameter_value';
  end if;

  if btrim(coalesce(p_beschreibung, '')) = '' then
    raise exception 'Bitte beschreiben, wofür dieses Merkmal gebraucht wird.'
      using errcode = 'invalid_parameter_value';
  end if;

  select * into v_bisher from public.merkmalsarten where code = v_code;

  -- Werte, die ohne Einwilligung gesetzt wurden, würden sonst nachträglich
  -- zu Einwilligungen, die niemand erteilt hat.
  if found and not v_bisher.einwilligung and coalesce(p_einwilligung, false)
     and exists (select 1 from public.merkmale where merkmalsart_id = v_bisher.id) then
    raise exception 'Zu diesem Merkmal gibt es schon Werte. Eine Einwilligung braucht ein neues Merkmal.'
      using errcode = 'check_violation';
  end if;

  -- Die Art nachträglich zu wechseln machte die vorhandenen Werte
  -- bedeutungslos: aus einer Auswahl wird kein Datum.
  if found and v_bisher.wertart <> coalesce(p_wertart, 'liste') then
    select count(*)::integer into v_benutzt
    from public.merkmale where merkmalsart_id = v_bisher.id;

    if v_benutzt > 0 then
      raise exception 'Die Art dieses Merkmals kann nicht mehr geändert werden, solange % Personen einen Wert dazu haben.',
        v_benutzt using errcode = 'check_violation';
    end if;
  end if;

  begin
    insert into public.merkmalsarten
      (code, name, beschreibung, wertart, mehrfach, selbst_aenderbar, einwilligung, aktiv, reihenfolge)
    values
      (v_code, btrim(p_name), btrim(p_beschreibung), coalesce(p_wertart, 'liste'),
       coalesce(p_mehrfach, false), coalesce(p_selbst_aenderbar, false),
       coalesce(p_einwilligung, false), coalesce(p_aktiv, true), coalesce(p_reihenfolge, 0))
    on conflict (code) do update set
      name             = excluded.name,
      beschreibung     = excluded.beschreibung,
      wertart          = excluded.wertart,
      mehrfach         = excluded.mehrfach,
      selbst_aenderbar = excluded.selbst_aenderbar,
      einwilligung     = excluded.einwilligung,
      aktiv            = excluded.aktiv,
      reihenfolge      = excluded.reihenfolge
    returning id into v_id;
  exception when check_violation then
    raise exception 'Name oder Beschreibung sind zu lang.' using errcode = 'invalid_parameter_value';
  end;

  return v_id;
end;
$$;

/**
 * Setzt die Werteliste eines Merkmals: [{"wert": …, "bezeichnung": …}, …].
 * Nicht mehr Genanntes wird gelöscht, wenn ungenutzt, sonst stillgelegt.
 * Liefert die Zahl der aktiven Optionen (bisher set_member_attribute_options).
 */
create function public.merkmalsoptionen_setzen(p_merkmalsart_id uuid, p_optionen jsonb)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_eintrag jsonb;
  v_pos     integer := 0;
  v_aktiv   integer;
  v_werte   text[] := '{}';
begin
  perform private.pruefe_volle_rechte();

  if not exists (select 1 from public.merkmalsarten where id = p_merkmalsart_id) then
    raise exception 'Dieses Merkmal gibt es nicht.' using errcode = 'no_data_found';
  end if;

  if p_optionen is not null and jsonb_typeof(p_optionen) <> 'array' then
    raise exception 'Die Werteliste muss eine Liste sein.' using errcode = 'invalid_parameter_value';
  end if;

  for v_eintrag in select * from jsonb_array_elements(coalesce(p_optionen, '[]'::jsonb)) loop
    v_pos := v_pos + 1;

    if jsonb_typeof(v_eintrag) <> 'object' or btrim(coalesce(v_eintrag ->> 'wert', '')) = '' then
      raise exception 'Der %. Eintrag hat keinen Wert.', v_pos using errcode = 'invalid_parameter_value';
    end if;

    begin
      insert into public.merkmalsoptionen (merkmalsart_id, wert, bezeichnung, reihenfolge, aktiv)
      values (p_merkmalsart_id, btrim(v_eintrag ->> 'wert'),
              coalesce(nullif(btrim(coalesce(v_eintrag ->> 'bezeichnung', '')), ''),
                       btrim(v_eintrag ->> 'wert')),
              v_pos, true)
      on conflict (merkmalsart_id, wert) do update
        set bezeichnung = excluded.bezeichnung, reihenfolge = excluded.reihenfolge, aktiv = true;
    exception when check_violation then
      raise exception 'Der %. Eintrag ist zu lang.', v_pos using errcode = 'invalid_parameter_value';
    end;

    v_werte := v_werte || btrim(v_eintrag ->> 'wert');
  end loop;

  delete from public.merkmalsoptionen o
   where o.merkmalsart_id = p_merkmalsart_id
     and not (o.wert = any (v_werte))
     and not exists (select 1 from public.merkmale m where m.option_id = o.id);

  update public.merkmalsoptionen o
     set aktiv = false
   where o.merkmalsart_id = p_merkmalsart_id
     and not (o.wert = any (v_werte));

  select count(*)::integer into v_aktiv
  from public.merkmalsoptionen
  where merkmalsart_id = p_merkmalsart_id and aktiv;

  return v_aktiv;
end;
$$;

/** Löscht eine Merkmalsart, die niemand hat (bisher delete_member_attribute_type). */
create function public.merkmalsart_loeschen(p_code text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_art     public.merkmalsarten;
  v_benutzt integer;
begin
  perform private.pruefe_volle_rechte();

  select * into v_art from public.merkmalsarten where code = p_code;
  if not found then
    raise exception 'Dieses Merkmal gibt es nicht.' using errcode = 'no_data_found';
  end if;

  select count(*)::integer into v_benutzt
  from public.merkmale where merkmalsart_id = v_art.id;

  if v_benutzt > 0 then
    raise exception '% Personen haben einen Wert zu "%". Das Merkmal lässt sich deshalb nur stilllegen, nicht löschen.',
      v_benutzt, v_art.name using errcode = 'check_violation';
  end if;

  delete from public.merkmalsarten where id = v_art.id;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3.3 Notizen: RPCs
-- ---------------------------------------------------------------------------

/** Die Notizen zu einer Person, neueste zuerst (bisher member_notes). */
create function public.notizen(p_person_id uuid)
returns table (id uuid, text text, verfasst_von uuid, verfasser_name text, angelegt_am timestamptz)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();

  return query
    select n.id, n.text, n.verfasst_von, n.verfasser_name, n.angelegt_am
    from public.notizen n
    where n.person_id = p_person_id
    order by n.angelegt_am desc, n.id;
end;
$$;

/** Legt eine Notiz an (bisher add_member_note). Leerraum wird zusammengefasst. */
create function public.notiz_anlegen(p_person_id uuid, p_text text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ich  uuid;
  v_text text := btrim(regexp_replace(coalesce(p_text, ''), '[ \t]+', ' ', 'g'));
  v_id   uuid;
begin
  perform private.pruefe_volle_rechte();
  v_ich := private.handelnde_person();

  if v_text = '' then
    raise exception 'Erst eine Notiz schreiben.' using errcode = 'invalid_parameter_value';
  end if;
  if char_length(v_text) > 2000 then
    raise exception 'Eine Notiz darf höchstens 2000 Zeichen lang sein.'
      using errcode = 'invalid_parameter_value';
  end if;
  if not exists (select 1 from public.personen where id = p_person_id) then
    raise exception 'Diese Person gibt es nicht.' using errcode = 'no_data_found';
  end if;

  insert into public.notizen (person_id, text, verfasst_von, verfasser_name)
  values (p_person_id, v_text, v_ich, private.person_name(v_ich))
  returning id into v_id;

  return v_id;
end;
$$;

/** Löscht eine Notiz (bisher delete_member_note). */
create function public.notiz_loeschen(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();

  delete from public.notizen where id = p_id;
  if not found then
    raise exception 'Diese Notiz gibt es nicht.' using errcode = 'no_data_found';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Sichtbarkeit
-- ---------------------------------------------------------------------------

-- rechtstexte: Besucher und Angemeldete die aktiven, volle Rechte alle.
-- Besucher brauchen sie für das Antragsformular.
grant select on public.rechtstexte to anon, authenticated;

create policy rechtstexte_lesen_besucher on public.rechtstexte
  for select to anon
  using (aktiv);

create policy rechtstexte_lesen on public.rechtstexte
  for select to authenticated
  using (aktiv or (select private.hat_volle_rechte()));

-- zustimmungen: wer für die Person handeln darf, und volle Rechte
grant select on public.zustimmungen to authenticated;

create policy zustimmungen_lesen on public.zustimmungen
  for select to authenticated
  using ((select private.darf_handeln_fuer(person_id)) or (select private.hat_volle_rechte()));

-- merkmalsarten und merkmalsoptionen: jede angemeldete Person. Ohne sie
-- ließe sich nicht anzeigen, worum es bei einer Einwilligung geht.
grant select on public.merkmalsarten to authenticated;
grant select on public.merkmalsoptionen to authenticated;

create policy merkmalsarten_lesen on public.merkmalsarten
  for select to authenticated
  using (true);

create policy merkmalsoptionen_lesen on public.merkmalsoptionen
  for select to authenticated
  using (true);

-- merkmale: wer für die Person handeln darf, und volle Rechte
grant select on public.merkmale to authenticated;

create policy merkmale_lesen on public.merkmale
  for select to authenticated
  using ((select private.darf_handeln_fuer(person_id)) or (select private.hat_volle_rechte()));

-- notizen: nur volle Rechte
grant select on public.notizen to authenticated;

create policy notizen_lesen on public.notizen
  for select to authenticated
  using ((select private.hat_volle_rechte()));

-- ---------------------------------------------------------------------------
-- Rechte an den Funktionen
-- ---------------------------------------------------------------------------
revoke execute on all functions in schema private from public, anon, authenticated;
revoke execute on function public.rechtstext_anlegen(text, text, text, public.rechtstext_kreis) from public, anon, authenticated;
revoke execute on function public.rechtstext_aendern(uuid, text, text) from public, anon, authenticated;
revoke execute on function public.rechtstexte_zustimmen(text[]) from public, anon, authenticated;
revoke execute on function public.meine_zustimmungen() from public, anon, authenticated;
revoke execute on function public.meine_merkmale() from public, anon, authenticated;
revoke execute on function public.merkmal_setzen(text, text, text) from public, anon, authenticated;
revoke execute on function public.merkmal_entfernen(text, text) from public, anon, authenticated;
revoke execute on function public.merkmale_verwaltung(uuid) from public, anon, authenticated;
revoke execute on function public.merkmal_setzen_verwaltung(uuid, text, text, text) from public, anon, authenticated;
revoke execute on function public.merkmal_entfernen_verwaltung(uuid, text, text) from public, anon, authenticated;
revoke execute on function public.merkmalsart_speichern(text, text, text, public.wertart, boolean, boolean, boolean, boolean, integer) from public, anon, authenticated;
revoke execute on function public.merkmalsoptionen_setzen(uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.merkmalsart_loeschen(text) from public, anon, authenticated;
revoke execute on function public.notizen(uuid) from public, anon, authenticated;
revoke execute on function public.notiz_anlegen(uuid, text) from public, anon, authenticated;
revoke execute on function public.notiz_loeschen(uuid) from public, anon, authenticated;

-- Was Policies aufrufen (aus Paket 1, unverändert).
grant execute on function private.heute() to authenticated;
grant execute on function private.handelnde_person() to authenticated;
grant execute on function private.betroffene_person() to authenticated;
grant execute on function private.darf_handeln_fuer(uuid) to authenticated;
grant execute on function private.ist_mitglied(uuid) to authenticated;
grant execute on function private.hat_volle_rechte() to authenticated;
grant execute on function private.ist_theke() to authenticated;

grant execute on function public.rechtstext_anlegen(text, text, text, public.rechtstext_kreis) to authenticated;
grant execute on function public.rechtstext_aendern(uuid, text, text) to authenticated;
grant execute on function public.rechtstexte_zustimmen(text[]) to authenticated;
grant execute on function public.meine_zustimmungen() to authenticated;
grant execute on function public.meine_merkmale() to authenticated;
grant execute on function public.merkmal_setzen(text, text, text) to authenticated;
grant execute on function public.merkmal_entfernen(text, text) to authenticated;
grant execute on function public.merkmale_verwaltung(uuid) to authenticated;
grant execute on function public.merkmal_setzen_verwaltung(uuid, text, text, text) to authenticated;
grant execute on function public.merkmal_entfernen_verwaltung(uuid, text, text) to authenticated;
grant execute on function public.merkmalsart_speichern(text, text, text, public.wertart, boolean, boolean, boolean, boolean, integer) to authenticated;
grant execute on function public.merkmalsoptionen_setzen(uuid, jsonb) to authenticated;
grant execute on function public.merkmalsart_loeschen(text) to authenticated;
grant execute on function public.notizen(uuid) to authenticated;
grant execute on function public.notiz_anlegen(uuid, text) to authenticated;
grant execute on function public.notiz_loeschen(uuid) to authenticated;
