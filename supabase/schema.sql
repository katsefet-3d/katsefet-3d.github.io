-- קצפת: שרת ההזמנות. מריצים את כל הקובץ פעם אחת ב־SQL Editor של פרויקט Supabase חדש.
-- אפשר להריץ שוב בכל עת, ההזמנות והקוד נשמרים.
--
-- אחרי ההרצה, שני צעדים:
-- 1. קודי כניסה לסניפים. מריצים בחלון ריק ב־SQL Editor:
--      select * from katsefet.new_branch_codes();
--    מתקבלת טבלה עם קוד אקראי של 5 ספרות לכל סניף שעוד אין לו קוד. היא מוצגת פעם אחת בלבד, כי בשרת נשמר רק גיבוב.
--    מעתיקים אותה למקום שמור, ונותנים לכל סניף רק את הקוד שלו.
--    להחלפת קוד של סניף אחד, עם קוד אחר של 5 ספרות (הקוד החדש מנתק את מי שמחובר, ואחר כך מוחקים את השורה):
--      select katsefet.set_branch_code('benyehuda', 'PUT-CODE-HERE');
--    סניף בלי קוד לא מחובר. סניף חדש מתחיל סגור להזמנות, עד שלוחצים בו "פתוח" בלוח "עומס וזמנים".
-- 2. בקובץ live.js, בשורות הראשונות: ב־url את כתובת הפרויקט (Project URL),
--    וב־key את המפתח הציבורי (Publishable key). לעולם לא מפתח סודי (secret או service_role).

begin;

create extension if not exists pgcrypto with schema extensions;

-- Everything lives in a schema the API does not expose. Only the kz_ functions below, in public, can be called.
create schema if not exists katsefet;

create table if not exists katsefet.settings(
  one boolean primary key default true check (one),
  secret bytea not null
);
create table if not exists katsefet.branches(
  id text primary key check (id ~ '^[a-z0-9-]{2,40}$'),
  name text not null,
  code_hash text,
  state text not null default 'open' check (state in ('open','busy','closed')),
  base_minutes int not null default 15 check (base_minutes between 1 and 120),
  extra_minutes int not null default 0 check (extra_minutes between 0 and 120),
  per_order_minutes int not null default 2 check (per_order_minutes between 0 and 20),
  topic uuid not null default gen_random_uuid(),
  rev bigint not null default 0
);
create table if not exists katsefet.orders(
  id uuid primary key default gen_random_uuid(),
  branch_id text not null references katsefet.branches(id),
  day date not null,
  number int not null,
  name text,          -- name, phone and notes are erased after 30 days
  phone text,
  items jsonb not null,
  note text not null default '',
  total int not null check (total >= 5000),
  status text not null default 'new' check (status in ('new','prep','ready','done','cancelled')),
  extra_at_order int not null default 0,
  created_at timestamptz not null default now(),
  promised_at timestamptz not null,
  pickup_at timestamptz not null,
  started_at timestamptz,
  ready_at timestamptz,
  done_at timestamptz,
  token_hash bytea not null unique,
  request_hash bytea not null unique,
  topic uuid not null default gen_random_uuid(),
  unique (branch_id, day, number)
);
create index if not exists orders_recent on katsefet.orders(branch_id, created_at);
create index if not exists orders_phone on katsefet.orders(phone, created_at) where phone is not null;
create index if not exists orders_personal on katsefet.orders(created_at) where phone is not null;
create table if not exists katsefet.sessions(
  token_hash bytea primary key,
  branch_id text not null references katsefet.branches(id) on delete cascade,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null
);
-- What the limits count. No raw address is kept, only a keyed hash of it.
create table if not exists katsefet.hits(
  kind text not null,
  branch_id text not null,
  ip text,
  at timestamptz not null default now()
);
create index if not exists hits_branch on katsefet.hits(kind, branch_id, at);
create index if not exists hits_ip on katsefet.hits(kind, ip, at);

insert into katsefet.settings(secret) values (extensions.gen_random_bytes(32)) on conflict do nothing;
-- The ids are those of G.BRANCHES in index.html. A branch starts closed, until its staff opens it.
insert into katsefet.branches(id, name, state) values
  ('benyehuda', 'ירושלים, בן יהודה', 'open'),
  ('yafo', 'ירושלים, יפו', 'closed'),
  ('mahane', 'ירושלים, מחנה יהודה', 'closed'),
  ('malha', 'ירושלים, קניון מלחה', 'closed'),
  ('hadar', 'ירושלים, קניון הדר', 'closed'),
  ('yovel', 'ירושלים, קריית היובל', 'closed'),
  ('rova', 'ירושלים, הרובע היהודי', 'closed'),
  ('sarei', 'ירושלים, שרי ישראל', 'closed'),
  ('cinema', 'ירושלים, סינמה סיטי', 'closed'),
  ('ramot', 'ירושלים, קניון רמות', 'closed'),
  ('eshkol', 'ירושלים, רמת אשכול', 'closed'),
  ('rehavia', 'ירושלים, רחביה', 'closed'),
  ('pisgat', 'ירושלים, קניון פסגת זאב', 'closed'),
  ('shaul', 'ירושלים, גבעת שאול', 'closed'),
  ('kerem', 'ירושלים, בית הכרם', 'closed'),
  ('hevron', 'ירושלים, דרך חברון', 'closed'),
  ('shefa', 'ירושלים, קניון רב שפע', 'closed'),
  ('ofakim', 'אופקים', 'closed'),
  ('ashdod', 'אשדוד', 'closed'),
  ('efrat', 'אפרת', 'closed'),
  ('beitar', 'ביתר עלית', 'closed'),
  ('bneibrak', 'בני ברק', 'closed'),
  ('shaarhair', 'בית שמש, קניון שער העיר', 'closed'),
  ('kishon', 'בית שמש, נחל קישון', 'closed'),
  ('shmuel', 'גבעת שמואל', 'closed'),
  ('geva', 'גבע בנימין', 'closed'),
  ('nessziona', 'נס ציונה', 'closed'),
  ('gat', 'קריית גת', 'closed'),
  ('etzion', 'כפר עציון', 'closed'),
  ('mevaseret', 'מבשרת ציון', 'closed'),
  ('modiin', 'מודיעין', 'closed'),
  ('adumim', 'מעלה אדומים', 'closed'),
  ('magic', 'מישור אדומים, מג׳יק קאס', 'closed'),
  ('dcity', 'מישור אדומים, DCITY', 'closed'),
  ('rehovot', 'רחובות', 'closed')
on conflict (id) do update set name = excluded.name;

alter table katsefet.settings enable row level security;
alter table katsefet.branches enable row level security;
alter table katsefet.orders enable row level security;
alter table katsefet.sessions enable row level security;
alter table katsefet.hits enable row level security;

/* ---------- helpers, not reachable from the API ---------- */

create or replace function katsefet.err(p_code text, p_field text default null) returns jsonb
language sql immutable set search_path = '' as $$
  select jsonb_strip_nulls(jsonb_build_object('error', p_code, 'field', p_field)) $$;

create or replace function katsefet.ms(p timestamptz) returns bigint
language sql immutable set search_path = '' as $$ select floor(extract(epoch from p) * 1000)::bigint $$;

create or replace function katsefet.today() returns date
language sql stable set search_path = '' as $$ select (now() at time zone 'Asia/Jerusalem')::date $$;

create or replace function katsefet.hash(p text) returns bytea
language sql immutable set search_path = '' as $$ select sha256(convert_to(p, 'UTF8')) $$;

create or replace function katsefet.keyed(p text) returns text
language sql stable set search_path = '' as $$
  select encode(extensions.hmac(convert_to(p, 'UTF8'), (select secret from katsefet.settings), 'sha256'), 'hex') $$;

-- The caller's address, hashed. Supabase sets cf-connecting-ip itself, so a caller cannot choose it;
-- the second header is for a local server. An IPv6 customer owns a whole /64, so that is what is counted.
create or replace function katsefet.ip() returns text
language plpgsql stable set search_path = '' as $$
declare h jsonb; a text; n inet;
begin
  h := nullif(current_setting('request.headers', true), '')::jsonb;
  a := btrim(coalesce(h->>'cf-connecting-ip', split_part(h->>'x-forwarded-for', ',', 1)));
  if coalesce(a, '') = '' then return null; end if;
  n := a::inet;
  if family(n) = 6 then n := network(set_masklen(n, 64)); end if;
  return left(katsefet.keyed('ip:' || n::text), 32);
exception when others then return null;
end $$;

-- Plain one-line text: no control or direction characters, single spaces.
create or replace function katsefet.tidy_text(p text) returns text
language sql immutable set search_path = '' as $$
  select btrim(regexp_replace(regexp_replace(p,
    '[\u200B\u200E\u200F\u202A-\u202E\u2060-\u2069\uFEFF]', '', 'g'),
    '[\u0001-\u001F\u007F-\u00A0\u2028\u2029\s]+', ' ', 'g')) $$;

-- Israeli mobile, landline or 07x number as 0xxxxxxxxx, else null.
create or replace function katsefet.tidy_phone(p text) returns text
language plpgsql immutable set search_path = '' as $$
declare s text;
begin
  if p is null or length(p) > 30 or p !~ '^[\s0-9+().\u2010-\u2015\u200E\u200F\u202A-\u202E\u2066-\u2069-]+$' then return null; end if;
  s := regexp_replace(p, '[^0-9+]', '', 'g');
  s := regexp_replace(s, '^(\+|00)?9720?', '0');
  if s ~ '^0([57][0-9]{8}|[23489][0-9]{7})$' then return s; end if;
  return null;
end $$;

create or replace function katsefet.is_int(p jsonb, p_min int, p_max int) returns boolean
language plpgsql immutable set search_path = '' as $$
begin
  if p is null or jsonb_typeof(p) <> 'number' then return false; end if;
  return p::text ~ '^[0-9]{1,9}$' and p::text::int between p_min and p_max;
end $$;

-- A list of short texts, or null when it is not one. A missing list is empty.
create or replace function katsefet.tidy_list(p jsonb) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare e jsonb; s text; r jsonb := '[]';
begin
  if p is null or jsonb_typeof(p) = 'null' then return r; end if;
  if jsonb_typeof(p) <> 'array' or jsonb_array_length(p) > 30 then return null; end if;
  for e in select value from jsonb_array_elements(p) loop
    if jsonb_typeof(e) <> 'string' then return null; end if;
    s := katsefet.tidy_text(e #>> '{}');
    if length(s) not between 1 and 80 then return null; end if;
    r := r || to_jsonb(s);
  end loop;
  return r;
end $$;

-- The items with known fields only, or null when anything in them is wrong.
create or replace function katsefet.tidy_items(p jsonb) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare i jsonb; o jsonb; k text; s text; l jsonb; r jsonb := '[]';
begin
  if p is null or jsonb_typeof(p) <> 'array' or jsonb_array_length(p) not between 1 and 30 then return null; end if;
  for i in select value from jsonb_array_elements(p) loop
    if jsonb_typeof(i) <> 'object' then return null; end if;
    if not katsefet.is_int(i->'qty', 1, 50) or not katsefet.is_int(i->'price', 0, 200000) then return null; end if;
    o := jsonb_build_object('qty', i->'qty', 'price', i->'price');
    foreach k in array array['name','size','note'] loop
      if i->k is null or jsonb_typeof(i->k) = 'null' then
        if k = 'name' then return null; end if;
        continue;
      end if;
      if jsonb_typeof(i->k) <> 'string' then return null; end if;
      s := katsefet.tidy_text(i->>k);
      if length(s) > (case k when 'note' then 300 else 80 end) or (k = 'name' and s = '') then return null; end if;
      if s <> '' then o := o || jsonb_build_object(k, s); end if;
    end loop;
    foreach k in array array['flavors','toppings','extras'] loop
      l := katsefet.tidy_list(i->k);
      if l is null then return null; end if;
      o := o || jsonb_build_object(k, l);
    end loop;
    r := r || jsonb_build_array(o);
  end loop;
  return r;
end $$;

-- Orders still to be made. One that nobody closed stops counting after 6 hours.
create or replace function katsefet.waiting(p_branch text) returns int
language sql stable set search_path = '' as $$
  select count(*)::int from katsefet.orders
  where branch_id = p_branch and status in ('new','prep') and created_at > now() - interval '6 hours' $$;

create or replace function katsefet.estimate(b katsefet.branches, p_waiting int) returns int
language sql immutable set search_path = '' as $$
  select least(180, b.base_minutes + b.extra_minutes + b.per_order_minutes * p_waiting) $$;

-- A signal only: it says "read again" and carries no data.
create or replace function katsefet.signal(p_topic text) returns void
language plpgsql set search_path = '' as $$
begin
  perform realtime.send('{}'::jsonb, 'changed', p_topic, false);
exception when others then null; -- the pages also poll, an order never fails because of a signal
end $$;

create or replace function katsefet.changed(b katsefet.branches) returns void
language plpgsql set search_path = '' as $$
begin
  update katsefet.branches set rev = rev + 1 where id = b.id;
  perform katsefet.signal('kz-board-' || b.topic);
  perform katsefet.signal('kz-branch-' || b.id);
end $$;

-- Runs inside the frequent calls, so that no scheduled job is needed.
create or replace function katsefet.clean_up() returns void
language plpgsql set search_path = '' as $$
begin
  update katsefet.orders o set name = null, phone = null, note = '',
    items = (select coalesce(jsonb_agg(i - 'note' order by n), '[]') from jsonb_array_elements(o.items) with ordinality t(i, n))
  where id in (select id from katsefet.orders where phone is not null and created_at < now() - interval '30 days'
    order by created_at limit 200 for update skip locked);
  delete from katsefet.sessions where token_hash in
    (select token_hash from katsefet.sessions where expires_at < now() limit 200 for update skip locked);
end $$;

create or replace function katsefet.staff(p_token text) returns text
language sql stable set search_path = '' as $$
  select branch_id from katsefet.sessions where token_hash = katsefet.hash(p_token) and expires_at > now() $$;

create or replace function katsefet.order_json(o katsefet.orders) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object('number', o.number, 'status', o.status, 'createdAt', katsefet.ms(o.created_at),
    'promisedAt', katsefet.ms(o.promised_at), 'pickupAt', katsefet.ms(o.pickup_at),
    'delayMinutes', greatest(0, round(extract(epoch from o.pickup_at - o.promised_at) / 60))::int,
    'readyAt', katsefet.ms(o.ready_at), 'items', o.items, 'note', o.note, 'total', o.total,
    'branch', o.branch_id, 'name', coalesce(o.name, '')) $$;

/* ---------- for the owner, in the SQL editor only ---------- */

create or replace function katsefet.easy(c text) returns boolean
language sql immutable set search_path = '' as $$
  select c ~ '^(.)\1*$' or position(c in '01234567890123456789') > 0 or position(c in '98765432109876543210') > 0 $$;

create or replace function katsefet.set_branch_code(p_branch text, p_code text) returns text
language plpgsql set search_path = '' as $$
declare c text := btrim(coalesce(p_code, ''));
begin
  if upper(c) in ('PUT-CODE-HERE', 'CODE-HERE') then raise exception 'צריך לכתוב קוד אמיתי במקום PUT-CODE-HERE'; end if;
  if c !~ '^[0-9]{5}$' then raise exception 'הקוד צריך להיות בדיוק 5 ספרות'; end if;
  if katsefet.easy(c) then raise exception 'הקוד קל מדי לניחוש, צריך לבחור אחר'; end if;
  update katsefet.branches set code_hash = extensions.crypt(c, extensions.gen_salt('bf', 10)), rev = rev + 1 where id = p_branch;
  if not found then raise exception 'אין סניף כזה: %', p_branch; end if;
  delete from katsefet.sessions where branch_id = p_branch;
  delete from katsefet.hits where kind in ('login', 'known') and branch_id = p_branch;
  return 'הקוד נשמר';
end $$;

-- A random code for every branch that has none. Only the hashes are kept, so the answer is seen once.
create or replace function katsefet.new_branch_codes() returns table(branch text, code text)
language plpgsql set search_path = '' as $$
declare b record; used text[] := '{}';
begin
  for b in select id, name from katsefet.branches where code_hash is null order by name loop
    loop
      code := lpad((('x' || encode(extensions.gen_random_bytes(6), 'hex'))::bit(48)::bigint % 100000)::text, 5, '0');
      exit when not katsefet.easy(code) and code <> all (used);
    end loop;
    used := used || code;
    perform katsefet.set_branch_code(b.id, code);
    branch := b.name;
    return next;
  end loop;
end $$;

/* ---------- the API ---------- */

-- A branch without a code cannot see orders, so for customers it is not connected.
create or replace function public.kz_branch(p_branch text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare b katsefet.branches; w int;
begin
  perform katsefet.clean_up();
  select * into b from katsefet.branches where id = p_branch and code_hash is not null;
  if not found then return katsefet.err('notfound'); end if;
  w := katsefet.waiting(b.id);
  return jsonb_build_object('id', b.id, 'state', b.state, 'estimate', katsefet.estimate(b, w),
    'base', b.base_minutes, 'extra', b.extra_minutes, 'waiting', w, 'now', katsefet.ms(clock_timestamp()));
end $$;

create or replace function public.kz_send(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare b katsefet.branches; o katsefet.orders; v_name text; v_phone text; v_note text; v_items jsonb; v_total bigint;
  v_req text; v_token text; v_ip text; v_day date := katsefet.today(); v_num int; v_est int; v_at timestamptz;
begin
  if p is null or jsonb_typeof(p) <> 'object' then return katsefet.err('invalid'); end if;
  if octet_length(p::text) > 40000 then return katsefet.err('invalid', 'items'); end if;
  v_req := p->>'requestId';
  if jsonb_typeof(p->'requestId') is distinct from 'string' or v_req !~ '^[A-Za-z0-9-]{20,64}$' then return katsefet.err('invalid', 'requestId'); end if;
  if jsonb_typeof(p->'branch') is distinct from 'string' then return katsefet.err('invalid', 'branch'); end if;

  -- One order at a time in a branch: this lock keeps numbers, limits and repeated sends exact.
  select * into b from katsefet.branches where id = p->>'branch' and code_hash is not null for update;
  if not found then return katsefet.err('notfound'); end if;

  -- The token is made from the request id with the server's secret, so a repeated send gets the same one.
  v_token := katsefet.keyed('order:' || b.id || ':' || v_req);
  select * into o from katsefet.orders where request_hash = katsefet.hash(b.id || ':' || v_req);
  if not found then
    if b.state = 'closed' then return katsefet.err('closed'); end if;
    v_name := case when jsonb_typeof(p->'name') = 'string' then katsefet.tidy_text(p->>'name') end;
    if v_name is null or length(v_name) not between 2 and 40 then return katsefet.err('invalid', 'name'); end if;
    v_phone := case when jsonb_typeof(p->'phone') = 'string' then katsefet.tidy_phone(p->>'phone') end;
    if v_phone is null then return katsefet.err('invalid', 'phone'); end if;
    if coalesce(jsonb_typeof(p->'note'), 'null') not in ('string', 'null') then return katsefet.err('invalid', 'note'); end if;
    v_note := katsefet.tidy_text(coalesce(p->>'note', ''));
    if length(v_note) > 300 then return katsefet.err('invalid', 'note'); end if;
    v_items := katsefet.tidy_items(p->'items');
    if v_items is null then return katsefet.err('invalid', 'items'); end if;
    select sum((i->>'qty')::bigint * (i->>'price')::bigint) into v_total from jsonb_array_elements(v_items) i;
    if v_total not between 5000 and 2000000 then return katsefet.err('invalid', 'total'); end if;

    v_ip := katsefet.ip();
    if (select count(*) from katsefet.orders where phone = v_phone and created_at > now() - interval '1 hour') >= 5
      or (v_ip is not null and (select count(*) from katsefet.hits where kind = 'order' and ip = v_ip and at > now() - interval '10 minutes') >= 30)
      or (select count(*) from katsefet.hits where kind = 'order' and branch_id = b.id and at > now() - interval '10 minutes') >= 80
      then return katsefet.err('limit'); end if;
    delete from katsefet.hits where kind = 'order' and at < now() - interval '1 day';
    insert into katsefet.hits(kind, branch_id, ip) values ('order', b.id, v_ip);

    -- From 101 each day. After midnight, skip a number that is still on the board from the evening.
    select greatest(100, max(number)) + 1 into v_num from katsefet.orders where branch_id = b.id and day = v_day;
    while exists (select 1 from katsefet.orders where branch_id = b.id and day < v_day and number = v_num
      and status in ('new','prep','ready') and created_at > now() - interval '12 hours') loop v_num := v_num + 1; end loop;

    v_est := katsefet.estimate(b, katsefet.waiting(b.id));
    v_at := now() + make_interval(mins => v_est);
    insert into katsefet.orders(branch_id, day, number, name, phone, items, note, total, extra_at_order, promised_at, pickup_at, token_hash, request_hash)
    values (b.id, v_day, v_num, v_name, v_phone, v_items, v_note, v_total, b.extra_minutes, v_at, v_at, katsefet.hash(v_token), katsefet.hash(b.id || ':' || v_req))
    returning * into o;
    perform katsefet.changed(b);
    perform katsefet.clean_up();
  end if;
  return jsonb_build_object('token', v_token, 'number', o.number, 'pickupAt', katsefet.ms(o.pickup_at),
    'promisedAt', katsefet.ms(o.promised_at), 'status', o.status, 'total', o.total, 'now', katsefet.ms(clock_timestamp()));
end $$;

create or replace function public.kz_order(p_token text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare o katsefet.orders;
begin
  select * into o from katsefet.orders where token_hash = katsefet.hash(p_token);
  if not found then return katsefet.err('notfound'); end if;
  return katsefet.order_json(o) || jsonb_build_object('topic', 'kz-order-' || o.topic, 'now', katsefet.ms(clock_timestamp()));
end $$;

create or replace function public.kz_login(p_branch text, p_code text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare b katsefet.branches; v_ip text := katsefet.ip(); v_known boolean; v_token text; v_end timestamptz := now() + interval '16 hours';
begin
  perform katsefet.clean_up();
  delete from katsefet.hits where kind = 'login' and at < now() - interval '1 day';
  delete from katsefet.hits where kind = 'known' and at < now() - interval '60 days';
  select * into b from katsefet.branches where id = p_branch and code_hash is not null;
  if not found then return katsefet.err('auth'); end if;

  -- The codes are short, so wrong ones are limited: 8 from one address and 30 for the branch in 10 minutes,
  -- 30 and 150 in a day. An address that logged in here
  -- lately is not held by the branch limit, so strangers cannot lock the shop out. A refused try is not
  -- counted, so a block always ends. One try at a time, so that parallel tries cannot pass the limit.
  v_known := v_ip is not null and exists (select 1 from katsefet.hits where kind = 'known' and branch_id = b.id and ip = v_ip);
  if not pg_try_advisory_xact_lock(hashtextextended('kz-login:' || b.id || ':' || case when v_known then v_ip else '' end, 0))
    then return katsefet.err('limit'); end if;
  if (v_ip is not null and (select count(*) from katsefet.hits where kind = 'login' and ip = v_ip and at > now() - interval '10 minutes') >= 8)
    or (v_ip is not null and (select count(*) from katsefet.hits where kind = 'login' and ip = v_ip and at > now() - interval '1 day') >= 30)
    or (not v_known and (select count(*) from katsefet.hits where kind = 'login' and branch_id = b.id and at > now() - interval '10 minutes') >= 30)
    or (not v_known and (select count(*) from katsefet.hits where kind = 'login' and branch_id = b.id and at > now() - interval '1 day') >= 150)
    then return katsefet.err('limit'); end if;

  if p_code is null or octet_length(btrim(p_code)) > 72 or extensions.crypt(btrim(p_code), b.code_hash) <> b.code_hash then
    insert into katsefet.hits(kind, branch_id, ip) values ('login', b.id, v_ip);
    return katsefet.err('auth');
  end if;
  if v_ip is not null then
    delete from katsefet.hits where kind = 'known' and branch_id = b.id and ip = v_ip;
    insert into katsefet.hits(kind, branch_id, ip) values ('known', b.id, v_ip);
  end if;
  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  insert into katsefet.sessions(token_hash, branch_id, expires_at) values (katsefet.hash(v_token), b.id, v_end);
  return jsonb_build_object('token', v_token, 'branch', b.id, 'expiresAt', katsefet.ms(v_end), 'now', katsefet.ms(clock_timestamp()));
end $$;

create or replace function public.kz_logout(p_token text) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  delete from katsefet.sessions where token_hash = katsefet.hash(p_token);
  return '{}'::jsonb;
end $$;

-- Today's orders, and open ones of the last hours when the day has just changed.
-- With p_rev of the last answer, an unchanged board is answered in a few bytes.
create or replace function public.kz_board(p_token text, p_rev text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare b katsefet.branches; v_rev text; v_day date := katsefet.today(); v_orders jsonb;
begin
  select * into b from katsefet.branches where id = katsefet.staff(p_token);
  if not found then return katsefet.err('auth'); end if;
  perform katsefet.clean_up();
  v_rev := b.rev || '-' || to_char(now() at time zone 'Asia/Jerusalem', 'YYYYMMDDHH24');
  if v_rev = p_rev then return jsonb_build_object('same', true, 'now', katsefet.ms(clock_timestamp())); end if;
  select coalesce(jsonb_agg(jsonb_build_object('key', o.id, 'id', o.number, 'name', coalesce(o.name, ''), 'phone', coalesce(o.phone, ''),
    'at', katsefet.ms(o.created_at), 'promised', katsefet.ms(o.promised_at), 'pickup', katsefet.ms(o.pickup_at),
    'delayMinutes', greatest(0, round(extract(epoch from o.pickup_at - o.promised_at) / 60))::int,
    'status', o.status, 'startedAt', katsefet.ms(o.started_at), 'readyAt', katsefet.ms(o.ready_at), 'doneAt', katsefet.ms(o.done_at),
    'items', o.items, 'note', o.note, 'total', o.total, 'today', o.day = v_day) order by o.created_at, o.number), '[]') into v_orders
  from katsefet.orders o where o.branch_id = b.id and (o.day = v_day
    or (o.status in ('new','prep','ready') and o.created_at > now() - interval '6 hours'));
  return jsonb_build_object('branch', jsonb_build_object('id', b.id, 'name', b.name, 'state', b.state, 'base', b.base_minutes, 'extra', b.extra_minutes,
      'perOrder', b.per_order_minutes, 'estimate', katsefet.estimate(b, katsefet.waiting(b.id))),
    'orders', v_orders, 'topic', 'kz-board-' || b.topic, 'rev', v_rev, 'now', katsefet.ms(clock_timestamp()));
end $$;

create or replace function public.kz_status(p_token text, p_key text, p_status text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare b katsefet.branches; o katsefet.orders; v_flow constant text[] := array['new','prep','ready','done']; f int; t int;
begin
  select * into b from katsefet.branches where id = katsefet.staff(p_token) for update;
  if not found then return katsefet.err('auth'); end if;
  if p_status is null or p_status <> all (v_flow || 'cancelled'::text) then return katsefet.err('invalid', 'status'); end if;
  if p_key is null or p_key !~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then return katsefet.err('notfound'); end if;
  select * into o from katsefet.orders where id = p_key::uuid and branch_id = b.id
    and (day = katsefet.today() or created_at > now() - interval '12 hours') for update;
  if not found then return katsefet.err('notfound'); end if;

  if p_status <> o.status then
    t := array_position(v_flow, p_status);
    if o.status = 'cancelled' then -- back to where it was cancelled
      if p_status <> (case when o.ready_at is not null then 'ready' when o.started_at is not null then 'prep' else 'new' end)
        then return katsefet.err('invalid', 'status'); end if;
    elsif p_status = 'cancelled' then
      if o.status = 'done' then return katsefet.err('invalid', 'status'); end if;
    else
      f := array_position(v_flow, o.status);
      if t < f - 1 then return katsefet.err('invalid', 'status'); end if;
    end if;
    update katsefet.orders set status = p_status,
      started_at = case when p_status = 'cancelled' then started_at when t < 2 then null when t = 2 then coalesce(started_at, now()) else started_at end,
      ready_at = case when p_status = 'cancelled' then ready_at when t < 3 then null when t = 3 then coalesce(ready_at, now()) else ready_at end,
      done_at = case when p_status in ('done', 'cancelled') then now() end,
      pickup_at = case when p_status in ('new', 'prep') then promised_at + make_interval(mins => greatest(0, b.extra_minutes - extra_at_order)) else pickup_at end
    where id = o.id returning * into o;
    perform katsefet.changed(b);
    perform katsefet.signal('kz-order-' || o.topic);
  end if;
  return jsonb_build_object('key', o.id, 'status', o.status, 'now', katsefet.ms(clock_timestamp()));
end $$;

-- 'open' alone clears the extra minutes, and extra minutes on an open branch make it busy.
create or replace function public.kz_set(p_token text, p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare b katsefet.branches; n katsefet.branches; k text; v_topic uuid;
begin
  select * into b from katsefet.branches where id = katsefet.staff(p_token) for update;
  if not found then return katsefet.err('auth'); end if;
  if p is null or jsonb_typeof(p) <> 'object' then return katsefet.err('invalid'); end if;
  n := b;
  foreach k in array array['state','extra','base','perOrder'] loop
    if p->k is null or jsonb_typeof(p->k) = 'null' then continue; end if;
    if k = 'state' then
      if jsonb_typeof(p->k) <> 'string' or p->>k not in ('open','busy','closed') then return katsefet.err('invalid', k); end if;
      n.state := p->>k;
      if n.state = 'open' then n.extra_minutes := 0; end if;
    elsif k = 'extra' then
      if not katsefet.is_int(p->k, 0, 120) then return katsefet.err('invalid', k); end if;
      n.extra_minutes := (p->>k)::int;
      if n.extra_minutes > 0 and n.state = 'open' then n.state := 'busy'; end if;
    elsif k = 'base' then
      if not katsefet.is_int(p->k, 1, 120) then return katsefet.err('invalid', k); end if;
      n.base_minutes := (p->>k)::int;
    else
      if not katsefet.is_int(p->k, 0, 20) then return katsefet.err('invalid', k); end if;
      n.per_order_minutes := (p->>k)::int;
    end if;
  end loop;
  if n is distinct from b then
    update katsefet.branches set state = n.state, extra_minutes = n.extra_minutes, base_minutes = n.base_minutes, per_order_minutes = n.per_order_minutes where id = b.id;
    -- Each open order is late by the minutes added since it was placed, and never earlier than promised.
    for v_topic in update katsefet.orders o set pickup_at = o.promised_at + make_interval(mins => greatest(0, n.extra_minutes - o.extra_at_order))
      where o.branch_id = b.id and o.status in ('new','prep') and o.created_at > now() - interval '12 hours'
        and o.pickup_at <> o.promised_at + make_interval(mins => greatest(0, n.extra_minutes - o.extra_at_order))
      returning o.topic
    loop perform katsefet.signal('kz-order-' || v_topic); end loop;
    perform katsefet.changed(b);
  end if;
  return jsonb_build_object('state', n.state, 'base', n.base_minutes, 'extra', n.extra_minutes, 'perOrder', n.per_order_minutes,
    'estimate', katsefet.estimate(n, katsefet.waiting(b.id)), 'now', katsefet.ms(clock_timestamp()));
end $$;

/* ---------- who may do what ---------- */

revoke all on schema katsefet from public, anon, authenticated, service_role;
revoke all on all tables in schema katsefet from public, anon, authenticated, service_role;
revoke all on all functions in schema katsefet from public, anon, authenticated, service_role;

revoke all on function public.kz_branch(text), public.kz_send(jsonb), public.kz_order(text), public.kz_login(text, text),
  public.kz_logout(text), public.kz_board(text, text), public.kz_status(text, text, text), public.kz_set(text, jsonb)
  from public, anon, authenticated, service_role;
grant usage on schema public to anon;
grant execute on function public.kz_branch(text), public.kz_send(jsonb), public.kz_order(text), public.kz_login(text, text),
  public.kz_logout(text), public.kz_board(text, text), public.kz_status(text, text, text), public.kz_set(text, jsonb) to anon;

commit;

notify pgrst, 'reload schema';
