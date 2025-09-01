import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:immich_mobile/providers/user.provider.dart';   // <-- вот эта строка нужна!
import 'package:immich_mobile/providers/auth.provider.dart';   // currentUserProvider

/// Возвращает дату истечения подписки (локализ. временная зона не важна ― нам нужен только d/M/Y)
final subscriptionExpiryProvider = FutureProvider<DateTime>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  final cachedIso   = prefs.getString('sub_expiry_iso');
  final cachedStamp = prefs.getInt('sub_expiry_checked_epoch') ?? 0;
  final nowMs       = DateTime.now().millisecondsSinceEpoch;

  // 1) отдаем кэш, если он свежее 24 ч
  if (cachedIso != null &&
      nowMs - cachedStamp < const Duration(days: 1).inMilliseconds) {
    return DateTime.parse(cachedIso);
  }

  // 2) иначе пробуем запросить сервер
  final user = ref.read(currentUserProvider);
  if (user == null) {
    if (cachedIso != null) return DateTime.parse(cachedIso);
    throw Exception('No user in context');
  }

  final uri = Uri.parse('https://nobat.cloud:3002/user/${user.id}');
  final resp = await http.get(uri).timeout(const Duration(seconds: 10));

  if (resp.statusCode == 200) {
    final json = jsonDecode(resp.body) as Map<String, dynamic>;
    final iso  = json['dateOfExpire'] as String?;
    if (iso != null) {
      await prefs
        ..setString('sub_expiry_iso', iso)
        ..setInt('sub_expiry_checked_epoch', nowMs);
      return DateTime.parse(iso);
    }
  }

  // 3) на ошибке ― возвращаем последний удачный кэш
  if (cachedIso != null) return DateTime.parse(cachedIso);
  throw Exception('Can’t fetch subscription expiry date');
});

// --- Centralized subscription status (single source of truth) ---

enum SubscriptionStatus { unknown, active, expired }

final subscriptionStatusProvider = Provider<SubscriptionStatus>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return SubscriptionStatus.unknown;

  final quota = user.quotaSizeInBytes;
  if (quota == null) return SubscriptionStatus.unknown;

  return quota == 0 ? SubscriptionStatus.expired : SubscriptionStatus.active;
});