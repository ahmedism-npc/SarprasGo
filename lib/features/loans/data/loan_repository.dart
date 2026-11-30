import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../core/config/app_config.dart';
import '../../../core/models/loan.dart';

class LoanRepository {
  bool get isConfigured => AppConfig.hasSupabaseConfig;

  Future<List<Loan>> myLoans() async {
    if (!isConfigured) return demoLoans;
    final rows = await Supabase.instance.client
        .from('loans')
        .select(
          'id,purpose,room_id,start_time,end_time,status,rejection_reason,is_organization,organization_name,created_at,rooms(name),loan_items(item_id,requested_qty,approved_qty,picked_up_qty,returned_qty,damaged_qty,lost_qty,items(name))',
        )
        .order('created_at', ascending: false);
    return rows.map((row) => Loan.fromRow(row)).toList();
  }

  Future<List<Loan>> pendingLoans() async {
    if (!isConfigured) {
      return demoLoans
          .where((loan) => loan.status == 'MENUNGGU_PERSETUJUAN')
          .toList();
    }
    final rows = await Supabase.instance.client
        .from('loans')
        .select(
          'id,borrower_id,purpose,room_id,start_time,end_time,status,rejection_reason,is_organization,organization_name,created_at,rooms(name),users!loans_borrower_id_fkey(name),loan_items(item_id,requested_qty,approved_qty,picked_up_qty,items(name))',
        )
        .eq('status', 'MENUNGGU_PERSETUJUAN')
        .gt('end_time', DateTime.now().toUtc().toIso8601String())
        .order('created_at');
    return rows.map((row) => Loan.fromRow(row)).toList();
  }

  Future<List<Loan>> allAdminLoans() async {
    if (!isConfigured) return demoLoans;
    final rows = await Supabase.instance.client
        .from('loans')
        .select(
          'id,borrower_id,purpose,room_id,start_time,end_time,status,rejection_reason,is_organization,organization_name,created_at,rooms(name),users!loans_borrower_id_fkey(name),loan_items(item_id,requested_qty,approved_qty,picked_up_qty,returned_qty,damaged_qty,lost_qty,items(name))',
        )
        .order('created_at', ascending: false);
    return rows.map((row) => Loan.fromRow(row)).toList();
  }

  Future<List<Loan>> handoverQueue() async {
    if (!isConfigured) {
      return demoLoans
          .where((loan) => loan.status == 'DISETUJUI' || loan.status == 'SEDANG_DIPINJAM' || loan.status == 'TERLAMBAT')
          .toList();
    }
    final result = await Supabase.instance.client.rpc('get_handover_queue');
    final rows = result is List ? result : (result is Map && result['data'] is List ? result['data'] as List : const []);
    return rows.whereType<Map<String, dynamic>>().map(Loan.fromRow).toList();
  }

  Future<AdminSummary> adminSummary() async {
    if (!isConfigured) {
      return AdminSummary(
        pendingCount: demoLoans.where((loan) => loan.status == 'MENUNGGU_PERSETUJUAN').length,
        activeCount: demoLoans.where((loan) => loan.status == 'SEDANG_DIPINJAM').length,
        overdueCount: demoLoans.where((loan) => loan.status == 'TERLAMBAT').length,
        recentPending: demoLoans.where((loan) => loan.status == 'MENUNGGU_PERSETUJUAN').toList(),
      );
    }
    final result = await Supabase.instance.client.rpc('get_admin_summary');
    if (result is Map<String, dynamic>) {
      return AdminSummary.fromRow(result);
    }
    if (result is Map) {
      return AdminSummary.fromRow(Map<String, dynamic>.from(result));
    }
    throw const FormatException('Respons ringkasan Admin tidak valid.');
  }

  Future<String> getMyQr(String loanId) async {
    if (!isConfigured) return 'DEMO-QR-$loanId';
    final result = await Supabase.instance.client.rpc(
      'get_my_loan_qr',
      params: {'p_loan_id': loanId},
    );
    if (result is String) return result;
    if (result is Map && result['ok'] == false) {
      throw StateError((result['message'] ?? 'QR tidak tersedia.').toString());
    }
    if (result is Map && result['qr_token'] is String) {
      return result['qr_token'] as String;
    }
    if (result is Map && result['data'] is Map && result['data']['qr_token'] is String) {
      return result['data']['qr_token'] as String;
    }
    throw const FormatException('Respons QR dari server tidak sesuai kontrak.');
  }

  Future<QrVerificationResult> verifyQr({
    required String token,
    required String action,
  }) async {
    if (!isConfigured) {
      final matching = demoLoans.where((loan) => 'DEMO-QR-${loan.id}' == token);
      final loan = matching.isEmpty ? demoLoans.first : matching.first;
      return QrVerificationResult(
        ok: true,
        loanId: loan.id,
        purpose: loan.purpose,
        borrowerName: loan.borrowerName ?? 'Nadia Putri',
        roomName: loan.roomName,
        effectiveStatus: loan.status,
        items: loan.items,
      );
    }
    final result = await Supabase.instance.client.rpc(
      'verify_qr_transaction',
      params: {'p_qr_token': token, 'p_action': action},
    );
    if (result is Map) {
      return QrVerificationResult.fromRow(Map<String, dynamic>.from(result));
    }
    return const QrVerificationResult(ok: false, message: 'Respons verifikasi QR tidak valid.');
  }

  Future<void> confirmHandover({
    required String token,
    required String loanId,
    required String action,
    List<Map<String, dynamic>> itemReports = const [],
    String? notes,
  }) async {
    if (!isConfigured) return;
    final prefs = await SharedPreferences.getInstance();
    final keyName = 'idempotency:handover:$action:$loanId';
    final key = prefs.getString(keyName) ?? const Uuid().v4();
    await prefs.setString(keyName, key);
    final response = await Supabase.instance.client.rpc(
      'confirm_handover',
      params: {
        'p_qr_token': token,
        'p_action': action,
        'p_idempotency_key': key,
        'p_item_reports': itemReports,
        'p_notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
      },
    );
    await _throwIfRejected(response, prefs: prefs, keyName: keyName);
    await prefs.remove(keyName);
  }

  Future<void> approve(Loan loan, {required Map<String, int> approvedQuantities}) async {
    if (!isConfigured) return;
    final prefs = await SharedPreferences.getInstance();
    final keyName = 'idempotency:approve_loan:${loan.id}';
    final key = prefs.getString(keyName) ?? const Uuid().v4();
    await prefs.setString(keyName, key);
    final response = await Supabase.instance.client.rpc('approve_loan_atomic', params: {
      'p_loan_id': loan.id,
      'p_approved_items': loan.items
          .where((item) => item.itemId.isNotEmpty)
          .map((item) => {'item_id': item.itemId, 'approved_qty': approvedQuantities[item.itemId] ?? 0})
          .toList(),
      'p_idempotency_key': key,
    });
    await _throwIfRejected(response, prefs: prefs, keyName: keyName);
    await prefs.remove(keyName);
  }

  Future<void> reject(Loan loan, {required String reason}) async {
    if (!isConfigured) return;
    final prefs = await SharedPreferences.getInstance();
    final keyName = 'idempotency:reject_loan:${loan.id}';
    final key = prefs.getString(keyName) ?? const Uuid().v4();
    await prefs.setString(keyName, key);
    final response = await Supabase.instance.client.rpc('reject_loan', params: {
      'p_loan_id': loan.id,
      'p_reason': reason.trim(),
      'p_idempotency_key': key,
    });
    await _throwIfRejected(response, prefs: prefs, keyName: keyName);
    await prefs.remove(keyName);
  }

  Future<void> cancelLoan(String loanId) async {
    if (!isConfigured) return;
    final response = await Supabase.instance.client.rpc(
      'cancel_my_loan',
      params: {'p_loan_id': loanId},
    );
    if (response is Map && response['ok'] == false) {
      throw StateError((response['message'] ?? response['code'] ?? 'Pembatalan gagal').toString());
    }
  }

  Future<void> createDraft({
    required String purpose,
    required DateTime start,
    required DateTime end,
    required String? roomId,
    required List<Map<String, dynamic>> items,
    required String draftId,
    required bool isOrganization,
    required String? organizationName,
  }) async {
    if (!isConfigured) return;
    final payload = {
      'purpose': purpose,
      'start_time': start.toUtc().toIso8601String(),
      'end_time': end.toUtc().toIso8601String(),
      'room_id': roomId,
      'items': items,
      'is_organization': isOrganization,
      'organization_name': organizationName,
    };
    final prefs = await SharedPreferences.getInstance();
    final fingerprint = jsonEncode(payload).hashCode;
    final keyName = 'idempotency:create_loan:$draftId:$fingerprint';
    final idempotencyKey = prefs.getString(keyName) ?? const Uuid().v4();
    await prefs.setString(keyName, idempotencyKey);
    final response = await Supabase.instance.client.rpc(
      'create_loan',
      params: {
        'p_idempotency_key': idempotencyKey,
        'p_loan': payload,
      },
    );
    await _throwIfRejected(response, prefs: prefs, keyName: keyName);
    await prefs.remove(keyName);
  }

  Future<void> _throwIfRejected(dynamic response, {required SharedPreferences prefs, required String keyName}) async {
    if (response is Map && response['ok'] == false) {
      if (response['code'] != 'IDEMPOTENCY_PAYLOAD_MISMATCH') {
        await prefs.remove(keyName);
      }
      throw StateError((response['message'] ?? response['code'] ?? 'Permintaan ditolak server').toString());
    }
  }

  static final demoLoans = [
    Loan(
      id: 'demo-loan-1',
      purpose: 'Seminar Himpunan Mahasiswa',
      borrowerName: 'Nadia Putri',
      startTime: DateTime.now().add(const Duration(days: 2)),
      endTime: DateTime.now().add(const Duration(days: 2, hours: 3)),
      status: 'DISETUJUI',
      roomId: 'room-aula',
      roomName: 'Aula Microteaching',
      items: const [
        LoanItem(itemId: 'item-projector', name: 'Proyektor Epson', quantity: 1, requestedQuantity: 1, pickedUpQuantity: 1),
        LoanItem(itemId: 'item-speaker', name: 'Speaker Aktif', quantity: 2, requestedQuantity: 2, pickedUpQuantity: 2),
      ],
    ),
    Loan(
      id: 'demo-loan-2',
      purpose: 'Presentasi tugas akhir',
      borrowerName: 'Nadia Putri',
      startTime: DateTime.now().add(const Duration(days: 4)),
      endTime: DateTime.now().add(const Duration(days: 4, hours: 2)),
      status: 'MENUNGGU_PERSETUJUAN',
      roomId: 'room-class',
      roomName: 'Ruang Kelas 204',
      items: const [
        LoanItem(itemId: 'item-projector', name: 'Proyektor Epson', quantity: 1, requestedQuantity: 1),
      ],
    ),
  ];
}
