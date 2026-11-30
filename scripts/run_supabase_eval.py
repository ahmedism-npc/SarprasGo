#!/usr/bin/env python3
"""
Automated Production Evaluation Script for SarprasGo Paper (Tables 3 & 4).
Runs Black-Box (BB-02..BB-08), Concurrency (KI-01..KI-02), and Idempotency (KI-03..KI-04)
against a configured Supabase project using only the Python standard library.

Required environment variables:
  SUPABASE_URL              e.g. https://xxxx.supabase.co
  SUPABASE_PUBLISHABLE_KEY  Supabase anon/publishable key
  BORROWER_EMAIL / BORROWER_PASSWORD
  ADMIN_EMAIL    / ADMIN_PASSWORD
  OFFICER_EMAIL  / OFFICER_PASSWORD
"""

import concurrent.futures
import datetime as dt
import json
import os
import sys
import urllib.error
import urllib.request
import uuid


SUPABASE_URL = os.environ.get("SUPABASE_URL", "").rstrip("/")
API_KEY = os.environ.get("SUPABASE_PUBLISHABLE_KEY", "")


def http_json(method: str, path: str, token: str | None = None, body=None):
    url = f"{SUPABASE_URL}{path}"
    data = json.dumps(body).encode("utf-8") if body is not None else None
    headers = {
        "apikey": API_KEY,
        "Content-Type": "application/json",
    }
    if token:
        headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=20) as resp:
            raw = resp.read().decode("utf-8")
            return resp.status, (json.loads(raw) if raw else None)
    except urllib.error.HTTPError as exc:
        raw = exc.read().decode("utf-8")
        try:
            parsed = json.loads(raw) if raw else None
        except json.JSONDecodeError:
            parsed = raw
        return exc.code, parsed


def sign_in(email: str, password: str) -> str:
    status, data = http_json(
        "POST",
        "/auth/v1/token?grant_type=password",
        body={"email": email, "password": password},
    )
    if status != 200 or not isinstance(data, dict) or "access_token" not in data:
        raise RuntimeError(f"Login gagal untuk {email}: {status} {data}")
    return data["access_token"]


def rpc(name: str, token: str, params: dict | None = None):
    return http_json("POST", f"/rest/v1/rpc/{name}", token=token, body=params or {})


def main() -> int:
    required = [
        "SUPABASE_URL",
        "SUPABASE_PUBLISHABLE_KEY",
        "BORROWER_EMAIL",
        "BORROWER_PASSWORD",
        "ADMIN_EMAIL",
        "ADMIN_PASSWORD",
        "OFFICER_EMAIL",
        "OFFICER_PASSWORD",
    ]
    missing = [k for k in required if not os.environ.get(k)]
    if missing:
        print(f"Environment variables belum lengkap: {', '.join(missing)}")
        return 2

    results: list[tuple[str, bool, str]] = []

    # BB-02: Login 3 roles
    try:
        borrower_token = sign_in(os.environ["BORROWER_EMAIL"], os.environ["BORROWER_PASSWORD"])
        admin_token = sign_in(os.environ["ADMIN_EMAIL"], os.environ["ADMIN_PASSWORD"])
        officer_token = sign_in(os.environ["OFFICER_EMAIL"], os.environ["OFFICER_PASSWORD"])
        results.append(("BB-02", True, "Login 3 role (Peminjam, Admin, Petugas Sarpras) berhasil"))
    except Exception as exc:
        results.append(("BB-02", False, str(exc)))
        print_summary(results)
        return 1

    now = dt.datetime.now(dt.timezone.utc)
    start_iso = (now + dt.timedelta(days=2)).replace(microsecond=0).isoformat()
    end_iso = (now + dt.timedelta(days=2, hours=2)).replace(microsecond=0).isoformat()

    # BB-03: Catalog availability & create_loan
    st_cat, catalog = rpc(
        "get_availability_summary",
        borrower_token,
        {"p_start_time": start_iso, "p_end_time": end_iso},
    )
    items = (catalog or {}).get("items", []) if isinstance(catalog, dict) else []
    rooms = (catalog or {}).get("rooms", []) if isinstance(catalog, dict) else []
    if st_cat != 200 or not items or not rooms:
        results.append(("BB-03", False, f"Katalog gagal dimuat: {st_cat} {catalog}"))
        print_summary(results)
        return 1

    target_item = items[0]
    target_room = rooms[0]

    # KI-03: Idempotency create_loan (same UUID sent 3x)
    idem_create_key = str(uuid.uuid4())
    loan_payload = {
        "purpose": "Uji Otomatis BB-03 & KI-03",
        "start_time": start_iso,
        "end_time": end_iso,
        "room_id": target_room["id"],
        "items": [{"item_id": target_item["id"], "requested_qty": 1}],
        "is_organization": False,
        "organization_name": None,
    }
    responses_ki03 = [
        rpc("create_loan", borrower_token, {"p_idempotency_key": idem_create_key, "p_loan": loan_payload})
        for _ in range(3)
    ]
    loan_ids = {r[1].get("loan_id") for r in responses_ki03 if r[0] == 200 and isinstance(r[1], dict) and r[1].get("ok")}
    bb03_ok = len(loan_ids) == 1
    results.append(("BB-03", bb03_ok, f"Pengajuan dibuat: loan_id={next(iter(loan_ids), None)}"))
    results.append(("KI-03", len(loan_ids) == 1 and all(r[0] == 200 for r in responses_ki03), f"3x request UUID sama menghasilkan {len(loan_ids)} transaksi"))
    main_loan_id = next(iter(loan_ids))

    # BB-05: Admin approves main loan
    st_app, app_res = rpc(
        "approve_loan_atomic",
        admin_token,
        {
            "p_loan_id": main_loan_id,
            "p_approved_items": [{"item_id": target_item["id"], "approved_qty": 1}],
            "p_idempotency_key": str(uuid.uuid4()),
        },
    )
    bb05_ok = st_app == 200 and isinstance(app_res, dict) and app_res.get("ok") is True
    results.append(("BB-05", bb05_ok, f"Approval Admin: {app_res}"))

    # BB-04: Borrower retrieves own QR token
    st_qr, qr_res = rpc("get_my_loan_qr", borrower_token, {"p_loan_id": main_loan_id})
    qr_token = qr_res.get("qr_token") if isinstance(qr_res, dict) else None
    results.append(("BB-04", st_qr == 200 and bool(qr_token), f"QR tersedia={bool(qr_token)}"))

    # BB-06: Admin stock adjustment (+1 then -1 to restore)
    st_adj1, adj1 = rpc(
        "adjust_item_stock",
        admin_token,
        {
            "p_item_id": target_item["id"],
            "p_delta": 1,
            "p_reason": "Uji BB-06 tambah sementara",
            "p_idempotency_key": str(uuid.uuid4()),
        },
    )
    st_adj2, adj2 = rpc(
        "adjust_item_stock",
        admin_token,
        {
            "p_item_id": target_item["id"],
            "p_delta": -1,
            "p_reason": "Uji BB-06 kembalikan stok",
            "p_idempotency_key": str(uuid.uuid4()),
        },
    )
    bb06_ok = (
        st_adj1 == 200
        and isinstance(adj1, dict)
        and adj1.get("ok") is True
        and st_adj2 == 200
        and isinstance(adj2, dict)
        and adj2.get("ok") is True
    )
    results.append(("BB-06", bb06_ok, f"adjust_item_stock +1/-1: {adj1} / {adj2}"))

    # BB-07 & KI-04: Officer verifies QR, sends PICKUP 2x concurrently with same UUID, then RETURN
    st_ver, ver_res = rpc("verify_qr_transaction", officer_token, {"p_qr_token": qr_token, "p_action": "PICKUP"})
    pickup_key = str(uuid.uuid4())
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        f1 = pool.submit(
            rpc,
            "confirm_handover",
            officer_token,
            {"p_qr_token": qr_token, "p_action": "PICKUP", "p_idempotency_key": pickup_key},
        )
        f2 = pool.submit(
            rpc,
            "confirm_handover",
            officer_token,
            {"p_qr_token": qr_token, "p_action": "PICKUP", "p_idempotency_key": pickup_key},
        )
        p1, p2 = f1.result(), f2.result()
    ki04_ok = (
        p1[0] == 200
        and p2[0] == 200
        and isinstance(p1[1], dict)
        and p1[1].get("ok") is True
        and isinstance(p2[1], dict)
        and p2[1].get("ok") is True
    )
    st_ret, ret_res = rpc(
        "confirm_handover",
        officer_token,
        {
            "p_qr_token": qr_token,
            "p_action": "RETURN",
            "p_idempotency_key": str(uuid.uuid4()),
            "p_item_reports": [{"item_id": target_item["id"], "returned_qty": 1, "damaged_qty": 0, "lost_qty": 0}],
            "p_notes": "Uji BB-07 kembali baik",
        },
    )
    bb07_ok = st_ver == 200 and (ver_res or {}).get("ok") is True and ki04_ok and st_ret == 200 and (ret_res or {}).get("ok") is True
    results.append(("BB-07", bb07_ok, f"Verify/Pickup/Return: {ret_res}"))
    results.append(("KI-04", ki04_ok, f"2x PICKUP UUID sama: {p1[1]} & {p2[1]}"))

    # BB-08: RLS enforcement (Borrower forbidden from Admin/Officer actions & qr_token column)
    st_forbid_app, forbid_app = rpc(
        "approve_loan_atomic",
        borrower_token,
        {"p_loan_id": main_loan_id, "p_approved_items": [], "p_idempotency_key": str(uuid.uuid4())},
    )
    st_forbid_stock, forbid_stock = rpc(
        "adjust_item_stock",
        borrower_token,
        {"p_item_id": target_item["id"], "p_delta": 5, "p_reason": "Bypass", "p_idempotency_key": str(uuid.uuid4())},
    )
    st_forbid_qr_col, _ = http_json("GET", "/rest/v1/loans?select=id,qr_token", token=borrower_token)
    bb08_ok = (
        isinstance(forbid_app, dict)
        and forbid_app.get("ok") is False
        and isinstance(forbid_stock, dict)
        and forbid_stock.get("ok") is False
        and st_forbid_qr_col in (401, 403)
    )
    results.append(("BB-08", bb08_ok, f"approve={forbid_app}, stock={forbid_stock}, qr_col_http={st_forbid_qr_col}"))

    # KI-01: Concurrent item approval when total stock = remaining stock
    slot_start = (now + dt.timedelta(days=5)).replace(microsecond=0).isoformat()
    slot_end = (now + dt.timedelta(days=5, hours=2)).replace(microsecond=0).isoformat()
    _, cat_ki01 = rpc("get_availability_summary", borrower_token, {"p_start_time": slot_start, "p_end_time": slot_end})
    item_ki01 = cat_ki01["items"][0]
    avail_qty = item_ki01["available_qty"]
    _, c1 = rpc(
        "create_loan",
        borrower_token,
        {
            "p_idempotency_key": str(uuid.uuid4()),
            "p_loan": {
                "purpose": "Uji KI-01 A",
                "start_time": slot_start,
                "end_time": slot_end,
                "room_id": None,
                "items": [{"item_id": item_ki01["id"], "requested_qty": avail_qty}],
                "is_organization": False,
                "organization_name": None,
            },
        },
    )
    _, c2 = rpc(
        "create_loan",
        borrower_token,
        {
            "p_idempotency_key": str(uuid.uuid4()),
            "p_loan": {
                "purpose": "Uji KI-01 B",
                "start_time": slot_start,
                "end_time": slot_end,
                "room_id": None,
                "items": [{"item_id": item_ki01["id"], "requested_qty": avail_qty}],
                "is_organization": False,
                "organization_name": None,
            },
        },
    )
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        fa = pool.submit(
            rpc,
            "approve_loan_atomic",
            admin_token,
            {
                "p_loan_id": c1["loan_id"],
                "p_approved_items": [{"item_id": item_ki01["id"], "approved_qty": avail_qty}],
                "p_idempotency_key": str(uuid.uuid4()),
            },
        )
        fb = pool.submit(
            rpc,
            "approve_loan_atomic",
            admin_token,
            {
                "p_loan_id": c2["loan_id"],
                "p_approved_items": [{"item_id": item_ki01["id"], "approved_qty": avail_qty}],
                "p_idempotency_key": str(uuid.uuid4()),
            },
        )
        ra, rb = fa.result()[1], fb.result()[1]
    ok_count_ki01 = sum(1 for r in (ra, rb) if isinstance(r, dict) and r.get("ok") is True)
    results.append(("KI-01", ok_count_ki01 == 1, f"Disetujui={ok_count_ki01}/2 | A={ra} | B={rb}"))

    # KI-02: Concurrent room approval on overlapping schedule
    room_start = (now + dt.timedelta(days=6)).replace(microsecond=0).isoformat()
    room_end = (now + dt.timedelta(days=6, hours=2)).replace(microsecond=0).isoformat()
    _, r1 = rpc(
        "create_loan",
        borrower_token,
        {
            "p_idempotency_key": str(uuid.uuid4()),
            "p_loan": {
                "purpose": "Uji KI-02 Ruang A",
                "start_time": room_start,
                "end_time": room_end,
                "room_id": target_room["id"],
                "items": [],
                "is_organization": False,
                "organization_name": None,
            },
        },
    )
    _, r2 = rpc(
        "create_loan",
        borrower_token,
        {
            "p_idempotency_key": str(uuid.uuid4()),
            "p_loan": {
                "purpose": "Uji KI-02 Ruang B",
                "start_time": room_start,
                "end_time": room_end,
                "room_id": target_room["id"],
                "items": [],
                "is_organization": False,
                "organization_name": None,
            },
        },
    )
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        fr1 = pool.submit(
            rpc,
            "approve_loan_atomic",
            admin_token,
            {"p_loan_id": r1["loan_id"], "p_approved_items": [], "p_idempotency_key": str(uuid.uuid4())},
        )
        fr2 = pool.submit(
            rpc,
            "approve_loan_atomic",
            admin_token,
            {"p_loan_id": r2["loan_id"], "p_approved_items": [], "p_idempotency_key": str(uuid.uuid4())},
        )
        rr1, rr2 = fr1.result()[1], fr2.result()[1]
    ok_count_ki02 = sum(1 for r in (rr1, rr2) if isinstance(r, dict) and r.get("ok") is True)
    results.append(("KI-02", ok_count_ki02 == 1, f"Disetujui={ok_count_ki02}/2 | A={rr1} | B={rr2}"))

    print_summary(results)
    return 0 if all(ok for _, ok, _ in results) else 1


def print_summary(results: list[tuple[str, bool, str]]):
    passed = sum(1 for _, ok, _ in results if ok)
    print("\n=== HASIL EVALUASI PRODUKSI SARPRASGO ===")
    for code, ok, detail in results:
        status = "LULUS" if ok else "GAGAL"
        print(f"[{status}] {code}: {detail}")
    print(f"Ringkasan: {passed}/{len(results)} skenario lulus ({(passed / len(results) * 100):.1f}%)")


if __name__ == "__main__":
    sys.exit(main())

