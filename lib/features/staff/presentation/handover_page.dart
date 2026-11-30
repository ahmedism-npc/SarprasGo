import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../core/config/app_config.dart';
import '../../../core/models/loan.dart';
import '../../../core/theme/app_theme.dart';
import '../../loans/data/loan_repository.dart';

class HandoverPage extends StatefulWidget {
  const HandoverPage({
    super.key,
    required this.isDemo,
    required this.isActive,
    this.onHandoverCompleted,
  });

  final bool isDemo;
  final bool isActive;
  final void Function(String loanId, String nextStatus)? onHandoverCompleted;

  @override
  State<HandoverPage> createState() => _HandoverPageState();
}

class _HandoverPageState extends State<HandoverPage> {
  final _controller = MobileScannerController(detectionSpeed: DetectionSpeed.normal);
  final _repository = LoanRepository();
  final _picker = ImagePicker();
  bool _busy = false;
  bool _torchOn = false;
  String? _result;
  bool _resultError = false;
  String _action = 'PICKUP';
  String? _lastToken;
  DateTime? _lastScanAt;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant HandoverPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive != widget.isActive) {
      if (widget.isActive) {
        _controller.start();
      } else {
        _controller.stop();
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          const Text(
            'Serah-terima',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: AppTheme.ink),
          ),
          const SizedBox(height: 4),
          const Text(
            'Pindai QR melalui kamera atau pilih gambar QR dari galeri untuk memproses transaksi.',
            style: TextStyle(color: AppTheme.muted, fontSize: 13.5),
          ),
          const SizedBox(height: 14),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'PICKUP', label: Text('Pengambilan'), icon: Icon(Icons.call_received, size: 18)),
              ButtonSegment(value: 'RETURN', label: Text('Pengembalian'), icon: Icon(Icons.assignment_return, size: 18)),
            ],
            selected: {_action},
            onSelectionChanged: (selected) => setState(() {
              _action = selected.first;
              _result = null;
              _resultError = false;
              _lastToken = null;
              _lastScanAt = null;
            }),
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: SizedBox(
              height: 290,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  MobileScanner(controller: _controller, onDetect: _onDetect),
                  IgnorePointer(
                    child: CustomPaint(
                      painter: _ScannerBracketPainter(),
                    ),
                  ),
                  Positioned(
                    top: 12,
                    left: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xB30F1714),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        _action == 'PICKUP' ? 'Mode Pengambilan' : 'Mode Pengembalian',
                        style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: IconButton.filledTonal(
                      tooltip: 'Lampu kilat',
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xB30F1714),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: _toggleTorch,
                      icon: Icon(_torchOn ? Icons.flash_on_rounded : Icons.flash_off_rounded, size: 20),
                    ),
                  ),
                  if (_busy)
                    const ColoredBox(
                      color: Color(0x99000000),
                      child: Center(child: CircularProgressIndicator(color: Colors.white)),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  key: const Key('scan-gallery-button'),
                  onPressed: _busy ? null : _scanFromGallery,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.greenSoft,
                    foregroundColor: AppTheme.green,
                  ),
                  icon: const Icon(Icons.photo_library_outlined, size: 19),
                  label: const Text('Scan dari Galeri'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('manual-qr-button'),
                  onPressed: _busy ? null : _showManualTokenDialog,
                  icon: const Icon(Icons.keyboard_outlined, size: 19),
                  label: const Text('Input Manual'),
                ),
              ),
            ],
          ),
          if (widget.isDemo) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: const Key('simulate-scan-button'),
              onPressed: _busy ? null : () => _onToken('DEMO-QR-demo-loan-1'),
              icon: const Icon(Icons.play_circle_outline, size: 19),
              label: const Text('Simulasikan pemindaian'),
            ),
          ],
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: _resultError ? const Color(0xFFFEF2F2) : Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _resultError ? const Color(0xFFFECACA) : AppTheme.border),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  _resultError ? Icons.error_outline : Icons.verified_user_outlined,
                  color: _resultError ? const Color(0xFFB91C1C) : AppTheme.green,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _result ?? 'Pastikan identitas peminjam dan kondisi fisik barang sesuai sebelum mengonfirmasi.',
                    style: TextStyle(
                      height: 1.4,
                      fontSize: 13,
                      color: _resultError ? const Color(0xFF991B1B) : AppTheme.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );

  Future<void> _toggleTorch() async {
    try {
      await _controller.toggleTorch();
      if (mounted) setState(() => _torchOn = !_torchOn);
    } catch (_) {
      // Ignore if device has no torch or camera not initialized yet.
    }
  }

  Future<void> _scanFromGallery() async {
    setState(() {
      _busy = true;
      _result = null;
      _resultError = false;
    });
    try {
      final picked = await _picker.pickImage(source: ImageSource.gallery);
      if (picked == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      final capture = await _controller.analyzeImage(
        picked.path,
        formats: const [BarcodeFormat.qrCode],
      );
      final values = (capture?.barcodes ?? const <Barcode>[])
          .map((barcode) => barcode.rawValue)
          .whereType<String>()
          .where((value) => value.isNotEmpty);
      if (values.isEmpty) {
        if (mounted) {
          setState(() {
            _result = 'QR Code tidak ditemukan pada gambar yang dipilih. Pilih gambar QR yang jelas.';
            _resultError = true;
            _busy = false;
          });
        }
        return;
      }
      await _onToken(values.first);
    } catch (error) {
      if (mounted) {
        setState(() {
          _result = 'Gagal memindai gambar dari galeri: $error';
          _resultError = true;
          _busy = false;
        });
      }
    }
  }

  Future<void> _showManualTokenDialog() async {
    final controller = TextEditingController();
    final token = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Input kode QR transaksi', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Kode QR',
            hintText: 'Contoh: SPG-...',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('Verifikasi')),
        ],
      ),
    );
    if (token != null && token.isNotEmpty) {
      await _onToken(token);
    }
  }

  void _onDetect(BarcodeCapture capture) {
    if (_busy) return;
    final values = capture.barcodes.map((barcode) => barcode.rawValue).whereType<String>();
    final token = values.isEmpty ? null : values.first;
    if (token == null || token.isEmpty) return;
    final now = DateTime.now();
    if (_lastToken == token && _lastScanAt != null && now.difference(_lastScanAt!) < const Duration(seconds: 3)) {
      return;
    }
    _lastToken = token;
    _lastScanAt = now;
    _onToken(token);
  }

  Future<void> _onToken(String token) async {
    setState(() {
      _busy = true;
      _result = null;
      _resultError = false;
    });
    try {
      final verified = await _repository.verifyQr(token: token, action: _action);
      if (!verified.ok) {
        setState(() {
          _result = verified.message ?? 'QR tidak valid untuk tindakan ini.';
          _resultError = true;
        });
        return;
      }
      setState(() {
        _result = 'Transaksi terverifikasi: ${verified.borrowerName} · ${verified.purpose}';
        _resultError = false;
      });
      if (_action == 'PICKUP') {
        await _confirmPickup(token, verified);
      } else {
        await _confirmReturn(token, verified);
      }
    } catch (error) {
      setState(() {
        _result = 'Verifikasi gagal: $error';
        _resultError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmPickup(String token, QrVerificationResult verified) async {
    if (!mounted) return;
    final notesController = TextEditingController();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Konfirmasi pengambilan', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Peminjam: ${verified.borrowerName}', style: const TextStyle(fontWeight: FontWeight.w600)),
              Text('Kegiatan: ${verified.purpose}', style: const TextStyle(color: AppTheme.muted, fontSize: 13)),
              if (verified.roomName != null) Text('Ruang: ${verified.roomName}', style: const TextStyle(fontSize: 13)),
              if (verified.items.isNotEmpty) ...[
                const SizedBox(height: 10),
                for (final item in verified.items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text('• ${item.name} (${item.quantity} unit)', style: const TextStyle(fontSize: 13)),
                  ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: notesController,
                decoration: const InputDecoration(labelText: 'Catatan serah-terima (opsional)'),
                maxLines: 2,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Kembali')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Konfirmasi')),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    if (AppConfig.hasSupabaseConfig) {
      await _repository.confirmHandover(
        token: token,
        loanId: verified.loanId,
        action: 'PICKUP',
        notes: notesController.text,
      );
      widget.onHandoverCompleted?.call(verified.loanId, 'SEDANG_DIPINJAM');
      if (mounted) {
        setState(() {
          _result = 'Pengambilan tercatat di server. Status berubah menjadi Dipinjam.';
          _resultError = false;
        });
      }
    } else {
      widget.onHandoverCompleted?.call(verified.loanId, 'SEDANG_DIPINJAM');
      if (mounted) {
        setState(() {
          _result = 'Simulasi PICKUP selesai. Status demo diperbarui menjadi Dipinjam.';
          _resultError = false;
        });
      }
    }
  }

  Future<void> _confirmReturn(String token, QrVerificationResult verified) async {
    if (!mounted) return;
    final reports = <String, _ReturnCounts>{
      for (final item in verified.items)
        item.itemId: _ReturnCounts(
          total: item.pickedUpQuantity ?? item.quantity,
          returned: item.pickedUpQuantity ?? item.quantity,
        ),
    };
    final notesController = TextEditingController();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: const Text('Konfirmasi pengembalian', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Peminjam: ${verified.borrowerName}', style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                const Text('Catat jumlah barang kembali baik, rusak, atau hilang.', style: TextStyle(fontSize: 12, color: AppTheme.muted)),
                const SizedBox(height: 10),
                for (final item in verified.items) ...[
                  Text('${item.name} (${reports[item.itemId]!.total} unit)', style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  _ConditionCounterRow(
                    label: 'Baik',
                    value: reports[item.itemId]!.returned,
                    onDecrement: null,
                    onIncrement: null,
                  ),
                  _ConditionCounterRow(
                    label: 'Rusak',
                    value: reports[item.itemId]!.damaged,
                    onDecrement: reports[item.itemId]!.damaged > 0
                        ? () => setDialog(() {
                              reports[item.itemId]!.damaged -= 1;
                              reports[item.itemId]!.returned += 1;
                            })
                        : null,
                    onIncrement: reports[item.itemId]!.returned > 0
                        ? () => setDialog(() {
                              reports[item.itemId]!.damaged += 1;
                              reports[item.itemId]!.returned -= 1;
                            })
                        : null,
                  ),
                  _ConditionCounterRow(
                    label: 'Hilang',
                    value: reports[item.itemId]!.lost,
                    onDecrement: reports[item.itemId]!.lost > 0
                        ? () => setDialog(() {
                              reports[item.itemId]!.lost -= 1;
                              reports[item.itemId]!.returned += 1;
                            })
                        : null,
                    onIncrement: reports[item.itemId]!.returned > 0
                        ? () => setDialog(() {
                              reports[item.itemId]!.lost += 1;
                              reports[item.itemId]!.returned -= 1;
                            })
                        : null,
                  ),
                  const SizedBox(height: 8),
                ],
                TextField(
                  controller: notesController,
                  decoration: const InputDecoration(labelText: 'Catatan kondisi barang (opsional)'),
                  maxLines: 2,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Kembali')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Konfirmasi')),
          ],
        ),
      ),
    );
    if (confirm != true || !mounted) return;
    final payload = [
      for (final item in verified.items)
        {
          'item_id': item.itemId,
          'returned_qty': reports[item.itemId]!.returned,
          'damaged_qty': reports[item.itemId]!.damaged,
          'lost_qty': reports[item.itemId]!.lost,
        },
    ];
    if (AppConfig.hasSupabaseConfig) {
      await _repository.confirmHandover(
        token: token,
        loanId: verified.loanId,
        action: 'RETURN',
        itemReports: payload,
        notes: notesController.text,
      );
      widget.onHandoverCompleted?.call(verified.loanId, 'SELESAI');
      if (mounted) {
        setState(() {
          _result = 'Pengembalian dan kondisi barang tercatat di server. Status Selesai.';
          _resultError = false;
        });
      }
    } else {
      widget.onHandoverCompleted?.call(verified.loanId, 'SELESAI');
      if (mounted) {
        setState(() {
          _result = 'Simulasi RETURN selesai. Status demo diperbarui menjadi Selesai.';
          _resultError = false;
        });
      }
    }
  }
}

class _ScannerBracketPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const boxSize = 190.0;
    const corner = 26.0;
    const radius = 12.0;
    final left = (size.width - boxSize) / 2;
    final top = (size.height - boxSize) / 2;
    final rect = Rect.fromLTWH(left, top, boxSize, boxSize);

    final maskPath = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(radius)))
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(maskPath, Paint()..color = const Color(0x66000000));

    final paint = Paint()
      ..color = Colors.white
      ..strokeWidth = 3.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    // Top-left
    canvas.drawPath(
      Path()
        ..moveTo(rect.left, rect.top + corner)
        ..lineTo(rect.left, rect.top + radius)
        ..quadraticBezierTo(rect.left, rect.top, rect.left + radius, rect.top)
        ..lineTo(rect.left + corner, rect.top),
      paint,
    );
    // Top-right
    canvas.drawPath(
      Path()
        ..moveTo(rect.right - corner, rect.top)
        ..lineTo(rect.right - radius, rect.top)
        ..quadraticBezierTo(rect.right, rect.top, rect.right, rect.top + radius)
        ..lineTo(rect.right, rect.top + corner),
      paint,
    );
    // Bottom-left
    canvas.drawPath(
      Path()
        ..moveTo(rect.left, rect.bottom - corner)
        ..lineTo(rect.left, rect.bottom - radius)
        ..quadraticBezierTo(rect.left, rect.bottom, rect.left + radius, rect.bottom)
        ..lineTo(rect.left + corner, rect.bottom),
      paint,
    );
    // Bottom-right
    canvas.drawPath(
      Path()
        ..moveTo(rect.right - corner, rect.bottom)
        ..lineTo(rect.right - radius, rect.bottom)
        ..quadraticBezierTo(rect.right, rect.bottom, rect.right, rect.bottom - radius)
        ..lineTo(rect.right, rect.bottom - corner),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ReturnCounts {
  _ReturnCounts({required this.total, required this.returned});
  final int total;
  int returned;
  int damaged = 0;
  int lost = 0;
}

class _ConditionCounterRow extends StatelessWidget {
  const _ConditionCounterRow({
    required this.label,
    required this.value,
    required this.onDecrement,
    required this.onIncrement,
  });

  final String label;
  final int value;
  final VoidCallback? onDecrement;
  final VoidCallback? onIncrement;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 13)),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (onDecrement != null || onIncrement != null) ...[
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: onDecrement,
                  icon: const Icon(Icons.remove_circle_outline, size: 20),
                ),
                SizedBox(width: 24, child: Text('$value', textAlign: TextAlign.center)),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: onIncrement,
                  icon: const Icon(Icons.add_circle_outline, size: 20),
                ),
              ] else
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Text('$value unit', style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
            ],
          ),
        ],
      );
}
