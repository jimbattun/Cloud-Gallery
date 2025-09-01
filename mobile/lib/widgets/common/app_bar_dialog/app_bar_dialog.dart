import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/extensions/build_context_extensions.dart';
import 'package:immich_mobile/models/backup/backup_state.model.dart';
import 'package:immich_mobile/providers/asset.provider.dart';
import 'package:immich_mobile/providers/auth.provider.dart';
import 'package:immich_mobile/providers/backup/backup.provider.dart';
import 'package:immich_mobile/providers/backup/manual_upload.provider.dart';
import 'package:immich_mobile/providers/locale_provider.dart';
import 'package:immich_mobile/providers/server_info.provider.dart';
import 'package:immich_mobile/providers/user.provider.dart';
import 'package:immich_mobile/providers/websocket.provider.dart';
import 'package:immich_mobile/routing/router.dart';
import 'package:immich_mobile/utils/bytes_units.dart';
import 'package:immich_mobile/widgets/common/app_bar_dialog/app_bar_profile_info.dart';
import 'package:immich_mobile/widgets/common/app_bar_dialog/app_bar_server_info.dart';
import 'package:immich_mobile/widgets/common/confirm_dialog.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:immich_mobile/providers/subscription_expiry.provider.dart';
import 'package:logging/logging.dart';

/// Диалог, раскрывающийся из AppBar: профиль, сервер и хранение.
class ImmichAppBarDialog extends HookConsumerWidget {
  static final _log = Logger('ImmichAppBarDialog');
  const ImmichAppBarDialog({super.key});

  // ──────────────────────────────────────────────────────────────
  // КРУГОВОЙ ИНДИКАТОР (оранжевый, фиксированный)
  // ──────────────────────────────────────────────────────────────
  Widget _buildQuotaProgress(
    BuildContext context,
    double percentage,
    String used,
    String total,
  ) {
    final percentInt = (percentage * 100).clamp(0, 100).round();
    const fillColor = Colors.orange; // всегда оранжевый

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 48,
            height: 48,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CircularProgressIndicator(
                  value: percentage.clamp(0.0, 1.0),
                  strokeWidth: 6,
                  valueColor: const AlwaysStoppedAnimation(fillColor),
                  backgroundColor: fillColor.withOpacity(0.15),
                ),
                Text(
                  '$percentInt%',
                  style: context.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: fillColor,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: const Text('backup_controller_page_storage_format').tr(
              namedArgs: {
                'used': used,
                'total': total,
              },
            ),
          ),
        ],
      ),
    );
  }

  // ──────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // провайдеры
    ref.watch(localeProvider);
    final BackUpState backupState = ref.watch(backupProvider);
    final user = ref.watch(currentUserProvider);
    final auth = ref.watch(authProvider);
    _log.info('AppBarDialog.build: auth=${auth.userEmail}/${auth.name} user=${user?.email}/${user?.name} ' 
             'diskUse=${backupState.serverInfo.diskUse} diskSize=${backupState.serverInfo.diskSize}');

    // UI helpers
    final bool isHorizontal = !context.isMobile;
    final double horizontalPadding = isHorizontal ? 100.0 : 20.0;
    final isLoggingOut = useState(false);
    final showExpiredWarning = useState(false);

    // side-effects: запрашиваем свежие данные
    useEffect(() {
      _log.info('AppBarDialog.useEffect(init): serverInfo -> updateDiskInfo -> refresh');
      () async {
        try {
          await ref.read(serverInfoProvider.notifier).getServerInfo();
        } catch (e, s) {
          _log.warning('getServerInfo failed', e, s);
        }
        try {
          await ref.read(backupProvider.notifier).updateDiskInfo();
        } catch (e, s) {
          _log.warning('updateDiskInfo failed', e, s);
        }
        try {
          await ref.read(currentUserProvider.notifier).refresh();
        } catch (e, s) {
          _log.warning('refresh currentUser failed', e, s);
        }
      }();
      return null;
    }, const []);

    // единый статус подписки + задержка для предотвращения флапов
    final subscriptionStatus = ref.watch(subscriptionStatusProvider);
    final bool isExpiredGlobal = subscriptionStatus == SubscriptionStatus.expired;

    useEffect(() {
      if (isExpiredGlobal) {
        bool mounted = true;
        const delay = Duration(milliseconds: 2000); // увеличенная задержка
        Future.delayed(delay).then((_) {
          if (mounted) showExpiredWarning.value = true;
        });
        return () => mounted = false;
      } else {
        showExpiredWarning.value = false;
      }
      return null;
    }, [isExpiredGlobal]);

    // ─────────── маленькие билдер-функции ───────────
    Widget buildTopRow() => Align(
          alignment: Alignment.topLeft,
          child: InkWell(
            onTap: () => context.pop(),
            child: const Icon(Icons.close, size: 20),
          ),
        );

    Widget buildActionButton(
      IconData icon,
      String text,
      VoidCallback onTap, {
      Widget? trailing,
    }) => ListTile(
          dense: true,
          visualDensity: VisualDensity.standard,
          contentPadding: const EdgeInsets.symmetric(horizontal: 30),
          minLeadingWidth: 40,
          leading: Icon(icon, size: 20, color: context.textTheme.labelLarge?.color?.withAlpha(250)),
          title: Text(text, style: context.textTheme.labelLarge?.copyWith(color: context.textTheme.labelLarge?.color?.withAlpha(250))).tr(),
          onTap: onTap,
          trailing: trailing,
        );

    Widget buildSettingButton() => buildActionButton(
          Icons.settings_outlined,
          'settings',
          () => context.pushRoute(const SettingsRoute()),
        );

    Widget buildSignOutButton() => buildActionButton(
          Icons.logout_rounded,
          'sign_out',
          () async {
            if (isLoggingOut.value) return;
            showDialog(
              context: context,
              builder: (_) => ConfirmDialog(
                title: 'app_bar_signout_dialog_title',
                content: 'app_bar_signout_dialog_content',
                ok: 'yes',
                onOk: () async {
                  isLoggingOut.value = true;
                  await ref.read(authProvider.notifier).logout().whenComplete(() => isLoggingOut.value = false);
                  ref.read(manualUploadProvider.notifier).cancelBackup();
                  ref.read(backupProvider.notifier).cancelBackup();
                  ref.read(assetProvider.notifier).clearAllAssets();
                  ref.read(websocketProvider.notifier).disconnect();
                  context.replaceRoute(const LoginRoute());
                },
              ),
            );
          },
          trailing: isLoggingOut.value
              ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : null,
        );

    Widget buildStorageInformation() {
      // данные сервера
      double percentage = backupState.serverInfo.diskUsagePercentage / 100;
      String usedDiskSpace = backupState.serverInfo.diskUse;
      String totalDiskSpace = backupState.serverInfo.diskSize;

      // данные пользователя, если есть квота
      if (user != null) {
        final int size = user.quotaSizeInBytes ?? 0;
        final int used = user.quotaUsageInBytes ?? 0;
        usedDiskSpace = formatBytes(used);
        totalDiskSpace = formatBytes(size);
        percentage = size == 0 ? 0 : used / size;
      }

      // выбираем subtitle, чтобы UI не дёргался
      Widget subtitleWidget;
      if (isExpiredGlobal) {
        subtitleWidget = showExpiredWarning.value
            ? Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'subscription_expired'.tr(),
                  style: context.textTheme.bodyMedium?.copyWith(
                    color: context.colorScheme.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              )
            : const SizedBox(height: 56); // placeholder
      } else {
        subtitleWidget = _buildQuotaProgress(context, percentage, usedDiskSpace, totalDiskSpace);
      }

      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 4),
          decoration: BoxDecoration(color: context.colorScheme.surface),
          child: ListTile(
            minLeadingWidth: 50,
            leading: Icon(
              Icons.cloud_outlined,
              color: context.isDarkTheme ? Colors.white : Colors.black,
            ),
            title: Text(
              'backup_controller_page_server_storage',
              style: context.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w500),
            ).tr(),
            isThreeLine: false,
            subtitle: subtitleWidget,
          ),
        ),
      );
    }

    Widget buildFooter() => const Padding(padding: EdgeInsets.only(top: 10, bottom: 10));

    // ─────────── диалог ───────────
    return Dismissible(
      key: const Key('app_bar_dialog'),
      behavior: HitTestBehavior.translucent,
      direction: DismissDirection.down,
      onDismissed: (_) => context.pop(),
      child: Dialog(
        clipBehavior: Clip.hardEdge,
        alignment: Alignment.topCenter,
        insetPadding: EdgeInsets.only(
          top: isHorizontal ? 20 : 40,
          left: horizontalPadding,
          right: horizontalPadding,
          bottom: isHorizontal ? 20 : 100,
        ),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(30)),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(padding: const EdgeInsets.all(20), child: buildTopRow()),
              const AppBarProfileInfoBox(),
              buildStorageInformation(),
              const AppBarServerInfo(),
              buildSettingButton(),
              buildSignOutButton(),
              buildFooter(),
            ],
          ),
        ),
      ),
    );
  }
}