import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'permit_evidence.dart';

String newId() => DateTime.now().microsecondsSinceEpoch.toString();
String dayKey(DateTime date) => date.toIso8601String().substring(0, 10);

class Person {
  Person({required this.id, required this.name, required this.username, this.isAdmin = false,this.hourlyRate,this.isActive = true,this.isDeleted = false,this.requestedRole = 'member'});
  final String id, name, username;
  final bool isAdmin;
  final bool isActive;
  final bool isDeleted;
  final String requestedRole;
  final double? hourlyRate;
  factory Person.fromJson(Map<String, dynamic> m) => Person(
    id: m['id'] as String, name: m['name'] as String,
    username: m['username'] as String, isAdmin: m['isAdmin'] == true,
    isActive:m['isActive'] != false,
    isDeleted:m['isDeleted'] == true,
    requestedRole:(m['requestedRole'] as String?) ?? 'member',
    hourlyRate:(m['hourlyRate'] as num?)?.toDouble());
  Map<String, dynamic> toJson() => {'id':id,'name':name,'username':username,'isAdmin':isAdmin,'isActive':isActive,'isDeleted':isDeleted,'requestedRole':requestedRole,'hourlyRate':hourlyRate};
}
class CrewTeam {
  CrewTeam({required this.id, required this.name, required this.description,
    required this.memberIds,this.permanentMemberIds=const [],this.permanentEngineerId,this.responsibleEngineerId,this.leaderId});
  final String id, name, description;
  final List<String> memberIds;
  final List<String> permanentMemberIds;
  final String? permanentEngineerId,responsibleEngineerId,leaderId;
  factory CrewTeam.fromJson(Map<String, dynamic> m) => CrewTeam(
    id:m['id'] as String, name:m['name'] as String,
    description:(m['description'] ?? '') as String,
    memberIds:List<String>.from(m['memberIds'] as List? ?? []),
    permanentMemberIds:List<String>.from(m['permanentMemberIds'] as List? ?? []),
    responsibleEngineerId:(m['responsibleEngineerId']??m['permanentEngineerId'])?.toString(),
    leaderId:m['leaderId']?.toString(),permanentEngineerId:m['permanentEngineerId']?.toString());
  Map<String,dynamic> toJson()=>{'id':id,'name':name,'description':description,
    'memberIds':memberIds,'permanentMemberIds':permanentMemberIds,
    if(responsibleEngineerId!=null)'responsibleEngineerId':responsibleEngineerId,
    if(leaderId!=null)'leaderId':leaderId,'permanentEngineerId':permanentEngineerId};
}
class GroupMember {
  GroupMember({required this.personId, required this.role, required this.assignedOn});
  final String personId, role, assignedOn;
  factory GroupMember.fromJson(Map<String,dynamic> m)=>GroupMember(
    personId:m['personId'] as String,role:(m['role'] ?? 'member') as String,
    assignedOn:(m['assignedOn'] ?? dayKey(DateTime.now())) as String);
  Map<String,dynamic> toJson()=>{'personId':personId,'role':role,'assignedOn':assignedOn};
}
String canonicalTeamRole(String value) {
  final role=value.trim().toLowerCase();
  return const {'team leader','teamleader','team_leader','team-leader'}.contains(role)
      ? 'supervisor' : role;
}

class GroupTeamAssignment {
  GroupTeamAssignment({required this.teamId,required this.role,required this.assignedOn,
    this.memberRoles});
  final String teamId,role,assignedOn;
  // Server-calculated roles for this exact group/team pair. A missing entry
  // in a supplied roster is a denial. Older servers omit the map entirely.
  final Map<String,String>? memberRoles;
  factory GroupTeamAssignment.fromJson(Map<String,dynamic> m)=>GroupTeamAssignment(
    teamId:m['teamId'] as String,role:canonicalTeamRole((m['role']??'auto') as String),
    memberRoles:m['memberRoles']==null?null:Map<String,String>.from(m['memberRoles'] as Map),
    assignedOn:(m['assignedOn']??dayKey(DateTime.now())) as String);
  Map<String,dynamic> toJson({bool includeRoles=true})=>{
    'teamId':teamId,'role':role,'assignedOn':assignedOn,
    if(includeRoles&&memberRoles!=null)'memberRoles':memberRoles
  };

  String roleFor(Person person,{String? teamEngineer}) {
    if(!person.isActive||person.isDeleted||person.isAdmin)return '';
    // Only an approved room role can grant leadership. A registration role or
    // the old "all supervisors" team policy is never a leader appointment.
    final approved=memberRoles;
    final value=approved!=null?canonicalTeamRole(approved[person.id]??''):
      role=='engineer'&&teamEngineer==person.id||role=='auto'&&canonicalTeamRole(person.requestedRole)=='engineer'
        ?'engineer':'member';
    return const {'member','supervisor','engineer'}.contains(value)?value:'';
  }
}

class WorkGroup {
  WorkGroup({required this.id,required this.name,required this.description,
    this.imageBase64,required this.members,this.teamAssignments=const []});
  final String id, name, description;
  final String? imageBase64;
  final List<GroupMember> members;
  final List<GroupTeamAssignment> teamAssignments;
  factory WorkGroup.fromJson(Map<String,dynamic> m)=>WorkGroup(
    id:m['id'] as String,name:m['name'] as String,
    description:(m['description'] ?? '') as String,
    imageBase64:m['imageBase64'] as String?,
    members:(m['members'] as List? ?? []).map((e)=>GroupMember.fromJson(Map<String,dynamic>.from(e as Map))).toList(),
    teamAssignments:(m['teamAssignments'] as List? ?? [])
        .map((e)=>GroupTeamAssignment.fromJson(Map<String,dynamic>.from(e as Map))).toList());
  Map<String,dynamic> toJson()=>{'id':id,'name':name,'description':description,
    'imageBase64':imageBase64,'members':members.map((e)=>e.toJson()).toList(),
    'teamAssignments':teamAssignments.map((e)=>e.toJson()).toList()};
  String roleOf(String userId) {
    for(final m in members){if(m.personId==userId)return canonicalTeamRole(m.role);}
    return '';
  }
}
class GroupEvent {
  GroupEvent({required this.id,required this.groupId,required this.kind,
    required this.authorId,required this.text,required this.timestamp,this.referenceId,this.teamId});
  final String id,groupId,kind,authorId,text,timestamp;
  final String? referenceId,teamId;
  factory GroupEvent.fromJson(Map<String,dynamic> m)=>GroupEvent(
    id:m['id'] as String,groupId:m['groupId'] as String,kind:m['kind'] as String,
    authorId:m['authorId'] as String,text:(m['text'] ?? '') as String,
    timestamp:m['timestamp'] as String,referenceId:m['referenceId'] as String?,teamId:m['teamId']?.toString());
  Map<String,dynamic> toJson()=>{'id':id,'groupId':groupId,'kind':kind,
    'authorId':authorId,'text':text,'timestamp':timestamp,'referenceId':referenceId,'teamId':teamId};
}
class EngineerApproval {
  const EngineerApproval({required this.engineerId,required this.engineerName,required this.approvedAt});
  final String engineerId,engineerName,approvedAt;
  factory EngineerApproval.fromJson(Map<String,dynamic> m)=>EngineerApproval(
    engineerId:m['engineerId'] as String,engineerName:m['engineerName'] as String,
    approvedAt:m['approvedAt'] as String);
  Map<String,dynamic> toJson()=>{'engineerId':engineerId,'engineerName':engineerName,
    'approvedAt':approvedAt};
}
class AttendanceAlreadyPublished implements Exception {
  AttendanceAlreadyPublished(DateTime date):workDate=dayKey(date);
  final String workDate;
  @override String toString()=>'Attendance has already been published for this group and team on $workDate. Choose another work date.';
}

class AttendanceLocked implements Exception {
  const AttendanceLocked();
  @override String toString() => 'Publishing is locked. Request admin approval for this work date.';
}

class AttendanceGate {
  const AttendanceGate(this.status, {this.recheckAfterSeconds});
  final String status;
  final int? recheckAfterSeconds;
  bool get canPublish => status == 'open' || status == 'approved';
  bool get published => status == 'published';

  factory AttendanceGate.fromJson(Map<dynamic, dynamic> data) {
    if (data['published'] == true) return const AttendanceGate('published');
    // Older servers only return the duplicate flag.
    final status = data['status']?.toString() ?? (data['published'] == false ? 'open' : 'unavailable');
    return AttendanceGate(status, recheckAfterSeconds: (data['recheckAfterSeconds'] as num?)?.toInt());
  }
}

class LateAttendanceRequest {
  const LateAttendanceRequest({required this.id, required this.requesterName, required this.groupName,
    required this.teamName, required this.workDate});
  final String id, requesterName, groupName, teamName, workDate;
  factory LateAttendanceRequest.fromJson(Map<String, dynamic> data) => LateAttendanceRequest(
    id: data['id'] as String, requesterName: data['requesterName'] as String,
    groupName: data['groupName'] as String, teamName: (data['teamName'] as String?) ?? 'Group',
    workDate: (data['workDate'] as String).split('T').first,
  );
}

class AttendanceRoutingOptions {
  const AttendanceRoutingOptions(this.companies,this.engineers,this.permanentWorkerIds,{this.workerIds});
  final List<String>? workerIds;
  final List<String> companies,permanentWorkerIds;
  final Map<String,String> engineers;
}
class AttendanceReport {
  AttendanceReport({required this.id,required this.groupId,required this.date,
    required this.authorId,required this.createdAt,required this.present,
    this.hours=const {},this.rateSnapshot=const {},this.otMultiplier=1.0,
    this.permit,this.groupName='',this.approvals=const {},this.isSuperseded,this.teamId,
    this.teamName='',this.publisherName='',this.memberNames=const {},this.assignedEngineerIds,this.workEventId,this.workplace="",this.workedUnderCompany="",this.reviewEngineerId,this.reviewEngineerName=""});
  final Map<String,EngineerApproval> approvals;
  // Nullable for local fixture; server-backed records use SQL supersession.
  final bool? isSuperseded;
  final PermitEvidence? permit;
  final String groupName,teamName,publisherName;
  final Map<String,String> memberNames;
  final List<String>? assignedEngineerIds;
  final String? teamId,workEventId,reviewEngineerId;
  final String workplace,workedUnderCompany,reviewEngineerName;
  final String id,groupId,date,authorId,createdAt;
  final Map<String,bool> present;
  final Map<String,double> hours;
  final Map<String,double?> rateSnapshot;
  final double otMultiplier;
  double hoursFor(String personId)=>! (present[personId]??false)?0:
    (hours[personId]??8).clamp(0,24).toDouble();
  double overtimeFor(String personId)=> (hoursFor(personId)-8).clamp(0,24).toDouble();
  double get totalHours=>present.keys.fold<double>(0,(sum,id)=>sum+hoursFor(id));
  double get totalOvertime=>present.keys.fold<double>(0,(sum,id)=>sum+overtimeFor(id));
  factory AttendanceReport.fromJson(Map<String,dynamic> m)=>AttendanceReport(
    id:m['id'] as String,groupId:m['groupId'] as String,teamId:m['teamId']?.toString(),date:m['date'] as String,
    authorId:m['authorId'] as String,createdAt:m['createdAt'] as String,
    present:Map<String,bool>.from(m['present'] as Map? ?? {}),
    hours:(m['hours'] as Map? ?? {}).map((k,v)=>MapEntry(k.toString(),(v as num).toDouble())),
    rateSnapshot:(m['rateSnapshot'] as Map? ?? {}).map((k,v)=>MapEntry(k.toString(),(v as num?)?.toDouble())),
    otMultiplier:(m['otMultiplier'] as num?)?.toDouble()??1.0,
    groupName:(m['groupName'] as String?)??'',
    workEventId:m['workEventId']?.toString(),workplace:(m['workplace']??'').toString(),workedUnderCompany:(m['workedUnderCompany']??'').toString(),reviewEngineerId:m['reviewEngineerId']?.toString(),reviewEngineerName:(m['reviewEngineerName']??'').toString(),teamName:(m['teamName'] as String?)??'',publisherName:(m['publisherName'] as String?)??'',
    memberNames:Map<String,String>.from(m['memberNames'] as Map? ?? {}),
    assignedEngineerIds:(m['assignedEngineerIds'] as List?)?.map((v)=>v.toString()).toList(),
    isSuperseded:m.containsKey('isSuperseded')?m['isSuperseded']==true:null,
    permit:m['permit']==null?null:PermitEvidence.fromJson(Map<String,dynamic>.from(m['permit'] as Map)),
    approvals:(m['approvals'] as Map? ?? {}).map((k,v)=>MapEntry(k.toString(),
      EngineerApproval.fromJson(Map<String,dynamic>.from(v as Map)))));
  Map<String,dynamic> toJson()=>{'id':id,'groupId':groupId,'teamId':teamId,'date':date,
    'authorId':authorId,'createdAt':createdAt,'present':present,
    'hours':hours,'rateSnapshot':rateSnapshot,'otMultiplier':otMultiplier,
    'permit':permit?.toJson(),'workEventId':workEventId,'workplace':workplace,'workedUnderCompany':workedUnderCompany,'reviewEngineerId':reviewEngineerId,'reviewEngineerName':reviewEngineerName,'groupName':groupName,'teamName':teamName,'publisherName':publisherName,
    'memberNames':memberNames,if(assignedEngineerIds!=null)'assignedEngineerIds':assignedEngineerIds,
    if(isSuperseded!=null)'isSuperseded':isSuperseded,
    'approvals':approvals.map((k,v)=>MapEntry(k,v.toJson()))};
  bool get isCytech => reviewEngineerId == null && reviewEngineerName == "Cytech";
  int get fullDays => present.keys.where((id)=>present[id]==true && hoursFor(id)>=8).length;
  String get daysLabel => fullDays==1 ? "1 day" : "$fullDays days";
  int get presentCount=>present.values.where((v)=>v).length;
  int get absentCount=>present.values.where((v)=>!v).length;
}
class GroupComplaint {
  GroupComplaint({required this.id,required this.groupId,required this.authorId,
    required this.text,required this.status,required this.createdAt,this.teamId,this.teamName="",this.authorName=""});
  final String id,groupId,authorId,text,status,createdAt,teamName,authorName;
  final String? teamId;
  factory GroupComplaint.fromJson(Map<String,dynamic> m)=>GroupComplaint(
    id:m['id'] as String,groupId:m['groupId'] as String,authorId:m['authorId'] as String,
    teamId:m['teamId']?.toString(),teamName:(m['teamName']??'').toString(),authorName:(m['authorName']??'').toString(),
    text:m['text'] as String,status:(m['status'] ?? 'Open') as String,
    createdAt:m['createdAt'] as String);
  Map<String,dynamic> toJson()=>{'id':id,'groupId':groupId,'teamId':teamId,'authorId':authorId,
    'text':text,'status':status,'createdAt':createdAt,'authorName':authorName,'teamName':teamName};
}

class WorkNotice {
  WorkNotice({required this.id,required this.authorId,required this.company,
    required this.location,required this.date,required this.reportingTime,
    required this.memberIds,required this.createdAt,this.instructions='',this.teamId,this.groupId});
  final String id,authorId,company,location,date,reportingTime,createdAt,instructions;
  final String? teamId,groupId;
  final List<String> memberIds;
  factory WorkNotice.fromJson(Map<String,dynamic> m)=>WorkNotice(
    id:m['id'] as String,authorId:m['authorId'] as String,
    company:m['company'] as String,location:m['location'] as String,
    date:m['date'] as String,reportingTime:m['reportingTime'] as String,
    createdAt:m['createdAt'] as String,instructions:(m['instructions']??'') as String,
    teamId:m['teamId']?.toString(),groupId:m['groupId']?.toString(),
    memberIds:List<String>.from(m['memberIds'] as List? ?? []));
  Map<String,dynamic> toJson()=>{'id':id,'authorId':authorId,'company':company,
    'location':location,'date':date,'reportingTime':reportingTime,
    'createdAt':createdAt,'instructions':instructions,'memberIds':memberIds,'teamId':teamId,'groupId':groupId};
}

class TeamNotice {
  const TeamNotice({required this.id,required this.groupId,required this.teamId,
    required this.authorId,required this.authorName,required this.title,
    required this.text,required this.createdAt});
  final String id,groupId,teamId,authorId,authorName,title,text,createdAt;
  factory TeamNotice.fromJson(Map<String,dynamic> m)=>TeamNotice(
    id:(m['id']??'').toString(),groupId:(m['groupId']??'').toString(),
    teamId:(m['teamId']??'').toString(),authorId:(m['authorId']??'').toString(),
    authorName:(m['authorName']??'').toString(),
    title:(m['title']??'').toString(),text:(m['text']??'').toString(),
    createdAt:(m['createdAt']??'').toString());
  Map<String,dynamic> toJson()=>{'id':id,'groupId':groupId,'teamId':teamId,
    'authorId':authorId,'authorName':authorName,'title':title,'text':text,
    'createdAt':createdAt};
}

class WorkEvent {
  const WorkEvent({required this.id,required this.groupId,required this.teamId,
    required this.title,required this.description,required this.startDate,
    required this.createdAt,required this.createdByName,
    required this.memberIds,this.endDate,this.endedAt,this.version,
    this.documentName,this.hasDocument=false,this.requiredWorkerCount,this.completedWorkerCount=0,this.canViewDetails=true,this.linkAttendance,this.teamName="",this.memberNames=const {}});
  final String id,groupId,teamId,title,description,startDate,createdAt,createdByName;
  final String? endDate,endedAt,documentName,version;
  final bool hasDocument,canViewDetails;
  final bool? linkAttendance;
  final String teamName;
  final Map<String,String> memberNames;
  bool get canLinkAttendance=>linkAttendance??(!completed&&requiredWorkerCount!=null);
  final int? requiredWorkerCount;
  final int completedWorkerCount;
  final List<String> memberIds;
  bool get completed=>endedAt!=null&&endedAt!.isNotEmpty;
  bool get canEnd {
    if(completed||requiredWorkerCount!=null)return false;
    final today=DateTime.now();
    final day=DateTime(today.year,today.month,today.day);
    final date=DateTime.tryParse(endDate??startDate);
    return date!=null&&!day.isBefore(date);
  }
  factory WorkEvent.fromJson(Map<String,dynamic> j)=>WorkEvent(
    id:(j['id']??'').toString(),groupId:(j['groupId']??'').toString(),
    teamId:(j['teamId']??'').toString(),title:(j['title']??'').toString(),
    description:(j['description']??'').toString(),version:j['version']?.toString(),
    startDate:(j['startDate']??'').toString(),endDate:j['endDate']?.toString(),
    endedAt:j['endedAt']?.toString(),createdAt:(j['createdAt']??'').toString(),
    createdByName:(j['createdByName']??'').toString(),
    memberIds:List<String>.from(j['memberIds'] as List? ?? const []),
    documentName:j['documentName']?.toString(),hasDocument:j['hasDocument']==true,
    canViewDetails:j['canViewDetails']!=false,linkAttendance:j['canLinkAttendance'] as bool?,teamName:(j['teamName']??'').toString(),memberNames:Map<String,String>.from(j['memberNames'] as Map? ?? {}),requiredWorkerCount:(j['requiredWorkerCount'] as num?)?.toInt(),completedWorkerCount:(j['completedWorkerCount'] as num?)?.toInt()??0);
  Map<String,dynamic> toJson()=>{'id':id,'groupId':groupId,'teamId':teamId,
    'title':title,'description':description,'startDate':startDate,'version':version,
    'endDate':endDate,'endedAt':endedAt,'createdAt':createdAt,
    'createdByName':createdByName,'memberIds':memberIds,
    'documentName':documentName,'hasDocument':hasDocument,'requiredWorkerCount':requiredWorkerCount,
    'completedWorkerCount':completedWorkerCount,'canViewDetails':canViewDetails,'canLinkAttendance':linkAttendance,'teamName':teamName,'memberNames':memberNames};
}

class SystemNotification {
  SystemNotification({required this.id,required this.title,required this.message,
    required this.category,required this.priority,required this.audienceType,
    required this.createdByName,required this.createdAt,required this.isRead,
    this.groupId,this.teamId,this.workEventId,this.groupName,this.readAt});
  final String id,title,message,category,priority,audienceType,createdByName,createdAt;
  final String? groupId,teamId,workEventId,groupName,readAt;
  final bool isRead;
  factory SystemNotification.fromJson(Map<String,dynamic> json)=>SystemNotification(
    id:(json['id']??'').toString(),title:(json['title']??'').toString(),
    message:(json['message']??'').toString(),category:(json['category']??'general').toString(),
    priority:(json['priority']??'normal').toString(),
    audienceType:(json['audienceType']??'all').toString(),
    createdByName:(json['createdByName']??'Cytech Manpower').toString(),
    createdAt:(json['createdAt']??'').toString(),isRead:json['isRead']==true,
    groupId:json['groupId']?.toString(),teamId:json['teamId']?.toString(),
    workEventId:json['workEventId']?.toString(),groupName:json['groupName']?.toString(),
    readAt:json['readAt']?.toString());
}

class SentSystemNotification {
  const SentSystemNotification({required this.id,required this.title,
    required this.message,required this.category,required this.priority,
    required this.audienceType,required this.createdByName,required this.createdAt,
    required this.recipientCount,required this.readCount,required this.unreadCount,
    this.groupId,this.teamId,this.groupName});
  final String id,title,message,category,priority,audienceType,createdByName,createdAt;
  final String? groupId,teamId,groupName;
  final int recipientCount,readCount,unreadCount;
  factory SentSystemNotification.fromJson(Map<String,dynamic> json)=>SentSystemNotification(
    id:(json['id']??'').toString(),title:(json['title']??'').toString(),
    message:(json['message']??'').toString(),category:(json['category']??'general').toString(),
    priority:(json['priority']??'normal').toString(),
    audienceType:(json['audienceType']??'all').toString(),
    createdByName:(json['createdByName']??'Cytech Manpower').toString(),
    createdAt:(json['createdAt']??'').toString(),
    recipientCount:(json['recipientCount'] as num?)?.toInt()??0,
    readCount:(json['readCount'] as num?)?.toInt()??0,
    unreadCount:(json['unreadCount'] as num?)?.toInt()??0,
    groupId:json['groupId']?.toString(),teamId:json['teamId']?.toString(),groupName:json['groupName']?.toString());
}

class AppStore extends ChangeNotifier {
  static const storageKey='cytech_manpower_offline_v1';
  final List<Person> people=[];
  final List<CrewTeam> teams=[];
  final List<WorkGroup> groups=[];
  final List<GroupEvent> events=[];
  final List<AttendanceReport> attendance=[];
  final List<LateAttendanceRequest> lateAttendanceRequests=[];
  final List<GroupComplaint> complaints=[];
  final List<WorkNotice> workNotices=[];
  final List<TeamNotice> teamNotices=[];
  final List<WorkEvent> workEvents=[];
  final List<SystemNotification> notifications=[];
  final List<SentSystemNotification> sentNotifications=[];
  int unreadNotificationCount=0;
  double overtimeMultiplier=1.0;
  String currentUserId='admin';
  bool signedIn=false;
  String? storageError;
  SharedPreferences? _prefs;
  bool get includeAdminWorkersInPayroll => false; // Legacy sample admin is not paid.
  Person get me=>person(currentUserId);
  bool get isAdmin=>me.isAdmin;
  bool get canPublishWorkNotice=>isAdmin||groups.any((g)=>
    g.roleOf(currentUserId)=='supervisor'||g.roleOf(currentUserId)=='engineer');
  bool get canViewAvailability=>isAdmin||groups.any((g)=>
    g.roleOf(currentUserId)=='supervisor'||g.roleOf(currentUserId)=='engineer');
  bool get canAppeal=>signedIn&&!isAdmin&&groups.any((g)=>g.roleOf(currentUserId)=='member');
  bool get canViewAppeals=>isAdmin||hasEngineerRole||canAppeal;
  List<WorkNotice> get visibleWorkNotices=>workNotices.where((n)=>isAdmin||n.authorId==currentUserId||n.memberIds.contains(currentUserId)).toList()
    ..sort((a,b)=>b.createdAt.compareTo(a.createdAt));
  Person person(String id)=>people.firstWhere((p)=>p.id==id,orElse:()=>Person(id:id,name:'Unknown member',username:id));
  WorkGroup group(String id)=>groups.firstWhere((g)=>g.id==id);
  CrewTeam team(String id)=>teams.firstWhere((t)=>t.id==id);
  List<String> get allTeamMemberIds=>teams.expand((t)=>t.memberIds).toSet().toList();
  List<CrewTeam> get visibleTeams=>isAdmin?teams:teams.where((t)=>t.memberIds.contains(currentUserId)).toList();
  List<WorkGroup> get visibleGroups=>isAdmin?groups:groups.where(canSee).toList();
  bool isEngineerProfile(Person p)=>!p.isAdmin&&(
    canonicalTeamRole(p.requestedRole)=='engineer'||
    teams.any((t)=>t.responsibleEngineerId==p.id)||
    groups.any((g)=>g.roleOf(p.id)=='engineer'));
  bool isTeamEngineer(Person p)=>p.isActive&&!p.isDeleted&&isEngineerProfile(p);
  String? engineerOf(CrewTeam team){
    final selected=team.responsibleEngineerId??team.permanentEngineerId;
    if(selected!=null&&team.memberIds.contains(selected))return selected;
    return null;
  }
  bool isWorker(Person p,{WorkGroup? group})=>p.isActive&&!p.isDeleted&&!p.isAdmin&&
    canonicalTeamRole(p.requestedRole)!='engineer'&&!teams.any((t)=>t.responsibleEngineerId==p.id)&&
    (group==null?!groups.any((g)=>g.roleOf(p.id)=='engineer'):group.roleOf(p.id)!='engineer');

  List<CrewTeam> get schedulingTeams {
    if(isAdmin)return teams;
    final legacy=groups.any((g)=>g.teamAssignments.isEmpty&&g.roleOf(currentUserId)=='engineer');
    return visibleTeams.where((team){
      final linked=groups.where((g)=>g.teamAssignments.any((l)=>l.teamId==team.id));
      return linked.isEmpty?legacy:linked.any((g)=>
        const {'supervisor','engineer'}.contains(roomRole(g,team.id,currentUserId)));
    }).toList();
  }
  // The same physical team may appear in more than one group. Count the
  // team/person pair only once, but never infer access to an extra room.
  Iterable<(String,String)> _leaderPairs({String? excludingGroup}) sync* {
    for(final t in teams){
      if(t.leaderId!=null)yield (t.id,t.leaderId!);
    }
    for(final g in groups.where((g)=>g.id!=excludingGroup)){
      for(final link in g.teamAssignments){
        final roster=teams.where((t)=>t.id==link.teamId).firstOrNull;
        if(roster==null)continue;
        for(final role in (link.memberRoles??const <String,String>{}).entries){
          if(canonicalTeamRole(role.value)=='supervisor'&&roster.memberIds.contains(role.key)){
            yield (link.teamId,role.key);
          }
        }
      }
    }
  }
  String? leaderOf(String teamId)=>_leaderPairs().where((pair)=>pair.$1==teamId).firstOrNull?.$2;

  String? leadershipConflict(String userId,String teamId,{String? groupId}){
    if(groupId!=null&&!groups.any((g)=>g.id==groupId&&g.teamAssignments.any((l)=>l.teamId==teamId))){
      return 'Link the team to this group in Groups before assigning a Team Leader.';
    }
    for(final (crew,leader) in _leaderPairs()){
      if(crew==teamId&&leader!=userId){
        return person(leader).name+' already leads this team. Change their role to Member first.';
      }
      if(leader==userId&&crew!=teamId){
        return 'This person already leads '+team(crew).name+'. Change that role to Member first.';
      }
    }
    return null;
  }

  List<GroupTeamAssignment> roomLinks(WorkGroup g)=>isAdmin?g.teamAssignments:
    g.teamAssignments.where((link)=>roomRole(g,link.teamId,currentUserId).isNotEmpty).toList();
  List<String> roomMemberIds(WorkGroup g,String? teamId){
    if(!canEnterTeam(g,teamId))return [];
    if(teamId==null)return g.members.map((m)=>m.personId).toList();
    final link=g.teamAssignments.where((x)=>x.teamId==teamId).firstOrNull;
    final roster=teams.where((t)=>t.id==teamId).firstOrNull;
    if(link==null||roster==null)return [];
    final members=roster.memberIds.toSet();
    return people.where((p)=>members.contains(p.id)&&link.roleFor(p).isNotEmpty)
      .map((p)=>p.id).toList();
  }
  String roomRole(WorkGroup g,String? teamId,String userId){
    if(teamId==null)return g.teamAssignments.isEmpty?(isAdmin&&userId==currentUserId?'admin':g.roleOf(userId)):'';
    final link=g.teamAssignments.where((x)=>x.teamId==teamId).firstOrNull;
    if(link==null)return '';
    if(isAdmin&&userId==currentUserId)return 'admin';
    if(!teams.any((t)=>t.id==teamId&&t.memberIds.contains(userId)))return '';
    final profile=people.where((p)=>p.id==userId).firstOrNull;
    final role=profile==null?'':link.roleFor(profile,teamEngineer:engineerOf(team(link.teamId)));
    if(role=='supervisor'&&leadershipConflict(userId,link.teamId)!=null)return 'member';
    return role;
  }
  List<String> attendanceWorkerIds(WorkGroup g,String? teamId){
    final ids=roomMemberIds(g,teamId).toSet();
    final link=g.teamAssignments.where((x)=>x.teamId==teamId).firstOrNull;
    return people.where((p)=>ids.contains(p.id)&&isWorker(p,group:g)&&
      link?.roleFor(p)!='engineer').map((p)=>p.id).toList();
  }
  bool canEnterTeam(WorkGroup g,String? teamId)=>isAdmin?
    (teamId==null?g.teamAssignments.isEmpty:g.teamAssignments.any((l)=>l.teamId==teamId)):
    roomRole(g,teamId,currentUserId).isNotEmpty;
  bool canPublishTeam(WorkGroup g,String? teamId)=>
    ['admin','supervisor'].contains(roomRole(g,teamId,currentUserId));
  bool canComplainTeam(WorkGroup g,String? teamId)=>
    roomRole(g,teamId,currentUserId)=='engineer'&&!isAdmin;
  List<GroupEvent> groupEvents(String id,{String? teamId})=>events.where((e)=>
    e.groupId==id&&e.teamId==teamId).toList()
    ..sort((a,b)=>a.timestamp.compareTo(b.timestamp));
  List<AttendanceReport> reportsFor(String id,{String? teamId})=>attendance.where((a)=>
    a.groupId==id&&a.teamId==teamId).toList()
    ..sort((a,b)=>b.createdAt.compareTo(a.createdAt));
  List<GroupComplaint> complaintsFor(String id,{String? teamId})=>complaints.where((c)=>
    c.groupId==id&&c.teamId==teamId).toList()
    ..sort((a,b)=>b.createdAt.compareTo(a.createdAt));
  List<TeamNotice> teamNoticesFor(String groupId,String teamId)=>teamNotices
    .where((n)=>n.groupId==groupId&&n.teamId==teamId).toList()
    ..sort((a,b)=>b.createdAt.compareTo(a.createdAt));
  List<WorkEvent> workEventsFor(String groupId,String teamId)=>workEvents
    .where((e)=>e.groupId==groupId&&e.teamId==teamId).toList()
    ..sort((a,b)=>b.startDate.compareTo(a.startDate)==0?
      b.createdAt.compareTo(a.createdAt):b.startDate.compareTo(a.startDate));
  bool canSee(WorkGroup g)=>isAdmin||(g.teamAssignments.isEmpty
    ?g.members.any((m)=>m.personId==currentUserId):roomLinks(g).isNotEmpty);
  bool canPublish(WorkGroup g)=>isAdmin||(g.teamAssignments.isEmpty
    ?canPublishTeam(g,null):roomLinks(g).any((l)=>canPublishTeam(g,l.teamId)));
  bool canComplain(WorkGroup g)=>g.roleOf(currentUserId)=='engineer'&&!isAdmin;
  bool canReview(WorkGroup g)=>canPublish(g);
  bool get hasEngineerRole=>signedIn&&!isAdmin&&groups.any((g)=>g.roleOf(currentUserId)=='engineer');
  AttendanceReport? attendanceById(String id){
    for(final a in attendance){if(a.id==id)return a;}return null;
  }
  bool isCurrentAttendance(AttendanceReport report)=>
    report.isSuperseded!=null ? !report.isSuperseded! : !attendance.any((a)=>
    a.groupId==report.groupId&&a.teamId==report.teamId&&a.date==report.date&&
    (a.createdAt.compareTo(report.createdAt)>0||
      (a.createdAt==report.createdAt&&a.id.compareTo(report.id)>0)));
  bool canReviewGroup(String groupId)=>signedIn&&!isAdmin&&groups.any((g)=>g.id==groupId&&g.roleOf(currentUserId)=='engineer');
  List<GroupComplaint> get engineerIssues=>complaints.where((c)=>canReviewGroup(c.groupId)).toList()
    ..sort((a,b)=>b.createdAt.compareTo(a.createdAt));
  List<String> assignedEngineers(AttendanceReport report){
    if(report.isCytech)return const [];
    if(report.reviewEngineerId!=null)return [report.reviewEngineerId!];
    if(report.assignedEngineerIds!=null)return report.assignedEngineerIds!;
    for(final g in groups){
      if(g.id==report.groupId)return g.members.where((m)=>m.role=='engineer')
        .map((m)=>m.personId).toSet().toList();
    }
    return [];
  }
  bool canInspectAttendance(AttendanceReport report)=>signedIn&&
    (isAdmin||report.authorId==currentUserId||!report.isCytech&&canReviewGroup(report.groupId)&&(report.reviewEngineerId==null||report.reviewEngineerId==currentUserId));
  bool canApproveAttendance(AttendanceReport report)=>!report.isCytech&&canReviewGroup(report.groupId)&&(report.reviewEngineerId==null||report.reviewEngineerId==currentUserId)&&isCurrentAttendance(report)&&
    !report.approvals.containsKey(currentUserId)&&report.authorId!=currentUserId;
  List<AttendanceReport> get engineerPendingAttendance=>hasEngineerRole?
    (attendance.where(canApproveAttendance).toList()
      ..sort((a,b)=>b.date.compareTo(a.date)==0?
        b.createdAt.compareTo(a.createdAt):b.date.compareTo(a.date))):[];
  List<AttendanceReport> get engineerApprovedAttendance=>hasEngineerRole?
    (attendance.where((a)=>canReviewGroup(a.groupId)&&canInspectAttendance(a)&&
      a.approvals.containsKey(currentUserId)).toList()
      ..sort((a,b)=>b.approvals[currentUserId]!.approvedAt.compareTo(
        a.approvals[currentUserId]!.approvedAt))):[];
  bool _approvalSaving=false;
  Future<void> approveAttendance(String reportId)async{
    if(_approvalSaving)throw StateError('An approval is already being saved');
    final report=attendanceById(reportId);
    if(report==null||!canApproveAttendance(report)){
      throw StateError('Only an assigned engineer may approve a current, unapproved attendance notice');
    }
    _approvalSaving=true;
    final engineer=me;
    final approval=EngineerApproval(engineerId:engineer.id,engineerName:engineer.name,
      approvedAt:DateTime.now().toIso8601String());
    final updated=AttendanceReport.fromJson({...report.toJson(),
      'approvals':{...report.approvals.map((k,v)=>MapEntry(k,v.toJson())),
        engineer.id:approval.toJson()}});
    final index=attendance.indexOf(report);
    attendance[index]=updated;
    final previousEvents=List<WorkEvent>.of(workEvents);
    _refreshPoProgress();
    try{
      final prefs=_prefs;
      if(prefs==null||!await prefs.setString(storageKey,jsonEncode(_toJson()))){
        throw StateError('Could not save engineer approval');
      }
    }catch(_){
      final current=attendance.indexWhere((a)=>a.id==reportId);
      if(current>=0&&identical(attendance[current],updated))attendance[current]=report;
      workEvents..clear()..addAll(previousEvents);
      rethrow;
    }finally{_approvalSaving=false;}
    notifyListeners();
  }
  String roleFor(WorkGroup g)=>isAdmin?'Admin':(g.roleOf(currentUserId).isEmpty?'Not assigned':g.roleOf(currentUserId));
  String get currentRole {
    if(isAdmin)return 'Admin';
    final roles=visibleGroups.map((g)=>g.roleOf(currentUserId)).toList();
    if(roles.contains('supervisor'))return 'Supervisor';
    if(roles.contains('engineer'))return 'Engineer';
    return 'Member';
  }
  Future<void> initialize() async {
    seed();
    try {
      _prefs=await SharedPreferences.getInstance();
      final json=_prefs!.getString(storageKey);
      if(json!=null) {
        final m=Map<String,dynamic>.from(jsonDecode(json) as Map);
        _load(m);
      }
    } catch(e){storageError='Local data could not be loaded: $e';}
    notifyListeners();
  }
  void seed(){
    people..clear()..addAll([
      Person(id:'admin',name:'Cytech Administrator',username:'admin',isAdmin:true),
      Person(id:'ayesha',name:'Ayesha Rahman',username:'ayesha',hourlyRate:350),
      Person(id:'fahim',name:'Fahim Ahmed',username:'fahim',hourlyRate:300),
      Person(id:'nabila',name:'Nabila Islam',username:'nabila',hourlyRate:310),
      Person(id:'rafi',name:'Rafi Hasan',username:'rafi',hourlyRate:220),
      Person(id:'tanvir',name:'Tanvir Khan',username:'tanvir',hourlyRate:235),
      Person(id:'sadia',name:'Sadia Noor',username:'sadia',hourlyRate:255),
      Person(id:'imran',name:'Imran Hossain',username:'imran',hourlyRate:290),
    ]);
    teams..clear()..addAll([
      CrewTeam(id:'team-1',name:'Site Operations',description:'Daily deployment and field operations',memberIds:['ayesha','fahim','nabila','rafi']),
      CrewTeam(id:'team-2',name:'Logistics Unit',description:'Warehouse, transportation and site movement',memberIds:['fahim','tanvir','sadia']),
      CrewTeam(id:'team-3',name:'Technical Crew',description:'Installation and engineering support',memberIds:['nabila','rafi','imran']),
    ]);
    groups..clear()..addAll([
      WorkGroup(id:'group-1',name:'Industrial Site Alpha',description:'Morning shift · Site operations',
      members:[
        GroupMember(personId:'ayesha',role:'supervisor',assignedOn:'2026-11-12'),
        GroupMember(personId:'fahim',role:'engineer',assignedOn:'2026-11-12'),
        GroupMember(personId:'nabila',role:'engineer',assignedOn:'2026-11-13'),
        GroupMember(personId:'rafi',role:'member',assignedOn:'2026-11-13'),
      ]),
      WorkGroup(id:'group-2',name:'Warehouse Rotation',description:'Logistics and daily warehouse coverage',
      members:[GroupMember(personId:'fahim',role:'supervisor',assignedOn:'2026-11-12'),GroupMember(personId:'tanvir',role:'member',assignedOn:'2026-11-12'),GroupMember(personId:'sadia',role:'engineer',assignedOn:'2026-11-13')]),
      WorkGroup(id:'group-3',name:'Project Delta',description:'Commissioning and field engineering',
      members:[GroupMember(personId:'nabila',role:'supervisor',assignedOn:'2026-11-11'),GroupMember(personId:'imran',role:'engineer',assignedOn:'2026-11-11'),GroupMember(personId:'rafi',role:'member',assignedOn:'2026-11-12')]),
    ]);
    events..clear()..addAll([
      GroupEvent(id:'ev1',groupId:'group-1',kind:'chat',authorId:'ayesha',text:'Good morning team. Please confirm when you reach the site.',timestamp:'2026-11-13T08:31:00'),
      GroupEvent(id:'ev2',groupId:'group-1',kind:'chat',authorId:'fahim',text:'Engineering equipment checked and ready.',timestamp:'2026-11-13T08:39:00'),
      GroupEvent(id:'ev3',groupId:'group-1',kind:'attendance',authorId:'ayesha',text:'Attendance notice for today',timestamp:'2026-11-13T09:00:00',referenceId:'att-1'),
      GroupEvent(id:'ev4',groupId:'group-1',kind:'complaint',authorId:'fahim',text:'The safety equipment needs replacement before the next shift.',timestamp:'2026-11-13T09:18:00',referenceId:'cmp-1'),
    ]);
    attendance..clear()..add(AttendanceReport(id:'att-1',groupId:'group-1',date:'2026-11-13',authorId:'ayesha',createdAt:'2026-11-13T09:00:00',present:{'ayesha':true,'fahim':true,'nabila':true,'rafi':false},
      hours:{'ayesha':9,'fahim':8,'nabila':10,'rafi':0},
      rateSnapshot:{'ayesha':350,'fahim':300,'nabila':310,'rafi':220}));
    complaints..clear()..add(GroupComplaint(id:'cmp-1',groupId:'group-1',authorId:'fahim',text:'The safety equipment needs replacement before the next shift.',status:'Open',createdAt:'2026-11-13T09:18:00'));
    teamNotices.clear();
    workNotices..clear()..add(WorkNotice(id:'work-1',authorId:'ayesha',company:'Cytech Engineering',location:'North Industrial Plant',date:'2026-11-16',reportingTime:'08:00',memberIds:['fahim','rafi'],createdAt:'2026-11-13T10:10:00',instructions:'Bring safety equipment and report to the site supervisor.'));
  }
  void _load(Map<String,dynamic> m){
    List<T> parse<T>(String key,T Function(Map<String,dynamic>) f)=>
      (m[key] as List? ?? []).map((x)=>f(Map<String,dynamic>.from(x as Map))).toList();
    // Migrate the original v3 sample accounts, which did not have wage fields.
    // Never override any rate explicitly saved by an admin.
    const demoRates=<String,double>{'ayesha':350,'fahim':300,'nabila':310,
      'rafi':220,'tanvir':235,'sadia':255,'imran':290};
    final oldPeople=(m['people'] as List? ?? []).map((value){
      final row=Map<String,dynamic>.from(value as Map);
      if(!row.containsKey('hourlyRate')&&demoRates.containsKey(row['id'])){
        row['hourlyRate']=demoRates[row['id']];
      }
      return Person.fromJson(row);
    });
    people..clear()..addAll(oldPeople);
    teams..clear()..addAll(parse('teams',CrewTeam.fromJson));
    groups..clear()..addAll(parse('groups',WorkGroup.fromJson));
    events..clear()..addAll(parse('events',GroupEvent.fromJson));
    attendance..clear()..addAll(parse('attendance',AttendanceReport.fromJson));
    complaints..clear()..addAll(parse('complaints',GroupComplaint.fromJson));
    workNotices..clear()..addAll(parse('workNotices',WorkNotice.fromJson));
    teamNotices..clear()..addAll(parse('teamNotices',TeamNotice.fromJson));
    workEvents..clear()..addAll(parse('workEvents',WorkEvent.fromJson));
    overtimeMultiplier=(m['overtimeMultiplier'] as num?)?.toDouble()??1.0;
    if(people.isEmpty)seed();
  }
  Map<String,dynamic> _toJson()=>{
    'people':people.map((x)=>x.toJson()).toList(),
    'teams':teams.map((x)=>x.toJson()).toList(),
    'groups':groups.map((x)=>x.toJson()).toList(),
    'events':events.map((x)=>x.toJson()).toList(),
    'attendance':attendance.map((x)=>x.toJson()).toList(),
    'complaints':complaints.map((x)=>x.toJson()).toList(),
    'workNotices':workNotices.map((x)=>x.toJson()).toList(),
    'teamNotices':teamNotices.map((x)=>x.toJson()).toList(),
    'workEvents':workEvents.map((x)=>x.toJson()).toList(),
    'overtimeMultiplier':overtimeMultiplier,
  };
  void changed(){
    notifyListeners();
    if(_prefs!=null){
      unawaited(_prefs!.setString(storageKey,jsonEncode(_toJson())).then((_) {}).catchError((Object e){
        storageError='Unable to save local data: $e';notifyListeners();}));
    }
  }
  void enter({String username='',bool registering=false}){
    if(registering){
      String candidate=username.trim().isEmpty?'newmember':username.trim().toLowerCase();
      if(people.any((p)=>p.username==candidate)){
        candidate=candidate+people.length.toString();
      }
      final id='user-'+newId();
      people.add(Person(id:id,name:username.trim().isEmpty?'New Member':username.trim(),username:candidate));
      currentUserId=id;
      changed();
    } else {
      final match=people.where((p)=>p.username.toLowerCase()==username.trim().toLowerCase());
      currentUserId=match.isNotEmpty?match.first.id:'admin';
    }
    signedIn=true;notifyListeners();
  }
  void demoAs(String id){if(people.any((p)=>p.id==id)){currentUserId=id;signedIn=true;notifyListeners();}}
  void signOut(){signedIn=false;currentUserId='admin';notifyListeners();}
  void saveTeam({String? id,required String name,required String description,
    required List<String> members,List<String>? permanentMembers,String? permanentEngineerId}){
    final old=id==null?null:teams.where((t)=>t.id==id).firstOrNull;
    final selected=members.toSet();
    final permanent=(permanentMembers??old?.permanentMemberIds??[])
      .where(selected.contains).toSet().toList();
    final engineers=people.where((p)=>selected.contains(p.id)&&isTeamEngineer(p)).toList();
    if(engineers.length>1)throw StateError('Choose at most one engineer for this team.');
    final engineer=engineers.firstOrNull?.id;
    if(permanentEngineerId!=null&&permanentEngineerId!=engineer){
      throw StateError('Choose an engineer from this team.');
    }
    if(permanent.contains(engineer))throw StateError('Only workers can be permanent.');
    final item=CrewTeam(id:id??newId(),name:name.trim(),description:description.trim(),
      memberIds:members.toSet().toList(),
      permanentMemberIds:permanent,
      responsibleEngineerId:engineer,
      leaderId:selected.contains(old?.leaderId)?old?.leaderId:null,
      permanentEngineerId:permanent.isEmpty?null:engineer);
    final index=teams.indexWhere((t)=>t.id==id);
    if(index<0){teams.insert(0,item);}else{teams[index]=item;}
    for(final g in groups.where((g)=>g.teamAssignments.any((t)=>t.teamId==item.id)).toList()){
      // Removing a member also discards any room grants. Rejoining does
      // not restore a former leader's permission.
      saveGroupTeams(g.id,g.teamAssignments.map((link){
        if(link.teamId!=item.id||link.memberRoles==null)return link;
        return GroupTeamAssignment(teamId:link.teamId,role:link.role,assignedOn:link.assignedOn,
          memberRoles:{for(final id in selected)id:link.memberRoles![id]??'member'});
      }).toList());
    }
    changed();
  }
  void deleteTeam(String id){
    teams.removeWhere((t)=>t.id==id);
    for(final g in groups.where((g)=>g.teamAssignments.any((t)=>t.teamId==id)).toList()){
      saveGroupTeams(g.id,g.teamAssignments.where((t)=>t.teamId!=id).toList());
    }
    changed();
  }
  String saveGroup({String? id,required String name,required String description,String? imageBase64}){
    final key=id??newId();
    final old=id==null?null:group(id);
    final item=WorkGroup(id:key,name:name.trim(),description:description.trim(),
      imageBase64:imageBase64??old?.imageBase64,members:old?.members??[],
      teamAssignments:old?.teamAssignments??[]);
    final index=groups.indexWhere((x)=>x.id==key);
    if(index<0){groups.insert(0,item);}else{groups[index]=item;}
    changed();return key;
  }
  void deleteGroup(String id){
    if(!isAdmin)throw StateError('Admin only');
    groups.removeWhere((g)=>g.id==id);
    events.removeWhere((e)=>e.groupId==id);
    complaints.removeWhere((e)=>e.groupId==id);
    teamNotices.removeWhere((e)=>e.groupId==id);
    workEvents.removeWhere((e)=>e.groupId==id);
    attendance.removeWhere((e)=>e.groupId==id);
    workNotices.removeWhere((e)=>e.groupId==id);
    notifications.removeWhere((e)=>e.groupId==id);
    changed();
  }
  // Demo/offline mode mirrors server-side team-to-group authorization.
  // Legacy per-person assignments remain until the Admin explicitly links a team.
  void saveGroupTeams(String groupId,List<GroupTeamAssignment> links){
    if(!isAdmin)throw StateError('Admin access required');
    final i=groups.indexWhere((g)=>g.id==groupId);
    if(i<0)throw StateError('Group not found');
    final distinct=links.map((x)=>x.teamId).toSet();
    if(distinct.length!=links.length||links.any((x)=>
       !teams.any((t)=>t.id==x.teamId)||!
       ['auto','member','engineer'].contains(x.role)))
      throw StateError('Select valid existing teams without duplicates');
    final assigned=_leaderPairs(excludingGroup:groupId).toSet();
    final desired=<String,GroupMember>{};
    int priority(String role)=>role=='engineer'?3:role=='supervisor'?2:1;
    for(final link in links){
      final team=teams.firstWhere((t)=>t.id==link.teamId);
      for(final id in team.memberIds){
        final match=people.where((p)=>p.id==id&&p.isActive&&!p.isDeleted&&!p.isAdmin);
        if(match.isEmpty)continue;
        final candidate=match.first;
        final role=link.roleFor(candidate,teamEngineer:engineerOf(team));
        if(role=='supervisor'){
          if(assigned.any((pair)=>(pair.$1==team.id&&pair.$2!=id)||(pair.$2==id&&pair.$1!=team.id))){
            throw StateError('Each team can have one leader and each person can lead one team.');
          }
          assigned.add((team.id,id));
        }
        if(role.isEmpty)continue;
        final old=desired[id];
        if(old==null||priority(role)>priority(old.role))
          desired[id]=GroupMember(personId:id,role:role,assignedOn:link.assignedOn);
      }
    }
    final group=groups[i];
    groups[i]=WorkGroup(id:group.id,name:group.name,description:group.description,
      imageBase64:group.imageBase64,members:desired.values.toList(),
      teamAssignments:List.unmodifiable(links));
    changed();
  }

  void saveAssignments(String groupId,List<GroupMember> members){
    final i=groups.indexWhere((x)=>x.id==groupId);if(i<0)return;
    final g=groups[i];
    groups[i]=WorkGroup(id:g.id,name:g.name,description:g.description,imageBase64:g.imageBase64,
      teamAssignments:g.teamAssignments,
      members:members.fold<List<GroupMember>>([], (acc,m){
        acc.removeWhere((e)=>e.personId==m.personId);
        acc.add(m);return acc;
      }));
    changed();
  }
  void postMessage(String groupId,String text,{String? teamId}){
    if(text.trim().isEmpty||!canEnterTeam(group(groupId),teamId))return;
    events.add(GroupEvent(id:newId(),groupId:groupId,teamId:teamId,kind:'chat',authorId:currentUserId,
      text:text.trim(),timestamp:DateTime.now().toIso8601String()));changed();
  }
  WorkEvent createWorkEvent({required String groupId,required String teamId,
    required String title,String description="",
    required DateTime startDate,DateTime? endDate,
    required List<String> memberIds,String? documentName,int? requiredWorkerCount,WorkEvent? editing}){
    final g=group(groupId);
    if(!isAdmin||!canEnterTeam(g,teamId))throw StateError('Only Admin can manage work events.');
    final ids=memberIds.toSet().toList();
    if(title.trim().length<3||ids.isEmpty||ids.any((id)=>
      !attendanceWorkerIds(g,teamId).contains(id)))throw ArgumentError('Enter title and select Team workers.');
    if(endDate!=null&&dayKey(endDate).compareTo(dayKey(startDate))<0)throw ArgumentError('End date must follow the start date.');
    final index=editing==null?-1:workEvents.indexWhere((e)=>e.id==editing.id&&e.groupId==groupId&&e.teamId==teamId);
    if(editing!=null&&(index<0||workEvents[index].completed||workEvents[index].version!=editing.version)){
      throw StateError('This work event changed or was completed. Refresh and try again.');
    }
    final current=index<0?null:workEvents[index];
    final target=requiredWorkerCount??(current==null?ids.length:current.requiredWorkerCount);
    if(target!=null&&(target<1||target>2147483647))throw ArgumentError('Enter a positive whole worker target.');
    final e=WorkEvent(requiredWorkerCount:target,id:current?.id??newId(),groupId:groupId,teamId:teamId,
      title:title.trim(),description:current?.description??'',version:newId(),
      startDate:dayKey(startDate),endDate:endDate==null?null:dayKey(endDate),
      memberIds:ids,createdAt:current?.createdAt??DateTime.now().toIso8601String(),
      createdByName:current?.createdByName??me.name,documentName:documentName??current?.documentName,
      hasDocument:documentName!=null||current?.hasDocument==true);
    final announcement='Work event: ${e.title}';
    if(current==null){
      workEvents.insert(0,e);
      events.add(GroupEvent(id:newId(),groupId:groupId,teamId:teamId,
        kind:'workevent',authorId:currentUserId,text:announcement,
        timestamp:DateTime.now().toIso8601String(),referenceId:e.id));
    }else{
      workEvents[index]=e;
      final post=events.indexWhere((item)=>item.referenceId==e.id&&item.kind=='workevent');
      if(post>=0)events[post]=GroupEvent.fromJson({...events[post].toJson(),'text':announcement});
      _refreshPoProgress();
    }
    changed();
    return workEvents[index<0?0:index];
  }
  void _refreshPoProgress(){
    for(var i=0;i<workEvents.length;i++){
      final e=workEvents[i],target=e.requiredWorkerCount;
      if(target==null||e.completed)continue;
      final done=<String>{};
      for(final a in attendance.where((a)=>(a.workEventId==e.id||(a.workEventId==null&&a.createdAt.compareTo(e.createdAt)>=0))&&a.groupId==e.groupId&&
        a.teamId==e.teamId&&isCurrentAttendance(a)&&(a.isCytech||a.approvals.isNotEmpty)&&a.date.compareTo(e.startDate)>=0&&
        a.date.compareTo(dayKey(DateTime.now()))<=0)){
        done.addAll(e.memberIds.where((id)=>a.present[id]==true&&a.hoursFor(id)>0));
      }
      workEvents[i]=WorkEvent.fromJson({...e.toJson(),'completedWorkerCount':done.length.clamp(0,target),
        if(done.length>=target)'endedAt':DateTime.now().toUtc().toIso8601String()});
    }
  }
  void endWorkEvent(String groupId,String teamId,String id){
    if(!isAdmin)throw StateError('Only Admin can end events.');
    final i=workEvents.indexWhere((e)=>e.id==id&&e.groupId==groupId&&e.teamId==teamId);
    if(i<0)throw StateError('Work event not found.');
    final e=workEvents[i];
    if(!e.canEnd)throw StateError('PO events close automatically; legacy events cannot end before their planned date.');
    workEvents[i]=WorkEvent.fromJson({...e.toJson(),
      'endedAt':DateTime.now().toUtc().toIso8601String()});
    changed();
  }
  void deleteTeamActivity(String groupId,String teamId,String kind,String id){
    if(!isAdmin)throw StateError('Admin only.');
    if(!group(groupId).teamAssignments.any((x)=>x.teamId==teamId))
      throw StateError('Team not linked to this Group.');
    switch(kind){
      case 'chat':events.removeWhere((e)=>e.id==id&&e.groupId==groupId&&
        e.teamId==teamId&&e.kind=='chat');
      case 'issue':
        complaints.removeWhere((e)=>e.id==id&&e.groupId==groupId&&e.teamId==teamId);
        events.removeWhere((e)=>e.kind=='complaint'&&e.referenceId==id);
      case 'notice':
        teamNotices.removeWhere((e)=>e.id==id&&e.groupId==groupId&&e.teamId==teamId);
        events.removeWhere((e)=>e.kind=='notice'&&e.referenceId==id);
      case 'attendance':
        attendance.removeWhere((e)=>e.id==id&&e.groupId==groupId&&e.teamId==teamId);
        events.removeWhere((e)=>e.kind=='attendance'&&e.referenceId==id);
      case 'workevent':
        workEvents.removeWhere((e)=>e.id==id&&e.groupId==groupId&&e.teamId==teamId);
        events.removeWhere((e)=>e.kind=='workevent'&&e.referenceId==id);
      default:throw ArgumentError('Unknown record type');
    }
    changed();
  }
  void publishTeamNotice(String groupId,String teamId,String title,String message){
    final g=group(groupId);
    if(!canPublishTeam(g,teamId))throw StateError('Team supervisor or Admin required.');
    if(title.trim().length<3||message.trim().isEmpty)throw ArgumentError('Notice title and message required.');
    final now=DateTime.now().toIso8601String(),id=newId();
    teamNotices.insert(0,TeamNotice(id:id,groupId:groupId,teamId:teamId,
      authorId:currentUserId,authorName:me.name,title:title.trim(),
      text:message.trim(),createdAt:now));
    events.add(GroupEvent(id:'event-$id',groupId:groupId,teamId:teamId,
      kind:'notice',authorId:currentUserId,text:title.trim(),
      timestamp:now,referenceId:id));
    changed();
  }
  Future<AttendanceRoutingOptions> attendanceRouting(String groupId,String? teamId) async {
    final g=group(groupId);
    if(!canPublishTeam(g,teamId))throw StateError('Only Team Supervisor or Admin may publish.');
    final ids=attendanceWorkerIds(g,teamId).toSet();
    final companies=workNotices.where((n)=>n.groupId==groupId&&(n.teamId==null||n.teamId==teamId)||
      teamId!=null&&n.groupId==null&&n.teamId==teamId||
      n.groupId==null&&n.teamId==null&&n.memberIds.any(ids.contains)).map((n)=>n.company.trim())
      .where((c)=>c.isNotEmpty).toSet().toList()..sort();
    final engineers={for(final m in g.members.where((m)=>m.role=='engineer'&&m.personId!=currentUserId))
      if(people.any((p)=>p.id==m.personId&&p.isActive&&!p.isDeleted&&!p.isAdmin))m.personId:person(m.personId).name};
    final permanent=teams.where((t)=>t.id==teamId).expand((t)=>t.permanentMemberIds).where(ids.contains).toSet().toList();
    return AttendanceRoutingOptions(companies,engineers,permanent,workerIds:ids.toList());
  }
  bool _publishedOn(String groupId,String? teamId,DateTime date){
    final day=dayKey(date);
    return attendance.any((a)=>a.groupId==groupId&&a.teamId==teamId&&a.date==day&&a.isSuperseded!=true);
  }

  Future<AttendanceGate> attendanceGate(String groupId, String? teamId, DateTime date,
      {bool requestApproval = false}) async {
    if (requestApproval) throw StateError('Admin approval requires a server connection.');
    return AttendanceGate(await attendancePublished(groupId,teamId,date) ? 'published' : 'open');
  }
  Future<void> decideLateAttendance(String id, {required bool approve}) async {
    throw StateError('Admin approval requires a server connection.');
  }
  Future<bool> attendancePublished(String groupId,String? teamId,DateTime date)async{
    if(!signedIn||!canPublishTeam(group(groupId),teamId))throw StateError('Only a supervisor or admin can publish attendance.');
    return _publishedOn(groupId,teamId,date);
  }

  Future<void> postAttendance(String groupId,DateTime date,Map<String,bool> status,
    {Map<String,double>? hours,Map<String,double>? overtimeHours,PermitEvidence? permit,String? teamId,String? workEventId,String? workedUnderCompany,String? reviewEngineerId,String? workplace}) async {
    if(!signedIn)throw StateError('Sign in first');
    final g=group(groupId);
    if(!canPublishTeam(g,teamId))throw StateError('Only this Team supervisor or Admin can publish');
    if(_publishedOn(groupId,teamId,date))throw AttendanceAlreadyPublished(date);
    if(!isAdmin&&(workplace?.trim().isNotEmpty??false))throw StateError('Only Admin can enter a workplace.');
    if(status.isEmpty)throw ArgumentError('Select attendance members');
    if(permit==null||!permit.isValid)throw StateError('Enter the permit number or scan a photo');
    final expected=attendanceWorkerIds(g,teamId).toSet();
    if(status.length!=expected.length||!expected.containsAll(status.keys)){
      throw StateError('Mark each worker present or absent. Engineers only review attendance.');
    }
    if(workedUnderCompany!=null||reviewEngineerId!=null){
      final routes=await attendanceRouting(groupId,teamId);
      if((workedUnderCompany!=null&&!routes.companies.contains(workedUnderCompany))||(reviewEngineerId!=null&&!routes.engineers.containsKey(reviewEngineerId)))
        throw ArgumentError('The selected company or engineer is unavailable.');
    }
    final cleanHours=<String,double>{};
    for(final item in status.entries){
      if(!item.value){cleanHours[item.key]=0;continue;}
      final regular=hours?[item.key]??8.0;
      final extra=overtimeHours?[item.key]??0.0;
      final raw=regular+extra;
      if(overtimeHours!=null&&(!regular.isFinite||!extra.isFinite||regular<0||regular>8||extra<0||extra>16||
          (regular*2)%1!=0||(extra*2)%1!=0||regular!=8)){
        throw ArgumentError('Enter valid regular and overtime hours separately.');
      }
      if(!raw.isFinite||raw<8||raw>24||raw*2%1!=0)throw ArgumentError('Enter one day plus 0–16 overtime hours.');
      cleanHours[item.key]=raw;
    }
    if(workEventId!=null&&!workEvents.any((e)=>e.id==workEventId&&e.groupId==groupId&&e.teamId==teamId&&
      e.canLinkAttendance&&e.startDate.compareTo(dayKey(date))<=0&&dayKey(date).compareTo(dayKey(DateTime.now()))<=0))
      throw ArgumentError('Choose an active Work Event on the attendance date.');
    // A concurrent submission can finish while the routing options are loading.
    if(_publishedOn(groupId,teamId,date))throw AttendanceAlreadyPublished(date);
    final now=DateTime.now().toIso8601String(),id=newId();
    final report=AttendanceReport(id:id,groupId:groupId,teamId:teamId,workEventId:workEventId,date:dayKey(date),
      authorId:currentUserId,createdAt:now,present:Map.of(status),
      hours:cleanHours,rateSnapshot:{for(final personId in status.keys)personId:person(personId).hourlyRate},
      otMultiplier:overtimeMultiplier,permit:permit,groupName:g.name,workplace:workplace?.trim()??"",workedUnderCompany:workedUnderCompany??"Cytech",reviewEngineerId:reviewEngineerId,reviewEngineerName:reviewEngineerId==null?"Cytech":person(reviewEngineerId).name);
    final event=GroupEvent(id:'event-'+id,groupId:groupId,teamId:teamId,kind:'attendance',
      authorId:currentUserId,text:'Official attendance report',timestamp:now,referenceId:id);
    attendance.insert(0,report);events.add(event);
    final previousEvents=List<WorkEvent>.of(workEvents);
    _refreshPoProgress();
    try {
      final prefs=_prefs;
      if(prefs==null||!await prefs.setString(storageKey,jsonEncode(_toJson()))) {
        throw StateError('Could not save attendance on this device');
      }
    } catch (_) {
      attendance.remove(report);events.remove(event);workEvents..clear()..addAll(previousEvents);rethrow;
    }
    notifyListeners();
  }
  void sendComplaint(String groupId,String text,{String? teamId}){
    final g=group(groupId);if(!canComplainTeam(g,teamId)||text.trim().isEmpty)return;
    final now=DateTime.now().toIso8601String(),id=newId();
    complaints.insert(0,GroupComplaint(id:id,groupId:groupId,teamId:teamId,authorId:currentUserId,
      text:text.trim(),status:'Open',createdAt:now));
    events.add(GroupEvent(id:'event-'+id,groupId:groupId,teamId:teamId,kind:'complaint',
      authorId:currentUserId,text:text.trim(),timestamp:now,referenceId:id));changed();
  }

  String registerWorker({required String name,required String username,required double hourlyRate}){
    if(!isAdmin)throw StateError('Admin only');
    if(name.trim().isEmpty||username.trim().isEmpty)throw ArgumentError('Worker name and username required');
    if(!hourlyRate.isFinite||hourlyRate<0||hourlyRate>1000000)throw ArgumentError('Hourly rate out of range');
    if(people.any((p)=>p.username.toLowerCase()==username.trim().toLowerCase()))throw StateError('Username already exists');
    final id='worker-'+newId();
    people.add(Person(id:id,name:name.trim(),username:username.trim().toLowerCase(),hourlyRate:hourlyRate));
    changed();return id;
  }
  void setWorkerRate(String id,{required String name,required String username,required double rate}){
    if(!isAdmin)throw StateError('Admin only');
    if(name.trim().isEmpty||username.trim().isEmpty)throw ArgumentError('Worker name and username required');
    if(!rate.isFinite||rate<0||rate>1000000)throw ArgumentError('Hourly rate out of range');
    if(people.any((p)=>p.id!=id&&p.username.toLowerCase()==username.trim().toLowerCase()))throw StateError('Username already exists');
    final i=people.indexWhere((p)=>p.id==id&& !p.isAdmin);
    if(i<0)throw StateError('Worker not found');
    people[i]=Person(id:id,name:name.trim(),username:username.trim().toLowerCase(),hourlyRate:rate);
    changed();
  }
  void setOvertimeMultiplier(double value){
    if(!isAdmin)throw StateError('Admin only');
    if(![1.0,1.5,2.0].contains(value))throw ArgumentError('Unsupported overtime rate');
    overtimeMultiplier=value;changed();
  }
  void createWorkNotice({required String company,required String location,required DateTime date,
    required String reportingTime,required List<String> memberIds,String instructions='',String? teamId}){
    if(!canPublishWorkNotice)throw StateError('Supervisor or Admin only');
    if(company.trim().isEmpty||location.trim().isEmpty||reportingTime.trim().isEmpty||memberIds.isEmpty){
      throw ArgumentError('Company, location, reporting time and selected members required');
    }
    final crew=schedulingTeams.where((t)=>t.id==teamId).firstOrNull;
    if(crew==null||memberIds.any((id)=>!crew.memberIds.contains(id)||!isWorker(person(id)))){
      throw StateError('Choose workers from a team you manage.');
    }
    workNotices.insert(0,WorkNotice(id:newId(),authorId:currentUserId,teamId:teamId,company:company.trim(),
      location:location.trim(),date:dayKey(date),reportingTime:reportingTime,
      memberIds:memberIds.toSet().toList(),createdAt:DateTime.now().toIso8601String(),
      instructions:instructions.trim()));
    changed();
  }

  void setComplaintStatus(String groupId,String id,String status,{String? teamId}){
    if(!canPublishTeam(group(groupId),teamId))return;
    final i=complaints.indexWhere((c)=>c.id==id&&c.groupId==groupId&&c.teamId==teamId);
    if(i<0)return;final c=complaints[i];
    complaints[i]=GroupComplaint(id:c.id,groupId:c.groupId,teamId:c.teamId,authorId:c.authorId,
      text:c.text,status:status,createdAt:c.createdAt);changed();
  }
}

