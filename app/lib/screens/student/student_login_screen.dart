import 'package:flutter/material.dart';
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
  final _dobCtrl = TextEditingController();
  bool _submitting = false;
  String _error = '';

  @override
  void dispose() {
    _studentIdCtrl.dispose();
    _dobCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDob() async {
    final parsedIso = parseDobToIso(_dobCtrl.text);
    final initial = (parsedIso != null ? DateTime.tryParse(parsedIso) : null) ?? DateTime(2012, 1, 1);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1980),
      lastDate: DateTime.now(),
    );
    if (picked != null) {
      _dobCtrl.text = formatDateAsDdMmYyyy(picked);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final isoDob = parseDobToIso(_dobCtrl.text);
    if (isoDob == null) {
      setState(() => _error = 'Enter a valid Date of Birth in DD/MM/YYYY format.');
      return;
    }
    setState(() {
      _error = '';
      _submitting = true;
    });
    try {
      await widget.portal.studentLogin(_studentIdCtrl.text, isoDob);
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
                'Sign in with your Student ID and Date of Birth to access your exam.',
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
              const Text('Date of Birth (DD/MM/YYYY)', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              TextFormField(
                controller: _dobCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [DobInputFormatter()],
                decoration: InputDecoration(
                  hintText: 'DD/MM/YYYY',
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.calendar_today_outlined, size: 20),
                    tooltip: 'Pick Date of Birth',
                    onPressed: _pickDob,
                  ),
                ),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) {
                    return 'Enter your Date of Birth';
                  }
                  if (parseDobToIso(v) == null) {
                    return 'Enter a valid date (DD/MM/YYYY)';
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
