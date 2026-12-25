import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const String kDefaultDataUrl = 'https://janlynzeng.github.io/us-stock-dashboard/data.json';
const String kDefaultBaseUrl = 'https://cf.api.fan/v1';
const String kDefaultModel = 'deepseek-chat';

class AppSettings {
  String dataUrl;
  String baseUrl;
  String model;
  String apiKey;
  String? watchlistOverride; // "AAPL,TSLA"
  AppSettings({required this.dataUrl, required this.baseUrl, required this.model, required this.apiKey, this.watchlistOverride});
}

class Store {
  static final _secure = const FlutterSecureStorage();

  static Future<AppSettings> load() async {
    final p = await SharedPreferences.getInstance();
    String key = '';
    try {
      key = await _secure.read(key: 'llm_api_key') ?? '';
    } catch (_) {}
    return AppSettings(
      dataUrl: p.getString('data_url') ?? kDefaultDataUrl,
      baseUrl: p.getString('llm_base_url') ?? kDefaultBaseUrl,
      model: p.getString('llm_model') ?? kDefaultModel,
      apiKey: key,
      watchlistOverride: p.getString('watchlist_override'),
    );
  }

  static Future<void> save(AppSettings s) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('data_url', s.dataUrl);
    await p.setString('llm_base_url', s.baseUrl);
    await p.setString('llm_model', s.model);
    if (s.watchlistOverride != null) await p.setString('watchlist_override', s.watchlistOverride!);
    try {
      await _secure.write(key: 'llm_api_key', value: s.apiKey);
    } catch (_) {}
  }

  static Future<String?> cachedData() async {
    final p = await SharedPreferences.getInstance();
    return p.getString('last_data');
  }

  static Future<void> setCachedData(String json) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('last_data', json);
  }

  static Future<List<String>?> loadWatchlistOverride() async {
    final p = await SharedPreferences.getInstance();
    final s = p.getString('watchlist_override');
    if (s == null || s.trim().isEmpty) return null;
    return s.split(',').map((e) => e.trim().toUpperCase()).where((e) => e.isNotEmpty).toList();
  }

  static Future<void> saveWatchlistOverride(List<String>? codes) async {
    final p = await SharedPreferences.getInstance();
    if (codes == null) {
      await p.remove('watchlist_override');
    } else {
      await p.setString('watchlist_override', codes.join(','));
    }
  }

  static Future<Map<String, dynamic>> loadExtras() async {
    final p = await SharedPreferences.getInstance();
    final s = p.getString('local_watch_extras');
    if (s == null) return {};
    try {
      final j = jsonDecode(s);
      if (j is Map && j['items'] is Map) return Map<String, dynamic>.from(j['items'] as Map);
    } catch (_) {}
    return {};
  }

  static Future<void> saveExtras(Map<String, dynamic> items) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('local_watch_extras', jsonEncode({'at': DateTime.now().toIso8601String(), 'items': items}));
  }

  static Future<String?> cachedEditorial(String dateKey) async {
    final p = await SharedPreferences.getInstance();
    return p.getString('editorial_$dateKey');
  }

  static Future<void> setCachedEditorial(String dateKey, String json) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('editorial_$dateKey', json);
  }
}

/// 拉远端 data.json；失败返回 null
Future<Map<String, dynamic>?> fetchRemoteData(String url) async {
  try {
    final r = await http.get(Uri.parse(url), headers: {'Accept': 'application/json'}).timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) return null;
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    if (j is Map<String, dynamic> && j['indices'] != null) {
      await Store.setCachedData(jsonEncode(j));
      return j;
    }
  } catch (_) {}
  return null;
}

/// 离线兜底：上次缓存 > 安装包内置
Future<Map<String, dynamic>?> loadFallbackData() async {
  final cached = await Store.cachedData();
  if (cached != null) {
    try {
      return jsonDecode(cached) as Map<String, dynamic>;
    } catch (_) {}
  }
  try {
    final s = await rootBundle.loadString('assets/data.json');
    return jsonDecode(s) as Map<String, dynamic>;
  } catch (_) {
    return null;
  }
}
