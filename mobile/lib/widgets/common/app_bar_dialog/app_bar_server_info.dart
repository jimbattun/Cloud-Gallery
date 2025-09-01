import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'dart:async';

import 'package:immich_mobile/extensions/build_context_extensions.dart';
import 'package:immich_mobile/extensions/theme_extensions.dart';
import 'package:immich_mobile/providers/locale_provider.dart';
import 'package:immich_mobile/providers/server_info.provider.dart';
import 'package:immich_mobile/providers/user.provider.dart';
import 'package:immich_mobile/providers/subscription_expiry.provider.dart';

/// единственный источник версии клиента
final packageInfoProvider = FutureProvider<PackageInfo>((_) async {
  return PackageInfo.fromPlatform();
});

// helper-функция можно вынести в отдельный utils-файл
DateTime addMonths(DateTime date, int months) =>
    DateTime(date.year, date.month + months, date.day);

/// Блок «Сведения о подписке и версии приложения» в AppBar-диалоге
class AppBarServerInfo extends HookConsumerWidget {
  const AppBarServerInfo({super.key});

  static const _titleFont = 12.0;
  static const _contentFont = 11.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // провайдеры, которые нам нужны
    ref.watch(localeProvider);
    final serverInfo = ref.watch(serverInfoProvider);
    final packageInfoAsync = ref.watch(packageInfoProvider);
    final expiryDateAsync = ref.watch(subscriptionExpiryProvider);
    final user = ref.watch(currentUserProvider);

    // helper для строки «заголовок : значение»
    Widget _infoRow(String title, Widget value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: _titleFont,
                      color: context.textTheme.labelSmall?.color,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
              Flexible(
                fit: FlexFit.loose,
                child: Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: value,
                ),
              ),
            ],
          ),
        );

    // ──────────────────────────────────────────────────────────────
    // ЛОГИКА "подписка истекла" — единый источник статуса
    final subscriptionStatus = ref.watch(subscriptionStatusProvider);
    final bool isExpired = subscriptionStatus == SubscriptionStatus.expired;

    // заголовок
    final String subTitle =
        isExpired ? 'data_will_be_deleted'.tr() : 'sub_info'.tr();

    // виджет даты / даты удаления
    final subExpireWidget = expiryDateAsync.when(
      data: (date) {
        // На первом запуске провайдер может вернуть null (ещё нет сохранённого значения)
        if (date == null) {
          return Text(
            '--',
            style: TextStyle(
              fontSize: _contentFont,
              color: context.colorScheme.onSurfaceSecondary,
              fontWeight: FontWeight.bold,
            ),
          );
        }
        final effectiveDate = isExpired ? addMonths(date, 2) : date;
        return Text(
          DateFormat('dd.MM.yyyy').format(effectiveDate),
          style: TextStyle(
            fontSize: _contentFont,
            color: context.colorScheme.onSurfaceSecondary,
            fontWeight: FontWeight.bold,
          ),
        );
      },
      loading: () => const SizedBox(
        width: 14,
        height: 14,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
      // если случилась ошибка: показываем последнюю сохранённую дату
      error: (_, __) => Text(
        '--',
        style: TextStyle(
          fontSize: _contentFont,
          color: context.colorScheme.onSurfaceSecondary,
          fontWeight: FontWeight.bold,
        ),
      ),
    );

    // виджет версии приложения
    final appVersionWidget = packageInfoAsync.when(
      data: (info) => Text(
        '${info.version}+${info.buildNumber}',
        style: TextStyle(
          fontSize: _contentFont,
          color: context.colorScheme.onSurfaceSecondary,
          fontWeight: FontWeight.bold,
        ),
      ),
      loading: () => const SizedBox(
        width: 14,
        height: 14,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
      error: (_, __) => Text(
        '--',
        style: TextStyle(
          fontSize: _contentFont,
          color: context.colorScheme.onSurfaceSecondary,
          fontWeight: FontWeight.bold,
        ),
      ),
    );

    // ──────────────────────────────────────────────────────────────
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      child: Container(
        decoration: BoxDecoration(
          color: context.colorScheme.surface,
          borderRadius: const BorderRadius.only(
            bottomLeft: Radius.circular(10),
            bottomRight: Radius.circular(10),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _infoRow(subTitle, subExpireWidget),
              const Divider(thickness: 1),
              _infoRow('app_version_info'.tr(), appVersionWidget),
            ],
          ),
        ),
      ),
    );
  }
}