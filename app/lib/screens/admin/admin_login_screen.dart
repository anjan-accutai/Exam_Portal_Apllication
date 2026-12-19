import 'package:flutter/material.dart';
import '../../services/portal_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/responsive_shell.dart';
import '../../widgets/ui_kit.dart';

class AdminLoginScreen extends StatefulWidget {
  final PortalService portal;
  final VoidCallback onSwitchToStudent;

  const AdminLoginScreen({
    super.key,
    required this.portal,
    required this.onSwitchToStudent,
  });

  @override
  State<AdminLoginScreen> createState() => _AdminLoginScreenState();
}

class _AdminLoginScreenState extends State<AdminLoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _passCtrl = TextEditingController();
  bool _obscure = true;
  bool _loading = false;
  String _error = '';

  @override
  void dispose() {
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _error = '';
      _loading = true;
    });
    try {
      await widget.portal.adminLogin(_passCtrl.text);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveShell(
      title: widget.portal.examTitle,
      narrow: true,
      navItems: [
        NavActionItem(label: 'Student Login', onTap: widget.onSwitchToStudent),
      ],
      child: PortalCard(
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Admin Login', style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 6),
              const Text(
                'Enter the shared administrator passcode to manage students, questions, and exam results.',
                style: TextStyle(color: AppColors.muted),
              ),
              const SizedBox(height: 16),
              if (_error.isNotEmpty) AlertBanner(_error, variant: AlertVariant.danger),
              const Text('Admin Passcode', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              TextFormField(
                controller: _passCtrl,
                obscureText: _obscure,
                decoration: InputDecoration(
                  hintText: 'Enter admin passcode',
                  suffixIcon: IconButton(
                    icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility, size: 20),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Enter admin passcode' : null,
                onFieldSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 18),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
                onPressed: _loading ? null : _submit,
                child: Text(_loading ? 'Signing in...' : 'Sign In'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
