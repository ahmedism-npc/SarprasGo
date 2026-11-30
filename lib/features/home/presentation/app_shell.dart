import 'package:flutter/material.dart';

import '../../../core/models/app_user.dart';
import '../../../core/models/loan.dart';
import '../../../core/theme/app_theme.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../catalog/presentation/catalog_page.dart';
import '../../loans/data/loan_repository.dart';
import '../../loans/presentation/loans_page.dart';
import '../../staff/presentation/handover_page.dart';
import 'home_page.dart';
import 'management_page.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.controller});
  final AuthController controller;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;
  int _refreshTick = 0;
  late List<Loan> _demoLoans;

  AppUser get user => widget.controller.user!;
  bool get isDemo => user.id.startsWith('demo-');

  @override
  void initState() {
    super.initState();
    _demoLoans = [...LoanRepository.demoLoans];
  }

  List<_TabSpec> get _tabs => switch (user.role) {
        AppRole.peminjam => const [
            _TabSpec('Beranda', Icons.home_outlined, Icons.home_rounded),
            _TabSpec('Katalog', Icons.grid_view_outlined, Icons.grid_view_rounded),
            _TabSpec('Peminjaman', Icons.receipt_long_outlined, Icons.receipt_long_rounded),
            _TabSpec('Akun', Icons.person_outline, Icons.person_rounded),
          ],
        AppRole.admin => const [
            _TabSpec('Ringkasan', Icons.dashboard_outlined, Icons.dashboard_rounded),
            _TabSpec('Persetujuan', Icons.fact_check_outlined, Icons.fact_check_rounded),
            _TabSpec('Inventaris', Icons.inventory_2_outlined, Icons.inventory_2_rounded),
            _TabSpec('Akun', Icons.person_outline, Icons.person_rounded),
          ],
        AppRole.petugasSarpras => const [
            _TabSpec('Serah-terima', Icons.qr_code_scanner_outlined, Icons.qr_code_scanner_rounded),
            _TabSpec('Antrean', Icons.list_alt_outlined, Icons.list_alt_rounded),
            _TabSpec('Akun', Icons.person_outline, Icons.person_rounded),
          ],
      };

  @override
  Widget build(BuildContext context) {
    final tabs = _tabs;
    if (_index >= tabs.length) _index = 0;
    final pages = _buildPages();
    final hasAlert = _demoLoans.any((loan) => loan.status == 'MENUNGGU_PERSETUJUAN' || loan.status == 'DISETUJUI');
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: AppTheme.green,
                borderRadius: BorderRadius.circular(9),
              ),
              child: const Icon(Icons.inventory_2_rounded, color: Colors.white, size: 17),
            ),
            const SizedBox(width: 10),
            const Flexible(
              child: Text(
                'SarprasGo',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18, letterSpacing: -0.4),
              ),
            ),
            const SizedBox(width: 8),
            _RolePill(label: isDemo ? 'DEMO' : _shortRoleLabel(user.role), isDemo: isDemo),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Notifikasi',
            onPressed: _showNotifications,
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(Icons.notifications_none_rounded, size: 23),
                if (hasAlert)
                  Positioned(
                    right: 1,
                    top: 1,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: AppTheme.green,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 1.3),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 4),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1),
        ),
      ),
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppTheme.border)),
        ),
        child: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: (index) => setState(() {
            _index = index;
            if (!isDemo) _refreshTick++;
          }),
          destinations: [
            for (final tab in tabs)
              NavigationDestination(
                icon: Icon(tab.icon),
                selectedIcon: Icon(tab.selectedIcon),
                label: tab.label,
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildPages() {
    if (user.isBorrower) {
      return [
        HomePage(user: user, isDemo: isDemo, refreshTick: _refreshTick, onOpenCatalog: () => setState(() => _index = 1)),
        CatalogPage(onLoanCreated: _onLoanCreated, refreshTick: _refreshTick),
        LoansPage(isAdmin: false, loans: _demoLoans, refreshTick: _refreshTick, onRefresh: _refreshLoans, onChanged: _onLoanChanged),
        AccountPage(user: user, controller: widget.controller, demo: isDemo),
      ];
    }
    if (user.isAdmin) {
      return [
        HomePage(user: user, isDemo: isDemo, refreshTick: _refreshTick, onOpenCatalog: () => setState(() => _index = 1)),
        LoansPage(isAdmin: true, loans: _demoLoans, refreshTick: _refreshTick, onRefresh: _refreshLoans, onChanged: _onLoanChanged),
        ManagementPage(refreshTick: _refreshTick),
        AccountPage(user: user, controller: widget.controller, demo: isDemo),
      ];
    }
    return [
      HandoverPage(isDemo: isDemo, isActive: _index == 0, onHandoverCompleted: _onHandoverCompleted),
      LoansPage(isAdmin: false, isStaff: true, loans: _demoLoans, refreshTick: _refreshTick, onRefresh: _refreshLoans),
      AccountPage(user: user, controller: widget.controller, demo: isDemo),
    ];
  }

  void _onLoanCreated(Loan createdLoan) {
    if (isDemo) {
      setState(() {
        _demoLoans = [createdLoan, ..._demoLoans];
      });
    } else {
      setState(() => _refreshTick++);
      _refreshLoans();
    }
    _message('Pengajuan dibuat. Admin akan meninjau permintaan Anda.');
    setState(() => _index = user.isAdmin ? 1 : 2);
  }

  void _onLoanChanged(Loan loan) {
    setState(() {
      _demoLoans = [for (final current in _demoLoans) if (current.id == loan.id) loan else current];
      if (!isDemo) _refreshTick++;
    });
  }

  void _onHandoverCompleted(String loanId, String nextStatus) {
    setState(() {
      _demoLoans = [
        for (final current in _demoLoans)
          if (current.id == loanId) current.copyWith(status: nextStatus) else current,
      ];
      if (!isDemo) _refreshTick++;
    });
  }

  Future<void> _refreshLoans() async {
    if (!isDemo) {
      try {
        final repository = LoanRepository();
        final rows = user.isAdmin
            ? await repository.pendingLoans()
            : (user.isOfficer ? await repository.handoverQueue() : await repository.myLoans());
        if (mounted) {
          setState(() {
            _demoLoans = rows;
            _refreshTick++;
          });
        }
      } catch (error) {
        _message('Data belum dapat dimuat: $error');
      }
    } else {
      setState(() {});
    }
  }

  void _showNotifications() {
    final activeItems = _demoLoans.where((loan) => loan.status == 'DISETUJUI' || loan.status == 'MENUNGGU_PERSETUJUAN').toList();
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(color: AppTheme.border, borderRadius: BorderRadius.circular(4)),
                ),
              ),
              const SizedBox(height: 16),
              const Text('Aktivitas terbaru', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              if (activeItems.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('Belum ada pembaruan peminjaman baru.', style: TextStyle(color: AppTheme.muted)),
                )
              else
                for (final loan in activeItems.take(4))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: AppTheme.greenSoft,
                      child: Icon(
                        loan.status == 'DISETUJUI' ? Icons.check_circle_outline : Icons.schedule,
                        color: AppTheme.green,
                        size: 20,
                      ),
                    ),
                    title: Text(loan.purpose, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                    subtitle: Text(
                      loan.status == 'DISETUJUI' ? 'Disetujui · Siap untuk pengambilan' : 'Menunggu persetujuan Admin',
                      style: const TextStyle(fontSize: 12.5, color: AppTheme.muted),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }

  void _message(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
}

class AccountPage extends StatelessWidget {
  const AccountPage({super.key, required this.user, required this.controller, required this.demo});
  final AppUser user;
  final AuthController controller;
  final bool demo;

  String get _initials {
    final parts = user.name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'U';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          const Text('Akun saya', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.4)),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 26,
                    backgroundColor: AppTheme.green,
                    child: Text(
                      _initials,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(user.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                        const SizedBox(height: 2),
                        Text(user.email, style: const TextStyle(color: AppTheme.muted, fontSize: 13)),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            _InfoTag(label: _roleLabel(user.role), primary: true),
                            _InfoTag(label: _userTypeLabel(user.userType), primary: false),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Column(
              children: [
                _SettingsRow(
                  icon: Icons.help_outline,
                  title: 'Pusat bantuan',
                  onTap: () => _showInfoDialog(
                    context,
                    'Pusat bantuan',
                    'Hubungi admin sarana dan prasarana Fakultas Sains dan Teknologi untuk aktivasi akun, perubahan jadwal mendesak, atau kendala serah-terima.',
                  ),
                ),
                const Divider(indent: 52),
                _SettingsRow(
                  icon: Icons.verified_user_outlined,
                  title: 'Privasi dan keamanan',
                  onTap: () => _showInfoDialog(
                    context,
                    'Privasi dan keamanan',
                    'Hak akses dibatasi berdasarkan peran RBAC dan ditegakkan oleh Row Level Security di PostgreSQL. Token QR transaksi hanya dapat diakses pemilik transaksi.',
                  ),
                ),
                const Divider(indent: 52),
                _SettingsRow(
                  icon: Icons.info_outline,
                  title: 'Tentang SarprasGo · v1.0',
                  onTap: () => _showInfoDialog(
                    context,
                    'Tentang SarprasGo',
                    'SarprasGo v1.0.0+1 merupakan aplikasi peminjaman sarana dan prasarana fakultas berbasis Flutter dan QR Code dengan backend terpusat Supabase PostgreSQL.',
                  ),
                ),
              ],
            ),
          ),
          if (demo) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: const Text(
                'Sesi pratinjau aktif. Data dan aksi pada mode demo hanya simulasi lokal.',
                style: TextStyle(color: Color(0xFF92400E), fontSize: 12.5),
              ),
            ),
          ],
          const SizedBox(height: 18),
          OutlinedButton.icon(
            onPressed: controller.signOut,
            icon: const Icon(Icons.logout, size: 19, color: Color(0xFFB91C1C)),
            label: const Text('Keluar dari akun', style: TextStyle(color: Color(0xFFB91C1C))),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              side: const BorderSide(color: Color(0xFFFECACA)),
            ),
          ),
        ],
      );

  void _showInfoDialog(BuildContext context, String title, String content) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        content: Text(content, style: const TextStyle(height: 1.45, color: AppTheme.muted)),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup'))],
      ),
    );
  }
}

String _roleLabel(AppRole role) => switch (role) {
      AppRole.peminjam => 'Peminjam',
      AppRole.admin => 'Admin',
      AppRole.petugasSarpras => 'Petugas Sarpras',
    };

String _shortRoleLabel(AppRole role) => switch (role) {
      AppRole.peminjam => 'Peminjam',
      AppRole.admin => 'Admin',
      AppRole.petugasSarpras => 'Petugas',
    };

String _userTypeLabel(UserType type) => switch (type) {
      UserType.mahasiswa => 'Mahasiswa',
      UserType.dosen => 'Dosen',
      UserType.staf => 'Staf',
    };

class _InfoTag extends StatelessWidget {
  const _InfoTag({required this.label, required this.primary});
  final String label;
  final bool primary;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: primary ? AppTheme.greenSoft : AppTheme.surfaceSubtle,
          borderRadius: BorderRadius.circular(8),
          border: primary ? null : Border.all(color: AppTheme.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: primary ? AppTheme.green : AppTheme.muted,
          ),
        ),
      );
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({required this.icon, required this.title, required this.onTap});
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => ListTile(
        onTap: onTap,
        leading: Icon(icon, color: AppTheme.green, size: 21),
        title: Text(title, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500)),
        trailing: const Icon(Icons.chevron_right, color: AppTheme.muted, size: 20),
      );
}

class _RolePill extends StatelessWidget {
  const _RolePill({required this.label, required this.isDemo});
  final String label;
  final bool isDemo;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: isDemo ? const Color(0xFFFEF3C7) : AppTheme.greenSoft,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            color: isDemo ? const Color(0xFF92400E) : AppTheme.green,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
}

class _TabSpec {
  const _TabSpec(this.label, this.icon, this.selectedIcon);
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}
