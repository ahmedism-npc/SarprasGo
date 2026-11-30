-- SarprasGo PostgreSQL / Supabase Migration
-- Covers RBAC, Row Level Security (RLS), atomic reservation/approval RPCs,
-- handover (PICKUP/RETURN) mutations, stock adjustments, and UUID idempotency.

create extension if not exists pgcrypto;

-- ============================================================================
-- 1. CORE TABLES
-- ============================================================================

create table if not exists public.users (
  id uuid primary key references auth.users(id) on delete cascade,
  name text not null,
  email text not null unique,
  role text not null default 'peminjam'
    check (role in ('peminjam', 'admin', 'petugas_sarpras')),
  user_type text not null default 'mahasiswa'
    check (user_type in ('mahasiswa', 'dosen', 'staf')),
  is_active boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.items (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  category text not null default 'Peralatan',
  total_qty integer not null check (total_qty >= 0),
  damaged_qty integer not null default 0 check (damaged_qty >= 0),
  lost_qty integer not null default 0 check (lost_qty >= 0),
  icon text not null default 'inventory_2',
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.rooms (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  location text not null default 'Fakultas Sains dan Teknologi',
  capacity integer not null default 0 check (capacity >= 0),
  icon text not null default 'meeting_room',
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.loans (
  id uuid primary key default gen_random_uuid(),
  borrower_id uuid not null references public.users(id) on delete restrict,
  purpose text not null check (char_length(trim(purpose)) > 0),
  room_id uuid references public.rooms(id) on delete restrict,
  start_time timestamptz not null,
  end_time timestamptz not null,
  status text not null default 'MENUNGGU_PERSETUJUAN'
    check (status in (
      'MENUNGGU_PERSETUJUAN',
      'DISETUJUI',
      'SEDANG_DIPINJAM',
      'SELESAI',
      'DITOLAK',
      'DIBATALKAN',
      'KEDALUWARSA',
      'DITUTUP_ADMIN'
    )),
  is_organization boolean not null default false,
  organization_name text,
  rejection_reason text,
  qr_token text unique,
  approved_by uuid references public.users(id),
  approved_at timestamptz,
  picked_up_at timestamptz,
  returned_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (end_time > start_time)
);

create table if not exists public.loan_items (
  id uuid primary key default gen_random_uuid(),
  loan_id uuid not null references public.loans(id) on delete cascade,
  item_id uuid not null references public.items(id) on delete restrict,
  requested_qty integer not null check (requested_qty > 0),
  approved_qty integer not null default 0 check (approved_qty >= 0 and approved_qty <= requested_qty),
  picked_up_qty integer not null default 0 check (picked_up_qty >= 0),
  returned_qty integer not null default 0 check (returned_qty >= 0),
  damaged_qty integer not null default 0 check (damaged_qty >= 0),
  lost_qty integer not null default 0 check (lost_qty >= 0),
  condition_note text,
  unique (loan_id, item_id)
);

create table if not exists public.handover_logs (
  id uuid primary key default gen_random_uuid(),
  loan_id uuid not null references public.loans(id) on delete cascade,
  officer_id uuid not null references public.users(id) on delete restrict,
  action text not null check (action in ('PICKUP', 'RETURN')),
  idempotency_key uuid not null unique,
  notes text,
  item_conditions jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now()
);

create table if not exists public.stock_adjustments (
  id uuid primary key default gen_random_uuid(),
  item_id uuid not null references public.items(id) on delete restrict,
  admin_id uuid not null references public.users(id) on delete restrict,
  delta integer not null check (delta <> 0),
  previous_total_qty integer not null,
  new_total_qty integer not null check (new_total_qty >= 0),
  reason text not null check (char_length(trim(reason)) > 0),
  idempotency_key uuid not null unique,
  created_at timestamptz not null default now()
);

create table if not exists public.idempotency_keys (
  key uuid primary key,
  operation text not null,
  actor_id uuid not null references public.users(id) on delete cascade,
  payload_hash text not null,
  response jsonb not null,
  created_at timestamptz not null default now()
);

create index if not exists idx_loans_borrower on public.loans(borrower_id, created_at desc);
create index if not exists idx_loans_status_time on public.loans(status, start_time, end_time);
create index if not exists idx_loans_room_time on public.loans(room_id, start_time, end_time) where room_id is not null;
create index if not exists idx_loan_items_item on public.loan_items(item_id, loan_id);

-- ============================================================================
-- 2. HELPER FUNCTIONS FOR RBAC & EFFECTIVE STATUS
-- ============================================================================

create or replace function public.current_user_role()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select role from public.users where id = auth.uid() and is_active = true;
$$;

create or replace function public.is_active_user()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists(select 1 from public.users where id = auth.uid() and is_active = true);
$$;

create or replace function public.compute_effective_status(
  p_status text,
  p_start_time timestamptz,
  p_end_time timestamptz
)
returns text
language sql
stable
as $$
  select case
    when p_status = 'MENUNGGU_PERSETUJUAN' and p_end_time <= now() then 'KEDALUWARSA'
    when p_status = 'DISETUJUI' and (p_start_time + interval '30 minutes') <= now() then 'KEDALUWARSA'
    when p_status = 'SEDANG_DIPINJAM' and p_end_time <= now() then 'TERLAMBAT'
    else p_status
  end;
$$;

-- ============================================================================
-- 3. ROW LEVEL SECURITY (RLS) & COLUMN PERMISSIONS
-- ============================================================================

alter table public.users enable row level security;
alter table public.items enable row level security;
alter table public.rooms enable row level security;
alter table public.loans enable row level security;
alter table public.loan_items enable row level security;
alter table public.handover_logs enable row level security;
alter table public.stock_adjustments enable row level security;
alter table public.idempotency_keys enable row level security;

-- Grant schema and table read permissions to authenticated users (RLS filters rows).
grant usage on schema public to authenticated;
revoke all on public.users, public.items, public.rooms, public.loans, public.loan_items, public.handover_logs, public.stock_adjustments, public.idempotency_keys from anon, authenticated;

grant select on public.users to authenticated;
grant select on public.items to authenticated;
grant select on public.rooms to authenticated;
grant select on public.loan_items to authenticated;
grant select on public.handover_logs to authenticated;
grant select on public.stock_adjustments to authenticated;

-- Restrict direct reading of qr_token column; clients must use get_my_loan_qr RPC.
grant select (
  id, borrower_id, purpose, room_id, start_time, end_time, status,
  is_organization, organization_name, rejection_reason,
  approved_by, approved_at, picked_up_at, returned_at, created_at, updated_at
) on public.loans to authenticated;

-- Users policies
drop policy if exists users_select_self_or_admin on public.users;
create policy users_select_self_or_admin on public.users
  for select to authenticated
  using (id = auth.uid() or public.current_user_role() = 'admin');

-- Items policies (read-only for active users; mutations via Admin RPC)
drop policy if exists items_select_active on public.items;
create policy items_select_active on public.items
  for select to authenticated
  using (public.is_active_user() and is_active = true);

-- Rooms policies (read-only for active users; mutations via Admin RPC)
drop policy if exists rooms_select_active on public.rooms;
create policy rooms_select_active on public.rooms
  for select to authenticated
  using (public.is_active_user() and is_active = true);

-- Loans policies:
-- Peminjam can read own loans; Admin can read all loans;
-- Petugas Sarpras cannot bulk-select loans (must use get_handover_queue / verify_qr_transaction).
drop policy if exists loans_select_borrower_or_admin on public.loans;
create policy loans_select_borrower_or_admin on public.loans
  for select to authenticated
  using (
    (public.current_user_role() = 'admin')
    or (public.current_user_role() = 'peminjam' and borrower_id = auth.uid())
  );

-- Loan items policies
drop policy if exists loan_items_select_borrower_or_admin on public.loan_items;
create policy loan_items_select_borrower_or_admin on public.loan_items
  for select to authenticated
  using (
    public.current_user_role() = 'admin'
    or exists (
      select 1 from public.loans l
      where l.id = loan_items.loan_id
        and l.borrower_id = auth.uid()
        and public.current_user_role() = 'peminjam'
    )
  );

-- Audit logs policies
drop policy if exists handover_logs_select_staff_or_admin on public.handover_logs;
create policy handover_logs_select_staff_or_admin on public.handover_logs
  for select to authenticated
  using (
    public.current_user_role() = 'admin'
    or (public.current_user_role() = 'petugas_sarpras' and officer_id = auth.uid())
  );

drop policy if exists stock_adjustments_select_admin on public.stock_adjustments;
create policy stock_adjustments_select_admin on public.stock_adjustments
  for select to authenticated
  using (public.current_user_role() = 'admin');

-- ============================================================================
-- 4. ATOMIC & IDEMPOTENT RPC FUNCTIONS
-- ============================================================================

-- 4.1 Availability summary for a given time range
create or replace function public.get_availability_summary(
  p_start_time timestamptz,
  p_end_time timestamptz
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_items jsonb;
  v_rooms jsonb;
begin
  if not public.is_active_user() then
    raise exception 'UNAUTHORIZED: Akun tidak aktif atau belum masuk.';
  end if;
  if p_end_time <= p_start_time then
    raise exception 'INVALID_RANGE: Waktu selesai harus setelah waktu mulai.';
  end if;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'id', i.id,
      'name', i.name,
      'category', i.category,
      'icon', i.icon,
      'is_room', false,
      'total_qty', i.total_qty,
      'available_qty', greatest(i.total_qty - coalesce(r.reserved_qty, 0), 0)
    ) order by i.name
  ), '[]'::jsonb)
  into v_items
  from public.items i
  left join (
    select
      li.item_id,
      sum(li.approved_qty) as reserved_qty
    from public.loan_items li
    join public.loans l on l.id = li.loan_id
    where (
      (l.status = 'DISETUJUI' and (l.start_time + interval '30 minutes') > now() and l.start_time < p_end_time and l.end_time > p_start_time)
      or (l.status = 'SEDANG_DIPINJAM' and (l.end_time > p_start_time or l.end_time <= now()))
    )
    group by li.item_id
  ) r on r.item_id = i.id
  where i.is_active = true;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'id', rm.id,
      'name', rm.name,
      'category', rm.location,
      'location', rm.location,
      'icon', rm.icon,
      'is_room', true,
      'available_qty', case
        when exists (
          select 1 from public.loans l
          where l.room_id = rm.id
            and (
              (l.status = 'DISETUJUI' and (l.start_time + interval '30 minutes') > now() and l.start_time < p_end_time and l.end_time > p_start_time)
              or (l.status = 'SEDANG_DIPINJAM' and l.start_time < p_end_time and (l.end_time > p_start_time or l.end_time <= now()))
            )
        ) then 0
        else 1
      end
    ) order by rm.name
  ), '[]'::jsonb)
  into v_rooms
  from public.rooms rm
  where rm.is_active = true;

  return jsonb_build_object(
    'ok', true,
    'items', v_items,
    'rooms', v_rooms
  );
end;
$$;

-- 4.2 Create loan request (idempotent via UUID, covers KI-03)
create or replace function public.create_loan(
  p_idempotency_key uuid,
  p_loan jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_actor uuid := auth.uid();
  v_role text := public.current_user_role();
  v_payload_hash text := encode(pg_catalog.sha256(convert_to(p_loan::text, 'UTF8')), 'hex');
  v_existing public.idempotency_keys%rowtype;
  v_purpose text := trim(coalesce(p_loan->>'purpose', ''));
  v_start timestamptz := (p_loan->>'start_time')::timestamptz;
  v_end timestamptz := (p_loan->>'end_time')::timestamptz;
  v_room_id uuid := nullif(p_loan->>'room_id', '')::uuid;
  v_is_org boolean := coalesce((p_loan->>'is_organization')::boolean, false);
  v_org_name text := nullif(trim(coalesce(p_loan->>'organization_name', '')), '');
  v_items jsonb := coalesce(p_loan->'items', '[]'::jsonb);
  v_item jsonb;
  v_loan_id uuid;
  v_response jsonb;
begin
  if v_actor is null or v_role is null then
    return jsonb_build_object('ok', false, 'code', 'UNAUTHORIZED', 'message', 'Akun tidak aktif atau belum masuk.');
  end if;
  if v_role <> 'peminjam' then
    return jsonb_build_object('ok', false, 'code', 'FORBIDDEN', 'message', 'Hanya Peminjam yang dapat membuat pengajuan.');
  end if;

  -- Serialize idempotency check by key
  perform pg_advisory_xact_lock(hashtext('create_loan:' || p_idempotency_key::text));

  select * into v_existing
  from public.idempotency_keys
  where key = p_idempotency_key and operation = 'create_loan';

  if found then
    if v_existing.actor_id <> v_actor or v_existing.payload_hash <> v_payload_hash then
      return jsonb_build_object(
        'ok', false,
        'code', 'IDEMPOTENCY_PAYLOAD_MISMATCH',
        'message', 'Kunci idempotency sudah digunakan untuk payload berbeda.'
      );
    end if;
    return v_existing.response;
  end if;

  if v_purpose = '' then
    return jsonb_build_object('ok', false, 'code', 'VALIDATION_ERROR', 'message', 'Keperluan kegiatan wajib diisi.');
  end if;
  if v_start is null or v_end is null or v_end <= v_start or v_start <= now() then
    return jsonb_build_object('ok', false, 'code', 'INVALID_SCHEDULE', 'message', 'Jadwal harus di masa depan dan waktu selesai setelah waktu mulai.');
  end if;
  if v_is_org and v_org_name is null then
    return jsonb_build_object('ok', false, 'code', 'VALIDATION_ERROR', 'message', 'Nama organisasi wajib diisi.');
  end if;
  if v_room_id is null and jsonb_array_length(v_items) = 0 then
    return jsonb_build_object('ok', false, 'code', 'EMPTY_REQUEST', 'message', 'Pilih minimal satu barang atau satu ruang.');
  end if;

  insert into public.loans (
    borrower_id, purpose, room_id, start_time, end_time,
    status, is_organization, organization_name
  ) values (
    v_actor, v_purpose, v_room_id, v_start, v_end,
    'MENUNGGU_PERSETUJUAN', v_is_org, v_org_name
  )
  returning id into v_loan_id;

  for v_item in select * from jsonb_array_elements(v_items)
  loop
    if coalesce((v_item->>'requested_qty')::integer, 0) > 0 then
      insert into public.loan_items (loan_id, item_id, requested_qty)
      values (
        v_loan_id,
        (v_item->>'item_id')::uuid,
        (v_item->>'requested_qty')::integer
      );
    end if;
  end loop;

  v_response := jsonb_build_object(
    'ok', true,
    'loan_id', v_loan_id,
    'status', 'MENUNGGU_PERSETUJUAN'
  );

  insert into public.idempotency_keys (key, operation, actor_id, payload_hash, response)
  values (p_idempotency_key, 'create_loan', v_actor, v_payload_hash, v_response);

  return v_response;
end;
$$;

-- 4.3 Atomic loan approval with row-level locking (covers KI-01 & KI-02)
create or replace function public.approve_loan_atomic(
  p_loan_id uuid,
  p_approved_items jsonb,
  p_idempotency_key uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_actor uuid := auth.uid();
  v_role text := public.current_user_role();
  v_payload_hash text := encode(
    pg_catalog.sha256(convert_to(jsonb_build_object('loan_id', p_loan_id, 'items', p_approved_items)::text, 'UTF8')),
    'hex'
  );
  v_existing public.idempotency_keys%rowtype;
  v_loan public.loans%rowtype;
  v_rec record;
  v_req_approved integer;
  v_reserved integer;
  v_total_approved integer := 0;
  v_room_conflict boolean;
  v_qr_token text;
  v_response jsonb;
begin
  if v_actor is null or v_role <> 'admin' then
    return jsonb_build_object('ok', false, 'code', 'FORBIDDEN', 'message', 'Hanya Admin yang dapat menyetujui pengajuan.');
  end if;

  perform pg_advisory_xact_lock(hashtext('approve_loan:' || p_idempotency_key::text));

  select * into v_existing
  from public.idempotency_keys
  where key = p_idempotency_key and operation = 'approve_loan_atomic';

  if found then
    if v_existing.actor_id <> v_actor or v_existing.payload_hash <> v_payload_hash then
      return jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_PAYLOAD_MISMATCH', 'message', 'Kunci idempotency tidak cocok.');
    end if;
    return v_existing.response;
  end if;

  -- Lock the loan row first
  select * into v_loan from public.loans where id = p_loan_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'code', 'NOT_FOUND', 'message', 'Pengajuan tidak ditemukan.');
  end if;
  if v_loan.status <> 'MENUNGGU_PERSETUJUAN' then
    return jsonb_build_object('ok', false, 'code', 'INVALID_STATE', 'message', 'Pengajuan sudah diproses sebelumnya.');
  end if;
  if v_loan.end_time <= now() then
    return jsonb_build_object('ok', false, 'code', 'EXPIRED', 'message', 'Jadwal pengajuan sudah lewat.');
  end if;

  -- Lock room row if room requested, then verify no overlapping reservation (KI-02)
  if v_loan.room_id is not null then
    perform 1 from public.rooms where id = v_loan.room_id for update;

    select exists (
      select 1 from public.loans l
      where l.room_id = v_loan.room_id
        and l.id <> v_loan.id
        and (
          (l.status = 'DISETUJUI' and (l.start_time + interval '30 minutes') > now() and l.start_time < v_loan.end_time and l.end_time > v_loan.start_time)
          or (l.status = 'SEDANG_DIPINJAM' and l.start_time < v_loan.end_time and (l.end_time > v_loan.start_time or l.end_time <= now()))
        )
    ) into v_room_conflict;

    if v_room_conflict then
      return jsonb_build_object('ok', false, 'code', 'ROOM_CONFLICT', 'message', 'Ruang sudah direservasi pada jadwal tersebut.');
    end if;
  end if;

  -- Lock all involved item rows in deterministic ORDER BY id to prevent deadlocks (KI-01)
  perform 1
  from public.items i
  where i.id in (select li.item_id from public.loan_items li where li.loan_id = v_loan.id)
  order by i.id
  for update;

  for v_rec in
    select
      li.id as loan_item_id,
      li.item_id,
      li.requested_qty,
      i.name as item_name,
      i.total_qty
    from public.loan_items li
    join public.items i on i.id = li.item_id
    where li.loan_id = v_loan.id
    order by li.item_id
  loop
    select coalesce((elem->>'approved_qty')::integer, v_rec.requested_qty)
    into v_req_approved
    from jsonb_array_elements(coalesce(p_approved_items, '[]'::jsonb)) elem
    where elem->>'item_id' = v_rec.item_id::text
    limit 1;

    if not found then
      v_req_approved := 0;
    end if;

    if v_req_approved < 0 or v_req_approved > v_rec.requested_qty then
      return jsonb_build_object(
        'ok', false,
        'code', 'INVALID_QTY',
        'message', 'Jumlah disetujui untuk ' || v_rec.item_name || ' tidak valid.'
      );
    end if;

    if v_req_approved > 0 then
      select coalesce(sum(other_li.approved_qty), 0)
      into v_reserved
      from public.loan_items other_li
      join public.loans other_l on other_l.id = other_li.loan_id
      where other_li.item_id = v_rec.item_id
        and other_l.id <> v_loan.id
        and (
          (other_l.status = 'DISETUJUI' and (other_l.start_time + interval '30 minutes') > now() and other_l.start_time < v_loan.end_time and other_l.end_time > v_loan.start_time)
          or (other_l.status = 'SEDANG_DIPINJAM' and (other_l.end_time > v_loan.start_time or other_l.end_time <= now()))
        );

      if (v_rec.total_qty - v_reserved) < v_req_approved then
        return jsonb_build_object(
          'ok', false,
          'code', 'INSUFFICIENT_STOCK',
          'message', 'Stok ' || v_rec.item_name || ' tidak mencukupi (tersisa ' || greatest(v_rec.total_qty - v_reserved, 0) || ' unit).'
        );
      end if;
    end if;

    update public.loan_items
    set approved_qty = v_req_approved
    where id = v_rec.loan_item_id;

    v_total_approved := v_total_approved + v_req_approved;
  end loop;

  if v_loan.room_id is null and v_total_approved <= 0 then
    return jsonb_build_object('ok', false, 'code', 'EMPTY_APPROVAL', 'message', 'Setujui minimal satu barang atau satu ruang.');
  end if;

  v_qr_token := 'SPG-' || upper(replace(gen_random_uuid()::text, '-', ''));

  update public.loans
  set status = 'DISETUJUI',
      qr_token = v_qr_token,
      approved_by = v_actor,
      approved_at = now(),
      updated_at = now()
  where id = v_loan.id;

  v_response := jsonb_build_object(
    'ok', true,
    'loan_id', v_loan.id,
    'status', 'DISETUJUI'
  );

  insert into public.idempotency_keys (key, operation, actor_id, payload_hash, response)
  values (p_idempotency_key, 'approve_loan_atomic', v_actor, v_payload_hash, v_response);

  return v_response;
end;
$$;

-- 4.4 Reject loan request (Admin only, idempotent)
create or replace function public.reject_loan(
  p_loan_id uuid,
  p_reason text,
  p_idempotency_key uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_actor uuid := auth.uid();
  v_role text := public.current_user_role();
  v_reason text := trim(coalesce(p_reason, ''));
  v_payload_hash text := encode(
    pg_catalog.sha256(convert_to(jsonb_build_object('loan_id', p_loan_id, 'reason', v_reason)::text, 'UTF8')),
    'hex'
  );
  v_existing public.idempotency_keys%rowtype;
  v_loan public.loans%rowtype;
  v_response jsonb;
begin
  if v_actor is null or v_role <> 'admin' then
    return jsonb_build_object('ok', false, 'code', 'FORBIDDEN', 'message', 'Hanya Admin yang dapat menolak pengajuan.');
  end if;
  if v_reason = '' then
    return jsonb_build_object('ok', false, 'code', 'VALIDATION_ERROR', 'message', 'Alasan penolakan wajib diisi.');
  end if;

  perform pg_advisory_xact_lock(hashtext('reject_loan:' || p_idempotency_key::text));

  select * into v_existing
  from public.idempotency_keys
  where key = p_idempotency_key and operation = 'reject_loan';

  if found then
    if v_existing.actor_id <> v_actor or v_existing.payload_hash <> v_payload_hash then
      return jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_PAYLOAD_MISMATCH', 'message', 'Kunci idempotency tidak cocok.');
    end if;
    return v_existing.response;
  end if;

  select * into v_loan from public.loans where id = p_loan_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'code', 'NOT_FOUND', 'message', 'Pengajuan tidak ditemukan.');
  end if;
  if v_loan.status <> 'MENUNGGU_PERSETUJUAN' then
    return jsonb_build_object('ok', false, 'code', 'INVALID_STATE', 'message', 'Pengajuan sudah diproses sebelumnya.');
  end if;

  update public.loans
  set status = 'DITOLAK',
      rejection_reason = v_reason,
      updated_at = now()
  where id = v_loan.id;

  v_response := jsonb_build_object('ok', true, 'loan_id', v_loan.id, 'status', 'DITOLAK');

  insert into public.idempotency_keys (key, operation, actor_id, payload_hash, response)
  values (p_idempotency_key, 'reject_loan', v_actor, v_payload_hash, v_response);

  return v_response;
end;
$$;

-- 4.5 Cancel own pending loan (Borrower only)
create or replace function public.cancel_my_loan(p_loan_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor uuid := auth.uid();
  v_loan public.loans%rowtype;
begin
  if v_actor is null or not public.is_active_user() then
    return jsonb_build_object('ok', false, 'code', 'UNAUTHORIZED', 'message', 'Akun tidak aktif.');
  end if;

  select * into v_loan from public.loans where id = p_loan_id and borrower_id = v_actor for update;
  if not found then
    return jsonb_build_object('ok', false, 'code', 'NOT_FOUND', 'message', 'Peminjaman tidak ditemukan.');
  end if;
  if v_loan.status <> 'MENUNGGU_PERSETUJUAN' then
    return jsonb_build_object('ok', false, 'code', 'INVALID_STATE', 'message', 'Hanya pengajuan menunggu persetujuan yang dapat dibatalkan.');
  end if;

  update public.loans set status = 'DIBATALKAN', updated_at = now() where id = v_loan.id;
  return jsonb_build_object('ok', true, 'loan_id', v_loan.id, 'status', 'DIBATALKAN');
end;
$$;

-- 4.6 Get borrower's own QR token (allowed for DISETUJUI and SEDANG_DIPINJAM)
create or replace function public.get_my_loan_qr(p_loan_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor uuid := auth.uid();
  v_loan public.loans%rowtype;
begin
  if v_actor is null or not public.is_active_user() then
    return jsonb_build_object('ok', false, 'code', 'UNAUTHORIZED', 'message', 'Akun tidak aktif.');
  end if;

  select * into v_loan
  from public.loans
  where id = p_loan_id and borrower_id = v_actor;

  if not found then
    return jsonb_build_object('ok', false, 'code', 'NOT_FOUND', 'message', 'Transaksi tidak ditemukan.');
  end if;

  if v_loan.status not in ('DISETUJUI', 'SEDANG_DIPINJAM') or v_loan.qr_token is null then
    return jsonb_build_object('ok', false, 'code', 'QR_UNAVAILABLE', 'message', 'QR hanya tersedia untuk peminjaman disetujui atau sedang dipinjam.');
  end if;

  return jsonb_build_object(
    'ok', true,
    'loan_id', v_loan.id,
    'qr_token', v_loan.qr_token,
    'effective_status', public.compute_effective_status(v_loan.status, v_loan.start_time, v_loan.end_time)
  );
end;
$$;

-- 4.7 Read-only QR verification for Petugas Sarpras
create or replace function public.verify_qr_transaction(
  p_qr_token text,
  p_action text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text := public.current_user_role();
  v_loan record;
  v_effective text;
  v_items jsonb;
begin
  if v_role not in ('petugas_sarpras', 'admin') then
    return jsonb_build_object('ok', false, 'code', 'FORBIDDEN', 'message', 'Hanya Petugas Sarpras atau Admin yang dapat memverifikasi QR.');
  end if;
  if p_action not in ('PICKUP', 'RETURN') then
    return jsonb_build_object('ok', false, 'code', 'INVALID_ACTION', 'message', 'Tindakan harus PICKUP atau RETURN.');
  end if;

  select
    l.id,
    l.purpose,
    l.status,
    l.start_time,
    l.end_time,
    u.name as borrower_name,
    u.email as borrower_email,
    rm.name as room_name
  into v_loan
  from public.loans l
  join public.users u on u.id = l.borrower_id
  left join public.rooms rm on rm.id = l.room_id
  where l.qr_token = p_qr_token;

  if not found then
    return jsonb_build_object('ok', false, 'code', 'NOT_FOUND', 'message', 'QR transaksi tidak dikenali.');
  end if;

  v_effective := public.compute_effective_status(v_loan.status, v_loan.start_time, v_loan.end_time);

  if p_action = 'PICKUP' and v_effective <> 'DISETUJUI' then
    return jsonb_build_object(
      'ok', false,
      'code', 'INVALID_STATE',
      'message', 'QR tidak valid untuk pengambilan (status saat ini: ' || v_effective || ').'
    );
  end if;

  if p_action = 'RETURN' and v_loan.status <> 'SEDANG_DIPINJAM' then
    return jsonb_build_object(
      'ok', false,
      'code', 'INVALID_STATE',
      'message', 'QR tidak valid untuk pengembalian (status saat ini: ' || v_effective || ').'
    );
  end if;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'item_id', li.item_id,
      'name', i.name,
      'approved_qty', li.approved_qty,
      'picked_up_qty', li.picked_up_qty
    ) order by i.name
  ), '[]'::jsonb)
  into v_items
  from public.loan_items li
  join public.items i on i.id = li.item_id
  where li.loan_id = v_loan.id and li.approved_qty > 0;

  return jsonb_build_object(
    'ok', true,
    'loan_id', v_loan.id,
    'purpose', v_loan.purpose,
    'borrower_name', v_loan.borrower_name,
    'borrower_email', v_loan.borrower_email,
    'room_name', v_loan.room_name,
    'start_time', v_loan.start_time,
    'end_time', v_loan.end_time,
    'effective_status', v_effective,
    'items', v_items
  );
end;
$$;

-- 4.8 Atomic & Idempotent Handover Confirmation (PICKUP / RETURN, covers BB-07 & KI-04)
create or replace function public.confirm_handover(
  p_qr_token text,
  p_action text,
  p_idempotency_key uuid,
  p_item_reports jsonb default '[]'::jsonb,
  p_notes text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_actor uuid := auth.uid();
  v_role text := public.current_user_role();
  v_payload_hash text := encode(
    pg_catalog.sha256(convert_to(jsonb_build_object(
      'qr_token', p_qr_token,
      'action', p_action,
      'item_reports', coalesce(p_item_reports, '[]'::jsonb),
      'notes', coalesce(p_notes, '')
    )::text, 'UTF8')),
    'hex'
  );
  v_existing public.idempotency_keys%rowtype;
  v_loan public.loans%rowtype;
  v_effective text;
  v_rec record;
  v_returned integer;
  v_damaged integer;
  v_lost integer;
  v_note text;
  v_response jsonb;
begin
  if v_actor is null or v_role not in ('petugas_sarpras', 'admin') then
    return jsonb_build_object('ok', false, 'code', 'FORBIDDEN', 'message', 'Hanya Petugas Sarpras atau Admin yang dapat mengonfirmasi serah-terima.');
  end if;
  if p_action not in ('PICKUP', 'RETURN') then
    return jsonb_build_object('ok', false, 'code', 'INVALID_ACTION', 'message', 'Tindakan harus PICKUP atau RETURN.');
  end if;

  perform pg_advisory_xact_lock(hashtext('confirm_handover:' || p_idempotency_key::text));

  select * into v_existing
  from public.idempotency_keys
  where key = p_idempotency_key and operation = 'confirm_handover';

  if found then
    if v_existing.actor_id <> v_actor or v_existing.payload_hash <> v_payload_hash then
      return jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_PAYLOAD_MISMATCH', 'message', 'Kunci idempotency sudah dipakai untuk payload berbeda.');
    end if;
    return v_existing.response;
  end if;

  select * into v_loan from public.loans where qr_token = p_qr_token for update;
  if not found then
    return jsonb_build_object('ok', false, 'code', 'NOT_FOUND', 'message', 'QR transaksi tidak ditemukan.');
  end if;

  v_effective := public.compute_effective_status(v_loan.status, v_loan.start_time, v_loan.end_time);

  if p_action = 'PICKUP' then
    if v_effective <> 'DISETUJUI' then
      return jsonb_build_object('ok', false, 'code', 'INVALID_STATE', 'message', 'Pengambilan hanya dapat dilakukan pada transaksi berstatus DISETUJUI.');
    end if;

    update public.loan_items
    set picked_up_qty = approved_qty
    where loan_id = v_loan.id and approved_qty > 0;

    update public.loans
    set status = 'SEDANG_DIPINJAM',
        picked_up_at = now(),
        updated_at = now()
    where id = v_loan.id;

    insert into public.handover_logs (loan_id, officer_id, action, idempotency_key, notes)
    values (v_loan.id, v_actor, 'PICKUP', p_idempotency_key, nullif(trim(coalesce(p_notes, '')), ''));

    v_response := jsonb_build_object(
      'ok', true,
      'loan_id', v_loan.id,
      'action', 'PICKUP',
      'status', 'SEDANG_DIPINJAM'
    );
  else
    if v_loan.status <> 'SEDANG_DIPINJAM' then
      return jsonb_build_object('ok', false, 'code', 'INVALID_STATE', 'message', 'Pengembalian hanya dapat dilakukan pada transaksi berstatus SEDANG_DIPINJAM.');
    end if;

    for v_rec in
      select
        li.id as loan_item_id,
        li.item_id,
        li.picked_up_qty,
        i.name as item_name
      from public.loan_items li
      join public.items i on i.id = li.item_id
      where li.loan_id = v_loan.id and li.picked_up_qty > 0
      order by li.item_id
      for update of i
    loop
      select
        coalesce((elem->>'returned_qty')::integer, v_rec.picked_up_qty),
        coalesce((elem->>'damaged_qty')::integer, 0),
        coalesce((elem->>'lost_qty')::integer, 0),
        nullif(trim(coalesce(elem->>'condition_note', '')), '')
      into v_returned, v_damaged, v_lost, v_note
      from jsonb_array_elements(coalesce(p_item_reports, '[]'::jsonb)) elem
      where (elem->>'item_id')::uuid = v_rec.item_id
      limit 1;

      if not found then
        v_returned := v_rec.picked_up_qty;
        v_damaged := 0;
        v_lost := 0;
        v_note := null;
      end if;

      if v_returned < 0 or v_damaged < 0 or v_lost < 0 or (v_returned + v_damaged + v_lost) <> v_rec.picked_up_qty then
        return jsonb_build_object(
          'ok', false,
          'code', 'INVALID_RETURN_COUNTS',
          'message', 'Total kembali + rusak + hilang untuk ' || v_rec.item_name || ' harus sama dengan ' || v_rec.picked_up_qty || '.'
        );
      end if;

      update public.loan_items
      set returned_qty = v_returned,
          damaged_qty = v_damaged,
          lost_qty = v_lost,
          condition_note = v_note
      where id = v_rec.loan_item_id;

      if v_damaged > 0 or v_lost > 0 then
        update public.items
        set total_qty = greatest(total_qty - (v_damaged + v_lost), 0),
            damaged_qty = damaged_qty + v_damaged,
            lost_qty = lost_qty + v_lost,
            updated_at = now()
        where id = v_rec.item_id;
      end if;
    end loop;

    update public.loans
    set status = 'SELESAI',
        returned_at = now(),
        updated_at = now()
    where id = v_loan.id;

    insert into public.handover_logs (loan_id, officer_id, action, idempotency_key, notes, item_conditions)
    values (v_loan.id, v_actor, 'RETURN', p_idempotency_key, nullif(trim(coalesce(p_notes, '')), ''), coalesce(p_item_reports, '[]'::jsonb));

    v_response := jsonb_build_object(
      'ok', true,
      'loan_id', v_loan.id,
      'action', 'RETURN',
      'status', 'SELESAI'
    );
  end if;

  insert into public.idempotency_keys (key, operation, actor_id, payload_hash, response)
  values (p_idempotency_key, 'confirm_handover', v_actor, v_payload_hash, v_response);

  return v_response;
end;
$$;

-- 4.9 Scoped handover queue for Petugas Sarpras (no bulk loans table read, no qr_token exposure)
create or replace function public.get_handover_queue()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text := public.current_user_role();
  v_rows jsonb;
begin
  if v_role not in ('petugas_sarpras', 'admin') then
    raise exception 'FORBIDDEN: Hanya Petugas Sarpras atau Admin yang dapat mengakses antrean serah-terima.';
  end if;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'id', l.id,
      'purpose', l.purpose,
      'start_time', l.start_time,
      'end_time', l.end_time,
      'status', l.status,
      'effective_status', public.compute_effective_status(l.status, l.start_time, l.end_time),
      'borrower_name', u.name,
      'room_id', l.room_id,
      'room_name', rm.name,
      'items', coalesce((
        select jsonb_agg(jsonb_build_object(
          'item_id', li.item_id,
          'item_name', i.name,
          'requested_qty', li.requested_qty,
          'approved_qty', li.approved_qty,
          'picked_up_qty', li.picked_up_qty
        ) order by i.name)
        from public.loan_items li
        join public.items i on i.id = li.item_id
        where li.loan_id = l.id and li.approved_qty > 0
      ), '[]'::jsonb)
    ) order by l.start_time asc
  ), '[]'::jsonb)
  into v_rows
  from public.loans l
  join public.users u on u.id = l.borrower_id
  left join public.rooms rm on rm.id = l.room_id
  where (l.status = 'DISETUJUI' and (l.start_time + interval '30 minutes') > now())
     or l.status = 'SEDANG_DIPINJAM';

  return v_rows;
end;
$$;

-- 4.10 Admin stock adjustment with audit log and idempotency (covers BB-06)
create or replace function public.adjust_item_stock(
  p_item_id uuid,
  p_delta integer,
  p_reason text,
  p_idempotency_key uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_actor uuid := auth.uid();
  v_role text := public.current_user_role();
  v_reason text := trim(coalesce(p_reason, ''));
  v_payload_hash text := encode(
    pg_catalog.sha256(convert_to(jsonb_build_object('item_id', p_item_id, 'delta', p_delta, 'reason', v_reason)::text, 'UTF8')),
    'hex'
  );
  v_existing public.idempotency_keys%rowtype;
  v_item public.items%rowtype;
  v_active_reserved integer;
  v_new_total integer;
  v_response jsonb;
begin
  if v_actor is null or v_role <> 'admin' then
    return jsonb_build_object('ok', false, 'code', 'FORBIDDEN', 'message', 'Hanya Admin yang dapat menyesuaikan stok.');
  end if;
  if p_delta = 0 then
    return jsonb_build_object('ok', false, 'code', 'INVALID_DELTA', 'message', 'Perubahan stok tidak boleh nol.');
  end if;
  if v_reason = '' then
    return jsonb_build_object('ok', false, 'code', 'VALIDATION_ERROR', 'message', 'Alasan penyesuaian stok wajib diisi.');
  end if;

  perform pg_advisory_xact_lock(hashtext('adjust_item_stock:' || p_idempotency_key::text));

  select * into v_existing
  from public.idempotency_keys
  where key = p_idempotency_key and operation = 'adjust_item_stock';

  if found then
    if v_existing.actor_id <> v_actor or v_existing.payload_hash <> v_payload_hash then
      return jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_PAYLOAD_MISMATCH', 'message', 'Kunci idempotency tidak cocok.');
    end if;
    return v_existing.response;
  end if;

  select * into v_item from public.items where id = p_item_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'code', 'NOT_FOUND', 'message', 'Barang tidak ditemukan.');
  end if;

  select coalesce(sum(li.approved_qty), 0)
  into v_active_reserved
  from public.loan_items li
  join public.loans l on l.id = li.loan_id
  where li.item_id = p_item_id
    and (
      (l.status = 'DISETUJUI' and (l.start_time + interval '30 minutes') > now())
      or l.status = 'SEDANG_DIPINJAM'
    );

  v_new_total := v_item.total_qty + p_delta;
  if v_new_total < 0 or v_new_total < v_active_reserved then
    return jsonb_build_object(
      'ok', false,
      'code', 'BELOW_RESERVED',
      'message', 'Stok akhir tidak boleh kurang dari jumlah yang sedang direservasi atau dipinjam (' || v_active_reserved || ' unit).'
    );
  end if;

  update public.items
  set total_qty = v_new_total,
      updated_at = now()
  where id = p_item_id;

  insert into public.stock_adjustments (
    item_id, admin_id, delta, previous_total_qty, new_total_qty, reason, idempotency_key
  ) values (
    p_item_id, v_actor, p_delta, v_item.total_qty, v_new_total, v_reason, p_idempotency_key
  );

  v_response := jsonb_build_object(
    'ok', true,
    'item_id', p_item_id,
    'previous_total_qty', v_item.total_qty,
    'new_total_qty', v_new_total
  );

  insert into public.idempotency_keys (key, operation, actor_id, payload_hash, response)
  values (p_idempotency_key, 'adjust_item_stock', v_actor, v_payload_hash, v_response);

  return v_response;
end;
$$;

-- 4.11 Admin operational dashboard summary
create or replace function public.get_admin_summary()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text := public.current_user_role();
  v_pending integer;
  v_active integer;
  v_overdue integer;
  v_recent jsonb;
begin
  if v_role <> 'admin' then
    raise exception 'FORBIDDEN: Hanya Admin yang dapat melihat ringkasan operasional.';
  end if;

  select count(*) into v_pending
  from public.loans
  where status = 'MENUNGGU_PERSETUJUAN' and end_time > now();

  select count(*) into v_active
  from public.loans
  where status = 'SEDANG_DIPINJAM' and end_time > now();

  select count(*) into v_overdue
  from public.loans
  where status = 'SEDANG_DIPINJAM' and end_time <= now();

  select coalesce(jsonb_agg(sub.row_data), '[]'::jsonb)
  into v_recent
  from (
    select jsonb_build_object(
      'id', l.id,
      'purpose', l.purpose,
      'start_time', l.start_time,
      'end_time', l.end_time,
      'room_name', rm.name,
      'borrower_name', u.name
    ) as row_data
    from public.loans l
    join public.users u on u.id = l.borrower_id
    left join public.rooms rm on rm.id = l.room_id
    where l.status = 'MENUNGGU_PERSETUJUAN' and l.end_time > now()
    order by l.created_at asc
    limit 3
  ) sub;

  return jsonb_build_object(
    'pending_count', v_pending,
    'active_count', v_active,
    'overdue_count', v_overdue,
    'recent_pending', v_recent
  );
end;
$$;

-- Grant EXECUTE only to authenticated users; internal checks enforce exact roles
revoke all on function public.get_availability_summary(timestamptz, timestamptz) from public;
revoke all on function public.create_loan(uuid, jsonb) from public;
revoke all on function public.approve_loan_atomic(uuid, jsonb, uuid) from public;
revoke all on function public.reject_loan(uuid, text, uuid) from public;
revoke all on function public.cancel_my_loan(uuid) from public;
revoke all on function public.get_my_loan_qr(uuid) from public;
revoke all on function public.verify_qr_transaction(text, text) from public;
revoke all on function public.confirm_handover(text, text, uuid, jsonb, text) from public;
revoke all on function public.get_handover_queue() from public;
revoke all on function public.adjust_item_stock(uuid, integer, text, uuid) from public;
revoke all on function public.get_admin_summary() from public;

grant execute on function public.current_user_role() to authenticated;
grant execute on function public.is_active_user() to authenticated;
grant execute on function public.compute_effective_status(text, timestamptz, timestamptz) to authenticated;
grant execute on function public.get_availability_summary(timestamptz, timestamptz) to authenticated;
grant execute on function public.create_loan(uuid, jsonb) to authenticated;
grant execute on function public.approve_loan_atomic(uuid, jsonb, uuid) to authenticated;
grant execute on function public.reject_loan(uuid, text, uuid) to authenticated;
grant execute on function public.cancel_my_loan(uuid) to authenticated;
grant execute on function public.get_my_loan_qr(uuid) to authenticated;
grant execute on function public.verify_qr_transaction(text, text) to authenticated;
grant execute on function public.confirm_handover(text, text, uuid, jsonb, text) to authenticated;
grant execute on function public.get_handover_queue() to authenticated;
grant execute on function public.adjust_item_stock(uuid, integer, text, uuid) to authenticated;
grant execute on function public.get_admin_summary() to authenticated;

