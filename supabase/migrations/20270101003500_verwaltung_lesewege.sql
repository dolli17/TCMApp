-- ===========================================================================
-- Verwaltung: Lesewege für Rechtstexte, Schlüssel, Paar-Beitrag und
-- zurückgenommene Zahlungen (TCM-134)
--
-- Was: rechtstexte_uebersicht (neu) listet alle Fassungen mit der Zahl der
-- Zustimmungen. person_akte nennt je Mitgliedschaft den Partner der
-- Beitragsgemeinschaft und den Stand des Schlüsselpfands, dazu den Betrag
-- des Pfands. forderung_akte sagt, ob sich die letzte Zahlung zurücknehmen
-- lässt.
--
-- Warum: rechtstext_anlegen, rechtstext_aendern, schluessel_setzen,
-- pfand_erledigen, beitragsgemeinschaft_bilden, beitragsgemeinschaft_aufloesen
-- und zahlung_zuruecknehmen bekommen eine Oberfläche in Web, iOS und
-- Android. Was dort möglich ist, sagt die Datenbank, nicht der Client; die
-- Apps lesen außerdem nur über RPCs.
--
-- Abwärtskompatibel: eine neue Funktion, sonst nur zusätzliche Felder in
-- zwei jsonb-Antworten. Ältere Apps und das alte Web überlesen sie.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Rechtstexte
-- ---------------------------------------------------------------------------

/**
 * Alle Fassungen aller Rechtstexte, je Code die neueste zuerst, mit der Zahl
 * der Zustimmungen. aenderbar: rechtstext_aendern geht noch, weil niemand
 * der Fassung zugestimmt hat. Nur volle Rechte.
 */
create function public.rechtstexte_uebersicht()
returns table (
  id uuid, code text, fassung integer, titel text, text_md text,
  gilt_fuer public.rechtstext_kreis, gueltig_ab date, aktiv boolean,
  angelegt_am timestamptz, zustimmungen integer, aenderbar boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.pruefe_volle_rechte();

  return query
    select r.id, r.code, r.fassung, r.titel, r.text_md, r.gilt_fuer, r.gueltig_ab, r.aktiv,
           r.angelegt_am, z.anzahl, z.anzahl = 0
    from public.rechtstexte r
    cross join lateral (
      select count(*)::integer as anzahl from public.zustimmungen x
       where x.code = r.code and x.fassung = r.fassung) z
    order by r.code, r.fassung desc;
end;
$$;

revoke execute on function public.rechtstexte_uebersicht() from public, anon, authenticated;
grant execute on function public.rechtstexte_uebersicht() to authenticated;

-- ---------------------------------------------------------------------------
-- Akte: Partner der Beitragsgemeinschaft und Schlüsselpfand
-- ---------------------------------------------------------------------------

/**
 * Die Akte einer Person: Stammdaten, Mitgliedschaften, Rollen.
 * Ohne altdaten und import_hinweise, wie der Spalten-Grant der Tabellen;
 * die notizen der Mitgliedschaften bleiben.
 *
 * Je Mitgliedschaft dazu (TCM-134):
 *   partner      die andere Mitgliedschaft der Beitragsgemeinschaft
 *                {person_id, mitgliedschaft_id, name}, sonst null
 *   pfand_stand  Stand der letzten nicht stornierten Pfandforderung
 *                (private.forderung_stand), ohne eine null
 * pfand_cent ist der Betrag, den schluessel_setzen als Pfand fordert.
 */
create or replace function public.person_akte(p_person_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_p public.personen;
begin
  perform private.pruefe_volle_rechte();

  select * into v_p from public.personen where id = p_person_id;
  if not found then
    raise exception 'Diese Person gibt es nicht.' using errcode = 'no_data_found';
  end if;

  return jsonb_build_object(
    'person', to_jsonb(v_p) - 'altdaten' - 'import_hinweise',
    'mitglied', private.ist_mitglied(v_p.id),
    'pfand_cent', private.einstellung_zahl('schluessel.pfand_cent', 5000),
    'mitgliedschaften', coalesce((
        select jsonb_agg(
                 to_jsonb(m) - 'altdaten' - 'import_hinweise'
                 || jsonb_build_object(
                      'partner', (
                        select jsonb_build_object('person_id', a.person_id, 'mitgliedschaft_id', a.id,
                                                  'name', private.person_name(a.person_id))
                        from public.mitgliedschaften a
                        where a.beitragsgemeinschaft_id = m.beitragsgemeinschaft_id and a.id <> m.id
                        limit 1),
                      'pfand_stand', (
                        select private.forderung_stand(f.id) from public.forderungen f
                        where f.mitgliedschaft_id = m.id and f.art = 'schluesselpfand' and f.storniert_am is null
                        order by f.angelegt_am desc limit 1))
                 order by m.beginn desc)
        from public.mitgliedschaften m where m.person_id = v_p.id), '[]'::jsonb),
    'rollen', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'rolle', r.rolle, 'erteilt_am', r.erteilt_am, 'erteilt_von', r.erteilt_von)
               order by r.rolle)
        from public.rollen r where r.person_id = v_p.id), '[]'::jsonb));
end;
$$;

-- ---------------------------------------------------------------------------
-- Forderung: Lässt sich die letzte Zahlung zurücknehmen?
-- ---------------------------------------------------------------------------

/**
 * Dieselbe Bedingung wie in zahlung_zuruecknehmen: bezahlt oder erlassen,
 * und die letzte Zahlung ist von Hand gebucht (keine Lastschrift).
 */
create function private.zahlung_zuruecknehmbar(p_forderung uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.forderung_stand(p_forderung) in ('bezahlt', 'erlassen')
     and coalesce((select z.quelle = 'hand' from public.zahlungen z
                    where z.forderung_id = p_forderung and z.betrag_cent > 0
                    order by z.angelegt_am desc limit 1), false);
$$;

revoke execute on function private.zahlung_zuruecknehmbar(uuid) from public, anon, authenticated;

/**
 * Eine Forderung mit Zahlungen, Posten, Lastschriften und Rückgaben in
 * zeitlicher Folge. zahlung_zuruecknehmbar (TCM-134): zahlung_zuruecknehmen
 * geht.
 */
create or replace function public.forderung_akte(p_forderung uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_f public.forderungen;
begin
  perform private.pruefe_volle_rechte();
  select * into v_f from public.forderungen where id = p_forderung;
  if not found then
    raise exception 'Diese Forderung gibt es nicht.' using errcode = 'no_data_found';
  end if;

  return private.forderung_zeile(p_forderung) || jsonb_build_object(
    'person', private.person_name(v_f.person_id),
    'mitgliedschaft_id', v_f.mitgliedschaft_id,
    'zahlung_zuruecknehmbar', private.zahlung_zuruecknehmbar(p_forderung),
    'storniert_am', v_f.storniert_am,
    'storniert_von', private.person_name(v_f.storniert_von),
    'verlauf', coalesce((
      select jsonb_agg(v.eintrag order by v.zeit, v.reihe)
      from (
        select v_f.angelegt_am as zeit, 0 as reihe,
               jsonb_build_object('art', 'angelegt', 'zeit', v_f.angelegt_am) as eintrag
        union all
        select z.angelegt_am, 2, jsonb_build_object('art', 'zahlung', 'zeit', z.angelegt_am, 'id', z.id,
                 'betrag_cent', z.betrag_cent, 'datum', z.datum, 'weg', z.weg, 'quelle', z.quelle,
                 'notiz', z.notiz, 'lastschrift_id', z.lastschrift_id, 'rueckgabe_id', z.rueckgabe_id,
                 'gebucht_von', case when z.gebucht_von is not null then private.person_name(z.gebucht_von) end)
        from public.zahlungen z where z.forderung_id = p_forderung
        union all
        select l.angelegt_am, 1, jsonb_build_object('art', 'lastschrift', 'zeit', l.angelegt_am, 'id', l.id,
                 'einzug_id', l.einzug_id, 'einzugstag', e.einzugstag, 'stand', l.stand, 'gilt', x.gilt,
                 'kennung', l.kennung)
        from public.lastschrift_posten x
        join public.lastschriften l on l.id = x.lastschrift_id
        join public.einzuege e on e.id = l.einzug_id
        where x.forderung_id = p_forderung
        union all
        select r.angelegt_am, 3, jsonb_build_object('art', 'rueckgabe', 'zeit', r.angelegt_am, 'id', r.id,
                 'datum', r.datum, 'folge', r.folge, 'grund', r.grund, 'bankgebuehr_cent', r.bankgebuehr_cent,
                 'aufloesung', r.aufloesung, 'aufgeloest_am', r.aufgeloest_am)
        from public.rueckgaben r
        where r.lastschrift_id in (select x.lastschrift_id from public.lastschrift_posten x
                                    where x.forderung_id = p_forderung and not x.herausgenommen)
        union all
        select v_f.storniert_am, 4, jsonb_build_object('art', 'storniert', 'zeit', v_f.storniert_am, 'grund', v_f.storno_grund)
        where v_f.storniert_am is not null
      ) v), '[]'::jsonb));
end;
$$;
