import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/providers/user.provider.dart';
import 'package:immich_mobile/providers/subscription_expiry.provider.dart';

enum SubscriptionStatus { unknown, active, expired }

/// Единый источник статуса подписки.
/// Правило (по требованиям): 0 байт квоты => expired.
/// Если данных нет/не прогружены — unknown.
final subscriptionStatusProvider = Provider<SubscriptionStatus>((ref) {
  final user = ref.watch(currentUserProvider);
  final expiryAsync = ref.watch(subscriptionExpiryProvider);

  if (user == null) return SubscriptionStatus.unknown;

  final quota = user.quotaSizeInBytes;
  if (quota == null) return SubscriptionStatus.unknown;

  if (quota == 0) {
    // Можно добавить доп. логику по expiryAsync, если захочешь в будущем
    return SubscriptionStatus.expired;
  }

  return SubscriptionStatus.active;
});