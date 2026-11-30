import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../../core/config/app_config.dart';
import '../../../core/models/loan.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/wib_time.dart';
import '../../loans/data/loan_repository.dart';
import '../data/catalog_repository.dart';
import '../domain/catalog_item.dart';

class CatalogPage extends StatefulWidget {
  const CatalogPage({super.key, required this.onLoanCreated, this.refreshTick = 0});
  final ValueChanged<Loan> onLoanCreated;
  final int refreshTick;

  @override
  State<CatalogPage> createState() => _CatalogPageState();
}

class _CatalogPageState extends State<CatalogPage> {
  final _repository = CatalogRepository();
  final _search = TextEditingController();
  late Future<List<CatalogItem>> _items;
  late Future<List<CatalogItem>> _rooms;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void didUpdateWidget(covariant CatalogPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTick != widget.refreshTick) {
      setState(_reload);
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _reload() {
    _items = _repository.getItems();
    _rooms = _repository.getRooms();
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: () async => setState(_reload),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          children: [
            const Text(
              'Katalog fasilitas',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: AppTheme.ink),
            ),
            const SizedBox(height: 4),
            const Text('Pilih peralatan atau ruang yang dibutuhkan untuk kegiatan.', style: TextStyle(color: AppTheme.muted, fontSize: 13.5)),
            const SizedBox(height: 16),
            TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search, size: 20),
                hintText: 'Cari nama barang atau ruang',
                suffixIcon: _search.text.isNotEmpty
                    ? IconButton(
                        onPressed: () {
                          _search.clear();
                          setState(() {});
                        },
                        icon: const Icon(Icons.close, size: 18),
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 12),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('Barang'), icon: Icon(Icons.inventory_2_outlined, size: 18)),
                ButtonSegment(value: 1, label: Text('Ruang'), icon: Icon(Icons.meeting_room_outlined, size: 18)),
              ],
              selected: {_tab},
              onSelectionChanged: (selection) => setState(() => _tab = selection.first),
            ),
            const SizedBox(height: 14),
            FutureBuilder<List<CatalogItem>>(
              future: _tab == 0 ? _items : _rooms,
              builder: (context, snapshot) {
                if (snapshot.hasError) return _LoadError(onRetry: () => setState(_reload), message: snapshot.error.toString());
                if (!snapshot.hasData) return const Padding(padding: EdgeInsets.all(36), child: Center(child: CircularProgressIndicator()));
                final entries = snapshot.data!
                    .where((item) => item.name.toLowerCase().contains(_search.text.toLowerCase()))
                    .toList();
                if (entries.isEmpty) return const _EmptyCatalog();
                return Column(children: [
                  for (final item in entries) ...[
                    _CatalogCard(item: item, onTap: () => _showLoanForm(item)),
                    const SizedBox(height: 10),
                  ],
                ]);
              },
            ),
          ],
        ),
      );

  Future<void> _showLoanForm(CatalogItem firstItem) async {
    late final List<List<CatalogItem>> catalogs;
    try {
      catalogs = await Future.wait([_repository.getItems(), _repository.getRooms()]);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Jadwal/ketersediaan tidak dapat dimuat: $error')),
        );
      }
      return;
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      builder: (context) => _LoanDraftSheet(
        firstItem: firstItem,
        items: catalogs[0],
        rooms: catalogs[1],
        repository: _repository,
        onSubmit: widget.onLoanCreated,
      ),
    );
  }
}

class _LoanDraftSheet extends StatefulWidget {
  const _LoanDraftSheet({
    required this.firstItem,
    required this.items,
    required this.rooms,
    required this.repository,
    required this.onSubmit,
  });

  final CatalogItem firstItem;
  final List<CatalogItem> items;
  final List<CatalogItem> rooms;
  final CatalogRepository repository;
  final ValueChanged<Loan> onSubmit;

  @override
  State<_LoanDraftSheet> createState() => _LoanDraftSheetState();
}

class _LoanDraftSheetState extends State<_LoanDraftSheet> {
  static const _draftStorageKey = 'loan_draft:active';

  final _purpose = TextEditingController();
  final _organization = TextEditingController();
  final _loanRepository = LoanRepository();
  String _draftId = const Uuid().v4();
  late DateTime _date;
  late DateTime _start;
  late DateTime _end;
  final Map<String, int> _quantities = {};
  bool _organizationLoan = false;
  bool _submitting = false;
  String? _error;

  String? _roomId;
  String get _dateLabel => DateFormat('EEEE, d MMMM yyyy', 'id_ID').format(_date);

  @override
  void initState() {
    super.initState();
    final tomorrow = wibNow.add(const Duration(days: 1));
    _date = DateTime.utc(tomorrow.year, tomorrow.month, tomorrow.day);
    _start = DateTime.utc(_date.year, _date.month, _date.day, 9);
    _end = DateTime.utc(_date.year, _date.month, _date.day, 11);
    if (widget.firstItem.isRoom) {
      _roomId = widget.firstItem.id;
    } else {
      _quantities[widget.firstItem.id] = 1;
    }
    _purpose.addListener(_persistDraft);
    _organization.addListener(_persistDraft);
    _restoreDraft();
  }

  Future<void> _restoreDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_draftStorageKey);
      if (raw == null || raw.isEmpty) {
        await _persistDraft();
        return;
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final savedDraftId = decoded['draft_id']?.toString();
      if (savedDraftId != null && savedDraftId.isNotEmpty) {
        _draftId = savedDraftId;
      }
      if (!mounted) return;
      final savedPurpose = decoded['purpose']?.toString();
      if (savedPurpose != null && savedPurpose.isNotEmpty && _purpose.text.isEmpty) {
        _purpose.text = savedPurpose;
      }
      final savedOrg = decoded['organization_name']?.toString();
      if (savedOrg != null && savedOrg.isNotEmpty && _organization.text.isEmpty) {
        _organization.text = savedOrg;
      }
      if (decoded['is_organization'] is bool) {
        setState(() => _organizationLoan = decoded['is_organization'] as bool);
      }
    } catch (_) {
      // Ignore malformed local draft cache.
    }
  }

  Future<void> _persistDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _draftStorageKey,
        jsonEncode({
          'draft_id': _draftId,
          'purpose': _purpose.text,
          'is_organization': _organizationLoan,
          'organization_name': _organization.text,
          'room_id': _roomId,
          'quantities': _quantities,
        }),
      );
    } catch (_) {
      // Ignore storage failures in test or restricted environments.
    }
  }

  Future<void> _clearPersistedDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_draftStorageKey);
    } catch (_) {
      // Ignore cleanup failures.
    }
  }

  @override
  void dispose() {
    _purpose.removeListener(_persistDraft);
    _organization.removeListener(_persistDraft);
    _purpose.dispose();
    _organization.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 14, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
        child: SingleChildScrollView(
          child: Column(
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
              const Text(
                'Ajukan peminjaman',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: AppTheme.ink),
              ),
              const SizedBox(height: 3),
              Text(widget.firstItem.name, style: const TextStyle(color: AppTheme.muted, fontSize: 13.5)),
              const SizedBox(height: 18),
              TextField(
                key: const Key('loan-purpose-input'),
                controller: _purpose,
                maxLength: 140,
                decoration: const InputDecoration(
                  labelText: 'Keperluan kegiatan',
                  hintText: 'Contoh: Seminar Himpunan Mahasiswa',
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Jadwal penggunaan',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.ink),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.calendar_month_outlined, size: 19),
                label: Text(_dateLabel, overflow: TextOverflow.ellipsis, maxLines: 1),
                style: OutlinedButton.styleFrom(alignment: Alignment.centerLeft, padding: const EdgeInsets.all(14)),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: _TimeButton(label: 'Mulai', date: _start, onTap: () => _pickTime(true))),
                  const SizedBox(width: 10),
                  Expanded(child: _TimeButton(label: 'Selesai', date: _end, onTap: () => _pickTime(false))),
                ],
              ),
              const SizedBox(height: 18),
              const Text(
                'Barang yang dipinjam',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.ink),
              ),
              const SizedBox(height: 8),
              for (final item in widget.items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _QuantitySelector(
                    item: item,
                    quantity: _quantities[item.id] ?? 0,
                    onChanged: (value) {
                      setState(() => _quantities[item.id] = value);
                      _persistDraft();
                    },
                  ),
                ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String?>(
                initialValue: _roomId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Ruang (opsional)',
                  prefixIcon: Icon(Icons.meeting_room_outlined, size: 20),
                ),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('Tanpa peminjaman ruang', overflow: TextOverflow.ellipsis)),
                  for (final room in widget.rooms)
                    DropdownMenuItem<String?>(value: room.id, child: Text(room.name, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (value) {
                  setState(() => _roomId = value);
                  _persistDraft();
                },
              ),
              const SizedBox(height: 6),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _organizationLoan,
                onChanged: (value) {
                  setState(() => _organizationLoan = value ?? false);
                  _persistDraft();
                },
                title: const Text('Atas nama organisasi', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                controlAffinity: ListTileControlAffinity.leading,
              ),
              if (_organizationLoan) ...[
                TextField(
                  controller: _organization,
                  decoration: const InputDecoration(labelText: 'Nama organisasi'),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Surat pengantar dapat dilampirkan setelah fitur unggah Storage dikonfigurasi.',
                  style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFFECACA)),
                  ),
                  child: Text(_error!, style: const TextStyle(color: Color(0xFF991B1B), fontSize: 12.5)),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('submit-loan-button'),
                onPressed: _submitting ? null : _submit,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                child: _submitting
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('Kirim pengajuan'),
              ),
            ],
          ),
        ),
      );

  Future<void> _pickDate() async {
    final today = DateTime.utc(wibNow.year, wibNow.month, wibNow.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: _date.isBefore(today) ? today : _date,
      firstDate: today,
      lastDate: today.add(const Duration(days: 180)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _date = DateTime.utc(picked.year, picked.month, picked.day);
      _start = DateTime.utc(picked.year, picked.month, picked.day, _start.hour, _start.minute);
      _end = DateTime.utc(picked.year, picked.month, picked.day, _end.hour, _end.minute);
    });
  }

  Future<void> _pickTime(bool start) async {
    final current = start ? _start : _end;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(current));
    if (time == null || !mounted) return;
    setState(() {
      final value = DateTime.utc(_date.year, _date.month, _date.day, time.hour, time.minute);
      if (start) {
        _start = value;
        if (!_end.isAfter(_start)) _end = _start.add(const Duration(hours: 1));
      } else {
        _end = value;
      }
    });
  }

  Future<void> _submit() async {
    if (_purpose.text.trim().isEmpty) return setState(() => _error = 'Keperluan kegiatan wajib diisi.');
    if (_organizationLoan && _organization.text.trim().isEmpty) return setState(() => _error = 'Nama organisasi wajib diisi.');
    if (!_end.isAfter(_start) || !_start.isAfter(wibNow)) {
      return setState(() => _error = 'Pastikan jadwal berakhir setelah waktu mulai dan dimulai di masa depan.');
    }
    if (_roomId == null && (_quantities.values.every((quantity) => quantity <= 0))) {
      return setState(() => _error = 'Pilih minimal satu barang atau satu ruang.');
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final startUtc = wibWallTimeToUtc(_start);
      final endUtc = wibWallTimeToUtc(_end);
      if (AppConfig.hasSupabaseConfig) {
        final currentItems = await widget.repository.getItems(startTime: startUtc, endTime: endUtc);
        for (final entry in _quantities.entries.where((entry) => entry.value > 0)) {
          final matches = currentItems.where((candidate) => candidate.id == entry.key);
          final item = matches.isEmpty ? null : matches.first;
          if (item == null || item.available < entry.value) {
            throw StateError('Ketersediaan barang berubah. Muat ulang katalog dan sesuaikan jumlah.');
          }
        }
        if (_roomId != null) {
          final currentRooms = await widget.repository.getRooms(startTime: startUtc, endTime: endUtc);
          if (currentRooms.every((room) => room.id != _roomId || room.available < 1)) {
            throw StateError('Ruang tidak tersedia pada waktu pilihan. Pilih jadwal lain.');
          }
        }
      }
      final selectedItems = _quantities.entries
          .where((entry) => entry.value > 0)
          .map((entry) => {'item_id': entry.key, 'requested_qty': entry.value})
          .toList();
      await _loanRepository.createDraft(
        purpose: _purpose.text.trim(),
        start: startUtc,
        end: endUtc,
        roomId: _roomId,
        items: selectedItems,
        draftId: _draftId,
        isOrganization: _organizationLoan,
        organizationName: _organizationLoan ? _organization.text.trim() : null,
      );
      await _clearPersistedDraft();
      final roomMatch = widget.rooms.where((room) => room.id == _roomId);
      final createdLoan = Loan(
        id: 'demo-${DateTime.now().microsecondsSinceEpoch}',
        purpose: _purpose.text.trim(),
        borrowerName: 'Nadia Putri',
        startTime: startUtc,
        endTime: endUtc,
        status: 'MENUNGGU_PERSETUJUAN',
        roomId: _roomId,
        roomName: roomMatch.isEmpty ? null : roomMatch.first.name,
        isOrganization: _organizationLoan,
        organizationName: _organizationLoan ? _organization.text.trim() : null,
        items: [
          for (final entry in _quantities.entries.where((e) => e.value > 0))
            LoanItem(
              itemId: entry.key,
              name: widget.items.firstWhere((item) => item.id == entry.key).name,
              quantity: entry.value,
              requestedQuantity: entry.value,
            ),
        ],
      );
      if (!mounted) return;
      Navigator.pop(context);
      widget.onSubmit(createdLoan);
    } catch (error) {
      setState(() => _error = 'Pengajuan belum terkirim. Coba lagi dengan draft ini. ($error)');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }
}

class _TimeButton extends StatelessWidget {
  const _TimeButton({required this.label, required this.date, required this.onTap});
  final String label;
  final DateTime date;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13)),
        child: Row(
          children: [
            const Icon(Icons.schedule, size: 17, color: AppTheme.muted),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '$label · ${DateFormat('HH:mm').format(date)} WIB',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13),
              ),
            ),
          ],
        ),
      );
}

class _QuantitySelector extends StatelessWidget {
  const _QuantitySelector({required this.item, required this.quantity, required this.onChanged});
  final CatalogItem item;
  final int quantity;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: quantity > 0 ? AppTheme.greenSoft.withValues(alpha: 0.45) : AppTheme.surfaceSubtle,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: quantity > 0 ? AppTheme.green.withValues(alpha: 0.35) : AppTheme.border),
        ),
        child: ListTile(
          dense: true,
          contentPadding: const EdgeInsets.only(left: 12, right: 6),
          title: Text(item.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
          subtitle: Text('${item.available} tersedia', style: const TextStyle(fontSize: 12, color: AppTheme.muted)),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: quantity > 0 ? () => onChanged(quantity - 1) : null,
                icon: const Icon(Icons.remove_circle_outline, size: 20),
              ),
              SizedBox(
                width: 24,
                child: Text('$quantity', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: quantity < item.available ? () => onChanged(quantity + 1) : null,
                icon: const Icon(Icons.add_circle_outline, size: 20),
              ),
            ],
          ),
        ),
      );
}

class _CatalogCard extends StatelessWidget {
  const _CatalogCard({required this.item, required this.onTap});
  final CatalogItem item;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final available = item.available > 0;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: available ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: item.isRoom ? const Color(0xFFEFF6FF) : AppTheme.greenSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(_icon(item.icon), color: item.isRoom ? const Color(0xFF1D4ED8) : AppTheme.green, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: AppTheme.ink)),
                    const SizedBox(height: 2),
                    Text(item.category, style: const TextStyle(color: AppTheme.muted, fontSize: 12.5)),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: available ? AppTheme.greenSoft : const Color(0xFFF3F4F6),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        item.isRoom
                            ? (available ? 'Tersedia untuk dipesan' : 'Sedang dipakai')
                            : (available ? '${item.available} unit tersedia' : 'Stok habis'),
                        style: TextStyle(
                          color: available ? AppTheme.green : AppTheme.muted,
                          fontWeight: FontWeight.w600,
                          fontSize: 11.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: available ? AppTheme.muted : AppTheme.border, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

IconData _icon(String name) => switch (name) {
      'videocam' => Icons.videocam_rounded,
      'speaker' => Icons.speaker_rounded,
      'mic' => Icons.mic_rounded,
      'cable' => Icons.cable_rounded,
      'meeting_room' => Icons.meeting_room_rounded,
      'computer' => Icons.computer_rounded,
      _ => Icons.inventory_2_rounded,
    };

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry, required this.message});
  final VoidCallback onRetry;
  final String message;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            const Icon(Icons.cloud_off_outlined, size: 38, color: AppTheme.muted),
            const SizedBox(height: 8),
            const Text('Katalog belum dapat dimuat.', style: TextStyle(fontWeight: FontWeight.w600)),
            TextButton(onPressed: onRetry, child: const Text('Coba lagi')),
            Text(message, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: AppTheme.muted)),
          ],
        ),
      );
}

class _EmptyCatalog extends StatelessWidget {
  const _EmptyCatalog();
  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.all(28),
        child: Column(
          children: [
            Icon(Icons.search_off, size: 38, color: AppTheme.muted),
            SizedBox(height: 8),
            Text('Tidak ada fasilitas yang cocok.', style: TextStyle(color: AppTheme.muted)),
          ],
        ),
      );
}
