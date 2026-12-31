import 'package:flutter/material.dart';
import '../../services/csv_helper.dart';
import '../../services/file_saver.dart';
import '../../services/pdf_generator.dart';
import '../../services/portal_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/formatters.dart';
import '../../widgets/ui_kit.dart';

class AdminDashboardTab extends StatefulWidget {
  final PortalService portal;
  final void Function(int tabIndex) onNavigateTab;

  const AdminDashboardTab({
    super.key,
    required this.portal,
    required this.onNavigateTab,
  });

  @override
  State<AdminDashboardTab> createState() => _AdminDashboardTabState();
}

class _AdminDashboardTabState extends State<AdminDashboardTab> {
  Map<String, dynamic>? _data;
  Map<String, dynamic>? _historyData;
  String _selectedHistoryId = '';
  final Set<int> _expandedAttemptIds = {};
  bool _loading = true;
  bool _loadingHistory = false;
  String _busyStatusId = '';
  String _error = '';
  String _flash = '';

  String _classFilter = 'ALL';
  String _examFilter = 'ALL';
  String _enrollmentFilter = 'ALL';
  final _nameSearchCtrl = TextEditingController();
  final _phoneSearchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadDashboard();
  }

  @override
  void dispose() {
    _nameSearchCtrl.dispose();
    _phoneSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadDashboard() async {
    setState(() {
      _loading = _data == null;
      _error = '';
    });
    try {
      final res = await widget.portal.getAdminDashboard();
      if (mounted) setState(() => _data = res);
    } catch (e) {
      if (mounted) {
        final msg = e.toString();
        setState(() => _error = msg);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadHistory(String studentId) async {
    setState(() {
      _selectedHistoryId = studentId;
      _loadingHistory = true;
      _error = '';
      _expandedAttemptIds.clear();
    });
    try {
      final res = await widget.portal.getAdminStudentHistory(studentId);
      if (mounted) setState(() => _historyData = res);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _historyData = null;
        });
      }
    } finally {
      if (mounted) setState(() => _loadingHistory = false);
    }
  }

  Future<void> _exportCsv(List<Map<String, dynamic>> attempts) async {
    try {
      final bytes = CsvHelper.buildResultsCsv(
        attempts,
        classFilter: _classFilter,
        examFilter: _examFilter,
      );
      await FileSaver.saveAndOpen(bytes, 'exam_results.csv', openAfterSave: false);
      if (mounted) setState(() => _flash = 'Exported exam_results.csv.');
    } catch (e) {
      if (mounted) {
        final msg = e.toString();
        setState(() => _error = msg);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      }
    }
  }

  Future<void> _downloadAttemptPdf(int attemptId, {required bool isPaper}) async {
    try {
      final res = await widget.portal.getAdminAttemptDetail(attemptId);
      final result = Map<String, dynamic>.from(res['result'] as Map);
      final bytes = isPaper
          ? await PdfGenerator.generateExamPaperPdf(result)
          : await PdfGenerator.generateResultPdf(result);
      final prefix = isPaper ? 'exam_paper' : 'exam_result';
      await FileSaver.saveAndOpen(
        bytes,
        '${prefix}_${result['student_id']}_attempt${result['attempt_number'] ?? 1}.pdf',
      );
    } catch (e) {
      if (mounted) {
        final msg = e.toString();
        setState(() => _error = msg);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      }
    }
  }

  Future<void> _deleteAttempt(int attemptId, String studentId, String examName) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Exam Record?'),
        content: Text(
          'Delete exam record (#$attemptId - $examName) for $studentId? This permanently removes this stored result.',
        ),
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
      await widget.portal.resetAttempt(attemptId);
      if (!mounted) return;
      setState(() => _flash = 'Deleted exam attempt #$attemptId for $studentId.');
      await _loadDashboard();
      if (mounted && _selectedHistoryId == studentId) await _loadHistory(studentId);
    } catch (e) {
      if (mounted) {
        final msg = e.toString();
        setState(() => _error = msg);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      }
    }
  }

  Future<void> _toggleStudentStatus(Map<String, dynamic> record) async {
    final sid = record['student_id'].toString();
    final nextActive = !(record['is_active'] == true);
    setState(() {
      _busyStatusId = sid;
      _error = '';
      _flash = '';
    });
    try {
      await widget.portal.toggleStudentStatus(sid, nextActive);
      if (!mounted) return;
      setState(() {
        _flash =
            '${record['name']} ($sid) marked as ${nextActive ? 'Currently Studying' : 'Left Institute'}.';
      });
      await _loadDashboard();
      if (mounted && _selectedHistoryId == sid) await _loadHistory(sid);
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

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const PortalCard(child: Center(child: CircularProgressIndicator()));
    }

    final data = _data ?? {};
    final attempts = (data['attempts'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final records = (data['records'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final violations = (data['violation_logs'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final examNames = (data['exam_names'] as List? ?? []).map((e) => e.toString()).toList();
    final statsRaw = Map<String, dynamic>.from((data['stats'] as Map?) ?? {});

    final classOptions = extractSortedClasses(records);
    final nameQ = _nameSearchCtrl.text;
    final phoneQ = _phoneSearchCtrl.text;
    final hasLookup = nameQ.trim().isNotEmpty || phoneQ.trim().isNotEmpty;

    final filteredAttempts = attempts.where((a) {
      if (_classFilter != 'ALL' && (a['class_name']?.toString().trim() ?? '') != _classFilter) {
        return false;
      }
      if (_examFilter != 'ALL' && (a['exam_name']?.toString() ?? '') != _examFilter) {
        return false;
      }
      if (_enrollmentFilter == 'STUDYING' && a['student_is_active'] != true) return false;
      if (_enrollmentFilter == 'LEFT' && a['student_is_active'] == true) return false;
      return matchesStudentFilter(a, nameQ, phoneQ);
    }).toList();

    final filteredRecords = records.where((r) {
      if (_classFilter != 'ALL' && (r['class_name']?.toString().trim() ?? '') != _classFilter) {
        return false;
      }
      if (_enrollmentFilter == 'STUDYING' && r['is_active'] != true) return false;
      if (_enrollmentFilter == 'LEFT' && r['is_active'] == true) return false;
      return matchesStudentFilter(r, nameQ, phoneQ);
    }).toList();

    final filteredViolations = violations.where((v) {
      if (_classFilter != 'ALL' && (v['class_name']?.toString().trim() ?? '') != _classFilter) {
        return false;
      }
      if (_examFilter != 'ALL' && (v['exam_name']?.toString() ?? '') != _examFilter) {
        return false;
      }
      return matchesStudentFilter(v, nameQ, phoneQ);
    }).toList();

    final matchedLookup = hasLookup
        ? records.where((r) => matchesStudentFilter(r, nameQ, phoneQ)).toList()
        : <Map<String, dynamic>>[];

    final classRecords = records
        .where((r) => _classFilter == 'ALL' || (r['class_name']?.toString().trim() ?? '') == _classFilter)
        .toList();
    final pendingCnt = classRecords.where((r) => r['status'] == 'pending').length;
    final inProgressCnt = classRecords.where((r) => r['status'] == 'in_progress').length;
    final submittedScores = filteredAttempts
        .where((a) => a['status'] == 'submitted' && a['score'] != null)
        .map((a) => (a['score'] as num).toDouble())
        .toList();
    final avgScore = submittedScores.isEmpty
        ? '0.0'
        : (submittedScores.reduce((a, b) => a + b) / submittedScores.length).toStringAsFixed(1);

    return Column(
      children: [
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
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Admin Dashboard', style: Theme.of(context).textTheme.headlineSmall),
                      const SizedBox(height: 4),
                      const Text(
                        'Search students, inspect complete exam history, results, and past exam papers.',
                        style: TextStyle(color: AppColors.muted),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _loadDashboard,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: const Text('Refresh'),
                      ),
                      ElevatedButton.icon(
                        onPressed: () => _exportCsv(attempts),
                        icon: const Icon(Icons.download, size: 18),
                        label: const Text('Export Results CSV'),
                      ),
                      OutlinedButton(
                        onPressed: () => widget.onNavigateTab(2),
                        child: const Text('Configure Exams'),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_flash.isNotEmpty) AlertBanner(_flash, variant: AlertVariant.success),
              if (_error.isNotEmpty) AlertBanner(_error, variant: AlertVariant.danger),
              if ((statsRaw['active_questions'] as int? ?? 0) == 0)
                AlertBanner(
                  'No active questions uploaded yet. Upload questions via Excel in the Question Bank tab.',
                  variant: AlertVariant.warning,
                ),
              if (!_loadingHistory && _historyData == null && !hasLookup) ...[
                const SizedBox(height: 6),
                StatGrid(
                  items: [
                    StatBox(label: 'Students', value: '${classRecords.length}'),
                    StatBox(label: 'Submitted Exams', value: '${submittedScores.length}'),
                    StatBox(label: 'In Progress', value: '$inProgressCnt'),
                    StatBox(label: 'Pending Assigned', value: '$pendingCnt'),
                    StatBox(label: 'Average Score', value: avgScore),
                  ],
                ),
              ],
            ],
          ),
        ),

        // Filters & Student Lookup
        PortalCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Filter & Student Lookup', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  SizedBox(
                    width: 240,
                    child: TextField(
                      controller: _nameSearchCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Search Name or ID',
                        prefixIcon: Icon(Icons.search, size: 18),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 200,
                    child: TextField(
                      controller: _phoneSearchCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Search Phone',
                        prefixIcon: Icon(Icons.phone_outlined, size: 18),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 170,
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
                    width: 200,
                    child: DropdownButtonFormField<String>(
                      value: examNames.contains(_examFilter) ? _examFilter : 'ALL',
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Exam Name'),
                      items: [
                        const DropdownMenuItem(value: 'ALL', child: Text('All Exams', overflow: TextOverflow.ellipsis)),
                        ...examNames.map((e) => DropdownMenuItem(value: e, child: Text(e, overflow: TextOverflow.ellipsis))),
                      ],
                      onChanged: (v) => setState(() => _examFilter = v ?? 'ALL'),
                    ),
                  ),
                  SizedBox(
                    width: 180,
                    child: DropdownButtonFormField<String>(
                      value: _enrollmentFilter,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Status'),
                      items: const [
                        DropdownMenuItem(value: 'ALL', child: Text('All Students', overflow: TextOverflow.ellipsis)),
                        DropdownMenuItem(value: 'STUDYING', child: Text('Currently Studying', overflow: TextOverflow.ellipsis)),
                        DropdownMenuItem(value: 'LEFT', child: Text('Left Institute', overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (v) => setState(() => _enrollmentFilter = v ?? 'ALL'),
                    ),
                  ),
                  if (hasLookup || _historyData != null)
                    OutlinedButton(
                      onPressed: () {
                        _nameSearchCtrl.clear();
                        _phoneSearchCtrl.clear();
                        setState(() {
                          _selectedHistoryId = '';
                          _historyData = null;
                        });
                      },
                      child: const Text('Clear Lookup'),
                    ),
                ],
              ),
              if (hasLookup) ...[
                const SizedBox(height: 14),
                Text(
                  'Matching Students (${matchedLookup.length})',
                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary),
                ),
                const SizedBox(height: 8),
                if (matchedLookup.isEmpty)
                  const Text('No students match your search.', style: TextStyle(color: AppColors.muted))
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: matchedLookup.take(20).map((s) {
                      final sid = s['student_id'].toString();
                      return ActionChip(
                        label: Text('${s['name']} ($sid · ${s['class_name']})'),
                        onPressed: () => _loadHistory(sid),
                      );
                    }).toList(),
                  ),
              ],
            ],
          ),
        ),

        // Selected Student History Panel
        if (_loadingHistory)
          const PortalCard(child: Center(child: CircularProgressIndicator()))
        else if (_historyData != null)
          _buildHistoryCard(_historyData!),

        // Exam Attempts
        PortalCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'All Exam Results History (${filteredAttempts.length})',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 10),
              if (filteredAttempts.isEmpty)
                const Text('No exam results found for this filter.', style: TextStyle(color: AppColors.muted))
              else
                LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth >= 860) {
                      return PortalDataTable(
                        columns: const [
                          DataColumn(label: Text('Attempt')),
                          DataColumn(label: Text('Exam Name')),
                          DataColumn(label: Text('Student ID')),
                          DataColumn(label: Text('Name')),
                          DataColumn(label: Text('Phone')),
                          DataColumn(label: Text('Class')),
                          DataColumn(label: Text('Status')),
                          DataColumn(label: Text('Score')),
                          DataColumn(label: Text('%')),
                          DataColumn(label: Text('How Ended')),
                          DataColumn(label: Text('Violations')),
                          DataColumn(label: Text('Date / Finished')),
                          DataColumn(label: Text('Actions')),
                        ],
                        rows: filteredAttempts.take(80).map((a) {
                          final aid = a['attempt_id'] as int;
                          final sid = a['student_id'].toString();
                          final isSub = a['status'] == 'submitted';
                          return DataRow(
                            cells: [
                              DataCell(Text('#${a['attempt_number']}')),
                              DataCell(Text(a['exam_name']?.toString() ?? '')),
                              DataCell(SelectableText(sid, style: const TextStyle(fontFamily: 'monospace'))),
                              DataCell(Text(a['name']?.toString() ?? '')),
                              DataCell(Text((a['phone']?.toString() ?? '').isEmpty ? '-' : a['phone'].toString())),
                              DataCell(Text((a['class_name']?.toString() ?? '').isEmpty ? '-' : a['class_name'].toString())),
                              DataCell(StatusBadge(
                                isSub ? 'Submitted' : 'In Progress',
                                variant: isSub ? BadgeVariant.success : BadgeVariant.warning,
                              )),
                              DataCell(Text(
                                a['score_display']?.toString() ?? '-',
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              )),
                              DataCell(Text(a['percentage_display']?.toString() ?? '-')),
                              DataCell(Text(a['reason_label']?.toString() ?? '-')),
                              DataCell(Text('${a['violation_count'] ?? 0}')),
                              DataCell(Text(formatLocalDt(
                                isSub ? a['end_time']?.toString() : a['start_time']?.toString(),
                              ))),
                              DataCell(Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  OutlinedButton(
                                    onPressed: () => _loadHistory(sid),
                                    child: const Text('History'),
                                  ),
                                  if (isSub) ...[
                                    const SizedBox(width: 6),
                                    OutlinedButton(
                                      onPressed: () => _downloadAttemptPdf(aid, isPaper: false),
                                      child: const Text('Result PDF'),
                                    ),
                                    const SizedBox(width: 6),
                                    OutlinedButton(
                                      onPressed: () => _downloadAttemptPdf(aid, isPaper: true),
                                      child: const Text('Paper PDF'),
                                    ),
                                  ],
                                  const SizedBox(width: 6),
                                  OutlinedButton(
                                    onPressed: () =>
                                        _deleteAttempt(aid, sid, a['exam_name']?.toString() ?? ''),
                                    child: const Text('Delete', style: TextStyle(color: AppColors.danger)),
                                  ),
                                ],
                              )),
                            ],
                          );
                        }).toList(),
                      );
                    }

                    return Column(
                      children: filteredAttempts.take(80).map((a) {
                        final aid = a['attempt_id'] as int;
                        final sid = a['student_id'].toString();
                        final isSub = a['status'] == 'submitted';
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
                                    '${a['name']} ($sid) · ${a['class_name']} · #${a['attempt_number']} ${a['exam_name']}',
                                    style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    isSub
                                        ? 'Score: ${a['score_display']} (${a['percentage_display']}) · ${a['reason_label']} · Violations: ${a['violation_count']} · ${formatLocalDt(a['end_time']?.toString())}'
                                        : 'In Progress · Started: ${formatLocalDt(a['start_time']?.toString())} · Violations: ${a['violation_count']}',
                                    style: const TextStyle(fontSize: 13, color: AppColors.muted),
                                  ),
                                ],
                              ),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  OutlinedButton(
                                    onPressed: () => _loadHistory(sid),
                                    child: const Text('History'),
                                  ),
                                  if (isSub) ...[
                                    OutlinedButton(
                                      onPressed: () => _downloadAttemptPdf(aid, isPaper: false),
                                      child: const Text('Result PDF'),
                                    ),
                                    OutlinedButton(
                                      onPressed: () => _downloadAttemptPdf(aid, isPaper: true),
                                      child: const Text('Paper PDF'),
                                    ),
                                  ],
                                  OutlinedButton(
                                    onPressed: () =>
                                        _deleteAttempt(aid, sid, a['exam_name']?.toString() ?? ''),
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

        // Student Records Status Overview
        PortalCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Students — Institute Status (${filteredRecords.length})',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              const Text(
                'Toggle whether each student is currently studying in the institute or has left, or open their complete exam history.',
                style: TextStyle(fontSize: 13, color: AppColors.muted),
              ),
              const SizedBox(height: 12),
              if (filteredRecords.isEmpty)
                const Text('No students found for this filter.', style: TextStyle(color: AppColors.muted))
              else
                LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth >= 860) {
                      return PortalDataTable(
                        columns: const [
                          DataColumn(label: Text('Student ID')),
                          DataColumn(label: Text('Name')),
                          DataColumn(label: Text('Phone')),
                          DataColumn(label: Text('Class')),
                          DataColumn(label: Text('Board')),
                          DataColumn(label: Text('Completed Exams')),
                          DataColumn(label: Text('Institute Status')),
                          DataColumn(label: Text('Exam History')),
                        ],
                        rows: filteredRecords.take(150).map((r) {
                          final sid = r['student_id'].toString();
                          final active = r['is_active'] == true;
                          return DataRow(
                            cells: [
                              DataCell(SelectableText(sid, style: const TextStyle(fontFamily: 'monospace'))),
                              DataCell(Text(r['name']?.toString() ?? '')),
                              DataCell(Text((r['phone']?.toString() ?? '').isEmpty ? '-' : r['phone'].toString())),
                              DataCell(Text((r['class_name']?.toString() ?? '').isEmpty ? '-' : r['class_name'].toString())),
                              DataCell(Text((r['board']?.toString() ?? '').isEmpty ? '-' : r['board'].toString())),
                              DataCell(Text('${r['completed_count'] ?? 0}')),
                              DataCell(InkWell(
                                onTap: _busyStatusId == sid ? null : () => _toggleStudentStatus(r),
                                borderRadius: BorderRadius.circular(999),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Switch(
                                      value: active,
                                      onChanged: _busyStatusId == sid ? null : (_) => _toggleStudentStatus(r),
                                    ),
                                    StatusBadge(
                                      active ? 'Studying' : 'Left Institute',
                                      variant: active ? BadgeVariant.success : BadgeVariant.danger,
                                    ),
                                  ],
                                ),
                              )),
                              DataCell(
                                OutlinedButton(
                                  onPressed: () => _loadHistory(sid),
                                  child: const Text('View History'),
                                ),
                              ),
                            ],
                          );
                        }).toList(),
                      );
                    }

                    return Column(
                      children: filteredRecords.take(150).map((r) {
                        final sid = r['student_id'].toString();
                        final active = r['is_active'] == true;
                        return Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 8),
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
                                    '${r['name']} ($sid · ${r['class_name']}${(r['board']?.toString() ?? '').isNotEmpty ? ' · ${r['board']}' : ''})',
                                    style: const TextStyle(fontWeight: FontWeight.w700),
                                  ),
                                  Text(
                                    'Phone: ${r['phone']} · Assigned: ${r['assigned_count'] ?? 0} · Completed: ${r['completed_count']} · Latest: ${r['score_display']} (${r['percentage_display']})',
                                    style: const TextStyle(fontSize: 13, color: AppColors.muted),
                                  ),
                                ],
                              ),
                              Wrap(
                                spacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  StatusBadge(
                                    active ? 'Studying' : 'Left Institute',
                                    variant: active ? BadgeVariant.success : BadgeVariant.danger,
                                  ),
                                  OutlinedButton(
                                    onPressed: _busyStatusId == sid ? null : () => _toggleStudentStatus(r),
                                    child: Text(active ? 'Mark Left' : 'Mark Studying'),
                                  ),
                                  OutlinedButton(
                                    onPressed: () => _loadHistory(sid),
                                    child: const Text('View History'),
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

        // Violation Logs
        if (filteredViolations.isNotEmpty)
          PortalCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Recent Tab / App-Switch Violations (${filteredViolations.length})',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 10),
                ...filteredViolations.take(40).map(
                  (v) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      '• ${v['name']} (${v['student_id']} · ${v['class_name']}) — ${v['exam_name']} [${v['event_type']}] at ${formatLocalDt(v['violated_at']?.toString())}',
                      style: const TextStyle(fontSize: 13, color: AppColors.muted),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildHistoryCard(Map<String, dynamic> history) {
    final stu = Map<String, dynamic>.from(history['student'] as Map);
    final summary = Map<String, dynamic>.from(history['summary'] as Map);
    final stuAttempts = (history['attempts'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    return PortalCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Student History: ${stu['name']} (${stu['student_id']})',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  Text(
                    '${stu['class_name']} · ${stu['board']} · Phone: ${stu['phone']} · Email: ${stu['email']}',
                    style: const TextStyle(fontSize: 13, color: AppColors.muted),
                  ),
                ],
              ),
              OutlinedButton(
                onPressed: () => setState(() {
                  _selectedHistoryId = '';
                  _historyData = null;
                }),
                child: const Text('Close History'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          StatGrid(
            items: [
              StatBox(label: 'Total Attempts', value: '${summary['total_attempts']}'),
              StatBox(label: 'Submitted', value: '${summary['submitted_count']}'),
              StatBox(label: 'Best Score', value: '${summary['best_score_display']}'),
              StatBox(label: 'Avg %', value: '${summary['avg_percentage_display']}'),
              StatBox(label: 'Violations', value: '${summary['total_violations']}'),
            ],
          ),
          const SizedBox(height: 14),
          ...stuAttempts.map((a) {
            final aid = a['attempt_id'] as int;
            final expanded = _expandedAttemptIds.contains(aid);
            final qs = (a['questions'] as List? ?? [])
                .map((e) => Map<String, dynamic>.from(e as Map))
                .toList();
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surfaceAlt,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Attempt #${a['attempt_number']} · ${a['exam_name']}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            a['status'] == 'submitted'
                                ? 'Score: ${a['score']} / ${a['total_questions']} (${a['percentage_display']}) · ${a['submission_reason_label']}'
                                : 'In Progress',
                            style: const TextStyle(fontSize: 13, color: AppColors.muted),
                          ),
                        ],
                      ),
                      Wrap(
                        spacing: 6,
                        children: [
                          OutlinedButton(
                            onPressed: () {
                              setState(() {
                                if (expanded) {
                                  _expandedAttemptIds.remove(aid);
                                } else {
                                  _expandedAttemptIds.add(aid);
                                }
                              });
                            },
                            child: Text(expanded ? 'Hide Paper' : 'View Paper'),
                          ),
                          if (a['status'] == 'submitted')
                            OutlinedButton(
                              onPressed: () => _downloadAttemptPdf(aid, isPaper: true),
                              child: const Text('Paper PDF'),
                            ),
                        ],
                      ),
                    ],
                  ),
                  if (expanded) ...[
                    const Divider(height: 20),
                    ...qs.map((q) {
                      final outcome = q['outcome']?.toString() ?? '-';
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Q${q['question_order']}. ${q['question_text']}',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            Text(
                              'Student: ${q['selected_answer_display']}  |  Correct: ${q['correct_answer_display']}  ($outcome)',
                              style: const TextStyle(fontSize: 13, color: AppColors.muted),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}
