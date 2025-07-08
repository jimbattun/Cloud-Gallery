import 'dart:convert';
import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:logging/logging.dart';

import 'package:immich_mobile/extensions/build_context_extensions.dart';
import 'package:immich_mobile/providers/auth.provider.dart';
import 'package:immich_mobile/routing/router.dart';
import 'package:immich_mobile/widgets/common/immich_toast.dart';
import 'package:immich_mobile/widgets/forms/login/loading_icon.dart';

InputDecoration roundedInputDecoration(String label) {
  return InputDecoration(
    labelText: label,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(30),
    ),
  );
}

class CustomStyledButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final String label;
  final bool isLoading;

  const CustomStyledButton({
    super.key,
    required this.onPressed,
    required this.label,
    this.isLoading = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: SizedBox(
        width: double.infinity,
        height: 65,
        child: ElevatedButton(
          onPressed: isLoading ? null : onPressed,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color.fromRGBO(255, 75, 34, 1),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(52),
            ),
            elevation: 0,
            padding: EdgeInsets.zero,
          ),
          child: isLoading
              ? const LoadingIcon()
              : Text(
                  label,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
        ),
      ),
    );
  }
}

class LoginForm extends HookConsumerWidget {
  LoginForm({super.key});
  final log = Logger('LoginForm');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final emailController = useTextEditingController();
    final passwordController = useTextEditingController();
    final emailFocusNode = useFocusNode();
    final passwordFocusNode = useFocusNode();
    final isLoading = useState(false);

    Future<void> login() async {
      TextInput.finishAutofillContext();
      isLoading.value = true;
      try {
        await ref.read(authProvider.notifier).login(
              emailController.text,
              passwordController.text,
            );
        context.replaceRoute(const TabControllerRoute());
      } catch (_) {
        ImmichToast.show(
          context: context,
          msg: 'login_form_failed_login'.tr(),
          toastType: ToastType.error,
          gravity: ToastGravity.TOP,
        );
      } finally {
        isLoading.value = false;
      }
    }

    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          child: Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 300),
              child: Column(
                children: [
                  SizedBox(height: constraints.maxHeight / 6),
                  Text(
                    'login_title'.tr(),
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'login_subtitle'.tr(),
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
                  AutofillGroup(
                    child: Column(
                      children: [
                        TextFormField(
                          controller: emailController,
                          focusNode: emailFocusNode,
                          decoration: roundedInputDecoration('email'.tr()),
                          keyboardType: TextInputType.emailAddress,
                          autofillHints: const [AutofillHints.email],
                          textInputAction: TextInputAction.next,
                          onFieldSubmitted: (_) =>
                              passwordFocusNode.requestFocus(),
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: passwordController,
                          focusNode: passwordFocusNode,
                          obscureText: true,
                          decoration: roundedInputDecoration('password'.tr()),
                          onFieldSubmitted: (_) => login(),
                        ),
                        const SizedBox(height: 18),
                        CustomStyledButton(
                          onPressed: login,
                          label: 'login_button'.tr(),
                          isLoading: isLoading.value,
                        ),
                        const SizedBox(height: 12),
                        Center(
                          child: TextButton(
                            onPressed: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => const RegisterForm(),
                                ),
                              );
                            },
                            child: Text('login_create_user'.tr()),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class RegisterForm extends HookConsumerWidget {
  const RegisterForm({super.key});
  static final _log = Logger('RegisterForm');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isStepTwo = useState(false);
    final isKeyValid = useState(false);
    final isFormValid = useState(false);

    final keyController = useTextEditingController();
    final emailController = useTextEditingController();
    final passwordController = useTextEditingController();

    final keyFocus = useFocusNode();
    final emailFocus = useFocusNode();
    final passwordFocus = useFocusNode();

    final isLoading = useState(false);

    void validateForm() {
      isFormValid.value = emailController.text.trim().isNotEmpty &&
          passwordController.text.isNotEmpty;
    }

    Future<void> handleStepOne() async {
      if (!isKeyValid.value) return;
      isStepTwo.value = true;
    }

    Future<void> authorizeByKey() async {
      TextInput.finishAutofillContext();
      isLoading.value = true;
      try {
        final uri = Uri.parse('https://nobat.cloud:3000/logIn');
        final payload = {
          'key': keyController.text.trim(),
          'email': emailController.text.trim(),
          'password': passwordController.text,
          'typeOfKey': 'cloud',
        };

        _log.info('↗️  POST $uri');
        _log.info('Payload: $payload');

        final req = await HttpClient().postUrl(uri);
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(payload));

        final res = await req.close();
        final body = await res.transform(utf8.decoder).join();

        _log.info('↘️  Response [${res.statusCode}]');
        _log.info('Body: $body');

        if (res.statusCode == 200) {
          final token = jsonDecode(body)['token'];
          ImmichToast.show(
            context: context,
            msg: 'auth_key_success'.tr(),
            toastType: ToastType.success,
          );
          Navigator.of(context).pop();
        } else {
          String message;
          try {
            message = jsonDecode(body)['message'];
          } catch (_) {
            message = 'Unknown error';
          }
          throw HttpException('HTTP ${res.statusCode}: $message');
        }
      } catch (e, s) {
        _log.severe('Key‑auth error', e, s);
        ImmichToast.show(
          context: context,
          msg: 'auth_key_failed'.tr(namedArgs: {'error': e.toString()}),
          toastType: ToastType.error,
          gravity: ToastGravity.TOP,
        );
      } finally {
        isLoading.value = false;
      }
    }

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
        builder: (context, constraints) => SingleChildScrollView(
          child: Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 300),
              child: AutofillGroup(
                child: Column(
                  children: [
                    SizedBox(height: constraints.maxHeight / 8),
                    Text(
                      isStepTwo.value
                          ? 'register_title'.tr()
                          : 'register_step1_title'.tr(),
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

                    if (!isStepTwo.value) ...[
                      TextFormField(
                        controller: keyController,
                        focusNode: keyFocus,
                        decoration:
                            roundedInputDecoration('register_key'.tr()),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                            RegExp(r'[A-NP-Za-np-z0-9]'),
                          ),
                        ],
                        textCapitalization: TextCapitalization.characters,
                        maxLength: 11,
                        buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                        textInputAction: TextInputAction.done,
                        onChanged: (value) {
                          final raw = value.replaceAll('-', '').toUpperCase();
                          final cleaned = raw.replaceAll(RegExp(r'[O]'), '');
                          final buffer = StringBuffer();
                          for (int i = 0; i < cleaned.length && buffer.length < 11; i++) {
                            if (i != 0 && i % 3 == 0) buffer.write('-');
                            if (buffer.length < 11) buffer.write(cleaned[i]);
                          }
                          final formatted = buffer.toString();
                          keyController.value = TextEditingValue(
                            text: formatted,
                            selection: TextSelection.collapsed(offset: formatted.length),
                          );
                          isKeyValid.value = formatted.length == 11;
                        },
                        onFieldSubmitted: (_) => handleStepOne(),
                      ),
                      const SizedBox(height: 18),
                      CustomStyledButton(
                        onPressed: isKeyValid.value ? handleStepOne : null,
                        label: 'next_button'.tr(),
                      ),
                    ],

                    if (isStepTwo.value) ...[
                      TextFormField(
                        controller: emailController,
                        focusNode: emailFocus,
                        decoration: roundedInputDecoration('email'.tr()),
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        onChanged: (_) => validateForm(),
                        onFieldSubmitted: (_) => passwordFocus.requestFocus(),
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: passwordController,
                        focusNode: passwordFocus,
                        obscureText: true,
                        decoration: roundedInputDecoration('password'.tr()),
                        textInputAction: TextInputAction.done,
                        onChanged: (_) => validateForm(),
                        onFieldSubmitted: (_) => authorizeByKey(),
                      ),
                      const SizedBox(height: 18),
                      CustomStyledButton(
                        onPressed: isFormValid.value ? authorizeByKey : null,
                        label: 'register_button'.tr(),
                        isLoading: isLoading.value,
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
