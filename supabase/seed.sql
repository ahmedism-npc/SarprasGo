-- Seed initial catalog items and rooms for SarprasGo (Fakultas Sains dan Teknologi)
-- Note: Create auth users in Supabase Dashboard or Auth API first, then insert their UUIDs into public.users.

insert into public.items (name, category, total_qty, icon) values
  ('Proyektor Epson', 'Audio Visual', 4, 'videocam'),
  ('Speaker Aktif', 'Audio', 6, 'speaker'),
  ('Mikrofon Wireless', 'Audio', 8, 'mic'),
  ('Kabel HDMI 10m', 'Aksesori', 3, 'cable')
on conflict do nothing;

insert into public.rooms (name, location, capacity, icon) values
  ('Aula Microteaching', 'Gedung A · Lantai 2', 80, 'meeting_room'),
  ('Laboratorium Komputer', 'Gedung B · Lantai 1', 40, 'computer'),
  ('Ruang Kelas 204', 'Gedung C · Lantai 2', 35, 'door_front')
on conflict do nothing;

-- Example user activation template (replace UUIDs with actual auth.users IDs):
-- insert into public.users (id, name, email, role, user_type, is_active) values
--   ('<ADMIN_UUID>', 'Admin Sarpras', 'admin@uin-malang.ac.id', 'admin', 'staf', true),
--   ('<OFFICER_UUID>', 'Petugas Sarpras', 'petugas@uin-malang.ac.id', 'petugas_sarpras', 'staf', true),
--   ('<BORROWER_UUID>', 'Nadia Putri', 'nadia@student.uin-malang.ac.id', 'peminjam', 'mahasiswa', true)
-- on conflict (id) do update set is_active = true;

