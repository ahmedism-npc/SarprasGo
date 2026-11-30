# Validasi SarprasGo terhadap Paper, PRD, dan RBA

## Status Implementasi Terkini

| Area | Implementasi Saat Ini | Status |
| --- | --- | --- |
| Skema Database & RLS Supabase | `supabase/migrations/20260101000000_init_sarprasgo.sql` mencakup tabel `users`, `items`, `rooms`, `loans`, `loan_items`, `handover_logs`, `stock_adjustments`, `idempotency_keys`, RLS per peran, dan pencabutan akses langsung kolom `qr_token` | Tersedia (siap migrasi ke proyek Supabase) |
| Katalog & Ketersediaan | RPC `get_availability_summary` menghitung stok barang dan konflik jadwal ruang secara atomik | Tersambung penuh |
| Pengajuan & Idempotency | Form pengajuan memperbaiki bug overflow `_TimeButton`, menyimpan draft dan UUID idempotency di `SharedPreferences`, memanggil RPC `create_loan` | Tersambung penuh |
| Persetujuan & Penolakan Admin | RPC `approve_loan_atomic` dengan row-level locking (`FOR UPDATE ORDER BY id`) untuk barang/ruang dan RPC `reject_loan` dengan alasan wajib serta idempotency | Tersambung penuh |
| Pembatalan Peminjam | RPC `cancel_my_loan` untuk membatalkan pengajuan berstatus `MENUNGGU_PERSETUJUAN` | Tersambung penuh |
| QR Peminjam | RPC `get_my_loan_qr` dan tombol `Tampilkan QR` aktif untuk status `DISETUJUI`, `SEDANG_DIPINJAM`, dan `TERLAMBAT` | Tersambung penuh |
| Verifikasi & Serah-terima Petugas | RPC `verify_qr_transaction`, `confirm_handover` (PICKUP & RETURN idempoten dengan pencatatan jumlah baik/rusak/hilang), dan `get_handover_queue` | Tersambung penuh |
| Inventaris & Penyesuaian Stok | Halaman `ManagementPage` mendukung penyesuaian stok dengan alasan wajib melalui RPC `adjust_item_stock` dan audit `stock_adjustments` | Tersambung penuh |
| Ringkasan Operasional Admin | Dashboard `HomePage` mengambil statistik langsung dari RPC `get_admin_summary` | Tersambung penuh |
| Pengujian Otomatis | Widget test mencakup 3 peran dan layar sempit 360px, serta skrip `scripts/run_supabase_eval.py` untuk pengujian produksi BB-02..BB-08 dan KI-01..KI-04 | Tersedia |

## Item di Luar Kode Repositori

- Deploy migrasi SQL ke instance Supabase produksi dan jalankan `scripts/run_supabase_eval.py` untuk mengisi hasil aktual Tabel 3 dan Tabel 4 pada paper.
- Unggah lampiran surat pengantar organisasi ke Supabase Storage (membutuhkan konfigurasi bucket privat di proyek Supabase).
- Pengumpulan data responden lapangan UAT dan SUS untuk mengisi Tabel 5 pada paper.
