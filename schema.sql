-- SurveyVault database. Run once in Supabase > SQL Editor.
create table public.profiles(
  id uuid primary key references auth.users on delete cascade,
  full_name text not null check (char_length(full_name) between 2 and 80),
  username text not null unique check (username ~ '^[a-z0-9_]{3,20}$'),
  email text not null,
  role text not null default 'user' check (role in ('user','admin')),
  status text not null default 'active' check (status in ('active','suspended')),
  created_at timestamptz not null default now());

create table public.surveys(
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(title) between 1 and 150),
  description text not null default '' check (char_length(description) <= 2000),
  status text not null default 'draft' check (status in ('draft','published','closed')),
  opens_at timestamptz, closes_at timestamptz,
  created_at timestamptz not null default now(),
  check (closes_at is null or opens_at is null or closes_at > opens_at));

create table public.questions(
  id uuid primary key default gen_random_uuid(),
  survey_id uuid not null references public.surveys on delete cascade,
  position int not null default 0,
  type text not null check (type in ('multiple_choice','single_select','yes_no','short_text','long_text','checkboxes','dropdown','rating')),
  label text not null check (char_length(label) between 1 and 500),
  required boolean not null default false,
  options jsonb not null default '[]' check (jsonb_typeof(options)='array' and jsonb_array_length(options) <= 30));

create table public.responses(
  id uuid primary key default gen_random_uuid(),
  survey_id uuid not null references public.surveys on delete cascade,
  user_id uuid not null references public.profiles on delete cascade,
  answers jsonb not null,
  submitted_at timestamptz not null default now(),
  unique (survey_id, user_id));

create function public.new_user() returns trigger language plpgsql security definer set search_path='' as $$
begin
  insert into public.profiles(id,full_name,username,email) values (new.id,
    coalesce(new.raw_user_meta_data->>'full_name','New user'),
    coalesce(new.raw_user_meta_data->>'username','user_'||substr(replace(new.id::text,'-',''),1,12)),
    new.email);
  return new;
end $$;
create trigger on_new_user after insert on auth.users for each row execute function public.new_user();

create function public.is_active() returns boolean language sql stable security definer set search_path='' as
$$ select exists(select 1 from public.profiles where id=auth.uid() and status='active') $$;
create function public.is_admin() returns boolean language sql stable security definer set search_path='' as
$$ select exists(select 1 from public.profiles where id=auth.uid() and role='admin' and status='active') $$;
create function public.username_available(name text) returns boolean language sql stable security definer set search_path='' as
$$ select not exists(select 1 from public.profiles where username=lower(name)) $$;

create function public.admin_set_status(target uuid, new_status text) returns void language plpgsql security definer set search_path='' as $$
begin
  if not public.is_admin() then raise exception 'Not allowed'; end if;
  update public.profiles set status=new_status where id=target and role='user';
end $$;

-- Answers stay meaningful: questions are locked after the first response.
create function public.lock_questions() returns trigger language plpgsql security definer set search_path='' as $$
declare sid uuid := case when tg_op='DELETE' then old.survey_id else new.survey_id end;
begin
  if exists(select 1 from public.surveys where id=sid) and exists(select 1 from public.responses where survey_id=sid)
  then raise exception 'This survey has responses, so its questions are locked'; end if;
  return case when tg_op='DELETE' then old else new end;
end $$;
create trigger lock_questions before insert or update or delete on public.questions for each row execute function public.lock_questions();

-- The only way to submit: every answer is validated here.
create function public.submit_response(p_survey uuid, p_answers jsonb) returns uuid language plpgsql security definer set search_path='' as $$
declare q record; v jsonb; t text; ok boolean; rid uuid;
begin
  if not public.is_active() then raise exception 'Account not active'; end if;
  perform 1 from public.surveys where id=p_survey and status='published'
    and (opens_at is null or now()>=opens_at) and (closes_at is null or now()<closes_at) for share;
  if not found then raise exception 'Survey is not open'; end if;
  if jsonb_typeof(p_answers) is distinct from 'object' then raise exception 'Invalid answers'; end if;
  if exists(select 1 from jsonb_object_keys(p_answers) k where k not in
    (select id::text from public.questions where survey_id=p_survey)) then raise exception 'Unknown question'; end if;
  for q in select * from public.questions where survey_id=p_survey loop
    v := p_answers->(q.id::text);
    t := jsonb_typeof(v);
    if v is null or t='null' or v='[]'::jsonb or (t='string' and btrim(v#>>'{}')='') then
      if q.required then raise exception 'Please answer: %', q.label; end if;
      continue;
    end if;
    if q.type='short_text' then ok := t='string' and char_length(v#>>'{}')<=300;
    elsif q.type='long_text' then ok := t='string' and char_length(v#>>'{}')<=5000;
    elsif q.type='yes_no' then ok := v in ('"Yes"'::jsonb,'"No"'::jsonb);
    elsif q.type='rating' then ok := v in ('1','2','3','4','5');
    elsif q.type='checkboxes' then ok := t='array' and q.options @> v;
    else ok := t='string' and q.options ? (v#>>'{}');
    end if;
    if not ok then raise exception 'Invalid answer: %', q.label; end if;
  end loop;
  insert into public.responses(survey_id,user_id,answers) values (p_survey,auth.uid(),p_answers) returning id into rid;
  return rid;
exception when unique_violation then raise exception 'You have already submitted this survey';
end $$;

alter table public.profiles enable row level security;
alter table public.surveys enable row level security;
alter table public.questions enable row level security;
alter table public.responses enable row level security;

create policy read_profile on public.profiles for select to authenticated using (id=auth.uid() or public.is_admin());
create policy edit_profile on public.profiles for update to authenticated using (id=auth.uid() and public.is_active()) with check (id=auth.uid());
create policy admin_surveys on public.surveys for all to authenticated using (public.is_admin()) with check (public.is_admin());
create policy read_surveys on public.surveys for select to authenticated using (public.is_active() and status<>'draft');
create policy admin_questions on public.questions for all to authenticated using (public.is_admin()) with check (public.is_admin());
create policy read_questions on public.questions for select to authenticated using (public.is_active() and exists(select 1 from public.surveys s where s.id=survey_id and s.status<>'draft'));
create policy read_responses on public.responses for select to authenticated using (user_id=auth.uid() or public.is_admin());

revoke all on public.profiles, public.surveys, public.questions, public.responses from anon, authenticated;
grant usage on schema public to anon, authenticated;
grant select on public.profiles, public.responses to authenticated;
grant update (full_name, username) on public.profiles to authenticated;
grant select, insert, update, delete on public.surveys, public.questions to authenticated;
revoke execute on all functions in schema public from public, anon;
grant execute on function public.is_active(), public.is_admin(), public.username_available(text),
  public.admin_set_status(uuid,text), public.submit_response(uuid,jsonb) to authenticated;
grant execute on function public.username_available(text) to anon;
