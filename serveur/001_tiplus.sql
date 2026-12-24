-- =====================================================================
-- Tiplus en ligne — la base : comptes, boutiques, photos, commandes, fidélité
-- ---------------------------------------------------------------------
-- Une seule porte d’entrée pour l’appli : public.tiplus(f, p).
-- Les tables vivent dans un schéma privé, que l’API n’expose pas : personne ne peut les lire ni les écrire directement.
-- Tout est contrôlé ici, jamais sur le téléphone : prix, horaires, stocks, droits.
-- Les réponses attendues (« trop tard », « épuisé »…) reviennent en { "erreur": "…" }, sans exception.
-- =====================================================================
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;
create schema if not exists tiplus;
revoke all on schema tiplus from public;

-- ---------- tables ----------
create table tiplus.reglages (k text primary key, v text not null);
create table tiplus.comptes (
  id uuid primary key default gen_random_uuid(),
  email text not null unique check (email = lower(email) and length(email) between 6 and 120),
  mdp text not null,
  secours text not null,
  fondateur boolean not null default false,
  cree timestamptz not null default now());
create table tiplus.boutiques (
  id uuid primary key default gen_random_uuid(),
  compte uuid not null references tiplus.comptes on delete cascade,
  slug text not null unique check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$' and length(slug) between 2 and 48),
  tpl text not null check (tpl in ('boulangerie','boucherie','fleuriste')),
  nom text not null,
  etat text not null default 'brouillon' check (etat in ('brouillon','ligne','ferme')),
  pause timestamptz,                         -- commandes suspendues jusqu’à cette heure
  fiche jsonb not null default '{}',         -- ville, adresse, tel, intro, accueil, photo, icone, mods, loy, delai, legal, top, teinte
  h jsonb not null,                          -- 7 jours, dimanche d’abord : null ou [ouvre, ferme] ou [ouvre, ferme, début pause, fin pause]
  exc jsonb not null default '{}',           -- jours particuliers : "2026-12-25": null ou horaires
  panier jsonb,                              -- panier du soir du jour : {jour, reste, prix, h}
  four jsonb,                                -- dernière fournée ou dernier arrivage : {p, t}
  v bigint not null default 1,               -- version de la vitrine
  seq bigint not null default 0,             -- version des commandes
  num int not null default 0,                -- compteur des numéros de commande
  canal text not null default encode(extensions.gen_random_bytes(12),'hex'),  -- canal d’alerte du comptoir
  secret text not null default encode(extensions.gen_random_bytes(24),'hex'), -- signature du code en caisse
  menage date not null default current_date,
  cree timestamptz not null default now());
create index on tiplus.boutiques (compte);
create table tiplus.liens (slug text primary key, boutique uuid not null references tiplus.boutiques on delete cascade); -- anciennes adresses : un QR imprimé marche toujours
create table tiplus.sessions (
  id uuid primary key default gen_random_uuid(),
  h bytea not null unique,
  compte uuid references tiplus.comptes on delete cascade,
  boutique uuid not null references tiplus.boutiques on delete cascade,
  role text not null check (role in ('patron','equipe')),
  appareil text not null default '',
  cree timestamptz not null default now(),
  vu timestamptz not null default now());
create index on tiplus.sessions (boutique);
create table tiplus.invitations (
  h bytea primary key, fondateur boolean not null default false, reste int not null default 1,
  mot text not null default '', par uuid references tiplus.comptes on delete set null,
  cree timestamptz not null default now(), expire timestamptz not null default now() + interval '60 days');
create table tiplus.jumelages ( -- ajouter un appareil : un code court, dix minutes, une seule fois
  h bytea primary key, boutique uuid not null references tiplus.boutiques on delete cascade,
  compte uuid references tiplus.comptes on delete cascade, role text not null, expire timestamptz not null);
create table tiplus.produits (
  boutique uuid not null references tiplus.boutiques on delete cascade,
  id text not null check (id ~ '^[a-z0-9-]{1,48}$'),
  nom text not null, prix int not null check (prix between 1 and 100000), rayon text not null, format text not null default '',
  descr text not null default '', allerg jsonb, verif boolean not null default false,
  delai int not null default 0 check (delai between 0 and 168), lot int check (lot between 1 and 999),
  nouveau timestamptz, masque boolean not null default false, epuise date,
  ordre int not null default 0, g text, s text, teinte text,
  primary key (boutique, id));
create table tiplus.stories (
  id uuid primary key default gen_random_uuid(), boutique uuid not null references tiplus.boutiques on delete cascade,
  k text not null, t text not null, s text not null, produit text, g text, sv text, at timestamptz not null default now());
create index on tiplus.stories (boutique, at);
create table tiplus.commandes (
  id uuid primary key, boutique uuid not null references tiplus.boutiques on delete cascade,
  n int not null, jeton bytea not null unique, appareil bytea,
  qui text not null, tel text not null default '', note text not null default '',
  lignes jsonb not null, total int not null, retrait timestamptz not null,
  etat smallint not null default 0 check (etat between 0 and 4), motif text not null default '',
  arrive timestamptz, seq bigint not null, cree timestamptz not null default now(), maj timestamptz not null default now());
create index on tiplus.commandes (boutique, seq);
create index on tiplus.commandes (boutique, retrait);
create table tiplus.cartes (
  id uuid primary key default gen_random_uuid(), boutique uuid not null references tiplus.boutiques on delete cascade,
  h bytea not null, n int not null default 0, total int not null default 0, gagnes int not null default 0, utilises int not null default 0,
  dernier timestamptz, fenetre bigint not null default 0, cree timestamptz not null default now(), unique (boutique, h));
create table tiplus.passages (boutique uuid not null references tiplus.boutiques on delete cascade, jour date not null, n int not null default 0, primary key (boutique, jour));
create table tiplus.depots ( -- places réservées pour une photo : seul un nom tiré ici peut être déposé
  nom text primary key, boutique uuid references tiplus.boutiques on delete cascade, expire timestamptz not null default now() + interval '1 hour');
create table tiplus.a_effacer (nom text primary key, depuis timestamptz not null default now());
create table tiplus.abonnes (
  id uuid primary key default gen_random_uuid(), boutique uuid not null references tiplus.boutiques on delete cascade,
  genre text not null check (genre in ('comptoir','commande','fournee')), session uuid references tiplus.sessions on delete cascade,
  commande uuid references tiplus.commandes on delete cascade,
  endpoint text not null, p256dh text not null, auth text not null, cree timestamptz not null default now());
create unique index on tiplus.abonnes (endpoint, genre, boutique, coalesce(commande, '00000000-0000-0000-0000-000000000000'));
create index on tiplus.abonnes (boutique, genre);
create table tiplus.envois (id uuid primary key default gen_random_uuid(), boutique uuid not null references tiplus.boutiques on delete cascade,
  genre text not null, commande uuid references tiplus.commandes on delete cascade, charge jsonb not null, cree timestamptz not null default now());
create table tiplus.messages ( -- le formulaire de contact : à la boutique, ou à Tiplus quand « boutique » est vide
  id uuid primary key default gen_random_uuid(), boutique uuid references tiplus.boutiques on delete cascade,
  sujet text not null, nom text not null default '', email text not null, texte text not null, infos text not null default '',
  lu boolean not null default false, cree timestamptz not null default now());
create index on tiplus.messages (boutique, cree desc);
create table tiplus.freins (cle text not null, t timestamptz not null, n int not null default 1, primary key (cle, t));

do $$ declare r record; begin
  for r in select tablename from pg_tables where schemaname = 'tiplus' loop
    execute format('alter table tiplus.%I enable row level security', r.tablename);
  end loop; end $$;

-- ---------- petits outils ----------
create function tiplus.err(c text) returns jsonb language sql immutable set search_path = '' as $$ select jsonb_build_object('erreur', c) $$;
-- un texte propre : une ligne, sans balise ni caractère de contrôle, à la bonne longueur
create function tiplus.txt(v text, m int) returns text language sql immutable set search_path = '' as $$
  select left(btrim(regexp_replace(regexp_replace(coalesce(v,''), '[[:cntrl:]<>\u2028\u2029]+', ' ', 'g'), '[[:space:]]+', ' ', 'g')), m) $$;
create function tiplus.empreinte(v text) returns bytea language sql immutable set search_path = '' as $$ select extensions.digest(coalesce(v,''), 'sha256') $$;
create function tiplus.jeton(n int default 24) returns text language sql volatile set search_path = '' as $$
  select translate(rtrim(encode(extensions.gen_random_bytes(n), 'base64'), '='), '+/', '-_') $$;
-- un code à lire et à recopier : ni 0, ni O, ni 1, ni I
create function tiplus.code(n int) returns text language plpgsql volatile set search_path = '' as $$
declare a text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; b bytea := extensions.gen_random_bytes(n); r text := ''; begin
  for j in 0..n-1 loop r := r || substr(a, 1 + get_byte(b, j) % 32, 1); end loop; return r; end $$;
create function tiplus.propre(c text) returns text language sql immutable set search_path = '' as $$ select translate(regexp_replace(upper(coalesce(c,'')), '[^A-Z0-9]', '', 'g'), '01', 'OI') $$;
create function tiplus.jour(t timestamptz) returns date language sql stable set search_path = '' as $$ select (t at time zone 'Europe/Paris')::date $$;
create function tiplus.sec(t timestamptz) returns bigint language sql immutable set search_path = '' as $$ select floor(extract(epoch from t))::bigint $$;
create function tiplus.entete(k text) returns text language plpgsql stable set search_path = '' as $$ begin
  return (nullif(current_setting('request.headers', true), '')::json) ->> k; exception when others then return null; end $$;
create function tiplus.ip() returns text language sql stable set search_path = '' as $$
  select left(coalesce(nullif(tiplus.entete('cf-connecting-ip'),''), nullif(tiplus.entete('x-real-ip'),''), nullif(split_part(coalesce(tiplus.entete('x-forwarded-for'),''),',',1),''), '?'), 60) $$;
-- frein : vrai quand il y a trop d’essais. L’adresse IP n’est jamais gardée, seulement son empreinte du jour.
create function tiplus.frein(p_quoi text, p_qui text, p_max int, p_duree int) returns boolean language plpgsql volatile set search_path = '' as $$
declare w timestamptz := to_timestamp(floor(extract(epoch from now()) / p_duree) * p_duree); c text; nb int; begin
  c := p_quoi || ':' || encode(extensions.digest(coalesce(p_qui,'?') || current_date::text || coalesce((select r.v from tiplus.reglages r where r.k = 'sel'),''), 'sha256'), 'hex');
  insert into tiplus.freins as x values (c, w, 1) on conflict (cle, t) do update set n = x.n + 1 returning x.n into nb;
  if random() < .01 then delete from tiplus.freins where t < now() - interval '2 days'; end if;
  return nb > p_max; end $$;
insert into tiplus.reglages values ('sel', encode(extensions.gen_random_bytes(16), 'hex'));

-- prévenir les écrans ouverts : un simple « il y a du nouveau », sans aucune donnée. Une panne ici ne bloque jamais une commande.
create function tiplus.signal(canal text, charge jsonb) returns void language plpgsql volatile set search_path = '' as $$ begin
  perform realtime.send(charge, 'maj', canal, false); exception when others then null; end $$;
-- notification sur le téléphone, même appli fermée : la fonction en ligne « tiplus » s’en charge
create function tiplus.pousser(g text, b uuid, c uuid, charge jsonb) returns int language plpgsql volatile set search_path = '' as $$
declare k int; e uuid; u text; begin
  select count(*) into k from tiplus.abonnes a where a.boutique = b and a.genre = g and (c is null or g <> 'commande' or a.commande = c);
  if k = 0 then return 0; end if;
  insert into tiplus.envois (boutique, genre, commande, charge) values (b, g, case when g = 'commande' then c end, charge) returning id into e;
  begin
    select v into u from tiplus.reglages where reglages.k = 'fonction';
    if u is not null then perform net.http_post(url := u, body := jsonb_build_object('envoi', e), headers := '{"content-type":"application/json"}'::jsonb, timeout_milliseconds := 9000); end if;
  exception when others then null; end;
  return k; end $$;

-- ---------- horaires ----------
create function tiplus.h_ok(x jsonb) returns boolean language plpgsql immutable set search_path = '' as $$
declare a numeric[]; begin
  if x is null or x = 'null'::jsonb then return true; end if;
  if jsonb_typeof(x) <> 'array' or jsonb_array_length(x) not in (2, 4) then return false; end if;
  select array_agg(e::text::numeric) into a from jsonb_array_elements(x) e;
  if exists (select 1 from unnest(a) q where q < 0 or q > 24 or q * 4 <> floor(q * 4)) then return false; end if;
  return a[1] < a[2] and (array_length(a, 1) = 2 or (a[1] < a[3] and a[3] < a[4] and a[4] < a[2]));
exception when others then return false; end $$;
create function tiplus.horaires(b tiplus.boutiques, j date) returns jsonb language sql immutable set search_path = '' as $$
  select nullif(case when b.exc ? j::text then b.exc -> j::text else b.h -> extract(dow from j)::int end, 'null'::jsonb) $$;
create function tiplus.ouvert(b tiplus.boutiques, t timestamptz) returns boolean language plpgsql stable set search_path = '' as $$
declare l timestamp := t at time zone 'Europe/Paris'; m numeric := extract(hour from l) + extract(minute from l) / 60.0; x jsonb := tiplus.horaires(b, l::date); begin
  return x is not null and m >= (x->>0)::numeric and m <= (x->>1)::numeric and not (jsonb_array_length(x) = 4 and m > (x->>2)::numeric and m < (x->>3)::numeric); end $$;

-- ---------- la vitrine, telle que les clients la reçoivent ----------
-- un produit préparé en quantité limitée : ce que les commandes ont déjà pris, jour de retrait par jour de retrait
create function tiplus.pris(b uuid, i text, d date) returns int language sql stable set search_path = '' as $$
  select coalesce(sum((e->>2)::int), 0)::int from tiplus.commandes c, jsonb_array_elements(c.lignes) e where c.boutique = b and c.etat < 4 and c.retrait >= (d::timestamp at time zone 'Europe/Paris') and c.retrait < ((d + 1)::timestamp at time zone 'Europe/Paris') and e->>0 = i $$;
create function tiplus.restes(b uuid, i text, l int) returns jsonb language sql stable set search_path = '' as $$
  select jsonb_object_agg(jr, greatest(l - n, 0)) from (select tiplus.jour(c.retrait) jr, sum((e->>2)::int)::int n from tiplus.commandes c, jsonb_array_elements(c.lignes) e where c.boutique = b and c.etat < 4 and c.retrait >= (tiplus.jour(now())::timestamp at time zone 'Europe/Paris') and e->>0 = i group by 1) z $$;
create function tiplus.produit_json(p tiplus.produits) returns jsonb language sql stable set search_path = '' as $$
  select jsonb_strip_nulls(jsonb_build_object('id', p.id, 'n', p.nom, 'p', p.prix, 'c', p.rayon, 'w', nullif(p.format,''), 'd', nullif(p.descr,''), 'h', nullif(p.delai,0),
    'nv', case when p.nouveau > now() - interval '21 days' then 1 end, 'x', case when p.masque then 1 end, 'ep', case when p.epuise >= tiplus.jour(now()) then p.epuise end,
    'g', p.g, 's', p.s, 't', p.teinte, 'av', case when p.verif then 1 end, 'lot', p.lot, 'rs', case when p.lot is not null then tiplus.restes(p.boutique, p.id, p.lot) end)) || jsonb_build_object('a', p.allerg) $$;
create function tiplus.vitrine(b tiplus.boutiques, pro boolean default false) returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('v', b.v, 'slug', b.slug, 'etat', b.etat, 'tpl', b.tpl, 'nom', b.nom, 'h', b.h, 'canal', 'v-' || b.slug,
    'exc', coalesce((select jsonb_object_agg(k, e) from jsonb_each(b.exc) as t(k, e) where k >= (tiplus.jour(now()) - 1)::text), '{}'::jsonb),
    'pause', case when b.pause > now() then tiplus.sec(b.pause) end,
    'panier', case when b.panier->>'jour' = tiplus.jour(now())::text then b.panier end,
    'four', case when (b.four->>'t')::bigint > tiplus.sec(now()) - 10800 then b.four end)
  || b.fiche
  || jsonb_build_object(
    'p', coalesce((select jsonb_agg(tiplus.produit_json(p) order by p.ordre, p.nom) from tiplus.produits p where p.boutique = b.id and (pro or not p.masque)), '[]'::jsonb),
    'st', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', s.id, 'k', s.k, 't', s.t, 's', s.s, 'pr', s.produit, 'g', s.g, 'sv', s.sv, 'at', tiplus.sec(s.at))) order by s.at desc)
      from tiplus.stories s where s.boutique = b.id and s.at > now() - interval '24 hours'), '[]'::jsonb)) $$;
-- la vitrine a changé : nouvelle version, et les appli ouvertes le savent aussitôt
create function tiplus.bouge(b uuid) returns bigint language plpgsql volatile set search_path = '' as $$
declare x bigint; s text; c text; begin
  update tiplus.boutiques set v = v + 1 where id = b returning v, slug, canal into x, s, c;
  perform tiplus.signal('v-' || s, jsonb_build_object('v', x)); perform tiplus.signal('p-' || c, jsonb_build_object('v', x)); return x; end $$;
create function tiplus.trouve(s text) returns tiplus.boutiques language plpgsql stable set search_path = '' as $$
declare b tiplus.boutiques; begin
  select * into b from tiplus.boutiques where slug = s; if b.id is null then select x.* into b from tiplus.liens l join tiplus.boutiques x on x.id = l.boutique where l.slug = s; end if; return b; end $$;

-- ---------- sessions ----------
create function tiplus.session(j text) returns tiplus.sessions language plpgsql volatile set search_path = '' as $$
declare s tiplus.sessions; begin
  if j is null or length(j) < 20 then return null; end if;
  select * into s from tiplus.sessions where h = tiplus.empreinte(j) and vu > now() - interval '400 days';
  if s.id is not null and s.vu < now() - interval '20 minutes' then update tiplus.sessions set vu = now() where id = s.id; end if;
  return s; end $$;
create function tiplus.ouvre_session(b uuid, c uuid, r text, app text) returns text language plpgsql volatile set search_path = '' as $$
declare j text := tiplus.jeton(32); begin
  insert into tiplus.sessions (h, compte, boutique, role, appareil) values (tiplus.empreinte(j), c, b, r, tiplus.txt(app, 40)); return j; end $$;
create function tiplus.moi(s tiplus.sessions) returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('role', s.role, 'canal', 'p-' || b.canal, 'secret', b.secret, 'seq', b.seq, 'email', case when s.role = 'patron' then c.email end, 'fondateur', coalesce(c.fondateur, false) and s.role = 'patron', 'msg', (select count(*) from tiplus.messages m where not m.lu and s.role = 'patron' and (m.boutique = s.boutique or m.boutique is null and c.fondateur)), 'b', tiplus.vitrine(b, true))
  from tiplus.boutiques b left join tiplus.comptes c on c.id = s.compte where b.id = s.boutique $$;

-- les messages que cette session peut lire : ceux de la boutique, et ceux adressés à Tiplus pour son fondateur
create function tiplus.boite(s tiplus.sessions) returns setof tiplus.messages language sql stable set search_path = '' as $$
  select m.* from tiplus.messages m where s.role = 'patron' and (m.boutique = s.boutique or m.boutique is null and exists (select 1 from tiplus.comptes c where c.id = s.compte and c.fondateur)) $$;
create function tiplus.non_lus(s tiplus.sessions) returns int language sql stable set search_path = '' as $$ select count(*)::int from tiplus.boite(s) m where not m.lu $$;

-- ---------- compte : ouvrir, entrer, retrouver ----------
create function tiplus.adresse_libre(nom text, ville text, sauf uuid default null) returns text language plpgsql stable set search_path = '' as $$
declare a text; b text; r text; k int := 1; begin
  a := btrim(regexp_replace(translate(lower(replace(replace(nom,'œ','oe'),'æ','ae')), 'àâäáãåçéèêëíìîïñóòôöõúùûüýÿ', 'aaaaaaceeeeiiiinooooouuuuyy'), '[^a-z0-9]+', '-', 'g'), '-');
  b := btrim(regexp_replace(translate(lower(ville), 'àâäáãåçéèêëíìîïñóòôöõúùûüýÿ', 'aaaaaaceeeeiiiinooooouuuuyy'), '[^a-z0-9]+', '-', 'g'), '-');
  a := btrim(left(a, 36), '-'); if length(a) < 2 then a := 'ma-boutique'; end if; r := a;
  while r in ('api','c','pro','comptoir','commercant','aide','contact','admin','tiplus','photos') or exists (select 1 from tiplus.boutiques x where x.slug = r and x.id is distinct from sauf) or exists (select 1 from tiplus.liens l where l.slug = r and l.boutique is distinct from sauf) loop
    k := k + 1; r := case when k = 2 and length(b) > 1 and position(b in a) = 0 then btrim(left(a, 30), '-') || '-' || btrim(left(b, 16), '-') else btrim(left(a, 36), '-') || '-' || k end; end loop;
  return r; end $$;
create function tiplus.f_invitation(p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
declare i tiplus.invitations; begin
  if tiplus.frein('inv', tiplus.ip(), 30, 3600) then return tiplus.err('trop'); end if;
  select * into i from tiplus.invitations where h = tiplus.empreinte(tiplus.propre(p->>'invit')) and reste > 0 and expire > now();
  if i.h is null then return tiplus.err('invitation'); end if; return jsonb_build_object('ok', true); end $$;
create function tiplus.f_inscrire(p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
declare i tiplus.invitations; e text := lower(btrim(coalesce(p->>'email',''))); c uuid; b tiplus.boutiques; q jsonb := p->'b'; sec text; j text; s tiplus.sessions; x jsonb; k int := 0; begin
  if tiplus.frein('ins', tiplus.ip(), 12, 3600) then return tiplus.err('trop'); end if;
  if e !~ '^[^\s@<>"'']+@[^\s@<>"'']+\.[^\s@<>"'']{2,}$' or length(e) > 120 then return tiplus.err('email'); end if;
  if length(coalesce(p->>'cle','')) not between 40 and 64 then return tiplus.err('cle'); end if;
  if length(tiplus.txt(q->>'nom', 40)) < 2 then return tiplus.err('nom'); end if;
  if coalesce(q->>'tpl','') not in ('boulangerie','boucherie','fleuriste') then return tiplus.err('metier'); end if;
  if jsonb_typeof(q->'h') is distinct from 'array' or jsonb_array_length(q->'h') <> 7 or exists (select 1 from jsonb_array_elements(q->'h') d where not tiplus.h_ok(d)) then return tiplus.err('horaires'); end if;
  if exists (select 1 from tiplus.comptes where email = e) then return tiplus.err('existe'); end if;
  update tiplus.invitations set reste = reste - 1 where h = tiplus.empreinte(tiplus.propre(p->>'invit')) and reste > 0 and expire > now() returning * into i;
  if i.h is null then return tiplus.err('invitation'); end if;
  sec := tiplus.code(12);
  insert into tiplus.comptes (email, mdp, secours, fondateur) values (e, extensions.crypt(p->>'cle', extensions.gen_salt('bf', 10)), encode(tiplus.empreinte(sec), 'hex'), i.fondateur) returning id into c;
  insert into tiplus.boutiques (compte, slug, tpl, nom, h, fiche) values (c, tiplus.adresse_libre(tiplus.txt(q->>'nom', 40), tiplus.txt(q->>'ville', 40)), q->>'tpl', tiplus.txt(q->>'nom', 40), q->'h', '{}') returning * into b;
  j := tiplus.ouvre_session(b.id, c, 'patron', p->>'appareil'); s := tiplus.session(j);
  perform tiplus.fiche_ecrit(b.id, q);
  if jsonb_typeof(q->'p') = 'array' then for x in select * from jsonb_array_elements(q->'p') limit 80 loop k := k + 1; perform tiplus.produit_ecrit(b.id, x->>'id', x || jsonb_build_object('o', k)); end loop; end if;
  return tiplus.moi(s) || jsonb_build_object('jeton', j, 'secours', sec); end $$;
create function tiplus.f_entrer(p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
declare e text := lower(btrim(coalesce(p->>'email',''))); c tiplus.comptes; b uuid; j text; ok boolean; begin
  if tiplus.frein('ent', tiplus.ip(), 40, 900) or tiplus.frein('mdp', e, 8, 900) then return tiplus.err('trop'); end if;
  select * into c from tiplus.comptes where email = e;
  -- même durée de réponse, que l’adresse existe ou non
  ok := extensions.crypt(left(coalesce(p->>'cle',''), 64), coalesce(c.mdp, '$2a$10$7EqJtq98hPqEX7fNZaFWoOa5Yq5S0b0dL0d8m5n3Z0m8Gk0w5e8bW')) = c.mdp;
  if not coalesce(ok, false) then return tiplus.err('identifiants'); end if;
  select id into b from tiplus.boutiques where compte = c.id order by cree limit 1;
  delete from tiplus.freins where cle like 'mdp:%' and cle = 'mdp:' || encode(extensions.digest(e || current_date::text || coalesce((select v from tiplus.reglages where k = 'sel'),''), 'sha256'), 'hex');
  j := tiplus.ouvre_session(b, c.id, 'patron', p->>'appareil'); return tiplus.moi(tiplus.session(j)) || jsonb_build_object('jeton', j); end $$;
create function tiplus.f_secours(p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
declare e text := lower(btrim(coalesce(p->>'email',''))); c tiplus.comptes; b uuid; j text; sec text := tiplus.code(12); begin
  if tiplus.frein('sec', tiplus.ip(), 10, 3600) or tiplus.frein('sece', e, 6, 3600) then return tiplus.err('trop'); end if;
  if length(coalesce(p->>'cle','')) not between 40 and 64 then return tiplus.err('cle'); end if;
  select * into c from tiplus.comptes where email = e and secours = encode(tiplus.empreinte(tiplus.propre(p->>'code')), 'hex');
  if c.id is null then return tiplus.err('code'); end if;
  update tiplus.comptes set mdp = extensions.crypt(p->>'cle', extensions.gen_salt('bf', 10)), secours = encode(tiplus.empreinte(sec), 'hex') where id = c.id;
  delete from tiplus.sessions where compte = c.id;
  select id into b from tiplus.boutiques where compte = c.id order by cree limit 1;
  j := tiplus.ouvre_session(b, c.id, 'patron', p->>'appareil'); return tiplus.moi(tiplus.session(j)) || jsonb_build_object('jeton', j, 'secours', sec); end $$;
create function tiplus.f_lier(p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
declare x tiplus.jumelages; j text; begin
  if tiplus.frein('lie', tiplus.ip(), 20, 900) then return tiplus.err('trop'); end if;
  delete from tiplus.jumelages where h = tiplus.empreinte(tiplus.propre(p->>'code')) returning * into x;
  if x.h is null or x.expire < now() then return tiplus.err('code'); end if;
  j := tiplus.ouvre_session(x.boutique, x.compte, x.role, p->>'appareil'); return tiplus.moi(tiplus.session(j)) || jsonb_build_object('jeton', j); end $$;

-- ---------- la fiche de la boutique ----------
create function tiplus.photo_ok(b uuid, n text) returns boolean language sql stable set search_path = '' as $$ select exists (select 1 from tiplus.depots d where d.nom = n and d.boutique = b) $$;
create function tiplus.jette(n text) returns void language sql volatile set search_path = '' as $$ insert into tiplus.a_effacer select n where n is not null on conflict do nothing $$;
create function tiplus.fiche_ecrit(b uuid, q jsonb) returns text language plpgsql volatile set search_path = '' as $$
declare f jsonb; o jsonb := '{}'; x record; m jsonb; begin
  select fiche into f from tiplus.boutiques where id = b; if q is null then return null; end if;
  for x in select * from (values ('ville',40),('adresse',90),('tel',20),('intro',220),('accueil',160),('top',48)) t(k, n) loop
    if q ? x.k then o := o || jsonb_build_object(x.k, tiplus.txt(q->>x.k, x.n)); end if; end loop;
  if q ? 'teinte' then if q->>'teinte' ~ '^[0-9A-Fa-f]{6}$' then o := o || jsonb_build_object('teinte', upper(q->>'teinte')); else f := f - 'teinte'; end if; end if; -- la couleur de la boutique ; vide : celle du métier
  if q ? 'delai' then o := o || jsonb_build_object('delai', least(greatest(coalesce((q->>'delai')::int, 20), 0), 240)); end if;
  if jsonb_typeof(q->'mods') = 'object' then m := coalesce(f->'mods','{}');
    for x in select unnest(array['precommande','boutique','fournee','paniers','fidelite']) k loop if q->'mods' ? x.k then m := m || jsonb_build_object(x.k, case when (q->'mods'->>x.k) in ('1','true') then 1 else 0 end); end if; end loop; o := o || jsonb_build_object('mods', m); end if;
  if jsonb_typeof(q->'loy') = 'object' then o := o || jsonb_build_object('loy', jsonb_build_object('n', least(greatest(coalesce((q->'loy'->>'n')::int, 8), 3), 15), 'lot', tiplus.txt(q->'loy'->>'lot', 60))); end if;
  if jsonb_typeof(q->'legal') = 'object' then o := o || jsonb_build_object('legal', jsonb_strip_nulls(jsonb_build_object('nom', nullif(tiplus.txt(q->'legal'->>'nom',80),''), 'siret', nullif(tiplus.txt(q->'legal'->>'siret',40),''), 'contact', nullif(tiplus.txt(q->'legal'->>'contact',120),''), 'mediateur', nullif(tiplus.txt(q->'legal'->>'mediateur',200),'')))); end if;
  for x in select unnest(array['photo','photos','icone']) k loop if q ? x.k then
    if nullif(q->>x.k,'') is null then perform tiplus.jette(f->>x.k); f := f - x.k;
    elsif tiplus.photo_ok(b, q->>x.k) then if f->>x.k is distinct from q->>x.k then perform tiplus.jette(f->>x.k); end if; o := o || jsonb_build_object(x.k, q->>x.k); end if; end if; end loop;
  update tiplus.boutiques set fiche = f || o where id = b; return null; end $$;
create function tiplus.f_fiche(s tiplus.sessions, p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
declare q jsonb := p->'q'; b tiplus.boutiques; x record; e jsonb; n text; begin
  if s.role <> 'patron' then return tiplus.err('droit'); end if;
  select * into b from tiplus.boutiques where id = s.boutique for update;
  if q ? 'nom' then n := tiplus.txt(q->>'nom', 40); if length(n) < 2 then return tiplus.err('nom'); end if; update tiplus.boutiques set nom = n where id = b.id; end if;
  if q ? 'h' then if jsonb_typeof(q->'h') <> 'array' or jsonb_array_length(q->'h') <> 7 or exists (select 1 from jsonb_array_elements(q->'h') d where not tiplus.h_ok(d)) then return tiplus.err('horaires'); end if; update tiplus.boutiques set h = q->'h' where id = b.id; end if;
  if jsonb_typeof(q->'exc') = 'object' then e := b.exc;
    for x in select * from jsonb_each(q->'exc') loop
      if x.key !~ '^\d{4}-\d\d-\d\d$' or not (x.value = '"non"'::jsonb or tiplus.h_ok(x.value)) then return tiplus.err('horaires'); end if;
      if x.value = '"non"'::jsonb then e := e - x.key; else e := e || jsonb_build_object(x.key, x.value); end if; end loop;
    select coalesce(jsonb_object_agg(k, y), '{}') into e from (select k, y from jsonb_each(e) t(k, y) where k >= (tiplus.jour(now()) - 1)::text order by k limit 120) z;
    update tiplus.boutiques set exc = e where id = b.id; end if;
  if q ? 'etat' then if q->>'etat' not in ('brouillon','ligne','ferme') then return tiplus.err('etat'); end if;
    if q->>'etat' = 'ligne' and not exists (select 1 from tiplus.produits where boutique = b.id and not masque) then return tiplus.err('vide'); end if;
    update tiplus.boutiques set etat = q->>'etat' where id = b.id; end if;
  if q ? 'slug' then n := tiplus.adresse_libre(q->>'slug', '', b.id); if n <> b.slug then
    insert into tiplus.liens values (b.slug, b.id) on conflict (slug) do update set boutique = excluded.boutique; delete from tiplus.liens where slug = n; update tiplus.boutiques set slug = n where id = b.id; end if; end if;
  perform tiplus.fiche_ecrit(b.id, q); return jsonb_build_object('v', tiplus.bouge(b.id), 'slug', (select slug from tiplus.boutiques where id = b.id)); end $$;
-- l’équipe aussi peut souffler : pause des commandes, en un geste
create function tiplus.f_pause(s tiplus.sessions, p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
declare m int := coalesce((p->>'min')::int, 0); begin
  update tiplus.boutiques set pause = case when m > 0 then now() + make_interval(mins => least(m, 20160)) end where id = s.boutique; return jsonb_build_object('v', tiplus.bouge(s.boutique)); end $$;

-- ---------- produits et photos ----------
create function tiplus.produit_ecrit(b uuid, i text, q jsonb) returns text language plpgsql volatile set search_path = '' as $$
declare a tiplus.produits; n tiplus.produits; neuf boolean; al jsonb; begin
  if i is null or i !~ '^[a-z0-9-]{1,48}$' or i = 'panier' then return 'id'; end if;
  select * into a from tiplus.produits where boutique = b and id = i; neuf := a.id is null;
  if neuf and (select count(*) from tiplus.produits where boutique = b) >= 300 then return 'plein'; end if;
  n := a; n.boutique := b; n.id := i;
  if q ? 'n' then n.nom := tiplus.txt(q->>'n', 60); end if; if q ? 'p' then n.prix := (q->>'p')::int; end if;
  if q ? 'c' then n.rayon := tiplus.txt(q->>'c', 30); end if; if q ? 'w' then n.format := tiplus.txt(q->>'w', 26); end if; if q ? 'd' then n.descr := tiplus.txt(q->>'d', 220); end if;
  if q ? 'a' then if jsonb_typeof(q->'a') = 'array' then select coalesce(jsonb_agg(tiplus.txt(e, 40)), '[]') into al from (select e from jsonb_array_elements_text(q->'a') e limit 16) z; n.allerg := al; else n.allerg := null; end if; end if;
  if q ? 'av' then n.verif := coalesce((q->>'av') in ('1','true'), false); end if;
  if q ? 'h' then n.delai := least(greatest(coalesce((q->>'h')::int, 0), 0), 168); end if;
  if q ? 'lot' then n.lot := case when coalesce(q->>'lot','') ~ '^[0-9]{1,3}$' and (q->>'lot')::int > 0 then (q->>'lot')::int end; end if;
  if q ? 'nv' then n.nouveau := case when (q->>'nv') in ('1','true') then coalesce(a.nouveau, now()) end; end if;
  if q ? 'x' then n.masque := coalesce((q->>'x') in ('1','true'), false); end if;
  if q ? 'ep' then n.epuise := case when (q->>'ep') in ('1','true') then tiplus.jour(now()) when q->>'ep' = 'toujours' then date '2099-12-31' end; end if;
  if q ? 'o' then n.ordre := coalesce((q->>'o')::int, 0); end if;
  if q ? 't' then n.teinte := case when q->>'t' ~ '^[0-9A-Fa-f]{6}$' then q->>'t' end; end if;
  if q ? 'g' then if nullif(q->>'g','') is null then perform tiplus.jette(a.g); perform tiplus.jette(a.s); n.g := null; n.s := null; n.teinte := null;
    elsif tiplus.photo_ok(b, q->>'g') and tiplus.photo_ok(b, q->>'s') then if a.g is distinct from q->>'g' then perform tiplus.jette(a.g); perform tiplus.jette(a.s); end if; n.g := q->>'g'; n.s := q->>'s'; else return 'photo'; end if; end if;
  if length(coalesce(n.nom,'')) < 1 then return 'nom'; end if; if n.prix is null or n.prix not between 1 and 100000 then return 'prix'; end if;
  n.rayon := coalesce(nullif(n.rayon,''), 'Produits'); n.format := coalesce(n.format,''); n.descr := coalesce(n.descr,''); n.delai := coalesce(n.delai,0); n.masque := coalesce(n.masque,false); n.verif := coalesce(n.verif,false);
  if n.ordre is null then select coalesce(max(ordre),0) + 1 into n.ordre from tiplus.produits where boutique = b; end if;
  insert into tiplus.produits select n.* on conflict (boutique, id) do update set nom = excluded.nom, prix = excluded.prix, rayon = excluded.rayon, format = excluded.format, descr = excluded.descr, allerg = excluded.allerg, verif = excluded.verif, delai = excluded.delai, lot = excluded.lot, nouveau = excluded.nouveau, masque = excluded.masque, epuise = excluded.epuise, ordre = excluded.ordre, g = excluded.g, s = excluded.s, teinte = excluded.teinte;
  return null; exception when invalid_text_representation or numeric_value_out_of_range then return 'valeur'; end $$;
create function tiplus.f_produits(s tiplus.sessions, p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
declare x jsonb; e text; r jsonb := '{}'; q jsonb; begin
  if jsonb_typeof(p->'l') is distinct from 'array' or jsonb_array_length(p->'l') > 80 then return tiplus.err('valeur'); end if;
  perform 1 from tiplus.boutiques where id = s.boutique for update;
  for x in select * from jsonb_array_elements(p->'l') loop q := x->'q';
    if s.role <> 'patron' then if not exists (select 1 from tiplus.produits where boutique = s.boutique and id = x->>'id') or (select count(*) from jsonb_object_keys(q) k where k <> 'ep') > 0 then return tiplus.err('droit'); end if; end if;
    if q = 'null'::jsonb then insert into tiplus.a_effacer select z from tiplus.produits t, unnest(array[t.g, t.s]) z where t.boutique = s.boutique and t.id = x->>'id' and z is not null on conflict do nothing; delete from tiplus.produits where boutique = s.boutique and id = x->>'id';
    else e := tiplus.produit_ecrit(s.boutique, x->>'id', q); if e is not null then r := r || jsonb_build_object(x->>'id', e); end if; end if; end loop;
  return jsonb_build_object('v', tiplus.bouge(s.boutique)) || case when r <> '{}'::jsonb then jsonb_build_object('refus', r) else '{}'::jsonb end; end $$;
create function tiplus.f_photo(s tiplus.sessions, p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
declare r text; x text := case when p->>'x' = 'png' then '.png' else '.jpg' end; begin
  if s.role <> 'patron' then return tiplus.err('droit'); end if; if tiplus.frein('pho', s.boutique::text, 400, 86400) then return tiplus.err('trop'); end if;
  r := left(replace(s.boutique::text, '-', ''), 12) || '/' || tiplus.jeton(15);
  insert into tiplus.depots (nom, boutique) values (r || x, s.boutique), (r || '-s' || x, s.boutique); return jsonb_build_object('g', r || x, 's', r || '-s' || x); end $$;
-- lu par la règle du stockage : ce nom de fichier a-t-il été réservé à l’instant ?
create function public.tiplus_depot(n text) returns boolean language sql stable security definer set search_path = '' as $$ select exists (select 1 from tiplus.depots d where d.nom = n and d.expire > now()) $$;

-- ---------- publier : fournée, panier du soir, story ----------
create function tiplus.f_four(s tiplus.sessions, p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
declare b tiplus.boutiques; q tiplus.produits; k int := 0; d jsonb; begin
  select * into b from tiplus.boutiques where id = s.boutique for update;
  if p->>'p' is null then update tiplus.boutiques set four = null where id = b.id; return jsonb_build_object('v', tiplus.bouge(b.id)); end if;
  select * into q from tiplus.produits where boutique = b.id and id = p->>'p'; if q.id is null then return tiplus.err('produit'); end if;
  d := coalesce(b.four, '{}'); update tiplus.boutiques set four = jsonb_build_object('p', q.id, 't', tiplus.sec(now())) where id = b.id; update tiplus.produits set epuise = null where boutique = b.id and id = q.id;
  -- jamais plus de deux alertes par jour chez les clients : on ne lasse personne
  if not tiplus.frein('four', b.id::text, 2, 86400) and b.etat = 'ligne' then k := tiplus.pousser('fournee', b.id, null, jsonb_build_object('t', b.nom, 'b', case when b.tpl = 'boulangerie' then 'Ça sort du four : ' else 'Tout juste arrivé : ' end || q.nom || '.', 'u', '?c=' || b.slug, 'tag', 'four')); end if;
  return jsonb_build_object('v', tiplus.bouge(b.id), 'avertis', k); end $$;
create function tiplus.f_panier(s tiplus.sessions, p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
declare q int := coalesce((p->>'q')::int, 0); begin
  update tiplus.boutiques set panier = case when q > 0 then jsonb_build_object('jour', tiplus.jour(now()), 'reste', least(q, 99), 'prix', least(greatest(coalesce((p->>'prix')::int, 500), 50), 20000), 'vaut', least(greatest(coalesce((p->>'vaut')::int, 0), 0), 40000), 'h', least(greatest(coalesce((p->>'h')::numeric, 18), 0), 23.75)) end where id = s.boutique;
  return jsonb_build_object('v', tiplus.bouge(s.boutique)); exception when invalid_text_representation then return tiplus.err('valeur'); end $$;
create function tiplus.f_story(s tiplus.sessions, p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
declare i uuid; begin
  if p ? 'ote' then with o as (delete from tiplus.stories where boutique = s.boutique and id = (p->>'ote')::uuid returning g, sv) insert into tiplus.a_effacer select z from o, unnest(array[o.g, o.sv]) z where z is not null on conflict do nothing; return jsonb_build_object('v', tiplus.bouge(s.boutique)); end if;
  if (select count(*) from tiplus.stories where boutique = s.boutique and at > now() - interval '24 hours') >= 8 then return tiplus.err('plein'); end if;
  if length(tiplus.txt(p->>'t', 38)) < 1 then return tiplus.err('titre'); end if;
  if nullif(p->>'g','') is not null and not (tiplus.photo_ok(s.boutique, p->>'g') and tiplus.photo_ok(s.boutique, p->>'s')) then return tiplus.err('photo'); end if;
  insert into tiplus.stories (boutique, k, t, s, produit, g, sv) values (s.boutique, tiplus.txt(p->>'k', 20), tiplus.txt(p->>'t', 38), tiplus.txt(p->>'x', 90), nullif(p->>'pr',''), nullif(p->>'g',''), nullif(p->>'s','')) returning id into i;
  return jsonb_build_object('v', tiplus.bouge(s.boutique), 'id', i); end $$;

-- ---------- commandes : côté client ----------
create function tiplus.commande_json(c tiplus.commandes) returns jsonb language sql stable set search_path = '' as $$
  select jsonb_strip_nulls(jsonb_build_object('id', c.id, 'n', c.n, 'qui', nullif(c.qui,''), 'tel', nullif(c.tel,''), 'note', nullif(c.note,''), 'l', c.lignes, 'tot', c.total, 'at', tiplus.sec(c.retrait), 'st', c.etat, 'mo', nullif(c.motif,''), 'com', tiplus.sec(c.arrive), 't', tiplus.sec(c.cree), 'm', tiplus.sec(c.maj), 'q', c.seq)) $$;
create function tiplus.f_boutique(p jsonb) returns jsonb language plpgsql stable set search_path = '' as $$
declare b tiplus.boutiques := tiplus.trouve(p->>'slug'); begin
  if b.id is null or b.etat = 'brouillon' then return tiplus.err('inconnue'); end if;
  if (p->>'v')::bigint = b.v and p->>'slug' = b.slug and (p->>'j') = tiplus.jour(now())::text then return jsonb_build_object('v', b.v, 'pareil', true); end if;
  return tiplus.vitrine(b) || jsonb_build_object('j', tiplus.jour(now())); end $$;
create function tiplus.f_commander(p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
declare b tiplus.boutiques := tiplus.trouve(p->>'slug'); c tiplus.commandes; cid uuid; ret timestamptz; x jsonb; q tiplus.produits; k int; l jsonb := '[]'; tot int := 0; na int := 0; dmax int := 0; lim boolean := false; deja int; jr date; j text; dl int; qui text := tiplus.txt(p->>'qui', 30); begin
  if b.id is null or b.etat <> 'ligne' then return tiplus.err('inconnue'); end if;
  cid := (p->>'id')::uuid; j := p->>'jeton'; if cid is null or length(coalesce(j,'')) < 24 then return tiplus.err('valeur'); end if;
  -- la même commande renvoyée après une coupure de réseau ne compte qu’une fois
  select * into c from tiplus.commandes where id = cid; if c.id is not null then if c.jeton = tiplus.empreinte(j) then return tiplus.commande_json(c) || jsonb_build_object('deja', true); else return tiplus.err('valeur'); end if; end if;
  if tiplus.frein('cmd', tiplus.ip() || b.id::text, 25, 3600) or tiplus.frein('cma', coalesce(p->>'appareil','?') || b.id::text, 8, 3600) then return tiplus.err('trop'); end if;
  if coalesce((b.fiche->'mods'->>'precommande')::int, 1) = 0 then return tiplus.err('ferme'); end if; if b.pause > now() then return tiplus.err('pause') || jsonb_build_object('jusqua', tiplus.sec(b.pause)); end if;
  if length(qui) < 1 then return tiplus.err('nom'); end if;
  if jsonb_typeof(p->'l') is distinct from 'array' or jsonb_array_length(p->'l') not between 1 and 60 then return tiplus.err('vide'); end if;
  ret := to_timestamp((p->>'at')::bigint); jr := tiplus.jour(ret); dl := coalesce((b.fiche->>'delai')::int, 20);
  if ret < now() + make_interval(mins => greatest(dl - 6, 0)) then return tiplus.err('tard'); end if; if ret > now() + interval '15 days' or not tiplus.ouvert(b, ret) then return tiplus.err('horaire'); end if;
  select * into b from tiplus.boutiques where id = b.id for update;
  for x in select * from jsonb_array_elements(p->'l') loop k := (x->>1)::int; if k is null or k not between 1 and 60 then return tiplus.err('valeur'); end if; na := na + k;
    if x->>0 = 'panier' then
      if b.panier is null or b.panier->>'jour' <> tiplus.jour(now())::text or jr <> tiplus.jour(now()) or extract(hour from ret at time zone 'Europe/Paris') + extract(minute from ret at time zone 'Europe/Paris') / 60.0 < (b.panier->>'h')::numeric then return tiplus.err('epuise') || '{"p":"panier"}'; end if;
      if (b.panier->>'reste')::int < k then return tiplus.err('epuise') || '{"p":"panier"}'; end if;
      b.panier := jsonb_set(b.panier, '{reste}', to_jsonb((b.panier->>'reste')::int - k)); l := l || jsonb_build_array(jsonb_build_array('panier', 'Panier du soir (surprise)', k, (b.panier->>'prix')::int)); tot := tot + k * (b.panier->>'prix')::int;
    else
      select * into q from tiplus.produits where boutique = b.id and id = x->>0; if q.id is null or q.masque then return tiplus.err('retire') || jsonb_build_object('p', x->>0); end if;
      if q.epuise >= jr then return tiplus.err('epuise') || jsonb_build_object('p', q.id); end if;
      if q.lot is not null then lim := true; select tiplus.pris(b.id, q.id, jr) + coalesce(sum((e->>2)::int), 0) into deja from jsonb_array_elements(l) e where e->>0 = q.id; if deja + k > q.lot then return tiplus.err('epuise') || jsonb_build_object('p', q.id, 'r', greatest(q.lot - deja, 0)); end if; end if;
      dmax := greatest(dmax, q.delai); l := l || jsonb_build_array(jsonb_build_array(q.id, q.nom || case when q.format <> '' then ' (' || q.format || ')' else '' end, k, q.prix)); tot := tot + k * q.prix; end if; end loop;
  if na > 150 then return tiplus.err('valeur'); end if; if dmax > 0 and ret < now() + make_interval(hours => dmax) - interval '10 minutes' then return tiplus.err('delai') || jsonb_build_object('h', dmax); end if;
  -- le prix a changé entre-temps : on le dit, et le client confirme
  if (p->>'tot')::int is distinct from tot then return tiplus.err('prix') || jsonb_build_object('tot', tot); end if;
  update tiplus.boutiques set seq = seq + 1, num = num + 1, panier = b.panier where id = b.id returning seq, num into b.seq, b.num;
  insert into tiplus.commandes (id, boutique, n, jeton, appareil, qui, tel, note, lignes, total, retrait, seq) values (cid, b.id, 100 + b.num % 900, tiplus.empreinte(j), tiplus.empreinte(p->>'appareil'), qui, tiplus.txt(p->>'tel', 20), tiplus.txt(p->>'note', 200), l, tot, ret, b.seq) returning * into c;
  if lim or b.panier is not null and l @> '[["panier"]]' then perform tiplus.bouge(b.id); end if;
  perform tiplus.signal('p-' || b.canal, jsonb_build_object('q', b.seq));
  perform tiplus.pousser('comptoir', b.id, c.id, jsonb_build_object('t', 'Nouvelle commande · ' || c.qui, 'b', tiplus.quand(ret) || ' · ' || (select string_agg((e->>2) || ' × ' || (e->>1), ', ') from jsonb_array_elements(l) e), 'u', '?p=comptoir', 'tag', 'c' || c.n));
  return tiplus.commande_json(c); exception when invalid_text_representation or numeric_value_out_of_range or datetime_field_overflow then return tiplus.err('valeur'); end $$;
create function tiplus.quand(t timestamptz) returns text language sql stable set search_path = '' as $$
  select case tiplus.jour(t) - tiplus.jour(now()) when 0 then '' when 1 then 'Demain ' else to_char(t at time zone 'Europe/Paris', 'DD/MM ') end || to_char(t at time zone 'Europe/Paris', 'FMHH24"h"') || case when extract(minute from t) > 0 then to_char(t at time zone 'Europe/Paris', 'MI') else '' end $$;
create function tiplus.f_suivre(p jsonb) returns jsonb language plpgsql stable set search_path = '' as $$ begin
  if jsonb_typeof(p->'l') is distinct from 'array' or jsonb_array_length(p->'l') > 40 then return tiplus.err('valeur'); end if;
  return jsonb_build_object('l', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', c.id, 'n', c.n, 'st', c.etat, 'mo', nullif(c.motif,''), 'com', tiplus.sec(c.arrive), 'at', tiplus.sec(c.retrait), 'm', tiplus.sec(c.maj)))) from tiplus.commandes c where c.jeton in (select tiplus.empreinte(e) from jsonb_array_elements_text(p->'l') e)), '[]'::jsonb)); end $$;
create function tiplus.commande_bouge(c uuid) returns tiplus.commandes language plpgsql volatile set search_path = '' as $$
declare r tiplus.commandes; k bigint; can text; begin
  update tiplus.boutiques b set seq = b.seq + 1 from tiplus.commandes x where x.id = c and b.id = x.boutique returning b.seq, b.canal into k, can;
  update tiplus.commandes set seq = k, maj = now() where id = c returning * into r;
  perform tiplus.signal('p-' || can, jsonb_build_object('q', k)); perform tiplus.signal('c-' || r.id, jsonb_build_object('st', r.etat)); return r; end $$;
create function tiplus.f_annuler(p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
declare c tiplus.commandes; begin
  select * into c from tiplus.commandes where jeton = tiplus.empreinte(p->>'jeton') for update; if c.id is null then return tiplus.err('inconnue'); end if;
  if c.etat = 4 then return tiplus.commande_json(c); end if; if c.etat > 1 or c.retrait < now() + interval '1 hour' then return tiplus.err('tard'); end if;
  update tiplus.commandes set etat = 4, motif = 'client' where id = c.id; perform tiplus.rend_panier(c); c := tiplus.commande_bouge(c.id);
  perform tiplus.pousser('comptoir', c.boutique, c.id, jsonb_build_object('t', 'Commande annulée · ' || c.qui, 'b', 'N° ' || c.n || ', ' || tiplus.quand(c.retrait), 'u', '?p=comptoir', 'tag', 'c' || c.n)); return tiplus.commande_json(c); end $$;
create function tiplus.rend_panier(c tiplus.commandes) returns void language plpgsql volatile set search_path = '' as $$
declare k int; begin select sum((e->>2)::int) into k from jsonb_array_elements(c.lignes) e where e->>0 = 'panier'; if k > 0 then
  update tiplus.boutiques set panier = jsonb_set(panier, '{reste}', to_jsonb((panier->>'reste')::int + k)) where id = c.boutique and panier->>'jour' = tiplus.jour(c.retrait)::text; end if;
  if k > 0 or exists (select 1 from jsonb_array_elements(c.lignes) e join tiplus.produits q on q.boutique = c.boutique and q.id = e->>0 and q.lot is not null) then perform tiplus.bouge(c.boutique); end if; end $$;
create function tiplus.f_arrive(p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
declare c tiplus.commandes; begin
  update tiplus.commandes set arrive = coalesce(arrive, now()) where jeton = tiplus.empreinte(p->>'jeton') and etat < 3 returning * into c; if c.id is null then return tiplus.err('inconnue'); end if;
  if c.arrive > now() - interval '5 seconds' then c := tiplus.commande_bouge(c.id); perform tiplus.pousser('comptoir', c.boutique, c.id, jsonb_build_object('t', c.qui || ' arrive', 'b', 'Commande n° ' || c.n, 'u', '?p=comptoir', 'tag', 'c' || c.n)); end if; return tiplus.commande_json(c); end $$;

-- ---------- commandes : côté comptoir ----------
create function tiplus.f_comptoir(s tiplus.sessions, p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
declare b tiplus.boutiques; d bigint := coalesce((p->>'q')::bigint, 0); r jsonb; begin
  select * into b from tiplus.boutiques where id = s.boutique;
  if b.menage < current_date then perform tiplus.menage(b.id); end if;
  r := jsonb_build_object('q', b.seq, 'v', b.v, 'msg', tiplus.non_lus(s), 'l', coalesce((select jsonb_agg(tiplus.commande_json(c) order by c.seq) from tiplus.commandes c where c.boutique = b.id and c.seq > d and (d > 0 or c.retrait > now() - interval '3 days')), '[]'::jsonb));
  if (p->>'v')::bigint is distinct from b.v then r := r || jsonb_build_object('b', tiplus.vitrine(b, true)); end if; return r; end $$;
create function tiplus.f_etat(s tiplus.sessions, p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
declare c tiplus.commandes; ne int := (p->>'st')::int; b tiplus.boutiques; begin
  select * into c from tiplus.commandes where id = (p->>'id')::uuid and boutique = s.boutique for update; if c.id is null then return tiplus.err('inconnue'); end if;
  if ne is null or ne not between 0 and 4 then return tiplus.err('valeur'); end if; if c.etat = 4 and c.motif = 'client' then return tiplus.err('annulee') || jsonb_build_object('c', tiplus.commande_json(c)); end if;
  if c.etat = ne then return jsonb_build_object('c', tiplus.commande_json(c)); end if;
  update tiplus.commandes set etat = ne, motif = case when ne = 4 then coalesce(nullif(tiplus.txt(p->>'mo', 90),''), 'La boutique ne peut pas la préparer') else '' end where id = c.id; if ne = 4 then perform tiplus.rend_panier(c); end if;
  c := tiplus.commande_bouge(c.id); select * into b from tiplus.boutiques where id = s.boutique;
  if ne = 2 then perform tiplus.pousser('commande', b.id, c.id, jsonb_build_object('t', 'Votre commande est prête', 'b', 'N° ' || c.n || ' vous attend chez ' || b.nom || '.', 'u', '?c=' || b.slug || '&p=commandes', 'tag', 'cmd' || c.n));
  elsif ne = 4 then perform tiplus.pousser('commande', b.id, c.id, jsonb_build_object('t', 'Commande n° ' || c.n || ' refusée', 'b', c.motif || '.', 'u', '?c=' || b.slug || '&p=commandes', 'tag', 'cmd' || c.n)); end if;
  return jsonb_build_object('c', tiplus.commande_json(c)); exception when invalid_text_representation then return tiplus.err('valeur'); end $$;
create function tiplus.meilleurs(b uuid, n int) returns jsonb language sql stable set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_array(i, q, t, nm) order by q desc, t desc), '[]'::jsonb) from (select e->>0 i, sum((e->>2)::int)::int q, sum((e->>2)::int * (e->>3)::int)::int t, max(e->>1) nm from tiplus.commandes c, jsonb_array_elements(c.lignes) e
    where c.boutique = b and c.etat < 4 and tiplus.jour(c.retrait) between tiplus.jour(now()) - (n - 1) and tiplus.jour(now()) group by 1 order by 2 desc, 3 desc limit 5) z $$;
create function tiplus.f_chiffres(s tiplus.sessions, p jsonb) returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'j', (select jsonb_agg(jsonb_build_array(d::date, coalesce(k, 0), coalesce(t, 0), coalesce(pa.n, 0)) order by d) from generate_series(tiplus.jour(now()) - 59, tiplus.jour(now()), interval '1 day') d
      left join (select tiplus.jour(retrait) jr, count(*) k, sum(total) t from tiplus.commandes where boutique = s.boutique and etat < 4 and retrait > now() - interval '61 days' group by 1) c on c.jr = d::date left join tiplus.passages pa on pa.boutique = s.boutique and pa.jour = d::date),
    'top7', tiplus.meilleurs(s.boutique, 7), 'top', tiplus.meilleurs(s.boutique, 30),
    'h', coalesce((select jsonb_agg(jsonb_build_array(h, k) order by h) from (select extract(hour from retrait at time zone 'Europe/Paris')::int h, count(*)::int k from tiplus.commandes where boutique = s.boutique and etat < 4 and retrait between now() - interval '30 days' and now() + interval '1 day' group by 1) z), '[]'::jsonb),
    'cl', (select jsonb_build_array(count(*), count(*) filter (where k > 1)) from (select count(*) k from tiplus.commandes where boutique = s.boutique and etat < 4 and appareil is not null and retrait between now() - interval '30 days' and now() + interval '1 day' group by appareil) z),
    'cartes', (select count(*) from tiplus.cartes where boutique = s.boutique and total > 0), 'suivent', (select count(*) from tiplus.abonnes where boutique = s.boutique and genre = 'fournee')) $$;

-- ---------- fidélité : le code affiché en caisse est signé, il change toutes les 30 secondes ----------
create function tiplus.carte_json(c tiplus.cartes) returns jsonb language sql stable set search_path = '' as $$ select jsonb_build_object('n', coalesce(c.n, 0), 'total', coalesce(c.total, 0), 'gagnes', coalesce(c.gagnes, 0), 'utilises', coalesce(c.utilises, 0)) $$;
create function tiplus.f_carte(p jsonb) returns jsonb language plpgsql stable set search_path = '' as $$
declare b tiplus.boutiques := tiplus.trouve(p->>'slug'); c tiplus.cartes; begin if b.id is null then return tiplus.err('inconnue'); end if;
  select * into c from tiplus.cartes where boutique = b.id and h = tiplus.empreinte(p->>'carte'); return tiplus.carte_json(c); end $$;
create function tiplus.f_tampon(p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
declare b tiplus.boutiques := tiplus.trouve(p->>'slug'); w bigint; f text := split_part(coalesce(p->>'code',''), '.', 1); g text := split_part(coalesce(p->>'code',''), '.', 2); c tiplus.cartes; nw bigint := floor(extract(epoch from now()) / 30); m int; begin
  if b.id is null or coalesce((b.fiche->'mods'->>'fidelite')::int, 1) = 0 then return tiplus.err('inconnue'); end if; if length(coalesce(p->>'carte','')) < 24 then return tiplus.err('valeur'); end if;
  if tiplus.frein('tam', tiplus.ip() || b.id::text, 60, 3600) then return tiplus.err('trop'); end if;
  if f !~ '^[0-9]{6,12}$' then return tiplus.err('code'); end if; w := f::bigint; if g <> left(encode(extensions.hmac(f, b.secret, 'sha256'), 'hex'), 16) then return tiplus.err('code'); end if; if abs(nw - w) > 2 then return tiplus.err('vieux'); end if;
  insert into tiplus.cartes (boutique, h) values (b.id, tiplus.empreinte(p->>'carte')) on conflict (boutique, h) do nothing; select * into c from tiplus.cartes where boutique = b.id and h = tiplus.empreinte(p->>'carte') for update;
  if c.fenetre >= w or c.dernier > now() - interval '30 minutes' then return tiplus.err('deja') || tiplus.carte_json(c); end if;
  m := coalesce((b.fiche->'loy'->>'n')::int, 8);
  update tiplus.cartes set n = case when n + 1 >= m then 0 else n + 1 end, gagnes = gagnes + case when n + 1 >= m then 1 else 0 end, total = total + 1, dernier = now(), fenetre = w where id = c.id returning * into c;
  insert into tiplus.passages as x values (b.id, tiplus.jour(now()), 1) on conflict (boutique, jour) do update set n = x.n + 1; return tiplus.carte_json(c) || jsonb_build_object('plein', c.n = 0); end $$;
create function tiplus.f_lot(p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
declare b tiplus.boutiques := tiplus.trouve(p->>'slug'); c tiplus.cartes; begin
  update tiplus.cartes set utilises = utilises + 1 where boutique = b.id and h = tiplus.empreinte(p->>'carte') and utilises < gagnes returning * into c; if c.id is null then return tiplus.err('deja'); end if; return tiplus.carte_json(c); end $$;

-- « Effacer mes données » : le téléphone rend ses jetons, la base oublie la personne (une commande encore attendue reste, le temps du retrait)
create function tiplus.f_oublier(p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$ begin
  if tiplus.frein('oub', tiplus.ip(), 30, 3600) then return tiplus.err('trop'); end if;
  if jsonb_typeof(p->'l') = 'array' and jsonb_array_length(p->'l') <= 200 then
    update tiplus.commandes set qui = '', tel = '', note = '', appareil = null where jeton in (select tiplus.empreinte(e) from jsonb_array_elements_text(p->'l') e) and (etat > 2 or retrait < now() - interval '2 hours');
    delete from tiplus.abonnes a using tiplus.commandes c where a.commande = c.id and c.jeton in (select tiplus.empreinte(e) from jsonb_array_elements_text(p->'l') e); end if;
  if jsonb_typeof(p->'cartes') = 'array' and jsonb_array_length(p->'cartes') <= 40 then delete from tiplus.cartes where h in (select tiplus.empreinte(e) from jsonb_array_elements_text(p->'cartes') e); end if;
  return '{"ok":true}'; end $$;

-- ---------- notifications ----------
-- une notification ne part que vers les services d’Apple, Google, Mozilla et Microsoft : personne ne peut faire écrire Tiplus ailleurs
create function tiplus.poste(e text) returns boolean language sql stable set search_path = '' as $$
  select e ~ '^https://(([a-z0-9-]+\.)?push\.apple\.com|fcm\.googleapis\.com|[a-z0-9-]+\.google\.com/fcm|([a-z0-9-]+\.)?push\.services\.mozilla\.com|([a-z0-9-]+\.)+notify\.windows\.com)/'
    or exists (select 1 from tiplus.reglages r where r.k = 'push_essai' and starts_with(e, r.v)) $$;
create function tiplus.f_prevenir(p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
declare g text := p->>'genre'; s tiplus.sessions; b uuid; c uuid; e text := p->'sub'->>'endpoint'; begin
  if g not in ('comptoir','commande','fournee') or not coalesce(tiplus.poste(e), false) or length(e) > 700 then return tiplus.err('valeur'); end if; if tiplus.frein('abo', tiplus.ip(), 120, 3600) then return tiplus.err('trop'); end if;
  if g = 'comptoir' then s := tiplus.session(p->>'jeton'); b := s.boutique; elsif g = 'commande' then select boutique, id into b, c from tiplus.commandes where jeton = tiplus.empreinte(p->>'jeton'); else b := (tiplus.trouve(p->>'slug')).id; end if; if b is null then return tiplus.err('inconnue'); end if;
  if coalesce(p->>'oui','1') in ('0','false') then delete from tiplus.abonnes where endpoint = e and genre = g and boutique = b; return '{"ok":true}'; end if;
  if length(coalesce(p->'sub'->>'p256dh','')) not between 80 and 100 or length(coalesce(p->'sub'->>'auth','')) not between 16 and 32 then return tiplus.err('valeur'); end if;
  delete from tiplus.abonnes where endpoint = e and genre = g and boutique = b and commande is not distinct from c;
  insert into tiplus.abonnes (boutique, genre, session, commande, endpoint, p256dh, auth) values (b, g, s.id, c, e, p->'sub'->>'p256dh', p->'sub'->>'auth'); return '{"ok":true}'; end $$;
create function tiplus.f_essai(s tiplus.sessions, p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$ begin
  if tiplus.frein('ess', s.id::text, 10, 3600) then return tiplus.err('trop'); end if; return jsonb_build_object('n', tiplus.pousser('comptoir', s.boutique, null, '{"t":"Tout fonctionne","b":"Vos prochaines commandes sonneront ici.","u":"?p=comptoir","tag":"essai"}')); end $$;

-- ---------- messages : un client écrit à la boutique, ou quelqu’un écrit à Tiplus ----------
create function tiplus.f_contact(p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
declare j text := p->>'sujet'; e text := lower(btrim(coalesce(p->>'email',''))); t text := btrim(replace(coalesce(p->>'texte',''), E'\r', '')); b tiplus.boutiques; m tiplus.messages; x record; begin
  if coalesce(p->>'site','') <> '' then return '{"ok":true}'; end if; -- champ invisible, rempli par les robots seulement
  if j is null or j not in ('cmd','shop','app','bug','idee','don','pro') or e !~ '^[^[:space:]@<>"'']+@[^[:space:]@<>"'']+[.][^[:space:]@<>"'']{2,}$' or length(e) > 120 or length(t) not between 5 and 1500 then return tiplus.err('valeur'); end if;
  if tiplus.frein('ctc', tiplus.ip(), 5, 600) then return tiplus.err('trop'); end if;
  if j in ('cmd','shop') and coalesce(p->>'slug','') <> '' then b := tiplus.trouve(p->>'slug'); if b.id is null then return tiplus.err('inconnue'); end if; end if;
  insert into tiplus.messages (boutique, sujet, nom, email, texte, infos) values (b.id, j, tiplus.txt(p->>'nom', 60), e, t, tiplus.txt(p->>'infos', 200)) returning * into m;
  for x in select q.id, q.canal from tiplus.boutiques q join tiplus.comptes c on c.id = q.compte where q.id = b.id or b.id is null and c.fondateur loop
    perform tiplus.signal('p-' || x.canal, '{"msg":1}'); perform tiplus.pousser('comptoir', x.id, null, jsonb_build_object('t', 'Nouveau message' || case when m.nom <> '' then ' · ' || m.nom else '' end, 'b', left(regexp_replace(m.texte, '\s+', ' ', 'g'), 110), 'u', '?p=comptoir', 'tag', 'message'));
  end loop;
  return jsonb_build_object('ok', true, 'ref', upper(left(m.id::text, 6))); end $$;
create function tiplus.f_messages(s tiplus.sessions, p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$ begin
  if s.role <> 'patron' then return tiplus.err('droit'); end if;
  if p ? 'lu' then update tiplus.messages set lu = true where id = (p->>'lu')::uuid and id in (select id from tiplus.boite(s)); end if;
  if p ? 'ote' then delete from tiplus.messages where id = (p->>'ote')::uuid and id in (select id from tiplus.boite(s)); end if;
  return jsonb_build_object('n', tiplus.non_lus(s), 'l', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'j', m.sujet, 'n', m.nom, 'e', m.email, 'x', m.texte, 'i', m.infos, 'lu', m.lu, 't', tiplus.sec(m.cree), 'tp', m.boutique is null) order by m.cree desc) from (select * from tiplus.boite(s) order by cree desc limit 100) m), '[]'::jsonb)); end $$;

-- ---------- appareils, mot de passe, invitations, fermeture du compte ----------
create function tiplus.f_appareils(s tiplus.sessions, p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$ begin
  if s.role <> 'patron' then return tiplus.err('droit'); end if; if p ? 'ote' then delete from tiplus.sessions where boutique = s.boutique and id = (p->>'ote')::uuid and id <> s.id; end if;
  return jsonb_build_object('l', (select jsonb_agg(jsonb_build_object('id', x.id, 'a', x.appareil, 'role', x.role, 'vu', tiplus.sec(x.vu), 'moi', x.id = s.id, 'sonne', exists (select 1 from tiplus.abonnes a where a.session = x.id)) order by x.id = s.id desc, x.vu desc) from tiplus.sessions x where x.boutique = s.boutique)); end $$;
create function tiplus.f_jumeler(s tiplus.sessions, p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
declare c text := tiplus.code(8); r text := case when p->>'role' = 'patron' then 'patron' else 'equipe' end; begin
  if s.role <> 'patron' then return tiplus.err('droit'); end if; if tiplus.frein('jum', s.boutique::text, 40, 3600) then return tiplus.err('trop'); end if; delete from tiplus.jumelages where expire < now();
  insert into tiplus.jumelages values (tiplus.empreinte(c), s.boutique, case when r = 'patron' then s.compte end, r, now() + make_interval(mins => case when p->>'duree' = 'jour' then 1440 else 10 end)); return jsonb_build_object('code', c); end $$;
create function tiplus.f_mdp(s tiplus.sessions, p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
declare c tiplus.comptes; e text := lower(btrim(coalesce(p->>'email',''))); begin
  if s.role <> 'patron' then return tiplus.err('droit'); end if; if tiplus.frein('chg', s.compte::text, 8, 900) then return tiplus.err('trop'); end if; select * into c from tiplus.comptes where id = s.compte;
  if extensions.crypt(left(coalesce(p->>'cle',''), 64), c.mdp) <> c.mdp then return tiplus.err('identifiants'); end if; if length(coalesce(p->>'neuve','')) not between 40 and 64 then return tiplus.err('cle'); end if;
  if e <> '' and e <> c.email then if e !~ '^[^\s@<>"'']+@[^\s@<>"'']+\.[^\s@<>"'']{2,}$' or length(e) > 120 then return tiplus.err('email'); end if; if exists (select 1 from tiplus.comptes where email = e) then return tiplus.err('existe'); end if; update tiplus.comptes set email = e where id = c.id; end if;
  update tiplus.comptes set mdp = extensions.crypt(p->>'neuve', extensions.gen_salt('bf', 10)) where id = c.id; delete from tiplus.sessions where compte = c.id and id <> s.id; return '{"ok":true}'; end $$;
create function tiplus.f_inviter(s tiplus.sessions, p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
declare c text := tiplus.code(10); begin
  if s.role <> 'patron' or not coalesce((select fondateur from tiplus.comptes where id = s.compte), false) then return tiplus.err('droit'); end if; insert into tiplus.invitations (h, mot, par) values (tiplus.empreinte(c), tiplus.txt(p->>'mot', 40), s.compte); return jsonb_build_object('code', c); end $$;
create function tiplus.f_sortir(s tiplus.sessions, p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$ begin delete from tiplus.sessions where id = s.id; return '{"ok":true}'; end $$;
create function tiplus.f_supprimer(s tiplus.sessions, p jsonb) returns jsonb language plpgsql volatile set search_path = '' as $$
declare c tiplus.comptes; begin
  if s.role <> 'patron' then return tiplus.err('droit'); end if; if tiplus.frein('sup', s.compte::text, 5, 900) then return tiplus.err('trop'); end if; select * into c from tiplus.comptes where id = s.compte;
  if extensions.crypt(left(coalesce(p->>'cle',''), 64), c.mdp) <> c.mdp then return tiplus.err('identifiants'); end if;
  insert into tiplus.a_effacer select d.nom from tiplus.depots d join tiplus.boutiques b on b.id = d.boutique where b.compte = c.id on conflict do nothing; delete from tiplus.comptes where id = c.id; return '{"ok":true}'; end $$;
create function tiplus.f_export(s tiplus.sessions, p jsonb) returns jsonb language sql stable set search_path = '' as $$
  select case when s.role <> 'patron' then tiplus.err('droit') else jsonb_build_object('boutique', tiplus.vitrine(b, true), 'commandes', coalesce((select jsonb_agg(tiplus.commande_json(c) order by c.cree) from tiplus.commandes c where c.boutique = b.id), '[]'::jsonb), 'messages', coalesce((select jsonb_agg(jsonb_build_object('sujet', m.sujet, 'nom', m.nom, 'email', m.email, 'texte', m.texte, 'date', m.cree) order by m.cree) from tiplus.messages m where m.boutique = b.id), '[]'::jsonb)) end from tiplus.boutiques b where b.id = s.boutique $$;

-- ---------- ménage : on ne garde pas les noms ni les téléphones au-delà de 30 jours ----------
create function tiplus.menage(b uuid) returns void language plpgsql volatile set search_path = '' as $$ begin
  update tiplus.boutiques set menage = current_date where id = b;
  update tiplus.commandes set qui = '', tel = '', note = '', appareil = null where boutique = b and retrait < now() - interval '30 days' and qui <> '';
  delete from tiplus.abonnes a using tiplus.commandes c where a.commande = c.id and c.boutique = b and c.retrait < now() - interval '2 days';
  with o as (delete from tiplus.stories where boutique = b and at < now() - interval '3 days' returning g, sv) insert into tiplus.a_effacer select z from o, unnest(array[o.g, o.sv]) z where z is not null on conflict do nothing;
  insert into tiplus.a_effacer select d.nom from tiplus.depots d where d.boutique = b and d.expire < now() - interval '1 day' and not exists (select 1 from tiplus.produits p where p.boutique = b and d.nom in (p.g, p.s)) and not exists (select 1 from tiplus.stories s where s.boutique = b and d.nom in (s.g, s.sv)) and not exists (select 1 from tiplus.boutiques q where q.id = b and d.nom in (q.fiche->>'photo', q.fiche->>'photos', q.fiche->>'icone')) on conflict do nothing;
  delete from tiplus.depots d using tiplus.a_effacer a where d.nom = a.nom and d.boutique = b; delete from tiplus.envois where cree < now() - interval '1 day'; delete from tiplus.messages where cree < now() - interval '12 months'; end $$;

-- ---------- la porte d’entrée ----------
create function public.tiplus(f text, p jsonb default '{}') returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare s tiplus.sessions; begin
  p := coalesce(p, '{}'); if pg_column_size(p) > 60000 then return tiplus.err('valeur'); end if;
  case f
    when 'boutique' then return tiplus.f_boutique(p); when 'commander' then return tiplus.f_commander(p); when 'suivre' then return tiplus.f_suivre(p); when 'annuler' then return tiplus.f_annuler(p); when 'arrive' then return tiplus.f_arrive(p);
    when 'carte' then return tiplus.f_carte(p); when 'tampon' then return tiplus.f_tampon(p); when 'lot' then return tiplus.f_lot(p); when 'oublier' then return tiplus.f_oublier(p); when 'prevenir' then return tiplus.f_prevenir(p); when 'contact' then return tiplus.f_contact(p);
    when 'invitation' then return tiplus.f_invitation(p); when 'inscrire' then return tiplus.f_inscrire(p); when 'entrer' then return tiplus.f_entrer(p); when 'secours' then return tiplus.f_secours(p); when 'lier' then return tiplus.f_lier(p);
    when 'config' then return jsonb_build_object('vapid', (select v from tiplus.reglages where k = 'vapid_pub'), 'h', tiplus.sec(now()));
    else null; end case;
  s := tiplus.session(p->>'jeton'); if s.id is null then return tiplus.err('session'); end if;
  case f
    when 'moi' then return tiplus.moi(s); when 'comptoir' then return tiplus.f_comptoir(s, p); when 'etat' then return tiplus.f_etat(s, p); when 'pause' then return tiplus.f_pause(s, p); when 'fiche' then return tiplus.f_fiche(s, p);
    when 'produits' then return tiplus.f_produits(s, p); when 'photo' then return tiplus.f_photo(s, p); when 'four' then return tiplus.f_four(s, p); when 'panier' then return tiplus.f_panier(s, p); when 'story' then return tiplus.f_story(s, p);
    when 'chiffres' then return tiplus.f_chiffres(s, p); when 'essai' then return tiplus.f_essai(s, p); when 'appareils' then return tiplus.f_appareils(s, p); when 'jumeler' then return tiplus.f_jumeler(s, p); when 'mdp' then return tiplus.f_mdp(s, p);
    when 'inviter' then return tiplus.f_inviter(s, p); when 'sortir' then return tiplus.f_sortir(s, p); when 'supprimer' then return tiplus.f_supprimer(s, p); when 'export' then return tiplus.f_export(s, p); when 'messages' then return tiplus.f_messages(s, p);
    else return tiplus.err('fonction'); end case; end $$;

-- réservé au serveur : ce qu’il faut pour envoyer une notification, puis le ménage des adresses mortes et des photos retirées
create function public.tiplus_srv(f text, p jsonb default '{}') returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare e tiplus.envois; r jsonb; begin
  if f = 'cles' then if p ? 'pub' then insert into tiplus.reglages values ('vapid_pub', p->>'pub'), ('vapid_jwk', p->>'jwk') on conflict (k) do nothing; end if; return jsonb_build_object('pub', (select v from tiplus.reglages where k = 'vapid_pub'), 'jwk', (select v from tiplus.reglages where k = 'vapid_jwk'), 'sujet', coalesce((select v from tiplus.reglages where k = 'sujet'), 'https://tiplus-demo.vercel.app')); end if;
  if f = 'envoi' then delete from tiplus.envois where id = (p->>'id')::uuid returning * into e; if e.id is null then return '{"l":[]}'; end if;
    select coalesce(jsonb_agg(jsonb_build_object('e', a.endpoint, 'k', a.p256dh, 'a', a.auth)), '[]') into r from (select distinct on (endpoint) * from tiplus.abonnes a where a.boutique = e.boutique and a.genre = e.genre and (e.genre <> 'commande' or a.commande = e.commande) limit 2000) a; return jsonb_build_object('l', r, 'charge', e.charge, 'genre', e.genre); end if;
  if f = 'morts' then delete from tiplus.abonnes where endpoint in (select jsonb_array_elements_text(p->'l')); return '{"ok":true}'; end if;
  if f = 'ordures' then return jsonb_build_object('l', coalesce((select jsonb_agg(nom) from (select nom from tiplus.a_effacer order by depuis limit 100) z), '[]'::jsonb)); end if;
  if f = 'jetees' then delete from tiplus.a_effacer where nom in (select jsonb_array_elements_text(p->'l')); return '{"ok":true}'; end if;
  if f = 'depot' then return jsonb_build_object('ok', public.tiplus_depot(p->>'n')); end if; return tiplus.err('fonction'); end $$;

-- ---------- droits : tout est fermé, sauf la porte ----------
do $$ declare r record; begin for r in select p.oid::regprocedure f from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'tiplus' loop execute format('revoke all on function %s from public', r.f); end loop; end $$;
revoke all on function public.tiplus(text, jsonb), public.tiplus_srv(text, jsonb), public.tiplus_depot(text) from public;
do $$ begin
  revoke all on function public.tiplus_srv(text, jsonb) from anon, authenticated; grant execute on function public.tiplus(text, jsonb), public.tiplus_depot(text) to anon, authenticated, service_role; grant execute on function public.tiplus_srv(text, jsonb) to service_role;
exception when undefined_object then raise notice 'rôles Supabase absents'; end $$;
