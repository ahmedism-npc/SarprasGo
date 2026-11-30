import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../core/config/app_config.dart';
import '../../../core/utils/wib_time.dart';
import '../domain/catalog_item.dart';

class CatalogRepository {
  bool get isConfigured => AppConfig.hasSupabaseConfig;

  DateTime get _defaultStart {
    final tomorrow = wibNow.add(const Duration(days: 1));
    return wibWallTimeToUtc(DateTime.utc(tomorrow.year, tomorrow.month, tomorrow.day, 9));
  }

  Future<List<CatalogItem>> getItems({DateTime? startTime, DateTime? endTime}) async {
    if (!isConfigured) return demoItems;
    final result = await Supabase.instance.client.rpc(
      'get_availability_summary',
      params: {
        'p_start_time': (startTime ?? _defaultStart).toUtc().toIso8601String(),
        'p_end_time': (endTime ?? _defaultStart.add(const Duration(hours: 2))).toUtc().toIso8601String(),
      },
    );
    final payload = result is Map && result['data'] is Map ? result['data'] : result;
    final rows = payload is List ? payload : (payload['items'] as List? ?? []);
    return rows
        .whereType<Map<String, dynamic>>()
        .where((row) => row['is_room'] != true)
        .map(CatalogItem.fromRow)
        .toList();
  }

  Future<List<CatalogItem>> getRooms({DateTime? startTime, DateTime? endTime}) async {
    if (!isConfigured) return demoRooms;
    final result = await Supabase.instance.client.rpc(
      'get_availability_summary',
      params: {
        'p_start_time': (startTime ?? _defaultStart).toUtc().toIso8601String(),
        'p_end_time': (endTime ?? _defaultStart.add(const Duration(hours: 2))).toUtc().toIso8601String(),
      },
    );
    final payload = result is Map && result['data'] is Map ? result['data'] : result;
    final rows = payload is List ? payload : (payload['rooms'] as List? ?? []);
    return rows
        .whereType<Map<String, dynamic>>()
        .map((row) => CatalogItem.fromRow(row, room: true))
        .toList();
  }

  Future<int> adjustItemStock({
    required String itemId,
    required int delta,
    required String reason,
    String? adjustmentId,
  }) async {
    if (!isConfigured) return delta;
    final prefs = await SharedPreferences.getInstance();
    final keyName = 'idempotency:adjust_stock:$itemId:${adjustmentId ?? 'active'}';
    final key = prefs.getString(keyName) ?? const Uuid().v4();
    await prefs.setString(keyName, key);
    final response = await Supabase.instance.client.rpc(
      'adjust_item_stock',
      params: {
        'p_item_id': itemId,
        'p_delta': delta,
        'p_reason': reason.trim(),
        'p_idempotency_key': key,
      },
    );
    if (response is Map && response['ok'] == false) {
      if (response['code'] != 'IDEMPOTENCY_PAYLOAD_MISMATCH') {
        await prefs.remove(keyName);
      }
      throw StateError((response['message'] ?? response['code'] ?? 'Penyesuaian stok ditolak server').toString());
    }
    await prefs.remove(keyName);
    return ((response is Map ? response['new_total_qty'] : null) as num?)?.toInt() ?? 0;
  }

  static const demoItems = [
    CatalogItem(id: 'item-projector', name: 'Proyektor Epson', category: 'Audio Visual', available: 4, totalQuantity: 4, icon: 'videocam'),
    CatalogItem(id: 'item-speaker', name: 'Speaker Aktif', category: 'Audio', available: 6, totalQuantity: 6, icon: 'speaker'),
    CatalogItem(id: 'item-mic', name: 'Mikrofon Wireless', category: 'Audio', available: 8, totalQuantity: 8, icon: 'mic'),
    CatalogItem(id: 'item-cable', name: 'Kabel HDMI 10m', category: 'Aksesori', available: 3, totalQuantity: 3, icon: 'cable'),
  ];
  static const demoRooms = [
    CatalogItem(id: 'room-aula', name: 'Aula Microteaching', category: 'Gedung A · Lantai 2', available: 1, isRoom: true, icon: 'meeting_room'),
    CatalogItem(id: 'room-lab', name: 'Laboratorium Komputer', category: 'Gedung B · Lantai 1', available: 1, isRoom: true, icon: 'computer'),
    CatalogItem(id: 'room-class', name: 'Ruang Kelas 204', category: 'Gedung C · Lantai 2', available: 1, isRoom: true, icon: 'door_front'),
  ];
}
