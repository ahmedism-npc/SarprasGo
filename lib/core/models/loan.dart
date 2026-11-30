class Loan {
  const Loan({
    required this.id,
    required this.purpose,
    required this.startTime,
    required this.endTime,
    required this.status,
    this.borrowerName,
    this.roomName,
    this.roomId,
    this.rejectionReason,
    this.isOrganization = false,
    this.organizationName,
    this.items = const [],
  });

  final String id;
  final String purpose;
  final DateTime startTime;
  final DateTime endTime;
  final String status;
  final String? borrowerName;
  final String? roomName;
  final String? roomId;
  final String? rejectionReason;
  final bool isOrganization;
  final String? organizationName;
  final List<LoanItem> items;

  Loan copyWith({
    String? id,
    String? purpose,
    DateTime? startTime,
    DateTime? endTime,
    String? status,
    String? borrowerName,
    String? roomName,
    String? roomId,
    String? rejectionReason,
    bool? isOrganization,
    String? organizationName,
    List<LoanItem>? items,
  }) =>
      Loan(
        id: id ?? this.id,
        purpose: purpose ?? this.purpose,
        startTime: startTime ?? this.startTime,
        endTime: endTime ?? this.endTime,
        status: status ?? this.status,
        borrowerName: borrowerName ?? this.borrowerName,
        roomName: roomName ?? this.roomName,
        roomId: roomId ?? this.roomId,
        rejectionReason: rejectionReason ?? this.rejectionReason,
        isOrganization: isOrganization ?? this.isOrganization,
        organizationName: organizationName ?? this.organizationName,
        items: items ?? this.items,
      );

  factory Loan.fromRow(Map<String, dynamic> row) {
    final status = row['status']?.toString() ?? 'MENUNGGU_PERSETUJUAN';
    final start = DateTime.tryParse(row['start_time']?.toString() ?? '') ?? DateTime.now();
    final end = DateTime.tryParse(row['end_time']?.toString() ?? '') ?? DateTime.now();
    final now = DateTime.now().toUtc();
    final effectiveStatus = switch (status) {
      'MENUNGGU_PERSETUJUAN' when !end.isAfter(now) => 'KEDALUWARSA',
      'DISETUJUI' when !start.add(const Duration(minutes: 30)).isAfter(now) => 'KEDALUWARSA',
      'SEDANG_DIPINJAM' when !end.isAfter(now) => 'TERLAMBAT',
      _ => status,
    };
    return Loan(
      id: row['id']?.toString() ?? '',
      purpose: row['purpose']?.toString() ?? 'Peminjaman sarana',
      startTime: start,
      endTime: end,
      status: row['effective_status']?.toString() ?? effectiveStatus,
      roomName: row['room_name']?.toString() ?? row['rooms']?['name']?.toString(),
      roomId: row['room_id']?.toString(),
      borrowerName: row['borrower_name']?.toString() ?? row['users']?['name']?.toString(),
      rejectionReason: row['rejection_reason']?.toString(),
      isOrganization: row['is_organization'] == true,
      organizationName: row['organization_name']?.toString(),
      items: ((row['loan_items'] ?? row['items']) as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(LoanItem.fromRow)
          .toList(),
    );
  }
}

class LoanItem {
  const LoanItem({
    required this.name,
    required this.quantity,
    this.requestedQuantity,
    this.pickedUpQuantity,
    this.returnedQuantity,
    this.damagedQuantity,
    this.lostQuantity,
    this.itemId = '',
  });

  final String name;
  final int quantity;
  final int? requestedQuantity;
  final int? pickedUpQuantity;
  final int? returnedQuantity;
  final int? damagedQuantity;
  final int? lostQuantity;
  final String itemId;

  factory LoanItem.fromRow(Map<String, dynamic> row) {
    final approved = (row['approved_qty'] as num?)?.toInt();
    final requested = (row['requested_qty'] as num?)?.toInt();
    final effectiveQty = (approved != null && approved > 0) ? approved : (requested ?? 1);
    return LoanItem(
      name: (row['item_name'] ?? row['name'] ?? row['items']?['name'] ?? 'Barang').toString(),
      quantity: effectiveQty,
      requestedQuantity: requested,
      pickedUpQuantity: (row['picked_up_qty'] as num?)?.toInt(),
      returnedQuantity: (row['returned_qty'] as num?)?.toInt(),
      damagedQuantity: (row['damaged_qty'] as num?)?.toInt(),
      lostQuantity: (row['lost_qty'] as num?)?.toInt(),
      itemId: (row['item_id'] ?? '').toString(),
    );
  }
}

class AdminSummary {
  const AdminSummary({
    required this.pendingCount,
    required this.activeCount,
    required this.overdueCount,
    required this.recentPending,
  });

  final int pendingCount;
  final int activeCount;
  final int overdueCount;
  final List<Loan> recentPending;

  factory AdminSummary.fromRow(Map<String, dynamic> row) => AdminSummary(
        pendingCount: (row['pending_count'] as num?)?.toInt() ?? 0,
        activeCount: (row['active_count'] as num?)?.toInt() ?? 0,
        overdueCount: (row['overdue_count'] as num?)?.toInt() ?? 0,
        recentPending: (row['recent_pending'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .map(Loan.fromRow)
            .toList(),
      );
}

class QrVerificationResult {
  const QrVerificationResult({
    required this.ok,
    this.message,
    this.loanId = '',
    this.purpose = '',
    this.borrowerName = '',
    this.roomName,
    this.effectiveStatus = '',
    this.items = const [],
  });

  final bool ok;
  final String? message;
  final String loanId;
  final String purpose;
  final String borrowerName;
  final String? roomName;
  final String effectiveStatus;
  final List<LoanItem> items;

  factory QrVerificationResult.fromRow(Map<String, dynamic> row) => QrVerificationResult(
        ok: row['ok'] == true,
        message: row['message']?.toString(),
        loanId: row['loan_id']?.toString() ?? '',
        purpose: row['purpose']?.toString() ?? '',
        borrowerName: row['borrower_name']?.toString() ?? '',
        roomName: row['room_name']?.toString(),
        effectiveStatus: row['effective_status']?.toString() ?? '',
        items: (row['items'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .map(LoanItem.fromRow)
            .toList(),
      );
}
