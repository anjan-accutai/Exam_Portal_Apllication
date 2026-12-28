import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class PortalAuthException implements Exception {
  final String message;
  final bool expired;
  PortalAuthException(this.message, {this.expired = false});

  @override
  String toString() => message;
}

class PortalException implements Exception {
  final String message;
  PortalException(this.message);

  @override
  String toString() => message;
}

class PortalService extends ChangeNotifier {
  static const _kStudentTokenKey = 'accutai_student_token';
  static const _kAdminTokenKey = 'accutai_admin_token';

  final SupabaseClient? _injectedClient;

  PortalService({
    SupabaseClient? client,
    Map<String, dynamic>? initialStudentSession,
    Map<String, dynamic>? initialViewingResult,
    bool initialAdminAuthenticated = false,
    bool initialized = false,
  })  : _injectedClient = client,
        _studentSession = initialStudentSession,
        _viewingResult = initialViewingResult,
        _adminAuthenticated = initialAdminAuthenticated,
        _initialized = initialized;

  SupabaseClient get _client => _injectedClient ?? Supabase.instance.client;

  String? _studentToken;
  String? _adminToken;
  Map<String, dynamic>? _studentSession;
  Map<String, dynamic>? _viewingResult;
  bool _adminAuthenticated = false;
  bool _initialized = false;
  String _examTitle = 'General Assessment Exam';

  bool get initialized => _initialized;
  String get examTitle => _examTitle;
  Map<String, dynamic>? get studentSession => _studentSession;
  Map<String, dynamic>? get viewingResult => _viewingResult;
  bool get isStudentAuthenticated =>
      _studentToken != null && (_studentSession?['authenticated'] == true);
  bool get isAdminAuthenticated => _adminToken != null && _adminAuthenticated;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _studentToken = prefs.getString(_kStudentTokenKey);
    _adminToken = prefs.getString(_kAdminTokenKey);

    try {
      final cfg = await _rpc('get_portal_config');
      if (cfg is Map && cfg['exam_title'] != null) {
        _examTitle = cfg['exam_title'].toString();
      }
    } catch (_) {}

    if (_studentToken != null && _studentToken!.isNotEmpty) {
      try {
        _studentSession = await refreshStudentSession();
      } on PortalAuthException {
        await clearStudentToken();
      } catch (_) {}
    }

    if (_adminToken != null && _adminToken!.isNotEmpty) {
      try {
        final res = await _rpc('admin_get_session', {'p_token': _adminToken});
        _adminAuthenticated = res is Map && res['authenticated'] == true;
        if (!_adminAuthenticated) {
          await clearAdminToken();
        }
      } on PortalAuthException {
        await clearAdminToken();
      } catch (_) {}
    }

    _initialized = true;
    notifyListeners();
  }

  Future<dynamic> _rpc(String fn, [Map<String, dynamic>? params]) async {
    try {
      return await _client.rpc(fn, params: params);
    } on PostgrestException catch (e) {
      final msg = e.message;
      if (msg.startsWith('AUTH_REQUIRED:') ||
          msg.startsWith('AUTH_EXPIRED:') ||
          msg.startsWith('AUTH_FORBIDDEN:')) {
        final clean = msg.split(':').skip(1).join(':').trim();
        await clearStudentToken();
        notifyListeners();
        throw PortalAuthException(clean, expired: true);
      }
      if (msg.startsWith('ADMIN_AUTH_REQUIRED:') ||
          msg.startsWith('ADMIN_AUTH_EXPIRED:')) {
        final clean = msg.split(':').skip(1).join(':').trim();
        await clearAdminToken();
        notifyListeners();
        throw PortalAuthException(clean, expired: true);
      }
      throw PortalException(msg);
    } catch (e) {
      throw PortalException(e.toString());
    }
  }

  Future<void> _saveToken(String key, String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, token);
  }

  Future<void> clearStudentToken() async {
    _studentToken = null;
    _studentSession = null;
    _viewingResult = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kStudentTokenKey);
  }

  Future<void> clearAdminToken() async {
    _adminToken = null;
    _adminAuthenticated = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kAdminTokenKey);
  }

  // -------------------------------------------------------------------------
  // Student Methods
  // -------------------------------------------------------------------------

  void closeResultView() {
    _viewingResult = null;
    notifyListeners();
  }

  Future<Map<String, dynamic>> studentLogin(String studentId, String dob) async {
    final res = Map<String, dynamic>.from(await _rpc('student_login', {
      'p_student_id': studentId.trim().toUpperCase(),
      'p_dob': dob.trim(),
    }));
    final token = res['token']?.toString() ?? '';
    final session = Map<String, dynamic>.from(res['session'] as Map);
    _studentToken = token;
    _studentSession = session;
    _viewingResult = null;
    await _saveToken(_kStudentTokenKey, token);
    notifyListeners();
    return session;
  }

  Future<Map<String, dynamic>> refreshStudentSession() async {
    final token = _studentToken;
    if (token == null || token.isEmpty) {
      throw PortalAuthException('Please sign in first.', expired: true);
    }
    final res = Map<String, dynamic>.from(
      await _rpc('get_student_session', {'p_token': token}),
    );
    _studentSession = res;
    if (res['exam_title'] != null) {
      _examTitle = res['exam_title'].toString();
    }
    notifyListeners();
    return res;
  }

  Future<void> studentLogout() async {
    final tok = _studentToken;
    await clearStudentToken();
    if (tok != null && tok.isNotEmpty) {
      try {
        await _rpc('portal_logout', {'p_token': tok});
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<Map<String, dynamic>> acceptGuidelinesAndStart({int? examConfigId}) async {
    final res = Map<String, dynamic>.from(await _rpc('accept_guidelines_and_start', {
      'p_token': _studentToken,
      'p_accepted': true,
      'p_exam_config_id': examConfigId,
    }));
    _studentSession = res;
    _viewingResult = null;
    notifyListeners();
    return res;
  }

  Future<Map<String, dynamic>> saveAnswer(int questionId, String selectedOption) async {
    final res = Map<String, dynamic>.from(await _rpc('save_exam_answer', {
      'p_token': _studentToken,
      'p_question_id': questionId,
      'p_selected_option': selectedOption,
    }));
    if (res['submitted'] == true && res['result'] != null) {
      await _applySubmittedResult(res);
    }
    return res;
  }

  Future<Map<String, dynamic>> recordViolation(String eventType) async {
    final res = Map<String, dynamic>.from(await _rpc('record_exam_violation', {
      'p_token': _studentToken,
      'p_event_type': eventType,
    }));
    if (res['submitted'] == true && res['result'] != null) {
      await _applySubmittedResult(res);
    }
    return res;
  }

  Future<Map<String, dynamic>> getExamStatus() async {
    final res = Map<String, dynamic>.from(await _rpc('get_exam_status', {
      'p_token': _studentToken,
    }));
    if (res['status'] == 'submitted' && res['result'] != null) {
      await _applySubmittedResult(res);
    }
    return res;
  }

  Future<Map<String, dynamic>> submitExam([String reason = 'manual']) async {
    final res = Map<String, dynamic>.from(await _rpc('submit_exam', {
      'p_token': _studentToken,
      'p_reason': reason,
    }));
    if (res['result'] != null) {
      await _applySubmittedResult(res);
    }
    return res;
  }

  Future<Map<String, dynamic>> getStudentResult({
    int? attemptId,
    bool openView = false,
  }) async {
    final res = Map<String, dynamic>.from(await _rpc('get_student_result', {
      'p_token': _studentToken,
      'p_attempt_id': attemptId,
    }));
    if (_studentSession != null && res['result'] != null) {
      _studentSession = {
        ..._studentSession!,
        'past_results': res['past_results'] ?? _studentSession!['past_results'],
      };
      if (openView) {
        _viewingResult = Map<String, dynamic>.from(res['result'] as Map);
      }
      notifyListeners();
    }
    return res;
  }

  Future<void> _applySubmittedResult(Map<String, dynamic> res) async {
    if (res['session'] is Map) {
      _studentSession = Map<String, dynamic>.from(res['session'] as Map);
    } else {
      try {
        _studentSession = Map<String, dynamic>.from(
          await _rpc('get_student_session', {'p_token': _studentToken}),
        );
      } catch (_) {}
    }
    if (res['result'] is Map) {
      _viewingResult = Map<String, dynamic>.from(res['result'] as Map);
    }
    notifyListeners();
  }

  // -------------------------------------------------------------------------
  // Admin Methods
  // -------------------------------------------------------------------------

  Future<void> adminLogin(String passcode) async {
    final res = Map<String, dynamic>.from(await _rpc('admin_login', {
      'p_passcode': passcode,
    }));
    final token = res['token']?.toString() ?? '';
    _adminToken = token;
    _adminAuthenticated = token.isNotEmpty;
    await _saveToken(_kAdminTokenKey, token);
    notifyListeners();
  }

  Future<void> adminLogout() async {
    final tok = _adminToken;
    await clearAdminToken();
    if (tok != null && tok.isNotEmpty) {
      try {
        await _rpc('portal_logout', {'p_token': tok});
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<void> updateAdminPasscode(String newPasscode) async {
    await _rpc('admin_update_passcode', {
      'p_token': _adminToken,
      'p_new_passcode': newPasscode,
    });
  }

  Future<Map<String, dynamic>> getAdminDashboard() async {
    return Map<String, dynamic>.from(
      await _rpc('admin_get_dashboard', {'p_token': _adminToken}),
    );
  }

  Future<Map<String, dynamic>> getAdminAttemptDetail(int attemptId) async {
    return Map<String, dynamic>.from(await _rpc('admin_get_attempt_detail', {
      'p_token': _adminToken,
      'p_attempt_id': attemptId,
    }));
  }

  Future<Map<String, dynamic>> getAdminStudentHistory(String studentId) async {
    return Map<String, dynamic>.from(await _rpc('admin_get_student_history', {
      'p_token': _adminToken,
      'p_student_id': studentId,
    }));
  }

  Future<void> resetAttempt(int attemptId) async {
    await _rpc('admin_reset_attempt', {
      'p_token': _adminToken,
      'p_attempt_id': attemptId,
    });
  }

  Future<List<Map<String, dynamic>>> getStudents() async {
    final res = Map<String, dynamic>.from(
      await _rpc('admin_list_students', {'p_token': _adminToken}),
    );
    return List<Map<String, dynamic>>.from(
      (res['students'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)),
    );
  }

  Future<Map<String, dynamic>> createStudent({
    required String name,
    required String email,
    required String phone,
    required String dob,
    required String className,
    required String board,
    String? studentId,
  }) async {
    return Map<String, dynamic>.from(await _rpc('admin_create_student', {
      'p_token': _adminToken,
      'p_name': name,
      'p_email': email,
      'p_phone': phone,
      'p_dob': dob,
      'p_class_name': className,
      'p_board': board,
      'p_student_id': studentId,
    }));
  }

  Future<void> deleteStudent(String studentId) async {
    await _rpc('admin_delete_student', {
      'p_token': _adminToken,
      'p_student_id': studentId,
    });
  }

  Future<void> toggleStudentStatus(String studentId, bool isActive) async {
    await _rpc('admin_toggle_student_status', {
      'p_token': _adminToken,
      'p_student_id': studentId,
      'p_is_active': isActive,
    });
  }

  Future<void> toggleStudentExam(
    String studentId,
    int examConfigId,
    bool examEnabled,
  ) async {
    await _rpc('admin_toggle_student_exam', {
      'p_token': _adminToken,
      'p_student_id': studentId,
      'p_exam_config_id': examConfigId,
      'p_exam_enabled': examEnabled,
    });
  }

  Future<void> bulkToggleExams(
    List<String> studentIds,
    int examConfigId,
    bool examEnabled,
  ) async {
    await _rpc('admin_bulk_toggle_exams', {
      'p_token': _adminToken,
      'p_student_ids': studentIds,
      'p_exam_config_id': examConfigId,
      'p_exam_enabled': examEnabled,
    });
  }

  Future<Map<String, dynamic>> getExamConfigs() async {
    return Map<String, dynamic>.from(
      await _rpc('admin_get_exam_configs', {'p_token': _adminToken}),
    );
  }

  Future<Map<String, dynamic>> saveExamConfig({
    int? examConfigId,
    required String className,
    required String board,
    required String examName,
    required List<String> chapters,
    required List<String> subTopics,
    required int questionCount,
  }) async {
    return Map<String, dynamic>.from(await _rpc('admin_upsert_exam_config', {
      'p_token': _adminToken,
      'p_exam_config_id': examConfigId,
      'p_class_name': className,
      'p_board': board,
      'p_exam_name': examName,
      'p_chapters': chapters,
      'p_sub_topics': subTopics,
      'p_question_count': questionCount,
    }));
  }

  Future<Map<String, dynamic>> deleteExamConfig(int examConfigId) async {
    return Map<String, dynamic>.from(await _rpc('admin_delete_exam_config', {
      'p_token': _adminToken,
      'p_exam_config_id': examConfigId,
    }));
  }

  Future<Map<String, dynamic>> listQuestions() async {
    return Map<String, dynamic>.from(
      await _rpc('admin_list_questions', {'p_token': _adminToken}),
    );
  }

  Future<Map<String, dynamic>> uploadQuestions(
    List<Map<String, dynamic>> questions, {
    bool replaceExisting = false,
  }) async {
    return Map<String, dynamic>.from(await _rpc('admin_upload_questions', {
      'p_token': _adminToken,
      'p_questions': questions,
      'p_replace_existing': replaceExisting,
    }));
  }

  Future<void> updateQuestion(int questionId, Map<String, dynamic> payload) async {
    await _rpc('admin_update_question', {
      'p_token': _adminToken,
      'p_question_id': questionId,
      'p_question_text': payload['question_text'],
      'p_option_a': payload['option_a'],
      'p_option_b': payload['option_b'],
      'p_option_c': payload['option_c'],
      'p_option_d': payload['option_d'],
      'p_correct_option': payload['correct_option'],
      'p_class_name': payload['class_name'],
      'p_board': payload['board'],
      'p_chapter': payload['chapter'],
      'p_sub_topic': payload['sub_topic'],
      'p_is_active': payload['is_active'] ?? true,
    });
  }

  Future<void> deleteQuestion(int questionId) async {
    await _rpc('admin_delete_question', {
      'p_token': _adminToken,
      'p_question_id': questionId,
    });
  }

  Future<Map<String, dynamic>> clearQuestions() async {
    return Map<String, dynamic>.from(
      await _rpc('admin_clear_questions', {'p_token': _adminToken}),
    );
  }
}
