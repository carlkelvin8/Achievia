-- Isolated test bootstrap only; no hosted connection.

create schema auth;
create schema private;
create role anon nologin;
create role authenticated nologin;
create role service_role nologin;

create table auth.users (
  id uuid primary key,
  email text,
  raw_user_meta_data jsonb default '{}'::jsonb,
  raw_app_meta_data jsonb default '{"provider":"google"}'::jsonb
);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
$$;
grant usage on schema public, auth to anon, authenticated, service_role;
grant execute on function auth.uid() to anon, authenticated, service_role;

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  first_name varchar(100),
  middle_name varchar(100),
  last_name varchar(255),
  bio text,
  age integer,
  username varchar(100) unique,
  email varchar(255),
  role text not null default 'USER',
  status text not null default 'active',
  profile_image varchar(255),
  course_id integer,
  university varchar(255),
  purpose varchar(255),
  mantra text,
  date_of_examination timestamptz
);
create or replace function public.get_mother_notes_asset(p_module_id bigint, p_kind text)
returns text language sql stable as $$ select null::text; $$;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-000000000001', 'admin@achievia.test'),
  ('00000000-0000-0000-0000-000000000002', 'affiliate@achievia.test');
insert into public.profiles (id, username, email, role, status) values
  ('00000000-0000-0000-0000-000000000001', 'admin_user', 'admin@achievia.test', 'ADMIN', 'active'),
  ('00000000-0000-0000-0000-000000000002', 'user_a', 'affiliate@achievia.test', 'USER', 'active');
