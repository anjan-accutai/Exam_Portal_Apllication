import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'config/supabase_config.dart';
import 'screens/admin/admin_login_screen.dart';
import 'screens/admin/admin_shell.dart';
import 'screens/student/exam_screen.dart';
import 'screens/student/guidelines_screen.dart';
import 'screens/student/pending_screen.dart';
import 'screens/student/result_screen.dart';
import 'screens/student/student_login_screen.dart';
import 'services/portal_service.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  String? startupError;
  PortalService? portal;
  try {
    await Supabase.initialize(
      url: SupabaseConfig.url,
      anonKey: SupabaseConfig.publishableKey,
    );

    portal = PortalService();
    await portal.init();
  } catch (e) {
    startupError = e.toString();
  }

  runApp(AccutaiExamPortalApp(portal: portal, startupError: startupError));
}

class AccutaiExamPortalApp extends StatelessWidget {
  final PortalService? portal;
  final String? startupError;

  const AccutaiExamPortalApp({
    super.key,
    required this.portal,
    this.startupError,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Accutai Exam Portal',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(),
      home: portal != null && startupError == null
          ? _PortalRoot(portal: portal!)
          : _StartupErrorScreen(error: startupError ?? 'Initialization failed.'),
    );
  }
}

class _StartupErrorScreen extends StatelessWidget {
  final String error;

  const _StartupErrorScreen({required this.error});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline, size: 48, color: Colors.red),
                const SizedBox(height: 12),
                Text(
                  'Unable to start Accutai Exam Portal',
                  style: Theme.of(context).textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  error,
                  style: Theme.of(context).textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PortalRoot extends StatefulWidget {
  final PortalService portal;

  const _PortalRoot({required this.portal});

  @override
  State<_PortalRoot> createState() => _PortalRootState();
}

class _PortalRootState extends State<_PortalRoot> {
  bool _adminMode = false;
  Map<String, dynamic>? _selectedExamForGuidelines;

  @override
  void initState() {
    super.initState();
    widget.portal.addListener(_onPortalChanged);
    if (widget.portal.isAdminAuthenticated && !widget.portal.isStudentAuthenticated) {
      _adminMode = true;
    }
  }

  @override
  void dispose() {
    widget.portal.removeListener(_onPortalChanged);
    super.dispose();
  }

  void _onPortalChanged() {
    if (!mounted) return;
    final st = widget.portal.studentSession?['state'];
    if (st == 'in_progress' || !widget.portal.isStudentAuthenticated) {
      _selectedExamForGuidelines = null;
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.portal.initialized) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (_adminMode) {
      if (widget.portal.isAdminAuthenticated) {
        return AdminShell(portal: widget.portal);
      }
      return AdminLoginScreen(
        portal: widget.portal,
        onSwitchToStudent: () => setState(() => _adminMode = false),
      );
    }

    if (!widget.portal.isStudentAuthenticated) {
      return StudentLoginScreen(
        portal: widget.portal,
        onSwitchToAdmin: () => setState(() => _adminMode = true),
      );
    }

    final session = widget.portal.studentSession!;
    final state = session['state']?.toString() ?? 'no_exam';

    if (state == 'in_progress') {
      return ExamScreen(portal: widget.portal);
    }
    if (widget.portal.viewingResult != null) {
      return ResultScreen(portal: widget.portal);
    }
    if (_selectedExamForGuidelines != null) {
      return GuidelinesScreen(
        portal: widget.portal,
        selectedExam: _selectedExamForGuidelines!,
        onBack: () => setState(() => _selectedExamForGuidelines = null),
      );
    }
    return PendingScreen(
      portal: widget.portal,
      onOpenGuidelines: (exam) => setState(() => _selectedExamForGuidelines = exam),
    );
  }
}
