import 'package:flutter/material.dart';
import '../../services/portal_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/formatters.dart';
import '../../widgets/ui_kit.dart';

class AdminExamsTab extends StatefulWidget {
  final PortalService portal;

  const AdminExamsTab({super.key, required this.portal});

  @override
  State<AdminExamsTab> createState() => _AdminExamsTabState();
}

class _AdminExamsTabState extends State<AdminExamsTab> {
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
  static const List<String> _defaultBoards = [
    'ICSE',
    'CBSE',
  ];

  List<Map<String, dynamic>> _students = [];
  Map<String, dynamic> _configData = {};
  List<Map<String, dynamic>> _examConfigs = [];

  String _selectedClass = '';
  String _selectedBoard = '';
  int? _editingConfigId;
  int? _assignConfigId;

  final _examNameCtrl = TextEditingController(text: 'General Assessment Exam');
  final _qCountCtrl = TextEditingController(text: '10');
  final _searchCtrl = TextEditingController();
  List<String> _selectedChapters = [];
  List<String> _selectedSubTopics = [];

  bool _loading = true;
  bool _savingConfig = false;
  String _busyId = '';
  String _error = '';
  String _msg = '';

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void dispose() {
    _examNameCtrl.dispose();
    _qCountCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  List<String> _mergedClasses() {
    return _defaultClasses;
  }

  List<String> _mergedBoards() {
    return _defaultBoards;
  }

  Future<void> _loadAll({int? selectConfigId}) async {
    setState(() {
      _loading = _students.isEmpty && _examConfigs.isEmpty;
      _error = '';
    });
    try {
      final results = await Future.wait([
        widget.portal.getStudents(),
        widget.portal.getExamConfigs(),
      ]);
      final stus = results[0] as List<Map<String, dynamic>>;
      final cfg = results[1] as Map<String, dynamic>;
      final configs = (cfg['exam_configs'] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

      if (!mounted) return;
      setState(() {
        _students = stus;
        _configData = cfg;
        _examConfigs = configs;
      });

      final classes = _mergedClasses();
      final boards = _mergedBoards();

      if (_selectedClass.isEmpty && classes.isNotEmpty) {
        _selectedClass = classes.contains('Class 5') ? 'Class 5' : classes.first;
      }
      if (_selectedBoard.isEmpty && boards.isNotEmpty) {
        _selectedBoard = boards.first;
      }

      if (selectConfigId != null) {
        final match = configs.where((c) => c['id'] == selectConfigId).toList();
        if (match.isNotEmpty) {
          _loadConfigIntoEditor(match.first);
          return;
        }
      }

      _syncEditorForClassBoard();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Map<String, dynamic>> _configsForSelectedClassBoard() {
    return _examConfigs.where((c) {
      return (c['class_name']?.toString().trim().toLowerCase() ?? '') ==
              _selectedClass.trim().toLowerCase() &&
          (c['board']?.toString().trim().toLowerCase() ?? '') ==
              _selectedBoard.trim().toLowerCase();
    }).toList();
  }

  void _syncEditorForClassBoard() {
    final matching = _configsForSelectedClassBoard();
    if (matching.isNotEmpty) {
      final keep = matching.where((c) => c['id'] == _editingConfigId).toList();
      _loadConfigIntoEditor(keep.isNotEmpty ? keep.first : matching.first);
    } else {
      _startNewExamDraft();
    }
  }

  void _startNewExamDraft() {
    setState(() {
      _editingConfigId = null;
      _examNameCtrl.text = '';
      _qCountCtrl.text = '10';
      _selectedChapters = [];
      _selectedSubTopics = [];
    });
  }

  void _loadConfigIntoEditor(Map<String, dynamic> cfg) {
    setState(() {
      _editingConfigId = cfg['id'] as int?;
      _assignConfigId = cfg['id'] as int?;
      _selectedClass = cfg['class_name']?.toString() ?? _selectedClass;
      _selectedBoard = cfg['board']?.toString() ?? _selectedBoard;
      _examNameCtrl.text = cfg['exam_name']?.toString() ?? 'General Assessment Exam';
      _selectedChapters = (cfg['chapters'] as List? ?? []).map((e) => e.toString()).toList();
      _selectedSubTopics = (cfg['sub_topics'] as List? ?? []).map((e) => e.toString()).toList();
      _qCountCtrl.text = '${cfg['question_count'] ?? 10}';
    });
  }

  void _focusStudentClassBoard(Map<String, dynamic> student) {
    final stuClass = student['class_name']?.toString().trim() ?? '';
    final stuBoard = student['board']?.toString().trim() ?? '';
    final validClass = _defaultClasses.contains(stuClass);
    final validBoard = _defaultBoards.contains(stuBoard);
    if (!validClass && !validBoard) return;

    final nextClass = validClass ? stuClass : _selectedClass;
    final nextBoard = validBoard ? stuBoard : _selectedBoard;
    if (nextClass == _selectedClass && nextBoard == _selectedBoard) return;

    setState(() {
      _selectedClass = nextClass;
      _selectedBoard = nextBoard;
      final matching = _examConfigs.where((c) {
        return (c['class_name']?.toString().trim().toLowerCase() ?? '') ==
                nextClass.trim().toLowerCase() &&
            (c['board']?.toString().trim().toLowerCase() ?? '') ==
                nextBoard.trim().toLowerCase();
      }).toList();
      if (matching.isNotEmpty) {
        _assignConfigId = matching.first['id'] as int?;
      }
    });
    _syncEditorForClassBoard();
  }

  void _onStudentSearchChanged(String value) {
    setState(() {});
    final q = value.trim();
    if (q.isEmpty) return;
    final matches = _students.where((s) => matchesNameOrId(s, q)).toList();
    if (matches.isEmpty) return;
    final pairs = matches
        .map((s) =>
            '${(s['class_name']?.toString().trim() ?? '')}||${(s['board']?.toString().trim() ?? '')}')
        .toSet();
    if (pairs.length == 1) {
      _focusStudentClassBoard(matches.first);
    }
  }

  Future<void> _saveExamConfig() async {
    final count = int.tryParse(_qCountCtrl.text.trim());
    if (_selectedClass.trim().isEmpty || _selectedBoard.trim().isEmpty) {
      setState(() => _error = 'Please select both Class and Board.');
      return;
    }
    if (_examNameCtrl.text.trim().isEmpty) {
      setState(() => _error = 'Please enter an Exam Name.');
      return;
    }
    if (count == null || count < 1) {
      setState(() => _error = 'Question count must be at least 1.');
      return;
    }

    setState(() {
      _savingConfig = true;
      _error = '';
      _msg = '';
    });
    try {
      final res = await widget.portal.saveExamConfig(
        examConfigId: _editingConfigId,
        className: _selectedClass,
        board: _selectedBoard,
        examName: _examNameCtrl.text.trim(),
        chapters: _selectedChapters,
        subTopics: _selectedSubTopics,
        questionCount: count,
      );
      final saved = Map<String, dynamic>.from(res['config'] as Map);
      final savedId = saved['id'] as int;
      if (!mounted) return;
      setState(() {
        _msg =
            'Saved exam "${saved['exam_name']}" for ${saved['class_name']} (${saved['board']}).';
      });
      await _loadAll(selectConfigId: savedId);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _savingConfig = false);
    }
  }

  Future<void> _deleteExamConfig(Map<String, dynamic> cfg) async {
    final id = cfg['id'] as int;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Exam Configuration?'),
        content: Text(
          'Delete "${cfg['exam_name']}" and its matching questions for ${cfg['class_name']} (${cfg['board']})? Pending assignments will be removed, while past submitted results remain saved in JSON and downloadable as PDF.',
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
      final res = await widget.portal.deleteExamConfig(id);
      if (!mounted) return;
      if (_editingConfigId == id) _editingConfigId = null;
      if (_assignConfigId == id) _assignConfigId = null;
      final delQ = res['deleted_questions'] as int? ?? 0;
      setState(() => _msg = 'Deleted exam "${cfg['exam_name']}" and $delQ matching question(s).');
      await _loadAll();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  bool _isExamAssignedToStudent(Map<String, dynamic> student, int? configId) {
    if (configId == null) return false;
    final list = student['assigned_exams'] as List? ?? [];
    return list.any((item) => item is Map && item['exam_config_id'] == configId);
  }

  Future<void> _toggleStudentExam(
    Map<String, dynamic> student,
    int examConfigId,
    bool nextEnable,
  ) async {
    _focusStudentClassBoard(student);
    final sid = student['student_id'].toString();
    setState(() {
      _busyId = sid;
      _error = '';
      _msg = '';
    });
    try {
      await widget.portal.toggleStudentExam(sid, examConfigId, nextEnable);
      await _loadAll(selectConfigId: _editingConfigId);
      if (!mounted) return;
      setState(() {
        _msg = nextEnable
            ? 'Assigned exam to ${student['name']} ($sid).'
            : 'Removed exam from ${student['name']} ($sid).';
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busyId = '');
    }
  }

  Future<void> _bulkToggle(
    List<Map<String, dynamic>> targetStudents,
    int examConfigId,
    bool enable,
  ) async {
    final cfgList = _examConfigs.where((c) => c['id'] == examConfigId).toList();
    final cfgBoard = cfgList.isNotEmpty
        ? (cfgList.first['board']?.toString().trim().toLowerCase() ?? '')
        : '';
    final ids = (enable
            ? targetStudents.where((s) =>
                s['is_active'] == true &&
                (cfgBoard.isEmpty ||
                    (s['board']?.toString().trim().toLowerCase() ?? '') == cfgBoard))
            : targetStudents)
        .map((s) => s['student_id'].toString())
        .toList();
    if (ids.isEmpty) return;

    setState(() {
      _busyId = 'BULK';
      _error = '';
      _msg = '';
    });
    try {
      await widget.portal.bulkToggleExams(ids, examConfigId, enable);
      await _loadAll(selectConfigId: _editingConfigId);
      if (!mounted) return;
      setState(() {
        _msg = enable
            ? 'Assigned selected exam to ${ids.length} active student(s).'
            : 'Unassigned selected exam from ${ids.length} student(s).';
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busyId = '');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const PortalCard(child: Center(child: CircularProgressIndicator()));
    }

    final classOptions = _mergedClasses();
    final boardOptions = _mergedBoards();

    final topicsMap =
        Map<String, dynamic>.from((_configData['topics_by_class_board'] as Map?) ?? {});
    final topicKey =
        '${_selectedClass.trim().toLowerCase()}||${_selectedBoard.trim().toLowerCase()}';
    final classBoardTopics = Map<String, dynamic>.from((topicsMap[topicKey] as Map?) ?? {});
    final chapters =
        (classBoardTopics['chapters'] as List? ?? []).map((e) => e.toString()).toList();
    final subByChap = Map<String, dynamic>.from(
        (classBoardTopics['sub_topics_by_chapter'] as Map?) ?? {});
    final allSubs =
        (classBoardTopics['all_sub_topics'] as List? ?? []).map((e) => e.toString()).toList();

    final availableSubs = _selectedChapters.isEmpty
        ? allSubs
        : ({
            for (final ch in _selectedChapters)
              ...(subByChap[ch] as List? ?? []).map((e) => e.toString()),
          }.toList()
            ..sort(compareNatural));

    final matchingForClassBoard = _configsForSelectedClassBoard();
    final matchingEditList = _editingConfigId != null
        ? _examConfigs.where((c) => c['id'] == _editingConfigId).toList()
        : <Map<String, dynamic>>[];
    final currentEditingCfg = matchingEditList.isNotEmpty ? matchingEditList.first : null;

    // Assignment section targets
    final matchingAssignList = _examConfigs.where((c) => c['id'] == _assignConfigId).toList();
    final activeAssignCfg = matchingAssignList.isNotEmpty
        ? matchingAssignList.first
        : (_examConfigs.isNotEmpty ? _examConfigs.first : null);
    final assignId = activeAssignCfg?['id'] as int?;
    final assignCls = activeAssignCfg?['class_name']?.toString() ?? _selectedClass;
    final assignBrd = activeAssignCfg?['board']?.toString() ?? _selectedBoard;

    final classBoardStudents = _students
        .where((s) =>
            (s['class_name']?.toString().trim().toLowerCase() ?? '') ==
                assignCls.trim().toLowerCase() &&
            (s['board']?.toString().trim().toLowerCase() ?? '') ==
                assignBrd.trim().toLowerCase())
        .toList()
      ..sort((a, b) => a['name'].toString().compareTo(b['name'].toString()));

    final searchQ = _searchCtrl.text.trim();
    final displayedStudents = searchQ.isNotEmpty
        ? _students.where((s) => matchesNameOrId(s, searchQ)).toList()
        : classBoardStudents;

    return Column(
      children: [
        // 1. Configure Exams by Class + Board
        PortalCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Configure Exams by Class & Board',
                  style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 4),
              const Text(
                'Each board has its own syllabus. Create one or more exams per Class + Board, then assign multiple exams to students below.',
                style: TextStyle(color: AppColors.muted),
              ),
              const SizedBox(height: 12),
              if (_error.isNotEmpty) AlertBanner(_error, variant: AlertVariant.danger),
              if (_msg.isNotEmpty) AlertBanner(_msg, variant: AlertVariant.success),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: 180,
                    child: DropdownButtonFormField<String>(
                      value: classOptions.contains(_selectedClass) ? _selectedClass : null,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Class'),
                      items: classOptions
                          .map((c) => DropdownMenuItem(value: c, child: Text(c, overflow: TextOverflow.ellipsis)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => _selectedClass = v);
                          _syncEditorForClassBoard();
                        }
                      },
                    ),
                  ),
                  SizedBox(
                    width: 180,
                    child: DropdownButtonFormField<String>(
                      value: boardOptions.contains(_selectedBoard) ? _selectedBoard : null,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Board'),
                      items: boardOptions
                          .map((b) => DropdownMenuItem(value: b, child: Text(b, overflow: TextOverflow.ellipsis)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => _selectedBoard = v);
                          _syncEditorForClassBoard();
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'Configured Exams for $_selectedClass · $_selectedBoard (${matchingForClassBoard.length}):',
                style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ...matchingForClassBoard.map((cfg) {
                    final isSelected = cfg['id'] == _editingConfigId;
                    return InputChip(
                      label: Text('${cfg['exam_name']} (${cfg['question_count']} Qs)'),
                      selected: isSelected,
                      onSelected: (_) => _loadConfigIntoEditor(cfg),
                      onDeleted: () => _deleteExamConfig(cfg),
                    );
                  }),
                  ActionChip(
                    avatar: const Icon(Icons.add, size: 18),
                    label: const Text('New Exam'),
                    onPressed: _startNewExamDraft,
                  ),
                ],
              ),
              const Divider(height: 26, color: AppColors.border),
              Text(
                _editingConfigId == null
                    ? 'Create New Exam for $_selectedClass ($_selectedBoard)'
                    : 'Editing Exam #$_editingConfigId',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 300),
                    child: TextField(
                      controller: _examNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Exam Name',
                        hintText: 'e.g., Unit Test 1 - Computer',
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 170,
                    child: TextField(
                      controller: _qCountCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Question Count'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (currentEditingCfg != null)
                Text(
                  'Saved matching pool for $_selectedClass ($_selectedBoard): ${currentEditingCfg['matching_pool_count']} question(s)',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: (currentEditingCfg['matching_pool_count'] as int? ?? 0) >=
                            (int.tryParse(_qCountCtrl.text) ?? 10)
                        ? AppColors.success
                        : AppColors.danger,
                  ),
                )
              else
                Text(
                  'Total active questions uploaded for $_selectedClass ($_selectedBoard): ${classBoardTopics['total_active'] ?? 0}',
                  style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.muted),
                ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text('Chapters (leave empty for all):',
                        style: TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  if (_selectedChapters.isNotEmpty)
                    TextButton(
                      onPressed: () => setState(() => _selectedChapters = []),
                      child: const Text('Clear Chapters'),
                    ),
                ],
              ),
              if (chapters.isEmpty)
                const Text(
                  'No chapters found yet for this Class + Board. Upload questions with this Class and Board in Question Bank.',
                  style: TextStyle(fontSize: 13, color: AppColors.muted),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: chapters.map((ch) {
                    final selected = _selectedChapters.contains(ch);
                    return FilterChip(
                      label: Text(ch),
                      selected: selected,
                      onSelected: (val) {
                        final nextChapters = val
                            ? [..._selectedChapters, ch]
                            : _selectedChapters.where((x) => x != ch).toList();
                        var nextSubs = _selectedSubTopics;
                        if (nextChapters.isNotEmpty) {
                          final allowed = <String>{
                            for (final c in nextChapters)
                              ...(subByChap[c] as List? ?? []).map((e) => e.toString()),
                          };
                          nextSubs = _selectedSubTopics.where(allowed.contains).toList();
                        }
                        setState(() {
                          _selectedChapters = nextChapters;
                          _selectedSubTopics = nextSubs;
                        });
                      },
                    );
                  }).toList(),
                ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text('Sub-Topics (leave empty for all):',
                        style: TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  if (_selectedSubTopics.isNotEmpty)
                    TextButton(
                      onPressed: () => setState(() => _selectedSubTopics = []),
                      child: const Text('Clear Sub-Topics'),
                    ),
                ],
              ),
              if (availableSubs.isEmpty)
                const Text('No sub-topics available.',
                    style: TextStyle(fontSize: 13, color: AppColors.muted))
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: availableSubs.map((sub) {
                    final selected = _selectedSubTopics.contains(sub);
                    return FilterChip(
                      label: Text(sub),
                      selected: selected,
                      onSelected: (val) {
                        final next = val
                            ? [..._selectedSubTopics, sub]
                            : _selectedSubTopics.where((x) => x != sub).toList();
                        setState(() => _selectedSubTopics = next);
                      },
                    );
                  }).toList(),
                ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _savingConfig ? null : _saveExamConfig,
                icon: const Icon(Icons.save_outlined, size: 18),
                label: Text(_savingConfig
                    ? 'Saving...'
                    : (_editingConfigId == null ? 'Create Exam' : 'Save Exam Changes')),
              ),
            ],
          ),
        ),

        // 2. Assign One or Multiple Exams to Students
        PortalCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Assign Exams to Students (Multiple Allowed)',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 4),
              const Text(
                'Select an exam below and assign it to students of the same board (ICSE students only get ICSE exams/questions; CBSE students only get CBSE).',
                style: TextStyle(color: AppColors.muted),
              ),
              const SizedBox(height: 12),
              if (_examConfigs.isEmpty)
                const AlertBanner(
                  'Create at least one exam configuration above before assigning exams to students.',
                  variant: AlertVariant.warning,
                )
              else ...[
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 340),
                      child: DropdownButtonFormField<int>(
                        value: _examConfigs.any((c) => c['id'] == assignId) ? assignId : null,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Exam to Assign'),
                        items: _examConfigs
                            .map((c) => DropdownMenuItem<int>(
                                  value: c['id'] as int,
                                  child: Text(
                                    '${c['exam_name']} (${c['class_name']} · ${c['board']})',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ))
                            .toList(),
                        onChanged: (v) => setState(() => _assignConfigId = v),
                      ),
                    ),
                    SizedBox(
                      width: 230,
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: _onStudentSearchChanged,
                        decoration: const InputDecoration(
                          labelText: 'Search Any Student (Name / ID)',
                          prefixIcon: Icon(Icons.search, size: 18),
                        ),
                      ),
                    ),
                    if (assignId != null && searchQ.isEmpty && classBoardStudents.isNotEmpty) ...[
                      ElevatedButton(
                        onPressed: _busyId == 'BULK'
                            ? null
                            : () => _bulkToggle(classBoardStudents, assignId, true),
                        child: Text('Assign All ($assignCls · $assignBrd)'),
                      ),
                      OutlinedButton(
                        onPressed: _busyId == 'BULK'
                            ? null
                            : () => _bulkToggle(classBoardStudents, assignId, false),
                        child: const Text('Unassign All'),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                if (displayedStudents.isEmpty)
                  Text(
                    searchQ.isEmpty
                        ? 'No registered students in $assignCls ($assignBrd). Search above to find students in other classes/boards.'
                        : 'No matching students found.',
                    style: const TextStyle(color: AppColors.muted),
                  )
                else
                  ...displayedStudents.map((s) {
                    final sid = s['student_id'].toString();
                    final isActive = s['is_active'] == true;
                    final studentBoard = s['board']?.toString().trim() ?? '';
                    final boardMismatch = assignBrd.trim().isNotEmpty &&
                        studentBoard.toLowerCase() != assignBrd.trim().toLowerCase();
                    final assignedList = (s['assigned_exams'] as List? ?? [])
                        .map((e) => Map<String, dynamic>.from(e as Map))
                        .toList();
                    final hasSelectedExam = _isExamAssignedToStudent(s, assignId);

                    return InkWell(
                      onTap: () => _focusStudentClassBoard(s),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        width: double.infinity,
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
                            spacing: 12,
                            runSpacing: 8,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${s['name']} ($sid · ${s['class_name']} · ${s['board']})',
                                    style: const TextStyle(fontWeight: FontWeight.w700),
                                  ),
                                  Text(
                                    'Assigned: ${assignedList.length} · Completed: ${s['completed_count']} · Phone: ${s['phone']}',
                                    style: const TextStyle(fontSize: 13, color: AppColors.muted),
                                  ),
                                ],
                              ),
                              if (assignId != null)
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: hasSelectedExam
                                        ? AppColors.surface
                                        : AppColors.accent,
                                    foregroundColor:
                                        hasSelectedExam ? AppColors.primary : Colors.white,
                                    side: hasSelectedExam
                                        ? const BorderSide(color: AppColors.inputBorder)
                                        : null,
                                  ),
                                  onPressed: (!isActive ||
                                          (boardMismatch && !hasSelectedExam) ||
                                          _busyId == sid)
                                      ? null
                                      : () => _toggleStudentExam(s, assignId, !hasSelectedExam),
                                  child: Text(
                                    !isActive
                                        ? 'Left Institute'
                                        : hasSelectedExam
                                            ? 'Unassign Selected'
                                            : boardMismatch
                                                ? '$studentBoard Only'
                                                : 'Assign Selected',
                                  ),
                                ),
                            ],
                          ),
                          if (assignedList.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: assignedList.map((ae) {
                                final aeId = ae['exam_config_id'] as int;
                                return InputChip(
                                  label: Text(
                                    '${ae['exam_name']} (${ae['board']})',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  backgroundColor: AppColors.successBg,
                                  onDeleted: _busyId == sid
                                      ? null
                                      : () => _toggleStudentExam(s, aeId, false),
                                );
                              }).toList(),
                            ),
                          ],
                        ],
                      ),
                    ),
                    );
                  }),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
