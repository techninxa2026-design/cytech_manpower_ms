import 'dart:async';
import 'dart:convert';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:cytech_mms/core/attendance_selection.dart';
import 'package:cytech_mms/screens/work_permit_field.dart';
import 'package:cytech_mms/screens/attendance_download.dart';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:cytech_mms/core/permit_evidence.dart';
import 'package:cytech_mms/core/permit_matcher.dart';
import 'package:cytech_mms/screens/attendance_records.dart';
import 'package:cytech_mms/screens/late_attendance_queue.dart';
import 'package:cytech_mms/screens/users_center.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cytech_mms/main.dart';
import 'package:cytech_mms/core/app_store.dart';
import 'package:cytech_mms/core/workforce_controller.dart';
import 'package:cytech_mms/core/production_app_store.dart';
import 'package:cytech_mms/core/manpower_api.dart';
import 'package:get/get.dart';
import 'package:cytech_mms/core/cytech_theme.dart';
import 'package:cytech_mms/screens/group_room.dart';
import 'package:cytech_mms/screens/management_pages.dart';
import 'package:cytech_mms/core/payroll.dart';
import 'package:cytech_mms/core/payroll_pdf.dart';
import 'package:cytech_mms/core/daily_attendance_pdf.dart';
import 'package:cytech_mms/screens/daily_attendance_print.dart';
import 'package:cytech_mms/screens/entry_flow.dart';
import 'package:image/image.dart' as img;

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory evidenceDirectory;
  late PermitEvidence evidence;
  setUp(()async{
    SharedPreferences.setMockInitialValues({});
    evidenceDirectory=await Directory.systemTemp.createTemp('cytech-test-');
    // Persistence fixture only: real OCR is tested separately on an Android device.
    final file=await File(evidenceDirectory.path+'/test.jpg').writeAsBytes([1,2,3]);
    evidence=PermitEvidence(code:'16385',imagePath:file.path,scannedAt:'2026-11-21T10:00:00');
  });
  tearDown(()async{await evidenceDirectory.delete(recursive:true);});

  test('Team Work Events stay isolated and Admin permanently deletes records',()async{
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    try{
      // Keep the PO participants outside the group engineer roster.
      store.saveTeam(id:'team-2',name:'Review team',description:'',members:['sadia']);
      store.saveGroupTeams('group-1',[
        GroupTeamAssignment(teamId:'team-1',role:'auto',assignedOn:'2026-12-14'),
        GroupTeamAssignment(teamId:'team-2',role:'engineer',assignedOn:'2026-12-14')
      ]);
      final event=store.createWorkEvent(groupId:'group-1',teamId:'team-1',
        title:'QA Equipment Installation',description:'Wiring and verification',
        startDate:DateTime.now().subtract(const Duration(days:2)),memberIds:['ayesha','fahim']);
      expect(store.workEventsFor('group-1','team-1').single.id,event.id);
      expect(store.workEventsFor('group-1','team-2'),isEmpty);
      expect(event.endDate,isNull);
      expect(event.requiredWorkerCount,2);
      expect(event.description,isEmpty);
      expect(()=>store.endWorkEvent('group-1','team-1',event.id),throwsStateError);
      final second=store.createWorkEvent(groupId:'group-1',teamId:'team-1',
        title:'Second matching PO',startDate:DateTime.parse(event.startDate),
        memberIds:['ayesha','fahim']);
      for(var day=2;day>=0;day--){
        store.demoAs('admin');
        await store.postAttendance('group-1',DateTime.now().subtract(Duration(days:day)),
          {'ayesha':day>0,'fahim':day==0,'nabila':false,'rafi':false},teamId:'team-1',reviewEngineerId:'sadia',
          permit:evidence,hours:{'ayesha':day>0?8:0,'fahim':day==0?8:0},
          overtimeHours:{'ayesha':0,'fahim':day==0?1:0});
        final report=store.attendance.first;
        expect(report.workEventId,isNull);
        expect(store.workEventsFor('group-1','team-1').every((e)=>!e.completed),isTrue);
        store.demoAs('sadia'); // Engineer assigned to the other team in this group.
        expect(store.canApproveAttendance(report),isTrue);
        expect(()=>store.createWorkEvent(groupId:'group-1',teamId:'team-2',
          title:'Forbidden event',startDate:DateTime.now(),memberIds:['sadia']),throwsStateError);
        await store.approveAttendance(report.id);
        final overlapping=store.workEventsFor('group-1','team-1');
        expect(overlapping.length,2);
        for(final po in overlapping){
          expect(po.completedWorkerCount,day==0?2:1);
          expect(po.completed,day==0);
        }
      }
      store.demoAs('admin');
      store.deleteTeamActivity('group-1','team-1','workevent',second.id);
      store.deleteTeamActivity('group-1','team-1','workevent',event.id);
      expect(store.workEventsFor('group-1','team-1'),isEmpty);
      expect(store.events.any((e)=>e.referenceId==event.id),isFalse);
    }finally{store.dispose();}
  });

  test('attendance routing reuses company, identifies permanent workers and isolates selected engineer',()async{
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    try{
      // Keep the PO participants outside the group engineer roster.
      store.saveTeam(id:'team-2',name:'Review team',description:'',members:['sadia']);
      store.saveGroupTeams('group-1',[
        GroupTeamAssignment(teamId:'team-1',role:'auto',assignedOn:'2026-12-14'),
        GroupTeamAssignment(teamId:'team-2',role:'engineer',assignedOn:'2026-12-14')
      ]);
      final i=store.teams.indexWhere((t)=>t.id=='team-1'),team=store.team('team-1');
      store.teams[i]=CrewTeam(id:team.id,name:team.name,description:team.description,
        memberIds:team.memberIds,permanentMemberIds:['fahim']);
      final routes=await store.attendanceRouting('group-1','team-1');
      expect(routes.permanentWorkerIds,['fahim']);
      expect(routes.companies,contains('Cytech Engineering'));
      expect(routes.engineers,contains('sadia'));
      expect(routes.workerIds,contains('fahim'));
      expect((await store.attendanceRouting('group-1','team-2')).workerIds,isEmpty);
      await store.postAttendance('group-1',DateTime.now(),{'fahim':true,'ayesha':false,'nabila':false,'rafi':false},
        teamId:'team-1',permit:evidence,workedUnderCompany:'Cytech Engineering',reviewEngineerId:'sadia');
      final report=store.attendance.first;
      expect(report.workedUnderCompany,'Cytech Engineering');
      expect(report.reviewEngineerId,'sadia');
      store.demoAs('sadia');
      expect(store.canApproveAttendance(report),isTrue);
      store.demoAs('fahim');
      expect(store.canInspectAttendance(report),isFalse);
      expect(store.canApproveAttendance(report),isFalse);
      final redacted=WorkEvent.fromJson({'id':'po','groupId':'group-1','teamId':'team-1',
        'title':'Task','startDate':'2026-12-21','canViewDetails':false,'canLinkAttendance':true});
      expect(redacted.canViewDetails,isFalse);
      expect(redacted.canLinkAttendance,isTrue);
      expect(redacted.requiredWorkerCount,isNull);
    }finally{store.dispose();}
  });

  test('engineers review without a worker row, mixed and all-absent reports pay zero for absences',()async{
    final store=AppStore();await store.initialize();store.enter(username:'ayesha');
    try{
      final routes=await store.attendanceRouting('group-1',null);
      expect(routes.workerIds,unorderedEquals(['ayesha','rafi']));
      expect(routes.engineers.keys,containsAll(['fahim','nabila']));
      await expectLater(store.postAttendance('group-1',DateTime.now(),
        {'ayesha':true,'rafi':false,'fahim':true},permit:evidence),throwsStateError);
      await store.postAttendance('group-1',DateTime.now(),{'ayesha':true,'rafi':false},
        permit:evidence,reviewEngineerId:'fahim',overtimeHours:{'ayesha':2,'rafi':4});
      expect(store.attendance.first.hoursFor('rafi'),0);
      expect(store.attendance.first.totalHours,10);
      await store.postAttendance('group-1',DateTime.now().subtract(const Duration(days:1)),{'ayesha':false,'rafi':false},permit:evidence);
      expect(store.attendance.first.totalHours,0);
      expect(store.attendance.first.present,{'ayesha':false,'rafi':false});
    }finally{store.dispose();}
  });

  test('Admin can edit the same PO, preserve its attachment and extend the crew independently',()async{
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    try{
      store.saveGroupTeams('group-1',[GroupTeamAssignment(teamId:'team-1',role:'auto',assignedOn:'2026-12-14')]);
      final start=DateTime.now().subtract(const Duration(days:1));
      final po=store.createWorkEvent(groupId:'group-1',teamId:'team-1',title:'Install panels',
        startDate:start,memberIds:['ayesha','rafi'],requiredWorkerCount:20,documentName:'plan.pdf');
      final saved=WorkEvent.fromJson(po.toJson());
      expect(saved.requiredWorkerCount,20);
      expect(saved.memberIds.length,2);
      await store.postAttendance('group-1',DateTime.now(),{'ayesha':true,'rafi':true,'nabila':false,'fahim':false},
        teamId:'team-1',permit:evidence);
      expect(store.workEvents.single.completedWorkerCount,2);
      expect(store.workEvents.single.completed,isFalse);
      WorkEvent change(WorkEvent editing,int target)=>store.createWorkEvent(groupId:'group-1',teamId:'team-1',
        title:'Updated panels',startDate:start,memberIds:['ayesha','rafi','nabila'],requiredWorkerCount:target,editing:editing);
      store.demoAs('ayesha');
      expect(()=>change(saved,20),throwsStateError);
      store.demoAs('admin');
      final revised=change(saved,20);
      expect(revised.id,saved.id);
      expect(revised.createdAt,saved.createdAt);
      expect(revised.memberIds.length,3);
      expect(revised.documentName,'plan.pdf');
      expect(revised.completedWorkerCount,2);
      expect(()=>change(saved,10),throwsStateError);
      expect(store.workEvents.length,1);
      expect(change(revised,2).completed,isTrue);
      expect(()=>change(store.workEvents.single,5),throwsStateError);
    }finally{store.dispose();}
  });

  test('production event edit sends event id, version and a target larger than the crew',()async{
    final api=_RecordingManpowerApi()..token='session-test';
    final store=ProductionAppStore(api:api);
    try{
      await store.refresh();
      store.people.add(Person(id:'w',name:'Worker',username:'worker'));
      store.teams.add(CrewTeam(id:'t',name:'Crew',description:'Test',memberIds:['w']));
      store.groups.add(WorkGroup(id:'g',name:'Project',description:'Test',members:[],
        teamAssignments:[GroupTeamAssignment(teamId:'t',role:'auto',assignedOn:'2026-12-14')]));
      final event=WorkEvent.fromJson({'id':'po','groupId':'g','teamId':'t','version':'a+b=','memberIds':['w']});
      await store.createWorkEventRemote(groupId:'g',teamId:'t',title:'Panel test',startDate:DateTime.now(),
        memberIds:['w'],requiredWorkerCount:20,editing:event);
      expect(api.lastEventPath,'/groups/g/teams/t/work-events/po/edit');
      expect(api.lastEventFields?['version'],'a+b=');
      expect(api.lastEventFields?['requiredWorkerCount'],'20');
      expect(api.lastEventFields?['memberIdsJson'],'["w"]');
    }finally{store.dispose();}
  });

  testWidgets('GetX Work Events tab reacts to Team updates without navigation',(tester)async{
    tester.view.physicalSize=const Size(412,892);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    store.saveGroupTeams('group-1',[
      GroupTeamAssignment(teamId:'team-1',role:'auto',assignedOn:'2026-12-14')
    ]);
    try{
      await tester.pumpWidget(GetMaterialApp(theme:cytechTheme(),
        home:GroupRoom(store:store,groupId:'group-1',teamId:'team-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Work Events'));
      await tester.pumpAndSettle();
      expect(find.text('Work events'),findsOneWidget);
      final created=store.createWorkEvent(groupId:'group-1',teamId:'team-1',
        title:'Reactive Team Safety Event',description:'Safety briefing',
        startDate:DateTime.now(),memberIds:['ayesha']);
      await tester.pumpAndSettle();
      expect(find.text('Reactive Team Safety Event'),findsOneWidget);
      expect(find.byKey(const Key('declare_work_event')),findsOneWidget);
      expect(find.byKey(ValueKey('work_event_${created.id}')),findsOneWidget);
      final edit=find.byKey(ValueKey('edit_work_event_${created.id}'));
      await tester.ensureVisible(edit);
      await tester.pumpAndSettle();
      await tester.tap(edit.hitTestable());
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byKey(const Key('work_event_title'))).controller!.text,created.title);
      await tester.enterText(find.byKey(const Key('work_event_target')),'20');
      final extra=find.byKey(const ValueKey('event_worker_rafi'));
      await tester.ensureVisible(extra);
      await tester.pumpAndSettle();
      await tester.tap(extra.hitTestable());
      await tester.pumpAndSettle();
      final save=find.byKey(const Key('save_work_event'));
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save.hitTestable());
      await tester.pumpAndSettle();
      expect(store.workEvents.single.id,created.id);
      expect(store.workEvents.single.memberIds,unorderedEquals(['ayesha','rafi']));
      expect(store.workEvents.single.requiredWorkerCount,20);
    }finally{
      await tester.pumpWidget(const SizedBox.shrink());
      store.dispose();
    }
  });

  test('production refresh joins a concurrent in-flight request',() async {
    final api=_RecordingManpowerApi();
    final store=ProductionAppStore(api:api);
    api.token='session-test';
    final gate=Completer<Map<String,dynamic>>();
    api.nextBootstrap=gate;
    try{
      final a=store.refresh();
      final b=store.refresh();
      expect(api.bootstrapCalls,1);
      gate.complete(api.snapshot());
      await Future.wait([a,b]);
      expect(store.people.length,1);
      expect(store.isAdmin,isTrue);
    }finally{store.dispose();}
  });

  test('team saves permanent workers with no engineer and limits assignment to one',()async{
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    try{
      void save(List<String> ids)=>store.saveTeam(id:'optional',name:'Optional',description:'',
          members:['rafi',...ids],permanentMembers:['rafi']);
      save([]);
      expect(store.team('optional').permanentMemberIds,['rafi']);
      expect(store.team('optional').responsibleEngineerId,isNull);
      save(['fahim']);
      expect(store.team('optional').responsibleEngineerId,'fahim');
      expect(store.team('optional').permanentEngineerId,'fahim');
      expect(()=>save(['fahim','sadia']),throwsStateError);
      expect(store.team('optional').memberIds,['rafi','fahim']);
      save(['sadia']);
      expect(CrewTeam.fromJson(store.team('optional').toJson()).responsibleEngineerId,'sadia');
      save([]);
      expect(store.team('optional').permanentEngineerId,isNull);
      expect(store.team('optional').permanentMemberIds,['rafi']);
    }finally{store.dispose();}
  });

  test('team permanent flags and owner survive serialization and can be removed',()async{
    final team=CrewTeam(id:'team-QA',name:'Field QA',description:'Test',
      memberIds:['fahim','rafi'],permanentMemberIds:['rafi'],
      permanentEngineerId:'fahim');
    final restored=CrewTeam.fromJson(team.toJson());
    expect(restored.permanentMemberIds,['rafi']);
    expect(restored.permanentEngineerId,'fahim');
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    try{
      store.saveTeam(id:'team-QA',name:'Field QA',description:'Test',
        members:['fahim','rafi'],permanentMembers:['rafi'],
        permanentEngineerId:'fahim');
      expect(store.team('team-QA').permanentMemberIds,['rafi']);
      store.saveTeam(id:'team-QA',name:'Field QA',description:'Test',
        members:['fahim','rafi'],permanentMembers:[],
        permanentEngineerId:null);
      expect(store.team('team-QA').permanentMemberIds,isEmpty);
    }finally{store.dispose();}
  });

  test('group team API sends the created Teams and per-team role, not workers',()async{
    final api=_RecordingManpowerApi();api.token='session-test';
    final store=ProductionAppStore(api:api);
    try{
      await store.refresh();
      await store.saveGroupTeamsRemote('group-qa',[
        GroupTeamAssignment(teamId:'team-1',role:'auto',assignedOn:'2026-12-13'),
        GroupTeamAssignment(teamId:'team-2',role:'engineer',assignedOn:'2026-12-14'),
      ]);
      expect(api.lastGroupTeamsPath,'/groups/group-qa/teams');
      expect(api.lastGroupTeamsRequest?['teams'],[
        {'teamId':'team-1','role':'auto','assignedOn':'2026-12-13'},
        {'teamId':'team-2','role':'engineer','assignedOn':'2026-12-14'}
      ]);
      expect(api.lastGroupTeamsRequest?.containsKey('members'),isFalse);
    }finally{store.dispose();}
  });

  testWidgets('group picker selects created Teams, not individual workers',(tester)async{
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    final id=store.saveGroup(name:'New Assignment Site',description:'Team linkage');
    try{
      await tester.pumpWidget(MaterialApp(theme:cytechTheme(),
        home:AssignmentEditor(store:store,groupId:id)));
      await tester.pumpAndSettle();
      expect(find.text('SELECT CREATED TEAMS'),findsOneWidget);
      expect(find.byKey(const ValueKey('select_group_team_team-1')),findsOneWidget);
      expect(find.byKey(const Key('team_select_ayesha')),findsNothing);
      await tester.ensureVisible(find.byKey(const ValueKey('select_group_team_team-1')));
      await tester.tap(find.byKey(const ValueKey('select_group_team_team-1')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('save_assignments')));
      await tester.tap(find.byKey(const Key('save_assignments')));
      await tester.pumpAndSettle();
      expect(store.group(id).teamAssignments.single.teamId,'team-1');
      expect(store.group(id).members.map((m)=>m.personId).toSet(),
        {'ayesha','fahim','nabila','rafi'});
    }finally{store.dispose();}
  });

  testWidgets('empty Team selection cannot erase legacy group access',(tester)async{
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    try{
      final before=store.group('group-1').members.map((m)=>m.personId).toSet();
      await tester.pumpWidget(MaterialApp(theme:cytechTheme(),
        home:AssignmentEditor(store:store,groupId:'group-1')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('save_assignments')));
      await tester.tap(find.byKey(const Key('save_assignments')));
      await tester.pump();
      expect(store.group('group-1').teamAssignments,isEmpty);
      expect(store.group('group-1').members.map((m)=>m.personId).toSet(),before);
      expect(find.text('Select at least one created Team before saving.'),findsOneWidget);
    }finally{store.dispose();}
  });

  testWidgets('replacing legacy assignments must be confirmed',(tester)async{
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    try{
      await tester.pumpWidget(MaterialApp(theme:cytechTheme(),
        home:AssignmentEditor(store:store,groupId:'group-2')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('select_group_team_team-1')));
      await tester.tap(find.byKey(const ValueKey('select_group_team_team-1')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('save_assignments')));
      await tester.tap(find.byKey(const Key('save_assignments')));
      await tester.pumpAndSettle();
      expect(find.text('Replace individual group assignments?'),findsOneWidget);
      expect(store.group('group-2').teamAssignments,isEmpty);
      await tester.tap(find.text('CANCEL'));
      await tester.pumpAndSettle();
      expect(store.group('group-2').teamAssignments,isEmpty);
      await tester.tap(find.byKey(const Key('save_assignments')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('CONFIRM CHANGES'));
      await tester.pumpAndSettle();
      expect(store.group('group-2').teamAssignments.single.teamId,'team-1');
    }finally{store.dispose();}
  });

  testWidgets('removing every linked Team requires confirmation',(tester)async{
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    store.saveGroupTeams('group-2',[
      GroupTeamAssignment(teamId:'team-1',role:'auto',assignedOn:'2026-12-13')
    ]);
    try{
      await tester.pumpWidget(MaterialApp(theme:cytechTheme(),
        home:AssignmentEditor(store:store,groupId:'group-2')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('select_group_team_team-1')));
      await tester.tap(find.byKey(const ValueKey('select_group_team_team-1')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('save_assignments')));
      await tester.tap(find.byKey(const Key('save_assignments')));
      await tester.pumpAndSettle();
      expect(find.text('Remove all assigned teams?'),findsOneWidget);
      expect(store.group('group-2').teamAssignments.length,1);
      await tester.tap(find.text('CANCEL'));
      await tester.pumpAndSettle();
      expect(store.group('group-2').teamAssignments.length,1);
    }finally{store.dispose();}
  });

  test('only the approved team gets leader powers and engineer profiles never become workers',()async{
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    try{
      final supervisor=store.people.indexWhere((p)=>p.id=='ayesha');
      store.people[supervisor]=Person(id:'ayesha',name:'Ayesha',username:'ayesha',requestedRole:'supervisor');
      store.people.add(Person(id:'new-eng',name:'Engineer',username:'new-eng',requestedRole:'engineer'));
      store.saveTeam(id:'alpha',name:'Alpha',description:'',members:['ayesha','new-eng','rafi']);
      store.saveTeam(id:'beta',name:'Beta',description:'',members:['ayesha','tanvir']);
      store.saveTeam(id:'private',name:'Private',description:'',members:['sadia']);
      final gid=store.saveGroup(name:'Test site',description:'Team role regression');
      final alpha=GroupTeamAssignment.fromJson({
        'teamId':'alpha','role':'member','assignedOn':'2026-12-01',
        'memberRoles':{'ayesha':'Team Leader','new-eng':'member','rafi':'member'}
      });
      final beta=GroupTeamAssignment(teamId:'beta',role:'auto',assignedOn:'2026-12-01');
      final other=GroupTeamAssignment(teamId:'private',role:'auto',assignedOn:'2026-12-01');
      store.saveGroupTeams(gid,[alpha,beta,other]);
      final g=WorkGroup.fromJson(store.group(gid).toJson());
      store.demoAs('ayesha');
      expect(store.roomLinks(g).map((l)=>l.teamId),['alpha','beta']);
      expect(store.roomRole(g,'beta','ayesha'),'member');
      expect(PayrollEngine.month(store,DateTime(2026,1)).workers.map((w)=>w.person.id),
        isNot(contains('new-eng')));
      expect(store.canPublishTeam(g,'alpha'),isTrue);
      expect(store.canEnterTeam(g,'beta'),isTrue);
      expect(store.canPublishTeam(g,'beta'),isFalse);
      expect(store.canPublishTeam(g,null),isFalse);
      expect(store.canEnterTeam(g,'private'),isFalse);
      expect(store.roomMemberIds(g,'private'),isEmpty);
      expect(store.schedulingTeams.map((t)=>t.id),isNot(contains('beta')));
      expect(store.attendanceWorkerIds(g,'alpha'),unorderedEquals(['ayesha','rafi']));
      expect(()=>store.createWorkNotice(company:'Bad',location:'Site',date:DateTime.now(),
        reportingTime:'08:00',teamId:'beta',memberIds:['tanvir']),throwsStateError);
      await expectLater(store.postAttendance(gid,DateTime.now(),{'ayesha':true,'tanvir':true},
        teamId:'beta',permit:evidence),throwsStateError);
      await store.postAttendance(gid,DateTime.now(),{'ayesha':true,'rafi':false},
        teamId:'alpha',permit:evidence);
      expect(store.attendance.first.teamId,'alpha');
      store.demoAs('admin');
      expect(()=>store.createWorkEvent(groupId:gid,teamId:'alpha',title:'Cable tests',
        startDate:DateTime.now(),memberIds:['new-eng']),throwsArgumentError);
      store.saveGroupTeams(gid,[GroupTeamAssignment(teamId:'alpha',role:'member',
        assignedOn:'2026-12-01'),beta,other]);
      store.demoAs('ayesha');
      expect(store.canPublishTeam(store.group(gid),'alpha'),isFalse);
    }finally{store.dispose();}
  });

  test('one leader per physical team and one team per leader across all groups',()async{
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    try{
      final first=store.saveGroup(name:'First',description:'');
      final second=store.saveGroup(name:'Second',description:'');
      store.saveTeam(id:'red',name:'Red',description:'',members:['ayesha','rafi']);
      store.saveTeam(id:'blue',name:'Blue',description:'',members:['ayesha','rafi']);
      GroupTeamAssignment grant(String team,String? leader)=>GroupTeamAssignment(
        teamId:team,role:'auto',assignedOn:'2027-01-01',memberRoles:{
          'ayesha':leader=='ayesha'?'supervisor':'member',
          'rafi':leader=='rafi'?'team_leader':'member',
        });
      store.saveGroupTeams(first,[grant('red','ayesha'),grant('blue',null)]);
      expect(store.leaderOf('red'),'ayesha');
      expect(store.leadershipConflict('ayesha','red',groupId:first),isNull);
      expect(store.leadershipConflict('ayesha','blue',groupId:first),contains('Red'));
      expect(store.leadershipConflict('rafi','red',groupId:first),contains('Ayesha'));
      expect(()=>store.saveGroupTeams(first,[grant('red','ayesha'),grant('blue','ayesha')]),throwsStateError);
      expect(()=>store.saveGroupTeams(second,[grant('blue','ayesha')]),throwsStateError);
      expect(()=>store.saveGroupTeams(second,[grant('red','rafi')]),throwsStateError);
      expect(()=>store.saveGroupTeams(second,[GroupTeamAssignment(teamId:'blue',role:'auto',
        assignedOn:'2027-01-01',memberRoles:const {'ayesha':'supervisor','rafi':'supervisor'})]),throwsStateError);
      expect(store.group(second).teamAssignments,isEmpty);
      expect(store.leaderOf('red'),'ayesha');
      store.saveGroupTeams(first,[grant('red',null),grant('blue',null)]);
      store.saveGroupTeams(second,[grant('blue','ayesha')]);
      store.demoAs('ayesha');
      expect(store.canPublishTeam(store.group(first),'red'),isFalse);
      expect(store.canPublishTeam(store.group(first),'blue'),isFalse);
      expect(store.canPublishTeam(store.group(second),'blue'),isTrue);
      store.demoAs('admin');
      store.saveTeam(id:'blue',name:'Blue',description:'',members:['rafi']);
      store.saveTeam(id:'blue',name:'Blue',description:'',members:['ayesha','rafi']);
      expect(store.leaderOf('blue'),isNull);
      expect(store.roomRole(store.group(second),'blue','ayesha'),'member');
    }finally{store.dispose();}
  });

  test('a supervisor profile cannot appoint itself and Android blocks a conflicting write',()async{
    final api=_RecordingManpowerApi()..token='session-test';
    final store=ProductionAppStore(api:api);
    try{
      await store.refresh();
      final lead=Person(id:'lead',name:'Selected Leader',username:'lead',requestedRole:'supervisor');
      store.people.add(lead);
      final link=GroupTeamAssignment(teamId:'blue',role:'auto',assignedOn:'2027-01-01');
      expect(link.roleFor(lead),'member');
      expect(GroupTeamAssignment(teamId:'blue',role:'supervisor',assignedOn:'2027-01-01')
          .roleFor(lead),'member');
      store.teams.add(CrewTeam.fromJson({'id':'red','name':'Red','memberIds':['lead'],'leaderId':'lead'}));
      store.teams.add(CrewTeam(id:'blue',name:'Blue',description:'',memberIds:['lead']));
      store.groups.add(WorkGroup(id:'site',name:'Site',description:'',members:[],teamAssignments:[link]));
      expect(CrewTeam.fromJson(store.team('red').toJson()).leaderId,'lead');
      await expectLater(store.assignUserRemote(userId:'lead',teamId:'blue',groupId:'site',role:'Team Leader'),
        throwsStateError);
      expect(api.lastRoleApproval,isNull);
    }finally{store.dispose();}
  });

  test('Android sends a scoped supervisor approval with the selected person, team and group',()async{
    final api=_RecordingManpowerApi()..token='session-test';
    final store=ProductionAppStore(api:api);
    try{
      await store.refresh();
      store.teams.add(CrewTeam(id:'alpha',name:'Alpha',description:'',memberIds:['lead']));
      store.groups.add(WorkGroup(id:'site',name:'Site',description:'',members:[],
        teamAssignments:[GroupTeamAssignment(teamId:'alpha',role:'auto',assignedOn:'2027-01-01')]));
      await store.assignUserRemote(userId:'lead',teamId:'alpha',groupId:'site',role:'Team Leader');
      expect(api.lastRoleApproval,{'teamId':'alpha','groupId':'site','role':'supervisor'});
    }finally{store.dispose();}
  });

  test('linked Teams keep messages, issues, attendance and notices isolated',()async{
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    try{
      store.saveTeam(id:'team-a',name:'Alpha Team',description:'',members:['ayesha','fahim']);
      store.saveTeam(id:'team-b',name:'Beta Team',description:'',members:['sadia','rafi']);
      final gid=store.saveGroup(name:'Isolated Site',description:'Separate crews');
      store.saveGroupTeams(gid,[
        GroupTeamAssignment(teamId:'team-a',role:'member',assignedOn:'2026-12-14',
          memberRoles:const {'ayesha':'supervisor','fahim':'member'}),
        GroupTeamAssignment(teamId:'team-b',role:'engineer',assignedOn:'2026-12-14')
      ]);
      store.postMessage(gid,'Alpha only',teamId:'team-a');
      store.publishTeamNotice(gid,'team-a','Alpha schedule','Tomorrow at 08:00');
      store.sendComplaint(gid,'Beta problem',teamId:'team-b');
      expect(store.groupEvents(gid,teamId:'team-a').map((e)=>e.text),
        contains('Alpha only'));
      expect(store.groupEvents(gid,teamId:'team-b').map((e)=>e.text),
        isNot(contains('Alpha only')));
      expect(store.teamNoticesFor(gid,'team-b'),isEmpty);
      expect(store.teamNoticesFor(gid,'team-a').single.title,'Alpha schedule');
      store.enter(username:'sadia');
      expect(store.canEnterTeam(store.group(gid),'team-a'),isFalse);
      expect(store.canEnterTeam(store.group(gid),'team-b'),isTrue);
      expect(store.roomRole(store.group(gid),'team-b','sadia'),'engineer');
    }finally{store.dispose();}
  });

  testWidgets('Groups show Teams first and navigate to separate Team room',(tester)async{
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    try{
      final groupId=store.saveGroup(name:'QA Two Teams',description:'Privacy');
      store.saveGroupTeams(groupId,[
        GroupTeamAssignment(teamId:'team-1',role:'auto',assignedOn:'2026-12-14'),
        GroupTeamAssignment(teamId:'team-2',role:'auto',assignedOn:'2026-12-14')
      ]);
      await tester.pumpWidget(MaterialApp(theme:cytechTheme(),
        home:GroupRoom(store:store,groupId:groupId)));
      await tester.pumpAndSettle();
      expect(find.text('One group. Dedicated teams.'),findsOneWidget);
      expect(find.text('Site Operations'),findsOneWidget);
      expect(find.text('Logistics Unit'),findsOneWidget);
      expect(find.byKey(const Key('group_chat_input')),findsNothing);
      await tester.tap(find.text('Site Operations'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('group_chat_input')),findsOneWidget);
      await tester.enterText(find.byKey(const Key('group_chat_input')),'Scoped QA');
      await tester.tap(find.byKey(const Key('send_chat')));
      await tester.pump();
      expect(store.groupEvents(groupId,teamId:'team-1').last.text,'Scoped QA');
      expect(store.groupEvents(groupId,teamId:'team-2'),isEmpty);
    }finally{store.dispose();}
  });

  test('team notification links and model fields survive decoding',(){
    final notice=SystemNotification.fromJson({
      'id':'n-1','title':'New team notice','message':'Check workspace',
      'category':'operations','priority':'important','audienceType':'system',
      'createdByName':'Supervisor','createdAt':'2026-12-14T00:00:00Z',
      'groupId':'group-1','teamId':'team-2','isRead':false
    });
    expect(notice.groupId,'group-1');
    expect(notice.teamId,'team-2');
    final event=GroupEvent.fromJson(GroupEvent(id:'e',groupId:'group-1',
      teamId:'team-2',authorId:'sup',kind:'chat',text:'Hi',
      timestamp:'2026-12-14T00:00:00Z').toJson());
    expect(event.teamId,'team-2');
  });

  test('team save sends permanent selection with Engineer in the same API request',()async{
    final api=_RecordingManpowerApi();api.token='session-test';
    final store=ProductionAppStore(api:api);
    try{
      await store.refresh();
      await store.saveTeamRemote(name:'QA New Crew',description:'Field',
        members:['engineer1','worker1'],permanentMembers:['worker1'],
        permanentEngineerId:'engineer1');
      expect(api.lastTeamRequest?['name'],'QA New Crew');
      expect(api.lastTeamRequest?['memberIds'],['engineer1','worker1']);
      expect(api.lastTeamRequest?['permanentMemberIds'],['worker1']);
      expect(api.lastTeamRequest?['permanentEngineerId'],'engineer1');
    }finally{store.dispose();}
  });

  test('Android team submission omits the former required engineer field',()async{
    final api=_RecordingManpowerApi()..token='session-test';
    final store=ProductionAppStore(api:api);
    try{
      await store.refresh();
      await store.saveTeamRemote(name:'Optional',description:'',members:['worker1'],permanentMembers:['worker1']);
      expect(api.lastTeamRequest?['permanentMemberIds'],['worker1']);
      expect(api.lastTeamRequest?.containsKey('permanentEngineerId'),isFalse);
    }finally{store.dispose();}
  });

  testWidgets('team cards use only the assigned engineer and the selected leader',(tester)async{
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    try{
      final team=CrewTeam(id:'site',name:'Site Crew',description:'',
        memberIds:['fahim','rafi'],leaderId:'rafi',responsibleEngineerId:'fahim');
      store.teams.add(team);
      await tester.pumpWidget(MaterialApp(home:Scaffold(body:TeamResponsibilities(
        store:store,team:team))));
      expect(find.text('Team Leader · Rafi Hasan'),findsOneWidget);
      expect(find.text('Responsible Engineer · Fahim Ahmed'),findsOneWidget);
      expect(find.textContaining('Sadia Noor'),findsNothing);
    }finally{store.dispose();}
  });

  testWidgets('permanent toggle is disabled until a worker joins the team',(tester)async{
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    try{
      await tester.pumpWidget(MaterialApp(theme:cytechTheme(),
        home:TeamEditor(store:store)));
      final flag=find.byKey(const ValueKey('team_permanent_rafi'));
      await tester.scrollUntilVisible(flag,160,
        scrollable:find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(flag).onChanged,isNull);
      // Invoke the control callbacks directly: the responsive AppPageHeader
      // may overlay the row at the top edge of a headless test viewport.
      tester.widget<Checkbox>(find.byKey(const ValueKey('team_select_rafi')))
        .onChanged!.call(true);
      await tester.pump();
      expect(tester.widget<Switch>(flag).onChanged,isNotNull);
      tester.widget<Switch>(flag).onChanged!.call(true);
      await tester.pump();
      expect(tester.widget<Switch>(flag).value,isTrue);
      await tester.drag(find.byType(ListView).first,const Offset(0,-190));
      await tester.pumpAndSettle();
      expect(find.text('Responsible Engineer *'),findsNothing);
      expect(find.byType(DropdownButtonFormField<String>),findsNothing);
    }finally{store.dispose();}
  });

  test('permanent worker approval calls the real authenticated API with site scope',()async{
    final api=_RecordingManpowerApi();api.token='session-test';
    final store=ProductionAppStore(api:api);
    try{
      await store.refresh();
      final pending=await store.loadPermanentWorkRemote();
      expect(pending['requests'],isEmpty);
      await store.requestPermanentApprovalRemote(
        teamId:'team-1',date:DateTime(2026,12,15),
        company:'Sample Company',location:'Site Z',
        memberIds:['worker-123']);
      expect(api.lastPermanentRequest?['teamId'],'team-1');
      expect(api.lastPermanentRequest?['workDate'],'2026-12-15');
      expect(api.lastPermanentRequest?['memberIds'],['worker-123']);
      expect(api.lastPermanentRequest?['location'],'Site Z');
      await expectLater(store.setPermanentWorkerRemote(
        workerId:'worker-123',company:'Sample Company',
        location:'Site Z',active:true),throwsStateError);
      await expectLater(store.reviewPermanentRequestRemote(
        'fake-request',approve:true),throwsStateError);
    }finally{store.dispose();}
  });

  test('real Admin worker creation sends approved requested role to backend',()async{
    final api=_RecordingManpowerApi();api.token='session-test';
    final store=ProductionAppStore(api:api);
    try{
      await store.refresh();
      final id=await store.registerWorkerRemote(
        name:'New Supervisor',username:'newsupervisor',
        hourlyRate:275,password:'StrongPassword#2026',
        requestedRole:'supervisor');
      expect(id,'new-worker-id');
      expect(api.lastWorkerRequest?['requestedRole'],'supervisor');
      expect(api.lastWorkerRequest?['hourlyRate'],275.0);
      expect(api.bootstrapCalls,2); // after write, fetch fresh SQL snapshot
    }finally{store.dispose();}
  });

  test('successful server write is not falsely reported as unsaved if refresh fails',()async{
    final api=_RecordingManpowerApi();api.token='session-test';
    final store=ProductionAppStore(api:api);
    try{
      await store.refresh();
      api.failNextBootstrap=true;
      final id=await store.registerWorkerRemote(
        name:'Test Engineer',username:'newengineer',
        hourlyRate:210,password:'StrongPassword#2026',
        requestedRole:'engineer');
      expect(id,'new-worker-id');
      expect(store.storageError,contains('Saved to Cytech server'));
      expect(api.lastWorkerRequest?['requestedRole'],'engineer');
    }finally{store.dispose();}
  });

  test('GetX controller follows authorization and resets inaccessible tabs',()async{
    final store=AppStore();await store.initialize();
    if(Get.isRegistered<WorkforceController>()){
      Get.delete<WorkforceController>(force:true);
    }
    final controller=Get.put(WorkforceController(store));
    try{
      expect(controller.signedIn.value,isFalse);
      store.enter(username:'admin');
      expect(controller.signedIn.value,isTrue);
      expect(controller.visibleTabs,9);
      controller.goToTab(6); // Admin Users
      expect(controller.activeTab.value,6);

      store.demoAs('fahim'); // Engineer in Site Alpha, Supervisor in Warehouse
      expect(controller.visibleTabs,8);
      expect(controller.activeTab.value,0);
      expect(store.hasEngineerRole,isTrue);
      controller.goToTab(5); // Engineer approvals
      expect(controller.activeTab.value,5);

      // Reset a still-valid tab and stale filters when switching workers.
      controller.goToTab(4);
      controller.changeFilter('With notices');
      controller.changeSearch('Site');
      store.demoAs('ayesha');
      expect(controller.activeTab.value,0);
      expect(controller.groupFilter.value,'All');
      expect(controller.groupSearch.value,isEmpty);
      store.demoAs('fahim');
      controller.goToTab(5);
      expect(controller.activeTab.value,5);

      store.demoAs('rafi'); // Member only, no approvals or payroll
      expect(store.currentRole,'Member');
      expect(controller.visibleTabs,6);
      expect(controller.activeTab.value,0);
      controller.goToTab(6);
      expect(controller.activeTab.value,0);
      controller.changeFilter('With issues');
      expect(controller.groupFilter.value,'With issues');

      store.signOut();
      expect(controller.signedIn.value,isFalse);
      expect(controller.activeTab.value,0);
    }finally{
      Get.delete<WorkforceController>(force:true);
      store.dispose();
    }
  });

  test('role-specific appeal and availability access uses effective assignments',()async{
    final store=AppStore();await store.initialize();
    try{
      store.enter(username:'admin');
      expect(store.canViewAvailability,isTrue);
      expect(store.canViewAppeals,isTrue);
      expect(store.canAppeal,isFalse);
      store.demoAs('ayesha');
      expect(store.canViewAvailability,isTrue);
      expect(store.canPublishWorkNotice,isTrue);
      expect(store.canAppeal,isFalse);
      store.demoAs('fahim');
      expect(store.hasEngineerRole,isTrue);
      expect(store.canViewAvailability,isTrue);
      expect(store.canPublishWorkNotice,isTrue);
      expect(store.canViewAppeals,isTrue);
      store.demoAs('rafi');
      expect(store.currentRole,'Member');
      expect(store.canAppeal,isTrue);
      expect(store.canViewAppeals,isTrue);
      expect(store.canViewAvailability,isFalse);
      expect(store.canPublishWorkNotice,isFalse);
    }finally{store.dispose();}
  });

  test('role matrix retains demo privileges and denies cross-group escalation',()async{
    final store=AppStore();await store.initialize();
    try{
      final site=store.group('group-1');
      final warehouse=store.group('group-2');
      store.enter(username:'admin');
      expect(store.isAdmin,isTrue);
      expect(store.canPublish(site),isTrue);
      expect(store.canReview(site),isTrue);
      expect(store.canComplain(site),isFalse);

      store.demoAs('ayesha');
      expect(store.currentRole,'Supervisor');
      expect(store.canPublish(site),isTrue);
      expect(store.canPublish(warehouse),isFalse);
      expect(store.canComplain(site),isFalse);

      store.demoAs('fahim');
      expect(store.canPublish(warehouse),isTrue);
      expect(store.canPublish(site),isFalse);
      expect(store.canComplain(site),isTrue);
      expect(store.canComplain(warehouse),isFalse);

      store.demoAs('rafi');
      expect(store.currentRole,'Member');
      expect(store.canSee(site),isTrue);
      expect(store.canPublish(site),isFalse);
      expect(store.canComplain(site),isFalse);
      expect(store.hasEngineerRole,isFalse);
    }finally{store.dispose();}
  });

  test('seeded project data contains people, teams, groups and group events',()async{
    final store=AppStore();await store.initialize();
    expect(store.people.length,greaterThan(4));
    expect(store.teams.length,3);
    expect(store.groups.length,3);
    expect(store.groupEvents('group-1'),isNotEmpty);
  });
  test('only admin creates groups and teams; supervisor can post attendance',()async{
    final store=AppStore();await store.initialize();
    store.enter(username:'ayesha');
    final group=store.group('group-1');
    expect(store.isAdmin,isFalse);
    expect(store.canPublish(group),isTrue);
    expect(store.canComplain(group),isFalse);
    final before=store.reportsFor(group.id).length;
    await store.postAttendance(group.id,DateTime(2026,11,14),{'ayesha':true,'rafi':false},permit:evidence);
    expect(store.reportsFor(group.id).length,before+1);
    store.enter(username:'fahim');
    expect(store.canPublish(group),isFalse);
    expect(store.canComplain(group),isTrue);
    final old=store.complaintsFor(group.id).length;
    store.sendComplaint(group.id,'Field electrical panel needs inspection');
    expect(store.complaintsFor(group.id).length,old+1);
    store.enter(username:'admin');
    store.setComplaintStatus(group.id,store.complaintsFor(group.id).first.id,'Resolved');
    expect(store.complaintsFor(group.id).first.status,'Resolved');
  });
  test('offline store links created teams and syncs roles when membership changes',()async{
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    store.saveTeam(id:'night-super',name:'Night Supervisor Crew',
      description:'Night shift',members:['fahim']);
    store.saveTeam(id:'night-eng',name:'Safety Engineers',
      description:'Night shift',members:['sadia']);
    final id=store.saveGroup(name:'Night Site',description:'Team based group');
    store.saveGroupTeams(id,[
      GroupTeamAssignment(teamId:'night-super',role:'member',memberRoles:const {'fahim':'supervisor'},assignedOn:'2026-11-14'),
      GroupTeamAssignment(teamId:'night-eng',role:'engineer',assignedOn:'2026-11-14')
    ]);
    expect(store.group(id).teamAssignments.length,2);
    expect(store.group(id).members.length,2);
    expect(store.group(id).roleOf('fahim'),'supervisor');
    expect(store.group(id).roleOf('sadia'),'engineer');
    store.demoAs('fahim');expect(store.canPublish(store.group(id)),isTrue);
    store.demoAs('sadia');expect(store.canComplain(store.group(id)),isTrue);
    store.demoAs('admin');
    expect(()=>store.saveTeam(id:'night-eng',name:'Safety Engineers',
      description:'Updated team',members:['sadia','imran']),throwsStateError);
    expect(store.group(id).roleOf('sadia'),'engineer');
    store.saveTeam(id:'night-eng',name:'Safety Engineers',
      description:'Updated team',members:['imran']);
    expect(store.group(id).roleOf('imran'),'engineer');
    store.saveGroupTeams(id,[
      GroupTeamAssignment(teamId:'night-super',role:'member',memberRoles:const {'fahim':'supervisor'},assignedOn:'2026-11-14'),
    ]);
    expect(store.group(id).members.map((m)=>m.personId),['fahim']);
    expect(store.group(id).teamAssignments.single.teamId,'night-super');
    expect(WorkGroup.fromJson(store.group(id).toJson()).teamAssignments.length,1);
  });
  testWidgets('branded splash opens sign-in and bypasses demo authentication',(tester)async{
    final store=AppStore();await store.initialize();
    await tester.pumpWidget(MyApp(store:store));
    expect(find.text('YOUR PEOPLE.\nONE POWERFUL\nWORKSPACE.'),findsOneWidget);
    final open=find.text('I ALREADY HAVE AN ACCOUNT');
    await tester.ensureVisible(open);
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(find.text('Sign in to Cytech.'),findsOneWidget);
    await tester.tap(find.byKey(const Key('login_continue')));
    await tester.pumpAndSettle();
    expect(store.signedIn,isTrue);
    expect(find.text('People in sync.\nWork in motion.'),findsOneWidget);
  });
  testWidgets('sign-in and registration open cleanly and a blank server error has useful text',(tester)async{
    final store=ProductionAppStore(api:_RecordingManpowerApi());
    addTearDown(store.dispose);
    await tester.pumpWidget(MaterialApp(theme:cytechTheme(),home:EntryFlow(store:store)));
    Future<void> tap(Finder target)async{
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }
    await tap(find.text('GET STARTED'));
    expect(find.byType(SnackBar),findsNothing);
    expect(find.text('Enter your username or email.'),findsNothing);
    await tap(find.byKey(const Key('register_continue')));
    expect(find.text('Enter your username or email.'),findsOneWidget);
    await tap(find.text('Sign in'));
    expect(find.text('Enter your username or email.'),findsNothing);
    expect(find.text('Enter your password.'),findsNothing);
    expect(find.byType(SnackBar),findsNothing);
    await tester.enterText(find.byKey(const Key('auth_username')),'demo');
    await tester.enterText(find.byKey(const Key('auth_password')),'example123');
    await tap(find.byKey(const Key('login_continue')));
    expect(find.text('Could not sign in. Check your username and password.'),findsOneWidget);
    await tester.pump(const Duration(seconds:5));
    await tester.pumpAndSettle();
    await tap(find.text('Register'));
    expect(find.byType(SnackBar),findsNothing);
    expect(find.text('Enter your full name.'),findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('production registration fits narrow phones and validates clearly',(tester)async{
    final api=_RecordingManpowerApi();
    final store=ProductionAppStore(api:api);
    addTearDown(store.dispose);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    for(final size in [const Size(320,568),const Size(360,640),const Size(390,844)]){
      tester.view.physicalSize=size;
      await tester.pumpWidget(MaterialApp(
        theme:cytechTheme(),
        builder:(context,child)=>MediaQuery(
          data:MediaQuery.of(context).copyWith(
            textScaler:TextScaler.linear(size.width<=320?1.15:1.0)),
          child:child!),
        home:EntryFlow(key:ValueKey('registration-$size'),store:store),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(),isNull,
        reason:'Welcome screen overflow at $size');
      await tester.ensureVisible(find.text('GET STARTED'));
      await tester.tap(find.text('GET STARTED'));
      await tester.pumpAndSettle();
      expect(tester.takeException(),isNull,
        reason:'Registration screen overflow at $size');
      expect(find.byKey(const Key('register_role')),findsOneWidget);
      expect(find.textContaining(RegExp('demo|offline|preview|live api',caseSensitive:false)),
        findsNothing);
      await tester.ensureVisible(find.byKey(const Key('register_continue')));
      await tester.tap(find.byKey(const Key('register_continue')));
      await tester.pumpAndSettle();
      expect(find.text('Enter your full name.'),findsOneWidget);
      expect(find.text('Enter your username or email.'),findsOneWidget);
      expect(find.text('Enter your password.'),findsOneWidget);
      expect(find.text('Confirm password'),findsNothing);
      expect(tester.takeException(),isNull,reason:'Registration overflow at $size');
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('every role workspace screen fits a compact phone', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final store = AppStore();
    await store.initialize();
    store.enter(username: 'admin');
    await tester.pumpWidget(MyApp(store: store));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'Admin home overflowed at 360×640');

    for (final persona in ['admin', 'fahim', 'ayesha', 'rafi']) {
      store.demoAs(persona);
      await tester.pumpAndSettle();
      final sectionCount = 5 +
          (store.isAdmin ? 2 : 0) +
          (store.hasEngineerRole ? 1 : 0) +
          1; // Notifications opens the inbox instead of a workspace tab.
      for (var index = 0; index < sectionCount - 1; index++) {
        await tester.tap(find.byKey(const Key('dock_all_sections')));
        await tester.pumpAndSettle();
        final section = find.byKey(Key('navigation_sheet_$index'));
        await tester.ensureVisible(section);
        await tester.tap(section);
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: '$persona workspace section $index overflowed at 360×640',
        );
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
    store.dispose();
  });

  testWidgets('Android sign-in provides password visibility toggle',(tester)async{
    final store=AppStore();await store.initialize();
    await tester.pumpWidget(MyApp(store:store));
    await tester.tap(find.text('I ALREADY HAVE AN ACCOUNT'));
    await tester.pumpAndSettle();
    final field=find.descendant(of:find.byKey(const Key('auth_password')),
      matching:find.byType(TextField));
    expect(tester.widget<TextField>(field).obscureText,isTrue);
    await tester.tap(find.byKey(const Key('toggle_password_visibility')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).obscureText,isFalse);
    await tester.tap(find.byKey(const Key('toggle_password_visibility')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).obscureText,isTrue);
  });

  testWidgets('compact Android dock always exposes Admin sections',(tester)async{
    tester.view.physicalSize=const Size(340,740);
    tester.view.devicePixelRatio=1;
    addTearDown((){
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    await tester.pumpWidget(MyApp(store:store));await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dock_all_sections')));
    await tester.pumpAndSettle();
    expect(find.text('Go to section'),findsOneWidget);
    final users=find.byKey(const Key('navigation_sheet_6'));
    await tester.ensureVisible(users);
    await tester.tap(users);await tester.pumpAndSettle();
    expect(find.text('Users & Roles'),findsWidgets);
  });

  testWidgets('assigned engineer can send a chat message in group UI',(tester)async{
    final store=AppStore();await store.initialize();
    store.enter(username:'fahim');
    await tester.pumpWidget(MaterialApp(theme:cytechTheme(),
      home:GroupRoom(store:store,groupId:'group-1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('group_chat_input')),
      'QA chat message from engineer');
    await tester.tap(find.byKey(const Key('send_chat')));
    await tester.pump();
    expect(store.groupEvents('group-1').last.text,'QA chat message from engineer');
  });

  test('payroll uses hours, OT and published rate snapshots',()async{
    final store=AppStore();await store.initialize();
    store.enter(username:'admin');
    store.setOvertimeMultiplier(1.5);
    await store.postAttendance('group-2',DateTime(2026,11,14),{'fahim':true,'tanvir':false},
      hours:{'fahim':9,'tanvir':0},permit:evidence);
    final before=PayrollEngine.month(store,DateTime(2026,11));
    final fahim=before.workers.firstWhere((r)=>r.person.id=='fahim');
    final shift=fahim.lines.firstWhere((l)=>l.date=='2026-11-14');
    expect(shift.regularHours,8);
    expect(shift.overtimeHours,1);
    expect(shift.regularPay,2400);
    expect(shift.overtimePay,450);
    expect(shift.gross,2850);
    store.setWorkerRate('fahim',name:'Fahim Ahmed',username:'fahim',rate:450);
    final after=PayrollEngine.month(store,DateTime(2026,11));
    final historic=after.workers.firstWhere((r)=>r.person.id=='fahim')
      .lines.firstWhere((l)=>l.date=='2026-11-14');
    expect(historic.rate,300);
    expect(historic.gross,2850);
    // Duplicate attendance must not reprice or replace the original shift.
    await expectLater(store.postAttendance('group-2',DateTime(2026,11,14,23,59),
      {'fahim':true,'tanvir':false},hours:{'fahim':8},permit:evidence),
      throwsA(isA<AttendanceAlreadyPublished>()));
    final current=PayrollEngine.month(store,DateTime(2026,11))
      .workers.firstWhere((r)=>r.person.id=='fahim');
    expect(current.lines.where((l)=>l.date=='2026-11-14').length,1);
    expect(current.lines.firstWhere((l)=>l.date=='2026-11-14').gross,2850);
  });

  test('public work notices are supervisor-created and member-filtered',()async{
    final store=AppStore();await store.initialize();
    store.enter(username:'admin');
    store.saveGroupTeams('group-1',[GroupTeamAssignment(teamId:'team-1',role:'auto',
        assignedOn:'2026-11-14',memberRoles:const {'ayesha':'supervisor','fahim':'engineer',
          'nabila':'engineer','rafi':'member'})]);
    store.demoAs('ayesha');
    expect(store.canPublishWorkNotice,isTrue);
    store.createWorkNotice(company:'Demo Engineering Ltd',location:'Site South',
      date:DateTime(2026,12,1),reportingTime:'07:30',
      teamId:'team-1',memberIds:['rafi'],instructions:'Report to gate 3');
    expect(()=>store.createWorkNotice(company:'Bad',location:'Site',date:DateTime.now(),
      reportingTime:'08:00',teamId:'team-1',memberIds:['fahim']),throwsStateError);
    store.demoAs('fahim');
    expect(store.canPublishWorkNotice,isTrue); // Supervisor of Warehouse group.
    expect(store.visibleWorkNotices.any((n)=>n.company=='Demo Engineering Ltd'),isFalse);
    store.demoAs('rafi');
    expect(store.canPublishWorkNotice,isFalse);
    expect(store.visibleWorkNotices.any((n)=>n.company=='Demo Engineering Ltd'),isTrue);
    expect(()=>store.createWorkNotice(company:'Restricted',location:'Site',
      date:DateTime(2026,12,1),reportingTime:'08:00',memberIds:['fahim']),
      throwsStateError);
  });

  test('admin worker registration and payroll PDF are available offline',()async{
    final store=AppStore();await store.initialize();
    store.enter(username:'admin');
    final id=store.registerWorker(name:'New Worker',username:'newworker',hourlyRate:250);
    expect(store.person(id).hourlyRate,250);
    store.saveTeam(name:'New Team',description:'Shift',members:[id]);
    expect(store.allTeamMemberIds,contains(id));
    final pdf=await PayrollPdf.build(store,PayrollEngine.month(store,DateTime(2026,11)));
    expect(pdf.length,greaterThan(700));
    // The app cannot expose admin PDF from non-admin demo personas.
    store.demoAs('rafi');
    expect(()=>store.setWorkerRate(id,name:'New Worker',username:'newworker',rate:100),
      throwsStateError);
  });

  testWidgets('polished admin dock exposes accounts and public notices',(tester)async{
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    await tester.pumpWidget(MyApp(store:store));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dock_4')),findsOneWidget);
    await tester.tap(find.byKey(const Key('dock_4')));
    await tester.pumpAndSettle();
    expect(find.text('Every hour.\nEvery taka.'),findsOneWidget);
    await tester.tap(find.byKey(const Key('dock_2')));
    await tester.pumpAndSettle();
    expect(find.text('Know where.\nKnow when.'),findsOneWidget);
  });

  test('permit matcher recognizes top-right PTW serial and rejects ambiguous or incomplete scans',(){
    final lines=[
      const PermitText('Permit-to-Work: General Work',Rect.fromLTWH(310,170,420,25)),
      const PermitText('PTW No.',Rect.fromLTWH(820,164,95,20)),
      const PermitText('Date of issue',Rect.fromLTWH(820,190,100,18)),
      const PermitText('PART 1',Rect.fromLTWH(450,304,100,20)),
      const PermitText('LOCATION of work',Rect.fromLTWH(100,331,150,18)),
      const PermitText('POST-PERMIT MEASURES required',Rect.fromLTWH(100,1190,350,22)),
    ];
    const size=Size(1204,1600);
    const target=PermitText('16385',Rect.fromLTWH(895,267,82,26),confidence:.95);
    const elsewhere=PermitText('99999',Rect.fromLTWH(901,900,75,18),confidence:.99);
    expect(PermitMatcher.match(lines,[target,elsewhere],size)?.code,'16385');
    expect(PermitMatcher.match(lines,[elsewhere],size),isNull);
    expect(PermitMatcher.match(lines,[target,
      const PermitText('12345',Rect.fromLTWH(970,263,70,24))],size),isNull);
    expect(PermitMatcher.match(lines.take(5).toList(),[target],size),isNull);
    expect(PermitMatcher.match(lines,[target],const Size(480,640)),isNull);
    expect(PermitMatcher.match(lines,[const PermitText('16385',
      Rect.fromLTWH(895,267,82,26),confidence:.3)],size),isNull);
  });

  test('attendance requires evidence and Group deletion permanently removes its records',()async{
    final store=AppStore();await store.initialize();store.enter(username:'ayesha');
    final before=store.attendance.length;
    await expectLater(store.postAttendance('group-1',DateTime(2026,11,21),{'rafi':true,'ayesha':false}),
      throwsStateError);
    expect(store.attendance.length,before);
    final invalid=PermitEvidence(code:'wrong',imagePath:evidence.imagePath,scannedAt:evidence.scannedAt);
    await expectLater(store.postAttendance('group-1',DateTime(2026,11,21),{'rafi':true,'ayesha':false},permit:invalid),
      throwsStateError);
    await store.postAttendance('group-1',DateTime(2026,11,21),{'rafi':true,'ayesha':false},
      hours:{'rafi':9},permit:evidence);
    final restored=AppStore();await restored.initialize();restored.enter(username:'admin');
    final record=restored.attendance.firstWhere((a)=>a.date=='2026-11-21');
    expect(record.permit?.code,'16385');
    expect(record.permit?.isValid,isTrue);
    expect(record.hoursFor('rafi'),9);
    expect(record.overtimeFor('rafi'),1);
    restored.deleteGroup('group-1');
    expect(restored.groups.any((g)=>g.id=='group-1'),isFalse);
    expect(restored.attendance.any((a)=>a.id==record.id),isFalse);
    expect(PayrollEngine.month(restored,DateTime(2026,11)).workers
      .where((w)=>w.person.id=='rafi')
      .expand((w)=>w.lines).any((l)=>l.date=='2026-11-21'),isFalse);
    restored.demoAs('rafi');
    await expectLater(restored.postAttendance('group-2',DateTime(2026,11,21),{'tanvir':true},
      permit:evidence),throwsStateError);
  });

  test('company only and default publish to Cytech with typed number and overtime',()async{
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    try{
      final proof=PermitEvidence(code:'01234',imagePath:'',scannedAt:DateTime.now().toIso8601String());
      final routes=await store.attendanceRouting('group-1',null);
      for(final company in <String?>[null,routes.companies.first]){
        await store.postAttendance('group-1',DateTime(2026,12,company==null?1:2),{'rafi':true,'ayesha':false},
          workplace:'Plant B',workedUnderCompany:company,permit:proof,hours:{'rafi':8},overtimeHours:{'rafi':2.5});
        final report=store.attendance.first;
        expect(report.isCytech,isTrue);
        expect(AttendanceReport.fromJson(report.toJson()).workplace,'Plant B');
        expect(report.daysLabel,'1 day');
        expect(report.totalOvertime,2.5);
        expect(report.totalHours,10.5);
        expect(report.permit!.code,'01234');
        store.demoAs('fahim');
        expect(store.canInspectAttendance(report),isFalse);
        await expectLater(store.approveAttendance(report.id),throwsStateError);
        store.demoAs('admin');
      }
    }finally{store.dispose();}
  });

  test('one report per team and date, including two teams in the same group',()async{
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    try{
      store.saveGroupTeams('group-1',[
        GroupTeamAssignment(teamId:'team-1',role:'auto',assignedOn:'2026-12-14'),
        GroupTeamAssignment(teamId:'team-2',role:'auto',assignedOn:'2026-12-14')
      ]);
      final day=DateTime(2026,12,16);
      Map<String,bool> roster(String team)=>{for(final id in store.attendanceWorkerIds(store.group('group-1'),team))id:false};
      await store.postAttendance('group-1',day,roster('team-1'),teamId:'team-1',permit:evidence);
      final submitted=store.attendance.first;
      final before=store.events.length;
      expect(await store.attendancePublished('group-1','team-1',day),isTrue);
      expect(await store.attendancePublished('group-1','team-2',day),isFalse);
      await store.postAttendance('group-1',day,roster('team-2'),teamId:'team-2',permit:evidence);
      await expectLater(store.postAttendance('group-1',day,roster('team-2'),teamId:'team-2',permit:evidence),
        throwsA(isA<AttendanceAlreadyPublished>()));
      expect(store.attendance, contains(submitted));
      expect(store.events.length,before+1);
      final payroll=PayrollEngine.month(store,day,groupId:'group-1');
      expect(payroll.workers.expand((w)=>w.lines).where((line)=>line.date==dayKey(day)).length,
        roster('team-1').length+roster('team-2').length);
      expect(await store.attendancePublished('group-2',null,day),isFalse);
      await store.postAttendance('group-2',day,{'tanvir':true,'fahim':false},permit:evidence);
      await store.postAttendance('group-1',DateTime(2026,12,17),roster('team-2'),teamId:'team-2',permit:evidence);
    }finally{store.dispose();}
  });

  test('production date check is scoped to the team and a late 409 is a duplicate error',()async{
    final api=_RecordingManpowerApi()..token='session-test';
    final store=ProductionAppStore(api:api);
    try{
      await store.refresh();
      store.groups.add(WorkGroup(id:'g',name:'Plant',description:'',members:[],
        teamAssignments:[GroupTeamAssignment(teamId:'t',role:'auto',assignedOn:'2026-12-10')]));
      final day=DateTime(2026,12,16);
      expect(await store.attendancePublished('g','t',day),isFalse);
      expect(api.checkedDay,{'groupId':'g','teamId':'t','workDate':'2026-12-16'});
      await expectLater(store.postAttendance('g',day,{'w':false},teamId:'t',permit:evidence),
        throwsA(isA<AttendanceAlreadyPublished>()));
      api.publishStatus=423;
      await expectLater(store.postAttendance('g',day,{'w':false},teamId:'t',permit:evidence),
        throwsA(isA<AttendanceLocked>()));
      final gate=await store.attendanceGate('g','t',day,requestApproval:true);
      expect(gate.status,'pending');
      expect(gate.canPublish,isFalse);
      expect(api.lateFields,{'groupId':'g','teamId':'t','workDate':'2026-12-16'});
      expect(store.storageError,isNull);
      expect(store.attendance,isEmpty);
    }finally{store.dispose();}
  });

  testWidgets('locked draft requests approval once, refreshes and keeps the permit', (tester) async {
    final store = _LateTestStore();
    await store.initialize();
    store.enter(username: 'ayesha');
    tester.view.physicalSize = const Size(390, 1440);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    try {
      await tester.pumpWidget(MaterialApp(theme: cytechTheme(),
          home: AttendanceEditor(store: store, groupId: 'group-1')));
      await tester.pumpAndSettle();
      expect(find.text('Request approval'), findsOneWidget);
      expect(find.byKey(const Key('publish_attendance')), findsNothing);
      await tester.enterText(find.byKey(const Key('permit_number')), '01234');
      await tester.tap(find.byKey(const Key('late_attendance_action')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('late_pending')), findsOneWidget);
      expect(store.sent, 1);
      await tester.tap(find.text('Check status'));
      await tester.pumpAndSettle();
      expect(store.sent, 1);
      store.state = 'approved';
      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('late_approved')), findsOneWidget);
      final publish = tester.widget<FilledButton>(find.byKey(const Key('publish_attendance')));
      expect(publish.onPressed, isNotNull);
      final permit = find.descendant(of: find.byKey(const Key('permit_number')), matching: find.byType(EditableText));
      expect(tester.widget<EditableText>(permit).controller.text, '01234');
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      store.dispose();
    }
  });

  testWidgets('admin Overview reviews the correct team request through the API', (tester) async {
    final api = _RecordingManpowerApi()..token='session-test'..pendingLate=true;
    final store = ProductionAppStore(api: api);
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    try {
      await store.refresh();
      await tester.pumpWidget(MaterialApp(theme:cytechTheme(),
          home:Scaffold(body:LateAttendanceQueue(store:store))));
      await tester.pumpAndSettle();
      expect(find.text('QA Supervisor'), findsOneWidget);
      expect(find.text('Plant · Team North'), findsOneWidget);
      expect(find.text('Work date  2026-12-16'), findsOneWidget);
      await tester.tap(find.byKey(const Key('late_approve_r1')));
      await tester.pumpAndSettle();
      expect(api.lateFields, {'decision':'approve'});
      expect(store.lateAttendanceRequests, isEmpty);
      expect(find.byKey(const Key('late_attendance_queue')), findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      store.dispose();
    }
  });

  testWidgets('a group with published attendance shows a direct error and change date action',(tester)async{
    final store=AppStore();await store.initialize();store.enter(username:'ayesha');
    try{
      final day=DateTime.now();
      await store.postAttendance('group-1',day,{'ayesha':false,'rafi':false},permit:evidence);
      await tester.pumpWidget(MaterialApp(theme:cytechTheme(),
        home:AttendanceEditor(store:store,groupId:'group-1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('attendance_duplicate')),findsOneWidget);
      expect(find.text(AttendanceAlreadyPublished(day).toString()),findsOneWidget);
      expect(find.byKey(const Key('publish_attendance')),findsNothing);
      await tester.tap(find.byKey(const Key('attendance_choose_another_day')));
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog),findsOneWidget);
    }finally{
      await tester.pumpWidget(const SizedBox.shrink());
      store.dispose();
    }
  });

  testWidgets('attendance publish is disabled before permit entry',(tester)async{
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    await tester.pumpWidget(MaterialApp(theme:cytechTheme(),
      home:AttendanceEditor(store:store,groupId:'group-1')));
    await tester.pumpAndSettle();
    final button=tester.widget<FilledButton>(find.byKey(const Key('publish_attendance')));
    expect(button.onPressed,isNull);
    expect(find.text('Enter 5 permit digits'),findsOneWidget);
  });

  testWidgets('a photo fills the five-digit field and replacing it never leaves a stale number',(tester)async{
    final photo=XFile.fromData(Uint8List.fromList(img.encodePng(img.Image(width:20,height:20))),
      name:'permit.png',mimeType:'image/png');
    var code='',valid=true;
    final busy=<bool>[];
    await tester.pumpWidget(MaterialApp(theme:cytechTheme(),home:Scaffold(body:ListView(children:[
      WorkPermitField(pickImage:(_)async=>photo,
        scanPhoto:(_)async=>valid?'01234':'bad',
        onBusy:busy.add,onChanged:(scan)=>code=scan?.code??'')
    ]))));
    final gallery=find.byKey(const Key('permit_gallery'));
    final field=find.byKey(const Key('permit_number'));
    await tester.tap(gallery);
    await tester.pumpAndSettle();
    expect(busy,[true,false]);
    expect(code,'01234');
    expect(tester.widget<TextFormField>(field).controller!.text,'01234');
    expect(find.byKey(const Key('remove_permit_photo')),findsOneWidget);
    valid=false;
    await tester.ensureVisible(gallery);
    await tester.tap(gallery);
    await tester.pumpAndSettle();
    expect(code,isEmpty);
    expect(tester.widget<TextFormField>(field).controller!.text,isEmpty);
    expect(find.byKey(const Key('remove_permit_photo')),findsNothing);
    await tester.enterText(field,'12345');
    expect(tester.widget<TextFormField>(field).controller!.text,'12345');
  });

  testWidgets('permanent workers start checked and can be marked absent',(tester)async{
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    tester.view.physicalSize=const Size(390,2100);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    try{
      store.saveGroupTeams('group-1',[
        GroupTeamAssignment(teamId:'team-1',role:'auto',assignedOn:'2026-12-14')
      ]);
      final i=store.teams.indexWhere((t)=>t.id=='team-1'),team=store.team('team-1');
      store.teams[i]=CrewTeam(id:team.id,name:team.name,description:team.description,
        memberIds:team.memberIds,permanentMemberIds:['rafi']);
      await tester.pumpWidget(MaterialApp(theme:cytechTheme(),home:
        AttendanceEditor(store:store,groupId:'group-1',teamId:'team-1')));
      await tester.pumpAndSettle();
      final check=find.byKey(const ValueKey('attendance_rafi'));
      expect(tester.widget<CheckboxListTile>(check).value,isTrue);
      await tester.tap(check);
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(check).value,isFalse);
      expect(find.byKey(const Key('overtime_value_rafi')),findsNothing);
    }finally{
      await tester.pumpWidget(const SizedBox.shrink());
      store.dispose();
    }
  });

  testWidgets('checked means present and unchecked means absent without any extra selection',(tester)async{
    final store=AppStore();await store.initialize();store.enter(username:'ayesha');
    tester.view.physicalSize=const Size(390,1800);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    try{
      await tester.pumpWidget(MaterialApp(theme:cytechTheme(),home:Scaffold(body:Builder(builder:(context)=>
        TextButton(onPressed:()=>Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>
          AttendanceEditor(store:store,groupId:'group-1'))),child:const Text('Open attendance'))))));
      await tester.tap(find.text('Open attendance'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('attendance_fahim')),findsNothing);
      expect(find.byKey(const ValueKey('attendance_nabila')),findsNothing);
      final check=find.byKey(const ValueKey('attendance_ayesha'));
      expect(tester.widget<CheckboxListTile>(check).value,isFalse);
      expect(tester.widget<CheckboxListTile>(find.byKey(const ValueKey('attendance_rafi'))).value,isFalse);
      await tester.enterText(find.byKey(const Key('permit_number')),'01234');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(find.byKey(const Key('publish_attendance'))).onPressed,isNotNull);
      await tester.tap(check);
      await tester.pumpAndSettle();
      final extra=find.byKey(const Key('overtime_value_ayesha'));
      await tester.enterText(extra,'2.5');
      await tester.pumpAndSettle();
      await tester.tap(check);
      await tester.pumpAndSettle();
      expect(extra,findsNothing);
      await tester.tap(check);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(extra).controller!.text,isEmpty);
      expect(find.byKey(const Key('overtime_value_ayesha')),findsOneWidget);
      await tester.tap(find.byKey(const Key('publish_attendance')));
      await tester.pumpAndSettle();
      expect(store.attendance.first.present,{'ayesha':true,'rafi':false});
      expect(store.attendance.first.hoursFor('ayesha'),8);
      expect(store.attendance.first.hoursFor('rafi'),0);
    }finally{
      await tester.pumpWidget(const SizedBox.shrink());
      store.dispose();
    }
  });

  testWidgets('admin can open records while members do not see them', (tester) async {
    final store = AppStore();
    await store.initialize();
    store.enter(username: 'admin');
    await tester.pumpWidget(MyApp(store: store));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('dock_all_sections')));
    await tester.pumpAndSettle();
    final records = find.byKey(const Key('navigation_sheet_5'));
    await tester.ensureVisible(records);
    expect(
      find.descendant(of: records, matching: find.text('Records')),
      findsOneWidget,
    );
    await tester.tap(records);
    await tester.pumpAndSettle();
    expect(find.text('Attendance Records'), findsOneWidget);

    store.demoAs('rafi');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dock_all_sections')));
    await tester.pumpAndSettle();
    final memberRecords = find.byKey(const Key('navigation_sheet_5'));
    expect(
      find.descendant(of: memberRecords, matching: find.text('Records')),
      findsNothing,
    );
    expect(
      find.descendant(of: memberRecords, matching: find.text('Appeals')),
      findsOneWidget,
    );
    final memberNotifications = find.byKey(const Key('navigation_sheet_6'));
    expect(
      find.descendant(of: memberNotifications, matching: find.text('Notifications')),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    store.dispose();
  });

  test('engineer approval is individual, role-scoped, durable and survives a duplicate attempt',()async{
    final store=AppStore();await store.initialize();store.enter(username:'ayesha');
    await store.postAttendance('group-1',DateTime(2026,11,22),
      {'ayesha':true,'rafi':true},hours:{'ayesha':9,'rafi':8},permit:evidence);
    // Historical reports had no route and allowed each group engineer to review.
    store.attendance[0]=AttendanceReport.fromJson({...store.attendance.first.toJson(),
      'reviewEngineerName':'','workedUnderCompany':''});
    final report=store.attendance.first;
    expect(report.approvals,isEmpty);
    await expectLater(store.approveAttendance(report.id),throwsStateError);
    store.demoAs('rafi');
    await expectLater(store.approveAttendance(report.id),throwsStateError);
    store.demoAs('admin');
    await expectLater(store.approveAttendance(report.id),throwsStateError);
    store.demoAs('sadia');
    await expectLater(store.approveAttendance(report.id),throwsStateError);
    store.demoAs('fahim'); // Also a supervisor in a different group.
    expect(store.hasEngineerRole,isTrue);
    expect(store.engineerPendingAttendance.any((a)=>a.id==report.id),isTrue);
    await store.approveAttendance(report.id);
    expect(store.attendanceById(report.id)!.approvals['fahim']!.engineerName,'Fahim Ahmed');
    expect(store.engineerPendingAttendance.any((a)=>a.id==report.id),isFalse);
    expect(store.engineerApprovedAttendance.any((a)=>a.id==report.id),isTrue);
    await expectLater(store.approveAttendance(report.id),throwsStateError);
    store.demoAs('nabila');
    expect(store.engineerPendingAttendance.any((a)=>a.id==report.id),isTrue);
    await store.approveAttendance(report.id);
    final restored=AppStore();await restored.initialize();restored.enter(username:'admin');
    final saved=restored.attendanceById(report.id)!;
    expect(saved.approvals.keys,containsAll(['fahim','nabila']));
    expect(saved.approvals['fahim']!.approvedAt,isNotEmpty);
    expect(saved.hoursFor('ayesha'),9);
    expect(saved.permit!.code,evidence.code);
    await expectLater(restored.postAttendance('group-1',DateTime(2026,11,22),
      {'ayesha':true,'rafi':true},hours:{'ayesha':8,'rafi':8},permit:evidence,reviewEngineerId:'fahim'),
      throwsA(isA<AttendanceAlreadyPublished>()));
    expect(restored.attendance.first.id,report.id);
    expect(restored.isCurrentAttendance(saved),isTrue);
    restored.demoAs('fahim');
    expect(restored.engineerPendingAttendance.any((a)=>a.id==report.id),isFalse);
    expect(restored.engineerApprovedAttendance.any((a)=>a.id==report.id),isTrue);
    expect(restored.canApproveAttendance(saved),isFalse);
  });

  testWidgets('engineer approvals navigation and confirmation update the same record',(tester)async{
    final store=AppStore();await store.initialize();store.enter(username:'fahim');
    // Engineer of Site Alpha, supervisor of Warehouse. Legacy sample is pending.
    final report=store.engineerPendingAttendance.first;
    await tester.pumpWidget(MyApp(store:store));await tester.pumpAndSettle();
    final warning=find.byKey(const Key('pending_approval_warning'));
    await tester.scrollUntilVisible(warning,150,scrollable:find.byType(Scrollable).first);
    expect(tester.widget<Material>(warning).color,const Color(0xFFB91C1C));
    expect(find.byKey(const Key('dock_5')),findsOneWidget);
    await tester.tap(find.byKey(const Key('dock_5')));await tester.pumpAndSettle();
    expect(find.text('Approvals'),findsWidgets);
    expect(find.byKey(const Key('approval_pending_tab')),findsOneWidget);
    final approvalsScroll=find.descendant(of:find.byKey(const Key('engineer_approval_list')),
      matching:find.byType(Scrollable)).first;
    final download=find.byKey(const Key('approval_download'));
    await tester.scrollUntilVisible(download,150,scrollable:approvalsScroll);
    await tester.pumpAndSettle();
    expect(download,findsOneWidget);
    await tester.tap(download);await tester.pumpAndSettle();
    final page=find.byType(AttendanceDownloadPage);
    expect(tester.widget<AttendanceDownloadPage>(page).engineerApproved,isFalse);
    expect(find.byKey(const Key('report_range')),findsOneWidget);
    await tester.tap(find.descendant(of:page,matching:find.byIcon(Icons.arrow_back_ios_new_rounded)).first);
    await tester.pumpAndSettle();
    final review=find.byKey(ValueKey('engineer_review_'+report.id));
    await tester.scrollUntilVisible(review,180,scrollable:approvalsScroll);
    await tester.pumpAndSettle();
    await tester.tap(review);await tester.pumpAndSettle();
    expect(find.byType(AttendanceRecordDetail),findsOneWidget);
    await tester.tap(find.byKey(const Key('approve_attendance')));await tester.pumpAndSettle();
    await tester.tap(find.descendant(of:find.byType(AlertDialog),matching:find.text('Approve')));await tester.pumpAndSettle();
    expect(store.attendanceById(report.id)!.approvals.containsKey('fahim'),isTrue);
    expect(find.byKey(const Key('approve_attendance')),findsNothing);
    final approvalText=find.text('ENGINEER APPROVED');
    await tester.scrollUntilVisible(approvalText,120,scrollable:find.descendant(
      of:find.byType(AttendanceRecordDetail),matching:find.byType(Scrollable)).first);
    expect(approvalText,findsWidgets);
    await tester.tap(find.descendant(of:find.byType(AttendanceRecordDetail),
        matching:find.byIcon(Icons.arrow_back_ios_new_rounded)).first);
    await tester.pumpAndSettle();
    expect(store.engineerPendingAttendance.any((a)=>a.id==report.id),isFalse);
    expect(store.engineerApprovedAttendance.any((a)=>a.id==report.id),isTrue);
  });

  test('scan and date range requests use the team scope and preserve leading zeros',()async{
    final api=_RecordingManpowerApi()..token='session-test';
    final store=ProductionAppStore(api:api);
    try{
      await store.refresh();
      expect(await store.scanAttendancePermit('g','t','/photo.jpg'),'01234');
      expect(api.permitUpload,{'groupId':'g','teamId':'t','permit':'/photo.jpg'});
      final rows=await store.reportsForDates('2026-12-10','2026-12-11',groupId:'g',teamId:'t');
      expect(api.reportQuery,{'groupId':'g','teamId':'t','fromDate':'2026-12-10','toDate':'2026-12-11'});
      expect(rows.single.memberNames['w'],'Ana');
      expect(rows.single.present['w'],isFalse);
    }finally{store.dispose();}
  });

  test('inclusive range keeps both teams, skips replaced data and protects downloads',()async{
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    try{
      AttendanceReport row(String date,String team,{bool replaced=false})=>AttendanceReport(
        id:team+date+replaced.toString(),groupId:'group-1',groupName:'Plant',teamId:team,teamName:team,
        date:date,authorId:'ayesha',createdAt:date+'T10:00:00',reviewEngineerId:'fahim',
        permit:const PermitEvidence(code:'01234',imagePath:'/api/image',scannedAt:'2026-12-01T12:00:00'),
        present:{'ayesha':true,'rafi':false},memberNames:{'ayesha':'=Test, "A"','rafi':'Rafi'},
        hours:{'ayesha':10.5,'rafi':9},isSuperseded:replaced);
      final sample=[row('2026-12-09','A'),row('2026-12-10','A',replaced:true),
        row('2026-12-10','A'),row('2026-12-10','B'),row('2026-12-11','A'),row('2026-12-12','A')];
      List<AttendanceReport> select({String? end,String? team})=>sample.where((a)=>
        AttendanceSelection.allowed(store,a)&&AttendanceSelection.matches(store,a,from:'2026-12-10',
          through:end,teamId:team,groupId:'group-1',permitFilter:'verified',query:'01234')).toList();
      expect(select().length,2);
      expect(select(team:'B').length,1);
      expect(select(end:'2026-12-09'),isEmpty);
      final rows=select(end:'2026-12-11');
      expect(rows.length,3);
      final csv=utf8.decode(AttendanceSelection.csv(store,rows));
      expect(csv.trim().split('\r\n').length,7);
      expect(csv,contains("'=Test,"));
      expect(csv,contains('""A""'));
      expect(csv,contains('Absent,0,0,0,0,"01234"'));
      expect(csv,contains('Present,1,8,2.5,10.5'));
      expect(csv,isNot(contains('2026-12-09')));
      expect(csv,isNot(contains('2026-12-12')));
      store.demoAs('fahim');
      expect(AttendanceSelection.matches(store,rows.first,engineerApproved:false),isTrue);
      expect(AttendanceSelection.matches(store,rows.first,engineerApproved:true),isFalse);
      final pdf=await DailyAttendancePdf.buildSelection(store,rows,'2026-12-10 to 2026-12-11');
      expect(String.fromCharCodes(pdf.take(5)),'%PDF-');
      store.demoAs('ayesha');
      expect(AttendanceSelection.csv(store,rows),isNotEmpty);
      store.demoAs('rafi');
      expect(()=>AttendanceSelection.csv(store,rows),throwsStateError);
      await expectLater(DailyAttendancePdf.buildSelection(store,rows,'2026-12-10 to 2026-12-11'),throwsStateError);
    }finally{store.dispose();}
  });

  testWidgets('date range preview lists matching reports with PDF and CSV actions',(tester)async{
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    try{
      await store.postAttendance('group-1',DateTime(2026,11,22),{'ayesha':true,'rafi':false},permit:evidence);
      await tester.pumpWidget(MaterialApp(theme:cytechTheme(),home:AttendanceDownloadPage(
        store:store,groupId:'group-1',initialDay:'2026-11-21',initialEnd:'2026-11-22',query:'16385')));
      await tester.pumpAndSettle();
      expect(find.text('2026-11-21 to 2026-11-22'),findsOneWidget);
      expect(find.text('1 current report'),findsOneWidget);
      expect(find.byKey(const Key('report_pdf')),findsOneWidget);
      expect(find.byKey(const Key('report_csv')),findsOneWidget);
      expect(find.byKey(const Key('report_day')),findsOneWidget);
      expect(find.byKey(const Key('report_range')),findsOneWidget);
    }finally{
      await tester.pumpWidget(const SizedBox.shrink());
      store.dispose();
    }
  });

  test('daily attendance export selects latest reports, date and group and includes permit appendix',()async{
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    final image=img.Image(width:100,height:140);
    img.fill(image,color:img.ColorRgb8(220,230,220));
    final file=await File(evidenceDirectory.path+'/permit_valid.jpg').writeAsBytes(img.encodeJpg(image));
    final proof=PermitEvidence(code:'16385',imagePath:file.path,scannedAt:'2026-11-21T10:00:00');
    final day=DateTime(2026,11,22);
    await store.postAttendance('group-1',day,{'ayesha':true,'rafi':false},hours:{'ayesha':12},permit:proof);
    final old=store.attendance.first;
    // Historical superseded rows from earlier releases are still excluded.
    store.attendance[0]=AttendanceReport.fromJson({...old.toJson(),'isSuperseded':true});
    await store.postAttendance('group-1',day,{'ayesha':true,'rafi':false},hours:{'ayesha':9},permit:proof,reviewEngineerId:'fahim');
    final latest=store.attendance.first;
    await store.postAttendance('group-2',day,{'tanvir':true,'fahim':false},hours:{'tanvir':8},permit:proof);
    store.demoAs('fahim');await store.approveAttendance(latest.id);
    await expectLater(DailyAttendancePdf.build(store,'2026-11-22'),throwsStateError);
    store.demoAs('admin');
    final all=DailyAttendancePdf.records(store,'2026-11-22');
    expect(all.length,2);
    expect(all.any((a)=>a.id==old.id),isFalse);
    expect(all.fold<double>(0,(sum,a)=>sum+a.totalHours),17);
    final selected=DailyAttendancePdf.records(store,'2026-11-22',groupId:'group-1').single;
    expect(selected.approvals['fahim']?.engineerName,'Fahim Ahmed');
    expect(selected.totalOvertime,1);
    final green=DailyAttendancePdf.approvalColor(true);
    final red=DailyAttendancePdf.approvalColor(false);
    expect(green.green,greaterThan(green.red));
    expect(red.red,greaterThan(red.green));
    final pdf=await DailyAttendancePdf.build(store,'2026-11-22');
    final noPhotos=await DailyAttendancePdf.build(store,'2026-11-22',includePermits:false);
    expect(String.fromCharCodes(pdf.take(5)),'%PDF-');
    expect(pdf.length,greaterThan(noPhotos.length));
    expect(DailyAttendancePdf.records(store,'2099-01-01'),isEmpty);
    await expectLater(DailyAttendancePdf.build(store,'2099-01-01'),throwsStateError);
  });

  testWidgets('admin attendance records opens daily print settings',(tester)async{
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    await tester.pumpWidget(MaterialApp(theme:cytechTheme(),
      home:Scaffold(body:AttendanceRecordsCenter(store:store))));await tester.pumpAndSettle();
    final button=find.byKey(const Key('records_daily_print'));
    await tester.ensureVisible(button);await tester.tap(button);await tester.pumpAndSettle();
    expect(find.byType(DailyAttendancePrintPage),findsOneWidget);
    expect(find.byKey(const Key('daily_print_submit')),findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const Key('daily_print_submit'))).onPressed,isNotNull);
    expect(find.byKey(const Key('daily_print_share')),findsOneWidget);
  });
  test('archived account retains worker identity for financial history',(){
    final person=Person.fromJson({
      'id':'archived-person','name':'Archived Worker',
      'username':'archived','isActive':false,'isDeleted':true,
      'requestedRole':'engineer','hourlyRate':350,
    });
    expect(person.isDeleted,isTrue);
    expect(person.isActive,isFalse);
    expect(person.hourlyRate,350);
    expect(Person.fromJson(person.toJson()).isDeleted,isTrue);
  });

  testWidgets('directory orders engineers before workers and filters sections',(tester)async{
    final store=AppStore();await store.initialize();store.enter(username:'admin');
    try{
      await tester.pumpWidget(MaterialApp(theme:cytechTheme(),home:Scaffold(body:UsersCenter(store:store))));
      await tester.pumpAndSettle();
      final list=tester.widget<ListView>(find.byType(ListView).first);
      final children=(list.childrenDelegate as SliverChildListDelegate).children;
      int position(String key)=>children.indexWhere((c)=>c.key==ValueKey(key));
      expect(position('account_fahim'),greaterThanOrEqualTo(0));
      expect(position('account_fahim'),lessThan(position('account_rafi')));
      expect(position('account_rafi'),lessThan(position('account_admin')));
      await tester.enterText(find.byType(TextField).first,'Rafi Hasan');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('Engineers')),findsNothing);
      expect(find.byKey(const ValueKey('Workers')),findsOneWidget);
      expect(find.byKey(const ValueKey('account_rafi')),findsOneWidget);
      await tester.enterText(find.byType(TextField).first,'no_account_xx');
      await tester.pumpAndSettle();
      expect(find.text('No users found.'),findsOneWidget);
    }finally{store.dispose();}
  });

  testWidgets('Admin users screen offers cleanup for legacy removed accounts',(tester)async{
    final store=AppStore();
    await store.initialize();store.enter(username:'admin');
    store.people.add(Person(id:'archived-qa',name:'Archived QA Worker',
      username:'archived-qa',isActive:false,isDeleted:true));
    await tester.pumpWidget(MaterialApp(theme:cytechTheme(),
      home:Scaffold(body:UsersCenter(store:store))));
    await tester.pumpAndSettle();
    expect(find.text('Users & roles'),findsOneWidget);
    await tester.scrollUntilVisible(find.text('Archived QA Worker'),200,
      scrollable:find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('Archived QA Worker'),findsOneWidget);
    expect(find.textContaining('This legacy account still occupies its username.'),findsOneWidget);
    expect(find.text('Permanently delete'),findsWidgets);
  });

  testWidgets('non-admin worker cannot open user management',(tester)async{
    final store=AppStore();await store.initialize();store.enter(username:'rafi');
    await tester.pumpWidget(MaterialApp(theme:cytechTheme(),
      home:Scaffold(body:UsersCenter(store:store))));
    await tester.pumpAndSettle();
    expect(find.text('Admin access required.'),findsOneWidget);
  });

}


class _LateTestStore extends AppStore {
  String state='locked';
  int sent=0;
  @override
  Future<AttendanceGate> attendanceGate(String groupId, String? teamId, DateTime date,
      {bool requestApproval = false}) async {
    if (requestApproval) {
      sent++;
      state='pending';
    }
    return AttendanceGate(state);
  }
}

class _RecordingManpowerApi extends ManpowerApi {
  _RecordingManpowerApi() : super(baseUrl:'https://cytechbd.com/api/v1/manpower');
  int bootstrapCalls=0;
  bool failNextBootstrap=false;
  Completer<Map<String,dynamic>>? nextBootstrap;
  Map<String,dynamic>? lastRoleApproval;
  Map<String,dynamic>? lastWorkerRequest;
  Map<String,dynamic>? lastTeamRequest;
  Map<String,dynamic>? lastGroupTeamsRequest;
  String? lastGroupTeamsPath;
  Map<String,dynamic>? lastPermanentRequest;
  String? lastEventPath;
  Map<String,String>? lastEventFields;
  Map<String,String>? permitUpload,reportQuery;
  Map<String,String>? checkedDay;
  int publishStatus=409;
  bool pendingLate=false;
  Object? lateFields;
  @override Future<dynamic> multipartRequest(String method,String path,Map<String,String> fields,
      {required Map<String,String> files})async{
    expect(path,'/attendance/publish');
    throw ManpowerApiException(publishStatus,'Attendance cannot be published.');
  }
  @override Future<dynamic> multipart(String path,Map<String,String> fields,
      {required String fileField,required String filePath})async{
    expect(path,'/attendance/scan');
    permitUpload={...fields,fileField:filePath};
    return {'valid':true,'code':'01234'};
  }

  @override
  Future<dynamic> multipartWorkEvent(String path,Map<String,String> fields,
      {Uint8List? documentBytes,String? documentName})async{
    lastEventPath=path;
    lastEventFields=fields;
    return {'id':'po'};
  }

  Map<String,dynamic> snapshot()=>{
    'currentUserId':'admin-1',
    if(pendingLate)'lateAttendanceRequests':[{
      'id':'r1','requesterName':'QA Supervisor','groupName':'Plant','teamName':'Team North',
      'workDate':'2026-12-16T00:00:00',
    }],
    'overtimeMultiplier':1.5,
    'people':[{
      'id':'admin-1','name':'Cytech Admin','username':'cytech',
      'isAdmin':true,'requestedRole':'member','isActive':true,
    }],
    'teams':[],'groups':[],'events':[],'complaints':[],
    'workNotices':[],'attendance':[],
  };

  @override
  Future<dynamic> request(String method,String path,{Object? body}) async {
    if(method=='POST'&&path=='/users/lead/assign'){
      lastRoleApproval=Map<String,dynamic>.from(body! as Map);
      return {'userId':'lead','groupId':'site','role':'supervisor'};
    }
    if(method=='POST'&&path=='/attendance/late-requests'){
      lateFields=body;
      return {'status':'pending','published':false};
    }
    if(method=='POST'&&path=='/attendance/late-requests/r1/decide'){
      lateFields=body;
      pendingLate=false;
      return {'success':true};
    }
    if(method=='GET'&&path.startsWith('/attendance/published?')){
      checkedDay=Uri.parse(path).queryParameters;
      return {'published':false};
    }
    if(method=='POST'&&path=='/auth/login')throw ManpowerApiException(401,'  ');
    if(method=='GET'&&path.startsWith('/attendance/reports?')){
      reportQuery=Uri.parse(path).queryParameters;
      return {'attendance':[{'id':'r','groupId':'g','teamId':'t','authorId':'admin-1',
        'date':'2026-12-10','createdAt':'2026-12-10T12:00:00','isSuperseded':false,
        'present':{'w':false},'memberNames':{'w':'Ana'}}]};
    }
    if(method=='GET'&&path=='/bootstrap'){
      bootstrapCalls++;
      if(failNextBootstrap){
        failNextBootstrap=false;
        throw ManpowerApiException(503,'Temporary sync outage');
      }
      final gate=nextBootstrap;
      if(gate!=null){
        nextBootstrap=null;
        return gate.future;
      }
      return snapshot();
    }
    if(method=='GET'&&path=='/permanent-work'){
      return {'canManage':false,'permanent':[],'requests':[]};
    }
    if(method=='POST'&&path=='/permanent-work/requests'){
      lastPermanentRequest=Map<String,dynamic>.from(body! as Map);
      return {'count':1};
    }
    if(method=='PUT'&&path.startsWith('/groups/')&&path.endsWith('/teams')){
      lastGroupTeamsPath=path;
      lastGroupTeamsRequest=Map<String,dynamic>.from(body! as Map);
      return {'message':'Group teams saved','teamCount':2,'memberCount':3};
    }
    if(method=='POST'&&path=='/teams'){
      lastTeamRequest=Map<String,dynamic>.from(body! as Map);
      return {'id':'new-team-id','message':'Team saved'};
    }
    if(method=='POST'&&path=='/workers'){
      lastWorkerRequest=Map<String,dynamic>.from(body! as Map);
      return {'id':'new-worker-id'};
    }
    throw StateError('Unexpected request: $method $path');
  }
}

