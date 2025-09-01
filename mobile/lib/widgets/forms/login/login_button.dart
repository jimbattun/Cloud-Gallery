import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Единый цвет фона для любой темы
const _kLoginBg = Color(0xFFFF4B22); // #FF4B22

class LoginButton extends StatelessWidget {
  const LoginButton({super.key, required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: _kLoginBg,   // всегда #FF4B22
        foregroundColor: Colors.white, // текст всегда белый
        padding: const EdgeInsets.symmetric(vertical: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        elevation: 0,
      ),
      child: const Text(
        'login_button',
        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
      ).tr(),
    );
  }
}
