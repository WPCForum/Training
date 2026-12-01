-- Whole Child, Together: live questions
-- Run this once in the Supabase SQL Editor (Project > SQL Editor > New query > paste > Run).
--
-- How it's protected:
--   * Row Level Security is on for every table with no policies, so the public key
--     cannot read or change any table directly.
--   * Delegates can only call session_info, submit_question, open_activities
--     and submit_group_answer.
--   * Everything else needs the facilitator passphrase, which is stored only as a hash.
--   * No names, emails, IP addresses or device details are stored with a question.

create extension if not exists pgcrypto with schema extensions;

-- Tables -------------------------------------------------------------------

create table if not exists public.wct_sessions (
  code        text primary key check (code ~ '^[A-Z0-9-]{3,30}$'),
  title       text not null check (char_length(title) between 1 and 120),
  is_open     boolean not null default true,
  created_at  timestamptz not null default now()
);

create table if not exists public.wct_questions (
  id            uuid primary key default gen_random_uuid(),
  session_code  text not null references public.wct_sessions(code) on delete cascade,
  body          text not null check (char_length(body) between 2 and 500),
  status        text not null default 'new' check (status in ('new', 'answered', 'hidden')),
  created_at    timestamptz not null default now()
);
create index if not exists wct_questions_session_idx
  on public.wct_questions (session_code, created_at);

create table if not exists public.wct_facilitator (
  id         int primary key default 1 check (id = 1),
  pass_hash  text not null
);

alter table public.wct_sessions    enable row level security;
alter table public.wct_questions   enable row level security;
alter table public.wct_facilitator enable row level security;

revoke all on public.wct_sessions, public.wct_questions, public.wct_facilitator from anon, authenticated;

-- Helper: check the facilitator passphrase ---------------------------------

create or replace function public.wct_check_pass(p_pass text)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  perform pg_sleep(0.3);  -- slows down guessing
  if not exists (
    select 1 from wct_facilitator where pass_hash = crypt(coalesce(p_pass, ''), pass_hash)
  ) then
    raise exception 'Passphrase not recognised' using errcode = '28000';
  end if;
end;
$$;

-- Delegate functions --------------------------------------------------------

create or replace function public.wct_session_info(p_code text)
returns table (code text, title text, is_open boolean)
language sql
security definer
set search_path = public
as $$
  select s.code, s.title, s.is_open from wct_sessions s where s.code = upper(trim(p_code));
$$;

create or replace function public.wct_submit_question(p_code text, p_body text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_code text := upper(trim(p_code));
  v_body text := trim(p_body);
begin
  if not exists (select 1 from wct_sessions where code = v_code and is_open) then
    raise exception 'This session is not taking questions' using errcode = 'P0001';
  end if;
  if char_length(v_body) < 2 or char_length(v_body) > 500 then
    raise exception 'Questions need to be between 2 and 500 characters' using errcode = 'P0001';
  end if;
  -- simple flood guard: at most 60 questions per session per minute
  if (select count(*) from wct_questions
      where session_code = v_code and created_at > now() - interval '1 minute') >= 60 then
    raise exception 'Lots of questions are arriving. Please try again in a minute' using errcode = 'P0001';
  end if;
  insert into wct_questions (session_code, body) values (v_code, v_body);
end;
$$;

-- Facilitator functions -----------------------------------------------------

create or replace function public.wct_list_sessions(p_pass text)
returns setof public.wct_sessions
language plpgsql
security definer
set search_path = public
as $$
begin
  perform wct_check_pass(p_pass);
  return query select * from wct_sessions order by created_at desc;
end;
$$;

create or replace function public.wct_create_session(p_pass text, p_code text, p_title text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform wct_check_pass(p_pass);
  insert into wct_sessions (code, title) values (upper(trim(p_code)), trim(p_title))
  on conflict (code) do update set title = excluded.title, is_open = true;
end;
$$;

create or replace function public.wct_set_session_open(p_pass text, p_code text, p_open boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform wct_check_pass(p_pass);
  update wct_sessions set is_open = p_open where code = upper(trim(p_code));
end;
$$;

create or replace function public.wct_get_questions(p_pass text, p_code text)
returns setof public.wct_questions
language plpgsql
security definer
set search_path = public
as $$
begin
  perform wct_check_pass(p_pass);
  return query select * from wct_questions
    where session_code = upper(trim(p_code)) order by created_at;
end;
$$;

create or replace function public.wct_set_status(p_pass text, p_id uuid, p_status text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform wct_check_pass(p_pass);
  update wct_questions set status = p_status where id = p_id;
end;
$$;

create or replace function public.wct_clear_session(p_pass text, p_code text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform wct_check_pass(p_pass);
  delete from wct_questions where session_code = upper(trim(p_code));
end;
$$;

-- Group activities (one scribe per table answers a set of prompts) ----------

create table if not exists public.wct_activities (
  id            uuid primary key default gen_random_uuid(),
  session_code  text not null references public.wct_sessions(code) on delete cascade,
  title         text not null check (char_length(title) between 1 and 120),
  prompts       text[] not null check (cardinality(prompts) between 1 and 6),
  is_open       boolean not null default true,
  created_at    timestamptz not null default now()
);

create table if not exists public.wct_group_answers (
  id           uuid primary key default gen_random_uuid(),
  activity_id  uuid not null references public.wct_activities(id) on delete cascade,
  group_label  text not null check (char_length(group_label) between 1 and 40),
  answers      text[] not null,
  updated_at   timestamptz not null default now(),
  unique (activity_id, group_label)
);

alter table public.wct_activities    enable row level security;
alter table public.wct_group_answers enable row level security;
revoke all on public.wct_activities, public.wct_group_answers from anon, authenticated;

create or replace function public.wct_open_activities(p_code text)
returns table (id uuid, title text, prompts text[])
language sql
security definer
set search_path = public
as $$
  select a.id, a.title, a.prompts from wct_activities a
  join wct_sessions s on s.code = a.session_code
  where a.session_code = upper(trim(p_code)) and a.is_open
  order by a.created_at;
$$;

create or replace function public.wct_submit_group_answer(p_activity uuid, p_group text, p_answers text[])
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_prompts text[];
  v_group text := trim(p_group);
  i int;
begin
  select prompts into v_prompts from wct_activities where id = p_activity and is_open;
  if v_prompts is null then
    raise exception 'This activity is not taking answers' using errcode = 'P0001';
  end if;
  if char_length(v_group) < 1 or char_length(v_group) > 40 then
    raise exception 'Please choose your table' using errcode = 'P0001';
  end if;
  if coalesce(cardinality(p_answers), 0) <> cardinality(v_prompts) then
    raise exception 'Please refresh the page and try again' using errcode = 'P0001';
  end if;
  for i in 1 .. cardinality(p_answers) loop
    if char_length(coalesce(p_answers[i], '')) > 1000 then
      raise exception 'Each answer can be up to 1000 characters' using errcode = 'P0001';
    end if;
  end loop;
  if char_length(trim(array_to_string(p_answers, ''))) < 2 then
    raise exception 'Please type at least one answer' using errcode = 'P0001';
  end if;
  insert into wct_group_answers (activity_id, group_label, answers)
  values (p_activity, v_group, p_answers)
  on conflict (activity_id, group_label)
  do update set answers = excluded.answers, updated_at = now();
end;
$$;

create or replace function public.wct_create_activity(p_pass text, p_code text, p_title text, p_prompts text[])
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare v_id uuid;
begin
  perform wct_check_pass(p_pass);
  insert into wct_activities (session_code, title, prompts)
  values (upper(trim(p_code)), trim(p_title), p_prompts)
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.wct_list_activities(p_pass text, p_code text)
returns setof public.wct_activities
language plpgsql
security definer
set search_path = public
as $$
begin
  perform wct_check_pass(p_pass);
  return query select * from wct_activities
    where session_code = upper(trim(p_code)) order by created_at;
end;
$$;

create or replace function public.wct_set_activity_open(p_pass text, p_id uuid, p_open boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform wct_check_pass(p_pass);
  update wct_activities set is_open = p_open where id = p_id;
end;
$$;

create or replace function public.wct_get_group_answers(p_pass text, p_id uuid)
returns setof public.wct_group_answers
language plpgsql
security definer
set search_path = public
as $$
begin
  perform wct_check_pass(p_pass);
  return query select * from wct_group_answers where activity_id = p_id order by group_label;
end;
$$;

create or replace function public.wct_delete_activity(p_pass text, p_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform wct_check_pass(p_pass);
  delete from wct_activities where id = p_id;
end;
$$;

-- Only expose the functions the pages need ----------------------------------

revoke execute on function
  public.wct_check_pass(text),
  public.wct_session_info(text),
  public.wct_submit_question(text, text),
  public.wct_list_sessions(text),
  public.wct_create_session(text, text, text),
  public.wct_set_session_open(text, text, boolean),
  public.wct_get_questions(text, text),
  public.wct_set_status(text, uuid, text),
  public.wct_open_activities(text),
  public.wct_submit_group_answer(uuid, text, text[]),
  public.wct_create_activity(text, text, text, text[]),
  public.wct_list_activities(text, text),
  public.wct_set_activity_open(text, uuid, boolean),
  public.wct_get_group_answers(text, uuid),
  public.wct_delete_activity(text, uuid),
  public.wct_clear_session(text, text)
from public;

grant execute on function
  public.wct_session_info(text),
  public.wct_submit_question(text, text),
  public.wct_list_sessions(text),
  public.wct_create_session(text, text, text),
  public.wct_set_session_open(text, text, boolean),
  public.wct_get_questions(text, text),
  public.wct_set_status(text, uuid, text),
  public.wct_open_activities(text),
  public.wct_submit_group_answer(uuid, text, text[]),
  public.wct_create_activity(text, text, text, text[]),
  public.wct_list_activities(text, text),
  public.wct_set_activity_open(text, uuid, boolean),
  public.wct_get_group_answers(text, uuid),
  public.wct_delete_activity(text, uuid),
  public.wct_clear_session(text, text)
to anon, authenticated;
