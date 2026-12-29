import { tagIn } from "./hilfen";
import { istLokalerStack, sqlLokal } from "./lokale-db";

/**
 * Den Ausgangszustand des Seeds herstellen, vor jedem Lauf (T3, O19).
 *
 * Seit dem Umbau gibt es keine eigenen Testkonten mehr: die Tests arbeiten
 * mit den Personen aus supabase/seed.sql. Dieser Schritt räumt deshalb nur
 * weg, was Tests anlegen, und lässt den Bestand des Seeds stehen.
 *
 * Die Tests buchen feste Termine im Fenster, das der Seed frei hält (08:00 und
 * 11–15 Uhr Vereinszeit). Was ein abgebrochener Lauf dort liegen ließ, stünde
 * dem nächsten im Weg. Hier also:
 * - künftige Buchungen, die in diesem Fenster beginnen, weg (der Seed bucht
 *   dort nie);
 * - künftige Sperrungen ohne Serie weg, die ein Test angelegt hat (Titel
 *   ZZTest… oder angelegt von Adam Admin, NUTZER.admin);
 * - der Serientitel aus dem Seed, falls ein Lauf beim Umbenennen abbrach;
 * - Benachrichtigungen, die nach dem Seed entstanden sind, weg (die zwei des
 *   Seeds an Anna bleiben);
 * - Rollen wie im Seed: Vera Vorstand, Adam App Admin, Paul Platzwart;
 * - Vorlauf und Kontingent auf den Werten der Migration, die Namen in der
 *   Belegung an (TCM-120);
 * - die Wahl bei den E-Mail-Benachrichtigungen wie im Seed (nur Anna: alle);
 * - eine fremde Buchung für die Berechtigungstests: Bernd Block mit Clara
 *   Cross, übermorgen 12:00 auf Platz 8, angelegt über buchung_anlegen als
 *   Bernd, wie der Seed seine Buchungen anlegt.
 */

/**
 * `tag` steht mit dem Setup für den ganzen Lauf fest, die Testprozesse erben die Variable. Rechnete jeder Test
 * ihn neu aus, suchte er die Buchung nach Mitternacht einen Tag zu spät. Zwei Tage Abstand, damit sie auch dann
 * noch nicht heute ist.
 */
export const FREMDE_BUCHUNG = {
  platz: "Platz 8",
  zeit: "12:00",
  tag: (process.env.E2E_FREMDER_TAG ??= tagIn(2)),
};

const SQL = `
begin;

-- Wann der Seed lief: die Personen entstehen in seinem ersten Schritt, der
-- ganze Seed dauert Sekunden. Was später entstand, stammt aus einem Test.
create temp table seed_stand on commit drop as
  select max(angelegt_am) + interval '5 minutes' as bis
    from public.personen where id::text like '00000000-0000-4000-a000-%';

delete from public.belegungen b
 where b.sorte = 'buchung'
   and lower(b.zeit) > now()
   and (extract(hour from lower(b.zeit) at time zone 'Europe/Berlin') = 8
        or extract(hour from lower(b.zeit) at time zone 'Europe/Berlin') between 11 and 14);

delete from public.belegungen b
 where b.sorte = 'sperrung'
   and upper(b.zeit) > now()
   and b.serie_id is null
   and (b.titel like 'ZZTest%' or b.angelegt_von = '00000000-0000-4000-a000-000000000002');

update public.serien set titel = 'Mannschaftstraining Herren'
 where titel like 'Mannschaftstraining Herren%' and titel <> 'Mannschaftstraining Herren';
update public.belegungen set titel = 'Mannschaftstraining Herren'
 where serie_id is not null and titel like 'Mannschaftstraining Herren%' and titel <> 'Mannschaftstraining Herren';
update public.serien set titel = 'Jugendtraining'
 where titel like 'Jugendtraining%' and titel <> 'Jugendtraining';
update public.belegungen set titel = 'Jugendtraining'
 where serie_id is not null and titel like 'Jugendtraining%' and titel <> 'Jugendtraining';

delete from public.benachrichtigungen where angelegt_am > (select bis from seed_stand);

delete from public.rollen r
 where not (r.person_id, r.rolle) in (
   ('00000000-0000-4000-a000-000000000001'::uuid, 'vorstand'::public.rolle),
   ('00000000-0000-4000-a000-000000000002'::uuid, 'app_admin'::public.rolle),
   ('00000000-0000-4000-a000-000000000003'::uuid, 'platzwart'::public.rolle));
insert into public.rollen (person_id, rolle, erteilt_von) values
  ('00000000-0000-4000-a000-000000000001', 'vorstand',  null),
  ('00000000-0000-4000-a000-000000000002', 'app_admin', '00000000-0000-4000-a000-000000000001'),
  ('00000000-0000-4000-a000-000000000003', 'platzwart', '00000000-0000-4000-a000-000000000001')
on conflict do nothing;

update public.einstellungen set wert = '7'::jsonb where schluessel = 'buchung.vorlauf_tage';
update public.einstellungen set wert = '0'::jsonb where schluessel = 'buchung.max_offen';
update public.einstellungen set wert = 'true'::jsonb where schluessel = 'buchung.namen_sichtbar';

delete from public.merkmale m using public.merkmalsarten a
 where a.id = m.merkmalsart_id and a.code = 'mailbenachrichtigung'
   and m.person_id <> '00000000-0000-4000-a000-000000000004';
insert into public.merkmale (person_id, merkmalsart_id, option_id, gesetzt_von)
select '00000000-0000-4000-a000-000000000004', a.id, o.id, '00000000-0000-4000-a000-000000000004'
  from public.merkmalsarten a
  join public.merkmalsoptionen o on o.merkmalsart_id = a.id and o.wert = 'alle'
 where a.code = 'mailbenachrichtigung'
   and not exists (select 1 from public.merkmale m
                    where m.merkmalsart_id = a.id and m.person_id = '00000000-0000-4000-a000-000000000004');

do $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', '00000000-0000-4000-b000-000000000005', 'role', 'authenticated')::text, true);
  perform public.buchung_anlegen(
    (select id from public.plaetze where name = '${FREMDE_BUCHUNG.platz}'),
    timestamp '${FREMDE_BUCHUNG.tag} ${FREMDE_BUCHUNG.zeit}' at time zone 'Europe/Berlin',
    'einzel', array['00000000-0000-4000-a000-000000000006']::uuid[]);
  perform set_config('request.jwt.claims', null, true);
end $$;

commit;
`;

export default async function testbestandZuruecksetzen(): Promise<void> {
  if (!istLokalerStack()) return;
  sqlLokal(SQL, "Der Testbestand ließ sich nicht zurücksetzen");
}
