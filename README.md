# SarprasGo

Aplikasi Flutter peminjaman sarana dan prasarana fakultas berbasis QR Code dan Supabase PostgreSQL. Antarmuka memakai Bahasa Indonesia dan mendukung tiga peran berdasarkan RBAC: Peminjam, Admin, dan Petugas Sarpras.

## Menjalankan mode demo

```sh
flutter pub get
flutter run
```

Pada halaman masuk pilih role lalu tekan **Masuk mode demo**. Mode demo memakai data lokal contoh dan tidak mengirim atau menyimpan transaksi di server.

## Menyiapkan backend Supabase

1. Jalankan migrasi SQL pada proyek Supabase dari `supabase/migrations/20260101000000_init_sarprasgo.sql`.
2. Opsional, isi katalog awal dengan `supabase/seed.sql` dan aktifkan akun pengguna pada tabel `public.users`.
3. Jalankan aplikasi dengan konfigurasi Supabase:

```sh
flutter run \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_SUPABASE_PUBLISHABLE_OR_LEGACY_ANON_KEY
```

Jangan memasukkan `service_role` key ke aplikasi. Kebijakan RLS, pencabutan akses kolom `qr_token`, dan RPC `SECURITY DEFINER` menjadi batas keamanan di database.

## Struktur kode

```text
lib/
  app/                 # Root app
  core/                # Config, model, tema, utilitas WIB
  features/
    auth/              # Login dan profil RBAC
    catalog/           # Katalog barang/ruang, form pengajuan, persistensi draft
    home/              # Dashboard operasional, inventaris, dan penyesuaian stok
    loans/             # Riwayat, antrean admin, pembatalan, penolakan, QR peminjam
    staff/             # Scanner QR serah-terima, PICKUP/RETURN, kondisi barang
supabase/
  migrations/          # Skema tabel, RLS, dan 11 RPC PostgreSQL atomik/idempoten
  seed.sql             # Data awal barang dan ruang
scripts/
  run_supabase_eval.py # Skrip uji produksi Black-Box (BB-02..BB-08) & Konkurensi/Idempotency (KI-01..KI-04)
```

## Validasi lokal dan evaluasi produksi

Validasi lokal:

```sh
flutter analyze
flutter test
flutter build apk --debug
```

Pengujian backend produksi (Tabel 3 dan Tabel 4 pada artikel):

```sh
python scripts/run_supabase_eval.py
```

Setel variabel lingkungan `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, `BORROWER_EMAIL`, `BORROWER_PASSWORD`, `ADMIN_EMAIL`, `ADMIN_PASSWORD`, `OFFICER_EMAIL`, dan `OFFICER_PASSWORD` sebelum menjalankan skrip evaluasi.
