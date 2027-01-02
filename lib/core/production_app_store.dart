import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import 'app_store.dart';
import 'inventory_models.dart';
import 'manpower_api.dart';
import 'permit_evidence.dart';
import 'push_notification_service.dart';

class WorkerRateEntry {
  const WorkerRateEntry({
    required this.id,
    required this.name,
    required this.username,
    required this.role,
    required this.hourlyRate,
    required this.isActive,
    required this.company,
  });

  final String id;
  final String name;
  final String username;
  final String role;
  final double? hourlyRate;
  final bool isActive;
  final String company;

  factory WorkerRateEntry.fromJson(Map<String, dynamic> json) =>
      WorkerRateEntry(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? 'Unnamed worker',
        username: json['username']?.toString() ?? '',
        role: json['role']?.toString().toLowerCase() ?? 'member',
        hourlyRate: (json['hourlyRate'] as num?)?.toDouble(),
        isActive: json['isActive'] != false,
        company: json['company']?.toString() ?? 'Not assigned yet',
      );
}

class WorkerRateDirectory {
  const WorkerRateDirectory({
    required this.workers,
    required this.rateUnit,
    required this.effectivePolicy,
  });

  final List<WorkerRateEntry> workers;
  final String rateUnit;
  final String effectivePolicy;

  factory WorkerRateDirectory.fromJson(Map<String, dynamic> json) =>
      WorkerRateDirectory(
        workers: (json['workers'] as List? ?? const [])
            .map((item) => WorkerRateEntry.fromJson(
                Map<String, dynamic>.from(item as Map)))
            .toList(growable: false),
        rateUnit: json['rateUnit']?.toString() ?? 'BDT/hour',
        effectivePolicy: json['effectivePolicy']?.toString() ??
            'Rate changes apply to future attendance. Existing attendance keeps its saved rate snapshot.',
      );
}

/// Production-only store. Existing AppStore remains a test fixture for the UI
/// widget tests; the Android entry point instantiates this SQL-backed store.
/// Server permissions are authoritative; no local demo/persona switching.
class ProductionAppStore extends AppStore with WidgetsBindingObserver {
  ProductionAppStore({ManpowerApi? api}):api=api??ManpowerApi();
  @override bool get includeAdminWorkersInPayroll => true;
  final ManpowerApi api;
  final FlutterSecureStorage _secure = const FlutterSecureStorage(
      aOptions: AndroidOptions(encryptedSharedPreferences: true));
  static const _key = 'cytech_manpower_bearer_v1';
  Timer? _poll;
  Future<void>? _refreshFuture;
  int _sessionGeneration=0;
  final Map<String, String> _covers = {};

  @override
  Future<void> initialize() async {
    WidgetsBinding.instance.addObserver(this);
    await PushNotificationService.instance.initialize();
    try {
      api.token = await _secure.read(key: _key);
      if (api.token != null) {
        await refresh();
        signedIn = true;
        _startPolling();
        PushNotificationService.instance.setRealtimeRefreshHandler(() {
          if(signedIn)unawaited(_quietRefresh());
        });
        unawaited(PushNotificationService.instance.bindSession(api));
      }
    } on ManpowerApiException catch (e) {
      if (e.status == 401) {
        await _clearSession();
      } else {
        storageError = 'Cannot connect to Cytech server: ${e.message}';
      }
    } catch (e) {
      storageError = 'Secure session initialization failed: $e';
    }
    notifyListeners();
  }

  Future<String?> authenticate({
    required String username,
    required String password,
    String? name,
    String requestedRole = 'member',
    bool registering = false,
  }) async {
    if (registering) {
      if (name == null || name.trim().length < 2) {
        throw StateError('Enter your full name.');
      }
      if (!const ['member','supervisor','engineer'].contains(requestedRole)) {
        throw ArgumentError('Select a valid workforce role.');
      }
      final registration = Map<String, dynamic>.from(
          await api.request('POST', '/auth/register', body: {
        'name': name.trim(),
        'username': username.trim(),
        'password': password,
        'role': requestedRole
      }) as Map);
      final message = registration['message']?.toString().trim();
      return message == null || message.isEmpty
          ? 'Account request sent. An administrator must assign you to a team and group before you can access workspaces.'
          : message;
    }
    final result = Map<String, dynamic>.from(
        await api.request('POST', '/auth/login', body: {
      'username': username.trim(),
      'password': password
    }) as Map);
    final newToken = result['token'] as String;
    try {
      await _secure.write(key: _key, value: newToken);
      api.token = newToken;
      _sessionGeneration++;
      await refresh();
      signedIn = true;
      storageError = null;
      _startPolling();
      PushNotificationService.instance.setRealtimeRefreshHandler(() {
        if(signedIn)unawaited(_quietRefresh());
      });
      unawaited(PushNotificationService.instance.bindSession(api));
      notifyListeners();
    } catch (e) {
      await _clearSession();
      rethrow;
    }
    return null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state){
    if(state==AppLifecycleState.resumed && signedIn){
      _startPolling();
      unawaited(_quietRefresh());
      unawaited(PushNotificationService.instance.bindSession(api));
    }else if(state!=AppLifecycleState.resumed){
      _poll?.cancel();
    }
  }

  @override
  void dispose(){
    _poll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    PushNotificationService.instance.setRealtimeRefreshHandler(null);
    api.dispose();
    super.dispose();
  }

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 25), (_) {
      if (signedIn) unawaited(_quietRefresh());
    });
  }
  Future<void> _quietRefresh() async {
    try {
      await refresh();
    } catch (e) {
      if (e is ManpowerApiException && e.status == 401) {
        await _clearSession();
      } else {
        storageError = 'Sync unavailable: $e';
        notifyListeners();
      }
    }
  }
  Future<void> _clearSession() async {
    _sessionGeneration++;
    _poll?.cancel();
    PushNotificationService.instance.clearSessionBinding(api);
    PushNotificationService.instance.setRealtimeRefreshHandler(null);
    await _secure.delete(key: _key);
    api.token = null;
    signedIn = false;
    people.clear(); teams.clear(); groups.clear(); events.clear();
    attendance.clear(); complaints.clear(); workNotices.clear(); notifications.clear();
    lateAttendanceRequests.clear();
    teamNotices.clear();workEvents.clear();
    sentNotifications.clear();
    unreadNotificationCount=0;
    _covers.clear();
    // Protected permit scans must not remain cached on a shared device once
    // the user's session is revoked or the user signs out.
    try{
      final root = await getApplicationSupportDirectory();
      final evidence = Directory('${root.path}/manpower-permits');
      if(await evidence.exists())await evidence.delete(recursive:true);
    }catch(e){
      storageError = 'Unable to clear locally cached permit evidence: $e';
    }
    notifyListeners();
  }
  Future<void> logout() async {
    await PushNotificationService.instance.unregisterSession(api);
    try { await api.request('POST', '/auth/logout'); }
    finally { await _clearSession(); }
  }
  @override void signOut() { unawaited(logout()); }
  @override void enter({String username = '', bool registering = false}) {
    throw StateError('Use secure server sign-in with password.');
  }
  @override void demoAs(String id) {
    throw StateError('Role switching is unavailable in production.');
  }

  Future<void> refresh() {
    if(api.token==null)return Future.error(StateError('Sign in to connect.'));
    final existing=_refreshFuture;
    if(existing!=null)return existing;
    final request=_fetchSnapshot();
    _refreshFuture=request;
    return request.whenComplete((){
      if(identical(_refreshFuture,request))_refreshFuture=null;
    });
  }

  Future<void> _fetchSnapshot() async {
    final tokenAtStart=api.token;
    final generationAtStart=_sessionGeneration;
    try {
      final snapshot = Map<String, dynamic>.from(
          await api.request('GET', '/bootstrap') as Map);
      Map<String, dynamic>? notificationSnapshot;
      try {
        notificationSnapshot = Map<String, dynamic>.from(
            await api.request('GET', '/notifications?take=100') as Map);
      } on ManpowerApiException catch (error) {
        // The core workforce session remains usable if the web API is being
        // upgraded ahead of the Android client. Notifications appear as soon
        // as the versioned endpoint is deployed.
        if (error.status == 401) rethrow;
      } catch (_) {
        // Notification delivery is an optional layer; a transient read error
        // must not block attendance, chat, or other workforce screens.
      }
      List<T> parse<T>(String key, T Function(Map<String, dynamic>) fromJson) =>
          (snapshot[key] as List? ?? [])
              .map((e) => fromJson(Map<String, dynamic>.from(e as Map))).toList();
      final newPeople = parse('people', Person.fromJson);
      final snapshotUserId=(snapshot['currentUserId']??'').toString();
      final currentIsAdmin=newPeople.any((person)=>
          person.id==snapshotUserId&&person.isAdmin);
      Map<String,dynamic>? sentNotificationSnapshot;
      if(currentIsAdmin){
        try{
          sentNotificationSnapshot=Map<String,dynamic>.from(
              await api.request('GET','/notifications/sent?take=100') as Map);
        } on ManpowerApiException catch(error){
          if(error.status==401)rethrow;
          // Keep core workforce sync available if delivery tracking is offline.
        } catch(_){
          // A tracking read failure must not block the user's normal workspace.
        }
      }
      final newSentNotifications=(sentNotificationSnapshot?['notifications'] as List? ?? [])
          .map((item)=>SentSystemNotification.fromJson(
              Map<String,dynamic>.from(item as Map))).toList();
      final lateRequests = currentIsAdmin
          ? parse('lateAttendanceRequests', LateAttendanceRequest.fromJson)
          : <LateAttendanceRequest>[];
      final newTeams = parse('teams', CrewTeam.fromJson);
      final rawGroups = (snapshot['groups'] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map)).toList();
      final newGroups = <WorkGroup>[];
      for (final raw in rawGroups) {
        final id = raw['id'] as String;
        final path = raw['imageUrl'] as String?;
        if (path != null && !_covers.containsKey(id)) {
          try { _covers[id] = base64Encode(await api.bytes(path)); }
          catch (_) {/* A missing optional group cover must not block login. */}
        }
        raw['imageBase64'] = _covers[id];
        newGroups.add(WorkGroup.fromJson(raw));
      }
      final newEvents = parse('events', GroupEvent.fromJson);
      final newTeamNotices=parse('teamNotices',TeamNotice.fromJson);
      final newWorkEvents=parse('workEvents',WorkEvent.fromJson);
      final newComplaints = parse('complaints', GroupComplaint.fromJson);
      final newNotices = parse('workNotices', WorkNotice.fromJson);
      final newNotifications=(notificationSnapshot?['notifications'] as List? ?? [])
          .map((item)=>SystemNotification.fromJson(
              Map<String,dynamic>.from(item as Map))).toList();
      final newUnreadNotificationCount=
          (notificationSnapshot?['unreadCount'] as num?)?.toInt() ??
          newNotifications.where((item)=>!item.isRead).length;
      final rawAttendance = (snapshot['attendance'] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map)).toList();
      final newAttendance = <AttendanceReport>[];
      for (final raw in rawAttendance) {
        if (raw['permit'] is Map) {
          final evidence = Map<String, dynamic>.from(raw['permit'] as Map);
          final location = evidence['imagePath'] as String?;
          if (location != null && location.startsWith('/api/v1/manpower/')) {
            final file = await _localEvidencePath(raw['id'] as String);
            if (await File(file).exists() && await File(file).length() > 0) {
              evidence['imagePath'] = file;
            }
            raw['permit'] = evidence;
          }
        }
        newAttendance.add(AttendanceReport.fromJson(raw));
      }
      if(tokenAtStart!=api.token||generationAtStart!=_sessionGeneration)return;
      people..clear()..addAll(newPeople);
      lateAttendanceRequests..clear()..addAll(lateRequests);
      teams..clear()..addAll(newTeams);
      groups..clear()..addAll(newGroups);
      events..clear()..addAll(newEvents);
      teamNotices..clear()..addAll(newTeamNotices);
      workEvents..clear()..addAll(newWorkEvents);
      complaints..clear()..addAll(newComplaints);
      workNotices..clear()..addAll(newNotices);
      notifications..clear()..addAll(newNotifications);
      if(currentIsAdmin){
        if(sentNotificationSnapshot!=null){
          sentNotifications..clear()..addAll(newSentNotifications);
        }
      }else{
        sentNotifications.clear();
      }
      unreadNotificationCount=newUnreadNotificationCount;
      attendance..clear()..addAll(newAttendance);
      currentUserId = snapshotUserId;
      overtimeMultiplier = (snapshot['overtimeMultiplier'] as num).toDouble();
      storageError = null;
      notifyListeners();
    } finally {
      // Keep the snapshot atomic; refresh() clears the in-flight future.
    }
  }

  Future<String> _localEvidencePath(String reportId) async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/manpower-permits');
    if (!await dir.exists()) await dir.create(recursive: true);
    return '${dir.path}/$reportId.jpg';
  }
  Future<void> ensurePermit(String reportId) async {
    final index = attendance.indexWhere((a) => a.id == reportId);
    if (index < 0) return;
    final proof = attendance[index].permit;
    if (proof == null || proof.isValid) return;
    final path = await _localEvidencePath(reportId);
    if (!await File(path).exists() || await File(path).length() == 0) {
      final bytes = await api.bytes('/attendance/$reportId/permit');
      await File(path).writeAsBytes(bytes, flush: true);
    }
    final report = attendance[index];
    attendance[index] = AttendanceReport.fromJson({
      ...report.toJson(),
      'permit': {
        'code': proof.code, 'imagePath': path, 'scannedAt': proof.scannedAt
      }
    });
    notifyListeners();
  }

  Future<void> ensurePermits(Iterable<AttendanceReport> reports) async {
    for (final report in reports) {
      if (report.permit != null) {
        try { await ensurePermit(report.id); }
        catch (e) { storageError = 'Evidence download failed: $e'; }
      }
    }
  }

  Future<T> _submit<T>(Future<T> Function() work) async {
    late final T result;
    try {
      result = await work();
    } on AttendanceLocked {
      // The supervisor can request approval and retry this draft.
      rethrow;
    } on AttendanceAlreadyPublished {
      // The editor shows this conflict beside the date action.
      rethrow;
    } catch(e) {
      storageError='Server did not save changes: $e';
      notifyListeners();
      rethrow;
    }
    // A successful write is definitive. If subsequent syncing fails, never
    // claim it failed to save or encourage a duplicate attendance/notices POST.
    try {
      final pending=_refreshFuture;
      if(pending!=null){try{await pending;}catch(_){/* Refresh again below. */}}
      await refresh();
      storageError=null;
    } catch(e) {
      storageError='Saved to Cytech server, but refreshing the screen failed: $e';
      notifyListeners();
    }
    return result;
  }
  void _background(Future<dynamic> Function() work) {
    unawaited(_submit(work).catchError((Object e) {
      storageError = 'Action failed: $e';
      notifyListeners();
      return null;
    }));
  }

  Future<void> saveTeamRemote({String? id, required String name,
      required String description, required List<String> members,
      List<String>? permanentMembers,String? permanentEngineerId}) async {
    await _submit(() => api.request('POST', '/teams', body: {
      'id': id, 'name': name, 'description': description, 'memberIds': members,
      'permanentMemberIds':permanentMembers,
      if(permanentEngineerId!=null)'permanentEngineerId':permanentEngineerId,
    }));
  }
  @override void saveTeam({String? id, required String name,
      required String description, required List<String> members,
      List<String>? permanentMembers,String? permanentEngineerId}) {
    _background(() => api.request('POST', '/teams', body: {
      'id': id, 'name': name, 'description': description, 'memberIds': members,
      'permanentMemberIds':permanentMembers,
      if(permanentEngineerId!=null)'permanentEngineerId':permanentEngineerId,
    }));
  }
  Future<void> deleteTeamRemote(String id) async =>
      _submit(() => api.request('DELETE', '/teams/$id'));
  @override void deleteTeam(String id) =>
      _background(() => api.request('DELETE', '/teams/$id'));

  Future<String> saveGroupRemote({String? id, required String name,
      required String description, String? imageBase64}) async {
    return _submit(() async {
      final response = Map<String, dynamic>.from(
          await api.request('POST', '/groups', body: {
        'id': id, 'name': name, 'description': description
      }) as Map);
      final groupId = response['id'] as String;
      if (imageBase64 != null && imageBase64.isNotEmpty) {
        final base = await getTemporaryDirectory();
        final path = '${base.path}/cytech-group-$groupId.jpg';
        try {
          await File(path).writeAsBytes(base64Decode(imageBase64), flush: true);
          await api.multipart('/groups/$groupId/image', {},
              fileField: 'image', filePath: path);
          _covers.remove(groupId);
        } finally {
          final f=File(path);if(await f.exists())await f.delete();
        }
      }
      return groupId;
    });
  }
  @override String saveGroup({String? id, required String name,
      required String description, String? imageBase64}) {
    throw StateError('Production groups must use saveGroupRemote().');
  }
  @override void deleteGroup(String id) =>
      _background(() => api.request('POST', '/groups/$id/archive'));

  Future<void> saveGroupTeamsRemote(String groupId,
      List<GroupTeamAssignment> selected) async {
    if(!isAdmin)throw StateError('Admin access required');
    if(selected.any((link)=>canonicalTeamRole(link.role)=='supervisor')){
      throw StateError('Select one Team Leader in Users & roles.');
    }
    await _submit(()=>api.request('PUT','/groups/$groupId/teams',body:{
      'teams':selected.map((e)=>e.toJson(includeRoles:false)).toList()
    }));
  }

  Future<void> saveAssignmentsRemote(String groupId,List<GroupMember> desired) async {
    await _submit(() => api.request('PUT', '/groups/$groupId/assignments', body:{
      'members': desired.map((member)=>member.toJson()).toList(),
    }));
  }
  @override void saveAssignments(String groupId,List<GroupMember> desired) {
    _background(() => api.request('PUT', '/groups/$groupId/assignments', body:{
      'members': desired.map((member)=>member.toJson()).toList(),
    }));
  }
  @override void postMessage(String groupId,String text,{String? teamId}) =>
      _background(() => api.request('POST', '/groups/$groupId/messages',
        body:{'text':text,'teamId':teamId}));
  Future<List<AttendanceReport>> reportsForDates(String from,String through,{
      String? groupId,String? teamId})async{
    final generation=_sessionGeneration;
    final path=Uri(path:'/attendance/reports',queryParameters:{
      'fromDate':from,'toDate':through,if(groupId!=null)'groupId':groupId,if(teamId!=null)'teamId':teamId
    });
    final response=await api.request('GET',path.toString()) as Map;
    if(generation!=_sessionGeneration)throw StateError('Session changed. Reopen the report.');
    return (response['attendance'] as List).map((item)=>
      AttendanceReport.fromJson(Map<String,dynamic>.from(item as Map))).toList();
  }

  Future<String> scanAttendancePermit(String groupId,String? teamId,String path) async {
    final response=await api.multipart('/attendance/scan',{
      'groupId':groupId,if(teamId!=null)'teamId':teamId
    },fileField:'permit',filePath:path);
    if(response is! Map||response['valid']!=true||response['code'] is! String||
        !RegExp(r'^[0-9]{5}$').hasMatch(response['code'] as String)){
      throw StateError('Unable to read the permit number.');
    }
    return response['code'] as String;
  }

  @override Future<AttendanceRoutingOptions> attendanceRouting(String groupId,String? teamId) async {
    final data=await api.request('GET','/groups/$groupId/attendance-routing'+(teamId==null?'':'?teamId=$teamId')) as Map;
    return AttendanceRoutingOptions(List<String>.from(data['companies'] as List),
      {for(final e in data['engineers'] as List)e['id'].toString():e['name'].toString()},
      List<String>.from(data['permanentWorkerIds'] as List),
      workerIds:data['workerIds']==null?null:List<String>.from(data['workerIds'] as List));
  }
  @override
  Future<bool> attendancePublished(String groupId, String? teamId, DateTime date) async =>
      (await attendanceGate(groupId, teamId, date)).published;

  @override
  Future<AttendanceGate> attendanceGate(String groupId, String? teamId, DateTime date,
      {bool requestApproval = false}) async {
    final fields = {'groupId': groupId, 'workDate': dayKey(date), if (teamId != null) 'teamId': teamId};
    final result = requestApproval
        ? await api.request('POST', '/attendance/late-requests', body: fields)
        : await api.request('GET', Uri(path: '/attendance/published', queryParameters: fields).toString());
    return AttendanceGate.fromJson(result as Map);
  }

  @override
  Future<void> decideLateAttendance(String id, {required bool approve}) async {
    if (!isAdmin) throw StateError('Only an admin can review late attendance.');
    try {
      await api.request('POST', '/attendance/late-requests/$id/decide',
          body: {'decision': approve ? 'approve' : 'decline'});
    } on ManpowerApiException catch (error) {
      if (error.status == 409) await _quietRefresh();
      rethrow;
    }
    lateAttendanceRequests.removeWhere((item) => item.id == id);
    notifyListeners();
    await _quietRefresh();
  }

  @override Future<void> postAttendance(String groupId,DateTime date,Map<String,bool> status,
      {Map<String,double>? hours,Map<String,double>? overtimeHours, PermitEvidence? permit,String? teamId,String? workEventId,String? workedUnderCompany,String? reviewEngineerId,String? workplace}) async {
    if (permit==null || !permit.isValid) {
      throw StateError('A verified Work Permit is required.');
    }
    if(!canPublishTeam(group(groupId),teamId))throw StateError('Only Team Supervisor or Admin may publish.');
    final members = status.entries.map((entry) {
      final regular=entry.value?(hours?[entry.key]??8.0):0.0;
      final extra=entry.value?(overtimeHours?[entry.key]??0.0):0.0;
      if(overtimeHours!=null&&(!regular.isFinite||!extra.isFinite||regular<0||regular>8||extra<0||extra>16||
          (regular*2)%1!=0||(extra*2)%1!=0||(extra>0&&regular!=8)))throw ArgumentError('Invalid regular or overtime hours.');
      return {'personId':entry.key,'present':entry.value,'hours':regular+extra,
        if(overtimeHours!=null)'regularHours':regular,if(overtimeHours!=null)'overtimeHours':extra};
    }).toList();
    await _submit(() async {
      try {
        await api.multipartRequest('POST','/attendance/publish',{
          'groupId':groupId,if(teamId!=null)'teamId':teamId,'workDate':dayKey(date),
          if(workplace!=null)'workplace':workplace.trim(),'confirmedCode':permit.code,
          'linesJson':jsonEncode(members),if(workedUnderCompany!=null)'workedUnderCompany':workedUnderCompany,
          if(reviewEngineerId!=null)'reviewEngineerId':reviewEngineerId,if(workEventId!=null)'workEventId':workEventId
        },files:{if(permit.imagePath.isNotEmpty)'permit':permit.imagePath});
      } on ManpowerApiException catch(error){
        if(error.status==409)throw AttendanceAlreadyPublished(date);
        if(error.status==423)throw const AttendanceLocked();
        rethrow;
      }
    });
  }
  @override void sendComplaint(String groupId,String text,{String? teamId}) =>
      _background(() => api.request('POST','/groups/$groupId/complaints',
        body:{'text':text,'teamId':teamId}));
  Future<String> registerWorkerRemote({required String name,required String username,
      required double hourlyRate,required String password,String requestedRole='member'}) async {
    return _submit(() async {
      final result = Map<String,dynamic>.from(await api.request('POST','/workers',
          body:{'name':name,'username':username,
            'hourlyRate':hourlyRate,'password':password,
             'requestedRole':requestedRole}) as Map);
      return result['id'] as String;
    });
  }
  @override String registerWorker({required String name,required String username,
      required double hourlyRate}) {
    throw StateError('Provide an initial password using registerWorkerRemote().');
  }
  @override void setWorkerRate(String id,{required String name,
      required String username,required double rate}) =>
      _background(() => api.request('POST','/workers',
          body:{'id':id,'name':name,'username':username,'hourlyRate':rate}));
  @override void setOvertimeMultiplier(double value) =>
      _background(() => api.request('POST','/settings/overtime',body:{'multiplier':value}));
  Future<void> setOvertimeMultiplierRemote(double value) async {
    await _submit(() => api.request('POST','/settings/overtime',
        body:{'multiplier':value}));
  }
  @override void createWorkNotice({required String company,required String location,
      required DateTime date,required String reportingTime,
      required List<String> memberIds,String instructions='',String? teamId}) =>
      _background(() => api.request('POST','/notices',body:{
        if(teamId!=null)'teamId':teamId,
        'company':company,'location':location,'date':dayKey(date),
        'reportingTime':reportingTime,'memberIds':memberIds,'instructions':instructions
      }));
  @override void setComplaintStatus(String groupId,String id,String status,{String? teamId}) =>
      _background(() => api.request('POST',
        '/groups/$groupId/complaints/$id/status',body:{'status':status,'teamId':teamId}));
  @override Future<void> approveAttendance(String reportId) async {
    await _submit(() => api.request('POST','/attendance/$reportId/approve'));
  }
  Future<void> sendMessageRemote(String groupId,String text,{String? teamId}) async {
    await _submit(() => api.request('POST', '/groups/$groupId/messages',
      body:{'text':text,'teamId':teamId}));
  }
  Future<void> sendComplaintRemote(String groupId,String text,{String? teamId}) async {
    await _submit(() => api.request('POST', '/groups/$groupId/complaints',
      body:{'text':text,'teamId':teamId}));
  }
  Future<void> setComplaintStatusRemote(String groupId,String id,String status,{String? teamId}) async {
    await _submit(() => api.request('POST', '/groups/$groupId/complaints/$id/status',
        body:{'status':status,'teamId':teamId}));
  }
  Future<void> publishTeamNoticeRemote(String groupId,String teamId,String title,String text) async {
    await _submit(() => api.request('POST',
      '/groups/$groupId/teams/$teamId/notices',body:{'title':title,'text':text}));
  }
  Future<void> saveWorkerRemote(String id, {required String name,
      required String username, required double rate}) async {
    await _submit(() => api.request('POST', '/workers',
        body:{'id':id,'name':name,'username':username,'hourlyRate':rate}));
  }
  Future<void> createWorkNoticeRemote({required String company, required String location,
      required DateTime date, required String reportingTime,
      required List<String> memberIds,required String teamId,String instructions='',
      List<String> permanentMemberIds=const []}) async {
    await _submit(() => api.request('POST','/notices',body:{
      'company':company,'location':location,'date':dayKey(date),
      'teamId':teamId,'reportingTime':reportingTime,
      'memberIds':memberIds,'instructions':instructions
    }));
  }

  Future<void> sendSystemNotificationRemote({
    required String title,
    required String message,
    required String category,
    required String priority,
    required String audience,
    String? groupId,
    List<String> recipientIds=const [],
  }) async {
    if(!isAdmin)throw StateError('Administrator access required.');
    await _submit(() => api.request('POST','/notifications',body:{
      'title':title.trim(),'message':message.trim(),'category':category,
      'priority':priority,'audience':audience,'groupId':groupId,
      'recipientIds':recipientIds,
    }));
  }

  Future<void> markSystemNotificationReadRemote(String id) async {
    await _submit(() => api.request('POST','/notifications/$id/read'));
  }

  Future<void> markAllSystemNotificationsReadRemote() async {
    await _submit(() => api.request('POST','/notifications/read-all'));
  }
  Future<void> manageUserRemote({
    required String id,required String name,required String username,
    required String requestedRole,required bool active,
    required double? hourlyRate,String? password,
  }) async {
    if(!isAdmin)throw StateError('Administrator access required.');
    await _submit(() => api.request('POST','/users/$id/manage',body:{
      'name':name,'username':username,'requestedRole':requestedRole,
      'active':active,'hourlyRate':hourlyRate,
      'password':password?.isEmpty==true?null:password
    }));
  }
  /// Permanently deletes the account and its access links on the same SQL
  /// backend used by the web portal. Historical records remain available.
  Future<void> deleteUserRemote(String id) async {
    if(!isAdmin)throw StateError('Administrator access required.');
    if(id==currentUserId)throw StateError('You cannot delete your own account.');
    await _submit(() => api.request('DELETE','/users/$id'));
  }

  /// Reads the same admin-only paid-worker directory used by the MVC page.
  Future<WorkerRateDirectory> loadWorkerRates() async {
    if (!isAdmin) throw StateError('Administrator access required.');
    final response = Map<String, dynamic>.from(
        await api.request('GET', '/admin/worker-rates') as Map);
    return WorkerRateDirectory.fromJson(response);
  }

  /// Changes only MmPeople.HourlyRate through the shared web/API endpoint.
  /// The server preserves historical attendance rate snapshots.
  Future<double> updateWorkerRateRemote({
    required String workerId,
    required double hourlyRate,
  }) async {
    if (!isAdmin) throw StateError('Administrator access required.');
    if (!hourlyRate.isFinite || hourlyRate < 0 || hourlyRate > 1000000 ||
        (hourlyRate * 100 - (hourlyRate * 100).round()).abs() > 0.000001) {
      throw ArgumentError(
          'Enter a rate from 0 to 1,000,000 BDT with up to two decimal places.');
    }
    final response = Map<String, dynamic>.from(await _submit(() => api.request(
        'PUT', '/admin/worker-rates/${Uri.encodeComponent(workerId)}',
        body: {'hourlyRate': hourlyRate})) as Map);
    return (response['hourlyRate'] as num?)?.toDouble() ?? hourlyRate;
  }

  Future<void> assignUserRemote({
    required String userId,required String teamId,
    required String groupId,required String role,
  }) async {
    if(!isAdmin)throw StateError('Administrator access required.');
    final approved=canonicalTeamRole(role);
    if(approved=='engineer'){
      final current=teams.where((t)=>t.id==teamId).firstOrNull?.responsibleEngineerId;
      if(current!=null&&current!=userId){
        throw StateError('This team already has an engineer. Change the engineer in Teams.');
      }
    }
    if(approved=='supervisor'){
      final issue=leadershipConflict(userId,teamId,groupId:groupId);
      if(issue!=null)throw StateError(issue);
    }
    try {
      await _submit(() => api.request('POST','/users/$userId/assign',body:{
        'teamId':teamId,'groupId':groupId,'role':approved
      }));
    } on ManpowerApiException catch(error) {
      if(error.status==409)await _quietRefresh();
      rethrow;
    }
  }

  Future<void> createWorkEventRemote({
    required String groupId,required String teamId,required String title,
    String description="",required DateTime startDate,DateTime? endDate,
    required List<String> memberIds,Uint8List? documentBytes,String? documentName,int? requiredWorkerCount,
    WorkEvent? editing
  }) async {
    final members=memberIds.toSet().toList();
    final g=group(groupId);
    if(!isAdmin||!canEnterTeam(g,teamId))throw StateError('Only Admin can manage work events.');
    if(editing!=null&&(editing.groupId!=groupId||editing.teamId!=teamId||editing.completed||editing.version==null)){
      throw StateError('Refresh the event before editing it.');
    }
    if(title.trim().length<3||members.isEmpty||
       members.any((id)=>!attendanceWorkerIds(g,teamId).contains(id)))
      throw ArgumentError('Provide a title and select Team workers.');
    if(endDate!=null&&dayKey(endDate).compareTo(dayKey(startDate))<0)
      throw ArgumentError('End date cannot precede start date.');
    final path='/groups/$groupId/teams/$teamId/work-events';
    await _submit(()=>api.multipartWorkEvent(editing==null?path:'$path/${editing.id}/edit',{
      if(editing!=null)'version':editing.version!,
      'title':title.trim(),
      'startDate':dayKey(startDate),
      if(endDate!=null)'endDate':dayKey(endDate),
      'memberIdsJson':jsonEncode(members),
      if(requiredWorkerCount!=null)'requiredWorkerCount':requiredWorkerCount.toString()
    },documentBytes:documentBytes,documentName:documentName));
  }

  Future<void> endWorkEventRemote(String groupId,String teamId,String eventId) async {
    if(!isAdmin)throw StateError('Only Admin may end this event.');
    await _submit(()=>api.request('POST',
      '/groups/$groupId/teams/$teamId/work-events/$eventId/end'));
  }

  Future<void> permanentlyDeleteActivityRemote(String groupId,String teamId,
      String kind,String id) async {
    if(!isAdmin)throw StateError('Admin only.');
    await _submit(()=>api.request('DELETE',
      '/groups/$groupId/teams/$teamId/activity/$kind/$id'));
  }

  Future<void> permanentlyDeleteGroupRemote(String id,String confirmation) async {
    if(!isAdmin)throw StateError('Admin only.');
    if(confirmation!=group(id).name)throw ArgumentError('Type the exact Group name.');
    await _submit(()=>api.request('DELETE','/groups/$id',
      body:{'confirmation':confirmation}));
  }

  Future<List<int>> downloadWorkEventDocumentRemote(String groupId,String teamId,
      String eventId) async {
    if(!isAdmin&&!canReviewGroup(groupId))throw StateError('Only Admin and assigned group engineers may access PO documents.');
    return api.bytes('/groups/$groupId/teams/$teamId/work-events/$eventId/document');
  }

  @Deprecated('Archiving is disabled; use typed-confirmation permanent deletion')
  Future<void> archiveGroupRemote(String groupId) async {
    throw StateError('Archiving is no longer available. Use permanent Group deletion.');
  }

  void _requireInventoryAdmin() {
    if (!signedIn || api.token == null) {
      throw StateError('Sign in to manage inventory.');
    }
    if (!isAdmin) throw StateError('Administrator access required.');
  }

  Future<T> _inventoryCall<T>(Future<T> Function() action) async {
    _requireInventoryAdmin();
    try {
      return await action();
    } on ManpowerApiException catch (error) {
      if (error.status == 401) await _clearSession();
      rethrow;
    }
  }

  // Appeals and availability are authoritative SQL records; never store a
  // speculative local approval or reveal other teams' work assignments.
  // Server-authoritative permanent workforce: no locally assumed consent.
  Future<Map<String,dynamic>> loadPermanentWorkRemote() async =>
      Map<String,dynamic>.from(await api.request('GET','/permanent-work') as Map);

  Future<void> setPermanentWorkerRemote({required String workerId,
      required String company,required String location,required bool active,
      String? teamId}) async {
    if(!hasEngineerRole||isAdmin)throw StateError('Only an Engineer can change permanent status.');
    await _submit(()=>api.request('POST','/permanent-work/toggle',body:{
      'workerId':workerId,'teamId':teamId,'company':company.trim(),
      'location':location.trim(),'active':active
    }));
  }

  Future<void> requestPermanentApprovalRemote({required String teamId,
      required DateTime date,required String company,required String location,
      required List<String> memberIds}) async {
    if(!canPublishWorkNotice)throw StateError('Work notice access required.');
    await _submit(()=>api.request('POST','/permanent-work/requests',body:{
      'teamId':teamId,'workDate':dayKey(date),'company':company.trim(),
      'location':location.trim(),'memberIds':memberIds
    }));
  }

  Future<void> reviewPermanentRequestRemote(String id,{required bool approve}) async {
    if(!hasEngineerRole||isAdmin)throw StateError('Engineer approval required.');
    await _submit(()=>api.request('POST',
      '/permanent-work/requests/${Uri.encodeComponent(id)}/review',
      body:{'approve':approve}));
  }

  Future<List<Map<String,dynamic>>> loadAppealsRemote() async {
    final body=Map<String,dynamic>.from(await api.request('GET','/appeals') as Map);
    return (body['appeals'] as List? ?? [])
        .map((a)=>Map<String,dynamic>.from(a as Map)).toList();
  }

  Future<List<Map<String,dynamic>>> loadAvailabilityRemote(DateTime date) async {
    if(!canViewAvailability)throw StateError('Supervisor, Engineer or Admin role required.');
    final body=Map<String,dynamic>.from(
      await api.request('GET','/availability?date=${dayKey(date)}') as Map);
    return (body['workers'] as List? ?? [])
        .map((a)=>Map<String,dynamic>.from(a as Map)).toList();
  }

  Future<void> submitAppealRemote({required String groupId,
      required DateTime workDate,required String category,
      String explanation=''}) async {
    if(!canAppeal)throw StateError('Member group assignment required.');
    await _submit(()=>api.request('POST','/appeals',body:{
      'groupId':groupId,'workDate':dayKey(workDate),
      'category':category,'explanation':explanation.trim()
    }));
  }

  Future<void> cancelAppealRemote(String id) async {
    await _submit(()=>api.request('POST','/appeals/${Uri.encodeComponent(id)}/cancel'));
  }

  Future<void> decideAppealRemote(String id,{required String stage,
      required bool approve}) async {
    if(stage!='engineer'&&stage!='admin')throw ArgumentError('Invalid appeal stage');
    if(stage=='admin'&&!isAdmin)throw StateError('Administrator access required.');
    if(stage=='engineer'&&!hasEngineerRole)throw StateError('Engineer access required.');
    await _submit(()=>api.request('POST',
      '/appeals/${Uri.encodeComponent(id)}/$stage',body:{'approve':approve}));
  }

  Future<List<InventoryItem>> loadInventoryItems({
    bool includeArchived = false,
    String query = '',
  }) => _inventoryCall(() async {
        final path = StringBuffer(
            '/inventory/items?includeArchived=$includeArchived');
        if (query.trim().isNotEmpty) {
          path.write('&q=${Uri.encodeQueryComponent(query.trim())}');
        }
        final result = Map<String, dynamic>.from(
            await api.request('GET', path.toString()) as Map);
        return (result['items'] as List? ?? [])
            .map((entry) => InventoryItem.fromJson(
                Map<String, dynamic>.from(entry as Map)))
            .toList();
      });

  Future<List<InventorySupplier>> loadInventorySuppliers({
    String query = '',
    String stockFilter = 'all',
    int take = 300,
  }) => _inventoryCall(() async {
        final path = StringBuffer(
            '/inventory/suppliers?stock=${Uri.encodeQueryComponent(stockFilter)}&take=${take.clamp(1, 500)}');
        if (query.trim().isNotEmpty) {
          path.write('&q=${Uri.encodeQueryComponent(query.trim())}');
        }
        final result = Map<String, dynamic>.from(
            await api.request('GET', path.toString()) as Map);
        return (result['suppliers'] as List? ?? [])
            .map((entry) => InventorySupplier.fromJson(
                Map<String, dynamic>.from(entry as Map)))
            .toList();
      });

  Future<InventorySupplierDetail> loadInventorySupplier({
    required String id,
    String query = '',
    String productFilter = 'active',
    int take = 500,
  }) => _inventoryCall(() async {
        final path = StringBuffer(
            '/inventory/suppliers/${Uri.encodeComponent(id)}?filter=${Uri.encodeQueryComponent(productFilter)}&take=${take.clamp(1, 500)}');
        if (query.trim().isNotEmpty) {
          path.write('&q=${Uri.encodeQueryComponent(query.trim())}');
        }
        return InventorySupplierDetail.fromJson(Map<String, dynamic>.from(
            await api.request('GET', path.toString()) as Map));
      });

  Future<InventorySupplier> createInventorySupplier({
    required String name,
    required String address,
  }) => _inventoryCall(() async => InventorySupplier.fromJson(
        Map<String, dynamic>.from(await api.request(
          'POST',
          '/inventory/suppliers',
          body: {'name': name.trim(), 'address': address.trim()},
        ) as Map),
      ));

  Future<InventorySupplier> updateInventorySupplier({
    required InventorySupplier supplier,
    required String name,
    required String address,
  }) => _inventoryCall(() async => InventorySupplier.fromJson(
        Map<String, dynamic>.from(await api.request(
          'PUT',
          '/inventory/suppliers/${Uri.encodeComponent(supplier.id)}',
          body: {
            'name': name.trim(),
            'address': address.trim(),
            'rowVersion': supplier.rowVersion,
          },
        ) as Map),
      ));

  Future<void> deleteInventorySupplier(String id) => _inventoryCall(() async {
        await api.request(
            'DELETE', '/inventory/suppliers/${Uri.encodeComponent(id)}');
      });

  Future<InventoryItem> loadInventoryItem(String id) => _inventoryCall(
      () async => InventoryItem.fromJson(Map<String, dynamic>.from(
          await api.request('GET', '/inventory/items/$id') as Map)));

  Future<List<InventoryMovement>> loadInventoryMovements({
    String? itemId,
    int take = 100,
  }) => _inventoryCall(() async {
        final path = StringBuffer('/inventory/movements?take=${take.clamp(1, 500)}');
        if (itemId != null) path.write('&itemId=${Uri.encodeQueryComponent(itemId)}');
        final result = Map<String, dynamic>.from(
            await api.request('GET', path.toString()) as Map);
        return (result['movements'] as List? ?? [])
            .map((entry) => InventoryMovement.fromJson(
                Map<String, dynamic>.from(entry as Map)))
            .toList();
      });

  Future<List<InventoryIssue>> loadOpenInventoryIssues({int take = 100}) =>
      _inventoryCall(() async {
        final result = Map<String, dynamic>.from(await api.request(
            'GET', '/inventory/issues/open?take=${take.clamp(1, 500)}') as Map);
        return (result['issues'] as List? ?? [])
            .map((entry) => InventoryIssue.fromJson(
                Map<String, dynamic>.from(entry as Map)))
            .toList();
      });

  Future<InventoryItem> createInventoryItem({
    required String name,
    required String shopName,
    required String shopAddress,
    required String unitPrice,
    required int initialQuantity,
    required String photoPath,
    String? supplierId,
    String? businessCardPath,
  }) => _inventoryCall(() async {
        final files = <String, String>{'photo': photoPath};
        if (businessCardPath != null) files['businessCard'] = businessCardPath;
        final fields = <String, String>{
          'name': name.trim(),
          'shopName': shopName.trim(),
          'shopAddress': shopAddress.trim(),
          'unitPrice': unitPrice.trim(),
          'initialQuantity': initialQuantity.toString(),
        };
        if (supplierId != null && supplierId.isNotEmpty) {
          fields['supplierId'] = supplierId;
        }
        final result = Map<String, dynamic>.from(await api.multipartRequest(
          'POST',
          '/inventory/items',
          fields,
          files: files,
        ) as Map);
        return InventoryItem.fromJson(result);
      });

  Future<InventoryItem> updateInventoryItem({
    required InventoryItem item,
    required String rowVersion,
    required String name,
    required String shopName,
    required String shopAddress,
    required String unitPrice,
    String? supplierId,
    String? photoPath,
    String? businessCardPath,
    bool removeBusinessCard = false,
  }) => _inventoryCall(() async {
        final files = <String, String>{};
        if (photoPath != null) files['photo'] = photoPath;
        if (businessCardPath != null) files['businessCard'] = businessCardPath;
        final fields = <String, String>{
          'name': name.trim(),
          'shopName': shopName.trim(),
          'shopAddress': shopAddress.trim(),
          'unitPrice': unitPrice.trim(),
          'rowVersion': rowVersion,
          'removeBusinessCard': removeBusinessCard.toString(),
        };
        if (supplierId != null && supplierId.isNotEmpty) {
          fields['supplierId'] = supplierId;
        }
        final result = Map<String, dynamic>.from(await api.multipartRequest(
          'PUT',
          '/inventory/items/${item.id}',
          fields,
          files: files,
        ) as Map);
        return InventoryItem.fromJson(result);
      });

  Future<Map<String, dynamic>> deleteOrArchiveInventoryItem(String id) =>
      _inventoryCall(() async => Map<String, dynamic>.from(await api.request(
          'DELETE', '/inventory/items/$id') as Map));

  Future<InventoryItem> restoreInventoryItem(String id) => _inventoryCall(
      () async => InventoryItem.fromJson(Map<String, dynamic>.from(
          await api.request('POST', '/inventory/items/$id/restore') as Map)));

  Future<List<int>> loadInventoryPhoto(String itemId) => _inventoryCall(
      () => api.bytes('/inventory/items/$itemId/photo'));

  Future<List<int>> loadInventoryBusinessCard(String itemId) => _inventoryCall(
      () => api.bytes('/inventory/items/$itemId/business-card'));

  Future<InventoryStockResult> receiveInventoryStock({
    required String itemId,
    required int quantity,
    required String requestId,
    String? reason,
  }) => _inventoryCall(() async => InventoryStockResult.fromJson(
        Map<String, dynamic>.from(await api.request(
          'POST',
          '/inventory/items/$itemId/stock/receive',
          body: {
            'quantity': quantity,
            'reason': reason?.trim(),
            'requestId': requestId,
          },
        ) as Map),
      ));

  Future<InventoryStockResult> issueInventoryStock({
    required String itemId,
    required int quantity,
    required String recipientName,
    required String requestId,
    String? reason,
  }) => _inventoryCall(() async => InventoryStockResult.fromJson(
        Map<String, dynamic>.from(await api.request(
          'POST',
          '/inventory/items/$itemId/stock/issues',
          body: {
            'quantity': quantity,
            'recipientName': recipientName.trim(),
            'reason': reason?.trim(),
            'requestId': requestId,
          },
        ) as Map),
      ));

  Future<InventoryStockResult> correctInventoryIssue({
    required String issueId,
    required int targetQuantity,
    required String reason,
    required String requestId,
  }) => _inventoryCall(() async => InventoryStockResult.fromJson(
        Map<String, dynamic>.from(await api.request(
          'POST',
          '/inventory/issues/$issueId/correct',
          body: {
            'targetQuantity': targetQuantity,
            'reason': reason.trim(),
            'requestId': requestId,
          },
        ) as Map),
      ));

  Future<InventoryStockResult> settleInventoryIssue({
    required String issueId,
    required int usedQuantity,
    required int returnedQuantity,
    required String requestId,
    String? reason,
  }) => _inventoryCall(() async => InventoryStockResult.fromJson(
        Map<String, dynamic>.from(await api.request(
          'POST',
          '/inventory/issues/$issueId/settle',
          body: {
            'usedQuantity': usedQuantity,
            'returnedQuantity': returnedQuantity,
            'reason': reason?.trim(),
            'requestId': requestId,
          },
        ) as Map),
      ));

}

