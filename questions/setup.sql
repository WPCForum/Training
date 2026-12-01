-- Whole Child, Together: live questions
-- Run this once in the Supabase SQL Editor (Project > SQL Editor > New query > paste > Run).
--
-- How it's protected:
--   * Row Level Security is on for every table with no policies, so the public key
--     cannot read or change any table directly.
--   * Delegates can only call submit_question and session_info.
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
  on conflict (code) do update set title = excluded.title;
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
  public.wct_clear_session(text, text)
to anon, authenticated;
