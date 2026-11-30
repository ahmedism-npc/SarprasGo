import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/config/app_config.dart';
import '../../../core/theme/app_theme.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../catalog/domain/catalog_item.dart';

class ManagementPage extends StatefulWidget {
  const ManagementPage({super.key, this.refreshTick = 0});
  final int refreshTick;
  @override
  State<ManagementPage> createState() => _ManagementPageState();
}

class _ManagementPageState extends State<ManagementPage> {
  final _repository = CatalogRepository();
  late List<CatalogItem> _demoItems;
  late Future<List<CatalogItem>> _items;
  late Future<List<CatalogItem>> _rooms;

  @override
  void initState() {
    super.initState();
    _demoItems = [...CatalogRepository.demoItems];
    _reload();
  }

  @override
  void didUpdateWidget(covariant ManagementPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTick != widget.refreshTick) {
      setState(_reload);
    }
  }

  void _reload() {
    _items = AppConfig.hasSupabaseConfig ? _repository.getItems() : Future.value(_demoItems);
    _rooms = _repository.getRooms();
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: () async => setState(_reload),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          children: [
            const Text(
              'Inventaris',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: AppTheme.ink),
            ),
            const SizedBox(height: 4),
            const Text(
              'Pantau ketersediaan aset dan sesuaikan jumlah stok barang secara teraudit.',
              style: TextStyle(color: AppTheme.muted, fontSize: 13.5),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.border),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.history_edu_outlined, color: AppTheme.green, size: 19),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      AppConfig.hasSupabaseConfig
                          ? 'Setiap penyesuaian stok barang dicatat otomatis pada log audit database.'
                          : 'Mode demo memakai data contoh. Penyesuaian stok hanya disimpan sementara di perangkat.',
                      style: const TextStyle(height: 1.4, fontSize: 12.5, color: AppTheme.muted),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            const Text('Barang', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: AppTheme.ink)),
            const SizedBox(height: 8),
            FutureBuilder<List<CatalogItem>>(
              future: _items,
              builder: (context, snapshot) => _InventoryList(
                snapshot: snapshot,
                onRetry: () => setState(_reload),
                onAdjustStock: _showAdjustStockDialog,
              ),
            ),
            const SizedBox(height: 18),
            const Text('Ruang', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: AppTheme.ink)),
            const SizedBox(height: 8),
            FutureBuilder<List<CatalogItem>>(
              future: _rooms,
              builder: (context, snapshot) => _InventoryList(
                snapshot: snapshot,
                onRetry: () => setState(_reload),
              ),
            ),
          ],
        ),
      );

  Future<void> _showAdjustStockDialog(CatalogItem item) async {
    int delta = 1;
    final reasonController = TextEditingController();
    final adjustmentId = const Uuid().v4();
    String? dialogError;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) {
          final currentTotal = item.totalQuantity ?? item.available;
          final previewTotal = currentTotal + delta;
          return AlertDialog(
            title: Text('Sesuaikan stok · ${item.name}', style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceSubtle,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Saat ini: $currentTotal unit', style: const TextStyle(fontSize: 13, color: AppTheme.muted)),
                        Text('Baru: $previewTotal unit', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.green)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton.outlined(
                        onPressed: previewTotal > 0 ? () => setDialog(() => delta = delta == 1 ? -1 : delta - 1) : null,
                        icon: const Icon(Icons.remove, size: 19),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        child: Text(
                          delta > 0 ? '+$delta' : '$delta',
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                        ),
                      ),
                      IconButton.outlined(
                        onPressed: () => setDialog(() => delta = delta == -1 ? 1 : delta + 1),
                        icon: const Icon(Icons.add, size: 19),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    key: const Key('stock-reason-input'),
                    controller: reasonController,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Alasan penyesuaian wajib',
                      hintText: 'Contoh: pengadaan unit baru atau perbaikan',
                    ),
                  ),
                  if (dialogError != null) ...[
                    const SizedBox(height: 8),
                    Text(dialogError!, style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 12)),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
              FilledButton(
                onPressed: () {
                  if (reasonController.text.trim().isEmpty) {
                    setDialog(() => dialogError = 'Alasan penyesuaian wajib diisi.');
                    return;
                  }
                  if (delta == 0) {
                    setDialog(() => dialogError = 'Perubahan stok tidak boleh nol.');
                    return;
                  }
                  Navigator.pop(context, true);
                },
                child: const Text('Simpan'),
              ),
            ],
          );
        },
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      if (AppConfig.hasSupabaseConfig) {
        final newTotal = await _repository.adjustItemStock(
          itemId: item.id,
          delta: delta,
          reason: reasonController.text.trim(),
          adjustmentId: adjustmentId,
        );
        if (!mounted) return;
        setState(_reload);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Stok ${item.name} diperbarui menjadi $newTotal unit.')),
        );
      } else {
        setState(() {
          _demoItems = [
            for (final current in _demoItems)
              if (current.id == item.id)
                current.copyWith(
                  available: (current.available + delta).clamp(0, 999),
                  totalQuantity: ((current.totalQuantity ?? current.available) + delta).clamp(0, 999),
                )
              else
                current,
          ];
          _reload();
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Simulasi penyesuaian stok ${item.name} disimpan.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Penyesuaian stok gagal: $error')));
      }
    }
  }
}

class _InventoryList extends StatelessWidget {
  const _InventoryList({required this.snapshot, required this.onRetry, this.onAdjustStock});
  final AsyncSnapshot<List<CatalogItem>> snapshot;
  final VoidCallback onRetry;
  final ValueChanged<CatalogItem>? onAdjustStock;

  @override
  Widget build(BuildContext context) {
    if (snapshot.hasError) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextButton(onPressed: onRetry, child: const Text('Gagal memuat. Coba lagi.')),
          Text('${snapshot.error}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: AppTheme.muted)),
        ],
      );
    }
    if (!snapshot.hasData) return const LinearProgressIndicator();
    if (snapshot.data!.isEmpty) return const Text('Belum ada data.', style: TextStyle(color: AppTheme.muted));
    return Column(
      children: [
        for (final item in snapshot.data!)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: item.isRoom ? const Color(0xFFEFF6FF) : AppTheme.greenSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        item.isRoom ? Icons.meeting_room_outlined : Icons.inventory_2_outlined,
                        color: item.isRoom ? const Color(0xFF1D4ED8) : AppTheme.green,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(item.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                          const SizedBox(height: 2),
                          Text(item.category, style: const TextStyle(color: AppTheme.muted, fontSize: 12)),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppTheme.greenSoft,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        item.isRoom ? 'Aktif' : '${item.totalQuantity ?? item.available} unit',
                        style: const TextStyle(color: AppTheme.green, fontWeight: FontWeight.w700, fontSize: 12),
                      ),
                    ),
                    if (!item.isRoom && onAdjustStock != null) ...[
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: 'Sesuaikan stok',
                        onPressed: () => onAdjustStock!(item),
                        icon: const Icon(Icons.tune_rounded, size: 20, color: AppTheme.muted),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
