-- House planner schema. Applied to the "homemaking" Supabase project as migration house_planner_schema.
create table public.homes(
  id uuid primary key default gen_random_uuid(),
  name text not null default 'Our House',
  budget numeric not null default 0,
  plot numeric not null default 0,
  loc text not null default '',
  created_by uuid references auth.users on delete set null default auth.uid(),
  created_at timestamptz not null default now()
);
create table public.home_members(
  home_id uuid not null references public.homes on delete cascade,
  user_id uuid not null references auth.users on delete cascade,
  email text not null default '',
  role text not null default 'member' check (role in ('owner','member')),
  created_at timestamptz not null default now(),
  primary key(home_id,user_id)
);
create index on public.home_members(user_id);
create table public.home_invites(
  home_id uuid not null references public.homes on delete cascade,
  email text not null,
  invited_by uuid references auth.users on delete set null default auth.uid(),
  created_at timestamptz not null default now(),
  primary key(home_id,email)
);
create table public.budget_categories(
  id uuid primary key default gen_random_uuid(),
  home_id uuid not null references public.homes on delete cascade,
  name text not null, plan numeric not null default 0,
  created_at timestamptz not null default now()
);
create table public.expenses(
  id uuid primary key default gen_random_uuid(),
  home_id uuid not null references public.homes on delete cascade,
  date date, item text not null default '', cat text not null default '',
  amount numeric not null default 0, paid_to text not null default '',
  created_by uuid references auth.users on delete set null default auth.uid(),
  created_at timestamptz not null default now()
);
create table public.phases(
  id uuid primary key default gen_random_uuid(),
  home_id uuid not null references public.homes on delete cascade,
  name text not null default '', part text not null default '',
  start_date date, end_date date,
  status text not null default 'planned' check (status in ('planned','active','done')),
  created_at timestamptz not null default now()
);
create table public.tasks(
  id uuid primary key default gen_random_uuid(),
  home_id uuid not null references public.homes on delete cascade,
  title text not null default '', due date,
  pri text not null default 'Normal' check (pri in ('High','Normal','Low')),
  done boolean not null default false,
  created_at timestamptz not null default now()
);
create table public.rooms(
  id uuid primary key default gen_random_uuid(),
  home_id uuid not null references public.homes on delete cascade,
  name text not null default '', floor text not null default 'Ground',
  len numeric not null default 0, wid numeric not null default 0,
  flooring text not null default '', paint text not null default '',
  created_at timestamptz not null default now()
);
create table public.materials(
  id uuid primary key default gen_random_uuid(),
  home_id uuid not null references public.homes on delete cascade,
  name text not null default '', qty numeric not null default 0, unit text not null default '',
  rate numeric not null default 0,
  status text not null default 'needed' check (status in ('needed','ordered','delivered')),
  created_at timestamptz not null default now()
);
create index on public.budget_categories(home_id);
create index on public.expenses(home_id);
create index on public.phases(home_id);
create index on public.tasks(home_id);
create index on public.rooms(home_id);
create index on public.materials(home_id);
create index on public.homes(created_by);
create index on public.home_invites(invited_by);
create index on public.expenses(created_by);

-- membership helpers (security definer so policies don't recurse)
create function public.is_member(h uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists(select 1 from public.home_members m where m.home_id = h and m.user_id = (select auth.uid()))
$$;
create function public.is_owner(h uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists(select 1 from public.home_members m where m.home_id = h and m.user_id = (select auth.uid()) and m.role = 'owner')
$$;

alter table public.homes enable row level security;
alter table public.home_members enable row level security;
alter table public.home_invites enable row level security;
alter table public.budget_categories enable row level security;
alter table public.expenses enable row level security;
alter table public.phases enable row level security;
alter table public.tasks enable row level security;
alter table public.rooms enable row level security;
alter table public.materials enable row level security;

create policy "members read home" on public.homes for select to authenticated using (public.is_member(id));
create policy "members update home" on public.homes for update to authenticated using (public.is_member(id)) with check (public.is_member(id));
create policy "owner deletes home" on public.homes for delete to authenticated using (public.is_owner(id));

create policy "members see members" on public.home_members for select to authenticated using (public.is_member(home_id));
create policy "owner or self removes member" on public.home_members for delete to authenticated
  using (user_id = (select auth.uid()) or public.is_owner(home_id));

create policy "members see invites" on public.home_invites for select to authenticated using (public.is_member(home_id));
create policy "members invite" on public.home_invites for insert to authenticated with check (public.is_member(home_id));
create policy "members cancel invites" on public.home_invites for delete to authenticated using (public.is_member(home_id));

do $$ declare t text; begin
  foreach t in array array['budget_categories','expenses','phases','tasks','rooms','materials'] loop
    execute format('create policy "members manage" on public.%I for all to authenticated using (public.is_member(home_id)) with check (public.is_member(home_id))', t);
  end loop;
end $$;

-- create a house, make the caller its owner, and fill in standard categories and phases
create function public.create_home(p_name text, p_budget numeric default 0, p_plot numeric default 0, p_loc text default '')
returns uuid language plpgsql security definer set search_path = '' as $$
declare h uuid; uid uuid := (select auth.uid()); d date := current_date; ph record;
begin
  if uid is null then raise exception 'not signed in'; end if;
  insert into public.homes(name,budget,plot,loc,created_by) values (coalesce(nullif(trim(p_name),''),'Our House'),coalesce(p_budget,0),coalesce(p_plot,0),coalesce(p_loc,''),uid) returning id into h;
  insert into public.home_members(home_id,user_id,email,role) values (h,uid,coalesce((select auth.jwt())->>'email',''),'owner');
  insert into public.budget_categories(home_id,name,plan)
  select h, c.n, round(coalesce(p_budget,0)*c.s) from (values
    ('Structure (cement, steel, bricks)',.37),('Labour',.20),('Plumbing & sanitary',.07),('Electrical',.065),
    ('Flooring & tiles',.095),('Doors & windows',.085),('Paint & finishing',.07),('Permits & fees',.045)) as c(n,s);
  for ph in select * from (values
    (1,'Site preparation & permits','Site preparation',30),(2,'Foundation','Foundation',35),(3,'Plinth & columns','Plinth & columns',25),
    (4,'Brickwork walls','Walls',50),(5,'Roof slab','Roof slab',28),(6,'Plumbing & electrical','Plumbing & electrical',31),
    (7,'Plaster & flooring','Plaster & flooring',40),(8,'Paint & finishing','Paint & finishing',41)) as v(o,n,p,days) order by o
  loop
    insert into public.phases(home_id,name,part,start_date,end_date,status) values (h,ph.n,ph.p,d,d+ph.days-1,'planned');
    d := d + ph.days;
  end loop;
  return h;
end $$;

-- join every house you were invited to by email
create function public.accept_invites() returns integer
language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); em text := lower(coalesce((select auth.jwt())->>'email','')); n integer;
begin
  if uid is null or em = '' then return 0; end if;
  insert into public.home_members(home_id,user_id,email,role)
  select i.home_id, uid, em, 'member' from public.home_invites i where lower(i.email) = em
  on conflict do nothing;
  get diagnostics n = row_count;
  delete from public.home_invites where lower(email) = em;
  return n;
end $$;

revoke execute on function public.is_member(uuid), public.is_owner(uuid), public.create_home(text,numeric,numeric,text), public.accept_invites() from public, anon;
grant execute on function public.is_member(uuid), public.is_owner(uuid), public.create_home(text,numeric,numeric,text), public.accept_invites() to authenticated;

alter publication supabase_realtime add table public.homes, public.budget_categories, public.expenses, public.phases, public.tasks, public.rooms, public.materials, public.home_members, public.home_invites;

-- ===== Marriage planner (migration marriage_planner) =====
alter table public.homes
  add column wed_name text not null default '',
  add column wed_date date,
  add column wed_budget numeric not null default 0,
  add column wed_city text not null default '',
  add column wed_started boolean not null default false;
alter table public.tasks add column who text not null default '';

create table public.wed_events(
  id uuid primary key default gen_random_uuid(),
  home_id uuid not null references public.homes on delete cascade,
  name text not null default '', date date, time text not null default '', venue text not null default '',
  who text not null default '',
  status text not null default 'planned' check (status in ('planned','booked','done')),
  created_at timestamptz not null default now());
create table public.wed_guests(
  id uuid primary key default gen_random_uuid(),
  home_id uuid not null references public.homes on delete cascade,
  name text not null default '', side text not null default 'Both' check (side in ('Bride','Groom','Both')),
  people integer not null default 1, phone text not null default '', events text not null default '',
  rsvp text not null default 'pending' check (rsvp in ('pending','yes','no')),
  who text not null default '',
  created_at timestamptz not null default now());
create table public.wed_categories(
  id uuid primary key default gen_random_uuid(),
  home_id uuid not null references public.homes on delete cascade,
  name text not null, plan numeric not null default 0,
  created_at timestamptz not null default now());
create table public.wed_expenses(
  id uuid primary key default gen_random_uuid(),
  home_id uuid not null references public.homes on delete cascade,
  date date, item text not null default '', cat text not null default '', amount numeric not null default 0,
  paid_to text not null default '', who text not null default '',
  created_at timestamptz not null default now());
create table public.wed_vendors(
  id uuid primary key default gen_random_uuid(),
  home_id uuid not null references public.homes on delete cascade,
  name text not null default '', service text not null default '', phone text not null default '',
  total numeric not null default 0, advance numeric not null default 0, who text not null default '',
  status text not null default 'enquiry' check (status in ('enquiry','booked','paid')),
  created_at timestamptz not null default now());
create table public.wed_tasks(
  id uuid primary key default gen_random_uuid(),
  home_id uuid not null references public.homes on delete cascade,
  title text not null default '', due date,
  pri text not null default 'Normal' check (pri in ('High','Normal','Low')),
  done boolean not null default false, who text not null default '',
  kind text not null default 'task' check (kind in ('task','shopping')),
  created_at timestamptz not null default now());

do $$ declare t text; begin
  foreach t in array array['wed_events','wed_guests','wed_categories','wed_expenses','wed_vendors','wed_tasks'] loop
    execute format('create index on public.%I(home_id)', t);
    execute format('alter table public.%I enable row level security', t);
    execute format('create policy "members manage" on public.%I for all to authenticated using (public.is_member(home_id)) with check (public.is_member(home_id))', t);
    execute format('alter publication supabase_realtime add table public.%I', t);
  end loop;
end $$;

-- start the marriage planner for a house: save details and fill in standard functions, categories and checklist
create function public.start_wedding(h uuid, p_name text, p_date date, p_budget numeric default 0, p_city text default '')
returns void language plpgsql security definer set search_path = '' as $$
declare started boolean;
begin
  if not public.is_member(h) then raise exception 'not a member of this house'; end if;
  select wed_started into started from public.homes where id = h for update;
  update public.homes set wed_name = coalesce(nullif(trim(p_name),''),'Our Wedding'), wed_date = p_date,
    wed_budget = coalesce(p_budget,0), wed_city = coalesce(p_city,''), wed_started = true where id = h;
  if started then return; end if;
  insert into public.wed_events(home_id,name,date,time,venue)
  select h, e.n, p_date + e.o, e.t, '' from (values
    ('Roka / Sagai',-60,'11:00'),('Mehendi',-2,'16:00'),('Haldi',-1,'10:00'),('Sangeet',-1,'19:00'),
    ('Wedding (Phere)',0,'20:00'),('Reception',1,'19:30')) as e(n,o,t);
  insert into public.wed_categories(home_id,name,plan)
  select h, c.n, round(coalesce(p_budget,0)*c.s) from (values
    ('Venue',.20),('Catering',.25),('Decor & flowers',.10),('Photography & video',.08),('Clothes & jewellery',.20),
    ('Invitations & gifts',.05),('Music & entertainment',.04),('Travel & stay',.05),('Pandit & rituals',.03)) as c(n,s);
  insert into public.wed_tasks(home_id,title,due,pri,kind)
  select h, k.n, p_date + k.o, k.p, k.k from (values
    ('Book the wedding venue',-120,'High','task'),('Finalise caterer and menu',-100,'High','task'),
    ('Book photographer and videographer',-90,'High','task'),('Book pandit ji and fix muhurat',-90,'High','task'),
    ('Bride''s lehenga',-60,'High','shopping'),('Groom''s sherwani',-50,'Normal','shopping'),
    ('Jewellery',-60,'High','shopping'),('Print and send invitation cards',-45,'Normal','task'),
    ('Book mehendi artist',-30,'Normal','task'),('Arrange stay for outstation guests',-30,'Normal','task'),
    ('Return gifts for guests',-20,'Low','shopping')) as k(n,o,p,k);
end $$;
revoke execute on function public.start_wedding(uuid,text,date,numeric,text) from public, anon;
grant execute on function public.start_wedding(uuid,text,date,numeric,text) to authenticated;
