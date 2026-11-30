import 'package:flutter/material.dart';

import '../../../core/models/app_user.dart';
import '../../../core/models/loan.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/wib_time.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../catalog/domain/catalog_item.dart';
import '../../loans/data/loan_repository.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.user,
    required this.isDemo,
    required this.onOpenCatalog,
    this.refreshTick = 0,
  });

  final AppUser user;
  final bool isDemo;
  final VoidCallback onOpenCatalog;
  final int refreshTick;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  Future<AdminSummary>? _adminSummary;
  Future<List<CatalogItem>>? _quickItems;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant HomePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTick != widget.refreshTick) {
      setState(_load);
    }
  }

  void _load() {
    if (widget.isDemo) return;
    if (widget.user.isAdmin) {
      _adminSummary = LoanRepository().adminSummary();
    } else {
      _quickItems = CatalogRepository().getItems();
    }
  }

  @override
  Widget build(BuildContext context) {
    final admin = widget.user.isAdmin;
    final firstName = widget.user.name.split(' ').first;
    final todayLabel = formatWib(DateTime.now().toUtc(), 'EEEE, d MMMM yyyy');

    return RefreshIndicator(
      onRefresh: () async => setState(_load),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          Text(
            todayLabel,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppTheme.muted),
          ),
          const SizedBox(height: 4),
          Text(
            admin ? 'Ringkasan operasional' : 'Halo, $firstName',
            style: const TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              color: AppTheme.ink,
            ),
          ),
          const SizedBox(height: 16),
          if (admin)
            _AdminSummarySection(
              isDemo: widget.isDemo,
              summaryFuture: _adminSummary,
              onOpenQueue: widget.onOpenCatalog,
              onRetry: () => setState(_load),
            )
          else
            _BorrowerHeroCard(onTap: widget.onOpenCatalog),
          const SizedBox(height: 22),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  admin ? 'Perlu ditinjau' : 'Fasilitas tersedia',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: -0.2, color: AppTheme.ink),
                ),
              ),
              TextButton(
                onPressed: widget.onOpenCatalog,
                child: Text(admin ? 'Lihat antrean' : 'Semua katalog'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (admin) ...[
            if (widget.isDemo)
              _AdminQueuePreview(
                title: 'Seminar Himpunan Mahasiswa',
                subtitle: 'Aula Microteaching · besok, 09.00–12.00',
                onTap: widget.onOpenCatalog,
              )
            else
              FutureBuilder<AdminSummary>(
                future: _adminSummary,
                builder: (context, snapshot) {
                  if (!snapshot.hasData) return const LinearProgressIndicator();
                  final items = snapshot.data!.recentPending;
                  if (items.isEmpty) {
                    return const Card(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Row(
                          children: [
                            Icon(Icons.check_circle_outline, color: AppTheme.green, size: 20),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text('Semua pengajuan sudah ditinjau.', style: TextStyle(color: AppTheme.muted, fontSize: 13.5)),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  return Column(
                    children: [
                      for (final loan in items) ...[
                        _AdminQueuePreview(
                          title: loan.purpose,
                          subtitle: '${loan.roomName ?? 'Barang'} · ${formatWib(loan.startTime, 'd MMM, HH:mm')} WIB',
                          onTap: widget.onOpenCatalog,
                        ),
                        const SizedBox(height: 8),
                      ],
                    ],
                  );
                },
              ),
          ] else if (widget.isDemo) ...[
            _QuickItemCard(
              icon: Icons.videocam_rounded,
              title: 'Proyektor Epson',
              detail: 'Audio Visual',
              badge: '4 unit',
              onTap: widget.onOpenCatalog,
            ),
            const SizedBox(height: 8),
            _QuickItemCard(
              icon: Icons.meeting_room_rounded,
              title: 'Aula Microteaching',
              detail: 'Gedung A · Lantai 2',
              badge: 'Ruang',
              onTap: widget.onOpenCatalog,
            ),
          ] else
            FutureBuilder<List<CatalogItem>>(
              future: _quickItems,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return TextButton(onPressed: () => setState(_load), child: const Text('Gagal memuat sarana. Coba lagi.'));
                }
                if (!snapshot.hasData) return const LinearProgressIndicator();
                final top = snapshot.data!.take(3).toList();
                return Column(
                  children: [
                    for (final item in top) ...[
                      _QuickItemCard(
                        icon: Icons.inventory_2_rounded,
                        title: item.name,
                        detail: item.category,
                        badge: '${item.available} unit',
                        onTap: widget.onOpenCatalog,
                      ),
                      const SizedBox(height: 8),
                    ],
                  ],
                );
              },
            ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.border),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline, color: AppTheme.green, size: 19),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Ajukan peminjaman lebih awal agar Admin dapat memeriksa stok barang dan jadwal ruang.',
                    style: TextStyle(fontSize: 12.5, height: 1.4, color: AppTheme.muted),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BorrowerHeroCard extends StatelessWidget {
  const _BorrowerHeroCard({required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppTheme.green,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Pinjam barang dan ruang fakultas',
              style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: -0.3),
            ),
            const SizedBox(height: 6),
            const Text(
              'Cek ketersediaan langsung, pantau persetujuan Admin, dan ambil fasilitas dengan QR transaksi.',
              style: TextStyle(color: Color(0xFFD9EDE5), fontSize: 13, height: 1.4),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: onTap,
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: AppTheme.greenDark,
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
              ),
              child: const Text('Cari fasilitas'),
            ),
          ],
        ),
      );
}

class _AdminSummarySection extends StatelessWidget {
  const _AdminSummarySection({
    required this.isDemo,
    required this.summaryFuture,
    required this.onOpenQueue,
    required this.onRetry,
  });

  final bool isDemo;
  final Future<AdminSummary>? summaryFuture;
  final VoidCallback onOpenQueue;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          if (isDemo)
            const Row(
              children: [
                Expanded(child: _MetricCard(value: '3', label: 'Menunggu', dotColor: Color(0xFFD97706))),
                SizedBox(width: 10),
                Expanded(child: _MetricCard(value: '12', label: 'Dipinjam', dotColor: AppTheme.green)),
                SizedBox(width: 10),
                Expanded(child: _MetricCard(value: '2', label: 'Terlambat', dotColor: Color(0xFFDC2626))),
              ],
            )
          else
            FutureBuilder<AdminSummary>(
              future: summaryFuture,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          const Expanded(child: Text('Ringkasan operasional gagal dimuat.', style: TextStyle(color: AppTheme.muted))),
                          TextButton(onPressed: onRetry, child: const Text('Coba lagi')),
                        ],
                      ),
                    ),
                  );
                }
                if (!snapshot.hasData) return const LinearProgressIndicator();
                final data = snapshot.data!;
                return Row(
                  children: [
                    Expanded(child: _MetricCard(value: '${data.pendingCount}', label: 'Menunggu', dotColor: const Color(0xFFD97706))),
                    const SizedBox(width: 10),
                    Expanded(child: _MetricCard(value: '${data.activeCount}', label: 'Dipinjam', dotColor: AppTheme.green)),
                    const SizedBox(width: 10),
                    Expanded(child: _MetricCard(value: '${data.overdueCount}', label: 'Terlambat', dotColor: const Color(0xFFDC2626))),
                  ],
                );
              },
            ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: onOpenQueue,
              icon: const Icon(Icons.fact_check_outlined, size: 19),
              label: const Text('Tinjau pengajuan'),
            ),
          ),
        ],
      );
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.value, required this.label, required this.dotColor});
  final String value;
  final String label;
  final Color dotColor;
  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: AppTheme.muted),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                value,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 24,
                  letterSpacing: -0.5,
                  color: AppTheme.ink,
                ),
              ),
            ],
          ),
        ),
      );
}

class _AdminQueuePreview extends StatelessWidget {
  const _AdminQueuePreview({required this.title, required this.subtitle, required this.onTap});
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.pending_actions_rounded, color: Color(0xFFB45309), size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
                      const SizedBox(height: 2),
                      Text(subtitle, style: const TextStyle(color: AppTheme.muted, fontSize: 12)),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: AppTheme.muted, size: 20),
              ],
            ),
          ),
        ),
      );
}

class _QuickItemCard extends StatelessWidget {
  const _QuickItemCard({
    required this.icon,
    required this.title,
    required this.detail,
    required this.badge,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String detail;
  final String badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppTheme.greenSoft,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(icon, color: AppTheme.green, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
                      const SizedBox(height: 2),
                      Text(detail, style: const TextStyle(fontSize: 12.5, color: AppTheme.muted)),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceSubtle,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Text(badge, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppTheme.green)),
                ),
              ],
            ),
          ),
        ),
      );
}
