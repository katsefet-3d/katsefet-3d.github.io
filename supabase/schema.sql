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
--    סניף בלי קוד לא מחובר. סניף חדש מתחיל סגור להזמנות, עד שהאחמ״ש פותח אותו.
--    רק אחמ״ש, עם קוד אחמ״ש (ראו בהמשך), פותח וסוגר את הסניף להזמנות, במסך "פתיחה וסגירה". לכן כל סניף צריך גם קוד אחמ״ש.
--    שעות הפתיחה באתר הן מידע בלבד, והשרת לא פותח ולא סוגר לפיהן.
-- 2. בקובץ live.js, בשורות הראשונות: ב־url את כתובת הפרויקט (Project URL),
--    וב־key את המפתח הציבורי (Publishable key). לעולם לא מפתח סודי (secret או service_role).
--
-- מלאי, לאחמ״ש ולמנהל סניף בלבד. אחרי שלסניף יש קוד רגיל, מריצים בחלון ריק:
--      select * from katsefet.new_manager_codes();
--    מתקבל קוד אחמ״ש אקראי של 6 ספרות לכל סניף מחובר שעוד אין לו כזה. גם הוא מוצג פעם אחת בלבד.
--    נותנים אותו רק לאחמ״ש ולמנהל. נכנסים עם קוד הסניף הרגיל, לוחצים "אחמ״ש" ומקלידים אותו.
--    להחלפת קוד אחמ״ש של סניף אחד (מסך המלאי הפתוח נסגר, ההזמנות נשארות פתוחות, ואחר כך מוחקים את השורה):
--      select katsefet.set_manager_code('benyehuda', 'PUT-CODE-HERE');
--    לצפייה במלאי מכאן:
--      select * from katsefet.stock_list where branch = 'benyehuda' and state <> 'new';
--    אותו קוד פותח גם את כלי המשמרת: משימות, פתיחה וסגירה, העברת משמרת וסיכום יום. אין צורך בקוד נוסף.
--    כל עוד לא נספר בסניף אף פריט שמופיע באתר, הלקוחות רואים את האתר בדיוק כמו קודם.
--
-- חשבון לקוח, לא חובה. לקוח שנכנס עם המייל שלו מקבל את הסניף ואת ההזמנות שלו. בלי ההגדרות האלה ההזמנות עובדות כרגיל.
-- בלוח הבקרה של Supabase, תחת Authentication:
--    1. URL Configuration: ב־Site URL את https://katsefet-3d.github.io/ וב־Redirect URLs את https://katsefet-3d.github.io/**
--    כניסה עם גוגל: Sign In / Providers, Google, עם Client ID ו־Client Secret מ־Google Cloud. שם ב־Authorized redirect URIs: https://<project>.supabase.co/auth/v1/callback
--    סעיפים 2 עד 4 הם רק לכניסה במייל. היא מוסתרת באתר עד ש־mail ב־live.js הוא true.
--    2. Sign In / Providers: Email פעיל, עם Confirm email, וסיסמה של 8 תווים לפחות.
--    3. Emails, SMTP Settings: שרת מייל משלכם. השרת המובנה שולח מעט מאוד מיילים, ורק לחברי הצוות.
--    4. Emails, Templates: בתבניות Confirm signup, Magic Link ו־Reset Password צריכים להיות גם הקישור {{ .ConfirmationURL }} וגם הקוד {{ .Token }}.
--    הסיסמאות נשמרות רק ב־Supabase Auth. מחיקת משתמש שם מוחקת גם את הסניף וההיסטוריה שלו.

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
  base_minutes int not null default 10 check (base_minutes between 1 and 120),
  extra_minutes int not null default 0 check (extra_minutes between 0 and 120),
  per_order_minutes int not null default 3 check (per_order_minutes between 0 and 20),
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
  total int not null check (total >= 1), -- agorot, no least order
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

-- The time by the load. manual_minutes = set by hand by the staff, null = automatic. Only once, when the column is added,
-- the old standard numbers become the new ones. Numbers that a branch chose stay.
do $$ begin
  if not exists (select 1 from pg_attribute where attrelid = 'katsefet.branches'::regclass and attname = 'manual_minutes' and not attisdropped) then
    alter table katsefet.branches add column manual_minutes int check (manual_minutes between 1 and 120);
    alter table katsefet.branches alter column base_minutes set default 10, alter column per_order_minutes set default 3;
    update katsefet.branches set base_minutes = 10 where base_minutes = 15;
    update katsefet.branches set per_order_minutes = 3 where per_order_minutes = 2;
  end if;
end $$;

/* ---------- stock, for the shift manager ----------
   Item ids: 'flavor:<id>' the ids of G.FLAVORS in index.html. 'topping:<id>' the option ids of its groups of type 'multi'
   (toppings, sauces, decor and the fruits of a shake); one id is one item, also when products spell it differently.
   'base:', 'cup:' and 'raw:' are ours. 'own:<hex>' is an item that a branch added for itself.
   keys = what soldOut in kz_branch lists, so that the customer page only compares texts:
     'flavor:<id>', 'topping:<id>'         as above
     'option:<product>/<group>/<option>'   an option of any other group in G.PRODUCTS, for example 'option:cone/base/waffle'
     'extra:<name>'                        a thing sold on its own, by its name in EXTRAS
   An item may have several keys, and a key is sold out when any item that has it is. An item without keys is never seen by customers. */
alter table katsefet.branches add column if not exists manager_hash text;
alter table katsefet.branches add column if not exists stock_rev bigint not null default 0;
create table if not exists katsefet.manager_sessions(
  token_hash bytea primary key,
  session_hash bytea not null references katsefet.sessions(token_hash) on delete cascade, -- ends with the staff login
  branch_id text not null references katsefet.branches(id) on delete cascade,
  name text not null,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null
);
create index if not exists manager_sessions_session on katsefet.manager_sessions(session_hash);
create table if not exists katsefet.stock_items(
  id text primary key,
  branch_id text references katsefet.branches(id) on delete cascade, -- null = in every branch
  cat text not null check (cat in ('flavor','topping','cup','raw')),
  name text not null,
  unit text not null,
  step numeric(8,2) not null check (step > 0),
  min numeric(8,2) not null check (min >= 0),
  keys text[] not null default '{}',
  ord int not null default 0
);
create index if not exists stock_items_branch on katsefet.stock_items(branch_id);
-- How an item is named in the order items, and how much of it one portion takes. product '' = in any product
-- that has no line of its own for that word.
create table if not exists katsefet.stock_words(
  field text not null check (field in ('name','size','flavors','toppings','extras')),
  word text not null,
  product text not null default '',
  item_id text not null references katsefet.stock_items(id) on delete cascade,
  amount numeric not null,
  primary key (field, word, product, item_id)
);
-- A row is made when a branch first touches an item. qty null = never counted. min and step null = as in the catalogue.
create table if not exists katsefet.stock(
  branch_id text not null references katsefet.branches(id) on delete cascade,
  item_id text not null references katsefet.stock_items(id) on delete cascade,
  qty numeric(8,2) check (qty >= 0),
  min numeric(8,2) check (min >= 0),
  step numeric(8,2) check (step > 0),
  hidden boolean not null default false,
  updated_by text,
  updated_at timestamptz,
  primary key (branch_id, item_id)
);
create table if not exists katsefet.stock_log(
  id bigint generated always as identity primary key,
  branch_id text not null references katsefet.branches(id) on delete cascade,
  item_id text not null references katsefet.stock_items(id) on delete cascade,
  at timestamptz not null default now(),
  by text not null,
  kind text not null check (kind in ('count','set','add','use','out','min','step','hide','show','new','undo')),
  before numeric(8,2),
  after numeric(8,2)
);
create index if not exists stock_log_day on katsefet.stock_log(branch_id, at);
create table if not exists katsefet.stock_requests(
  branch_id text not null references katsefet.branches(id) on delete cascade,
  request_hash bytea not null,
  at timestamptz not null default now(),
  primary key (branch_id, request_hash)
);

insert into katsefet.settings(secret) values (extensions.gen_random_bytes(32)) on conflict do nothing;
/* ---------- the shift tools, for the shift manager ---------- */
alter table katsefet.branches add column if not exists shift_rev bigint not null default 0;
-- Who opened or closed the branch last, and when. Only managers see it. null = not since this was added.
alter table katsefet.branches add column if not exists state_by text;
alter table katsefet.branches add column if not exists state_at timestamptz;
-- One request id for every write of the shift tools: a repeated one changes nothing.
create table if not exists katsefet.shift_requests(
  branch_id text not null references katsefet.branches(id) on delete cascade,
  request_hash bytea not null,
  at timestamptz not null default now(),
  primary key (branch_id, request_hash)
);

/* ==6 TASKS== */
-- Written by a manager. An open one stays until it is done or deleted.
create table if not exists katsefet.shift_tasks(
  id text primary key,
  branch_id text not null references katsefet.branches(id) on delete cascade,
  text text not null,
  area text not null check (area in ('cash','display','crepes','clean','other')),
  worker text,
  created_by text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  done_by text,
  done_at timestamptz
);
create index if not exists shift_tasks_branch on katsefet.shift_tasks(branch_id, done_at);
-- The preparations themselves are never stored, they are what stock_now says. A row here only says who prepares the item and that it was done.
create table if not exists katsefet.shift_preps(
  branch_id text not null references katsefet.branches(id) on delete cascade,
  item_id text not null references katsefet.stock_items(id) on delete cascade,
  worker text,
  updated_at timestamptz not null default now(), -- of worker
  done_by text,              -- null in a done one = the need was gone by itself
  done_at timestamptz,
  kept boolean not null default false,  -- done without a change of the stock: true until the stock of the item changes
  before numeric(8,2),       -- done with a change of the stock: the quantity to go back to
  stock_at timestamptz,      -- stock.updated_at when it was done
  primary key (branch_id, item_id)
);
/* ==/6== */
alter table katsefet.shift_requests enable row level security;
alter table katsefet.shift_tasks enable row level security;
alter table katsefet.shift_preps enable row level security;

/* ==7 CHECK== tables, with their row level security */
-- The opening and closing lists: a row = marked on this day. A new day has no rows, so its lists start empty by themselves.
create table if not exists katsefet.shift_checks(
  branch_id text not null references katsefet.branches(id) on delete cascade,
  day date not null,
  item text not null,        -- an id of katsefet.check_items()
  done_by text not null,
  done_at timestamptz not null default now(),
  primary key (branch_id, day, item)
);
-- What one shift wrote to the next. content is a picture of that moment and never changes.
create table if not exists katsefet.shift_handovers(
  id text primary key,
  branch_id text not null references katsefet.branches(id) on delete cascade,
  at timestamptz not null default now(),
  by text not null,
  session_hash bytea not null, -- the login that wrote it, which does not get it as a new one
  content jsonb not null,
  note text not null default '',
  read_by text,
  read_at timestamptz
);
alter table katsefet.shift_handovers add column if not exists shift text check (shift in ('morning','night')); -- whose shift ended. null = not said
create index if not exists shift_handovers_branch on katsefet.shift_handovers(branch_id, at);
alter table katsefet.shift_checks enable row level security;
alter table katsefet.shift_handovers enable row level security;
/* ==/7== */
-- The ids are those of G.BRANCHES in index.html. A branch starts closed, until its shift manager opens it (kz_shift_open).
-- Only this state decides whether orders are taken. Opening hours are information on the page and are not known here.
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

-- The stock catalogue: names, ids and scoop weights (kg) as in index.html. Running this again renews it and keeps every count.
delete from katsefet.stock_words;
with seed(id, name, kg) as (values
  ('pretzelchoc', 'שוקולד בייגלה', 0.068), ('pistachio', 'פיסטוק', 0.066), ('carpretzel', 'קרמל פרעצל', 0.068),
  ('belgian', 'שוקולד בלגי', 0.068), ('dulce', 'ריבת חלב', 0.067), ('bueno', 'קינדר בואנו', 0.067),
  ('oreo', 'קרם עוגיות אוריאו', 0.068), ('ferrero', 'פררו רושה', 0.068), ('strawban', 'תות־בננה', 0.065),
  ('lotus', 'קרם עוגיות לוטוס', 0.068), ('cheesecake', 'עוגת גבינה ניו יורקית', 0.068), ('rum', 'רום צימוקים', 0.066),
  ('peanut', 'חמאת בוטנים ובראוניז', 0.069), ('marsh', 'מרשמלו', 0.062), ('pecan', 'פקאן סיני', 0.067),
  ('raffaello', 'רפאלו', 0.066), ('mint', 'מנטה צ׳יפ', 0.065), ('gum', 'מסטיק', 0.064),
  ('toffee', 'טופי קרמל ואגוזי לוז', 0.068), ('triple', 'טריפל שוקולד', 0.069), ('vanilla', 'וניל איטלקי', 0.065),
  ('espresso', 'אספרסו שוקולד פאדג׳', 0.067), ('cherrycream', 'דובדבנים בשמנת', 0.065), ('vanchip', 'וניל שוקולד צ׳יפ', 0.066),
  ('berries', 'סורבה פירות יער', 0.063), ('mango', 'סורבה מנגו', 0.064), ('straw', 'סורבה תות', 0.063),
  ('passion', 'סורבה פסיפלורה', 0.063), ('cookieparve', 'קרם עוגיות פרווה', 0.067), ('dark', 'שוקולד מריר', 0.067),
  ('ferreroparve', 'פררו רושה פרווה', 0.067)),
i as (insert into katsefet.stock_items(id, cat, name, unit, step, min, keys, ord)
  select 'flavor:' || id, 'flavor', name, 'ק״ג', 1, 2, array['flavor:' || id], row_number() over () from seed
  on conflict (id) do update set cat = excluded.cat, name = excluded.name, unit = excluded.unit, step = excluded.step, min = excluded.min,
    keys = excluded.keys, ord = excluded.ord)
insert into katsefet.stock_words(field, word, item_id, amount) select 'flavors', name, 'flavor:' || id, kg from seed;
with seed(id, name, words) as (values -- words = how the orders spell it, when it is not just the name
  ('hazel', 'שוקולד אגוזים', null::text[]), ('whitechoc', 'שוקולד לבן', null), ('oreowhite', 'אוריאו לבן', null),
  ('raffs', 'רפאלו (רוטב)', '{רפאלו}'), ('ferrs', 'פררו רושה (רוטב)', '{"פררו רושה"}'), ('buenos', 'קינדר בואנו (רוטב)', '{"קינדר בואנו"}'),
  ('lotuss', 'לוטוס (רוטב)', '{לוטוס}'), ('marshs', 'מרשמלו (רוטב)', '{מרשמלו}'), ('pistwhite', 'פיסטוק שוקולד לבן', null),
  ('strawjam', 'ריבת תות', null), ('berryjam', 'ריבת פירות יער', null), ('peanutb', 'חמאת בוטנים', null),
  ('maple', 'מייפל', null), ('silan', 'סילאן', null), ('tahini', 'טחינה גולמית', null),
  ('dulces', 'ריבת חלב (רוטב)', '{"ריבת חלב"}'), ('sprinkles', 'סוכריות צבעוניות', null), ('chocsauce', 'רוטב שוקולד', null),
  ('carsauce', 'רוטב קרמל', null), ('nuts', 'אגוזים קצוצים', null), ('wafer', 'ופל קטן', null),
  ('cherry', 'דובדבן', null), ('pretzel', 'בייגלה גרוס', null), ('whitesauce', 'רוטב שוקולד לבן', null),
  ('berrysauce', 'רוטב פירות יער', null), ('pecans', 'פקאן סיני (תוספת)', '{"פקאן מסוכר","פקאן סיני"}'), ('choccubes', 'קוביות שוקולד', null),
  ('cookies', 'עוגיות סנדוויץ׳', null), ('strawberry', 'תות', null), ('flakebrown', 'מקופלת חומה', null),
  ('flakewhite', 'מקופלת לבנה', null), ('oreos', 'עוגיות אוריאו', '{אוריאו,"עוגיות אוריאו"}'), ('lotusb', 'לוטוס (עוגיות)', '{לוטוס}'),
  ('marshm', 'מרשמלו (ממתק)', '{מרשמלו}'), ('granola', 'גרנולה', null), ('sugarnuts', 'בוטנים מסוכרים', null),
  ('coconut', 'קוקוס קלוי', null), ('walnuts', 'אגוזי מלך', null), ('halva', 'חלבה', null),
  ('berries', 'פירות יער', null), ('passion', 'פסיפלורה', null), ('apple', 'תפוח ירוק', null),
  ('mangofruit', 'מנגו', null), ('clickballs', 'קליק כדורים מיקס', null), ('lentils', 'עדשים', null),
  ('milkcoins', 'מטבעות שוקולד חלב', null), ('whitecoins', 'מטבעות שוקולד לבן', null), ('cornflakes', 'קליק קורנפלקס', null),
  ('kukiman', 'עוגיות קוקימן', null), ('banana', 'בננה', null), ('blueberry', 'אוכמניות', null),
  ('grape', 'ענבים', null), ('kiwi', 'קיווי', null)),
i as (insert into katsefet.stock_items(id, cat, name, unit, step, min, keys, ord)
  select 'topping:' || id, 'topping', name, 'ק״ג', 0.5, 0.5, array['topping:' || id], row_number() over () from seed
  on conflict (id) do update set cat = excluded.cat, name = excluded.name, unit = excluded.unit, step = excluded.step, min = excluded.min,
    keys = excluded.keys, ord = excluded.ord)
insert into katsefet.stock_words(field, word, product, item_id, amount)
  select 'toppings', w, case when id in ('lotusb', 'marshm') then 'פרוזן יוגורט' else '' end, 'topping:' || id, 0.02 from seed, unnest(coalesce(words, array[name])) w;
insert into katsefet.stock_items(cat, id, name, unit, step, min, keys, ord)
select cat, id, name, unit, step, min, keys::text[], 100 + row_number() over () from (values
  ('flavor', 'base:froyo-plain', 'פרוזן טבעי', 'ק״ג', 1, 2, '{option:froyo/base/plain}'),
  ('flavor', 'base:froyo-mango', 'פרוזן מנגו', 'ק״ג', 1, 2, '{option:froyo/base/mango}'),
  ('flavor', 'base:froyo-berry', 'פרוזן פירות יער', 'ק״ג', 1, 2, '{option:froyo/base/berry}'),
  ('flavor', 'base:froyo-cookies', 'פרוזן עוגיות', 'ק״ג', 1, 2, '{option:froyo/base/cookies}'),
  ('flavor', 'base:yogurt', 'יוגורט טבעי', 'ק״ג', 1, 2, '{option:yogurt/base/plain}'),
  ('flavor', 'base:soft-vanilla', 'גלידה אמריקאית וניל', 'ק״ג', 1, 2, '{option:softserve/flavor/vanilla,option:softserve/flavor/twist}'),
  ('flavor', 'base:soft-chocolate', 'גלידה אמריקאית שוקולד', 'ק״ג', 1, 2, '{option:softserve/flavor/chocolate,option:softserve/flavor/twist}'),
  ('cup', 'cup:pack-600', 'מארז גלידה 0.6 ק״ג', 'יח׳', 10, 30, '{option:icecream/size/600}'),
  ('cup', 'cup:pack-1200', 'מארז גלידה 1.2 ק״ג', 'יח׳', 10, 30, '{option:icecream/size/1200}'),
  ('cup', 'cup:froyo-600', 'כוס פרוזן 0.6 ק״ג', 'יח׳', 10, 30, '{option:froyo/size/600}'),
  ('cup', 'cup:froyo-1200', 'כוס פרוזן 1.2 ק״ג', 'יח׳', 10, 30, '{option:froyo/size/1200}'),
  ('cup', 'cup:yogurt-500', 'כוס יוגורט 0.5 ק״ג', 'יח׳', 10, 30, '{option:yogurt/size/500}'),
  ('cup', 'cup:yogurt-1000', 'כוס יוגורט 1 ק״ג', 'יח׳', 10, 30, '{option:yogurt/size/1000}'),
  ('cup', 'cup:cone', 'גביע ופל', 'יח׳', 10, 50, '{option:cone/base/waffle,option:softserve/base/cone,extra:גביע}'),
  ('cup', 'cup:cone-choco', 'גביע מצופה שוקולד', 'יח׳', 10, 30, '{option:cone/base/choco}'),
  ('cup', 'cup:cup', 'כוס גלידה', 'יח׳', 10, 50, '{option:cone/base/cup,option:softserve/base/cup}'),
  ('cup', 'cup:dish', 'גביע הגשה ירוק', 'יח׳', 10, 10, '{option:cone/base/dish}'),
  ('cup', 'cup:shake', 'כוס שייק', 'יח׳', 10, 50, '{option:shake/kind/milk,option:shake/kind/fruit}'),
  ('cup', 'cup:coffee-s', 'כוס אייס קפה קטנה', 'יח׳', 10, 50, '{option:shake/size/s}'),
  ('cup', 'cup:coffee-m', 'כוס אייס קפה בינונית', 'יח׳', 10, 50, '{option:shake/size/m}'),
  ('cup', 'cup:coffee-l', 'כוס אייס קפה גדולה', 'יח׳', 10, 50, '{option:shake/size/l}'),
  ('cup', 'cup:cream-s', 'כוס קצפת קטן', 'יח׳', 10, 30, '{"extra:כוס קצפת קטן"}'),
  ('cup', 'cup:cream-l', 'כוס קצפת גדול', 'יח׳', 10, 30, '{"extra:כוס קצפת גדול"}'),
  ('cup', 'cup:medal', 'וופל קצפת', 'יח׳', 10, 50, '{}'),
  ('cup', 'cup:crepe', 'אריזה לקרפ', 'יח׳', 10, 30, '{}'),
  ('cup', 'cup:waffle', 'אריזה לוופל', 'יח׳', 10, 30, '{}'),
  ('cup', 'cup:cake', 'קופסה לעוגת גלידה', 'יח׳', 10, 10, '{}'),
  ('cup', 'cup:spoons', 'כפיות', 'יח׳', 10, 100, '{}'),
  ('cup', 'cup:napkins', 'מפיות', 'יח׳', 10, 100, '{}'),
  ('cup', 'cup:straws', 'קשיות', 'יח׳', 10, 50, '{}'),
  ('cup', 'cup:bags', 'שקיות', 'יח׳', 10, 50, '{}'),
  ('raw', 'raw:milk', 'חלב', 'ליטר', 1, 10, '{}'),
  ('raw', 'raw:cream', 'שמנת מתוקה', 'ליטר', 1, 5, '{}'),
  ('raw', 'raw:yogurt', 'בסיס יוגורט', 'ק״ג', 1, 5, '{}'),
  ('raw', 'raw:froyo', 'תערובת פרוזן יוגורט', 'ק״ג', 1, 3, '{}'),
  ('raw', 'raw:soft', 'תערובת גלידה אמריקאית', 'ק״ג', 1, 3, '{}'),
  ('raw', 'raw:crepe', 'תערובת קרפ', 'ק״ג', 1, 3, '{}'),
  ('raw', 'raw:waffle', 'תערובת וופל בלגי', 'ק״ג', 1, 3, '{}'),
  ('raw', 'raw:sugar', 'סוכר', 'ק״ג', 1, 5, '{}'),
  ('raw', 'raw:coffee', 'קפה', 'ק״ג', 1, 1, '{}'),
  ('raw', 'raw:juice', 'מיץ תפוזים', 'ליטר', 1, 5, '{}'),
  ('raw', 'raw:coating', 'שוקולד לציפוי', 'ק״ג', 1, 2, '{}'),
  ('raw', 'raw:drink', 'שתייה קלה', 'יח׳', 1, 12, '{"extra:שתייה קלה"}'),
  ('raw', 'raw:water', 'מים', 'יח׳', 1, 12, '{extra:מים}'),
  ('raw', 'raw:soda', 'סודה', 'יח׳', 1, 12, '{extra:סודה}'),
  ('raw', 'raw:syringe', 'מזרק שוקולד', 'יח׳', 1, 5, '{"extra:מזרק שוקולד"}'),
  ('raw', 'raw:doll', 'בובת הפתעה לילדים', 'יח׳', 1, 5, '{"extra:בובת הפתעה לילדים"}'),
  ('raw', 'raw:card', 'כרטיס ברכה', 'יח׳', 1, 5, '{"extra:כרטיס ברכה"}')) v(cat, id, name, unit, step, min, keys)
on conflict (id) do update set cat = excluded.cat, name = excluded.name, unit = excluded.unit, step = excluded.step, min = excluded.min,
  keys = excluded.keys, ord = excluded.ord;
insert into katsefet.stock_words(field, word, product, item_id, amount) values
  ('flavors', 'טבעי', 'פרוזן יוגורט', 'base:froyo-plain', 1), ('flavors', 'מנגו', 'פרוזן יוגורט', 'base:froyo-mango', 1),
  ('flavors', 'פירות יער', 'פרוזן יוגורט', 'base:froyo-berry', 1), ('flavors', 'עוגיות', 'פרוזן יוגורט', 'base:froyo-cookies', 1),
  ('size', '0.5 ק״ג', 'יוגורט טבעי', 'base:yogurt', 0.5), ('size', '1 ק״ג', 'יוגורט טבעי', 'base:yogurt', 1),
  ('flavors', 'וניל', 'גלידה אמריקאית', 'base:soft-vanilla', 1), ('flavors', 'שוקולד', 'גלידה אמריקאית', 'base:soft-chocolate', 1),
  ('flavors', 'מעורבב', 'גלידה אמריקאית', 'base:soft-vanilla', 0.5), ('flavors', 'מעורבב', 'גלידה אמריקאית', 'base:soft-chocolate', 0.5),
  ('flavors', 'תות', 'שייק פירות', 'topping:strawberry', 0.09), ('flavors', 'מנגו', 'שייק פירות', 'topping:mangofruit', 0.09),
  ('flavors', 'בננה', 'שייק פירות', 'topping:banana', 0.09), ('flavors', 'אוכמניות', 'שייק פירות', 'topping:blueberry', 0.09),
  ('flavors', 'ענבים', 'שייק פירות', 'topping:grape', 0.09), ('flavors', 'קיווי', 'שייק פירות', 'topping:kiwi', 0.09),
  ('size', 'מארז 0.6 ק״ג', 'גלידות', 'cup:pack-600', 1), ('size', 'מארז 1.2 ק״ג', 'גלידות', 'cup:pack-1200', 1),
  ('size', '0.6 ק״ג', 'פרוזן יוגורט', 'cup:froyo-600', 1), ('size', '1.2 ק״ג', 'פרוזן יוגורט', 'cup:froyo-1200', 1),
  ('size', '0.5 ק״ג', 'יוגורט טבעי', 'cup:yogurt-500', 1), ('size', '1 ק״ג', 'יוגורט טבעי', 'cup:yogurt-1000', 1),
  ('size', 'גביע ופל', '', 'cup:cone', 1), ('name', 'גביע', '', 'cup:cone', 1), ('size', 'גביע מצופה שוקולד', '', 'cup:cone-choco', 1),
  ('size', 'כוס', '', 'cup:cup', 1), ('size', 'גביע הגשה ירוק', '', 'cup:dish', 1),
  ('name', 'מילקשייק על חלב', '', 'cup:shake', 1), ('name', 'שייק פירות', '', 'cup:shake', 1),
  ('size', 'קטן', 'אייס קפה', 'cup:coffee-s', 1), ('size', 'בינוני', 'אייס קפה', 'cup:coffee-m', 1), ('size', 'גדול', 'אייס קפה', 'cup:coffee-l', 1),
  ('name', 'כוס קצפת קטן', '', 'cup:cream-s', 1), ('name', 'כוס קצפת גדול', '', 'cup:cream-l', 1), ('extras', 'וופל קצפת', '', 'cup:medal', 1),
  ('name', 'קרפ צרפתי', '', 'cup:crepe', 1), ('name', 'וופל בלגי', '', 'cup:waffle', 1), ('name', 'עוגת גלידה', '', 'cup:cake', 1),
  ('name', 'שתייה קלה', '', 'raw:drink', 1), ('name', 'מים', '', 'raw:water', 1), ('name', 'סודה', '', 'raw:soda', 1),
  ('name', 'מזרק שוקולד', '', 'raw:syringe', 1), ('name', 'בובת הפתעה לילדים', '', 'raw:doll', 1), ('name', 'כרטיס ברכה', '', 'raw:card', 1);
update katsefet.branches set stock_rev = stock_rev + 1; -- open stock screens read the renewed catalogue

alter table katsefet.settings enable row level security;
alter table katsefet.branches enable row level security;
alter table katsefet.orders drop constraint if exists orders_total_check, add constraint orders_total_check check (total >= 1); -- it was 5000 once
alter table katsefet.orders enable row level security;
alter table katsefet.sessions enable row level security;
alter table katsefet.hits enable row level security;
alter table katsefet.manager_sessions enable row level security;
alter table katsefet.stock_items enable row level security;
alter table katsefet.stock_words enable row level security;
alter table katsefet.stock enable row level security;
alter table katsefet.stock_log enable row level security;
alter table katsefet.stock_requests enable row level security;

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

-- By the open orders alone: the base, and more for every order above 3, up to 40 minutes or the base when it is longer.
create or replace function katsefet.automatic(b katsefet.branches, p_waiting int) returns int
language sql immutable set search_path = '' as $$
  select least(greatest(40, b.base_minutes), b.base_minutes + b.per_order_minutes * greatest(0, p_waiting - 3)) $$;

-- What a customer is told now: the time set by hand, or the automatic one with the extra minutes.
create or replace function katsefet.estimate(b katsefet.branches, p_waiting int) returns int
language sql immutable set search_path = '' as $$
  select least(180, coalesce(b.manual_minutes, katsefet.automatic(b, p_waiting) + b.extra_minutes)) $$;

create or replace function katsefet.load_json(b katsefet.branches, p_waiting int) returns jsonb
language sql immutable set search_path = '' as $$
  select jsonb_build_object('manual', b.manual_minutes, 'auto', katsefet.automatic(b, p_waiting), 'waiting', p_waiting) $$;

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

-- The open orders by the load of now: each counts the others, and is never earlier than promised. b = the row with its new values, locked by the caller.
create or replace function katsefet.repace(b katsefet.branches) returns void
language plpgsql set search_path = '' as $$
declare v_time interval := make_interval(mins => katsefet.estimate(b, greatest(0, katsefet.waiting(b.id) - 1))); v_topic uuid;
begin
  for v_topic in update katsefet.orders o set pickup_at = greatest(o.promised_at, o.created_at + v_time)
    where o.branch_id = b.id and o.status in ('new','prep') and o.created_at > now() - interval '12 hours'
      and o.pickup_at <> greatest(o.promised_at, o.created_at + v_time)
    returning o.topic
  loop perform katsefet.signal('kz-order-' || v_topic); end loop;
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

/* ---------- stock helpers ---------- */

create or replace function katsefet.is_num(p jsonb, p_min numeric, p_max numeric) returns boolean
language plpgsql immutable set search_path = '' as $$
begin
  if p is null or jsonb_typeof(p) <> 'number' then return false; end if;
  return p::text ~ '^-?[0-9]{1,6}(\.[0-9]{1,2})?$' and p::text::numeric between p_min and p_max;
end $$;

create or replace function katsefet.stock_state(p_qty numeric, p_min numeric) returns text
language sql immutable set search_path = '' as $$
  select case when p_qty is null then 'new' when p_qty <= 0 then 'out' when p_qty <= p_min then 'low' else 'ok' end $$;

-- Every item of every branch as it is now. Also for the owner, in the SQL editor.
create or replace view katsefet.stock_list as
  select b.id as branch, i.id as item_id, i.cat as category, i.name as item, s.qty as quantity, i.unit, coalesce(s.min, i.min) as minimum,
    katsefet.stock_state(s.qty, coalesce(s.min, i.min)) as state, s.updated_by, s.updated_at,
    coalesce(s.step, i.step) as step, coalesce(s.hidden, false) as hidden, i.branch_id is not null as own, i.keys,
    array_position(array['flavor','topping','cup','raw'], i.cat) * 100000 + i.ord as ord
  from katsefet.branches b join katsefet.stock_items i on i.branch_id is null or i.branch_id = b.id
  left join katsefet.stock s on s.branch_id = b.id and s.item_id = i.id;

-- What the items of an order take: one line for each word that a stock item is known by. Counter sales are not seen here,
-- so this is only a forecast and never changes a quantity.
create or replace function katsefet.stock_uses(p_items jsonb) returns table(item_id text, amount numeric, word text)
language sql stable set search_path = '' as $$
  with i as (select n, e->>'name' as product, coalesce(e->>'size', '') as size, (e->>'qty')::numeric as qty,
      greatest(1, jsonb_array_length(e->'flavors')) as many, substring(e->>'size' from '([0-9](?:\.[0-9]{1,2})?) ק״ג')::numeric as kg, e
    from jsonb_array_elements(p_items) with ordinality t(e, n)),
  w as (select i.*, 'name' as field, product as word from i
    union all select i.*, 'size', s from i, regexp_split_to_table(size, ', ') s
    union all select i.*, 'flavors', regexp_replace(f, '^שכבה (תחתונה|עליונה): ', '') from i, jsonb_array_elements_text(e->'flavors') f
    union all select i.*, 'toppings', x from i, jsonb_array_elements_text(e->'toppings') x
    union all select i.*, 'extras', x from i, jsonb_array_elements_text(e->'extras') x)
  select l.item_id, w.qty * case
      when w.field <> 'flavors' then l.amount
      when w.kg is not null then w.kg / w.many              -- a pack, shared by its flavours
      when w.product = 'מילקשייק על חלב' then 3 * l.amount  -- the scoops in it
      when w.product = 'עוגת גלידה' then l.amount * case w.size when 'קטן' then 4 when 'גדול' then 9 else 6 end
      when w.product = 'גלידה אמריקאית' then l.amount * case when w.size like '%קטן' then 0.11 when w.size like '%גדול' then 0.21 else 0.16 end
      else l.amount end,
    case when w.field = 'size' then (select name from katsefet.stock_items where id = l.item_id) else w.word end
  from w join katsefet.stock_words l on l.field = w.field and l.word = w.word and (l.product = w.product
    or (l.product = '' and not exists (select 1 from katsefet.stock_words x where x.field = w.field and x.word = w.word and x.product = w.product)))
  order by w.n $$;

-- The stock of a branch with the forecast of its waiting orders. need = what brings the item above its minimum after them, in whole steps.
create or replace function katsefet.stock_now(p_branch text) returns table(id text, cat text, hidden boolean, need numeric, ord int, item jsonb)
language sql stable set search_path = '' as $$
  with d as (select u.item_id, round(sum(u.amount), 2) as demand from katsefet.orders o, katsefet.stock_uses(o.items) u
    where o.branch_id = p_branch and o.status in ('new','prep') and o.created_at > now() - interval '6 hours' group by u.item_id),
  a as (select l.*, coalesce(d.demand, 0) as demand from katsefet.stock_list l left join d on d.item_id = l.item_id where l.branch = p_branch),
  f as (select a.*, quantity > minimum and quantity - demand <= minimum as soon,
    case when quantity - demand <= minimum then (floor((minimum + demand - quantity) / step) + 1) * step else 0 end as need from a)
  select item_id, category, f.hidden, f.need, f.ord, jsonb_build_object('id', item_id, 'cat', category, 'name', f.item, 'unit', unit,
    'step', trim_scale(step), 'qty', trim_scale(quantity), 'min', trim_scale(minimum), 'state', state, 'demand', trim_scale(demand),
    'need', trim_scale(f.need), 'soon', coalesce(soon, false), 'by', updated_by, 'at', katsefet.ms(updated_at), 'own', own, 'hidden', f.hidden)
  from f $$;

-- The keys that customers cannot order, or null while the branch has counted nothing that the site shows.
create or replace function katsefet.sold_out(p_branch text) returns jsonb
language sql stable set search_path = '' as $$
  select case when count(*) > 0 then coalesce(jsonb_agg(distinct k order by k) filter (where s.qty <= 0), '[]') end
  from katsefet.stock s join katsefet.stock_items i on i.id = s.item_id, unnest(i.keys) k
  where s.branch_id = p_branch and s.qty is not null $$;

-- The board and the stock screen share a topic. Customers are told only when what they can order has changed.
create or replace function katsefet.stock_changed(b katsefet.branches, p_sold jsonb) returns void
language plpgsql set search_path = '' as $$
begin
  update katsefet.branches set stock_rev = stock_rev + 1 where id = b.id;
  perform katsefet.signal('kz-board-' || b.topic);
  if katsefet.sold_out(b.id) is distinct from p_sold then perform katsefet.signal('kz-branch-' || b.id); end if;
end $$;

-- The manager's login, only while the staff login under it lasts.
create or replace function katsefet.manager(p_token text) returns katsefet.manager_sessions
language sql stable set search_path = '' as $$
  select m.* from katsefet.manager_sessions m join katsefet.sessions s on s.token_hash = m.session_hash and s.branch_id = m.branch_id
  where m.token_hash = katsefet.hash(p_token) and m.expires_at > now() and s.expires_at > now() $$;

create or replace function katsefet.stock_clean() returns void
language plpgsql set search_path = '' as $$
begin
  delete from katsefet.stock_log where id in (select id from katsefet.stock_log where at < now() - interval '91 days' limit 500 for update skip locked);
  delete from katsefet.stock_requests where at < now() - interval '7 days';
  delete from katsefet.manager_sessions where expires_at < now();
end $$;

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

-- The shift manager's code: 6 digits, so it is never equal to a branch code. It ends the open stock screens of the branch and not its board.
create or replace function katsefet.set_manager_code(p_branch text, p_code text) returns text
language plpgsql set search_path = '' as $$
declare c text := btrim(coalesce(p_code, '')); v_hash text;
begin
  if upper(c) in ('PUT-CODE-HERE', 'CODE-HERE') then raise exception 'צריך לכתוב קוד אמיתי במקום PUT-CODE-HERE'; end if;
  if c !~ '^[0-9]{6}$' then raise exception 'קוד אחמ״ש צריך להיות בדיוק 6 ספרות'; end if;
  if katsefet.easy(c) then raise exception 'הקוד קל מדי לניחוש, צריך לבחור אחר'; end if;
  select code_hash into v_hash from katsefet.branches where id = p_branch;
  if not found then raise exception 'אין סניף כזה: %', p_branch; end if;
  if v_hash is null then raise exception 'לסניף הזה אין עדיין קוד כניסה רגיל. קודם נותנים לו קוד סניף'; end if;
  update katsefet.branches set manager_hash = extensions.crypt(c, extensions.gen_salt('bf', 10)), rev = rev + 1 where id = p_branch;
  delete from katsefet.manager_sessions where branch_id = p_branch;
  delete from katsefet.hits where kind = 'manager' and branch_id = p_branch;
  return 'הקוד נשמר';
end $$;

-- A random manager code for every connected branch that has none. Seen once, like the branch codes.
create or replace function katsefet.new_manager_codes() returns table(branch text, code text)
language plpgsql set search_path = '' as $$
declare b record; used text[] := '{}';
begin
  for b in select id, name from katsefet.branches where code_hash is not null and manager_hash is null order by name loop
    loop
      code := lpad((('x' || encode(extensions.gen_random_bytes(6), 'hex'))::bit(48)::bigint % 1000000)::text, 6, '0');
      exit when not katsefet.easy(code) and code <> all (used);
    end loop;
    used := used || code;
    perform katsefet.set_manager_code(b.id, code);
    branch := b.name;
    return next;
  end loop;
end $$;

/* ---------- the API ---------- */

-- A branch without a code cannot see orders, so for customers it is not connected.
-- soldOut: the keys of the stock catalogue that are out, never a quantity. null = the branch does not count its stock.
create or replace function public.kz_branch(p_branch text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare b katsefet.branches; w int;
begin
  perform katsefet.clean_up();
  select * into b from katsefet.branches where id = p_branch and code_hash is not null;
  if not found then return katsefet.err('notfound'); end if;
  w := katsefet.waiting(b.id);
  return jsonb_build_object('id', b.id, 'state', b.state, 'estimate', katsefet.estimate(b, w),
    'base', b.base_minutes, 'extra', b.extra_minutes,
    'soldOut', katsefet.sold_out(b.id), 'now', katsefet.ms(clock_timestamp())) || katsefet.load_json(b, w);
end $$;

create or replace function public.kz_send(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare b katsefet.branches; o katsefet.orders; v_name text; v_phone text; v_note text; v_items jsonb; v_total bigint;
  v_req text; v_token text; v_ip text; v_day date := katsefet.today(); v_num int; v_est int; v_at timestamptz; v_out text;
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
    if v_total not between 1 and 2000000 then return katsefet.err('invalid', 'total'); end if;
    select u.word into v_out from katsefet.stock_uses(v_items) u join katsefet.stock s on s.branch_id = b.id and s.item_id = u.item_id and s.qty <= 0
      join katsefet.stock_items i on i.id = u.item_id and i.cat in ('flavor','topping') limit 1;
    if found then return katsefet.err('soldout', v_out); end if;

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
    perform katsefet.repace(b); -- the orders before this one, its own time stays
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
      'perOrder', b.per_order_minutes, 'estimate', katsefet.estimate(b, katsefet.waiting(b.id)))
      || katsefet.load_json(b, katsefet.waiting(b.id))
      || case when b.manager_hash is not null then '{"manager":true}'::jsonb else '{}'::jsonb end,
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
      done_at = case when p_status in ('done', 'cancelled') then now() end
    where id = o.id returning * into o;
    perform katsefet.repace(b);
    perform katsefet.changed(b);
    perform katsefet.signal('kz-order-' || o.topic);
  end if;
  return jsonb_build_object('key', o.id, 'status', o.status, 'now', katsefet.ms(clock_timestamp()));
end $$;

-- 'open' alone clears the extra minutes, and extra minutes on an open branch make it busy.
-- manual: 1 to 120 = this time, whatever the load is. 0 = back to the automatic time, without extra minutes.
-- extra, or the state 'open', from a page that does not know manual also ends a time that was set by hand.
-- This is the staff's login: it never opens a closed branch and never closes an open one, that is kz_shift_open. Such a call changes nothing at all.
create or replace function public.kz_set(p_token text, p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare b katsefet.branches; n katsefet.branches; k text; w int;
begin
  select * into b from katsefet.branches where id = katsefet.staff(p_token) for update;
  if not found then return katsefet.err('auth'); end if;
  if p is null or jsonb_typeof(p) <> 'object' then return katsefet.err('invalid'); end if;
  n := b;
  foreach k in array array['state','extra','base','perOrder','manual'] loop
    if p->k is null or jsonb_typeof(p->k) = 'null' then continue; end if;
    if k = 'state' then
      if jsonb_typeof(p->k) <> 'string' or p->>k not in ('open','busy','closed') then return katsefet.err('invalid', k); end if;
      if (p->>k = 'closed') <> (b.state = 'closed') then return katsefet.err('manager', k); end if;
      n.state := p->>k;
      if n.state = 'open' then n.extra_minutes := 0; n.manual_minutes := null; end if;
    elsif k = 'extra' then
      if not katsefet.is_int(p->k, 0, 120) then return katsefet.err('invalid', k); end if;
      n.extra_minutes := (p->>k)::int;
      if b.manual_minutes is not null and n.extra_minutes = 0 and n.state = 'busy' and p->>'state' is null then n.state := 'open'; end if;
      n.manual_minutes := null;
      if n.extra_minutes > 0 and n.state = 'open' then n.state := 'busy'; end if;
    elsif k = 'base' then
      if not katsefet.is_int(p->k, 1, 120) then return katsefet.err('invalid', k); end if;
      n.base_minutes := (p->>k)::int;
    elsif k = 'manual' then
      if not katsefet.is_int(p->k, 0, 120) then return katsefet.err('invalid', k); end if;
      n.manual_minutes := nullif((p->>k)::int, 0);
      n.extra_minutes := 0;
      if n.state <> 'closed' then
        n.state := case when n.manual_minutes > katsefet.automatic(n, katsefet.waiting(b.id)) then 'busy' else 'open' end;
      end if;
    else
      if not katsefet.is_int(p->k, 0, 20) then return katsefet.err('invalid', k); end if;
      n.per_order_minutes := (p->>k)::int;
    end if;
  end loop;
  if n is distinct from b then
    update katsefet.branches set state = n.state, extra_minutes = n.extra_minutes, base_minutes = n.base_minutes, per_order_minutes = n.per_order_minutes,
      manual_minutes = n.manual_minutes where id = b.id;
    perform katsefet.repace(n);
    perform katsefet.changed(b);
  end if;
  w := katsefet.waiting(b.id);
  return jsonb_build_object('state', n.state, 'base', n.base_minutes, 'extra', n.extra_minutes, 'perOrder', n.per_order_minutes,
    'estimate', katsefet.estimate(n, w), 'now', katsefet.ms(clock_timestamp())) || katsefet.load_json(n, w);
end $$;

/* ---------- the API of the stock screen: only with a manager's token ---------- */

-- 'auth' alone = the staff login ended. 'auth' with the field 'code' = a wrong manager code.
create or replace function public.kz_stock_login(p_token text, p_code text, p_name text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare s katsefet.sessions; b katsefet.branches; v_name text := katsefet.tidy_text(p_name); v_token text; v_end timestamptz;
begin
  perform katsefet.stock_clean();
  select * into s from katsefet.sessions where token_hash = katsefet.hash(p_token) and expires_at > now() for key share;
  if not found then return katsefet.err('auth'); end if;
  select * into b from katsefet.branches where id = s.branch_id and manager_hash is not null;
  if not found then return katsefet.err('notfound'); end if;
  if v_name is null or length(v_name) not between 2 and 20 then return katsefet.err('invalid', 'name'); end if;

  -- Wrong codes: 8 in 10 minutes and 30 in a day for the branch. As in kz_login, a refused try is not counted
  -- and only one is checked at a time.
  if not pg_try_advisory_xact_lock(hashtextextended('kz-manager:' || b.id, 0)) then return katsefet.err('limit'); end if;
  delete from katsefet.hits where kind = 'manager' and at < now() - interval '1 day';
  if (select count(*) from katsefet.hits where kind = 'manager' and branch_id = b.id and at > now() - interval '10 minutes') >= 8
    or (select count(*) from katsefet.hits where kind = 'manager' and branch_id = b.id) >= 30
    then return katsefet.err('limit'); end if;
  if p_code is null or octet_length(btrim(p_code)) > 72 or extensions.crypt(btrim(p_code), b.manager_hash) <> b.manager_hash then
    insert into katsefet.hits(kind, branch_id, ip) values ('manager', b.id, katsefet.ip());
    return katsefet.err('auth', 'code');
  end if;
  perform 1 from katsefet.branches where id = b.id and manager_hash = b.manager_hash for share; -- the code was not changed meanwhile
  if not found then return katsefet.err('auth', 'code'); end if;
  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  v_end := least(now() + interval '12 hours', s.expires_at);
  insert into katsefet.manager_sessions(token_hash, session_hash, branch_id, name, expires_at) values (katsefet.hash(v_token), s.token_hash, b.id, v_name, v_end);
  return jsonb_build_object('token', v_token, 'name', v_name, 'expiresAt', katsefet.ms(v_end), 'now', katsefet.ms(clock_timestamp()));
end $$;

create or replace function public.kz_stock_logout(p_token text) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  delete from katsefet.manager_sessions where token_hash = katsefet.hash(p_token);
  return '{}'::jsonb;
end $$;

-- The number of waiting orders is part of rev: an order that passes the 6 hours changes only that.
create or replace function public.kz_stock(p_token text, p_rev text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare m katsefet.manager_sessions := katsefet.manager(p_token); b katsefet.branches; v_rev text; v_items jsonb;
begin
  select * into b from katsefet.branches where id = m.branch_id;
  if not found then return katsefet.err('auth'); end if;
  v_rev := b.rev || '-' || b.stock_rev || '-' || katsefet.waiting(b.id);
  if v_rev = p_rev then return jsonb_build_object('same', true, 'now', katsefet.ms(clock_timestamp())); end if;
  select jsonb_agg(item order by ord) into v_items from katsefet.stock_now(b.id);
  return jsonb_build_object('items', v_items, 'topic', 'kz-board-' || b.topic, 'rev', v_rev, 'name', m.name, 'now', katsefet.ms(clock_timestamp()));
end $$;

-- p = {requestId, kind: 'count' (the count at closing) | 'update', changes: [{id, one of qty | add | out: true, min, step, hidden}]}.
-- All the changes or none. add works on the quantity of this moment, so two tablets add up. qty null = not counted again.
-- Taking from an item that was never counted does nothing.
create or replace function public.kz_stock_set(p_token text, p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare m katsefet.manager_sessions := katsefet.manager(p_token); b katsefet.branches; c jsonb; s katsefet.stock; i katsefet.stock_items; v_sold jsonb;
  v_req text; v_max constant numeric := 99999.99; v_new numeric; v_kind text; v_ids text[] := '{}'; v_items jsonb; v_repeat boolean; v_any boolean := false;
begin
  select * into b from katsefet.branches where id = m.branch_id for update; -- one change at a time in a branch, also against kz_send
  if not found then return katsefet.err('auth'); end if;
  if p is null or jsonb_typeof(p) <> 'object' or octet_length(p::text) > 60000 then return katsefet.err('invalid'); end if;
  v_req := p->>'requestId';
  if jsonb_typeof(p->'requestId') is distinct from 'string' or v_req !~ '^[A-Za-z0-9-]{20,64}$' then return katsefet.err('invalid', 'requestId'); end if;
  if coalesce(p->>'kind', 'update') not in ('count', 'update', 'undo') then return katsefet.err('invalid', 'kind'); end if;
  if jsonb_typeof(p->'changes') is distinct from 'array' or jsonb_array_length(p->'changes') not between 1 and 200 then return katsefet.err('invalid', 'changes'); end if;
  for c in select value from jsonb_array_elements(p->'changes') loop
    if jsonb_typeof(c) <> 'object' or jsonb_typeof(c->'id') is distinct from 'string' then return katsefet.err('invalid', 'changes'); end if;
    if not exists (select 1 from katsefet.stock_items x where x.id = c->>'id' and (x.branch_id is null or x.branch_id = b.id)) then return katsefet.err('notfound', 'id'); end if;
    if (c ? 'qty')::int + (c ? 'add')::int + (c ? 'out')::int > 1 or not c ?| array['qty','add','out','min','step','hidden'] then return katsefet.err('invalid', 'changes'); end if;
    if c ? 'qty' and jsonb_typeof(c->'qty') <> 'null' and not katsefet.is_num(c->'qty', 0, v_max) then return katsefet.err('invalid', 'qty'); end if;
    if c ? 'add' and not katsefet.is_num(c->'add', -v_max, v_max) then return katsefet.err('invalid', 'add'); end if;
    if c ? 'out' and c->'out' <> 'true'::jsonb then return katsefet.err('invalid', 'out'); end if;
    if c ? 'min' and not katsefet.is_num(c->'min', 0, v_max) then return katsefet.err('invalid', 'min'); end if;
    if c ? 'step' and not katsefet.is_num(c->'step', 0.01, 1000) then return katsefet.err('invalid', 'step'); end if;
    if c ? 'hidden' and jsonb_typeof(c->'hidden') <> 'boolean' then return katsefet.err('invalid', 'hidden'); end if;
    v_ids := v_ids || (c->>'id');
  end loop;

  insert into katsefet.stock_requests(branch_id, request_hash) values (b.id, katsefet.hash(v_req)) on conflict do nothing;
  v_repeat := not found;
  if not v_repeat then
    v_sold := katsefet.sold_out(b.id);
    for c in select value from jsonb_array_elements(p->'changes') loop
      select * into i from katsefet.stock_items where id = c->>'id';
      insert into katsefet.stock(branch_id, item_id) values (b.id, i.id) on conflict do nothing;
      select * into s from katsefet.stock where branch_id = b.id and item_id = i.id;
      v_kind := null;
      if c ? 'qty' then
        v_new := (c->>'qty')::numeric;
        v_kind := case when p->>'kind' = 'undo' then 'undo' when p->>'kind' = 'count' and v_new is not null then 'count' else 'set' end; -- undo = an addition is taken back
      elsif c ? 'out' then
        v_new := 0;
        v_kind := 'out';
      elsif c ? 'add' and (s.qty is not null or (c->>'add')::numeric > 0) then
        v_new := least(v_max, greatest(0, coalesce(s.qty, 0) + (c->>'add')::numeric));
        v_kind := case when (c->>'add')::numeric > 0 then 'add' else 'use' end;
      end if;
      -- a count is kept also when it found the same quantity: somebody checked
      if v_kind = 'count' or (v_kind is not null and v_new is distinct from s.qty) then
        update katsefet.stock set qty = v_new, updated_by = m.name, updated_at = now() where branch_id = b.id and item_id = i.id;
        insert into katsefet.stock_log(branch_id, item_id, by, kind, before, after) values (b.id, i.id, m.name, v_kind, s.qty, v_new);
        v_any := true;
      end if;
      if c ? 'min' and (c->>'min')::numeric <> coalesce(s.min, i.min) then
        update katsefet.stock set min = (c->>'min')::numeric, updated_by = m.name, updated_at = now() where branch_id = b.id and item_id = i.id;
        insert into katsefet.stock_log(branch_id, item_id, by, kind, before, after) values (b.id, i.id, m.name, 'min', coalesce(s.min, i.min), (c->>'min')::numeric);
        v_any := true;
      end if;
      if c ? 'step' and (c->>'step')::numeric <> coalesce(s.step, i.step) then
        update katsefet.stock set step = (c->>'step')::numeric, updated_by = m.name, updated_at = now() where branch_id = b.id and item_id = i.id;
        insert into katsefet.stock_log(branch_id, item_id, by, kind, before, after) values (b.id, i.id, m.name, 'step', coalesce(s.step, i.step), (c->>'step')::numeric);
        v_any := true;
      end if;
      if c ? 'hidden' and (c->>'hidden')::boolean <> s.hidden then
        update katsefet.stock set hidden = not s.hidden, updated_by = m.name, updated_at = now() where branch_id = b.id and item_id = i.id;
        insert into katsefet.stock_log(branch_id, item_id, by, kind) values (b.id, i.id, m.name, case when s.hidden then 'show' else 'hide' end);
        v_any := true;
      end if;
    end loop;
    if v_any then perform katsefet.stock_changed(b, v_sold); end if;
    perform katsefet.stock_clean();
  end if;
  select jsonb_agg(item order by ord) into v_items from katsefet.stock_now(b.id) where id = any (v_ids);
  return jsonb_build_object('items', v_items, 'repeat', v_repeat, 'now', katsefet.ms(clock_timestamp()));
end $$;

-- An item of this branch only: p = {requestId, name, cat, unit, step, min, qty}. step, min and qty may be left out.
create or replace function public.kz_stock_add(p_token text, p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare m katsefet.manager_sessions := katsefet.manager(p_token); b katsefet.branches; v_req text; v_id text; v_name text; v_unit text;
  v_step numeric; v_min numeric; v_qty numeric; v_repeat boolean := true; v_item jsonb;
begin
  select * into b from katsefet.branches where id = m.branch_id for update;
  if not found then return katsefet.err('auth'); end if;
  if p is null or jsonb_typeof(p) <> 'object' or octet_length(p::text) > 4000 then return katsefet.err('invalid'); end if;
  v_req := p->>'requestId';
  if jsonb_typeof(p->'requestId') is distinct from 'string' or v_req !~ '^[A-Za-z0-9-]{20,64}$' then return katsefet.err('invalid', 'requestId'); end if;
  v_id := 'own:' || left(katsefet.keyed('stock:' || b.id || ':' || v_req), 24); -- a repeated request finds its item
  if not exists (select 1 from katsefet.stock_items where id = v_id) then
    v_name := case when jsonb_typeof(p->'name') = 'string' then katsefet.tidy_text(p->>'name') end;
    if v_name is null or length(v_name) not between 2 and 40 then return katsefet.err('invalid', 'name'); end if;
    if jsonb_typeof(p->'cat') is distinct from 'string' or p->>'cat' not in ('flavor','topping','cup','raw') then return katsefet.err('invalid', 'cat'); end if;
    v_unit := case when jsonb_typeof(p->'unit') = 'string' then katsefet.tidy_text(p->>'unit') end;
    if v_unit is null or length(v_unit) not between 1 and 12 then return katsefet.err('invalid', 'unit'); end if;
    if coalesce(jsonb_typeof(p->'step'), 'null') <> 'null' and not katsefet.is_num(p->'step', 0.01, 1000) then return katsefet.err('invalid', 'step'); end if;
    if coalesce(jsonb_typeof(p->'min'), 'null') <> 'null' and not katsefet.is_num(p->'min', 0, 99999.99) then return katsefet.err('invalid', 'min'); end if;
    if coalesce(jsonb_typeof(p->'qty'), 'null') <> 'null' and not katsefet.is_num(p->'qty', 0, 99999.99) then return katsefet.err('invalid', 'qty'); end if;
    v_step := coalesce((p->>'step')::numeric, 1);
    v_min := coalesce((p->>'min')::numeric, 0);
    v_qty := (p->>'qty')::numeric;
    if exists (select 1 from katsefet.stock_items where (branch_id is null or branch_id = b.id) and cat = p->>'cat' and lower(name) = lower(v_name))
      then return katsefet.err('exists', 'name'); end if;
    if (select count(*) from katsefet.stock_items where branch_id = b.id) >= 200 then return katsefet.err('limit'); end if;
    insert into katsefet.stock_items(id, branch_id, cat, name, unit, step, min, ord)
      values (v_id, b.id, p->>'cat', v_name, v_unit, v_step, v_min, 10000 + (select count(*) from katsefet.stock_items where branch_id = b.id));
    insert into katsefet.stock(branch_id, item_id, qty, updated_by, updated_at) values (b.id, v_id, v_qty, m.name, now());
    insert into katsefet.stock_log(branch_id, item_id, by, kind, after) values (b.id, v_id, m.name, 'new', v_qty);
    perform katsefet.stock_changed(b, katsefet.sold_out(b.id));
    v_repeat := false;
  end if;
  select item into v_item from katsefet.stock_now(b.id) where id = v_id;
  return jsonb_build_object('item', v_item, 'repeat', v_repeat, 'now', katsefet.ms(clock_timestamp()));
end $$;

-- One day by the clock of Israel, 'YYYY-MM-DD', of the last 90. null = today. What to prepare and to order is
-- the state of this moment, so another day has null there.
create or replace function public.kz_stock_day(p_token text, p_day text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare m katsefet.manager_sessions := katsefet.manager(p_token); v_day date := katsefet.today(); v_a timestamptz; v_z timestamptz; r jsonb; v_now jsonb;
begin
  if m.branch_id is null then return katsefet.err('auth'); end if;
  if p_day is not null then
    begin
      if p_day !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then return katsefet.err('invalid', 'day'); end if;
      v_day := p_day::date;
    exception when others then return katsefet.err('invalid', 'day'); end;
    if v_day not between katsefet.today() - 89 and katsefet.today() then return katsefet.err('invalid', 'day'); end if;
  end if;
  v_a := v_day::timestamp at time zone 'Asia/Jerusalem';
  v_z := (v_day + 1)::timestamp at time zone 'Asia/Jerusalem';
  with l as materialized (select g.*, i.name, i.cat, i.unit from katsefet.stock_log g join katsefet.stock_items i on i.id = g.item_id
      where g.branch_id = m.branch_id and g.at >= v_a and g.at < v_z),
    q as (select * from l where kind in ('count','set','add','use','out','new','undo'))
  select jsonb_build_object('day', v_day, 'total', (select count(*) from l),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('at', katsefet.ms(at), 'by', by, 'id', item_id, 'name', name, 'cat', cat, 'unit', unit, 'kind', kind,
      'before', trim_scale(before), 'after', trim_scale(after)) order by at desc, id desc) from (select * from l order by at desc, id desc limit 1000) x), '[]'),
    'summary', jsonb_build_object(
      'people', coalesce((select jsonb_agg(jsonb_build_object('name', by, 'count', n, 'first', katsefet.ms(a), 'last', katsefet.ms(z)) order by z desc)
        from (select by, count(*) as n, min(at) as a, max(at) as z from l group by by) x), '[]'),
      -- ended = it was still out when the day ended, or is now
      'ranOut', coalesce((select jsonb_agg(jsonb_build_object('id', item_id, 'name', name, 'cat', cat, 'at', katsefet.ms(at), 'by', by,
        'ended', (select after from q z where z.item_id = x.item_id order by z.at desc, z.id desc limit 1) is not distinct from 0) order by at)
        from (select distinct on (item_id) * from q where after = 0 and before is distinct from 0 order by item_id, at desc, id desc) x), '[]'),
      'prepared', coalesce((select jsonb_agg(jsonb_build_object('id', item_id, 'name', name, 'cat', cat, 'unit', unit, 'qty', trim_scale(n)) order by cat, name)
        from (select item_id, name, cat, unit, sum(coalesce(after, 0) - coalesce(before, 0)) as n from l where kind in ('add', 'undo') group by 1, 2, 3, 4) x where n > 0), '[]'))) into r;
  if v_day = katsefet.today() then
    select jsonb_build_object('prepare', coalesce(jsonb_agg(item order by ord) filter (where cat in ('flavor','topping')), '[]'),
      'order', coalesce(jsonb_agg(item order by ord) filter (where cat in ('cup','raw')), '[]')) into v_now
      from katsefet.stock_now(m.branch_id) where need > 0 and not hidden;
  else v_now := '{"prepare":null,"order":null}'; end if;
  return jsonb_set(r, '{summary}', (r->'summary') || v_now) || jsonb_build_object('now', katsefet.ms(clock_timestamp()));
end $$;

/* ---------- the shift tools: only with a manager's token ---------- */

-- The working day of the shift tools: day D runs from D 04:00 to D+1 04:00 by the clock of Israel, because a branch closes after midnight.
-- The hour is written here only. Orders, their numbers and kz_stock_day keep the calendar day.
create or replace function katsefet.shift_from() returns interval
language sql immutable set search_path = '' as $$ select interval '4 hours' $$;

create or replace function katsefet.shift_day(p timestamptz default now()) returns date
language sql stable set search_path = '' as $$ select ((p at time zone 'Asia/Jerusalem') - katsefet.shift_from())::date $$;

create or replace function katsefet.shift_start(p_day date) returns timestamptz
language sql stable set search_path = '' as $$ select (p_day + katsefet.shift_from()) at time zone 'Asia/Jerusalem' $$;

-- Every change of the shift tools ends with this. The board, the stock screen and the shift tools share a topic.
create or replace function katsefet.shift_changed(b katsefet.branches) returns void
language plpgsql set search_path = '' as $$
begin
  update katsefet.branches set shift_rev = shift_rev + 1 where id = b.id;
  perform katsefet.signal('kz-board-' || b.topic);
end $$;

-- Only grows. Of two answers the one with the higher number is newer, so an old answer on its way never takes a change back.
create or replace function katsefet.shift_seq(p_branch text) returns bigint
language sql stable set search_path = '' as $$ select rev + stock_rev + shift_rev from katsefet.branches where id = p_branch $$;

-- The shift of a moment. Morning is 08:45 to 17:00 and night 17:00 to 01:00, but every moment of the working day belongs to one of them:
-- before 17:00 = morning, from then until the day ends = night. The hour is written here only.
create or replace function katsefet.shift_of(p timestamptz) returns text
language sql stable set search_path = '' as $$
  select case when p < (katsefet.shift_day(p) + time '17:00') at time zone 'Asia/Jerusalem' then 'morning' else 'night' end $$;

-- The request id of a write, or null when it is not one.
create or replace function katsefet.shift_request(p jsonb) returns text
language sql immutable set search_path = '' as $$
  select case when jsonb_typeof(p->'requestId') = 'string' and p->>'requestId' ~ '^[A-Za-z0-9-]{20,64}$' then p->>'requestId' end $$;

/* ==6 TASKS== */
-- The preparations of now, and those that were done today. need > 0 = open, unless it was marked done without a change of the stock,
-- today, and the stock of the item did not change since. need = 0 = done, seen only when somebody was on it or marked it today.
create or replace function katsefet.shift_preps_now(p_branch text)
  returns table(item_id text, ord int, worker text, done boolean, undo boolean, need numeric, qty numeric, item jsonb)
language sql stable set search_path = '' as $$
  with a as (select n.id, n.ord, n.need, n.item, s.qty, s.updated_at as stock_now_at, p.worker, p.kept, p.before, p.stock_at, p.done_at, katsefet.shift_day(p.done_at) = katsefet.shift_day() as fresh,
      coalesce(p.done_at, case when p.worker is not null then greatest(p.updated_at, s.updated_at) end) as ended
    from katsefet.stock_now(p_branch) n join katsefet.stock s on s.branch_id = p_branch and s.item_id = n.id
    left join katsefet.shift_preps p on p.branch_id = p_branch and p.item_id = n.id
    where n.cat in ('flavor','topping') and not n.hidden and s.qty is not null),
  d as (select a.*, need <= 0 or coalesce(fresh and kept and stock_at = stock_now_at, false) as is_done from a)
  select id, d.ord, case when done_at is null or fresh then d.worker end, is_done,
    is_done and coalesce(fresh and stock_at = stock_now_at and (kept or before is not null), false), d.need, d.qty, d.item
  from d where d.need > 0 or katsefet.shift_day(ended) = katsefet.shift_day() $$;

-- A preparation that somebody was on and is not needed any more is written down as done, so that this worker is not
-- on the item the next time. Changes nothing that a screen shows.
create or replace function katsefet.shift_settle(p_branch text) returns void
language plpgsql set search_path = '' as $$
begin
  if not exists (select 1 from katsefet.shift_preps where branch_id = p_branch and done_at is null) then return; end if;
  perform 1 from katsefet.branches where id = p_branch for update;
  delete from katsefet.shift_preps p using katsefet.stock_now(p_branch) n join katsefet.stock s on s.branch_id = p_branch and s.item_id = n.id
    where p.branch_id = p_branch and p.item_id = n.id and p.done_at is null and (n.hidden or s.qty is null or (n.need <= 0 and p.worker is null));
  update katsefet.shift_preps p set done_at = greatest(p.updated_at, s.updated_at), done_by = null, kept = false, before = null, stock_at = null
    from katsefet.stock_now(p_branch) n join katsefet.stock s on s.branch_id = p_branch and s.item_id = n.id
    where p.branch_id = p_branch and p.item_id = n.id and p.done_at is null and n.need <= 0;
end $$;

-- All the tasks a screen shows: the open ones, the preparations, and what was done today.
-- {id, kind: 'task', text, area, worker, done, undo, old: from an earlier day}
-- {id: 'stock:<item id>', kind: 'prep', text, item, name, unit, need, qty, state, worker, done, undo}
create or replace function katsefet.shift_tasks_now(p_branch text) returns jsonb
language sql stable set search_path = '' as $$
  select coalesce((select jsonb_agg(jsonb_build_object('id', id, 'kind', 'task', 'text', text, 'area', area, 'worker', worker,
      'done', done_at is not null, 'undo', done_at is not null, 'old', katsefet.shift_day(created_at) < katsefet.shift_day()) order by created_at, id)
    from katsefet.shift_tasks where branch_id = p_branch and (done_at is null or katsefet.shift_day(done_at) = katsefet.shift_day())), '[]')
  || coalesce((select jsonb_agg(jsonb_build_object('id', 'stock:' || item_id, 'kind', 'prep', 'text', 'להכין עוד ' || (item->>'name'), 'item', item_id,
      'name', item->'name', 'unit', item->'unit', 'need', trim_scale(need), 'qty', trim_scale(qty), 'state', item->'state',
      'worker', worker, 'done', done, 'undo', undo) order by ord)
    from katsefet.shift_preps_now(p_branch)), '[]') $$;

-- The last names that were used, for one tap.
create or replace function katsefet.shift_workers(p_branch text) returns jsonb
language sql stable set search_path = '' as $$
  select coalesce(jsonb_agg(worker order by worker), '[]') from (select worker from
    (select worker, updated_at from katsefet.shift_tasks where branch_id = p_branch union all select worker, updated_at from katsefet.shift_preps where branch_id = p_branch) x
    where worker is not null and updated_at > now() - interval '14 days' group by worker order by max(updated_at) desc, worker limit 12) y $$;
/* ==/6== */

/* ==7 CHECK== helpers */
-- Both shifts go over the same six things, in the same order. They are written once, here, and every list has its own marks.
create or replace function katsefet.check_items() returns table(id text, list text, name text, ord int)
language sql immutable set search_path = '' as $$
  select l.list || ':' || i.id, l.list, i.name, l.n * 10 + i.n
  from (values ('open', 0), ('close', 1)) l(list, n), (values ('low', 'בדיקה מהירה של פריטים נמוכים', 1), ('orders', 'סגירת הזמנות', 2),
    ('count', 'ספירת סגירה', 3), ('display', 'ויטרינה', 4), ('cash', 'קופה', 5), ('clean', 'ניקיון', 6)) i(id, name, n) $$;

-- The lists of a branch on a day: {day, items: [{id, list: 'open' | 'close', name, done, by, at}]}.
create or replace function katsefet.shift_check_day(p_branch text, p_day date) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object('day', p_day, 'items', jsonb_agg(jsonb_build_object('id', i.id, 'list', i.list, 'name', i.name,
    'done', c.item is not null, 'by', c.done_by, 'at', katsefet.ms(c.done_at)) order by i.ord))
  from katsefet.check_items() i left join katsefet.shift_checks c on c.branch_id = p_branch and c.day = p_day and c.item = i.id $$;

-- Text of several lines: each line as tidy_text makes it, at most one empty line in a row.
create or replace function katsefet.tidy_lines(p text) returns text
language sql immutable set search_path = '' as $$
  select btrim(regexp_replace(coalesce(string_agg(katsefet.tidy_text(l), E'\n' order by n), ''), '\n{3,}', E'\n\n', 'g'), E'\n')
  from regexp_split_to_table(p, '\r\n|[\r\n\u2028\u2029]') with ordinality t(l, n) $$;

-- What a handover says by itself, from the state of this moment: {tasks: the open ones, checks: not marked today, out, order}.
create or replace function katsefet.shift_hand_content(p_branch text) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'tasks', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('text', t->'text', 'worker', t->'worker', 'need', t->'need', 'unit', t->'unit')) order by n)
      from jsonb_array_elements(katsefet.shift_tasks_now(p_branch)) with ordinality x(t, n) where not (t->>'done')::boolean), '[]'),
    'checks', coalesce((select jsonb_agg(jsonb_build_object('list', c->'list', 'name', c->'name') order by n)
      from jsonb_array_elements(katsefet.shift_check_day(p_branch, katsefet.shift_day())->'items') with ordinality x(c, n) where not (c->>'done')::boolean), '[]'),
    'out', coalesce(jsonb_agg(item->'name' order by ord) filter (where item->>'state' = 'out'), '[]'),
    'order', coalesce(jsonb_agg(jsonb_build_object('name', item->'name', 'need', item->'need', 'unit', item->'unit') order by ord)
      filter (where need > 0 and cat not in ('flavor','topping')), '[]'))
  from katsefet.stock_now(p_branch) where not hidden $$;

-- The last ones, new first: {id, by, at, shift, mine: written in this login, content, note, readBy, readAt}.
create or replace function katsefet.shift_hands_now(p_branch text, p_session bytea) returns jsonb
language sql stable set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'by', by, 'at', katsefet.ms(at), 'shift', shift, 'mine', session_hash = p_session, 'content', content, 'note', note,
    'readBy', read_by, 'readAt', katsefet.ms(read_at)) order by at desc, id), '[]')
  from (select * from katsefet.shift_handovers where branch_id = p_branch order by at desc, id limit 5) h $$;

-- For managers only: {open, state, by, at}. by and at = the last opening or closing, null when it is not known.
create or replace function katsefet.shift_open_now(p_branch text) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object('open', state <> 'closed', 'state', state, 'by', state_by, 'at', katsefet.ms(state_at)) from katsefet.branches where id = p_branch $$;
/* ==/7== */

-- An open task is never deleted by itself.
create or replace function katsefet.shift_clean() returns void
language plpgsql set search_path = '' as $$
begin
  delete from katsefet.shift_requests where at < now() - interval '7 days';
  delete from katsefet.shift_tasks where done_at < now() - interval '91 days';
  delete from katsefet.shift_preps where done_at < now() - interval '91 days';
  delete from katsefet.shift_checks where day < katsefet.shift_day() - 91;
  delete from katsefet.shift_handovers where at < now() - interval '91 days';
end $$;

-- What the shift tools show now. With p_rev of the last answer, an unchanged state is answered in a few bytes.
create or replace function public.kz_shift(p_token text, p_rev text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare m katsefet.manager_sessions := katsefet.manager(p_token); b katsefet.branches; v_rev text;
begin
  select * into b from katsefet.branches where id = m.branch_id;
  if not found then return katsefet.err('auth'); end if;
  v_rev := concat_ws('-', b.rev, b.stock_rev, b.shift_rev, katsefet.waiting(b.id), to_char(katsefet.shift_day(), 'YYYYMMDD'));
  if v_rev = p_rev then return jsonb_build_object('same', true, 'now', katsefet.ms(clock_timestamp())); end if;
  perform katsefet.shift_settle(b.id);
  return jsonb_build_object('day', katsefet.shift_day(), 'name', m.name,
    'tasks', katsefet.shift_tasks_now(b.id), 'workers', katsefet.shift_workers(b.id),
    'check', katsefet.shift_check_day(b.id, katsefet.shift_day()), 'handover', katsefet.shift_hands_now(b.id, m.token_hash), -- ==7 CHECK==
    'open', katsefet.shift_open_now(b.id),
    'seq', b.rev + b.stock_rev + b.shift_rev, 'topic', 'kz-board-' || b.topic, 'rev', v_rev, 'now', katsefet.ms(clock_timestamp()));
end $$;

/* ==6 TASKS== */
-- p = {requestId, action, id, ...}. Of a task that a manager wrote: 'add' {text, area, worker}, 'edit' {any of text, area, worker}, 'delete'.
-- Of every task: 'assign' {worker}, null = nobody. 'done', 'undo'. A preparation takes 'done' with {add, seen} too: what was prepared goes into
-- the stock, once, and seen is the quantity that the manager saw. Another quantity by now = 'changed' and nothing happens.
-- When less than the need was prepared the task stays open with the rest. 'undo' takes such an addition back while the stock of the item did not change.
create or replace function public.kz_shift_task(p_token text, p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare m katsefet.manager_sessions := katsefet.manager(p_token); b katsefet.branches; t katsefet.shift_tasks; s record; r katsefet.shift_preps;
  v_req text; v_act text; v_id text; v_item text; v_text text; v_worker text; v_repeat boolean; v_any boolean := false; v_res jsonb; v_stock boolean := false;
begin
  select * into b from katsefet.branches where id = m.branch_id for update; -- one change at a time in a branch, also against the stock and kz_send
  if not found then return katsefet.err('auth'); end if;
  if p is null or jsonb_typeof(p) <> 'object' or octet_length(p::text) > 2000 then return katsefet.err('invalid'); end if;
  v_req := katsefet.shift_request(p);
  if v_req is null then return katsefet.err('invalid', 'requestId'); end if;
  v_act := p->>'action';
  if v_act is null or v_act not in ('add','edit','assign','done','undo','delete') then return katsefet.err('invalid', 'action'); end if;
  if v_act = 'add' then v_id := left(katsefet.keyed('task:' || b.id || ':' || v_req), 24); -- a repeated request finds its task
  elsif jsonb_typeof(p->'id') is distinct from 'string' then return katsefet.err('invalid', 'id');
  else v_id := p->>'id'; end if;
  if v_id like 'stock:%' then v_item := substr(v_id, 7); end if;
  if v_item is not null and v_act in ('edit','delete') then return katsefet.err('invalid', 'action'); end if;
  if p ? 'text' or v_act = 'add' then
    v_text := case when jsonb_typeof(p->'text') = 'string' then katsefet.tidy_text(p->>'text') end;
    if v_text is null or length(v_text) not between 2 and 60 then return katsefet.err('invalid', 'text'); end if;
  end if;
  if (p ? 'area' or v_act = 'add') and (jsonb_typeof(p->'area') is distinct from 'string' or p->>'area' not in ('cash','display','crepes','clean','other'))
    then return katsefet.err('invalid', 'area'); end if;
  if v_act = 'assign' and not p ? 'worker' then return katsefet.err('invalid', 'worker'); end if;
  if coalesce(jsonb_typeof(p->'worker'), 'null') <> 'null' then
    v_worker := case when jsonb_typeof(p->'worker') = 'string' then katsefet.tidy_text(p->>'worker') end;
    if v_worker is null or (v_worker <> '' and length(v_worker) not between 2 and 20) then return katsefet.err('invalid', 'worker'); end if;
    v_worker := nullif(v_worker, '');
  end if;
  if p ? 'add' then
    if v_act <> 'done' or v_item is null or not katsefet.is_num(p->'add', 0.01, 99999.99) then return katsefet.err('invalid', 'add'); end if;
    if not katsefet.is_num(p->'seen', 0, 99999.99) then return katsefet.err('invalid', 'seen'); end if;
  end if;

  v_repeat := exists (select 1 from katsefet.shift_requests where branch_id = b.id and request_hash = katsefet.hash(v_req));
  if not v_repeat then
    if v_act = 'add' then
      if (select count(*) from katsefet.shift_tasks where branch_id = b.id and done_at is null) >= 100
        or (select count(*) from katsefet.shift_tasks where branch_id = b.id and created_at > now() - interval '1 day') >= 300 then return katsefet.err('limit'); end if;
      insert into katsefet.shift_tasks(id, branch_id, text, area, worker, created_by) values (v_id, b.id, v_text, p->>'area', v_worker, m.name);
      v_any := true;

    elsif v_item is null then
      select * into t from katsefet.shift_tasks where id = v_id and branch_id = b.id and (done_at is null or katsefet.shift_day(done_at) = katsefet.shift_day());
      if not found then return katsefet.err('notfound', 'id'); end if;
      if v_act = 'delete' then
        delete from katsefet.shift_tasks where id = t.id;
        v_any := true;
      elsif v_act = 'done' then
        update katsefet.shift_tasks set done_at = now(), done_by = m.name where id = t.id and done_at is null;
        v_any := found;
      elsif v_act = 'undo' then
        update katsefet.shift_tasks set done_at = null, done_by = null where id = t.id and done_at is not null;
        v_any := found;
      else
        v_text := coalesce(v_text, t.text);
        if not p ? 'worker' then v_worker := t.worker; end if;
        update katsefet.shift_tasks set text = v_text, area = coalesce(p->>'area', area), worker = v_worker, updated_at = now()
          where id = t.id and (text, area, worker) is distinct from (v_text, coalesce(p->>'area', area), v_worker);
        v_any := found;
      end if;

    else
      perform katsefet.shift_settle(b.id);
      select * into s from katsefet.shift_preps_now(b.id) where item_id = v_item;
      if not found then return katsefet.err('notfound', 'id'); end if;
      if v_act = 'undo' and s.done and not s.undo then return katsefet.err('changed'); end if;
      if p ? 'add' and (s.done or s.qty <> (p->>'seen')::numeric) then return katsefet.err('changed'); end if; -- two tablets never add the same preparation
      -- a row of an earlier need starts again
      insert into katsefet.shift_preps(branch_id, item_id) values (b.id, v_item) on conflict do nothing;
      if not s.done then
        update katsefet.shift_preps set worker = s.worker, done_at = null, done_by = null, kept = false, before = null, stock_at = null where branch_id = b.id and item_id = v_item;
      end if;
      select * into r from katsefet.shift_preps where branch_id = b.id and item_id = v_item;
      if v_act = 'assign' then
        update katsefet.shift_preps set worker = v_worker, updated_at = now() where branch_id = b.id and item_id = v_item and worker is distinct from v_worker;
        v_any := found;
      elsif v_act = 'done' and not s.done then
        if p ? 'add' then -- the existing way into the stock, with its log and its signals
          v_res := public.kz_stock_set(p_token, jsonb_build_object('requestId', left(katsefet.keyed('shift:' || b.id || ':' || v_req), 32), 'kind', 'update',
            'changes', jsonb_build_array(jsonb_build_object('id', v_item, 'add', p->'add'))));
          if v_res ? 'error' then return v_res; end if;
          v_stock := true;
        end if;
        if not v_stock or not exists (select 1 from katsefet.stock_now(b.id) where id = v_item and need > 0) then
          update katsefet.shift_preps set done_at = now(), done_by = m.name, kept = not v_stock, before = case when v_stock then s.qty end,
            stock_at = (select updated_at from katsefet.stock where branch_id = b.id and item_id = v_item) where branch_id = b.id and item_id = v_item;
        end if;
        v_any := true;
      elsif v_act = 'undo' and s.done then
        if r.before is not null then
          v_res := public.kz_stock_set(p_token, jsonb_build_object('requestId', left(katsefet.keyed('shift:' || b.id || ':' || v_req), 32), 'kind', 'undo',
            'changes', jsonb_build_array(jsonb_build_object('id', v_item, 'qty', r.before))));
          if v_res ? 'error' then return v_res; end if;
          v_stock := true;
        end if;
        update katsefet.shift_preps set done_at = null, done_by = null, kept = false, before = null, stock_at = null, updated_at = now() where branch_id = b.id and item_id = v_item;
        v_any := true;
      end if;
    end if;
    insert into katsefet.shift_requests(branch_id, request_hash) values (b.id, katsefet.hash(v_req));
    if v_any then perform katsefet.shift_changed(b); end if;
    perform katsefet.shift_clean();
  end if;
  return jsonb_build_object('id', v_id, 'tasks', katsefet.shift_tasks_now(b.id), 'workers', katsefet.shift_workers(b.id), 'seq', katsefet.shift_seq(b.id),
    'repeat', v_repeat, 'now', katsefet.ms(clock_timestamp()))
    || case when p ? 'add' or v_stock then jsonb_build_object('items', (select jsonb_agg(item) from katsefet.stock_now(b.id) where id = v_item)) else '{}'::jsonb end;
end $$;
/* ==/6== */

/* ==7 CHECK== */
-- p = {requestId, id: an item, done, day: the day of the list on the screen}. A mark that was made before the day changed and arrives after it
-- belongs to its own day, so yesterday is taken too. The first mark stays: a second tablet does not change its name and time.
create or replace function public.kz_shift_check(p_token text, p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare m katsefet.manager_sessions := katsefet.manager(p_token); b katsefet.branches; v_req text; v_id text; v_day date; v_repeat boolean; v_any boolean;
begin
  select * into b from katsefet.branches where id = m.branch_id for update;
  if not found then return katsefet.err('auth'); end if;
  if p is null or jsonb_typeof(p) <> 'object' or octet_length(p::text) > 1000 then return katsefet.err('invalid'); end if;
  v_req := katsefet.shift_request(p);
  if v_req is null then return katsefet.err('invalid', 'requestId'); end if;
  select id into v_id from katsefet.check_items() where id = p->>'id' and jsonb_typeof(p->'id') = 'string';
  if v_id is null then return katsefet.err('invalid', 'id'); end if;
  if jsonb_typeof(p->'done') is distinct from 'boolean' then return katsefet.err('invalid', 'done'); end if;
  select d into v_day from unnest(array[katsefet.shift_day(), katsefet.shift_day() - 1]) d where to_char(d, 'YYYY-MM-DD') = p->>'day';
  if v_day is null then return katsefet.err('invalid', 'day'); end if;
  v_repeat := exists (select 1 from katsefet.shift_requests where branch_id = b.id and request_hash = katsefet.hash(v_req));
  if not v_repeat then
    if (p->>'done')::boolean then insert into katsefet.shift_checks(branch_id, day, item, done_by) values (b.id, v_day, v_id, m.name) on conflict do nothing;
    else delete from katsefet.shift_checks where branch_id = b.id and day = v_day and item = v_id; end if;
    v_any := found;
    insert into katsefet.shift_requests(branch_id, request_hash) values (b.id, katsefet.hash(v_req));
    if v_any then perform katsefet.shift_changed(b); end if;
    perform katsefet.shift_clean();
  end if;
  return jsonb_build_object('id', v_id, 'check', katsefet.shift_check_day(b.id, katsefet.shift_day()), 'seq', katsefet.shift_seq(b.id),
    'repeat', v_repeat, 'now', katsefet.ms(clock_timestamp()));
end $$;

-- Opens or closes the branch for orders: p = {requestId, open: true | false, sure}. The load numbers stay, so a branch with extra minutes opens as busy.
-- Closing while orders are still on the board changes nothing and answers {error: 'orders', count}, until it is sent with sure: true.
-- That answer does not use up the requestId. The branch is already in this state = no change, and the name and time of the first one stay.
create or replace function public.kz_shift_open(p_token text, p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare m katsefet.manager_sessions := katsefet.manager(p_token); b katsefet.branches; v_req text; v_open boolean; v_repeat boolean; v_count int;
begin
  select * into b from katsefet.branches where id = m.branch_id for update; -- also against an order that is being sent
  if not found then return katsefet.err('auth'); end if;
  if p is null or jsonb_typeof(p) <> 'object' or octet_length(p::text) > 1000 then return katsefet.err('invalid'); end if;
  v_req := katsefet.shift_request(p);
  if v_req is null then return katsefet.err('invalid', 'requestId'); end if;
  if jsonb_typeof(p->'open') is distinct from 'boolean' then return katsefet.err('invalid', 'open'); end if;
  if jsonb_typeof(p->'sure') not in ('boolean', 'null') then return katsefet.err('invalid', 'sure'); end if;
  v_open := (p->>'open')::boolean;
  v_repeat := exists (select 1 from katsefet.shift_requests where branch_id = b.id and request_hash = katsefet.hash(v_req));
  if not v_repeat then
    if v_open <> (b.state <> 'closed') then
      if not v_open and not coalesce((p->>'sure')::boolean, false) then
        select count(*) into v_count from katsefet.orders where branch_id = b.id and status in ('new','prep','ready') and created_at > now() - interval '6 hours';
        if v_count > 0 then return katsefet.err('orders') || jsonb_build_object('count', v_count); end if;
      end if;
      update katsefet.branches set state = case when not v_open then 'closed' when extra_minutes > 0 then 'busy' else 'open' end,
        state_by = m.name, state_at = clock_timestamp() where id = b.id;
      perform katsefet.changed(b);
      perform katsefet.shift_changed(b);
    end if;
    insert into katsefet.shift_requests(branch_id, request_hash) values (b.id, katsefet.hash(v_req));
    perform katsefet.shift_clean();
  end if;
  return jsonb_build_object('open', katsefet.shift_open_now(b.id), 'seq', katsefet.shift_seq(b.id), 'repeat', v_repeat, 'now', katsefet.ms(clock_timestamp()));
end $$;

-- p = {requestId, action: 'write', note: up to 1000 characters, may be empty, shift: 'morning' | 'night' or nothing} or
-- {requestId, action: 'read', id}. The rest of a handover is
-- filled in here. The first reader stays, and the login that wrote it cannot read it for the next shift.
create or replace function public.kz_shift_hand(p_token text, p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare m katsefet.manager_sessions := katsefet.manager(p_token); b katsefet.branches; h katsefet.shift_handovers; v_req text; v_act text; v_id text; v_note text;
  v_repeat boolean; v_any boolean := false;
begin
  select * into b from katsefet.branches where id = m.branch_id for update; -- also against the stock and the orders: the picture is of one moment
  if not found then return katsefet.err('auth'); end if;
  if p is null or jsonb_typeof(p) <> 'object' or octet_length(p::text) > 8000 then return katsefet.err('invalid'); end if;
  v_req := katsefet.shift_request(p);
  if v_req is null then return katsefet.err('invalid', 'requestId'); end if;
  v_act := p->>'action';
  if v_act is null or v_act not in ('write','read') then return katsefet.err('invalid', 'action'); end if;
  if v_act = 'write' then
    v_id := left(katsefet.keyed('hand:' || b.id || ':' || v_req), 24); -- a repeated request finds its handover
    if jsonb_typeof(p->'note') is distinct from 'string' then return katsefet.err('invalid', 'note'); end if;
    v_note := katsefet.tidy_lines(p->>'note');
    if length(v_note) > 1000 then return katsefet.err('invalid', 'note'); end if;
    if jsonb_typeof(p->'shift') <> 'null' and p->'shift' not in ('"morning"', '"night"') then return katsefet.err('invalid', 'shift'); end if;
  elsif jsonb_typeof(p->'id') is distinct from 'string' then return katsefet.err('invalid', 'id');
  else v_id := p->>'id'; end if;
  v_repeat := exists (select 1 from katsefet.shift_requests where branch_id = b.id and request_hash = katsefet.hash(v_req));
  if not v_repeat then
    if v_act = 'write' then
      if (select count(*) from katsefet.shift_handovers where branch_id = b.id and at > now() - interval '1 day') >= 20 then return katsefet.err('limit'); end if;
      perform katsefet.shift_settle(b.id);
      insert into katsefet.shift_handovers(id, branch_id, at, by, session_hash, content, note, shift)
        values (v_id, b.id, clock_timestamp(), m.name, m.token_hash, katsefet.shift_hand_content(b.id), v_note, p->>'shift');
      v_any := true;
    else
      select * into h from katsefet.shift_handovers where id = v_id and branch_id = b.id;
      if not found then return katsefet.err('notfound', 'id'); end if;
      if h.session_hash = m.token_hash then return katsefet.err('invalid', 'id'); end if;
      update katsefet.shift_handovers set read_by = m.name, read_at = clock_timestamp() where id = v_id and read_at is null;
      v_any := found;
    end if;
    insert into katsefet.shift_requests(branch_id, request_hash) values (b.id, katsefet.hash(v_req));
    if v_any then perform katsefet.shift_changed(b); end if;
    perform katsefet.shift_clean();
  end if;
  return jsonb_build_object('id', v_id, 'handover', katsefet.shift_hands_now(b.id, m.token_hash), 'seq', katsefet.shift_seq(b.id),
    'repeat', v_repeat, 'now', katsefet.ms(clock_timestamp()));
end $$;
/* ==/7== */
/* ==8 DAY== */
-- The summary of a working day, 'YYYY-MM-DD', of the last 90. null = the one that is running. Never a name, a phone or a note of a customer.
-- Cancelled orders are only in their own number. products counts units, flavors how often a flavour was chosen, times the units.
-- today: false = a day that has ended. Its tasks are those that a manager wrote: preparations are the stock of this moment and have no past.
-- used: false = the shift tools were not in use yet, so nothing is known of its tasks and lists. marked: false = nothing was marked in the lists.
create or replace function public.kz_shift_day(p_token text, p_day text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare m katsefet.manager_sessions := katsefet.manager(p_token); v_now date := katsefet.shift_day(); v_day date := v_now; v_a timestamptz; v_z timestamptz;
  r jsonb; v_tasks jsonb; v_marked boolean; v_used boolean;
begin
  if m.branch_id is null then return katsefet.err('auth'); end if;
  if p_day is not null then
    begin
      if p_day !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then return katsefet.err('invalid', 'day'); end if;
      v_day := p_day::date;
    exception when others then return katsefet.err('invalid', 'day'); end;
    if v_day not between v_now - 89 and v_now then return katsefet.err('invalid', 'day'); end if;
  end if;
  v_a := katsefet.shift_start(v_day);
  v_z := katsefet.shift_start(v_day + 1);
  with o as materialized (select * from katsefet.orders where branch_id = m.branch_id and created_at >= v_a and created_at < v_z),
    i as materialized (select e, (e->>'qty')::int as qty from o, jsonb_array_elements(o.items) e where status <> 'cancelled'),
    p as (select e->>'name' as name, sum(qty)::int as n from i group by 1 order by n desc, name limit 5),
    f as (select regexp_replace(x, '^שכבה (תחתונה|עליונה): ', '') as name, sum(qty)::int as n from i, jsonb_array_elements_text(e->'flavors') x group by 1 order by n desc, name limit 5),
    h as (select extract(hour from created_at at time zone 'Asia/Jerusalem')::int as hour, count(*)::int as n, min(created_at) as at from o where status <> 'cancelled' group by 1),
    l as materialized (select * from katsefet.stock_log where branch_id = m.branch_id and at >= v_a and at < v_z and kind in ('count','set','add','use','out','new','undo')),
    x as (select distinct on (item_id) * from l where after = 0 and before is distinct from 0 order by item_id, at desc, id desc)
  select jsonb_build_object('orders', (select count(*) from o where status <> 'cancelled'), 'cancelled', (select count(*) from o where status = 'cancelled'),
    'shifts', (select jsonb_build_object('morning', count(*) filter (where katsefet.shift_of(created_at) = 'morning'),
      'night', count(*) filter (where katsefet.shift_of(created_at) = 'night')) from o where status <> 'cancelled'),
    'products', coalesce((select jsonb_agg(jsonb_build_object('name', name, 'count', n) order by n desc, name) from p), '[]'),
    'flavors', coalesce((select jsonb_agg(jsonb_build_object('name', name, 'count', n) order by n desc, name) from f), '[]'),
    'hours', coalesce((select jsonb_agg(jsonb_build_object('hour', hour, 'count', n) order by at) from h), '[]'),
    -- ended = it was still out when the day ended, or is now
    'ranOut', coalesce((select jsonb_agg(jsonb_build_object('name', s.name, 'at', katsefet.ms(x.at), 'by', x.by,
      'ended', (select after from l where l.item_id = x.item_id order by l.at desc, l.id desc limit 1) is not distinct from 0) order by x.at, s.name)
      from x join katsefet.stock_items s on s.id = x.item_id), '[]')) into r;
  if v_day = v_now then
    select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('text', t->'text', 'worker', t->'worker', 'need', t->'need', 'unit', t->'unit')) order by n) into v_tasks
      from jsonb_array_elements(katsefet.shift_tasks_now(m.branch_id)) with ordinality x(t, n) where not (t->>'done')::boolean;
  else
    select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('text', text, 'worker', worker)) order by created_at, id) into v_tasks
      from katsefet.shift_tasks where branch_id = m.branch_id and created_at < v_z and (done_at is null or done_at >= v_z);
  end if;
  v_marked := exists (select 1 from katsefet.shift_checks where branch_id = m.branch_id and day = v_day);
  v_used := v_day = v_now or v_marked or exists (select 1 from katsefet.shift_checks where branch_id = m.branch_id and day < v_day)
    or exists (select 1 from katsefet.shift_tasks where branch_id = m.branch_id and created_at < v_z)
    or exists (select 1 from katsefet.shift_handovers where branch_id = m.branch_id and at < v_z);
  return r || jsonb_build_object('day', v_day, 'today', v_day = v_now, 'used', v_used, 'marked', v_marked, 'tasks', coalesce(v_tasks, '[]'),
    'checks', (select coalesce(jsonb_agg(jsonb_build_object('list', c->'list', 'name', c->'name') order by n), '[]')
      from jsonb_array_elements(katsefet.shift_check_day(m.branch_id, v_day)->'items') with ordinality x(c, n) where not (c->>'done')::boolean),
    'now', katsefet.ms(clock_timestamp()));
end $$;
/* ==/8== */

/* ---------- who may do what ---------- */

revoke all on schema katsefet from public, anon, authenticated, service_role;
revoke all on all tables in schema katsefet from public, anon, authenticated, service_role;
revoke all on all sequences in schema katsefet from public, anon, authenticated, service_role;
revoke all on all functions in schema katsefet from public, anon, authenticated, service_role;

revoke all on function public.kz_branch(text), public.kz_send(jsonb), public.kz_order(text), public.kz_login(text, text),
  public.kz_logout(text), public.kz_board(text, text), public.kz_status(text, text, text), public.kz_set(text, jsonb),
  public.kz_stock_login(text, text, text), public.kz_stock_logout(text), public.kz_stock(text, text),
  public.kz_stock_set(text, jsonb), public.kz_stock_add(text, jsonb), public.kz_stock_day(text, text),
  public.kz_shift(text, text), public.kz_shift_task(text, jsonb),
  public.kz_shift_check(text, jsonb), public.kz_shift_open(text, jsonb), public.kz_shift_hand(text, jsonb), public.kz_shift_day(text, text)
  from public, anon, authenticated, service_role;
grant usage on schema public to anon;
grant execute on function public.kz_branch(text), public.kz_send(jsonb), public.kz_order(text), public.kz_login(text, text),
  public.kz_logout(text), public.kz_board(text, text), public.kz_status(text, text, text), public.kz_set(text, jsonb),
  public.kz_stock_login(text, text, text), public.kz_stock_logout(text), public.kz_stock(text, text),
  public.kz_stock_set(text, jsonb), public.kz_stock_add(text, jsonb), public.kz_stock_day(text, text),
  public.kz_shift(text, text), public.kz_shift_task(text, jsonb),
  public.kz_shift_check(text, jsonb), public.kz_shift_open(text, jsonb), public.kz_shift_hand(text, jsonb), public.kz_shift_day(text, text) to anon;

/* ==9 MANAGER== */
-- Sales at the counter, written down by the staff. Not orders: no name, phone, number or place on the board, and no stock is taken off, as with an order.
create table if not exists katsefet.counter_sales(
  id uuid primary key default gen_random_uuid(),
  branch_id text not null references katsefet.branches(id),
  created_at timestamptz not null default now(),
  items jsonb not null, -- as in orders.items, without notes
  total int not null check (total between 1 and 2000000), -- agorot
  request_hash bytea not null unique,
  voided_at timestamptz -- taken back as a mistake: in no sum
);
create index if not exists counter_sales_branch on katsefet.counter_sales(branch_id, created_at);
alter table katsefet.counter_sales enable row level security;
revoke all on katsefet.counter_sales from public, anon, authenticated, service_role;

-- p = {requestId, items}. Any employee with the code of the branch, also when it takes no orders from the site. The total is counted here.
-- A repeated requestId gives the same sale. A manager's screen refreshes by the signal of the shift, the board has no new order.
create or replace function public.kz_sale(p_token text, p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare b katsefet.branches; c katsefet.counter_sales; v_items jsonb; v_total bigint; v_hash bytea;
begin
  select * into b from katsefet.branches where id = katsefet.staff(p_token) for update;
  if not found then return katsefet.err('auth'); end if;
  if p is null or jsonb_typeof(p) <> 'object' or octet_length(p::text) > 20000 then return katsefet.err('invalid'); end if;
  if jsonb_typeof(p->'requestId') is distinct from 'string' or p->>'requestId' !~ '^[A-Za-z0-9-]{20,64}$' then return katsefet.err('invalid', 'requestId'); end if;
  v_hash := katsefet.hash('sale:' || b.id || ':' || (p->>'requestId'));
  select * into c from katsefet.counter_sales where request_hash = v_hash;
  if not found then
    v_items := katsefet.tidy_items(p->'items');
    if v_items is null then return katsefet.err('invalid', 'items'); end if;
    select jsonb_agg(i - 'note' order by n), sum((i->>'qty')::bigint * (i->>'price')::bigint) into v_items, v_total from jsonb_array_elements(v_items) with ordinality t(i, n);
    if v_total not between 1 and 2000000 then return katsefet.err('invalid', 'total'); end if;
    if (select count(*) from katsefet.counter_sales where branch_id = b.id and created_at > now() - interval '10 minutes') >= 150 then return katsefet.err('limit'); end if;
    insert into katsefet.counter_sales(branch_id, items, total, request_hash) values (b.id, v_items, v_total, v_hash) returning * into c;
    perform katsefet.shift_changed(b);
  end if;
  return jsonb_build_object('key', c.id, 'total', c.total, 'at', katsefet.ms(c.created_at), 'voided', c.voided_at is not null, 'now', katsefet.ms(clock_timestamp()));
end $$;

-- Takes back a sale of the own branch, up to 10 minutes after it. The row stays and the manager sees how many there were.
create or replace function public.kz_sale_void(p_token text, p_key text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare b katsefet.branches; c katsefet.counter_sales;
begin
  select * into b from katsefet.branches where id = katsefet.staff(p_token) for update;
  if not found then return katsefet.err('auth'); end if;
  if p_key is null or p_key !~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then return katsefet.err('notfound'); end if;
  select * into c from katsefet.counter_sales where id = p_key::uuid and branch_id = b.id;
  if not found then return katsefet.err('notfound'); end if;
  if c.voided_at is null then
    if c.created_at < now() - interval '10 minutes' then return katsefet.err('late'); end if;
    update katsefet.counter_sales set voided_at = now() where id = c.id;
    perform katsefet.shift_changed(b);
  end if;
  return jsonb_build_object('key', c.id, 'voided', true, 'now', katsefet.ms(clock_timestamp()));
end $$;
revoke all on function public.kz_sale(text, jsonb), public.kz_sale_void(text, text) from public, anon, authenticated, service_role;
grant execute on function public.kz_sale(text, jsonb), public.kz_sale_void(text, text) to anon;

-- Sales of the running working day and of the week from Sunday, for the manager's tab. The branch is that of the login. The days, the top lists and
-- what ran out are counted as in kz_shift_day. prev = the same stretch a week earlier, up to the same weekday and hour by the clock on the wall.
-- Money is in agorot. avg null = no sales. Orders of the site and sales at the counter together, split tells them apart: "orders" is the number of both.
-- Cancelled orders and voided sales are only in their own numbers. out = the item is out at this moment.
create or replace function public.kz_shift_sum(p_token text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare m katsefet.manager_sessions := katsefet.manager(p_token); v_now timestamptz := now(); v_day date := katsefet.shift_day(v_now);
  v_from date; v_a timestamptz; v_z timestamptz; v_pa timestamptz; v_pz timestamptz; k text; v_x jsonb; r jsonb := '{}';
begin
  if m.branch_id is null then return katsefet.err('auth'); end if;
  v_z := katsefet.shift_start(v_day + 1);
  v_pz := ((v_now at time zone 'Asia/Jerusalem') - interval '7 days') at time zone 'Asia/Jerusalem';
  foreach k in array array['today','week'] loop
    v_from := case when k = 'week' then v_day - extract(dow from v_day)::int else v_day end;
    v_a := katsefet.shift_start(v_from);
    v_pa := katsefet.shift_start(v_from - 7);
    with o as materialized (select created_at, items, total, status <> 'cancelled' as ok, false as counter from katsefet.orders where branch_id = m.branch_id and created_at >= v_a and created_at < v_z
        union all select created_at, items, total, voided_at is null, true from katsefet.counter_sales where branch_id = m.branch_id and created_at >= v_a and created_at < v_z),
      i as materialized (select e, (e->>'qty')::int as qty from o, jsonb_array_elements(o.items) e where ok),
      p as (select e->>'name' as name, sum(qty)::int as n from i group by 1 order by n desc, name limit 5),
      f as (select regexp_replace(x, '^שכבה (תחתונה|עליונה): ', '') as name, sum(qty)::int as n from i, jsonb_array_elements_text(e->'flavors') x group by 1 order by n desc, name limit 5),
      h as (select extract(hour from created_at at time zone 'Asia/Jerusalem')::int as hour, count(*)::int as n, sum(total)::bigint as total from o where ok group by 1),
      l as (select item_id, count(*)::int as n, max(at) as at from katsefet.stock_log where branch_id = m.branch_id and at >= v_a and at < v_z
        and kind in ('count','set','add','use','out','new','undo') and after = 0 and before is distinct from 0 group by 1),
      z as (select s.name, l.n, l.at, coalesce(t.qty = 0, false) as out from l join katsefet.stock_items s on s.id = l.item_id
        left join katsefet.stock t on t.branch_id = m.branch_id and t.item_id = l.item_id order by l.n desc, l.at desc, s.name limit 5),
      b as (select count(*)::int as n, coalesce(sum(total), 0)::bigint as total, (count(*) filter (where counter))::int as cn from (
        select total, false as counter from katsefet.orders where branch_id = m.branch_id and created_at >= v_pa and created_at < v_pz and status <> 'cancelled'
        union all select total, true from katsefet.counter_sales where branch_id = m.branch_id and created_at >= v_pa and created_at < v_pz and voided_at is null) x),
      c as (select count(*) filter (where ok)::int as n, count(*) filter (where not ok and not counter)::int as gone, count(*) filter (where not ok and counter)::int as voided,
        coalesce(sum(total) filter (where ok), 0)::bigint as total, count(*) filter (where ok and counter)::int as cn, coalesce(sum(total) filter (where ok and counter), 0)::bigint as ct from o)
    select jsonb_build_object('from', v_from, 'to', v_day, 'total', c.total, 'orders', c.n, 'cancelled', c.gone, 'avg', round(c.total::numeric / nullif(c.n, 0)),
      'split', jsonb_build_object('pickup', jsonb_build_object('total', c.total - c.ct, 'count', c.n - c.cn), 'counter', jsonb_build_object('total', c.ct, 'count', c.cn)), 'voided', c.voided,
      'hours', coalesce((select jsonb_agg(jsonb_build_object('hour', hour, 'count', n, 'total', total) order by (hour + 20) % 24) from h), '[]'),
      'products', coalesce((select jsonb_agg(jsonb_build_object('name', name, 'count', n) order by n desc, name) from p), '[]'),
      'flavors', coalesce((select jsonb_agg(jsonb_build_object('name', name, 'count', n) order by n desc, name) from f), '[]'),
      'ranOut', coalesce((select jsonb_agg(jsonb_build_object('name', name, 'times', n, 'last', katsefet.ms(at), 'out', out) order by n desc, at desc, name) from z), '[]'),
      'prev', jsonb_build_object('total', b.total, 'orders', b.n, 'avg', round(b.total::numeric / nullif(b.n, 0)), 'counter', b.cn)) into v_x from c, b;
    r := r || jsonb_build_object(k, v_x);
  end loop;
  return r || jsonb_build_object('now', katsefet.ms(clock_timestamp()));
end $$;
revoke all on function public.kz_shift_sum(text) from public, anon, authenticated, service_role;
grant execute on function public.kz_shift_sum(text) to anon;
/* ==/9== */

/* ==ACCOUNTS== customers who log in with Supabase Auth. An option only: kz_send stays anonymous and knows nothing of it.
   Every function takes the customer from auth.uid() and from nowhere else, and only a logged-in customer may call it.
   No name, phone, note or free text is kept here. Deleting a user in the dashboard deletes both. */

create table if not exists katsefet.accounts(
  user_id uuid primary key references auth.users(id) on delete cascade,
  branch_id text references katsefet.branches(id),
  updated_at timestamptz not null default now()
);
create table if not exists katsefet.account_orders(
  order_id uuid primary key,   -- one order belongs to one account. No foreign key: the history stays when an order is deleted
  key uuid not null unique default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  branch_id text not null references katsefet.branches(id),
  day date not null,
  number int not null,
  created_at timestamptz not null,
  total int not null,
  items jsonb not null,        -- as the branch got them, without notes and dedications
  again jsonb                  -- {builds, extras}: what the page needs to order the same again, or null
);
create index if not exists account_orders_user on katsefet.account_orders(user_id, created_at desc, key desc);
alter table katsefet.accounts enable row level security;
alter table katsefet.account_orders enable row level security;

-- {builds: [{product, sel: {group: [ids]}, order: [[group, id]], cream, medal}], extras: {name: count}} with known fields only, or null when anything in it is wrong.
create or replace function katsefet.tidy_again(p jsonb) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare b jsonb; e jsonb; k text; v jsonb; s jsonb; o jsonb; l jsonb := '[]'; x jsonb := '{}'; c_id constant text := '^[A-Za-z0-9_.:-]{1,40}$';
begin
  if p is null or jsonb_typeof(p) <> 'object' or octet_length(p::text) > 20000 then return null; end if;
  if jsonb_typeof(p->'builds') is distinct from 'array' or jsonb_array_length(p->'builds') > 30 then return null; end if;
  for b in select value from jsonb_array_elements(p->'builds') loop
    if jsonb_typeof(b) <> 'object' or jsonb_typeof(b->'product') is distinct from 'string' or b->>'product' !~ c_id
      or jsonb_typeof(b->'sel') is distinct from 'object' or jsonb_typeof(b->'order') is distinct from 'array'
      or jsonb_typeof(b->'cream') is distinct from 'boolean' or jsonb_typeof(b->'medal') is distinct from 'boolean' then return null; end if;
    s := '{}';
    for k, v in select key, value from jsonb_each(b->'sel') loop
      if k !~ c_id or jsonb_typeof(v) <> 'array' then return null; end if;
      for e in select value from jsonb_array_elements(v) loop
        if jsonb_typeof(e) <> 'string' or e #>> '{}' !~ c_id then return null; end if;
      end loop;
      s := s || jsonb_build_object(k, v);
    end loop;
    for o in select value from jsonb_array_elements(b->'order') loop
      if jsonb_typeof(o) <> 'array' or jsonb_array_length(o) <> 2 or jsonb_typeof(o->0) <> 'string' or jsonb_typeof(o->1) <> 'string'
        or o->>0 !~ c_id or o->>1 !~ c_id then return null; end if;
    end loop;
    l := l || jsonb_build_array(jsonb_build_object('product', b->'product', 'sel', s, 'order', b->'order', 'cream', b->'cream', 'medal', b->'medal'));
  end loop;
  if coalesce(jsonb_typeof(p->'extras'), 'null') <> 'null' then
    if jsonb_typeof(p->'extras') <> 'object' then return null; end if;
    for k, v in select key, value from jsonb_each(p->'extras') loop
      if length(k) not between 1 and 40 or k <> katsefet.tidy_text(k) or not katsefet.is_int(v, 1, 50) then return null; end if;
      x := x || jsonb_build_object(k, v);
    end loop;
  end if;
  if l = '[]' and x = '{}' then return null; end if;
  return jsonb_build_object('builds', l, 'extras', x);
end $$;

-- What the account remembers: the branch, or null.
create or replace function public.kz_me() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_user uuid := auth.uid();
begin
  if v_user is null then return katsefet.err('auth'); end if;
  return jsonb_build_object('branch', (select branch_id from katsefet.accounts where user_id = v_user),
    'orders', (select count(*) from katsefet.account_orders where user_id = v_user), 'now', katsefet.ms(clock_timestamp()));
end $$;

create or replace function public.kz_me_set(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_user uuid := auth.uid(); v_branch text;
begin
  if v_user is null then return katsefet.err('auth'); end if;
  if p is null or jsonb_typeof(p) <> 'object' or jsonb_typeof(p->'branch') is distinct from 'string' then return katsefet.err('invalid', 'branch'); end if;
  select id into v_branch from katsefet.branches where id = p->>'branch';
  if not found then return katsefet.err('notfound'); end if;
  insert into katsefet.accounts(user_id, branch_id, updated_at) values (v_user, v_branch, clock_timestamp())
    on conflict (user_id) do update set branch_id = excluded.branch_id, updated_at = excluded.updated_at;
  return jsonb_build_object('branch', v_branch);
exception when foreign_key_violation then return katsefet.err('auth');  -- the user was deleted, the login still runs
end $$;

-- Attaches an order to the account. The secret token of the order is the proof that it is the customer's own.
-- The same order again changes nothing. An order of another account is the error 'taken'.
create or replace function public.kz_my_add(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_user uuid := auth.uid(); o katsefet.orders; v_owner uuid;
begin
  if v_user is null then return katsefet.err('auth'); end if;
  if p is null or jsonb_typeof(p) <> 'object' or octet_length(p::text) > 30000 then return katsefet.err('invalid'); end if;
  if jsonb_typeof(p->'token') is distinct from 'string' or length(p->>'token') not between 20 and 200 then return katsefet.err('invalid', 'token'); end if;
  select * into o from katsefet.orders where token_hash = katsefet.hash(p->>'token');
  if not found then return katsefet.err('notfound'); end if;
  insert into katsefet.account_orders(order_id, user_id, branch_id, day, number, created_at, total, items, again)
  values (o.id, v_user, o.branch_id, o.day, o.number, o.created_at, o.total,
    -- without the notes and without what the customer asked to write on a cake: both may hold a name
    (select coalesce(jsonb_agg((i - 'note') || jsonb_build_object('toppings', (select coalesce(jsonb_agg(x order by m), '[]')
      from jsonb_array_elements(i->'toppings') with ordinality u(x, m) where x #>> '{}' not like 'הקדשה אישית:%')) order by n), '[]')
      from jsonb_array_elements(o.items) with ordinality t(i, n)), katsefet.tidy_again(p->'again'))
  on conflict (order_id) do nothing;
  if not found then
    select user_id into v_owner from katsefet.account_orders where order_id = o.id;
    if v_owner is distinct from v_user then return katsefet.err('taken'); end if;
    return jsonb_build_object('added', false);
  end if;
  -- The branch of the order is the branch of the account, unless another one was chosen after it.
  insert into katsefet.accounts as a (user_id, branch_id, updated_at) values (v_user, o.branch_id, o.created_at)
    on conflict (user_id) do update set branch_id = excluded.branch_id, updated_at = excluded.updated_at
    where a.branch_id is null or a.updated_at < excluded.updated_at;
  delete from katsefet.account_orders where key in
    (select key from katsefet.account_orders where user_id = v_user order by created_at desc, key desc offset 500);
  return jsonb_build_object('added', true);
exception when foreign_key_violation then return katsefet.err('auth');
end $$;

-- The customer's own orders, newest first. before = the key of the last one that was read. The status is there as long as the order is.
create or replace function public.kz_my_orders(p jsonb default '{}') returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v_user uuid := auth.uid(); v_limit int := 10; v_at timestamptz := 'infinity'; v_key uuid := 'ffffffff-ffff-ffff-ffff-ffffffffffff'; r jsonb; v_more boolean;
begin
  if v_user is null then return katsefet.err('auth'); end if;
  if p is null or jsonb_typeof(p) <> 'object' then return katsefet.err('invalid'); end if;
  if katsefet.is_int(p->'limit', 1, 50) then v_limit := (p->>'limit')::int; end if;
  if coalesce(jsonb_typeof(p->'before'), 'null') <> 'null' then
    if p->>'before' !~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then return katsefet.err('invalid', 'before'); end if;
    select created_at, key into v_at, v_key from katsefet.account_orders where user_id = v_user and key = (p->>'before')::uuid;
    if not found then return katsefet.err('notfound'); end if;
  end if;
  with a as (select * from katsefet.account_orders where user_id = v_user and (created_at, key) < (v_at, v_key)
    order by created_at desc, key desc limit v_limit + 1), n as (select a.*, row_number() over (order by a.created_at desc, a.key desc) as i from a)
  select coalesce(jsonb_agg(jsonb_build_object('key', n.key, 'branch', n.branch_id, 'number', n.number, 'at', katsefet.ms(n.created_at), 'total', n.total,
      'items', n.items, 'again', n.again, 'status', (select o.status from katsefet.orders o where o.id = n.order_id)) order by n.i) filter (where n.i <= v_limit), '[]'),
    count(*) > v_limit into r, v_more from n;
  return jsonb_build_object('orders', r, 'more', v_more, 'now', katsefet.ms(clock_timestamp()));
end $$;

revoke all on katsefet.accounts, katsefet.account_orders from public, anon, authenticated, service_role;
revoke all on function katsefet.tidy_again(jsonb) from public, anon, authenticated, service_role;
revoke all on function public.kz_me(), public.kz_me_set(jsonb), public.kz_my_add(jsonb), public.kz_my_orders(jsonb) from public, anon, authenticated, service_role;
grant usage on schema public to authenticated;
grant execute on function public.kz_me(), public.kz_me_set(jsonb), public.kz_my_add(jsonb), public.kz_my_orders(jsonb) to authenticated;
/* ==/ACCOUNTS== */

commit;

notify pgrst, 'reload schema';
