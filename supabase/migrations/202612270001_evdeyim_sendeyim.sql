-- EvdeyimSendeyim (Issue #1): shared groups, split expenses and mutual debts.
-- Apply in the Supabase SQL editor as the project owner (PostgreSQL 15+).
-- Strictly isolated from private ledger tables (ledger_items, ledger_operations,
-- ledger_history). All client access goes through SECURITY DEFINER RPCs granted
-- only to authenticated users; public and anon roles receive no access.

-- ============================================================================
-- 1. Tables and Indexes
-- ============================================================================

create table if not exists public.shared_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null check (length(btrim(display_name)) between 1 and 80),
  user_code text not null unique check (length(btrim(user_code)) >= 5),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.shared_groups (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(btrim(name)) between 1 and 80),
  description text not null default '' check (length(description) <= 500),
  created_by uuid not null references auth.users(id),
  archived boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.shared_group_members (
  group_id uuid not null references public.shared_groups(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('admin', 'member')),
  joined_at timestamptz not null default now(),
  primary key (group_id, user_id)
);
create index if not exists shared_group_members_user_idx
  on public.shared_group_members(user_id, group_id);

create table if not exists public.shared_group_invites (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.shared_groups(id) on delete cascade,
  code text not null unique check (length(btrim(code)) >= 6),
  created_by uuid not null references auth.users(id),
  expires_at timestamptz not null,
  max_uses int check (max_uses is null or max_uses > 0),
  use_count int not null default 0 check (use_count >= 0),
  revoked_at timestamptz,
  created_at timestamptz not null default now(),
  check (max_uses is null or use_count <= max_uses)
);
create index if not exists shared_group_invites_group_active_idx
  on public.shared_group_invites(group_id, created_at desc)
  where revoked_at is null;

create table if not exists public.shared_expenses (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.shared_groups(id) on delete cascade,
  title text not null check (length(btrim(title)) between 1 and 200),
  total_cents bigint not null check (total_cents > 0),
  expense_date text not null check (length(btrim(expense_date)) between 1 and 32),
  payer_id uuid not null references auth.users(id),
  payer_share_cents bigint not null default 0 check (payer_share_cents >= 0),
  split_mode text not null check (split_mode in ('equal', 'custom')),
  version int not null default 1 check (version > 0),
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (payer_share_cents <= total_cents)
);
create index if not exists shared_expenses_group_idx
  on public.shared_expenses(group_id, created_at desc);

create table if not exists public.shared_obligations (
  id uuid primary key default gen_random_uuid(),
  group_id uuid references public.shared_groups(id) on delete cascade,
  expense_id uuid references public.shared_expenses(id) on delete cascade,
  creditor_id uuid not null references auth.users(id),
  debtor_id uuid not null references auth.users(id),
  created_by uuid not null references auth.users(id),
  approval_required_by uuid not null references auth.users(id),
  cents bigint not null check (cents > 0),
  previous_cents bigint check (previous_cents is null or previous_cents > 0),
  description text not null check (length(btrim(description)) between 1 and 500),
  due_date text not null check (length(btrim(due_date)) between 1 and 32),
  status text not null check (
    status in (
      'pending_approval',
      'active',
      'disputed',
      'payment_pending',
      'settled',
      'cancelled'
    )
  ),
  dispute_reason text,
  payment_note text,
  version int not null default 1 check (version > 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  approved_at timestamptz,
  payment_marked_at timestamptz,
  settled_at timestamptz,
  check (creditor_id <> debtor_id),
  check (approval_required_by in (creditor_id, debtor_id)),
  check (expense_id is null or group_id is not null),
  unique (expense_id, debtor_id)
);
create index if not exists shared_obligations_group_idx
  on public.shared_obligations(group_id, created_at desc)
  where group_id is not null;
create index if not exists shared_obligations_creditor_idx
  on public.shared_obligations(creditor_id, status);
create index if not exists shared_obligations_debtor_idx
  on public.shared_obligations(debtor_id, status);
create index if not exists shared_obligations_approval_idx
  on public.shared_obligations(approval_required_by)
  where status = 'pending_approval';

create table if not exists public.shared_events (
  id bigint generated always as identity primary key,
  group_id uuid references public.shared_groups(id) on delete cascade,
  expense_id uuid references public.shared_expenses(id) on delete cascade,
  obligation_id uuid references public.shared_obligations(id) on delete cascade,
  actor_id uuid not null references auth.users(id),
  event_type text not null check (length(btrim(event_type)) between 1 and 64),
  detail text not null default '',
  created_at timestamptz not null default now()
);
create index if not exists shared_events_group_idx
  on public.shared_events(group_id, id desc)
  where group_id is not null;
create index if not exists shared_events_obligation_idx
  on public.shared_events(obligation_id, id desc)
  where obligation_id is not null;
create index if not exists shared_events_actor_idx
  on public.shared_events(actor_id, id desc);

-- ============================================================================
-- 2. Row Level Security and Defense-in-Depth Policies
-- ============================================================================

alter table public.shared_profiles enable row level security;
alter table public.shared_groups enable row level security;
alter table public.shared_group_members enable row level security;
alter table public.shared_group_invites enable row level security;
alter table public.shared_expenses enable row level security;
alter table public.shared_obligations enable row level security;
alter table public.shared_events enable row level security;

-- Lock down all direct table privileges; access flows exclusively via RPCs.
revoke all on
  public.shared_profiles,
  public.shared_groups,
  public.shared_group_members,
  public.shared_group_invites,
  public.shared_expenses,
  public.shared_obligations,
  public.shared_events
from anon, authenticated, public;

-- Recursion-safe RLS helper predicates scoped strictly to auth.uid().
create or replace function public._evdeyim_me_in_group(p_group_id uuid)
returns boolean
language sql stable security definer set search_path = public, pg_temp
as $$
  select auth.uid() is not null and exists (
    select 1
    from public.shared_group_members m
    where m.group_id = p_group_id and m.user_id = auth.uid()
  );
$$;
revoke all on function public._evdeyim_me_in_group(uuid) from public, anon;
grant execute on function public._evdeyim_me_in_group(uuid) to authenticated;

create or replace function public._evdeyim_me_is_group_admin(p_group_id uuid)
returns boolean
language sql stable security definer set search_path = public, pg_temp
as $$
  select auth.uid() is not null and exists (
    select 1
    from public.shared_group_members m
    where m.group_id = p_group_id
      and m.user_id = auth.uid()
      and m.role = 'admin'
  );
$$;
revoke all on function public._evdeyim_me_is_group_admin(uuid) from public, anon;
grant execute on function public._evdeyim_me_is_group_admin(uuid) to authenticated;

create or replace function public._evdeyim_me_can_see_profile(p_target_user_id uuid)
returns boolean
language sql stable security definer set search_path = public, pg_temp
as $$
  select auth.uid() is not null and (
    p_target_user_id = auth.uid()
    or exists (
      select 1
      from public.shared_group_members m1
      join public.shared_group_members m2 on m2.group_id = m1.group_id
      where m1.user_id = auth.uid()
        and m2.user_id = p_target_user_id
    )
    or exists (
      select 1
      from public.shared_obligations o
      where (o.creditor_id = auth.uid() and o.debtor_id = p_target_user_id)
         or (o.debtor_id = auth.uid() and o.creditor_id = p_target_user_id)
    )
  );
$$;
revoke all on function public._evdeyim_me_can_see_profile(uuid) from public, anon;
grant execute on function public._evdeyim_me_can_see_profile(uuid) to authenticated;

create or replace function public._evdeyim_me_can_see_obligation(p_obligation_id uuid)
returns boolean
language sql stable security definer set search_path = public, pg_temp
as $$
  select auth.uid() is not null and exists (
    select 1
    from public.shared_obligations o
    where o.id = p_obligation_id
      and (
        o.creditor_id = auth.uid()
        or o.debtor_id = auth.uid()
        or (o.group_id is not null and public._evdeyim_me_in_group(o.group_id))
      )
  );
$$;
revoke all on function public._evdeyim_me_can_see_obligation(uuid) from public, anon;
grant execute on function public._evdeyim_me_can_see_obligation(uuid) to authenticated;

-- Minimal defense-in-depth SELECT policies (no INSERT/UPDATE/DELETE policies).
drop policy if exists shared_profiles_read on public.shared_profiles;
create policy shared_profiles_read
  on public.shared_profiles for select to authenticated
  using (public._evdeyim_me_can_see_profile(user_id));

drop policy if exists shared_groups_read on public.shared_groups;
create policy shared_groups_read
  on public.shared_groups for select to authenticated
  using (public._evdeyim_me_in_group(id));

drop policy if exists shared_group_members_read on public.shared_group_members;
create policy shared_group_members_read
  on public.shared_group_members for select to authenticated
  using (public._evdeyim_me_in_group(group_id));

drop policy if exists shared_group_invites_admin_read on public.shared_group_invites;
create policy shared_group_invites_admin_read
  on public.shared_group_invites for select to authenticated
  using (public._evdeyim_me_is_group_admin(group_id));

drop policy if exists shared_expenses_read on public.shared_expenses;
create policy shared_expenses_read
  on public.shared_expenses for select to authenticated
  using (public._evdeyim_me_in_group(group_id));

drop policy if exists shared_obligations_read on public.shared_obligations;
create policy shared_obligations_read
  on public.shared_obligations for select to authenticated
  using (
    creditor_id = (select auth.uid())
    or debtor_id = (select auth.uid())
    or (group_id is not null and public._evdeyim_me_in_group(group_id))
  );

drop policy if exists shared_events_read on public.shared_events;
create policy shared_events_read
  on public.shared_events for select to authenticated
  using (
    (group_id is not null and public._evdeyim_me_in_group(group_id))
    or (
      group_id is null
      and obligation_id is not null
      and public._evdeyim_me_can_see_obligation(obligation_id)
    )
  );

-- ============================================================================
-- 3. Internal Helpers (revoked from public, anon and authenticated)
-- ============================================================================

-- Pure PostgreSQL 15+ unambiguous 32-character code generator (zero extension deps).
create or replace function public._evdeyim_random_code(p_len int)
returns text
language plpgsql volatile set search_path = public, pg_temp
as $$
declare
  v_alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_result text := '';
  v_bytes bytea;
  v_i int := 0;
  v_chunk_idx int := 16;
begin
  if p_len is null or p_len <= 0 then
    raise exception 'Kod uzunluğu sıfırdan büyük olmalıdır.';
  end if;
  while v_i < p_len loop
    if v_chunk_idx >= 16 then
      v_bytes := decode(
        md5(gen_random_uuid()::text || ':' || gen_random_uuid()::text),
        'hex'
      );
      v_chunk_idx := 0;
    end if;
    v_result := v_result || substr(
      v_alphabet,
      (get_byte(v_bytes, v_chunk_idx) % 32) + 1,
      1
    );
    v_chunk_idx := v_chunk_idx + 1;
    v_i := v_i + 1;
  end loop;
  return v_result;
end;
$$;
revoke all on function public._evdeyim_random_code(int)
  from public, anon, authenticated;

create or replace function public._evdeyim_default_display_name(p_user_id uuid)
returns text
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_meta jsonb;
  v_email text;
  v_name text;
begin
  select raw_user_meta_data, email
  into v_meta, v_email
  from auth.users
  where id = p_user_id;

  v_name := nullif(btrim(coalesce(
    v_meta ->> 'display_name',
    v_meta ->> 'full_name',
    v_meta ->> 'name',
    ''
  )), '');

  if v_name is null and v_email is not null then
    v_name := nullif(btrim(split_part(v_email, '@', 1)), '');
  end if;

  return left(coalesce(v_name, 'Kullanıcı'), 60);
end;
$$;
revoke all on function public._evdeyim_default_display_name(uuid)
  from public, anon, authenticated;

create or replace function public._evdeyim_ensure_profile_for_user(
  p_user_id uuid,
  p_display_name text default null
)
returns public.shared_profiles
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_profile public.shared_profiles%rowtype;
  v_name text;
  v_final_name text;
  v_code text;
  v_attempt int;
begin
  if p_user_id is null then
    raise exception 'Geçersiz kullanıcı kimliği.';
  end if;

  if p_display_name is not null then
    v_name := btrim(p_display_name);
    if length(v_name) = 0 then
      raise exception 'Görünen ad boş olamaz.';
    end if;
    if length(v_name) > 80 then
      raise exception 'Görünen ad en fazla 80 karakter olabilir.';
    end if;
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended('evdeyim:profile:' || p_user_id::text, 0)
  );

  select * into v_profile
  from public.shared_profiles
  where user_id = p_user_id;

  if found then
    if v_name is not null and v_name <> v_profile.display_name then
      update public.shared_profiles
      set display_name = v_name,
          updated_at = now()
      where user_id = p_user_id
      returning * into v_profile;
    end if;
    return v_profile;
  end if;

  v_final_name := coalesce(v_name, public._evdeyim_default_display_name(p_user_id));

  for v_attempt in 1..32 loop
    v_code := 'PD-' || public._evdeyim_random_code(6);
    insert into public.shared_profiles(user_id, display_name, user_code)
    values (p_user_id, v_final_name, v_code)
    on conflict (user_code) do nothing
    returning * into v_profile;

    if found then
      return v_profile;
    end if;
  end loop;

  raise exception 'Benzersiz kullanıcı kodu üretilemedi, tekrar deneyin.';
end;
$$;
revoke all on function public._evdeyim_ensure_profile_for_user(uuid, text)
  from public, anon, authenticated;

create or replace function public._evdeyim_create_invite(
  p_group_id uuid,
  p_actor_id uuid,
  p_ttl_hours int,
  p_max_uses int default null
)
returns public.shared_group_invites
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_invite public.shared_group_invites%rowtype;
  v_code text;
  v_attempt int;
begin
  for v_attempt in 1..32 loop
    v_code := public._evdeyim_random_code(4) || '-' || public._evdeyim_random_code(4);
    insert into public.shared_group_invites(
      group_id, code, created_by, expires_at, max_uses
    )
    values (
      p_group_id,
      v_code,
      p_actor_id,
      now() + make_interval(hours => p_ttl_hours),
      p_max_uses
    )
    on conflict (code) do nothing
    returning * into v_invite;

    if found then
      return v_invite;
    end if;
  end loop;

  raise exception 'Benzersiz davet kodu üretilemedi, tekrar deneyin.';
end;
$$;
revoke all on function public._evdeyim_create_invite(uuid, uuid, int, int)
  from public, anon, authenticated;

-- ============================================================================
-- 4. Public RPCs (authenticated only)
-- ============================================================================

-- RPC 1: Ensure or update caller's shared profile.
create or replace function public.ensure_shared_profile(
  p_display_name text default null
)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_me uuid := auth.uid();
  v_profile public.shared_profiles%rowtype;
begin
  if v_me is null then
    raise exception 'Bu işlem için giriş yapmanız gerekiyor.';
  end if;

  v_profile := public._evdeyim_ensure_profile_for_user(v_me, p_display_name);

  return jsonb_build_object(
    'user_id', v_profile.user_id,
    'display_name', v_profile.display_name,
    'user_code', v_profile.user_code
  );
end;
$$;
revoke all on function public.ensure_shared_profile(text) from public, anon;
grant execute on function public.ensure_shared_profile(text) to authenticated;

-- RPC 2: Lookup another user by user_code or exact email (never returns email).
create or replace function public.lookup_shared_user(p_identifier text)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_me uuid := auth.uid();
  v_raw text := btrim(coalesce(p_identifier, ''));
  v_clean text;
  v_code text;
  v_target_id uuid;
  v_profile public.shared_profiles%rowtype;
begin
  if v_me is null then
    raise exception 'Bu işlem için giriş yapmanız gerekiyor.';
  end if;

  if length(v_raw) = 0 then
    raise exception 'Kullanıcı kodu veya e-posta adresi girin.';
  end if;

  if position('@' in v_raw) > 0 then
    select u.id
    into v_target_id
    from auth.users u
    where lower(u.email) = lower(v_raw)
      and u.deleted_at is null
    limit 1;

    if v_target_id is null then
      raise exception 'Bu e-posta adresiyle kayıtlı kullanıcı bulunamadı.';
    end if;

    if v_target_id = v_me then
      raise exception 'Kendinizi karşı taraf olarak seçemezsiniz.';
    end if;

    v_profile := public._evdeyim_ensure_profile_for_user(v_target_id, null);
  else
    v_clean := upper(regexp_replace(v_raw, '[^A-Za-z0-9]', '', 'g'));
    if length(v_clean) = 8 and left(v_clean, 2) = 'PD' then
      v_code := 'PD-' || substr(v_clean, 3, 6);
    else
      v_code := upper(v_raw);
    end if;

    select * into v_profile
    from public.shared_profiles
    where upper(user_code) = v_code
    limit 1;

    if not found then
      raise exception 'Bu kullanıcı koduna sahip hesap bulunamadı.';
    end if;

    if v_profile.user_id = v_me then
      raise exception 'Kendinizi karşı taraf olarak seçemezsiniz.';
    end if;
  end if;

  return jsonb_build_object(
    'user_id', v_profile.user_id,
    'display_name', v_profile.display_name,
    'user_code', v_profile.user_code
  );
end;
$$;
revoke all on function public.lookup_shared_user(text) from public, anon;
grant execute on function public.lookup_shared_user(text) to authenticated;

-- RPC 3: Create a shared group, add creator as admin, issue 7-day invite code.
create or replace function public.create_shared_group(
  p_name text,
  p_description text default ''
)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_me uuid := auth.uid();
  v_name text := btrim(coalesce(p_name, ''));
  v_desc text := btrim(coalesce(p_description, ''));
  v_group public.shared_groups%rowtype;
  v_invite public.shared_group_invites%rowtype;
begin
  if v_me is null then
    raise exception 'Bu işlem için giriş yapmanız gerekiyor.';
  end if;

  if length(v_name) = 0 then
    raise exception 'Grup adı boş olamaz.';
  end if;
  if length(v_name) > 80 then
    raise exception 'Grup adı en fazla 80 karakter olabilir.';
  end if;
  if length(v_desc) > 500 then
    raise exception 'Grup açıklaması en fazla 500 karakter olabilir.';
  end if;

  perform public._evdeyim_ensure_profile_for_user(v_me, null);

  insert into public.shared_groups(name, description, created_by)
  values (v_name, v_desc, v_me)
  returning * into v_group;

  insert into public.shared_group_members(group_id, user_id, role)
  values (v_group.id, v_me, 'admin');

  v_invite := public._evdeyim_create_invite(v_group.id, v_me, 168, null);

  insert into public.shared_events(group_id, actor_id, event_type, detail)
  values (v_group.id, v_me, 'group_created', v_group.name);

  return jsonb_build_object(
    'id', v_group.id,
    'name', v_group.name,
    'description', v_group.description,
    'created_by', v_group.created_by,
    'created_at', v_group.created_at,
    'invite_code', v_invite.code,
    'invite_expires_at', v_invite.expires_at
  );
end;
$$;
revoke all on function public.create_shared_group(text, text) from public, anon;
grant execute on function public.create_shared_group(text, text) to authenticated;

-- RPC 4: Rotate invite code (admin only, 1..720 hours).
create or replace function public.rotate_group_invite(
  p_group_id uuid,
  p_ttl_hours int default 168,
  p_max_uses int default null
)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_me uuid := auth.uid();
  v_group public.shared_groups%rowtype;
  v_invite public.shared_group_invites%rowtype;
begin
  if v_me is null then
    raise exception 'Bu işlem için giriş yapmanız gerekiyor.';
  end if;
  if p_group_id is null then
    raise exception 'Grup seçilmedi.';
  end if;
  if p_ttl_hours is null or p_ttl_hours < 1 or p_ttl_hours > 720 then
    raise exception 'Davet süresi 1 ile 720 saat arasında olmalıdır.';
  end if;
  if p_max_uses is not null and p_max_uses <= 0 then
    raise exception 'Kullanım limiti sıfırdan büyük olmalıdır.';
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended('evdeyim:group:' || p_group_id::text, 0)
  );

  select * into v_group
  from public.shared_groups
  where id = p_group_id and not archived;
  if not found then
    raise exception 'Grup bulunamadı veya arşivlenmiş.';
  end if;

  if not exists (
    select 1
    from public.shared_group_members
    where group_id = p_group_id
      and user_id = v_me
      and role = 'admin'
  ) then
    raise exception 'Davet kodu yalnızca grup yöneticisi tarafından yenilenebilir.';
  end if;

  update public.shared_group_invites
  set revoked_at = now()
  where group_id = p_group_id
    and revoked_at is null;

  v_invite := public._evdeyim_create_invite(p_group_id, v_me, p_ttl_hours, p_max_uses);

  insert into public.shared_events(group_id, actor_id, event_type, detail)
  values (p_group_id, v_me, 'invite_rotated', p_ttl_hours::text || ' saat');

  return jsonb_build_object(
    'id', v_invite.id,
    'code', v_invite.code,
    'expires_at', v_invite.expires_at,
    'max_uses', v_invite.max_uses,
    'use_count', v_invite.use_count
  );
end;
$$;
revoke all on function public.rotate_group_invite(uuid, int, int) from public, anon;
grant execute on function public.rotate_group_invite(uuid, int, int) to authenticated;

-- RPC 5: Revoke active invite codes (admin only).
create or replace function public.revoke_group_invite(p_group_id uuid)
returns void
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_me uuid := auth.uid();
  v_group public.shared_groups%rowtype;
begin
  if v_me is null then
    raise exception 'Bu işlem için giriş yapmanız gerekiyor.';
  end if;
  if p_group_id is null then
    raise exception 'Grup seçilmedi.';
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended('evdeyim:group:' || p_group_id::text, 0)
  );

  select * into v_group
  from public.shared_groups
  where id = p_group_id and not archived;
  if not found then
    raise exception 'Grup bulunamadı veya arşivlenmiş.';
  end if;

  if not exists (
    select 1
    from public.shared_group_members
    where group_id = p_group_id
      and user_id = v_me
      and role = 'admin'
  ) then
    raise exception 'Davet kodu yalnızca grup yöneticisi tarafından iptal edilebilir.';
  end if;

  update public.shared_group_invites
  set revoked_at = now()
  where group_id = p_group_id
    and revoked_at is null;

  if found then
    insert into public.shared_events(group_id, actor_id, event_type, detail)
    values (p_group_id, v_me, 'invite_revoked', '');
  end if;
end;
$$;
revoke all on function public.revoke_group_invite(uuid) from public, anon;
grant execute on function public.revoke_group_invite(uuid) to authenticated;

-- RPC 6: Join a group with an invite code (authenticated users only).
create or replace function public.join_group_by_code(p_code text)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_me uuid := auth.uid();
  v_clean text := upper(regexp_replace(trim(coalesce(p_code, '')), '[^A-Za-z0-9]', '', 'g'));
  v_invite_id uuid;
  v_group_id uuid;
  v_invite public.shared_group_invites%rowtype;
  v_group public.shared_groups%rowtype;
begin
  if v_me is null then
    raise exception 'Bu işlem için giriş yapmanız gerekiyor.';
  end if;

  if length(v_clean) < 6 then
    raise exception 'Geçersiz davet kodu.';
  end if;

  -- Lookup invite ID first, then acquire group advisory lock before row lock
  -- to preserve a strict global lock order across all group mutations.
  if length(v_clean) = 8 then
    select id, group_id
    into v_invite_id, v_group_id
    from public.shared_group_invites
    where code = substr(v_clean, 1, 4) || '-' || substr(v_clean, 5, 4);
  end if;

  if v_invite_id is null then
    select id, group_id
    into v_invite_id, v_group_id
    from public.shared_group_invites
    where upper(regexp_replace(code, '[^A-Za-z0-9]', '', 'g')) = v_clean
    order by created_at desc
    limit 1;
  end if;

  if v_invite_id is null then
    raise exception 'Davet kodu bulunamadı.';
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended('evdeyim:group:' || v_group_id::text, 0)
  );

  select * into v_invite
  from public.shared_group_invites
  where id = v_invite_id
  for update;

  if not found then
    raise exception 'Davet kodu bulunamadı.';
  end if;

  select * into v_group
  from public.shared_groups
  where id = v_invite.group_id;

  if not found or v_group.archived then
    raise exception 'Bu grup artık aktif değil.';
  end if;

  if v_invite.revoked_at is not null then
    raise exception 'Bu davet kodu iptal edilmiş.';
  end if;

  if v_invite.expires_at <= now() then
    raise exception 'Bu davet kodunun süresi dolmuş.';
  end if;

  if v_invite.max_uses is not null and v_invite.use_count >= v_invite.max_uses then
    raise exception 'Bu davet kodunun kullanım limiti dolmuş.';
  end if;

  if exists (
    select 1
    from public.shared_group_members
    where group_id = v_group.id and user_id = v_me
  ) then
    return jsonb_build_object(
      'group_id', v_group.id,
      'group_name', v_group.name,
      'already_member', true
    );
  end if;

  perform public._evdeyim_ensure_profile_for_user(v_me, null);

  insert into public.shared_group_members(group_id, user_id, role)
  values (v_group.id, v_me, 'member');

  update public.shared_group_invites
  set use_count = use_count + 1
  where id = v_invite.id;

  insert into public.shared_events(group_id, actor_id, event_type, detail)
  values (v_group.id, v_me, 'member_joined', v_group.name);

  return jsonb_build_object(
    'group_id', v_group.id,
    'group_name', v_group.name,
    'already_member', false
  );
end;
$$;
revoke all on function public.join_group_by_code(text) from public, anon;
grant execute on function public.join_group_by_code(text) to authenticated;

-- RPC 7: Leave a shared group (blocks on open obligations, promotes oldest member).
create or replace function public.leave_shared_group(p_group_id uuid)
returns void
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_me uuid := auth.uid();
  v_my_role text;
  v_remaining int;
  v_next_admin uuid;
begin
  if v_me is null then
    raise exception 'Bu işlem için giriş yapmanız gerekiyor.';
  end if;
  if p_group_id is null then
    raise exception 'Grup seçilmedi.';
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended('evdeyim:group:' || p_group_id::text, 0)
  );

  select role into v_my_role
  from public.shared_group_members
  where group_id = p_group_id and user_id = v_me;

  if not found then
    raise exception 'Bu grubun üyesi değilsiniz.';
  end if;

  if exists (
    select 1
    from public.shared_obligations
    where group_id = p_group_id
      and (creditor_id = v_me or debtor_id = v_me)
      and status in ('pending_approval', 'active', 'disputed', 'payment_pending')
  ) then
    raise exception 'Grupta açık veya onay bekleyen borcunuz/alacağınız varken ayrılamazsınız.';
  end if;

  delete from public.shared_group_members
  where group_id = p_group_id and user_id = v_me;

  insert into public.shared_events(group_id, actor_id, event_type, detail)
  values (p_group_id, v_me, 'member_left', '');

  select count(*) into v_remaining
  from public.shared_group_members
  where group_id = p_group_id;

  if v_remaining = 0 then
    update public.shared_groups
    set archived = true,
        updated_at = now()
    where id = p_group_id;

    update public.shared_group_invites
    set revoked_at = now()
    where group_id = p_group_id and revoked_at is null;
  elsif v_my_role = 'admin' and not exists (
    select 1
    from public.shared_group_members
    where group_id = p_group_id and role = 'admin'
  ) then
    select user_id into v_next_admin
    from public.shared_group_members
    where group_id = p_group_id
    order by joined_at asc, user_id asc
    limit 1;

    update public.shared_group_members
    set role = 'admin'
    where group_id = p_group_id and user_id = v_next_admin;
  end if;
end;
$$;
revoke all on function public.leave_shared_group(uuid) from public, anon;
grant execute on function public.leave_shared_group(uuid) to authenticated;

-- RPC 8: Create a shared group expense and pending_approval obligations.
create or replace function public.create_group_expense(
  p_group_id uuid,
  p_title text,
  p_total_cents bigint,
  p_expense_date text,
  p_payer_id uuid,
  p_split_mode text,
  p_shares jsonb
)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_me uuid := auth.uid();
  v_title text := btrim(coalesce(p_title, ''));
  v_expense_date text := btrim(coalesce(p_expense_date, ''));
  v_row record;
  v_elem jsonb;
  v_uid_text text;
  v_cents_text text;
  v_uid uuid;
  v_cents bigint;
  v_sum bigint := 0;
  v_payer_share bigint := 0;
  v_share_users uuid[] := '{}'::uuid[];
  v_share_cents bigint[] := '{}'::bigint[];
  v_expense_id uuid;
  v_created_count int := 0;
  v_idx int;
begin
  if v_me is null then
    raise exception 'Bu işlem için giriş yapmanız gerekiyor.';
  end if;
  if p_group_id is null then
    raise exception 'Grup seçilmedi.';
  end if;
  if length(v_title) = 0 then
    raise exception 'Harcama başlığı boş olamaz.';
  end if;
  if length(v_title) > 200 then
    raise exception 'Harcama başlığı en fazla 200 karakter olabilir.';
  end if;
  if p_total_cents is null or p_total_cents <= 0 then
    raise exception 'Toplam tutar sıfırdan büyük olmalıdır.';
  end if;
  if length(v_expense_date) = 0 or length(v_expense_date) > 32 then
    raise exception 'Geçerli bir harcama tarihi girin.';
  end if;
  if p_payer_id is null then
    raise exception 'Ödeyen kişi seçilmedi.';
  end if;
  if p_split_mode is null or p_split_mode not in ('equal', 'custom') then
    raise exception 'Geçersiz bölüştürme modu.';
  end if;
  if p_shares is null
      or jsonb_typeof(p_shares) <> 'array'
      or jsonb_array_length(p_shares) = 0 then
    raise exception 'En az bir katılımcı payı belirtilmelidir.';
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended('evdeyim:group:' || p_group_id::text, 0)
  );

  if not exists (
    select 1 from public.shared_groups where id = p_group_id and not archived
  ) then
    raise exception 'Grup bulunamadı veya arşivlenmiş.';
  end if;

  if not exists (
    select 1
    from public.shared_group_members
    where group_id = p_group_id and user_id = v_me
  ) then
    raise exception 'Bu grubun üyesi değilsiniz.';
  end if;

  if not exists (
    select 1
    from public.shared_group_members
    where group_id = p_group_id and user_id = p_payer_id
  ) then
    raise exception 'Ödeyen kişi bu grubun üyesi değil.';
  end if;

  for v_row in
    select value as elem from jsonb_array_elements(p_shares)
  loop
    v_elem := v_row.elem;
    if v_elem is null or jsonb_typeof(v_elem) <> 'object' then
      raise exception 'Geçersiz pay kaydı.';
    end if;

    v_uid_text := nullif(btrim(coalesce(
      v_elem ->> 'user_id',
      v_elem ->> 'userId',
      ''
    )), '');
    if v_uid_text is null
        or v_uid_text !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      raise exception 'Paylaşım listesinde geçersiz kullanıcı kimliği var.';
    end if;
    v_uid := v_uid_text::uuid;

    v_cents_text := v_elem ->> 'cents';
    if v_cents_text is null
        or v_cents_text !~ '^[1-9][0-9]*$'
        or length(v_cents_text) > 15 then
      raise exception 'Her pay sıfırdan büyük bir tam kuruş tutarı olmalıdır.';
    end if;
    v_cents := v_cents_text::bigint;

    if v_uid = any(v_share_users) then
      raise exception 'Aynı üye paylaşım listesinde birden fazla yer alamaz.';
    end if;

    if not exists (
      select 1
      from public.shared_group_members
      where group_id = p_group_id and user_id = v_uid
    ) then
      raise exception 'Paylaşım listesindeki tüm kişiler grup üyesi olmalıdır.';
    end if;

    v_share_users := array_append(v_share_users, v_uid);
    v_share_cents := array_append(v_share_cents, v_cents);
    v_sum := v_sum + v_cents;
    if v_uid = p_payer_id then
      v_payer_share := v_cents;
    end if;
  end loop;

  if v_sum <> p_total_cents then
    raise exception 'Payların toplamı harcama tutarına eşit olmalıdır.';
  end if;

  insert into public.shared_expenses(
    group_id, title, total_cents, expense_date,
    payer_id, payer_share_cents, split_mode, version, created_by
  )
  values (
    p_group_id, v_title, p_total_cents, v_expense_date,
    p_payer_id, v_payer_share, p_split_mode, 1, v_me
  )
  returning id into v_expense_id;

  for v_idx in 1..coalesce(array_length(v_share_users, 1), 0) loop
    v_uid := v_share_users[v_idx];
    v_cents := v_share_cents[v_idx];
    if v_uid <> p_payer_id then
      insert into public.shared_obligations(
        group_id, expense_id, creditor_id, debtor_id,
        created_by, approval_required_by,
        cents, previous_cents, description, due_date,
        status, version
      )
      values (
        p_group_id, v_expense_id, p_payer_id, v_uid,
        v_me, v_uid,
        v_cents, null, v_title, v_expense_date,
        'pending_approval', 1
      );
      v_created_count := v_created_count + 1;
    end if;
  end loop;

  insert into public.shared_events(group_id, expense_id, actor_id, event_type, detail)
  values (p_group_id, v_expense_id, v_me, 'expense_created', v_title);

  return jsonb_build_object(
    'expense_id', v_expense_id,
    'created_obligations', v_created_count
  );
end;
$$;
revoke all on function public.create_group_expense(
  uuid, text, bigint, text, uuid, text, jsonb
) from public, anon;
grant execute on function public.create_group_expense(
  uuid, text, bigint, text, uuid, text, jsonb
) to authenticated;

-- RPC 9: Update a shared group expense with selective re-approval and settled protection.
create or replace function public.update_group_expense(
  p_expense_id uuid,
  p_title text,
  p_total_cents bigint,
  p_expense_date text,
  p_payer_id uuid,
  p_split_mode text,
  p_shares jsonb
)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_me uuid := auth.uid();
  v_group_id uuid;
  v_exp public.shared_expenses%rowtype;
  v_my_role text;
  v_title text := btrim(coalesce(p_title, ''));
  v_expense_date text := btrim(coalesce(p_expense_date, ''));
  v_row record;
  v_elem jsonb;
  v_uid_text text;
  v_cents_text text;
  v_uid uuid;
  v_cents bigint;
  v_sum bigint := 0;
  v_payer_share bigint := 0;
  v_share_users uuid[] := '{}'::uuid[];
  v_share_cents bigint[] := '{}'::bigint[];
  v_new_shares jsonb := '{}'::jsonb;
  v_existing_debtors uuid[] := '{}'::uuid[];
  v_ob public.shared_obligations%rowtype;
  v_new_cents bigint;
  v_changed boolean;
  v_reapproval_count int := 0;
  v_new_version int;
  v_idx int;
begin
  if v_me is null then
    raise exception 'Bu işlem için giriş yapmanız gerekiyor.';
  end if;
  if p_expense_id is null then
    raise exception 'Harcama seçilmedi.';
  end if;
  if length(v_title) = 0 then
    raise exception 'Harcama başlığı boş olamaz.';
  end if;
  if length(v_title) > 200 then
    raise exception 'Harcama başlığı en fazla 200 karakter olabilir.';
  end if;
  if p_total_cents is null or p_total_cents <= 0 then
    raise exception 'Toplam tutar sıfırdan büyük olmalıdır.';
  end if;
  if length(v_expense_date) = 0 or length(v_expense_date) > 32 then
    raise exception 'Geçerli bir harcama tarihi girin.';
  end if;
  if p_payer_id is null then
    raise exception 'Ödeyen kişi seçilmedi.';
  end if;
  if p_split_mode is null or p_split_mode not in ('equal', 'custom') then
    raise exception 'Geçersiz bölüştürme modu.';
  end if;
  if p_shares is null
      or jsonb_typeof(p_shares) <> 'array'
      or jsonb_array_length(p_shares) = 0 then
    raise exception 'En az bir katılımcı payı belirtilmelidir.';
  end if;

  select group_id into v_group_id
  from public.shared_expenses
  where id = p_expense_id;

  if v_group_id is null then
    raise exception 'Harcama bulunamadı.';
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended('evdeyim:group:' || v_group_id::text, 0)
  );

  select * into v_exp
  from public.shared_expenses
  where id = p_expense_id
  for update;

  if not found then
    raise exception 'Harcama bulunamadı.';
  end if;

  if not exists (
    select 1 from public.shared_groups where id = v_group_id and not archived
  ) then
    raise exception 'Arşivlenmiş grupta harcama düzenlenemez.';
  end if;

  select role into v_my_role
  from public.shared_group_members
  where group_id = v_group_id and user_id = v_me;

  if not found then
    raise exception 'Bu grubun üyesi değilsiniz.';
  end if;

  if v_me <> v_exp.created_by
      and v_me <> v_exp.payer_id
      and v_my_role <> 'admin' then
    raise exception 'Bu harcamayı yalnızca oluşturan kişi, ödeyen kişi veya grup yöneticisi düzenleyebilir.';
  end if;

  if p_payer_id <> v_exp.payer_id and not exists (
    select 1
    from public.shared_group_members
    where group_id = v_group_id and user_id = p_payer_id
  ) then
    raise exception 'Yeni ödeyen kişi bu grubun üyesi olmalıdır.';
  end if;

  for v_row in
    select value as elem from jsonb_array_elements(p_shares)
  loop
    v_elem := v_row.elem;
    if v_elem is null or jsonb_typeof(v_elem) <> 'object' then
      raise exception 'Geçersiz pay kaydı.';
    end if;

    v_uid_text := nullif(btrim(coalesce(
      v_elem ->> 'user_id',
      v_elem ->> 'userId',
      ''
    )), '');
    if v_uid_text is null
        or v_uid_text !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      raise exception 'Paylaşım listesinde geçersiz kullanıcı kimliği var.';
    end if;
    v_uid := v_uid_text::uuid;

    v_cents_text := v_elem ->> 'cents';
    if v_cents_text is null
        or v_cents_text !~ '^[1-9][0-9]*$'
        or length(v_cents_text) > 15 then
      raise exception 'Her pay sıfırdan büyük bir tam kuruş tutarı olmalıdır.';
    end if;
    v_cents := v_cents_text::bigint;

    if v_uid = any(v_share_users) then
      raise exception 'Aynı üye paylaşım listesinde birden fazla yer alamaz.';
    end if;

    -- Allow current group members, or an already-settled/existing participant
    -- who left the group after settling their share.
    if not exists (
      select 1
      from public.shared_group_members
      where group_id = v_group_id and user_id = v_uid
    ) and v_uid <> v_exp.payer_id and not exists (
      select 1
      from public.shared_obligations
      where expense_id = p_expense_id
        and debtor_id = v_uid
        and status <> 'cancelled'
    ) then
      raise exception 'Paylaşım listesindeki tüm yeni kişiler grup üyesi olmalıdır.';
    end if;

    v_share_users := array_append(v_share_users, v_uid);
    v_share_cents := array_append(v_share_cents, v_cents);
    v_new_shares := v_new_shares || jsonb_build_object(v_uid::text, v_cents);
    v_sum := v_sum + v_cents;
    if v_uid = p_payer_id then
      v_payer_share := v_cents;
    end if;
  end loop;

  if v_sum <> p_total_cents then
    raise exception 'Payların toplamı harcama tutarına eşit olmalıdır.';
  end if;

  -- Lock all existing obligations deterministically and enforce settled invariants first.
  for v_ob in
    select *
    from public.shared_obligations
    where expense_id = p_expense_id
    order by id
    for update
  loop
    v_existing_debtors := array_append(v_existing_debtors, v_ob.debtor_id);

    if v_ob.status = 'settled' then
      v_new_cents := (v_new_shares ->> v_ob.debtor_id::text)::bigint;
      if v_ob.debtor_id = p_payer_id then
        raise exception 'Ödenmiş bir payın borçlusu harcamanın ödeyeni yapılamaz.';
      end if;
      if v_new_cents is null then
        raise exception 'Ödenmiş paya sahip üye harcamadan çıkarılamaz.';
      end if;
      if v_new_cents <> v_ob.cents then
        raise exception 'Ödenmiş bir payın tutarı değiştirilemez.';
      end if;
      if p_payer_id <> v_ob.creditor_id then
        raise exception 'Ödenmiş pay varken harcamanın ödeyen kişisi değiştirilemez.';
      end if;
    end if;
  end loop;

  -- Reconcile existing obligations (cancel removed, reactivate re-added,
  -- selectively request re-approval only for changed obligations).
  for v_ob in
    select *
    from public.shared_obligations
    where expense_id = p_expense_id
    order by id
  loop
    if v_ob.status = 'settled' then
      continue;
    end if;

    v_new_cents := (v_new_shares ->> v_ob.debtor_id::text)::bigint;

    -- Removed from shares or promoted to payer: cancel without violating creditor<>debtor.
    if v_new_cents is null or v_ob.debtor_id = p_payer_id then
      if v_ob.status <> 'cancelled' then
        update public.shared_obligations
        set status = 'cancelled',
            payment_marked_at = null,
            payment_note = null,
            version = v_ob.version + 1,
            updated_at = now()
        where id = v_ob.id;
      end if;
      continue;
    end if;

    -- Previously cancelled member re-added to this expense: reactivate single row.
    if v_ob.status = 'cancelled' then
      update public.shared_obligations
      set creditor_id = p_payer_id,
          created_by = v_me,
          approval_required_by = v_ob.debtor_id,
          cents = v_new_cents,
          previous_cents = null,
          description = v_title,
          due_date = v_expense_date,
          status = 'pending_approval',
          dispute_reason = null,
          payment_note = null,
          approved_at = null,
          payment_marked_at = null,
          settled_at = null,
          version = v_ob.version + 1,
          updated_at = now()
      where id = v_ob.id;
      v_reapproval_count := v_reapproval_count + 1;
      continue;
    end if;

    v_changed := (
      v_new_cents <> v_ob.cents
      or p_payer_id <> v_ob.creditor_id
      or v_title <> v_ob.description
      or v_expense_date <> v_ob.due_date
    );

    if v_changed then
      update public.shared_obligations
      set creditor_id = p_payer_id,
          approval_required_by = v_ob.debtor_id,
          previous_cents = v_ob.cents,
          cents = v_new_cents,
          description = v_title,
          due_date = v_expense_date,
          status = 'pending_approval',
          dispute_reason = null,
          payment_note = null,
          approved_at = null,
          payment_marked_at = null,
          version = v_ob.version + 1,
          updated_at = now()
      where id = v_ob.id;
      v_reapproval_count := v_reapproval_count + 1;
    end if;
  end loop;

  -- Insert obligations for brand-new debtors not previously present on this expense.
  for v_idx in 1..coalesce(array_length(v_share_users, 1), 0) loop
    v_uid := v_share_users[v_idx];
    v_cents := v_share_cents[v_idx];
    if v_uid <> p_payer_id and not (v_uid = any(v_existing_debtors)) then
      insert into public.shared_obligations(
        group_id, expense_id, creditor_id, debtor_id,
        created_by, approval_required_by,
        cents, previous_cents, description, due_date,
        status, version
      )
      values (
        v_group_id, p_expense_id, p_payer_id, v_uid,
        v_me, v_uid,
        v_cents, null, v_title, v_expense_date,
        'pending_approval', 1
      );
      v_reapproval_count := v_reapproval_count + 1;
    end if;
  end loop;

  v_new_version := v_exp.version + 1;

  update public.shared_expenses
  set title = v_title,
      total_cents = p_total_cents,
      expense_date = v_expense_date,
      payer_id = p_payer_id,
      payer_share_cents = v_payer_share,
      split_mode = p_split_mode,
      version = v_new_version,
      updated_at = now()
  where id = p_expense_id;

  insert into public.shared_events(group_id, expense_id, actor_id, event_type, detail)
  values (
    v_group_id,
    p_expense_id,
    v_me,
    'expense_updated',
    v_title || ' (v' || v_new_version::text || ')'
  );

  return jsonb_build_object(
    'expense_id', p_expense_id,
    'reapproval_count', v_reapproval_count
  );
end;
$$;
revoke all on function public.update_group_expense(
  uuid, text, bigint, text, uuid, text, jsonb
) from public, anon;
grant execute on function public.update_group_expense(
  uuid, text, bigint, text, uuid, text, jsonb
) to authenticated;

-- RPC 10: Create an individual mutual debt request (group_id/expense_id = null).
create or replace function public.create_mutual_debt(
  p_counterparty_id uuid,
  p_cents bigint,
  p_description text,
  p_due_date text,
  p_creator_is_creditor boolean
)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_me uuid := auth.uid();
  v_desc text := btrim(coalesce(p_description, ''));
  v_due text := btrim(coalesce(p_due_date, ''));
  v_creditor uuid;
  v_debtor uuid;
  v_obligation_id uuid;
begin
  if v_me is null then
    raise exception 'Bu işlem için giriş yapmanız gerekiyor.';
  end if;
  if p_counterparty_id is null then
    raise exception 'Karşı taraf seçilmedi.';
  end if;
  if p_counterparty_id = v_me then
    raise exception 'Kendinizle karşılıklı borç oluşturamazsınız.';
  end if;
  if p_cents is null or p_cents <= 0 then
    raise exception 'Tutar sıfırdan büyük olmalıdır.';
  end if;
  if length(v_desc) = 0 then
    raise exception 'Açıklama boş olamaz.';
  end if;
  if length(v_desc) > 500 then
    raise exception 'Açıklama en fazla 500 karakter olabilir.';
  end if;
  if length(v_due) = 0 or length(v_due) > 32 then
    raise exception 'Geçerli bir tarih girin.';
  end if;
  if p_creator_is_creditor is null then
    raise exception 'Borç yönü belirtilmelidir.';
  end if;

  if not exists (
    select 1 from auth.users where id = p_counterparty_id and deleted_at is null
  ) then
    raise exception 'Karşı taraf kullanıcı bulunamadı.';
  end if;

  perform public._evdeyim_ensure_profile_for_user(v_me, null);
  perform public._evdeyim_ensure_profile_for_user(p_counterparty_id, null);

  if p_creator_is_creditor then
    v_creditor := v_me;
    v_debtor := p_counterparty_id;
  else
    v_creditor := p_counterparty_id;
    v_debtor := v_me;
  end if;

  insert into public.shared_obligations(
    group_id, expense_id, creditor_id, debtor_id,
    created_by, approval_required_by,
    cents, previous_cents, description, due_date,
    status, version
  )
  values (
    null, null, v_creditor, v_debtor,
    v_me, p_counterparty_id,
    p_cents, null, v_desc, v_due,
    'pending_approval', 1
  )
  returning id into v_obligation_id;

  insert into public.shared_events(
    group_id, expense_id, obligation_id, actor_id, event_type, detail
  )
  values (null, null, v_obligation_id, v_me, 'mutual_debt_created', v_desc);

  return jsonb_build_object('obligation_id', v_obligation_id);
end;
$$;
revoke all on function public.create_mutual_debt(
  uuid, bigint, text, text, boolean
) from public, anon;
grant execute on function public.create_mutual_debt(
  uuid, bigint, text, text, boolean
) to authenticated;

-- RPC 11: Update an individual mutual debt (requires counterparty re-approval).
create or replace function public.update_mutual_debt(
  p_obligation_id uuid,
  p_cents bigint,
  p_description text,
  p_due_date text
)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_me uuid := auth.uid();
  v_desc text := btrim(coalesce(p_description, ''));
  v_due text := btrim(coalesce(p_due_date, ''));
  v_ob public.shared_obligations%rowtype;
  v_counterparty uuid;
  v_new_version int;
begin
  if v_me is null then
    raise exception 'Bu işlem için giriş yapmanız gerekiyor.';
  end if;
  if p_obligation_id is null then
    raise exception 'Borç kaydı seçilmedi.';
  end if;
  if p_cents is null or p_cents <= 0 then
    raise exception 'Tutar sıfırdan büyük olmalıdır.';
  end if;
  if length(v_desc) = 0 then
    raise exception 'Açıklama boş olamaz.';
  end if;
  if length(v_desc) > 500 then
    raise exception 'Açıklama en fazla 500 karakter olabilir.';
  end if;
  if length(v_due) = 0 or length(v_due) > 32 then
    raise exception 'Geçerli bir tarih girin.';
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended('evdeyim:obligation:' || p_obligation_id::text, 0)
  );

  select * into v_ob
  from public.shared_obligations
  where id = p_obligation_id
  for update;

  if not found then
    raise exception 'Borç kaydı bulunamadı.';
  end if;

  if v_ob.group_id is not null or v_ob.expense_id is not null then
    raise exception 'Grup harcaması payları harcama düzenleme üzerinden güncellenir.';
  end if;

  if v_me <> v_ob.creditor_id and v_me <> v_ob.debtor_id then
    raise exception 'Bu borç kaydını yalnızca taraflar düzenleyebilir.';
  end if;

  if v_ob.status in ('settled', 'cancelled') then
    raise exception 'Ödenmiş veya iptal edilmiş borç düzenlenemez.';
  end if;

  v_counterparty := case
    when v_me = v_ob.creditor_id then v_ob.debtor_id
    else v_ob.creditor_id
  end;
  v_new_version := v_ob.version + 1;

  update public.shared_obligations
  set previous_cents = v_ob.cents,
      cents = p_cents,
      description = v_desc,
      due_date = v_due,
      status = 'pending_approval',
      approval_required_by = v_counterparty,
      dispute_reason = null,
      payment_note = null,
      approved_at = null,
      payment_marked_at = null,
      version = v_new_version,
      updated_at = now()
  where id = p_obligation_id;

  insert into public.shared_events(
    group_id, expense_id, obligation_id, actor_id, event_type, detail
  )
  values (
    null,
    null,
    p_obligation_id,
    v_me,
    'mutual_debt_updated',
    v_desc || ' (v' || v_new_version::text || ')'
  );

  return jsonb_build_object(
    'obligation_id', p_obligation_id,
    'version', v_new_version
  );
end;
$$;
revoke all on function public.update_mutual_debt(
  uuid, bigint, text, text
) from public, anon;
grant execute on function public.update_mutual_debt(
  uuid, bigint, text, text
) to authenticated;

-- RPC 12: Approve or dispute a pending_approval obligation.
create or replace function public.respond_shared_obligation(
  p_obligation_id uuid,
  p_approve boolean,
  p_reason text default null
)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_me uuid := auth.uid();
  v_ob public.shared_obligations%rowtype;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_status text;
begin
  if v_me is null then
    raise exception 'Bu işlem için giriş yapmanız gerekiyor.';
  end if;
  if p_obligation_id is null or p_approve is null then
    raise exception 'Geçersiz onay isteği.';
  end if;
  if v_reason is not null and length(v_reason) > 500 then
    raise exception 'Gerekçe en fazla 500 karakter olabilir.';
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended('evdeyim:obligation:' || p_obligation_id::text, 0)
  );

  select * into v_ob
  from public.shared_obligations
  where id = p_obligation_id
  for update;

  if not found then
    raise exception 'Borç kaydı bulunamadı.';
  end if;

  if v_ob.approval_required_by <> v_me then
    raise exception 'Bu borç için onay yetkisi sizde değil.';
  end if;

  if v_ob.status <> 'pending_approval' then
    raise exception 'Bu borç onay beklemiyor.';
  end if;

  if p_approve then
    v_status := 'active';
    update public.shared_obligations
    set status = v_status,
        approved_at = now(),
        previous_cents = null,
        dispute_reason = null,
        updated_at = now()
    where id = p_obligation_id;

    insert into public.shared_events(
      group_id, expense_id, obligation_id, actor_id, event_type, detail
    )
    values (
      v_ob.group_id,
      v_ob.expense_id,
      p_obligation_id,
      v_me,
      'obligation_approved',
      v_ob.description
    );
  else
    v_status := 'disputed';
    update public.shared_obligations
    set status = v_status,
        dispute_reason = v_reason,
        updated_at = now()
    where id = p_obligation_id;

    insert into public.shared_events(
      group_id, expense_id, obligation_id, actor_id, event_type, detail
    )
    values (
      v_ob.group_id,
      v_ob.expense_id,
      p_obligation_id,
      v_me,
      'obligation_disputed',
      coalesce(v_reason, '')
    );
  end if;

  return jsonb_build_object(
    'obligation_id', p_obligation_id,
    'status', v_status
  );
end;
$$;
revoke all on function public.respond_shared_obligation(uuid, boolean, text)
  from public, anon;
grant execute on function public.respond_shared_obligation(uuid, boolean, text)
  to authenticated;

-- RPC 13: Debtor marks an active obligation as paid (moves to payment_pending).
create or replace function public.mark_obligation_paid(
  p_obligation_id uuid,
  p_note text default null
)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_me uuid := auth.uid();
  v_ob public.shared_obligations%rowtype;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
begin
  if v_me is null then
    raise exception 'Bu işlem için giriş yapmanız gerekiyor.';
  end if;
  if p_obligation_id is null then
    raise exception 'Borç kaydı seçilmedi.';
  end if;
  if v_note is not null and length(v_note) > 500 then
    raise exception 'Ödeme notu en fazla 500 karakter olabilir.';
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended('evdeyim:obligation:' || p_obligation_id::text, 0)
  );

  select * into v_ob
  from public.shared_obligations
  where id = p_obligation_id
  for update;

  if not found then
    raise exception 'Borç kaydı bulunamadı.';
  end if;

  if v_ob.debtor_id <> v_me then
    raise exception 'Ödeme bildirimini yalnızca borçlu yapabilir.';
  end if;

  if v_ob.status <> 'active' then
    raise exception 'Yalnızca aktif borçlar için ödeme bildirimi yapılabilir.';
  end if;

  update public.shared_obligations
  set status = 'payment_pending',
      payment_note = v_note,
      payment_marked_at = now(),
      dispute_reason = null,
      updated_at = now()
  where id = p_obligation_id;

  insert into public.shared_events(
    group_id, expense_id, obligation_id, actor_id, event_type, detail
  )
  values (
    v_ob.group_id,
    v_ob.expense_id,
    p_obligation_id,
    v_me,
    'payment_marked',
    coalesce(v_note, '')
  );

  return jsonb_build_object(
    'obligation_id', p_obligation_id,
    'status', 'payment_pending'
  );
end;
$$;
revoke all on function public.mark_obligation_paid(uuid, text) from public, anon;
grant execute on function public.mark_obligation_paid(uuid, text) to authenticated;

-- RPC 14: Creditor confirms or rejects a payment_pending obligation.
create or replace function public.confirm_obligation_payment(
  p_obligation_id uuid,
  p_confirm boolean,
  p_reason text default null
)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_me uuid := auth.uid();
  v_ob public.shared_obligations%rowtype;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_status text;
begin
  if v_me is null then
    raise exception 'Bu işlem için giriş yapmanız gerekiyor.';
  end if;
  if p_obligation_id is null or p_confirm is null then
    raise exception 'Geçersiz ödeme onayı.';
  end if;
  if v_reason is not null and length(v_reason) > 500 then
    raise exception 'Gerekçe en fazla 500 karakter olabilir.';
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended('evdeyim:obligation:' || p_obligation_id::text, 0)
  );

  select * into v_ob
  from public.shared_obligations
  where id = p_obligation_id
  for update;

  if not found then
    raise exception 'Borç kaydı bulunamadı.';
  end if;

  if v_ob.creditor_id <> v_me then
    raise exception 'Ödemeyi yalnızca alacaklı onaylayabilir.';
  end if;

  if v_ob.status <> 'payment_pending' then
    raise exception 'Bu borç için bekleyen bir ödeme bildirimi yok.';
  end if;

  if p_confirm then
    v_status := 'settled';
    update public.shared_obligations
    set status = v_status,
        settled_at = now(),
        dispute_reason = null,
        updated_at = now()
    where id = p_obligation_id;

    insert into public.shared_events(
      group_id, expense_id, obligation_id, actor_id, event_type, detail
    )
    values (
      v_ob.group_id,
      v_ob.expense_id,
      p_obligation_id,
      v_me,
      'payment_confirmed',
      v_ob.description
    );
  else
    v_status := 'active';
    update public.shared_obligations
    set status = v_status,
        payment_marked_at = null,
        payment_note = null,
        dispute_reason = v_reason,
        updated_at = now()
    where id = p_obligation_id;

    insert into public.shared_events(
      group_id, expense_id, obligation_id, actor_id, event_type, detail
    )
    values (
      v_ob.group_id,
      v_ob.expense_id,
      p_obligation_id,
      v_me,
      'payment_rejected',
      coalesce(v_reason, '')
    );
  end if;

  return jsonb_build_object(
    'obligation_id', p_obligation_id,
    'status', v_status
  );
end;
$$;
revoke all on function public.confirm_obligation_payment(uuid, boolean, text)
  from public, anon;
grant execute on function public.confirm_obligation_payment(uuid, boolean, text)
  to authenticated;

-- RPC 15: Creator cancels a pending_approval or disputed obligation.
create or replace function public.cancel_shared_obligation(p_obligation_id uuid)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_me uuid := auth.uid();
  v_ob public.shared_obligations%rowtype;
begin
  if v_me is null then
    raise exception 'Bu işlem için giriş yapmanız gerekiyor.';
  end if;
  if p_obligation_id is null then
    raise exception 'Borç kaydı seçilmedi.';
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended('evdeyim:obligation:' || p_obligation_id::text, 0)
  );

  select * into v_ob
  from public.shared_obligations
  where id = p_obligation_id
  for update;

  if not found then
    raise exception 'Borç kaydı bulunamadı.';
  end if;

  if v_ob.created_by <> v_me then
    raise exception 'Bu kaydı yalnızca oluşturan kişi iptal edebilir.';
  end if;

  if v_ob.status not in ('pending_approval', 'disputed') then
    raise exception 'Yalnızca onay bekleyen veya itiraz edilmiş kayıtlar iptal edilebilir.';
  end if;

  update public.shared_obligations
  set status = 'cancelled',
      updated_at = now()
  where id = p_obligation_id;

  insert into public.shared_events(
    group_id, expense_id, obligation_id, actor_id, event_type, detail
  )
  values (
    v_ob.group_id,
    v_ob.expense_id,
    p_obligation_id,
    v_me,
    'obligation_cancelled',
    v_ob.description
  );

  return jsonb_build_object(
    'obligation_id', p_obligation_id,
    'status', 'cancelled'
  );
end;
$$;
revoke all on function public.cancel_shared_obligation(uuid) from public, anon;
grant execute on function public.cancel_shared_obligation(uuid) to authenticated;

-- RPC 16: Full overview snapshot for the authenticated user.
create or replace function public.get_evdeyim_overview()
returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_me uuid := auth.uid();
  v_profile public.shared_profiles%rowtype;
  v_groups jsonb;
  v_obligations jsonb;
  v_events jsonb;
begin
  if v_me is null then
    raise exception 'Bu işlem için giriş yapmanız gerekiyor.';
  end if;

  v_profile := public._evdeyim_ensure_profile_for_user(v_me, null);

  select coalesce(
    jsonb_agg(grp.g_obj order by grp.g_created_at desc, grp.g_id desc),
    '[]'::jsonb
  )
  into v_groups
  from (
    select
      g.id as g_id,
      g.created_at as g_created_at,
      jsonb_build_object(
        'id', g.id,
        'name', g.name,
        'description', g.description,
        'created_by', g.created_by,
        'my_role', me_m.role,
        'created_at', g.created_at,
        'active_invite', case
          when me_m.role = 'admin' then (
            select jsonb_build_object(
              'code', i.code,
              'expires_at', i.expires_at,
              'use_count', i.use_count,
              'max_uses', i.max_uses
            )
            from public.shared_group_invites i
            where i.group_id = g.id
              and i.revoked_at is null
              and i.expires_at > now()
              and (i.max_uses is null or i.use_count < i.max_uses)
            order by i.created_at desc
            limit 1
          )
          else null
        end,
        'members', coalesce((
          select jsonb_agg(
            jsonb_build_object(
              'user_id', m.user_id,
              'display_name', coalesce(p.display_name, 'Kullanıcı'),
              'user_code', coalesce(p.user_code, ''),
              'role', m.role,
              'joined_at', m.joined_at
            )
            order by
              case when m.role = 'admin' then 0 else 1 end,
              m.joined_at asc,
              m.user_id asc
          )
          from public.shared_group_members m
          left join public.shared_profiles p on p.user_id = m.user_id
          where m.group_id = g.id
        ), '[]'::jsonb),
        'expenses', coalesce((
          select jsonb_agg(
            jsonb_build_object(
              'id', e.id,
              'group_id', e.group_id,
              'title', e.title,
              'total_cents', e.total_cents,
              'expense_date', e.expense_date,
              'payer_id', e.payer_id,
              'payer_name', coalesce(pp.display_name, 'Kullanıcı'),
              'payer_share_cents', e.payer_share_cents,
              'split_mode', e.split_mode,
              'version', e.version,
              'created_by', e.created_by,
              'created_at', e.created_at,
              'updated_at', e.updated_at
            )
            order by e.created_at desc, e.id desc
          )
          from public.shared_expenses e
          left join public.shared_profiles pp on pp.user_id = e.payer_id
          where e.group_id = g.id
        ), '[]'::jsonb)
      ) as g_obj
    from public.shared_groups g
    join public.shared_group_members me_m
      on me_m.group_id = g.id and me_m.user_id = v_me
    where not g.archived
  ) grp;

  select coalesce(
    jsonb_agg(obs.o_obj order by obs.o_updated_at desc, obs.o_created_at desc, obs.o_id desc),
    '[]'::jsonb
  )
  into v_obligations
  from (
    select
      o.id as o_id,
      o.created_at as o_created_at,
      o.updated_at as o_updated_at,
      jsonb_build_object(
        'id', o.id,
        'group_id', o.group_id,
        'group_name', g.name,
        'expense_id', o.expense_id,
        'creditor_id', o.creditor_id,
        'creditor_name', coalesce(cp.display_name, 'Kullanıcı'),
        'debtor_id', o.debtor_id,
        'debtor_name', coalesce(dp.display_name, 'Kullanıcı'),
        'created_by', o.created_by,
        'approval_required_by', o.approval_required_by,
        'cents', o.cents,
        'previous_cents', o.previous_cents,
        'description', o.description,
        'due_date', o.due_date,
        'status', o.status,
        'dispute_reason', o.dispute_reason,
        'payment_note', o.payment_note,
        'version', o.version,
        'created_at', o.created_at,
        'updated_at', o.updated_at,
        'approved_at', o.approved_at,
        'payment_marked_at', o.payment_marked_at,
        'settled_at', o.settled_at
      ) as o_obj
    from public.shared_obligations o
    left join public.shared_groups g on g.id = o.group_id
    left join public.shared_profiles cp on cp.user_id = o.creditor_id
    left join public.shared_profiles dp on dp.user_id = o.debtor_id
    where (
      o.group_id is null
      and (o.creditor_id = v_me or o.debtor_id = v_me)
    ) or (
      o.group_id is not null
      and not coalesce(g.archived, true)
      and exists (
        select 1
        from public.shared_group_members gm
        where gm.group_id = o.group_id and gm.user_id = v_me
      )
    )
  ) obs;

  select coalesce(
    jsonb_agg(evs.ev_obj order by evs.ev_id desc),
    '[]'::jsonb
  )
  into v_events
  from (
    select
      ev.id as ev_id,
      jsonb_build_object(
        'id', ev.id,
        'group_id', ev.group_id,
        'expense_id', ev.expense_id,
        'obligation_id', ev.obligation_id,
        'actor_id', ev.actor_id,
        'actor_name', coalesce(ap.display_name, 'Kullanıcı'),
        'event_type', ev.event_type,
        'detail', ev.detail,
        'created_at', ev.created_at
      ) as ev_obj
    from public.shared_events ev
    left join public.shared_profiles ap on ap.user_id = ev.actor_id
    where (
      ev.group_id is not null
      and exists (
        select 1
        from public.shared_group_members gm
        join public.shared_groups sg on sg.id = gm.group_id
        where gm.group_id = ev.group_id
          and gm.user_id = v_me
          and not sg.archived
      )
    ) or (
      ev.group_id is null
      and ev.obligation_id is not null
      and exists (
        select 1
        from public.shared_obligations ob
        where ob.id = ev.obligation_id
          and (ob.creditor_id = v_me or ob.debtor_id = v_me)
      )
    )
    order by ev.id desc
    limit 100
  ) evs;

  return jsonb_build_object(
    'profile', jsonb_build_object(
      'user_id', v_profile.user_id,
      'display_name', v_profile.display_name,
      'user_code', v_profile.user_code
    ),
    'groups', v_groups,
    'obligations', v_obligations,
    'events', v_events
  );
end;
$$;
revoke all on function public.get_evdeyim_overview() from public, anon;
grant execute on function public.get_evdeyim_overview() to authenticated;
