import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

import 'portrait.dart';

/// Local-first store. Private data (journal, coach, streak, mood) lives only
/// on this device. Community data goes through [CommunityBackend] so a free
/// tier backend can be wired in later without touching the UI.
class Store {
  static late SharedPreferences _p;
  static Future<void> init() async => _p = await SharedPreferences.getInstance();

  static Map<String, dynamic> get data {
    final raw = _p.getString('second_chance_v1');
    if (raw == null) return {};
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  static Future<void> save(Map<String, dynamic> d) =>
      _p.setString('second_chance_v1', jsonEncode(d));

  static Future<void> set(String key, dynamic value) async {
    final d = data;
    d[key] = value;
    await save(d);
  }

  static Future<void> exportAll() async {} // see Settings: copy/share JSON
  static String exportJson() => const JsonEncoder.withIndent('  ').convert(data);
  static Future<void> deleteAll() => _p.remove('second_chance_v1');
}

Map<String, dynamic> defaults() => {
      'name': '',
      'soberStart': null,
      'dailySpend': 0.0,
      'cravingsBeaten': 0,
      'trackers': <dynamic>[],
      'history': <dynamic>[],
      'coach': {
        'name': 'Sam',
        'callsYou': '',
        'personality': 'Gentle',
        'traits': ['Warm', 'Steady'],
        'talkStyle': 'Plainspoken, like a friend on the porch',
        'story': 'Sam has been sober nine years and remembers exactly how hard the first year was.',
        'look': {...AvatarLook.start},
        'voiceId': 'af_heart',
        'voiceRate': 0.5,
        'voicePitch': 1.0,
        'speak': true,
        'offlineOnly': false,
      },
      'chat': <dynamic>[],
      'aboutMe': <String, dynamic>{},
      'journal': <dynamic>[],
      'journalDraft': '',
      'checkins': <dynamic>[],
      'habits': <String, dynamic>{},
      'community': {
        'handle': '',
        'city': '',
        'optIn': false,
        'posts': <dynamic>[],
        'invites': <dynamic>[],
        'friends': <dynamic>[],
        'circles': <dynamic>[],
        'blocked': <dynamic>[],
        'reports': <dynamic>[],
      },
    };

/// Backend interface for the community layer. The shipped implementation is
/// local-only; a free-tier hosted backend (for example Supabase free tier or
/// Cloudflare Workers + D1 free tier) implements this same interface later.
/// No API keys or secrets belong in this repository.
abstract class CommunityBackend {
  Future<List<dynamic>> feed();
  Future<void> post(Map<String, dynamic> item);
  Future<void> invite(Map<String, dynamic> item);
  Future<void> report(String id, String reason);
  Future<void> block(String handle);
}

class LocalCommunityBackend implements CommunityBackend {
  Map<String, dynamic> get _c =>
      (Store.data['community'] as Map?)?.cast<String, dynamic>() ??
      (defaults()['community'] as Map<String, dynamic>);

  Future<void> _save(Map<String, dynamic> c) => Store.set('community', c);

  @override
  Future<List<dynamic>> feed() async {
    final blocked = (_c['blocked'] as List).cast<dynamic>();
    final reported = (_c['reports'] as List).map((r) => (r as Map)['id']).toSet();
    return (_c['posts'] as List)
        .where((p) => !blocked.contains((p as Map)['author']) && !reported.contains(p['id']))
        .toList();
  }

  @override
  Future<void> post(Map<String, dynamic> item) async {
    final c = _c;
    (c['posts'] as List).insert(0, item);
    await _save(c);
  }

  @override
  Future<void> invite(Map<String, dynamic> item) async {
    final c = _c;
    (c['invites'] as List).insert(0, item);
    await _save(c);
  }

  @override
  Future<void> report(String id, String reason) async {
    final c = _c;
    (c['reports'] as List).add({'id': id, 'reason': reason, 'at': DateTime.now().toIso8601String()});
    await _save(c);
  }

  @override
  Future<void> block(String handle) async {
    final c = _c;
    if (!(c['blocked'] as List).contains(handle)) (c['blocked'] as List).add(handle);
    await _save(c);
  }
}
