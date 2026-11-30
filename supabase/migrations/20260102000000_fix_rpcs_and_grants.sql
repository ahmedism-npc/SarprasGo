-- SarprasGo Patch Migration:
-- 1. Fix pgcrypto search_path error on Supabase by using built-in pg_catalog.sha256 and gen_random_uuid()
-- 2. Fix compute_effective_status volatility (STABLE instead of IMMUTABLE)
-- 3. Simplify deterministic row-level item locking in approve_loan_atomic and confirm_handover
-- 4. Ensure schema, table, column (excluding qr_token), and function permissions for authenticated role

grant usage on schema public to authenticated;
revoke all on public.users, public.items, public.rooms, public.loans, public.loan_items, public.handover_logs, public.stock_adjustments, public.idempotency_keys from anon, authenticated;

grant select on public.users to authenticated;
grant select on public.items to authenticated;
grant select on public.rooms to authenticated;
grant select on public.loan_items to authenticated;
grant select on public.handover_logs to authenticated;
grant select on public.stock_adjustments to authenticated;

grant select (
  id, borrower_id, purpose, room_id, start_time, end_time, status,
  is_organization, organization_name, rejection_reason,
  approved_by, approved_at, picked_up_at, returned_at, created_at, updated_at
) on public.loans to authenticated;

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

  if v_room_id is not null and not exists (select 1 from public.rooms where id = v_room_id and is_active = true) then
    return jsonb_build_object('ok', false, 'code', 'ROOM_NOT_FOUND', 'message', 'Ruang yang dipilih tidak ditemukan.');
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
      if not exists (select 1 from public.items where id = (v_item->>'item_id')::uuid and is_active = true) then
        raise exception 'ITEM_NOT_FOUND: Barang tidak ditemukan.';
      end if;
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

  -- Lock all involved item rows in deterministic ORDER BY id first to avoid deadlocks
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

    perform 1
    from public.items i
    where i.id in (select li.item_id from public.loan_items li where li.loan_id = v_loan.id and li.picked_up_qty > 0)
    order by i.id
    for update;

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
    loop
      select
        coalesce((elem->>'returned_qty')::integer, v_rec.picked_up_qty),
        coalesce((elem->>'damaged_qty')::integer, 0),
        coalesce((elem->>'lost_qty')::integer, 0),
        nullif(trim(coalesce(elem->>'condition_note', '')), '')
      into v_returned, v_damaged, v_lost, v_note
      from jsonb_array_elements(coalesce(p_item_reports, '[]'::jsonb)) elem
      where elem->>'item_id' = v_rec.item_id::text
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

