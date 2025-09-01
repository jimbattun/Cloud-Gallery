import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/extensions/build_context_extensions.dart';
import 'package:immich_mobile/extensions/theme_extensions.dart';
import 'package:immich_mobile/widgets/forms/login/login_form.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:easy_localization/easy_localization.dart';

String getPrivacyUrl(BuildContext context) {
  final locale = context.locale.languageCode;
  if (locale == 'ru') {
    return 'https://myclick.app/privacy/cloudgallery_ru.html';
  } else {
    return 'https://myclick.app/privacy/cloudgallery_en.html';
  }
}

@RoutePage()
class LoginPage extends HookConsumerWidget {
  const LoginPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appVersion = useState('0.0.0');

    useEffect(() {
      PackageInfo.fromPlatform()
          .then((p) => appVersion.value = p.version);
      return null;
    }, const []);

    return Scaffold(
      body: LoginForm(),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // версия приложения
              Text(
                'v${appVersion.value}',
                style: TextStyle(
                  color: context.colorScheme.onSurfaceSecondary,
                  //fontWeight: FontWeight.bold,
                  fontFamily: 'Inconsolata',
                ),
              ),

              const SizedBox(width: 8),

              // ссылка на политику
              GestureDetector(
                onTap: () => launchUrlString(
                  getPrivacyUrl(context),
                  mode: LaunchMode.externalApplication,
                ),
                child: Text('profile_drawer_privacy'.tr(),
                  style: TextStyle(
                    color: context.primaryColor,
                    //fontWeight: FontWeight,
                    //decoration: TextDecoration.underline,
                    fontFamily: 'Inconsolata',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
