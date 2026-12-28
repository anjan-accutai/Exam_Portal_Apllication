import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/portal_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/formatters.dart';
import '../../widgets/responsive_shell.dart';
import '../../widgets/ui_kit.dart';

class StudentLoginScreen extends StatefulWidget {
  final PortalService portal;
  final String externalError;
  final VoidCallback onSwitchToAdmin;

  const StudentLoginScreen({
    super.key,
    required this.portal,
    this.externalError = '',
    required this.onSwitchToAdmin,
  });

  @override
  State<StudentLoginScreen> createState() => _StudentLoginScreenState();
}

class _StudentLoginScreenState extends State<StudentLoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _studentIdCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _obscurePassword = true;
  bool _submitting = false;
  String _error = '';

  @override
  void dispose() {
    _studentIdCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final isoPasswordDob = parseCompactDobToIso(_passwordCtrl.text);
    if (isoPasswordDob == null) {
      setState(() => _error = 'Enter your 8-digit password with no spaces or special characters.');
      return;
    }
    setState(() {
      _error = '';
      _submitting = true;
    });
    try {
      await widget.portal.studentLogin(_studentIdCtrl.text, isoPasswordDob);
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString());
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final displayError = _error.isNotEmpty ? _error : widget.externalError;
    return ResponsiveShell(
      title: widget.portal.examTitle,
      narrow: true,
      navItems: [
        NavActionItem(label: 'Admin', onTap: widget.onSwitchToAdmin),
      ],
      child: PortalCard(
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Student Login', style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 6),
              const Text(
                'Sign in with your Student ID and Password to access your exam.',
                style: TextStyle(color: AppColors.muted),
              ),
              const SizedBox(height: 16),
              if (displayError.isNotEmpty)
                AlertBanner(displayError, variant: AlertVariant.danger),
              const Text('Student ID', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              TextFormField(
                controller: _studentIdCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(hintText: 'e.g., 1050123456'),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Enter your Student ID' : null,
                onFieldSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 14),
              const Text('Password', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              TextFormField(
                controller: _passwordCtrl,
                obscureText: _obscurePassword,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(8),
                ],
                decoration: InputDecoration(
                  hintText: 'Enter your password',
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePassword ? Icons.visibility_off : Icons.visibility,
                      size: 20,
                    ),
                    tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                    onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                  ),
                ),
                validator: (v) {
                  if (v == null || v.isEmpty) {
                    return 'Enter your password';
                  }
                  if (parseCompactDobToIso(v) == null) {
                    return 'Enter 8 digits only (no spaces, / or .)';
                  }
                  return null;
                },
                onFieldSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 18),
              ElevatedButton(
                onPressed: _submitting ? null : _submit,
                child: Text(_submitting ? 'Signing in...' : 'Continue'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
