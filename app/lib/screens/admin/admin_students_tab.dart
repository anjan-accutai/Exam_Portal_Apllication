import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/portal_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/formatters.dart';
import '../../widgets/ui_kit.dart';

class AdminStudentsTab extends StatefulWidget {
  final PortalService portal;

  const AdminStudentsTab({super.key, required this.portal});

  @override
  State<AdminStudentsTab> createState() => _AdminStudentsTabState();
}

class _AdminStudentsTabState extends State<AdminStudentsTab> {
  static const List<String> _defaultClasses = [
    'Class 5',
    'Class 6',
    'Class 7',
    'Class 8',
    'Class 9',
    'Class 10',
    'Class 11',
    'Class 12',
  ];
  static const List<String> _boards = ['ICSE', 'CBSE'];

  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _dobCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();
  String? _selectedClass;
  String? _selectedBoard;

  List<Map<String, dynamic>> _students = [];
  bool _loading = true;
  bool _saving = false;
  String _busyStatusId = '';
  String _classFilter = 'ALL';
  String _enrollmentFilter = 'ALL';
  String _error = '';
  String _msg = '';

  @override
  void initState() {
    super.initState();
    _loadStudents();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _dobCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadStudents() async {
    setState(() {
      _loading = _students.isEmpty;
      _error = '';
    });
    try {
      final list = await widget.portal.getStudents();
      if (mounted) setState(() => _students = list);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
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

  Future<void> _addStudent() async {
    if (!_formKey.currentState!.validate()) return;
    final isoDob = parseDobToIso(_dobCtrl.text);
    if (isoDob == null) {
      setState(() => _error = 'Please enter a valid Date of Birth (DD/MM/YYYY).');
      return;
    }
    setState(() {
      _error = '';
      _msg = '';
      _saving = true;
    });
    try {
      final res = await widget.portal.createStudent(
        name: _nameCtrl.text,
        email: _emailCtrl.text,
        phone: _phoneCtrl.text,
        dob: isoDob,
        className: _selectedClass ?? '',
        board: _selectedBoard ?? '',
      );
      if (!mounted) return;
      setState(() {
        _msg =
            'Added student ${_nameCtrl.text.trim()} — Generated Student ID: ${res['student_id']}';
        _selectedClass = null;
        _selectedBoard = null;
      });
      _nameCtrl.clear();
      _emailCtrl.clear();
      _phoneCtrl.clear();
      _dobCtrl.clear();
      await _loadStudents();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _toggleStatus(Map<String, dynamic> s) async {
    final sid = s['student_id'].toString();
    final nextActive = !(s['is_active'] == true);
    setState(() {
      _busyStatusId = sid;
      _error = '';
      _msg = '';
    });
    try {
      await widget.portal.toggleStudentStatus(sid, nextActive);
      if (!mounted) return;
      setState(() {
        _msg =
            '${s['name']} ($sid) marked as ${nextActive ? 'Currently Studying' : 'Left Institute'}.';
      });
      await _loadStudents();
    } catch (e) {
      if (mounted) {
        final msg = e.toString();
        setState(() => _error = msg);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      }
    } finally {
      if (mounted) setState(() => _busyStatusId = '');
    }
  }

  Future<void> _deleteStudent(String sid) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Student?'),
        content: Text('Delete student $sid and any associated attempts?'),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.portal.deleteStudent(sid);
      if (!mounted) return;
      setState(() => _msg = 'Student $sid removed.');
      await _loadStudents();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final classOptions = extractSortedClasses(_students);
    final filtered = _students.where((s) {
      if (!matchesStudentQuery(s, _searchCtrl.text)) return false;
      if (_classFilter != 'ALL' && (s['class_name']?.toString().trim() ?? '') != _classFilter) {
        return false;
      }
      if (_enrollmentFilter == 'STUDYING' && s['is_active'] != true) return false;
      if (_enrollmentFilter == 'LEFT' && s['is_active'] == true) return false;
      return true;
    }).toList();

    return Column(
      children: [
        PortalCard(
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Manage Students', style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 4),
                const Text(
                  'All 6 fields are required. Student ID is auto-generated starting with 1050 followed by 6 unique digits.',
                  style: TextStyle(color: AppColors.muted),
                ),
                const SizedBox(height: 12),
                if (_error.isNotEmpty) AlertBanner(_error, variant: AlertVariant.danger),
                if (_msg.isNotEmpty) AlertBanner(_msg, variant: AlertVariant.success),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final twoCol = constraints.maxWidth >= 600;
                    final w = twoCol ? (constraints.maxWidth - 12) / 2 : constraints.maxWidth;
                    return Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        SizedBox(
                          width: w,
                          child: TextFormField(
                            controller: _nameCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Full Name',
                              hintText: 'e.g., Priya Nair',
                            ),
                            validator: (v) =>
                                (v == null || v.trim().isEmpty) ? 'Required' : null,
                          ),
                        ),
                        SizedBox(
                          width: w,
                          child: TextFormField(
                            controller: _emailCtrl,
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(
                              labelText: 'Email',
                              hintText: 'e.g., priya@example.com',
                            ),
                            validator: (v) =>
                                (v == null || v.trim().isEmpty) ? 'Required' : null,
                          ),
                        ),
                        SizedBox(
                          width: w,
                          child: TextFormField(
                            key: const ValueKey('student_phone_field'),
                            controller: _phoneCtrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(10),
                            ],
                            decoration: const InputDecoration(
                              labelText: 'Phone Number',
                              hintText: 'e.g., 9876543210',
                            ),
                            validator: (v) {
                              final val = (v ?? '').trim();
                              if (val.isEmpty) return 'Required';
                              if (!RegExp(r'^\d{10}$').hasMatch(val)) {
                                return 'Enter 10 digits';
                              }
                              return null;
                            },
                          ),
                        ),
                        SizedBox(
                          width: w,
                          child: TextFormField(
                            controller: _dobCtrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: [DobInputFormatter()],
                            decoration: InputDecoration(
                              labelText: 'Date of Birth (DD/MM/YYYY)',
                              hintText: 'DD/MM/YYYY',
                              suffixIcon: IconButton(
                                icon: const Icon(Icons.calendar_today_outlined, size: 18),
                                onPressed: _pickDob,
                              ),
                            ),
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) return 'Required';
                              if (parseDobToIso(v) == null) return 'Use DD/MM/YYYY';
                              return null;
                            },
                          ),
                        ),
                        SizedBox(
                          width: w,
                          child: DropdownButtonFormField<String>(
                            value: _selectedClass != null &&
                                    _defaultClasses.contains(_selectedClass)
                                ? _selectedClass
                                : null,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Class',
                              hintText: 'Select Class',
                            ),
                            items: _defaultClasses
                                .map((c) => DropdownMenuItem(
                                      value: c,
                                      child: Text(c, overflow: TextOverflow.ellipsis),
                                    ))
                                .toList(),
                            onChanged: (v) => setState(() => _selectedClass = v),
                            validator: (v) =>
                                (v == null || v.trim().isEmpty) ? 'Required' : null,
                          ),
                        ),
                        SizedBox(
                          width: w,
                          child: DropdownButtonFormField<String>(
                            value: _selectedBoard != null && _boards.contains(_selectedBoard)
                                ? _selectedBoard
                                : null,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Board',
                              hintText: 'Select Board',
                            ),
                            items: _boards
                                .map((b) => DropdownMenuItem(
                                      value: b,
                                      child: Text(b, overflow: TextOverflow.ellipsis),
                                    ))
                                .toList(),
                            onChanged: (v) => setState(() => _selectedBoard = v),
                            validator: (v) =>
                                (v == null || v.trim().isEmpty) ? 'Required' : null,
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 14),
                ElevatedButton(
                  onPressed: _saving ? null : _addStudent,
                  child: Text(_saving ? 'Adding...' : 'Add Student'),
                ),
              ],
            ),
          ),
        ),
        PortalCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Registered Students (${filtered.length})',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 250),
                        child: TextField(
                          key: const ValueKey('student_search_field'),
                          controller: _searchCtrl,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            labelText: 'Search Student',
                            hintText: 'Name, ID, phone, or email',
                            suffixIcon: _searchCtrl.text.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: 'Clear search',
                                    icon: const Icon(Icons.clear, size: 18),
                                    onPressed: () => setState(() => _searchCtrl.clear()),
                                  ),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 160,
                        child: DropdownButtonFormField<String>(
                          value: classOptions.contains(_classFilter) ? _classFilter : 'ALL',
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Class'),
                          items: [
                            const DropdownMenuItem(value: 'ALL', child: Text('All Classes', overflow: TextOverflow.ellipsis)),
                            ...classOptions.map((c) => DropdownMenuItem(value: c, child: Text(c, overflow: TextOverflow.ellipsis))),
                          ],
                          onChanged: (v) => setState(() => _classFilter = v ?? 'ALL'),
                        ),
                      ),
                      SizedBox(
                        width: 175,
                        child: DropdownButtonFormField<String>(
                          value: _enrollmentFilter,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Institute Status'),
                          items: const [
                            DropdownMenuItem(value: 'ALL', child: Text('All Students', overflow: TextOverflow.ellipsis)),
                            DropdownMenuItem(value: 'STUDYING', child: Text('Currently Studying', overflow: TextOverflow.ellipsis)),
                            DropdownMenuItem(value: 'LEFT', child: Text('Left Institute', overflow: TextOverflow.ellipsis)),
                          ],
                          onChanged: (v) => setState(() => _enrollmentFilter = v ?? 'ALL'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_loading)
                const Center(child: CircularProgressIndicator())
              else if (filtered.isEmpty)
                const Text('No students found.', style: TextStyle(color: AppColors.muted))
              else
                LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth >= 860) {
                      return PortalDataTable(
                        columns: const [
                          DataColumn(label: Text('Student ID')),
                          DataColumn(label: Text('Name')),
                          DataColumn(label: Text('Email')),
                          DataColumn(label: Text('Number')),
                          DataColumn(label: Text('Date of Birth')),
                          DataColumn(label: Text('Class')),
                          DataColumn(label: Text('Board')),
                          DataColumn(label: Text('Institute Status')),
                          DataColumn(label: Text('Exam Status')),
                          DataColumn(label: Text('Action')),
                        ],
                        rows: filtered.map((s) {
                          final sid = s['student_id'].toString();
                          final isActive = s['is_active'] == true;
                          return DataRow(
                            cells: [
                              DataCell(SelectableText(
                                sid,
                                style: const TextStyle(fontFamily: 'monospace'),
                              )),
                              DataCell(Text(s['name']?.toString() ?? '')),
                              DataCell(Text((s['email']?.toString() ?? '').isEmpty ? '-' : s['email'].toString())),
                              DataCell(Text((s['phone']?.toString() ?? '').isEmpty ? '-' : s['phone'].toString())),
                              DataCell(Text(formatDobDisplay(s['dob']?.toString()))),
                              DataCell(Text((s['class_name']?.toString() ?? '').isEmpty ? '-' : s['class_name'].toString())),
                              DataCell(Text((s['board']?.toString() ?? '').isEmpty ? '-' : s['board'].toString())),
                              DataCell(InkWell(
                                onTap: _busyStatusId == sid ? null : () => _toggleStatus(s),
                                borderRadius: BorderRadius.circular(999),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Switch(
                                      value: isActive,
                                      onChanged: _busyStatusId == sid ? null : (_) => _toggleStatus(s),
                                    ),
                                    StatusBadge(
                                      isActive ? 'Studying' : 'Left Institute',
                                      variant: isActive ? BadgeVariant.success : BadgeVariant.danger,
                                    ),
                                  ],
                                ),
                              )),
                              DataCell(_buildExamStatusBadge(s)),
                              DataCell(
                                OutlinedButton(
                                  onPressed: () => _deleteStudent(sid),
                                  child: const Text('Delete', style: TextStyle(color: AppColors.danger)),
                                ),
                              ),
                            ],
                          );
                        }).toList(),
                      );
                    }

                    return Column(
                      children: filtered.map((s) {
                        final sid = s['student_id'].toString();
                        final isActive = s['is_active'] == true;
                        return Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceAlt,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Wrap(
                            spacing: 12,
                            runSpacing: 8,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${s['name']} · $sid',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${s['class_name']} (${s['board']}) · DOB: ${formatDobDisplay(s['dob']?.toString())} · Phone: ${s['phone']} · ${s['email']}',
                                    style: const TextStyle(fontSize: 13, color: AppColors.muted),
                                  ),
                                ],
                              ),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  _buildExamStatusBadge(s),
                                  Switch(
                                    value: isActive,
                                    onChanged: _busyStatusId == sid ? null : (_) => _toggleStatus(s),
                                  ),
                                  Text(
                                    isActive ? 'Studying' : 'Left',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: isActive ? AppColors.success : AppColors.danger,
                                    ),
                                  ),
                                  OutlinedButton(
                                    onPressed: () => _deleteStudent(sid),
                                    child: const Text('Delete', style: TextStyle(color: AppColors.danger)),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    );
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }

  StatusBadge _buildExamStatusBadge(Map<String, dynamic> s) {
    final attemptStatus = s['attempt_status']?.toString() ?? 'pending';
    final completedCnt = s['completed_count'] as int? ?? 0;
    final assignedCnt = (s['assigned_exams'] as List? ?? []).length;
    return StatusBadge(
      attemptStatus == 'in_progress'
          ? 'In Progress'
          : assignedCnt > 0
              ? '$assignedCnt Assigned'
              : completedCnt > 0
                  ? '$completedCnt Completed'
                  : 'No Exam',
      variant: attemptStatus == 'in_progress'
          ? BadgeVariant.warning
          : assignedCnt > 0 || completedCnt > 0
              ? BadgeVariant.success
              : BadgeVariant.neutral,
    );
  }
}
