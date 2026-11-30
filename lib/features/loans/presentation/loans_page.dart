import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/config/app_config.dart';
import '../../../core/models/loan.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/wib_time.dart';
import '../data/loan_repository.dart';

class LoansPage extends StatefulWidget {
  const LoansPage({
    super.key,
    required this.isAdmin,
    required this.loans,
    required this.onRefresh,
    this.isStaff = false,
    this.onChanged,
    this.refreshTick = 0,
  });

  final bool isAdmin;
  final bool isStaff;
  final List<Loan> loans;
  final Future<void> Function() onRefresh;
  final ValueChanged<Loan>? onChanged;
  final int refreshTick;

  @override
  State<LoansPage> createState() => _LoansPageState();
}

class _LoansPageState extends State<LoansPage> {
  late Future<List<Loan>> _future;
  int _adminFilter = 0;
  String _borrowerFilter = 'ALL';

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void didUpdateWidget(covariant LoansPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.loans != widget.loans || oldWidget.refreshTick != widget.refreshTick) {
      _future = _load();
    }
  }

  Future<List<Loan>> _load() async {
    if (!AppConfig.hasSupabaseConfig) {
      if (widget.isStaff) {
        return widget.loans
            .where((loan) => loan.status == 'DISETUJUI' || loan.status == 'SEDANG_DIPINJAM' || loan.status == 'TERLAMBAT')
            .toList();
      }
      return widget.loans;
    }
    final repository = LoanRepository();
    if (widget.isStaff) return repository.handoverQueue();
    if (widget.isAdmin) {
      return _adminFilter == 0 ? repository.pendingLoans() : repository.allAdminLoans();
    }
    return repository.myLoans();
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: () async {
          await widget.onRefresh();
          if (mounted) setState(() => _future = _load());
        },
        child: FutureBuilder<List<Loan>>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.hasError) return _error(snapshot.error.toString());
            if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
            final allLoans = snapshot.data!;
            final loans = (!widget.isAdmin && !widget.isStaff && _borrowerFilter != 'ALL')
                ? allLoans.where((loan) => loan.status == _borrowerFilter).toList()
                : allLoans;
            final title = widget.isStaff
                ? 'Antrean serah-terima'
                : (widget.isAdmin ? 'Antrean pengajuan' : 'Peminjaman saya');
            final subtitle = widget.isStaff
                ? 'Transaksi disetujui dan sedang dipinjam yang siap diproses petugas.'
                : (widget.isAdmin
                    ? 'Tinjau permintaan dan tentukan jumlah unit yang disetujui.'
                    : 'Pantau status permintaan, jadwal, dan QR transaksi Anda.');
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
              children: [
                Text(
                  title,
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: AppTheme.ink),
                ),
                const SizedBox(height: 4),
                Text(subtitle, style: const TextStyle(color: AppTheme.muted, fontSize: 13.5)),
                if (widget.isAdmin) ...[
                  const SizedBox(height: 12),
                  SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(value: 0, label: Text('Menunggu'), icon: Icon(Icons.hourglass_top, size: 17)),
                      ButtonSegment(value: 1, label: Text('Semua'), icon: Icon(Icons.list_alt, size: 17)),
                    ],
                    selected: {_adminFilter},
                    onSelectionChanged: (selection) => setState(() {
                      _adminFilter = selection.first;
                      _future = _load();
                    }),
                  ),
                ] else if (!widget.isStaff) ...[
                  const SizedBox(height: 12),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final entry in const [
                          ('ALL', 'Semua'),
                          ('MENUNGGU_PERSETUJUAN', 'Menunggu'),
                          ('DISETUJUI', 'Disetujui'),
                          ('SEDANG_DIPINJAM', 'Dipinjam'),
                          ('SELESAI', 'Selesai'),
                        ]) ...[
                          ChoiceChip(
                            label: Text(entry.$2),
                            selected: _borrowerFilter == entry.$1,
                            selectedColor: AppTheme.greenSoft,
                            labelStyle: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: _borrowerFilter == entry.$1 ? AppTheme.green : AppTheme.muted,
                            ),
                            side: BorderSide(
                              color: _borrowerFilter == entry.$1 ? AppTheme.green : AppTheme.border,
                            ),
                            backgroundColor: Colors.white,
                            showCheckmark: false,
                            onSelected: (_) => setState(() => _borrowerFilter = entry.$1),
                          ),
                          const SizedBox(width: 8),
                        ],
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                if (loans.isEmpty)
                  const _EmptyLoans()
                else
                  for (final loan in loans)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _LoanCard(
                        loan: loan,
                        isAdmin: widget.isAdmin,
                        isStaff: widget.isStaff,
                        onApprove: _approve,
                        onReject: _reject,
                        onCancel: _cancel,
                        onShowQr: _showQr,
                      ),
                    ),
              ],
            );
          },
        ),
      );

  Widget _error(String error) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_outlined, size: 38, color: AppTheme.muted),
              const SizedBox(height: 10),
              const Text('Data peminjaman tidak dapat dimuat.', style: TextStyle(fontWeight: FontWeight.w600)),
              TextButton(onPressed: () => setState(() => _future = _load()), child: const Text('Coba lagi')),
              Text(error, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: AppTheme.muted)),
            ],
          ),
        ),
      );

  Future<void> _approve(Loan loan) async {
    final quantities = await _editApproval(loan);
    if (quantities == null || !mounted) return;
    if (loan.roomId == null && quantities.values.every((quantity) => quantity == 0)) {
      _toast('Setujui minimal satu unit barang atau satu ruang.');
      return;
    }
    try {
      if (!AppConfig.hasSupabaseConfig) {
        widget.onChanged?.call(loan.copyWith(status: 'DISETUJUI'));
      } else {
        await LoanRepository().approve(loan, approvedQuantities: quantities);
        await widget.onRefresh();
      }
      if (mounted) {
        _toast('Pengajuan disetujui.');
        setState(() => _future = _load());
      }
    } catch (error) {
      _toast('Persetujuan gagal: $error');
    }
  }

  Future<Map<String, int>?> _editApproval(Loan loan) async {
    final quantities = {for (var index = 0; index < loan.items.length; index++) loan.items[index].itemId: loan.items[index].quantity};
    if (!AppConfig.hasSupabaseConfig) return quantities;
    return showDialog<Map<String, int>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: const Text('Jumlah yang disetujui', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final item in loan.items)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(item.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                  subtitle: Text('Diminta ${item.requestedQuantity ?? item.quantity} unit', style: const TextStyle(fontSize: 12)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        onPressed: (quantities[item.itemId] ?? 0) > 0
                            ? () => setDialog(() => quantities[item.itemId] = quantities[item.itemId]! - 1)
                            : null,
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
                      Text('${quantities[item.itemId] ?? 0}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      IconButton(
                        onPressed: (quantities[item.itemId] ?? 0) < (item.requestedQuantity ?? item.quantity)
                            ? () => setDialog(() => quantities[item.itemId] = (quantities[item.itemId] ?? 0) + 1)
                            : null,
                        icon: const Icon(Icons.add_circle_outline),
                      ),
                    ],
                  ),
                ),
              if (loan.items.isEmpty) const Text('Peminjaman ruang saja. Lanjutkan persetujuan?'),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Kembali')),
            FilledButton(onPressed: () => Navigator.pop(context, quantities), child: const Text('Setujui')),
          ],
        ),
      ),
    );
  }

  Future<void> _reject(Loan loan) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (context) {
        final controller = TextEditingController();
        return AlertDialog(
          title: const Text('Tolak pengajuan', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          content: TextField(
            key: const Key('reject-reason-input'),
            controller: controller,
            autofocus: true,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Alasan penolakan wajib'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('Tolak')),
          ],
        );
      },
    );
    if (reason == null || reason.isEmpty) return _toast('Alasan penolakan wajib diisi.');
    try {
      if (!AppConfig.hasSupabaseConfig) {
        widget.onChanged?.call(loan.copyWith(status: 'DITOLAK', rejectionReason: reason));
      } else {
        await LoanRepository().reject(loan, reason: reason);
        await widget.onRefresh();
      }
      if (mounted) {
        _toast('Pengajuan ditolak.');
        setState(() => _future = _load());
      }
    } catch (error) {
      _toast('Penolakan gagal: $error');
    }
  }

  Future<void> _cancel(Loan loan) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Batalkan pengajuan', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        content: const Text('Pengajuan yang dibatalkan tidak dapat diaktifkan kembali. Lanjutkan?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Kembali')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Batalkan')),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    try {
      if (!AppConfig.hasSupabaseConfig) {
        widget.onChanged?.call(loan.copyWith(status: 'DIBATALKAN'));
      } else {
        await LoanRepository().cancelLoan(loan.id);
        await widget.onRefresh();
      }
      if (mounted) {
        _toast('Pengajuan dibatalkan.');
        setState(() => _future = _load());
      }
    } catch (error) {
      _toast('Pembatalan gagal: $error');
    }
  }

  Future<void> _showQr(Loan loan) async {
    try {
      final value = await LoanRepository().getMyQr(loan.id);
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (context) => _QrPassSheet(loan: loan, qrValue: value),
      );
    } catch (error) {
      _toast('QR belum dapat diambil: $error');
    }
  }

  void _toast(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

class _QrPassSheet extends StatefulWidget {
  const _QrPassSheet({required this.loan, required this.qrValue});
  final Loan loan;
  final String qrValue;

  @override
  State<_QrPassSheet> createState() => _QrPassSheetState();
}

class _QrPassSheetState extends State<_QrPassSheet> {
  final _boundaryKey = GlobalKey();
  bool _saving = false;

  Future<void> _saveToGallery() async {
    setState(() => _saving = true);
    try {
      final renderObject = _boundaryKey.currentContext?.findRenderObject();
      if (renderObject is! RenderRepaintBoundary) {
        throw StateError('Kartu QR belum siap dirender.');
      }
      final image = await renderObject.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        throw StateError('Gagal membuat file gambar PNG.');
      }
      final bytes = byteData.buffer.asUint8List();
      final shortId = widget.loan.id.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
      final suffix = shortId.length > 8 ? shortId.substring(0, 8) : shortId;
      await Gal.putImageBytes(bytes, album: 'SarprasGo', name: 'SarprasGo_QR_$suffix');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('QR Code tersimpan di galeri (album SarprasGo).')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal menyimpan ke galeri: $error')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _copyToken() async {
    await Clipboard.setData(ClipboardData(text: widget.qrValue));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Kode QR disalin ke clipboard.')),
    );
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(color: AppTheme.border, borderRadius: BorderRadius.circular(4)),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'QR peminjaman',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.3),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              RepaintBoundary(
                key: _boundaryKey,
                child: Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'SARPRASGO · KARTU TRANSAKSI',
                        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 1, color: AppTheme.green),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        widget.loan.purpose,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: AppTheme.ink),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${formatWib(widget.loan.startTime, 'EEE, d MMM yyyy · HH:mm')} WIB',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 12, color: AppTheme.muted),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: SizedBox.square(
                          dimension: 200,
                          child: QrImageView(
                            data: widget.qrValue,
                            size: 200,
                            backgroundColor: Colors.white,
                            eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Colors.black),
                            dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Colors.black),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceSubtle,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: SelectableText(
                          widget.qrValue,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.4,
                            color: AppTheme.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Tunjukkan QR ini ke Petugas Sarpras, atau simpan ke galeri untuk dipindai saat pengambilan maupun pengembalian.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: AppTheme.muted, height: 1.4),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('copy-qr-button'),
                      onPressed: _copyToken,
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      label: const Text('Salin kode'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      key: const Key('download-qr-button'),
                      onPressed: _saving ? null : _saveToGallery,
                      icon: _saving
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.download_rounded, size: 19),
                      label: Text(_saving ? 'Menyimpan...' : 'Simpan ke Galeri'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
}

class _LoanCard extends StatelessWidget {
  const _LoanCard({
    required this.loan,
    required this.isAdmin,
    required this.isStaff,
    required this.onApprove,
    required this.onReject,
    required this.onCancel,
    required this.onShowQr,
  });

  final Loan loan;
  final bool isAdmin;
  final bool isStaff;
  final ValueChanged<Loan> onApprove;
  final ValueChanged<Loan> onReject;
  final ValueChanged<Loan> onCancel;
  final ValueChanged<Loan> onShowQr;

  bool get _canShowBorrowerQr =>
      !isAdmin &&
      (!isStaff || !AppConfig.hasSupabaseConfig) &&
      (loan.status == 'DISETUJUI' || loan.status == 'SEDANG_DIPINJAM' || loan.status == 'TERLAMBAT');

  @override
  Widget build(BuildContext context) {
    final tone = _statusTone(loan.status);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    loan.purpose,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: AppTheme.ink),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(color: tone.$2, borderRadius: BorderRadius.circular(8)),
                  child: Text(
                    _statusLabel(loan.status),
                    style: TextStyle(color: tone.$1, fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: AppTheme.surfaceSubtle,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _DetailLine(
                    icon: Icons.event_outlined,
                    text: '${formatWib(loan.startTime, 'EEE, d MMM · HH:mm')} – ${formatWib(loan.endTime, 'HH:mm')} WIB',
                    first: true,
                  ),
                  if (loan.roomName != null) _DetailLine(icon: Icons.meeting_room_outlined, text: loan.roomName!),
                  for (final item in loan.items)
                    _DetailLine(icon: Icons.inventory_2_outlined, text: '${item.name} · ${item.quantity} unit'),
                  if (loan.borrowerName != null) _DetailLine(icon: Icons.person_outline, text: loan.borrowerName!),
                  if (loan.isOrganization && (loan.organizationName?.isNotEmpty ?? false))
                    _DetailLine(icon: Icons.groups_outlined, text: 'Organisasi: ${loan.organizationName}'),
                  if (loan.rejectionReason?.isNotEmpty ?? false)
                    _DetailLine(icon: Icons.info_outline, text: 'Alasan ditolak: ${loan.rejectionReason}'),
                ],
              ),
            ),
            if (isAdmin && loan.status == 'MENUNGGU_PERSETUJUAN') ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: OutlinedButton(onPressed: () => onReject(loan), child: const Text('Tolak'))),
                  const SizedBox(width: 9),
                  Expanded(child: FilledButton(onPressed: () => onApprove(loan), child: const Text('Tinjau & setujui'))),
                ],
              ),
            ],
            if (!isAdmin && !isStaff && loan.status == 'MENUNGGU_PERSETUJUAN') ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => onCancel(loan),
                  icon: const Icon(Icons.close_rounded, size: 17),
                  label: const Text('Batalkan pengajuan'),
                ),
              ),
            ],
            if (_canShowBorrowerQr) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  onPressed: () => onShowQr(loan),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.greenSoft,
                    foregroundColor: AppTheme.green,
                  ),
                  icon: const Icon(Icons.qr_code_2, size: 19),
                  label: const Text('Tampilkan QR'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({required this.icon, required this.text, this.first = false});
  final IconData icon;
  final String text;
  final bool first;
  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(top: first ? 0 : 6),
        child: Row(
          children: [
            Icon(icon, size: 15, color: AppTheme.muted),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 12.5, color: AppTheme.ink))),
          ],
        ),
      );
}

class _EmptyLoans extends StatelessWidget {
  const _EmptyLoans();
  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.all(32),
        child: Column(
          children: [
            Icon(Icons.receipt_long_outlined, size: 42, color: AppTheme.muted),
            SizedBox(height: 10),
            Text('Belum ada peminjaman untuk ditampilkan.', style: TextStyle(color: AppTheme.muted)),
          ],
        ),
      );
}

(Color, Color) _statusTone(String status) => switch (status) {
      'DISETUJUI' => (AppTheme.green, AppTheme.greenSoft),
      'SEDANG_DIPINJAM' => (const Color(0xFF1D4ED8), const Color(0xFFDBEAFE)),
      'TERLAMBAT' => (const Color(0xFFB91C1C), const Color(0xFFFEE2E2)),
      'SELESAI' => (const Color(0xFF374151), const Color(0xFFE5E7EB)),
      'DITOLAK' || 'DIBATALKAN' || 'KEDALUWARSA' => (const Color(0xFF6B7280), const Color(0xFFF3F4F6)),
      _ => (const Color(0xFFB45309), const Color(0xFFFEF3C7)),
    };

String _statusLabel(String status) => switch (status) {
      'MENUNGGU_PERSETUJUAN' => 'Menunggu',
      'DISETUJUI' => 'Disetujui',
      'SEDANG_DIPINJAM' => 'Dipinjam',
      'TERLAMBAT' => 'Terlambat',
      'SELESAI' => 'Selesai',
      'KEDALUWARSA' => 'Kedaluwarsa',
      'DITOLAK' => 'Ditolak',
      'DITUTUP_ADMIN' => 'Ditutup Admin',
      'DIBATALKAN' => 'Dibatalkan',
      _ => status,
    };
