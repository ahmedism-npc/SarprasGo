import 'package:flutter/material.dart';

import '../../../core/models/app_user.dart';
import '../../../core/theme/app_theme.dart';
import 'auth_controller.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.controller});
  final AuthController controller;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  AppRole _demoRole = AppRole.peminjam;
  bool _obscurePassword = true;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppTheme.canvas,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          height: 48,
                          width: 48,
                          decoration: BoxDecoration(
                            color: AppTheme.green,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Icon(Icons.inventory_2_rounded, size: 24, color: Colors.white),
                        ),
                        const SizedBox(width: 14),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'SarprasGo',
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.5,
                                  color: AppTheme.ink,
                                ),
                              ),
                              Text(
                                'Fakultas Sains dan Teknologi',
                                style: TextStyle(fontSize: 12.5, color: AppTheme.muted),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'Masuk ke akun kampus',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.3,
                                color: AppTheme.ink,
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Kelola pengajuan, persetujuan, dan serah-terima fasilitas.',
                              style: TextStyle(fontSize: 13, color: AppTheme.muted, height: 1.35),
                            ),
                            const SizedBox(height: 20),
                            TextField(
                              key: const Key('login-email'),
                              controller: _email,
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.username],
                              decoration: const InputDecoration(
                                labelText: 'Email kampus',
                                hintText: 'nama@uin-malang.ac.id',
                                prefixIcon: Icon(Icons.alternate_email, size: 20),
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              key: const Key('login-password'),
                              controller: _password,
                              obscureText: _obscurePassword,
                              autofillHints: const [AutofillHints.password],
                              decoration: InputDecoration(
                                labelText: 'Kata sandi',
                                prefixIcon: const Icon(Icons.lock_outline, size: 20),
                                suffixIcon: IconButton(
                                  onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                                  icon: Icon(
                                    _obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                                    size: 20,
                                    color: AppTheme.muted,
                                  ),
                                ),
                              ),
                              onSubmitted: (_) => _submit(),
                            ),
                            if (widget.controller.error != null) ...[
                              const SizedBox(height: 14),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF2F2),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: const Color(0xFFFECACA)),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(Icons.error_outline, size: 18, color: Color(0xFFB91C1C)),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        widget.controller.error!,
                                        style: const TextStyle(color: Color(0xFF991B1B), fontSize: 12.5, height: 1.35),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: 18),
                            FilledButton(
                              onPressed: widget.controller.isLoading ? null : _submit,
                              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                              child: widget.controller.isLoading
                                  ? const SizedBox.square(
                                      dimension: 18,
                                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                    )
                                  : const Text('Masuk'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (!widget.controller.isConfigured) ...[
                      const SizedBox(height: 16),
                      Card(
                        color: AppTheme.surfaceSubtle,
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text(
                                'PRATINJAU LOKAL',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.8,
                                  color: AppTheme.muted,
                                ),
                              ),
                              const SizedBox(height: 10),
                              DropdownButtonFormField<AppRole>(
                                initialValue: _demoRole,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Lihat tampilan sebagai',
                                  prefixIcon: Icon(Icons.visibility_outlined, size: 20),
                                ),
                                items: const [
                                  DropdownMenuItem(value: AppRole.peminjam, child: Text('Peminjam')),
                                  DropdownMenuItem(value: AppRole.admin, child: Text('Admin')),
                                  DropdownMenuItem(value: AppRole.petugasSarpras, child: Text('Petugas Sarpras')),
                                ],
                                onChanged: (role) => setState(() => _demoRole = role ?? AppRole.peminjam),
                              ),
                              const SizedBox(height: 12),
                              OutlinedButton.icon(
                                onPressed: () => widget.controller.enterDemo(_demoRole),
                                icon: const Icon(Icons.play_arrow_rounded),
                                label: const Text('Masuk mode demo'),
                                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Mode demo memakai data contoh di perangkat dan tidak membuat transaksi di server.',
                                style: TextStyle(color: AppTheme.muted, fontSize: 11.5, height: 1.35),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ] else ...[
                      const SizedBox(height: 16),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Text(
                          'Akun baru perlu diaktifkan oleh Admin fakultas sebelum dapat digunakan untuk masuk.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: AppTheme.muted, fontSize: 12.5, height: 1.4),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );

  Future<void> _submit() async {
    if (_email.text.trim().isEmpty || _password.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Isi email dan kata sandi terlebih dahulu.')),
      );
      return;
    }
    await widget.controller.signIn(_email.text, _password.text);
  }
}
