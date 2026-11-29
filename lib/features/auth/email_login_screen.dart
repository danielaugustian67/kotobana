import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/api/auth_api.dart';
import '../../core/theme/app_colors.dart';
import 'reset_password_screen.dart';

/// Email log in / sign up. Pops with the signed-in [AuthUser].
class EmailLoginScreen extends StatefulWidget {
  const EmailLoginScreen({super.key, required this.api});
  final AuthApi api;

  @override
  State<EmailLoginScreen> createState() => _EmailLoginScreenState();
}

class _EmailLoginScreenState extends State<EmailLoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  var _signUp = false;
  var _busy = false;
  var _hidePassword = true;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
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
      final user = _signUp
          ? await widget.api.register(_email.text, _password.text)
          : await widget.api.login(_email.text, _password.text);
      if (mounted) Navigator.of(context).pop(user);
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forgot() async {
    final user = await Navigator.of(context).push<AuthUser>(
      MaterialPageRoute(
        builder: (_) => ResetPasswordScreen(api: widget.api, email: _email.text.trim()),
      ),
    );
    if (user != null && mounted) Navigator.of(context).pop(user);
  }

  @override
  Widget build(BuildContext context) {
    final title = _signUp ? 'Create account' : 'Log in';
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
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        style: GoogleFonts.notoSerifJp(
                          fontSize: 32,
                          fontWeight: FontWeight.w500,
                          color: AppColors.plum,
                        ),
                      ),
                      const SizedBox(height: 28),
                      TextFormField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.email],
                        decoration: authField('Email', Icons.mail_outline_rounded),
                        validator: (v) => v != null && RegExp(r'^\S+@\S+\.\S+$').hasMatch(v.trim())
                            ? null
                            : 'Enter a valid email address.',
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _password,
                        obscureText: _hidePassword,
                        textInputAction: TextInputAction.done,
                        autofillHints: [_signUp ? AutofillHints.newPassword : AutofillHints.password],
                        onFieldSubmitted: (_) => _submit(),
                        decoration: authField('Password', Icons.lock_outline_rounded).copyWith(
                          suffixIcon: IconButton(
                            tooltip: _hidePassword ? 'Show password' : 'Hide password',
                            icon: Icon(_hidePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                            onPressed: () => setState(() => _hidePassword = !_hidePassword),
                          ),
                        ),
                        validator: (v) => _signUp && (v == null || v.length < 8 || v.length > 128)
                            ? 'Password must be 8–128 characters.'
                            : (v == null || v.isEmpty ? 'Enter your password.' : null),
                      ),
                      if (!_signUp)
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: _busy ? null : _forgot,
                            style: TextButton.styleFrom(foregroundColor: AppColors.plumSoft),
                            child: const Text('Forgot password?'),
                          ),
                        ),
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
                              : Text(title),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                _signUp = !_signUp;
                                _error = null;
                              }),
                        style: TextButton.styleFrom(foregroundColor: AppColors.plumSoft),
                        child: Text(_signUp ? 'Already have an account? Log in' : 'New here? Create an account'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Text field look shared by the auth screens.
InputDecoration authField(String label, IconData icon) => InputDecoration(
  labelText: label,
  prefixIcon: Icon(icon),
  filled: true,
  fillColor: Colors.white.withValues(alpha: 0.85),
  border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(16)), borderSide: BorderSide.none),
);
