import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'dart:math';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:logging/logging.dart';

import 'package:immich_mobile/widgets/common/immich_toast.dart';
import 'package:immich_mobile/widgets/forms/login/loading_icon.dart';
import 'package:immich_mobile/widgets/forms/login/password_input.dart';

import 'package:auto_route/auto_route.dart';
import 'package:immich_mobile/providers/auth.provider.dart';
import 'package:immich_mobile/providers/backup/backup.provider.dart';
import 'package:immich_mobile/providers/user.provider.dart';
import 'package:immich_mobile/utils/provider_utils.dart';
import 'package:immich_mobile/providers/server_info.provider.dart';
import 'package:immich_mobile/routing/router.dart';

// ────────────────────────────────────────────────────────────────────────────
// CONFIG
// ────────────────────────────────────────────────────────────────────────────
const _registerUri = 'https://nobat.cloud:3002/user/signup';
const _kPrimary    = Color(0xFFFF4B22);
const int _minPasswordLen = 8;

// Base API endpoint used to initialize OpenAPI client before auto-login
const kFixedServer = 'https://cloud.myclick.app/api';

// Общий helper для InputDecoration
InputDecoration _input(String label) => InputDecoration(
      labelText: label,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(30)),
    );

// ────────────────────────────────────────────────────────────────────────────
// Кнопка единого стиля
// ────────────────────────────────────────────────────────────────────────────
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.isLoading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: ElevatedButton(
          onPressed: isLoading ? null : onPressed,
          style: ElevatedButton.styleFrom(
            backgroundColor: _kPrimary,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            elevation: 0,
          ),
          child: isLoading
              ? const LoadingIcon()
              : Text(
                  label,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
        ),
      );
}

// ────────────────────────────────────────────────────────────────────────────
// REGISTER FORM
// ────────────────────────────────────────────────────────────────────────────
class RegisterForm extends HookConsumerWidget {
  const RegisterForm({super.key});
  static final _log = Logger('RegisterForm');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // ── state ───────────────────────────────────────────────────
    final isStepTwo  = useState(false);
    final keyOK      = useState(false);
    final formOK     = useState(false);
    final isLoading  = useState(false);

    // ── controllers ────────────────────────────────────────────
    final keyC   = useTextEditingController();
    final emailC = useTextEditingController();
    final passC  = useTextEditingController();

    final keyF   = useFocusNode();
    final emailF = useFocusNode();
    final passF  = useFocusNode();

    // ── logging / retry helpers ───────────────────────────────────────────
    final _rng = Random();
    final _sessionId = DateTime.now().millisecondsSinceEpoch.toString();

    int? _parseHttpStatusFromError(Object e) {
      // Parses status from HttpException('HTTP <code>: ...') if available
      if (e is HttpException) {
        final m = RegExp(r"HTTP\s+(\d{3})").firstMatch(e.message);
        if (m != null) return int.tryParse(m.group(1)!);
      }
      return null;
    }

    bool _shouldRetryAuth(Object e, [int? httpCode]) {
      if (e is TimeoutException) return true;
      if (e is SocketException) return true;
      if (httpCode != null) {
        // Retry on classic transient server codes
        const transient = {429, 500, 502, 503, 504};
        if (transient.contains(httpCode)) return true;
        // Do NOT retry on auth/client errors
        if ({401, 403, 404}.contains(httpCode)) return false;
      }
      // Unknown exceptions: be conservative — no retry
      return false;
    }

    Future<T> _retry<T>(
      Future<T> Function(int attempt) action, {
      int maxAttempts = 4,
      Duration baseDelay = const Duration(milliseconds: 500),
      bool Function(Object error)? shouldRetry,
      String opName = 'operation',
    }) async {
      Object? lastError;
      for (var attempt = 1; attempt <= maxAttempts; attempt++) {
        try {
          _log.info('[sess=$_sessionId] $opName attempt #$attempt');
          final sw = Stopwatch()..start();
          final result = await action(attempt);
          sw.stop();
          _log.info('[sess=$_sessionId] $opName success on #$attempt in ${sw.elapsedMilliseconds}ms');
          return result;
        } catch (e, s) {
          final code = _parseHttpStatusFromError(e);
          final retry = shouldRetry?.call(e) ?? _shouldRetryAuth(e, code);
          _log.warning('[sess=$_sessionId] $opName failed on #$attempt (code=${code ?? 'n/a'}), retry=$retry', e, s);
          lastError = e;
          if (!retry || attempt == maxAttempts) rethrow;
          final backoffMs = baseDelay.inMilliseconds * (1 << (attempt - 1));
          final jitterMs = _rng.nextInt(250); // 0..249
          final delay = Duration(milliseconds: backoffMs + jitterMs);
          _log.info('[sess=$_sessionId] $opName backoff ${delay.inMilliseconds}ms before retry');
          await Future.delayed(delay);
        }
      }
      // Should not reach here; keep analyzer happy
      // ignore: only_throw_errors
      throw lastError ?? Exception('$opName failed');
    }

    // ── пересчитываем валидность при любом изменении email / pass ─
    useEffect(() {
      void listener() => formOK.value =
          emailC.text.trim().isNotEmpty && passC.text.trim().length >= _minPasswordLen;
      emailC.addListener(listener);
      passC.addListener(listener);
      return () {
        emailC.removeListener(listener);
        passC.removeListener(listener);
      };
    }, const []);

    Future<void> _stepOne() async {
      if (keyOK.value) isStepTwo.value = true;
    }

    // Лёгкая проверка email без внешних пакетов
    bool _isValidEmail(String email) {
      // Простая и практичная проверка формата: local@domain.tld
      // - без пробелов
      // - есть один '@'
      // - справа есть хотя бы одна точка и непустые части
      final trimmed = email.trim();
      final basic = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
      return basic.hasMatch(trimmed);
    }

    Future<void> _hideKeyboardAndWait([int ms = 250]) async {
      FocusScope.of(context).unfocus();
      TextInput.finishAutofillContext();
      await Future.delayed(Duration(milliseconds: ms));
    }

    // Простая проверка ввода: корректный email + минимальная длина пароля
    Future<bool> _validateInputs({String? passOverride}) async {
      final email = emailC.text.trim();
      final passTrimmed  = (passOverride ?? passC.text).trim();

      if (!_isValidEmail(email)) {
        await _hideKeyboardAndWait();
        ImmichToast.show(
          context: context,
          msg: 'email_invalid'.tr(),
          toastType: ToastType.error,
          gravity: ToastGravity.BOTTOM,
        );
        emailF.requestFocus();
        return false;
      }
      if (passTrimmed.length < _minPasswordLen) {
        await _hideKeyboardAndWait();
        ImmichToast.show(
          context: context,
          msg: 'register_err_weak_password'.tr(),
          toastType: ToastType.error,
          gravity: ToastGravity.BOTTOM,
        );
        passF.requestFocus();
        return false;
      }
      return true;
    }

    // Безопасный парсинг JSON: возвращает Map или null
    Map<String, dynamic>? _safeJsonDecode(String body) {
      try {
        final decoded = jsonDecode(body);
        if (decoded is Map<String, dynamic>) return decoded;
      } catch (_) {
        // игнорируем — вернём null
      }
      return null;
    }

    // Достаём человеческое сообщение из HttpException('HTTP <code>: <message>')
    String _extractServerMessage(String raw) {
      final idx = raw.indexOf(':');
      return idx != -1 ? raw.substring(idx + 1).trim() : raw;
    }

    // Маппинг известных сообщений БЕ -> локализованные ключи easy_localization
    String _localizeServerMessage(BuildContext context, String serverMsg) {
      final msg = serverMsg.trim();

      // Подстрочные проверки, чтобы быть устойчивыми к вариациям формулировок
      final lower = msg.toLowerCase();
      if (lower.contains('ключ') && (lower.contains('не найден') || lower.contains('уже активирован') || lower.contains('не найден или уже активирован'))) {
        return 'register_err_key_not_found_or_used'.tr();
      }
      if (lower.contains('invalid key') || lower.contains('bad key') || lower.contains('wrong key')) {
        return 'register_err_key_not_found_or_used'.tr();
      }
      if (lower.contains('invalid') && lower.contains('email')) {
        return 'email_invalid'.tr();
      }
      if (lower.contains('email') && (lower.contains('already') && lower.contains('exists') || lower.contains('taken'))) {
        return 'register_err_email_taken'.tr();
      }
      // Бэкенд может вернуть короткое "User exists" без слова email
      if (lower.contains('user exists') || (lower.contains('user') && lower.contains('already') && lower.contains('exists'))) {
        return 'register_err_email_taken'.tr();
      }
      if (lower.contains('weak password') || lower.contains('password too short') || lower.contains('пароль') && lower.contains('слишком')) {
        return 'register_err_weak_password'.tr();
      }
      if (lower.contains('format') && lower.contains('key')) {
        return 'register_err_invalid_key_format'.tr();
      }

      // По умолчанию — показываем как прислал сервер
      return msg;
    }

    Future<void> _authorize({String? forcedPassword}) async {
      // Prevent duplicate submissions while a request is in flight
      if (isLoading.value) return;
      // Предварительно валидируем данные формы
      if (!await _validateInputs(passOverride: forcedPassword)) return;

      isLoading.value = true;
      final effectivePassword = (forcedPassword ?? passC.text).trim();
      _log.info('Using password length=' + effectivePassword.length.toString() + ' (forced=' + (forcedPassword != null).toString() + ')');

      try {
        final payload = {
          'key'     : keyC.text.trim(),
          'email'   : emailC.text.trim(),
          'password': effectivePassword,
        };
        _log.info('[sess=$_sessionId] POST SIGN-UP $_registerUri {key:***, email:${payload['email']}}');

        // Отправляем запрос регистрации с ретраями на транзиентные ошибки
        final res = await _retry<HttpClientResponse>(
          (attempt) async {
            final client = HttpClient()
              ..connectionTimeout = const Duration(seconds: 6);

            final req = await client.postUrl(Uri.parse(_registerUri));
            req.headers.contentType = ContentType.json;
            req.write(jsonEncode(payload));

            final response = await req.close().timeout(const Duration(seconds: 8));
            _log.info('[sess=$_sessionId] ⇠ SIGN-UP attempt #$attempt [${response.statusCode}]');

            // На транзиентные коды — бросаем исключение, чтобы _retry повторил
            const transient = {429, 500, 502, 503, 504};
            if (transient.contains(response.statusCode)) {
              throw HttpException('HTTP ${response.statusCode}: transient');
            }
            return response;
          },
          maxAttempts: 2,
          baseDelay: const Duration(milliseconds: 400),
          opName: 'signup_request',
          shouldRetry: (e) {
            // Повторяем на сетевых/таймаутах и транзиентных статусах
            if (e is TimeoutException || e is SocketException) return true;
            final code = _parseHttpStatusFromError(e);
            return code != null && {429, 500, 502, 503, 504}.contains(code);
          },
        );

        final body = await res.transform(utf8.decoder).join();
        _log.info('[sess=$_sessionId] ⇠ SIGN-UP [${res.statusCode}] ${body.length > 300 ? body.substring(0, 300) + '…' : body}');

        if (res.statusCode == 200 || res.statusCode == 201) {
          // Успех регистрации → сразу авторизуемся без возврата на экран логина
          FocusScope.of(context).unfocus();
          await Future.delayed(const Duration(milliseconds: 250));
          Fluttertoast.cancel();
          await Fluttertoast.showToast(
            msg: 'auth_key_success'.tr(),
            toastLength: Toast.LENGTH_SHORT,
            gravity: ToastGravity.CENTER,
            timeInSecForIosWeb: 2,
            backgroundColor: Colors.green.shade600.withOpacity(0.8),
            textColor: Colors.white,
            fontSize: 14,
          );

          // Ensure OpenAPI basePath is set (we bypassed LoginForm's validateServerUrl)
          try {
            await ref.read(authProvider.notifier).validateServerUrl(kFixedServer);
            _log.info('[sess=$_sessionId] basePath set to ' + kFixedServer);
          } catch (e, s) {
            _log.warning('[sess=$_sessionId] validateServerUrl failed', e, s);
          }

          // Re-create API repositories/clients to pick up the new basePath before login
          invalidateAllApiRepositoryProviders(ref);

          // Немного визуальной индикации
          isLoading.value = true;
          final loginEmail = emailC.text.trim().toLowerCase();
          final loginPass  = effectivePassword;
          try {
            await _retry(
              (attempt) async {
                _log.info('[sess=$_sessionId] Immediate login attempt #$attempt email=$loginEmail passLen=${loginPass.length}');
                await ref
                    .read(authProvider.notifier)
                    .login(loginEmail, loginPass)
                    .timeout(const Duration(seconds: 10));
              },
              maxAttempts: 3,
              baseDelay: const Duration(milliseconds: 400),
              opName: 'immediate_login_after_signup',
            );

            // rebind repositories/clients now that token is available
            invalidateAllApiRepositoryProviders(ref);
            // hydrate in dependency order: user -> serverInfo -> diskInfo
            try {
              await ref.read(currentUserProvider.notifier).refresh();
            } catch (_) {}
            try {
              await ref.read(serverInfoProvider.notifier).getServerInfo();
            } catch (_) {}
            try {
              await ref.read(backupProvider.notifier).updateDiskInfo();
            } catch (_) {}

            _log.info('[sess=$_sessionId] Immediate login after signup ✓');

            if (context.mounted) {
              context.replaceRoute(const TabControllerRoute());
            }
            return;
          } on TimeoutException catch (e, s) {
            _log.warning('[sess=$_sessionId] Immediate login timeout after signup (final)', e, s);
            ImmichToast.show(
              context: context,
              msg: 'network_timeout'.tr(),
              toastType: ToastType.error,
              gravity: ToastGravity.BOTTOM,
            );
          } catch (e, s) {
            final code = _parseHttpStatusFromError(e);
            _log.severe('[sess=$_sessionId] Immediate login failed after signup (final) code=${code ?? 'n/a'}', e, s);
            ImmichToast.show(
              context: context,
              msg: 'login_form_failed_login'.tr(),
              toastType: ToastType.error,
              gravity: ToastGravity.BOTTOM,
            );
          } finally {
            isLoading.value = false;
          }
        }

        // Ошибка сервера: достаём осмысленное сообщение с фоллбэком по статусу
        String fallbackByStatus(int code) {
          switch (code) {
            case 400:
            case 422:
              return 'register_err_invalid_request'.tr();
            case 401:
            case 403:
            case 404:
              return 'register_err_key_not_found_or_used'.tr();
            case 409:
              return 'register_err_email_taken'.tr();
            case 429:
              return 'network_rate_limited'.tr();
            case 500:
            case 502:
            case 503:
            case 504:
              return 'network_error'.tr();
            default:
              return 'unknown_error'.tr();
          }
        }

        final map = _safeJsonDecode(body);
        final dynamic msgDyn = map != null ? (map['message'] ?? map['error']) : null;
        final String serverMsg = (msgDyn is String) ? msgDyn.trim() : '';

        // Если первый signup создал учётку, но ответ потеряли и мы ретраили —
        // второй signup может вернуть 409/"ключ уже активирован"/"user exists".
        // В этом случае пробуем сразу залогиниться теми же email/паролем
        bool looksLikeConflict(String m) {
          final l = m.toLowerCase();
          if (res.statusCode == 409) return true;
          if (l.contains('already') && (l.contains('exist') || l.contains('taken'))) return true;
          if (l.contains('ключ') && l.contains('активирован')) return true;
          if (l.contains('key') && (l.contains('used') || l.contains('activated'))) return true;
          if (l.contains('user exists')) return true;
          return false;
        }

        if (looksLikeConflict(serverMsg)) {
          _log.info('[sess=$_sessionId] signup returned conflict; attempting login with same credentials');

          // Ensure OpenAPI basePath is set (we bypassed LoginForm's validateServerUrl)
          try {
            await ref.read(authProvider.notifier).validateServerUrl(kFixedServer);
            _log.info('[sess=$_sessionId] basePath set to ' + kFixedServer);
          } catch (e, s) {
            _log.warning('[sess=$_sessionId] validateServerUrl failed (conflict path)', e, s);
          }

          // Re-create API repositories/clients to pick up the new basePath before login
          invalidateAllApiRepositoryProviders(ref);

          final loginEmail = emailC.text.trim().toLowerCase();
          final loginPass  = effectivePassword;
          try {
            await _retry(
              (attempt) async {
                _log.info('[sess=$_sessionId] login_after_signup_conflict attempt #$attempt email=$loginEmail passLen=${loginPass.length}');
                await ref
                    .read(authProvider.notifier)
                    .login(loginEmail, loginPass)
                    .timeout(const Duration(seconds: 10));
              },
              maxAttempts: 2,
              baseDelay: const Duration(milliseconds: 400),
              opName: 'login_after_signup_conflict',
            );

            // rebind repositories/clients now that token is available
            invalidateAllApiRepositoryProviders(ref);
            // hydrate in dependency order: user -> serverInfo -> diskInfo
            try { await ref.read(currentUserProvider.notifier).refresh(); } catch (_) {}
            try { await ref.read(serverInfoProvider.notifier).getServerInfo(); } catch (_) {}
            try { await ref.read(backupProvider.notifier).updateDiskInfo(); } catch (_) {}

            if (context.mounted) {
              context.replaceRoute(const TabControllerRoute());
            }
            return;
          } catch (e, s) {
            _log.severe('[sess=$_sessionId] login_after_signup_conflict ultimately failed', e, s);
            // Если логин не удался, пойдём в обычную обработку ошибки ниже
          }
        }

        final displayMsg = serverMsg.isNotEmpty ? serverMsg : fallbackByStatus(res.statusCode);
        throw HttpException('HTTP ${res.statusCode}: $displayMsg');
      } on TimeoutException catch (e, s) {
        _log.warning('Register timeout', e, s);
        await _hideKeyboardAndWait(200);
        ImmichToast.show(
          context: context,
          msg: 'network_timeout'.tr(),
          toastType: ToastType.error,
          gravity: ToastGravity.BOTTOM,
        );
      } on SocketException catch (e, s) {
        _log.warning('Network error', e, s);
        await _hideKeyboardAndWait(200);
        ImmichToast.show(
          context: context,
          msg: 'network_error'.tr(),
          toastType: ToastType.error,
          gravity: ToastGravity.BOTTOM,
        );
      } catch (e, s) {
        _log.severe('Register error', e, s);
        // Пытаемся вытащить и локализовать понятное сообщение
        String raw = e.toString();
        if (e is HttpException) {
          raw = _extractServerMessage(e.message);
        }
        final userMsg = _localizeServerMessage(context, raw);
        await _hideKeyboardAndWait(200);
        ImmichToast.show(
          context: context,
          msg: userMsg,
          toastType: ToastType.error,
          gravity: ToastGravity.BOTTOM,
        );
      } finally {
        isLoading.value = false;
      }
    }

    // ── UI ─────────────────────────────────────────────────────
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text('register_title'.tr()),
        centerTitle: true,
      ),
      body: LayoutBuilder(
        builder: (context, c) => SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
          child: Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 300),
              padding: EdgeInsets.only(top: c.maxHeight / 8),
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // ── Header ───────────────────────────────
                    Text(
                      isStepTwo.value
                          ? 'register_step_title'.tr()
                          : 'register_step1_title'.tr(),
                      textAlign: TextAlign.center,
                      style: Theme.of(context)
                          .textTheme
                          .headlineMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      isStepTwo.value
                          ? 'register_subtitle'.tr()
                          : 'register_step1_subtitle'.tr(),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.color
                                ?.withOpacity(0.6),
                          ),
                    ),
                    const SizedBox(height: 32),

                    // ── STEP 1: KEY ───────────────────────────
                    if (!isStepTwo.value) ...[
                      TextFormField(
                        controller: keyC,
                        focusNode: keyF,
                        decoration: _input('register_key'.tr()),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                              RegExp(r'[A-NP-Za-np-z0-9]')),
                        ],
                        textCapitalization: TextCapitalization.characters,
                        maxLength: 11,
                        buildCounter: (
                          BuildContext _,
                          {required int currentLength,
                          required bool isFocused,
                          required int? maxLength}
                        ) => null,
                        textInputAction: TextInputAction.done,
                        onChanged: (v) {
                          final raw     = v.replaceAll('-', '').toUpperCase();
                          final cleaned = raw.replaceAll(RegExp(r'O'), '');
                          final buf     = StringBuffer();
                          for (var i = 0; i < cleaned.length && buf.length < 11; i++) {
                            if (i != 0 && i % 3 == 0) buf.write('-');
                            if (buf.length < 11) buf.write(cleaned[i]);
                          }
                          final formatted = buf.toString();

                          // Обновляем контроллер только если реально что-то изменилось
                          if (formatted != keyC.text) {
                            keyC.value = TextEditingValue(
                              text: formatted,
                              selection: TextSelection.collapsed(offset: formatted.length),
                            );
                          }
                          keyOK.value = formatted.length == 11;
                        },
                        onFieldSubmitted: (_) => _stepOne(),
                      ),
                      const SizedBox(height: 18),
                      PrimaryButton(
                        label: 'next_button'.tr(),
                        onPressed: keyOK.value ? _stepOne : null,
                      ),
                    ],

                    // ── STEP 2: EMAIL + PASS ──────────────────
                    if (isStepTwo.value) ...[
                      TextFormField(
                        controller: emailC,
                        focusNode: emailF,
                        decoration: _input('email'.tr()),
                        keyboardType: TextInputType.emailAddress,
                        textCapitalization: TextCapitalization.none,
                        autocorrect: false,
                        enableSuggestions: false,
                        textInputAction: TextInputAction.next,
                        onFieldSubmitted: (_) => passF.requestFocus(),
                      ),
                      const SizedBox(height: 8),
                    PasswordInput(
                      controller: passC,
                      focusNode: passF,
                      onSubmit: () async {
                        if (isLoading.value) return; // guard against double submit
                        final captured = passC.text;
                        await _hideKeyboardAndWait();
                        if (await _validateInputs(passOverride: captured)) {
                          await _authorize(forcedPassword: captured);
                        }
                      },
                      autofillHints: const [AutofillHints.newPassword],
                      autocorrect: false,
                      enableSuggestions: false,
                    ),
                      const SizedBox(height: 18),
                      PrimaryButton(
                        label: 'register_button'.tr(),
                        isLoading: isLoading.value,
                        onPressed: formOK.value
                            ? () async {
                                if (isLoading.value) return; // extra guard
                                final captured = passC.text;
                                await _hideKeyboardAndWait();
                                if (await _validateInputs(passOverride: captured)) {
                                  await _authorize(forcedPassword: captured);
                                }
                              }
                            : null,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}