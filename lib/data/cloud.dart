import 'dart:async';
import 'dart:convert';
import 'dart:math' show max;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';

/// Shaqaale — cloud sync over Firebase REST, mirroring the other MareegTech
/// apps so it works from any origin with no SDK.
///
///   auth  → identitytoolkit.googleapis.com   (email + password)
///   data  → firestore.googleapis.com/v1      (Bearer idToken)
///
/// One document per storage key, under the signed-in user:
///   shaqaale/{uid}/keys/{hr_employees | hr_payslips | …}
/// Newest-timestamp-wins on pull — one HR office edits at a time.

// Public web API key + project id (shared MareegTech Firebase project). Safe to
// ship: access is Firebase Auth + Firestore rules scoped to the signed-in uid.
const _apiKey = 'AIzaSyCEZxp9W7_h2Nu1qs_wiQdrbXARVb5yvg8';
const _projectId = 'isguul-togdheer';
const _root = 'shaqaale';

/// The MareegTech super-admin. Signs in through the normal login and gets the
/// Companies approval console instead of the HR app.
const kMasterEmail = 'admin@mareegtech.com';

const cloudKeys = [
  'hr_employees', 'hr_attendance', 'hr_leaves', 'hr_payslips',
  'hr_departments', 'hr_settings', 'hr_accounts', 'hr_messages',
];

class SyncInfo {
  final bool has;
  final int employees, payslips;
  const SyncInfo({this.has = false, this.employees = 0, this.payslips = 0});
}

/// A company row in the approval registry.
class Workspace {
  final String uid, email, name;
  final bool approved;
  final int createdAt;
  const Workspace({
    required this.uid,
    this.email = '',
    this.name = '',
    this.approved = false,
    this.createdAt = 0,
  });
}

class Cloud extends ChangeNotifier {
  SharedPreferences? _sp;

  String email = '';
  String uid = '';
  String _idToken = '';
  String _refreshToken = '';
  int _tokenAt = 0;
  bool on = false;

  /// Set when signed in as a STAFF member: the company uid whose data this
  /// device reads/writes (staff have their own Firebase login, linked to the
  /// company by shaqaale_staff/{staffUid}). '' for a company login.
  String staffCompany = '';

  /// Whose data documents to use: the company's, also for a staff login.
  String get dataUid => staffCompany.isNotEmpty ? staffCompany : uid;
  bool busy = false;
  int lastSync = 0;
  String lastError = '';
  String status = 'off'; // off | sync | ok | err

  // Cached approval state, persisted so an offline device still gates correctly.
  bool wsRegistered = false;
  bool wsApproved = false;
  String wsName = '';
  // 30-day trial: start = server createTime of the workspace doc (ms), and
  // the newest server clock seen, so winding the device clock back offline
  // can't restart it. 0 = not known yet.
  int wsCreated = 0;
  int serverNow = 0;
  static const trialDays = 30;

  int get _now => max(DateTime.now().millisecondsSinceEpoch, serverNow);

  /// Whole days left in the free trial (0 once it is over); -1 if unknown.
  int get trialDaysLeft {
    if (wsCreated == 0) return -1;
    final left =
        wsCreated + trialDays * Duration.millisecondsPerDay - _now;
    if (left <= 0) return 0;
    return (left / Duration.millisecondsPerDay).ceil();
  }

  /// A self-registered company that MareegTech hasn't switched on yet.
  bool get onTrial => on && !master && wsRegistered && !wsApproved;
  bool get trialOver => onTrial && trialDaysLeft == 0;

  bool get master =>
      on && email.trim().toLowerCase() == kMasterEmail.trim().toLowerCase();

  /// The HR app runs free for 30 days after a company registers; after that
  /// it is blocked until MareegTech approves (= the plan is paid).
  bool get appBlocked => trialOver;

  final Map<String, bool> _pending = {};
  Timer? _timer;

  void _paint(String s) {
    status = s;
    notifyListeners();
  }

  Future<void> load() async {
    _sp ??= await SharedPreferences.getInstance();
    try {
      final raw = _sp!.getString('hr_cloud');
      if (raw != null && raw.isNotEmpty) {
        final s = Map<String, dynamic>.from(jsonDecode(raw));
        email = (s['email'] ?? '').toString();
        uid = (s['uid'] ?? '').toString();
        staffCompany = (s['staffCompany'] ?? '').toString();
        _refreshToken = (s['refreshToken'] ?? '').toString();
        lastSync = (s['lastSync'] as num?)?.toInt() ?? 0;
        wsRegistered = s['wsRegistered'] == true;
        wsApproved = s['wsApproved'] == true;
        wsName = (s['wsName'] ?? '').toString();
        wsCreated = (s['wsCreated'] as num?)?.toInt() ?? 0;
        serverNow = (s['serverNow'] as num?)?.toInt() ?? 0;
      }
    } catch (_) {}
  }

  Future<void> _save() async {
    _sp ??= await SharedPreferences.getInstance();
    await _sp!.setString(
        'hr_cloud',
        jsonEncode({
          'email': email,
          'uid': uid,
          'staffCompany': staffCompany,
          'refreshToken': _refreshToken,
          'lastSync': lastSync,
          'wsRegistered': wsRegistered,
          'wsApproved': wsApproved,
          'wsName': wsName,
          'wsCreated': wsCreated,
          'serverNow': serverNow,
        }));
  }

  // ── auth ──────────────────────────────────────────────────────────────────
  Uri _authUrl(String m) => Uri.parse(
      'https://identitytoolkit.googleapis.com/v1/accounts:$m?key=$_apiKey');

  Future<Map<String, dynamic>> _auth(String m, String em, String pw) async {
    final r = await http.post(_authUrl(m),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'email': em, 'password': pw, 'returnSecureToken': true}));
    final j = Map<String, dynamic>.from(jsonDecode(r.body));
    if (r.statusCode >= 400) {
      throw CloudError((j['error']?['message'] ?? 'AUTH_FAILED').toString());
    }
    return j;
  }

  Future<void> _applySession(Map<String, dynamic> j) async {
    _idToken = (j['idToken'] ?? '').toString();
    _refreshToken = (j['refreshToken'] ?? '').toString();
    uid = (j['localId'] ?? '').toString();
    _tokenAt = DateTime.now().millisecondsSinceEpoch;
    on = true;
    await _save();
  }

  Future<String> _freshToken() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (_idToken.isNotEmpty && (now - _tokenAt) < 50 * 60 * 1000) return _idToken;
    if (_refreshToken.isEmpty) throw CloudError('NO_SESSION');
    final r = await http.post(
        Uri.parse('https://securetoken.googleapis.com/v1/token?key=$_apiKey'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body:
            'grant_type=refresh_token&refresh_token=${Uri.encodeComponent(_refreshToken)}');
    final j = Map<String, dynamic>.from(jsonDecode(r.body));
    if (j['id_token'] == null) throw CloudError('REFRESH_FAILED');
    _idToken = j['id_token'].toString();
    _refreshToken = (j['refresh_token'] ?? _refreshToken).toString();
    _tokenAt = DateTime.now().millisecondsSinceEpoch;
    await _save();
    return _idToken;
  }

  // ── firestore per-key docs ──────────────────────────────────────────────────
  Uri _docUrl(String key) => Uri.parse(
      'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents/$_root/$dataUid/keys/$key');

  Future<bool> _putKey(String key, String token) async {
    _sp ??= await SharedPreferences.getInstance();
    final raw = _sp!.getString(key);
    if (raw == null) return false;
    final body = jsonEncode({
      'fields': {
        'v': {'stringValue': raw},
        'ts': {'integerValue': DateTime.now().millisecondsSinceEpoch.toString()},
      }
    });
    final r = await http.patch(_docUrl(key),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token'
        },
        body: body);
    if (r.statusCode >= 400) throw CloudError(_httpErr(r));
    return true;
  }

  Future<Map<String, dynamic>?> _getKey(String key, String token) async {
    final r =
        await http.get(_docUrl(key), headers: {'Authorization': 'Bearer $token'});
    if (r.statusCode == 404) return null;
    if (r.statusCode >= 400) throw CloudError(_httpErr(r));
    final doc = Map<String, dynamic>.from(jsonDecode(r.body));
    final f = doc['fields'];
    if (f == null || f['v'] == null) return null;
    return {
      'v': f['v']['stringValue'],
      'ts': int.tryParse((f['ts']?['integerValue'] ?? '0').toString()) ?? 0,
    };
  }

  String _httpErr(http.Response r) {
    try {
      final j = Map<String, dynamic>.from(jsonDecode(r.body));
      return (j['error']?['message'] ?? 'HTTP ${r.statusCode}').toString();
    } catch (_) {
      return 'HTTP ${r.statusCode}';
    }
  }

  // ── push / pull ─────────────────────────────────────────────────────────────
  void queue(String key) {
    if (!on || !cloudKeys.contains(key)) return;
    _pending[key] = true;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 1500), flush);
  }

  Future<void> flush() async {
    if (!on || busy) return;
    final keys = _pending.keys.toList();
    if (keys.isEmpty) return;
    _pending.clear();
    busy = true;
    _paint('sync');
    try {
      final token = await _freshToken();
      for (final k in keys) {
        await _putKey(k, token);
      }
      lastSync = DateTime.now().millisecondsSinceEpoch;
      lastError = '';
      await _save();
      busy = false;
      _paint('ok');
    } catch (e) {
      for (final k in keys) {
        _pending[k] = true;
      }
      lastError = errText(e);
      busy = false;
      _paint('err');
    }
  }

  Future<int> pull({bool force = false}) async {
    if (!on) return 0;
    _sp ??= await SharedPreferences.getInstance();
    busy = true;
    _paint('sync');
    var applied = 0;
    try {
      final token = await _freshToken();
      for (final k in cloudKeys) {
        final remote = await _getKey(k, token);
        if (remote == null) continue;
        final localTs = _sp!.getInt('hr_ts_$k') ?? 0;
        final rts = (remote['ts'] as int?) ?? 0;
        if (!force && rts <= localTs) continue;
        if (_sp!.getString(k) == remote['v']) continue;
        await _sp!.setString(k, remote['v'].toString());
        await _sp!.setInt('hr_ts_$k', rts);
        applied++;
      }
      lastSync = DateTime.now().millisecondsSinceEpoch;
      lastError = '';
      await _save();
      busy = false;
      _paint('ok');
      return applied;
    } catch (e) {
      lastError = errText(e);
      busy = false;
      _paint('err');
      return 0;
    }
  }

  Future<void> pushAll() async {
    if (!on) return;
    for (final k in cloudKeys) {
      _pending[k] = true;
    }
    await flush();
  }

  /// What is already in the cloud for this account? Never inferred from
  /// timestamps — a fresh install has newer stamps than a PC that uploaded
  /// yesterday, which would push the empty device over real data.
  Future<SyncInfo> remoteInfo() async {
    final token = await _freshToken();
    var has = false;
    var emp = 0, pay = 0;
    for (final k in cloudKeys) {
      final r = await _getKey(k, token);
      if (r == null || r['v'] == null) continue;
      var n = 0;
      try {
        final a = jsonDecode(r['v'].toString());
        n = a is List ? a.length : 0;
      } catch (_) {}
      if (k == 'hr_employees') emp = n;
      if (k == 'hr_payslips') pay = n;
      if (n > 0) has = true;
    }
    return SyncInfo(has: has, employees: emp, payslips: pay);
  }

  Future<SyncInfo> localInfo() async {
    _sp ??= await SharedPreferences.getInstance();
    int n(String k) {
      try {
        final a = jsonDecode(_sp!.getString(k) ?? '[]');
        return a is List ? a.length : 0;
      } catch (_) {
        return 0;
      }
    }

    return SyncInfo(employees: n('hr_employees'), payslips: n('hr_payslips'));
  }

  /// Whether the most recent [signIn] got past the password check (false if
  /// it failed at auth, so an older session must NOT be used as if it were it).
  bool lastAuthOk = false;

  Future<SyncInfo> signIn(String em, String pw, {bool isNew = false}) async {
    lastAuthOk = false;
    final j = await _auth(isNew ? 'signUp' : 'signInWithPassword', em, pw);
    final prevUid = dataUid;
    email = em;
    staffCompany = '';
    if ((j['localId'] ?? '').toString() != prevUid) {
      // Unsent edits belong to the previous company — never push them here.
      _timer?.cancel();
      _pending.clear();
      wsRegistered = false;
      wsApproved = false;
      wsCreated = 0;
      wsName = '';
    }
    await _applySession(j);
    lastAuthOk = true;
    _paint('ok');
    return remoteInfo();
  }

  Future<void> signOut() async {
    on = false;
    _idToken = '';
    _refreshToken = '';
    uid = '';
    staffCompany = '';
    email = '';
    wsRegistered = false;
    wsApproved = false;
    wsCreated = 0;
    wsName = '';
    _pending.clear();
    await _save();
    _paint('off');
  }

  // ── company approval registry ──────────────────────────────────────────────
  //  shaqaale_workspaces/{uid}: { email, name, approved, createdAt }.
  //  A company reads/writes only its OWN doc; the master lists all and flips
  //  `approved`. Holds NO HR data — that stays private to each uid.
  Uri _wsUrl([String? u]) => Uri.parse(
      'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents/shaqaale_workspaces/${u ?? uid}');

  Future<void> registerWorkspace(String name) async {
    final token = await _freshToken();
    final body = jsonEncode({
      'fields': {
        'email': {'stringValue': email},
        'name': {'stringValue': name},
        'approved': {'booleanValue': false},
        'createdAt': {
          'integerValue': DateTime.now().millisecondsSinceEpoch.toString()
        },
      }
    });
    final r = await http.patch(_wsUrl(),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token'
        },
        body: body);
    if (r.statusCode >= 400) throw CloudError(_httpErr(r));
  }

  Future<Workspace?> workspaceStatus() async {
    final token = await _freshToken();
    final r = await http.get(_wsUrl(), headers: {'Authorization': 'Bearer $token'});
    if (r.statusCode == 404) return null;
    if (r.statusCode >= 400) throw CloudError(_httpErr(r));
    final doc = Map<String, dynamic>.from(jsonDecode(r.body));
    final f = doc['fields'] ?? {};
    // Both times come from Google's servers, not this device's clock.
    final made = DateTime.tryParse((doc['createTime'] ?? '').toString());
    if (made != null) wsCreated = made.millisecondsSinceEpoch;
    final date = r.headers['date'];
    if (date != null) {
      try {
        final t = parseHttpDate(date);
        if (t > serverNow) serverNow = t;
      } catch (_) {}
    }
    return Workspace(
      uid: uid,
      email: (f['email']?['stringValue'] ?? '').toString(),
      name: (f['name']?['stringValue'] ?? '').toString(),
      approved: f['approved']?['booleanValue'] == true,
    );
  }

  /// Refresh cached approval state (company accounts only). Keeps last-known
  /// values on failure so an offline device still gates correctly.
  Future<void> refreshWorkspace() async {
    if (!on || master || staffCompany.isNotEmpty) return;
    try {
      final ws = await workspaceStatus();
      wsRegistered = ws != null;
      wsApproved = ws?.approved ?? false;
      wsName = ws?.name ?? '';
      await _save();
      notifyListeners();
    } catch (_) {}
  }

  // ── staff cloud logins ─────────────────────────────────────────────────────
  //  Each staff member with a username+password gets their own Firebase login
  //  (synthetic email, created by the company admin's device) plus:
  //    shaqaale_staff/{staffUid}   { company, empId }   → grants that company's data
  //    shaqaale_logins/{username}  { company, authEmail } → lets any phone find it
  static const _base =
      'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents';
  static String loginId(String username) =>
      username.trim().toLowerCase().replaceAll('/', '_');
  static String _staffPw(String pw) => 'shq:$pw'; // Firebase needs >= 6 chars
  String _staffEmail(String empId) =>
      's-${empId.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '')}.${uid.toLowerCase()}@staff.shaqaale.app';
  Uri _path(String p) => Uri.parse('$_base/$p');

  Future<void> _putDoc(String path, Map<String, String> fields, String token) async {
    final r = await http.patch(_path(path),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token'
        },
        body: jsonEncode({
          'fields': {
            for (final e in fields.entries) e.key: {'stringValue': e.value}
          }
        }));
    if (r.statusCode >= 400) throw CloudError(_httpErr(r));
  }

  Future<void> _deleteDoc(String path, String token) async {
    final r = await http
        .delete(_path(path), headers: {'Authorization': 'Bearer $token'});
    if (r.statusCode >= 400 && r.statusCode != 404) {
      throw CloudError(_httpErr(r));
    }
  }

  /// Create the staff member's Firebase login, or bring its password up to
  /// date. Returns the staff uid.
  Future<String> _ensureStaffAccount(String empId, String pw, String oldPw) async {
    final em = _staffEmail(empId);
    try {
      final j = await _auth('signUp', em, _staffPw(pw));
      return (j['localId'] ?? '').toString();
    } on CloudError catch (e) {
      if (!e.code.contains('EMAIL_EXISTS')) rethrow;
    }
    try {
      final j = await _auth('signInWithPassword', em, _staffPw(pw));
      return (j['localId'] ?? '').toString();
    } on CloudError {
      if (oldPw.isEmpty || oldPw == pw) rethrow;
    }
    final j = await _auth('signInWithPassword', em, _staffPw(oldPw));
    final r = await http.post(_authUrl('update'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'idToken': j['idToken'],
          'password': _staffPw(pw),
          'returnSecureToken': false
        }));
    if (r.statusCode >= 400) throw CloudError(_httpErr(r));
    return (j['localId'] ?? '').toString();
  }

  bool _staffSyncing = false;
  bool _staffAgain = false;

  /// Company admin device: make every active staff login usable from any
  /// phone, and revoke logins of removed / deactivated staff. Cheap when
  /// nothing changed (tracked per company in hr_staff_sync_{uid}).
  Future<void> syncStaffLogins(List<Employee> emps) async {
    if (!on || master || staffCompany.isNotEmpty || uid.isEmpty) return;
    if (_staffSyncing) {
      _staffAgain = true;
      return;
    }
    _staffSyncing = true;
    try {
      _sp ??= await SharedPreferences.getInstance();
      final key = 'hr_staff_sync_$uid';
      Map<String, dynamic> rec = {};
      try {
        rec = Map<String, dynamic>.from(jsonDecode(_sp!.getString(key) ?? '{}'));
      } catch (_) {}
      String? token;
      Future<String> tok() async => token ??= await _freshToken();
      final wanted = <String>{};
      for (final e in List<Employee>.from(emps)) {
        if (!e.active || e.username.trim().isEmpty || e.password.isEmpty) continue;
        wanted.add(e.id);
        final r0 = rec[e.id] is Map
            ? Map<String, dynamic>.from(rec[e.id])
            : <String, dynamic>{};
        final u = loginId(e.username);
        final oldU = (r0['u'] ?? '').toString();
        if (oldU == u && r0['p'] == e.password && (r0['sid'] ?? '') != '') {
          continue;
        }
        try {
          final sid = await _ensureStaffAccount(
              e.id, e.password, (r0['p'] ?? '').toString());
          final t = await tok();
          await _putDoc('shaqaale_staff/$sid', {'company': uid, 'empId': e.id}, t);
          await _putDoc('shaqaale_logins/${Uri.encodeComponent(u)}',
              {'company': uid, 'authEmail': _staffEmail(e.id)}, t);
          if (oldU.isNotEmpty && oldU != u) {
            await _deleteDoc('shaqaale_logins/${Uri.encodeComponent(oldU)}', t);
          }
          rec[e.id] = {'u': u, 'p': e.password, 'sid': sid};
        } catch (err) {
          lastError = 'Staff login "${e.username}": ${errText(err)}';
        }
      }
      for (final id in rec.keys.toList()) {
        if (wanted.contains(id)) continue;
        final r0 = rec[id] is Map
            ? Map<String, dynamic>.from(rec[id])
            : <String, dynamic>{};
        try {
          final t = await tok();
          final sid = (r0['sid'] ?? '').toString();
          final u = (r0['u'] ?? '').toString();
          if (sid.isNotEmpty) await _deleteDoc('shaqaale_staff/$sid', t);
          if (u.isNotEmpty) {
            await _deleteDoc('shaqaale_logins/${Uri.encodeComponent(u)}', t);
          }
          rec.remove(id);
        } catch (_) {}
      }
      await _sp!.setString(key, jsonEncode(rec));
    } catch (_) {
    } finally {
      _staffSyncing = false;
    }
    if (_staffAgain) {
      _staffAgain = false;
      await syncStaffLogins(emps);
    }
  }

  /// Staff sign-in from any phone. Returns null when this username has no
  /// cloud staff login (or the lookup can't be reached) so the caller can try
  /// other ways; throws if the login exists but the password is wrong.
  Future<SyncInfo?> staffSignIn(String username, String pw) async {
    lastAuthOk = false;
    Map<String, dynamic> f;
    try {
      final r = await http.get(
          _path('shaqaale_logins/${Uri.encodeComponent(loginId(username))}'));
      if (r.statusCode >= 400) return null;
      f = Map<String, dynamic>.from(jsonDecode(r.body)['fields'] ?? {});
    } catch (_) {
      return null;
    }
    final company = (f['company']?['stringValue'] ?? '').toString();
    final authEmail = (f['authEmail']?['stringValue'] ?? '').toString();
    if (company.isEmpty || authEmail.isEmpty) return null;
    final j = await _auth('signInWithPassword', authEmail, _staffPw(pw));
    if (company != dataUid) {
      _timer?.cancel();
      _pending.clear();
    }
    email = authEmail;
    staffCompany = company;
    wsRegistered = false;
    wsApproved = false;
    wsCreated = 0;
    wsName = '';
    await _applySession(j);
    lastAuthOk = true;
    _paint('ok');
    return remoteInfo();
  }

  /// A signed-in staff member changed their password: update their login too.
  Future<void> updateStaffPassword(String pw) async {
    if (!on || staffCompany.isEmpty) return;
    try {
      final token = await _freshToken();
      final r = await http.post(_authUrl('update'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'idToken': token,
            'password': _staffPw(pw),
            'returnSecureToken': true
          }));
      if (r.statusCode >= 400) return;
      final j = Map<String, dynamic>.from(jsonDecode(r.body));
      if (j['idToken'] != null) {
        _idToken = j['idToken'].toString();
        _refreshToken = (j['refreshToken'] ?? _refreshToken).toString();
        _tokenAt = DateTime.now().millisecondsSinceEpoch;
        await _save();
      }
    } catch (_) {}
  }

  /// Master: list every company.
  Future<List<Workspace>> listWorkspaces() async {
    final token = await _freshToken();
    final url = Uri.parse(
        'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents/shaqaale_workspaces?pageSize=300');
    final r = await http.get(url, headers: {'Authorization': 'Bearer $token'});
    if (r.statusCode >= 400) throw CloudError(_httpErr(r));
    final j = Map<String, dynamic>.from(jsonDecode(r.body));
    final docs = (j['documents'] as List?) ?? [];
    return docs.map((d) {
      final doc = Map<String, dynamic>.from(d);
      final f = doc['fields'] ?? {};
      final nm = (doc['name'] ?? '').toString();
      return Workspace(
        uid: nm.substring(nm.lastIndexOf('/') + 1),
        email: (f['email']?['stringValue'] ?? '').toString(),
        name: (f['name']?['stringValue'] ?? '').toString(),
        approved: f['approved']?['booleanValue'] == true,
        createdAt:
            int.tryParse((f['createdAt']?['integerValue'] ?? '0').toString()) ??
                0,
      );
    }).toList();
  }

  /// Master: approve (or revoke) a company — patches only `approved`.
  Future<void> approveWorkspace(String u, bool approved) async {
    final token = await _freshToken();
    final url = Uri.parse(
        'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents/shaqaale_workspaces/$u?updateMask.fieldPaths=approved');
    final r = await http.patch(url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token'
        },
        body: jsonEncode({
          'fields': {
            'approved': {'booleanValue': approved}
          }
        }));
    if (r.statusCode >= 400) throw CloudError(_httpErr(r));
  }

  Future<int> boot() async {
    await load();
    if (_refreshToken.isEmpty) {
      _paint('off');
      return 0;
    }
    on = true;
    _paint('sync');
    try {
      await _freshToken();
      final n = await pull(force: false);
      await refreshWorkspace();
      return n;
    } catch (e) {
      lastError = errText(e);
      _paint('err');
      return 0;
    }
  }

  static String errText(Object e) {
    final code = e is CloudError ? e.code : e.toString();
    const m = {
      'EMAIL_NOT_FOUND': 'No account with that email',
      'INVALID_PASSWORD': 'Wrong password',
      'INVALID_LOGIN_CREDENTIALS': 'Wrong email or password',
      'EMAIL_EXISTS': 'That email already has an account',
      'WEAK_PASSWORD': 'Password must be at least 6 characters',
      'INVALID_EMAIL': "That email address isn't valid",
      'OPERATION_NOT_ALLOWED': 'Email sign-in is not enabled',
      'NO_SESSION': 'Sign in first',
      'TOO_MANY_ATTEMPTS_TRY_LATER': 'Too many attempts — try later',
    };
    for (final k in m.keys) {
      if (code.contains(k)) return m[k]!;
    }
    if (code.contains('SocketException') ||
        code.contains('Failed host lookup') ||
        code.contains('ClientException')) {
      return 'No internet connection';
    }
    return code;
  }
}

class CloudError implements Exception {
  final String code;
  CloudError(this.code);
  @override
  String toString() => code;
}

/// The one cloud client, shared by the store (sync) and the UI (status).
final cloud = Cloud();

/// "Tue, 22 Dec 2026 10:15:30 GMT" -> ms since epoch (UTC). Throws if odd.
int parseHttpDate(String v) {
  const mons = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
                'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final p = v.trim().split(RegExp(r'\s+'));
  final hms = p[4].split(':').map(int.parse).toList();
  final m = mons.indexOf(p[2]) + 1;
  if (m == 0) throw const FormatException('month');
  return DateTime.utc(int.parse(p[3]), m, int.parse(p[1]), hms[0], hms[1],
          hms[2])
      .millisecondsSinceEpoch;
}
