-- EvdeyimSendeyim V2 Enhancements:
-- 1. Hidden server-side display_name change limit (10 changes per user).
-- 2. Admin-only SQL reset function (public.admin_reset_display_name_limit).
--
-- Apply in the Supabase SQL editor as the project owner (PostgreSQL 15+)
-- after 202612270001_evdeyim_sendeyim.sql. Fully idempotent.
-- Neither ensure_shared_profile nor get_evdeyim_overview exposes
-- display_name_change_count or any limit metadata to clients.

-- ============================================================================
-- 1. Hidden Display Name Change Counter Column
-- ============================================================================

alter table public.shared_profiles
  add column if not exists display_name_change_count int not null default 0
  check (display_name_change_count >= 0);

-- ============================================================================
-- 2. Profile Helper Update (Enforces Hidden 10-Change Limit)
-- ============================================================================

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
      if v_profile.display_name_change_count >= 10 then
        raise exception 'Görünen ad değiştirme sınırına ulaştınız. Yardım için yöneticiyle iletişime geçin.';
      end if;

      update public.shared_profiles
      set display_name = v_name,
          display_name_change_count = display_name_change_count + 1,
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

-- ============================================================================
-- 3. Admin-Only Display Name Limit Reset (SQL Editor / service_role only)
-- ============================================================================

create or replace function public.admin_reset_display_name_limit(
  p_identifier text default null
)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_raw text := btrim(coalesce(p_identifier, ''));
  v_clean text;
  v_code text;
  v_target_id uuid;
  v_profile public.shared_profiles%rowtype;
  v_prev_count int;
  v_count int;
begin
  if v_raw = '' or upper(v_raw) = 'ALL' then
    update public.shared_profiles
    set display_name_change_count = 0,
        updated_at = now()
    where display_name_change_count <> 0;
    get diagnostics v_count = row_count;

    return jsonb_build_object(
      'scope', 'all',
      'reset_count', v_count
    );
  end if;

  if v_raw ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    v_target_id := v_raw::uuid;
  elsif position('@' in v_raw) > 0 then
    select u.id
    into v_target_id
    from auth.users u
    where lower(u.email) = lower(v_raw)
      and u.deleted_at is null
    limit 1;

    if v_target_id is null then
      raise exception 'Bu e-posta adresiyle kayıtlı kullanıcı bulunamadı: %', v_raw;
    end if;
  else
    v_clean := upper(regexp_replace(v_raw, '[^A-Za-z0-9]', '', 'g'));
    if length(v_clean) = 8 and left(v_clean, 2) = 'PD' then
      v_code := 'PD-' || substr(v_clean, 3, 6);
    else
      v_code := upper(v_raw);
    end if;

    select p.user_id
    into v_target_id
    from public.shared_profiles p
    where upper(p.user_code) = v_code
       or (
         length(v_clean) >= 5
         and upper(regexp_replace(p.user_code, '[^A-Za-z0-9]', '', 'g')) = v_clean
       )
    limit 1;

    if v_target_id is null then
      raise exception 'Bu kullanıcı koduna sahip EvdeyimSendeyim profili bulunamadı: %', v_raw;
    end if;
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended('evdeyim:profile:' || v_target_id::text, 0)
  );

  select *
  into v_profile
  from public.shared_profiles
  where user_id = v_target_id
  for update;

  if not found then
    raise exception 'Belirtilen kullanıcı için EvdeyimSendeyim profili bulunamadı: %', v_raw;
  end if;

  v_prev_count := v_profile.display_name_change_count;

  update public.shared_profiles
  set display_name_change_count = 0,
      updated_at = now()
  where user_id = v_target_id
  returning * into v_profile;

  return jsonb_build_object(
    'scope', 'user',
    'user_id', v_profile.user_id,
    'user_code', v_profile.user_code,
    'display_name', v_profile.display_name,
    'previous_count', v_prev_count,
    'reset_count', 1
  );
end;
$$;
revoke all on function public.admin_reset_display_name_limit(text)
  from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    execute 'grant execute on function public.admin_reset_display_name_limit(text) to service_role';
  end if;
end
$$;
