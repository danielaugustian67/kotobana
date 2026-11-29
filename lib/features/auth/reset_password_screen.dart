import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/api/auth_api.dart';
import '../../core/theme/app_colors.dart';
import 'email_login_screen.dart' show authField;

/// Forgot password: send a code to the email, then set a new password with it. Pops the signed-in [AuthUser].
class ResetPasswordScreen extends StatefulWidget {
  const ResetPasswordScreen({super.key, required this.api, this.email = ''});
  final AuthApi api;
  final String email;

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.email);
  final _code = TextEditingController();
  final _password = TextEditingController();
  var _codeSent = false;
  var _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_codeSent) {
        final user = await widget.api.resetPassword(_email.text, _code.text, _password.text);
        if (mounted) Navigator.of(context).pop(user);
      } else {
        await widget.api.forgotPassword(_email.text);
        if (mounted) setState(() => _codeSent = true);
      }
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.lavender,
      appBar: AppBar(backgroundColor: Colors.transparent, foregroundColor: AppColors.plum, elevation: 0),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Reset password',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.notoSerifJp(fontSize: 32, fontWeight: FontWeight.w500, color: AppColors.plum),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _codeSent
                          ? 'If an account exists for ${_email.text.trim()}, we sent it a code.'
                          : "Enter your email and we'll send you a reset code.",
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 14, color: AppColors.plumSoft),
                    ),
                    const SizedBox(height: 24),
                    TextFormField(
                      controller: _email,
                      enabled: !_codeSent,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      decoration: authField('Email', Icons.mail_outline_rounded),
                      validator: (v) => v != null && RegExp(r'^\S+@\S+\.\S+$').hasMatch(v.trim())
                          ? null
                          : 'Enter a valid email address.',
                    ),
                    if (_codeSent) ...[
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _code,
                        keyboardType: TextInputType.number,
                        autofillHints: const [AutofillHints.oneTimeCode],
                        decoration: authField('Code', Icons.pin_outlined),
                        validator: (v) => v == null || v.trim().isEmpty ? 'Enter the code from the email.' : null,
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _password,
                        obscureText: true,
                        autofillHints: const [AutofillHints.newPassword],
                        onFieldSubmitted: (_) => _submit(),
                        decoration: authField('New password', Icons.lock_outline_rounded),
                        validator: (v) =>
                            v == null || v.length < 8 || v.length > 128 ? 'Password must be 8–128 characters.' : null,
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Color(0xFFB3261E), fontSize: 14),
                      ),
                    ],
                    const SizedBox(height: 24),
                    SizedBox(
                      height: 54,
                      child: FilledButton(
                        onPressed: _busy ? null : _submit,
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.plum,
                          foregroundColor: Colors.white,
                          shape: const StadiumBorder(),
                          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
                        ),
                        child: _busy
                            ? const SizedBox.square(
                                dimension: 22,
                                child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                              )
                            : Text(_codeSent ? 'Set new password' : 'Send code'),
                      ),
                    ),
                    if (_codeSent)
                      TextButton(
                        onPressed: _busy ? null : () => setState(() => _codeSent = false),
                        style: TextButton.styleFrom(foregroundColor: AppColors.plumSoft),
                        child: const Text('Use a different email'),
                      ),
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
