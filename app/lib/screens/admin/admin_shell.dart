import 'package:flutter/material.dart';
import '../../services/portal_service.dart';
import '../../widgets/responsive_shell.dart';
import 'admin_dashboard_tab.dart';
import 'admin_exams_tab.dart';
import 'admin_questions_tab.dart';
import 'admin_students_tab.dart';

class AdminShell extends StatefulWidget {
  final PortalService portal;

  const AdminShell({super.key, required this.portal});

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  int _tabIndex = 0;

  Future<void> _showChangePasscodeDialog() async {
    final ctrl = TextEditingController();
    String err = '';
    bool saving = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('Change Admin Passcode'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Enter a new passcode (minimum 4 characters).'),
              const SizedBox(height: 10),
              TextField(
                controller: ctrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'New Passcode'),
              ),
              if (err.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(err, style: const TextStyle(color: Colors.red, fontSize: 13)),
              ],
            ],
          ),
          actions: [
            OutlinedButton(
              onPressed: saving ? null : () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      setDlgState(() {
                        err = '';
                        saving = true;
                      });
                      try {
                        await widget.portal.updateAdminPasscode(ctrl.text);
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Admin passcode updated.')),
                          );
                        }
                      } catch (e) {
                        setDlgState(() {
                          err = e.toString();
                          saving = false;
                        });
                      }
                    },
              child: Text(saving ? 'Saving...' : 'Save Passcode'),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final body = switch (_tabIndex) {
      0 => AdminDashboardTab(
          portal: widget.portal,
          onNavigateTab: (idx) => setState(() => _tabIndex = idx),
        ),
      1 => AdminStudentsTab(portal: widget.portal),
      2 => AdminExamsTab(portal: widget.portal),
      _ => AdminQuestionsTab(portal: widget.portal),
    };

    return ResponsiveShell(
      title: '${widget.portal.examTitle} (Admin)',
      navItems: [
        NavActionItem(
          label: 'Results',
          isSelected: _tabIndex == 0,
          onTap: () => setState(() => _tabIndex = 0),
        ),
        NavActionItem(
          label: 'Students',
          isSelected: _tabIndex == 1,
          onTap: () => setState(() => _tabIndex = 1),
        ),
        NavActionItem(
          label: 'Exams',
          isSelected: _tabIndex == 2,
          onTap: () => setState(() => _tabIndex = 2),
        ),
        NavActionItem(
          label: 'Question Bank',
          isSelected: _tabIndex == 3,
          onTap: () => setState(() => _tabIndex = 3),
        ),
        NavActionItem(
          label: 'Passcode',
          onTap: _showChangePasscodeDialog,
        ),
        NavActionItem(
          label: 'Log out',
          isDestructive: true,
          onTap: () => widget.portal.adminLogout(),
        ),
      ],
      child: body,
    );
  }
}
