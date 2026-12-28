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
          label: 'Log out',
          isDestructive: true,
          onTap: () => widget.portal.adminLogout(),
        ),
      ],
      child: body,
    );
  }
}
