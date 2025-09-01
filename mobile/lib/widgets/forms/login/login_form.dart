import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart' hide Store;
import 'package:fluttertoast/fluttertoast.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/providers/auth.provider.dart';
import 'package:immich_mobile/providers/backup/backup.provider.dart';
import 'package:immich_mobile/providers/gallery_permission.provider.dart';
import 'package:immich_mobile/providers/server_info.provider.dart';
import 'package:immich_mobile/routing/router.dart';
import 'package:immich_mobile/utils/provider_utils.dart';
import 'package:immich_mobile/utils/url_helper.dart';
import 'package:immich_mobile/widgets/common/immich_toast.dart';
import 'package:immich_mobile/widgets/forms/login/email_input.dart';
import 'package:immich_mobile/widgets/forms/login/loading_icon.dart';
import 'package:immich_mobile/widgets/forms/login/login_button.dart';
import 'package:immich_mobile/widgets/forms/login/password_input.dart';
import 'package:immich_mobile/widgets/forms/login/register_form.dart';
import 'package:logging/logging.dart';
import 'package:openapi/api.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:http/http.dart' show ClientException;

const kFixedServer = 'https://cloud.myclick.app/api';

class LoginForm extends HookConsumerWidget {
  LoginForm({super.key});

  final _log = Logger('LoginForm');
  static final _formKey = GlobalKey<FormState>();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    _log.fine('▶ build()');
    final sessionId = 'login-' + DateTime.now().millisecondsSinceEpoch.toString();

    Future<void> _hideKeyboardAndWait([int ms = 250]) async {
      _log.finer('[' + sessionId + '] hideKeyboardAndWait(ms=' + ms.toString() + ')');
      final sw = Stopwatch()..start();
      FocusScope.of(context).unfocus();
      TextInput.finishAutofillContext();
      await Future.delayed(Duration(milliseconds: ms));
      sw.stop();
      _log.finer('[' + sessionId + '] keyboard hidden; waited ' + sw.elapsedMilliseconds.toString() + 'ms');
    }

    // ── контроллеры ──────────────────────────────────────────────
    final emailC = useTextEditingController();
    final passC  = useTextEditingController();

    final emailF = useFocusNode();
    final passF  = useFocusNode();

    // ── состояние ───────────────────────────────────────────────
    final isLoading = useState(false);

    // ── retry helpers ───────────────────────────────────────────
    Future<T> _retry<T>(
      Future<T> Function() action, {
      Duration initialDelay = const Duration(milliseconds: 700),
      int maxAttempts = 4,
      bool Function(Object e)? shouldRetry,
      void Function(int attempt, Object e)? onAttemptError,
    }) async {
      var delay = initialDelay;
      Object? lastError;
      for (var i = 0; i < maxAttempts; i++) {
        try {
          return await action();
        } catch (e) {
          lastError = e;
          onAttemptError?.call(i + 1, e);
          if (i == maxAttempts - 1) break;
          if (shouldRetry != null && !shouldRetry(e)) break;
          await Future.delayed(delay);
          // add jitter 400–800ms to avoid thundering herd
          final jitter = Duration(milliseconds: 400 + Random().nextInt(401));
          await Future.delayed(jitter);
          delay *= 2;
        }
      }
      // ignore: only_throw_errors
      throw lastError ?? Exception('retry failed');
    }

    bool _shouldRetryAuth(Object e) {
      // Treat typical auth and transient server codes as retriable
      if (e is ApiException) {
        if (<int>{401, 404, 429, 500, 502, 503, 504}.contains(e.code)) return true;
      }

      final msg = e.toString().toLowerCase();

      // Network-ish errors — timeouts, sockets, client exceptions
      if (e is SocketException) return true;
      if (e is TimeoutException) return true;
      if (e is ClientException) return true;
      if (msg.contains('timed out') ||
          msg.contains('timeout') ||
          msg.contains('socket') ||
          msg.contains('network') ||
          msg.contains('failed host lookup') ||
          msg.contains('connection reset') ||
          msg.contains('connection refused')) return true;

      return false;
    }

    // ── валидация сервера (однократно) ──────────────────────────
    useEffect(() {
      Future.microtask(() async {
        final sw = Stopwatch()..start();
        _log.info('Проверяем сервер ' + kFixedServer);
        try {
          await ref.read(authProvider.notifier).validateServerUrl(kFixedServer);
          await ref.read(serverInfoProvider.notifier).getServerInfo();
          sw.stop();
          _log.info('Сервер OK (' + sw.elapsedMilliseconds.toString() + 'ms)');
        } catch (e, s) {
          if (sw.isRunning) sw.stop();
          _log.warning('Сервер недоступен, продолжаем офлайн (' + sw.elapsedMilliseconds.toString() + 'ms)', e, s);
        }
      });
      return null;
    }, const []);

    useEffect(() {
      int lastEmailLen = emailC.text.length;
      int lastPassLen  = passC.text.length;

      void emailFocusListener() {
        _log.finer('[' + sessionId + '] focus email=' + emailF.hasFocus.toString());
      }
      void passFocusListener() {
        _log.finer('[' + sessionId + '] focus password=' + passF.hasFocus.toString());
      }

      void emailListener() {
        final len = emailC.text.length;
        if (len != lastEmailLen) {
          _log.finer('[' + sessionId + '] email changed len=' + len.toString() + ' value="' + emailC.text + '"');
          lastEmailLen = len;
        }
      }
      void passListener() {
        final len = passC.text.length;
        if (len != lastPassLen) {
          final maybeAutofill = !passF.hasFocus;
          _log.finer('[' + sessionId + '] password changed len=' + len.toString() + (maybeAutofill ? ' (no focus → maybe autofill)' : ''));
          lastPassLen = len;
        }
      }

      emailF.addListener(emailFocusListener);
      passF.addListener(passFocusListener);
      emailC.addListener(emailListener);
      passC.addListener(passListener);

      return () {
        emailF.removeListener(emailFocusListener);
        passF.removeListener(passFocusListener);
        emailC.removeListener(emailListener);
        passC.removeListener(passListener);
      };
    }, const []);

    // ── парольный логин ─────────────────────────────────────────
    Future<void> _login({String? email, String? password, String source = 'manual'}) async {
      final e = (email ?? emailC.text).trim().toLowerCase();
      final p = password ?? passC.text; // пароль не триммим
      final attemptId = 'att-' + DateTime.now().microsecondsSinceEpoch.toString();
      _log.fine('[' + sessionId + '][' + attemptId + '] START source=' + source + ' email=' + e + ' passLen=' + p.length.toString());
      _log.finer('[' + sessionId + '][' + attemptId + '] controller lens: email=' + emailC.text.length.toString() + ' pass=' + passC.text.length.toString());
      if (password != null && password.length != passC.text.length) {
        _log.finer('[' + sessionId + '][' + attemptId + '] arg passLen != controller passLen → possible autofill overwrite');
      }
      TextInput.finishAutofillContext();
      isLoading.value = true;
      invalidateAllApiRepositoryProviders(ref);

      try {
        final sw = Stopwatch()..start();
        _log.fine('[' + sessionId + '][' + attemptId + '] call authProvider.login');
        await ref
            .read(authProvider.notifier)
            .login(e, p)
            .timeout(const Duration(seconds: 15));
        sw.stop();
        _log.info('[' + sessionId + '][' + attemptId + '] LOGIN SUCCESS in ' + sw.elapsedMilliseconds.toString() + 'ms → TabController');
        context.replaceRoute(const TabControllerRoute());
      } catch (e, s) {
        _log.warning('[' + sessionId + '][' + attemptId + '] LOGIN FAILED', e, s);
        await _hideKeyboardAndWait(200);
        final msg = e.toString().toLowerCase();
        final isTimeout = msg.contains('timed out') || msg.contains('timeout');
        final isNetwork = isTimeout ||
            e is SocketException ||
            e is ClientException ||
            msg.contains('network') ||
            msg.contains('socket') ||
            msg.contains('failed host lookup') ||
            msg.contains('connection');
        ImmichToast.show(
          context: context,
          msg: isTimeout
              ? 'network_timeout'.tr()
              : (isNetwork ? 'network_error'.tr() : 'login_form_failed_login'.tr()),
          toastType: ToastType.error,
          gravity: ToastGravity.BOTTOM,
        );
      } finally {
        isLoading.value = false;
      }
    }

    // ── UI ──────────────────────────────────────────────────────
    return LayoutBuilder(
      builder: (context, c) {
        _log.finer('[' + sessionId + '] layout maxW=' + c.maxWidth.toString() + ' maxH=' + c.maxHeight.toString());
        return SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
          child: Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 300),
              padding: EdgeInsets.only(top: c.maxHeight / 5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Заголовок + под-заголовок
                  Text('login_title'.tr(),
                      textAlign: TextAlign.center,
                      style: Theme.of(context)
                          .textTheme
                          .headlineMedium
                          ?.copyWith(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Text('login_subtitle'.tr(),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context)
                              .textTheme
                              .bodyMedium
                              ?.color
                              ?.withOpacity(0.6))),
                  const SizedBox(height: 32),

                  // Форма
                  Form(
                    key: _formKey,
                    child: AutofillGroup(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          EmailInput(
                            controller: emailC,
                            focusNode: emailF,
                            onSubmit: passF.requestFocus,
                          ),
                          const SizedBox(height: 8),
                          PasswordInput(
                            controller: passC,
                            focusNode: passF,
                            onSubmit: () async {
                              _log.fine('[' + sessionId + '] PasswordInput.onSubmit');
                              await _hideKeyboardAndWait();
                              await _login(source: 'submit');
                            },
                          ),
                          const SizedBox(height: 18),
                          isLoading.value
                              ? const LoadingIcon()
                              : LoginButton(onPressed: () async {
                                  _log.fine('[' + sessionId + '] LoginButton.onPressed');
                                  await _hideKeyboardAndWait();
                                  await _login(source: 'button');
                                }),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 24),

                  // ───────── КНОПКА РЕГИСТРАЦИИ ─────────
                  TextButton.icon(
                    icon: const Icon(Icons.person_add_alt_1),
                    label: const Text('login_create_user').tr(),
                    onPressed: () async {
                      _log.info('OPEN RegisterForm');
                      final creds = await Navigator.of(context)
                          .push(_fadeRoute(const RegisterForm()));

                      if (creds is Map<String, String>) {
                        _log.fine('RETURN from RegisterForm with creds');
                        final e = creds['email'] ?? '';
                        final p = creds['password'] ?? '';
                        // показываем их пользователю, как и раньше
                        emailC.text = e;
                        passC.text  = p;

                        if (e.isNotEmpty && p.isNotEmpty) {
                          _log.fine('[' + sessionId + '] Auto-login with received creds (emailLen=' + e.length.toString() + ', passLen=' + p.length.toString() + ')');
                          await Future.delayed(const Duration(milliseconds: 600));
                          invalidateAllApiRepositoryProviders(ref);
                          await _hideKeyboardAndWait();
                          isLoading.value = true;
                          try {
                            final eLower = e.trim().toLowerCase();
                            final attemptId = 'att-' + DateTime.now().microsecondsSinceEpoch.toString();
                            _log.fine('[' + sessionId + '][' + attemptId + '] AUTO-LOGIN start with retry email=' + eLower);
                            await _retry(
                              () async {
                                final sw = Stopwatch()..start();
                                await ref
                                    .read(authProvider.notifier)
                                    .login(eLower, p)
                                    .timeout(const Duration(seconds: 15));
                                sw.stop();
                                _log.info('[' + sessionId + '][' + attemptId + '] AUTO-LOGIN SUCCESS in ' + sw.elapsedMilliseconds.toString() + 'ms');
                                return true;
                              },
                              shouldRetry: _shouldRetryAuth,
                              onAttemptError: (n, err) {
                                _log.warning('[' + sessionId + '][' + attemptId + '] AUTO-LOGIN attempt #' + n.toString() + ' failed → will retry', err);
                              },
                            );
                            context.replaceRoute(const TabControllerRoute());
                          } catch (e, s) {
                            _log.warning('[' + sessionId + '] AUTO-LOGIN ultimately failed', e, s);
                            final msg = e.toString().toLowerCase();
                            final isTimeout = msg.contains('timed out') || msg.contains('timeout');
                            final isNetwork = isTimeout ||
                                e is SocketException ||
                                e is ClientException ||
                                msg.contains('network') ||
                                msg.contains('socket') ||
                                msg.contains('failed host lookup') ||
                                msg.contains('connection');
                            ImmichToast.show(
                              context: context,
                              msg: isTimeout
                                  ? 'network_timeout'.tr()
                                  : (isNetwork ? 'network_error'.tr() : 'login_form_failed_login'.tr()),
                              toastType: ToastType.error,
                              gravity: ToastGravity.BOTTOM,
                            );
                          } finally {
                            isLoading.value = false;
                          }
                        }
                      } else {
                        _log.fine('RETURN from RegisterForm without creds');
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Плавный fade-переход для регистрации + лог
PageRouteBuilder _fadeRoute(Widget page) => PageRouteBuilder(
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (_, anim, __, child) =>
          FadeTransition(opacity: anim, child: child),
      transitionDuration: const Duration(milliseconds: 250),
      settings: RouteSettings(name: 'RegisterFadeRoute'),
    );