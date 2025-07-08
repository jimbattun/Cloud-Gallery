import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:immich_mobile/extensions/build_context_extensions.dart';
import 'package:immich_mobile/extensions/theme_extensions.dart';
import 'package:immich_mobile/models/server_info/server_info.model.dart';
import 'package:immich_mobile/providers/locale_provider.dart';
import 'package:immich_mobile/providers/server_info.provider.dart';

// ──────────────────────────────────────────────────────────────
// Провайдер: PackageInfo – единственный источник версии приложения
// ──────────────────────────────────────────────────────────────
final packageInfoProvider = FutureProvider<PackageInfo>((ref) async {
  return PackageInfo.fromPlatform();
});

/// Блок в AppBar‑диалоге, показывающий сведения о подписке, версии
/// клиента и (при желании) версии сервера.
class AppBarServerInfo extends HookConsumerWidget {
  const AppBarServerInfo({super.key});

  // размеры шрифтов (единообразные для всего блока)
  static const _titleFont = 12.0;
  static const _contentFont = 11.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // реактивные провайдеры
    ref.watch(localeProvider);
    final ServerInfo serverInfo = ref.watch(serverInfoProvider);
    final packageInfoAsync = ref.watch(packageInfoProvider);

    // Функция‑хелпер для строки «заголовок : содержимое»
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
              Expanded(
                flex: 0,
                child: Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: value,
                ),
              ),
            ],
          ),
        );

    // виджет версии приложения (с лоадером во время Future)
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
      error: (_, __) => Text('--',
          style: TextStyle(
            fontSize: _contentFont,
            color: context.colorScheme.onSurfaceSecondary,
            fontWeight: FontWeight.bold,
          )),
    );

    // пример даты окончания подписки (жёстко, замените на ваши данные)
    const subExpireDate = '10.10.2025';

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
              _infoRow('sub_info'.tr(),
                  Text(subExpireDate, style: TextStyle(fontSize: _contentFont, color: context.colorScheme.onSurfaceSecondary, fontWeight: FontWeight.bold))),
              const Divider(thickness: 1),
              _infoRow('app_version_info'.tr(), appVersionWidget),

              // если нужно — раскомментируйте блок версии сервера
              /*
              const Divider(thickness: 1),
              _infoRow('server_version'.tr(), Text(
                serverInfo.serverVersion.major > 0
                    ? '${serverInfo.serverVersion.major}.${serverInfo.serverVersion.minor}.${serverInfo.serverVersion.patch}'
                    : '--',
                style: TextStyle(
                  fontSize: _contentFont,
                  color: context.colorScheme.onSurfaceSecondary,
                  fontWeight: FontWeight.bold,
                ),
              )),
              */
            ],
          ),
        ),
      ),
    );
  }
}
