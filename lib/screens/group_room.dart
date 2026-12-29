import 'dart:async';
import 'package:flutter/material.dart';
import 'attendance_download.dart';
import 'package:get/get.dart';
import 'work_events_view.dart';
import '../core/workforce_reactive.dart';
import '../core/app_store.dart';
import '../core/production_app_store.dart';
import '../core/cytech_theme.dart';
import 'management_pages.dart';
import '../core/payroll.dart';
import 'dart:io';
import '../core/permit_scanner.dart';
import '../core/permit_evidence.dart';
import 'work_permit_field.dart';
import 'attendance_records.dart';
import 'attendance_approval_widgets.dart';

class GroupRoom extends StatefulWidget{
  const GroupRoom({super.key,required this.store,required this.groupId,this.initialTab=0,this.teamId});
  final AppStore store;final String groupId;final int initialTab;final String? teamId;
  @override State<GroupRoom> createState()=>_GroupRoomState();
}
class _GroupRoomState extends State<GroupRoom>{
  String issueFilter='All';
  late final RxInt roomTab=widget.initialTab.obs;
  late final String _workEventsTag=UniqueKey().toString();
  TeamWorkEventsController? _workEvents;
  int get tab=>roomTab.value;
  void switchTab(int index)=>roomTab.value=index;
  final message=TextEditingController(),scroll=ScrollController();
  @override void initState(){
    super.initState();
    if(widget.teamId!=null){
      _workEvents=Get.put(TeamWorkEventsController(
        widget.store,widget.groupId,widget.teamId!),tag:_workEventsTag);
    }
  }
  @override void dispose(){
    if(_workEvents!=null&&Get.isRegistered<TeamWorkEventsController>(tag:_workEventsTag)){
      Get.delete<TeamWorkEventsController>(tag:_workEventsTag,force:true);
    }
    roomTab.close();message.dispose();scroll.dispose();super.dispose();
  }
  Future<void> send()async{
    if(message.text.trim().isEmpty)return;
    final text=message.text;
    try{
      if(widget.store is ProductionAppStore){
        await (widget.store as ProductionAppStore).sendMessageRemote(widget.groupId,text,teamId:widget.teamId);
      }else{widget.store.postMessage(widget.groupId,text,teamId:widget.teamId);}
      message.clear();
      WidgetsBinding.instance.addPostFrameCallback((_){
        if(scroll.hasClients)scroll.animateTo(scroll.position.maxScrollExtent,
          duration:const Duration(milliseconds:260),curve:Curves.easeOut);
      });
    }catch(e){if(mounted)toast(context,'Message not sent: $e');}
  }

  Future<void> _deleteGroup(WorkGroup g)async{
    if(!widget.store.isAdmin)return;
    final input=TextEditingController();
    try{
      final confirmed=await showDialog<bool>(context:context,builder:(dialogContext)=>
        AlertDialog(title:const Text('Permanently delete Group?'),
          content:Column(mainAxisSize:MainAxisSize.min,
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              const Text('This deletes all related Team chats, Work Events, documents, attendance, Work Permits and payroll data directly from SQL. There is NO archive or undo.'),
              const SizedBox(height:14),
              Text('Type "${g.name}" to confirm',style:const TextStyle(fontWeight:FontWeight.w800)),
              const SizedBox(height:7),
              TextField(controller:input,autofocus:true,
                decoration:const InputDecoration(hintText:'Exact Group name')),
            ]),
          actions:[
            TextButton(onPressed:()=>Navigator.pop(dialogContext,false),
              child:const Text('CANCEL')),
            ValueListenableBuilder<TextEditingValue>(valueListenable:input,builder:(ctx,value,_)=>
              FilledButton(onPressed:value.text==g.name?
                ()=>Navigator.pop(dialogContext,true):null,
                child:const Text('DELETE FOREVER'))),
          ]));
      if(confirmed!=true)return;
      if(widget.store is ProductionAppStore){
        await (widget.store as ProductionAppStore).permanentlyDeleteGroupRemote(g.id,g.name);
      }else{widget.store.deleteGroup(g.id);}
      if(mounted){
        toast(context,'Group and all related SQL records deleted');
        Navigator.pop(context);
      }
    }catch(error){if(mounted)toast(context,'Delete failed: $error');}
    finally{input.dispose();}
  }
  Future<void> _deleteTeamActivity(String kind,String id)async{
    final groupId=widget.groupId,teamId=widget.teamId;
    if(!widget.store.isAdmin||teamId==null)return;
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Delete permanently?'),
      content:Text('This $kind will be erased from SQL, not archived. This cannot be undone.'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('CANCEL')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),
          child:const Text('DELETE PERMANENTLY')),
      ]));
    if(yes!=true)return;
    try{
      if(widget.store is ProductionAppStore){
        await (widget.store as ProductionAppStore)
          .permanentlyDeleteActivityRemote(groupId,teamId,kind,id);
      }else{widget.store.deleteTeamActivity(groupId,teamId,kind,id);}
      if(mounted)toast(context,'Permanently deleted');
    }catch(e){if(mounted)toast(context,'Delete failed: $e');}
  }

  void navigate(Widget page)=>Navigator.push(context,MaterialPageRoute(builder:(_)=>page));
  @override Widget build(BuildContext context)=>WorkforceReactive(store:widget.store,
    builder:(context,_){
    final found=widget.store.groups.where((g)=>g.id==widget.groupId);
    if(found.isEmpty)return const Scaffold(body:SafeArea(child:Center(child:Text('Group deleted'))));
    final g=found.first,s=widget.store;
    if(!s.canSee(g))return const Scaffold(body:SafeArea(child:Center(child:Text('You are not assigned to this group'))));
    if(g.teamAssignments.isNotEmpty&&widget.teamId==null)return _teamDirectory(g);
    if(!s.canEnterTeam(g,widget.teamId))return const Scaffold(
      body:SafeArea(child:Center(child:Text('You are not assigned to this Team'))));
    final notices=s.reportsFor(g.id,teamId:widget.teamId),
      issues=s.complaintsFor(g.id,teamId:widget.teamId);
    final team=s.teams.where((t)=>t.id==widget.teamId).firstOrNull;
    return Scaffold(body:SafeArea(child:Column(children:[
      Container(color:cyNavy,child:Column(children:[
        Padding(padding:const EdgeInsets.fromLTRB(10,13,13,14),child:Row(children:[
          IconButton(onPressed:()=>Navigator.pop(context),
            icon:const Icon(Icons.arrow_back_ios_new_rounded,color:Colors.white,size:19)),
          GroupArtwork(group:g,size:45),const SizedBox(width:10),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(team?.name??g.name,maxLines:1,overflow:TextOverflow.ellipsis,
              style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w900,fontSize:15)),
            const SizedBox(height:4),
            Text(s.roomMemberIds(g,widget.teamId).length.toString()+
              ' MEMBERS · '+(s.roomRole(g,widget.teamId,s.currentUserId)=='supervisor'?'TEAM LEADER':s.roomRole(g,widget.teamId,s.currentUserId).toUpperCase()),
              style:const TextStyle(color:Color(0xFFB1C8D9),fontSize:10,
                fontWeight:FontWeight.w800,letterSpacing:.4))
          ])),
          if(s.isAdmin)PopupMenuButton<String>(
            icon:const Icon(Icons.more_vert_rounded,color:Colors.white),
            color:Colors.white,onSelected:(v)async{
              if(v=='assign')navigate(AssignmentEditor(store:s,groupId:g.id));
              if(v=='edit')navigate(GroupEditor(store:s,groupId:g.id));
              if(v=='delete')await _deleteGroup(g);
            },itemBuilder:(_)=>[
              const PopupMenuItem(value:'assign',child:Text('Manage Teams')),
              const PopupMenuItem(value:'edit',child:Text('Edit group')),
              const PopupMenuItem(value:'delete',child:Text('Delete permanently')),
            ])
          else const Icon(Icons.lock_outline_rounded,color:Colors.white54,size:19),
        ])),
        Padding(padding:const EdgeInsets.fromLTRB(19,0,19,15),child:Row(children:[
          StatusPill('LIVE WORKSPACE',tint:const Color(0xFFBFF1D7),
            background:const Color(0xFF164D40),icon:Icons.circle),
          const SizedBox(width:6),
          if(notices.isNotEmpty)StatusPill(notices.length.toString()+' NOTICES',
            tint:Colors.white,background:const Color(0xFF20405B)),
          const Spacer(),
          if(s.canPublishTeam(g,widget.teamId))
            InkWell(onTap:()=>navigate(AttendanceEditor(store:s,groupId:g.id,teamId:widget.teamId)),
              child:const Icon(Icons.add_circle_rounded,color:cyOrange,size:24)),
          if(s.canComplainTeam(g,widget.teamId))
            InkWell(onTap:()=>navigate(ComplaintEditor(store:s,groupId:g.id,teamId:widget.teamId)),
              child:const Icon(Icons.report_problem_rounded,color:cyOrange,size:24)),
        ])),
      ])),
      Obx(()=>Container(color:Colors.white,padding:const EdgeInsets.fromLTRB(12,8,12,8),
        child:SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
          _tabButton(0,'Chat',Icons.chat_bubble_outline_rounded),
          _tabButton(1,'Attendance',Icons.fact_check_outlined,badge:notices.length),
          if(widget.teamId!=null)_tabButton(4,'Notices',Icons.campaign_outlined,
            badge:s.teamNoticesFor(g.id,widget.teamId!).length),
          if(_workEvents!=null)_tabButton(5,'Work Events',Icons.event_note_rounded,
            badge:_workEvents!.records.where((e)=>!e.completed).length),
          _tabButton(2,'Issues',Icons.report_gmailerrorred_outlined,badge:issues.length),
          _tabButton(3,'People',Icons.people_outline_rounded),
        ])))),
      Expanded(child:Obx(()=>switch(tab){
        1=>_notices(notices,g),
        2=>_issues(issues,g),
        3=>_people(g),
        4=>_teamNotices(g),
        5=>_workEvents==null?const SizedBox.shrink():
            TeamWorkEventsPanel(controller:_workEvents!),
        _=>_chat(g),
      })),
      Obx(()=>tab==0?_composer():const SizedBox.shrink()),
    ])));
  });
  Widget _teamDirectory(WorkGroup g){
    final s=widget.store,links=s.roomLinks(g);
    return Scaffold(body:SafeArea(child:Column(children:[
      AppPageHeader(title:g.name,subtitle:'GROUP / TEAM WORKSPACES'),
      Expanded(child:ListView(padding:const EdgeInsets.fromLTRB(18,8,18,28),children:[
        Container(padding:const EdgeInsets.all(19),decoration:BoxDecoration(
          color:cyNavy,borderRadius:BorderRadius.circular(22)),child:Column(
          crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Icon(Icons.account_tree_rounded,color:cyOrange,size:30),
            const SizedBox(height:12),
            const Text('One group. Dedicated teams.',style:TextStyle(
              color:Colors.white,fontSize:22,fontWeight:FontWeight.w900)),
            const SizedBox(height:7),
            const Text('Each Team has its own chat, notices, attendance and issues. '
              'Only its members can access the Team workspace.',
              style:TextStyle(color:Color(0xFFD5E7E9),fontSize:12,height:1.6)),
          ])),
        const SizedBox(height:19),
        SectionTitle('Teams in this Group',action:'${links.length} TEAMS'),
        if(links.isEmpty)const EmptyPanel(title:'No assigned Team',
          message:'Ask your administrator to link your Team to this Group.'),
        for(final link in links)Padding(padding:const EdgeInsets.only(bottom:12),
          child:CyCard(onTap:()=>navigate(GroupRoom(store:s,groupId:g.id,
            teamId:link.teamId)),child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              Row(children:[
                Container(height:50,width:50,decoration:BoxDecoration(
                  color:cyOrangeSoft,borderRadius:BorderRadius.circular(15)),
                  child:const Icon(Icons.groups_rounded,color:cyOrange,size:25)),
                const SizedBox(width:11),
                Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Text(s.teams.where((t)=>t.id==link.teamId)
                    .map((t)=>t.name).firstOrNull??'Assigned Team',
                    style:const TextStyle(color:cyNavy,fontSize:15,fontWeight:FontWeight.w900)),
                  const SizedBox(height:5),
                  Text('${s.roomMemberIds(g,link.teamId).length} active members',
                    style:const TextStyle(color:cyMuted,fontSize:11)),
                ])),
                const Icon(Icons.arrow_forward_ios_rounded,color:cyOrange,size:18),
              ]),
              const SizedBox(height:10),
              const Text('CHAT · NOTICES · ATTENDANCE · ISSUES · WORK EVENTS',
                style:TextStyle(fontSize:9,color:cyMuted,letterSpacing:.5,
                  fontWeight:FontWeight.w800)),
            ]))),
        if(s.isAdmin)Padding(padding:const EdgeInsets.only(top:14),
          child:SizedBox(width:double.infinity,child:OutlinedButton.icon(
            onPressed:()=>navigate(AssignmentEditor(store:s,groupId:g.id)),
            icon:const Icon(Icons.settings_outlined),
            label:const Text('MANAGE ASSIGNED TEAMS')))),
        if(s.isAdmin)Padding(padding:const EdgeInsets.only(top:9),
          child:OutlinedButton.icon(onPressed:()=>_deleteGroup(g),
            icon:const Icon(Icons.delete_forever_rounded,color:Color(0xFFB53630)),
            label:const Text('DELETE GROUP PERMANENTLY',
              style:TextStyle(color:Color(0xFFB53630),fontWeight:FontWeight.w800)))),
      ])),
    ])));
  }

  Future<void> _createTeamNotice(WorkGroup g)async{
    final teamId=widget.teamId;
    if(teamId==null||!widget.store.canPublishTeam(g,teamId))return;
    final title=TextEditingController(),message=TextEditingController();
    try{
      await showDialog<void>(context:context,builder:(dialogContext)=>AlertDialog(
        title:const Text('Publish Team notice'),
        content:SizedBox(width:460,child:Column(mainAxisSize:MainAxisSize.min,children:[
          TextField(controller:title,maxLength:140,
            decoration:const InputDecoration(labelText:'Notice title')),
          const SizedBox(height:8),
          TextField(controller:message,maxLength:3000,minLines:3,maxLines:6,
            decoration:const InputDecoration(labelText:'Message')),
        ])),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(dialogContext),
            child:const Text('CANCEL')),
          FilledButton(onPressed:()async{
            if(title.text.trim().length<3||message.text.trim().isEmpty){
              toast(dialogContext,'Enter a title and notice message.');return;
            }
            try{
              if(widget.store is ProductionAppStore){
                await (widget.store as ProductionAppStore).publishTeamNoticeRemote(
                  g.id,teamId,title.text,message.text);
              }else{
                widget.store.publishTeamNotice(g.id,teamId,title.text,message.text);
              }
              if(dialogContext.mounted)Navigator.pop(dialogContext);
              if(mounted)toast(context,'Team notice published');
            }catch(e){
              if(dialogContext.mounted)toast(dialogContext,'Notice not published: $e');
            }
          },child:const Text('PUBLISH')),
        ],
      ));
    }finally{title.dispose();message.dispose();}
  }

  Widget _teamNotices(WorkGroup g){
    final teamId=widget.teamId;
    if(teamId==null)return const Center(child:Text('Select a Team to view its notices'));
    final s=widget.store,notices=s.teamNoticesFor(g.id,teamId);
    return ListView(padding:const EdgeInsets.fromLTRB(17,14,17,25),children:[
      const Text('TEAM NOTICE BOARD',style:TextStyle(color:cyOrange,fontSize:10,
        letterSpacing:1.4,fontWeight:FontWeight.w900)),
      const SizedBox(height:7),
      const Text('Updates for your Team',style:TextStyle(color:cyNavy,
        fontSize:21,fontWeight:FontWeight.w900)),
      const SizedBox(height:6),
      const Text('Private announcements for the selected Team in this Group.',
        style:TextStyle(color:cyMuted,fontSize:12)),
      if(s.canPublishTeam(g,teamId))Padding(padding:const EdgeInsets.symmetric(vertical:15),
        child:SizedBox(width:double.infinity,child:FilledButton.icon(
          onPressed:()=>_createTeamNotice(g),
          icon:const Icon(Icons.campaign_rounded),label:const Text('PUBLISH NOTICE')))),
      const SizedBox(height:12),
      if(notices.isEmpty)const EmptyPanel(title:'No Team notices yet',
        message:'Team announcements will appear here.'),
      for(final n in notices)Padding(padding:const EdgeInsets.only(bottom:12),
        child:CyCard(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[
            const Icon(Icons.notifications_active_outlined,color:cyOrange),
            const SizedBox(width:9),
            Expanded(child:Text(n.title,style:const TextStyle(color:cyNavy,
              fontWeight:FontWeight.w900,fontSize:14))),
          ]),
          const SizedBox(height:10),
          Text(n.text,style:const TextStyle(color:cyNavy,height:1.55)),
          const SizedBox(height:10),
          Text('${n.authorName} · ${n.createdAt.length>=10?n.createdAt.substring(0,10):n.createdAt}',
            style:const TextStyle(color:cyMuted,fontSize:10)),
          if(s.isAdmin)TextButton.icon(onPressed:()=>
            _deleteTeamActivity('notice',n.id),
            icon:const Icon(Icons.delete_forever_rounded,color:Color(0xFFB23C32)),
            label:const Text('Delete permanently',style:TextStyle(color:Color(0xFFB23C32)))),
        ]))),
    ]);
  }

  Widget _tabButton(int index,String label,IconData icon,{int badge=0}){
    final active=tab==index;
    return SizedBox(width:94,child:InkWell(onTap:()=>switchTab(index),
      borderRadius:BorderRadius.circular(11),
      child:Container(padding:const EdgeInsets.symmetric(vertical:10),
        decoration:BoxDecoration(color:active?cyOrangeSoft:Colors.transparent,
          borderRadius:BorderRadius.circular(11)),
        child:Column(children:[
          Stack(clipBehavior:Clip.none,children:[
            Icon(icon,size:19,color:active?cyOrange:cyMuted),
            if(badge>0)Positioned(top:-6,right:-12,child:Container(
              padding:const EdgeInsets.symmetric(horizontal:4,vertical:1),
              decoration:BoxDecoration(color:cyOrange,borderRadius:BorderRadius.circular(9)),
              child:Text(badge.toString(),style:const TextStyle(
                fontSize:8,fontWeight:FontWeight.w900,color:Colors.white))))
          ]),
          const SizedBox(height:4),
          Text(label,style:TextStyle(fontSize:10,
            fontWeight:FontWeight.w900,color:active?cyOrange:cyMuted)),
        ]))));
  }
  Widget _chat(WorkGroup g){
    final s=widget.store,list=s.groupEvents(g.id,teamId:widget.teamId),
      notices=s.reportsFor(g.id,teamId:widget.teamId),
      issues=s.complaintsFor(g.id,teamId:widget.teamId);
    return ListView(controller:scroll,padding:const EdgeInsets.fromLTRB(15,12,15,16),children:[
      if(notices.isNotEmpty||issues.isNotEmpty)CyCard(color:const Color(0xFFFFFAF6),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Row(children:[
            Icon(Icons.push_pin_rounded,size:15,color:cyOrange),SizedBox(width:7),
            Text('IMPORTANT GROUP UPDATES',style:TextStyle(color:cyOrange,
              fontSize:10,fontWeight:FontWeight.w900,letterSpacing:1)),
          ]),
          const SizedBox(height:10),
          if(notices.isNotEmpty)InkWell(onTap:()=>switchTab(1),
            child:Row(children:[
              const Icon(Icons.fact_check_rounded,size:18,color:cyOrange),
              const SizedBox(width:8),
              Expanded(child:Text('Attendance notice · '+notices.first.date,
                style:const TextStyle(fontSize:11,fontWeight:FontWeight.w900,color:cyNavy))),
              const Icon(Icons.chevron_right_rounded,color:cyOrange,size:17),
            ])),
          if(notices.isNotEmpty&&issues.isNotEmpty)const Divider(height:18),
          if(issues.isNotEmpty)InkWell(onTap:()=>switchTab(2),
            child:Row(children:[
              const Icon(Icons.report_problem_rounded,size:18,color:cyPurple),
              const SizedBox(width:8),
              Expanded(child:Text('Engineering issues · '+issues.length.toString(),
                style:const TextStyle(fontSize:11,fontWeight:FontWeight.w900,color:cyNavy))),
              const Icon(Icons.chevron_right_rounded,color:cyPurple,size:17),
            ]))
        ])),
      const Padding(padding:EdgeInsets.symmetric(vertical:15),
        child:Center(child:Text('GROUP CONVERSATION',style:TextStyle(color:cyMuted,
          fontSize:9,letterSpacing:1.4,fontWeight:FontWeight.w900)))),
      if(list.isEmpty)const EmptyPanel(title:'Start the conversation',
        message:'Everyone assigned to this group can send messages.'),
      for(final event in list)Padding(padding:const EdgeInsets.only(bottom:13),
        child:switch(event.kind){
          'attendance'=>_attendanceEvent(event),
          'complaint'=>_complaintEvent(event),
          _=>_chatEvent(event),
        }),
    ]);
  }
  Widget _chatEvent(GroupEvent e){
    final s=widget.store,own=e.authorId==s.currentUserId;
    return Row(crossAxisAlignment:CrossAxisAlignment.end,
      mainAxisAlignment:own?MainAxisAlignment.end:MainAxisAlignment.start,children:[
      if(!own)...[PersonAvatar(s.person(e.authorId),size:31),const SizedBox(width:7)],
      Flexible(child:Column(crossAxisAlignment:own?CrossAxisAlignment.end:CrossAxisAlignment.start,children:[
        Padding(padding:const EdgeInsets.only(bottom:4,left:5,right:5),
          child:Text(own?'You':s.person(e.authorId).name,
            style:const TextStyle(color:cyMuted,fontSize:10,fontWeight:FontWeight.w800))),
        Container(padding:const EdgeInsets.symmetric(horizontal:13,vertical:11),
          decoration:BoxDecoration(color:own?cyNavy:Colors.white,
            border:Border.all(color:own?cyNavy:cyLine),
            borderRadius:BorderRadius.only(
              topLeft:const Radius.circular(15),topRight:const Radius.circular(15),
              bottomLeft:Radius.circular(own?15:4),bottomRight:Radius.circular(own?4:15))),
          child:Column(crossAxisAlignment:CrossAxisAlignment.end,children:[
            Text(e.text,style:TextStyle(color:own?Colors.white:cyNavy,
              fontSize:12,height:1.55)),
            const SizedBox(height:5),
            Text(_time(e.timestamp),style:TextStyle(fontSize:9,
              color:own?Colors.white60:cyMuted)),
            if(s.isAdmin&&widget.teamId!=null)TextButton.icon(
              onPressed:()=>_deleteTeamActivity('chat',e.id),
              icon:const Icon(Icons.delete_outline_rounded,size:15,
                color:Color(0xFFDD8B80)),
              label:Text('Delete permanently',style:TextStyle(
                color:own?Colors.white70:const Color(0xFFB73731),fontSize:9))),
          ]))
      ])),
    ]);
  }
  Widget _attendanceEvent(GroupEvent e){
    final match=widget.store.attendance.where((n)=>n.id==e.referenceId);
    if(match.isEmpty)return const SizedBox.shrink();
    return _attendanceCard(match.first,inChat:true);
  }
  Widget _complaintEvent(GroupEvent e){
    final match=widget.store.complaints.where((n)=>n.id==e.referenceId);
    if(match.isEmpty)return const SizedBox.shrink();
    return _complaintCard(match.first,inChat:true);
  }
  Widget _composer()=>Container(color:Colors.white,padding:const EdgeInsets.fromLTRB(13,9,13,13),
    child:Row(children:[
      Expanded(child:TextField(key:const Key('group_chat_input'),controller:message,
        textCapitalization:TextCapitalization.sentences,
        minLines:1,maxLines:4,textInputAction:TextInputAction.send,onSubmitted:(_)=>send(),
        decoration:InputDecoration(
          hintText:'Message your team...',
          prefixIcon:const Icon(Icons.chat_bubble_outline_rounded,size:19,color:cyMuted),
          fillColor:cyCanvas,filled:true,contentPadding:const EdgeInsets.symmetric(
            horizontal:13,vertical:13),
          border:OutlineInputBorder(borderRadius:BorderRadius.circular(15),
            borderSide:BorderSide.none),
          enabledBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(15),
            borderSide:BorderSide.none)))),
      const SizedBox(width:8),
      IconButton.filled(key:const Key('send_chat'),onPressed:send,
        style:IconButton.styleFrom(backgroundColor:cyOrange,
          minimumSize:const Size(49,49)),
        icon:const Icon(Icons.send_rounded,color:Colors.white,size:19)),
    ]));
  Widget _notices(List<AttendanceReport> notices,WorkGroup g)=>ListView(
    padding:const EdgeInsets.fromLTRB(17,14,17,25),children:[
      const Text('OFFICIAL REPORTS',style:TextStyle(color:cyOrange,
        fontSize:10,letterSpacing:1.5,fontWeight:FontWeight.w900)),
      const SizedBox(height:8),
      const Text('Attendance notices.',style:TextStyle(
        color:cyNavy,fontSize:23,fontWeight:FontWeight.w900)),
      const SizedBox(height:6),
      const Text('Published by group supervisors and administrators.',
        style:TextStyle(color:cyMuted,fontSize:11,height:1.6)),
      if(widget.store.canPublishTeam(g,widget.teamId))Padding(padding:const EdgeInsets.only(top:15),
        child:SizedBox(width:double.infinity,child:FilledButton.icon(
          onPressed:()=>navigate(AttendanceEditor(store:widget.store,groupId:g.id,teamId:widget.teamId)),
          icon:const Icon(Icons.add_rounded),label:const Text('PUBLISH ATTENDANCE NOTICE')))),
      if(widget.store.canPublishTeam(g,widget.teamId)||widget.store.canReviewGroup(g.id))
        Padding(padding:const EdgeInsets.only(top:10),child:OutlinedButton.icon(
          key:const Key('team_download_attendance'),
          onPressed:()=>navigate(AttendanceDownloadPage(store:widget.store,groupId:g.id,
            teamId:widget.teamId,initialDay:notices.firstOrNull?.date)),
          icon:const Icon(Icons.download_outlined),label:const Text('Download report'))),
      const SizedBox(height:14),
      if(notices.isEmpty)const EmptyPanel(title:'No attendance reports',
        message:'An admin or supervisor can publish the first official notice.',
        icon:Icons.fact_check_outlined),
      for(final report in notices)Padding(padding:const EdgeInsets.only(bottom:11),
        child:_attendanceCard(report)),
    ]);
  Widget _attendanceCard(AttendanceReport n,{bool inChat=false}){
    final s=widget.store;
    return CyCard(color:const Color(0xFFFFF7F0),child:Column(
      crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[
          Container(padding:const EdgeInsets.all(9),decoration:BoxDecoration(
            color:cyOrange,borderRadius:BorderRadius.circular(11)),
            child:const Icon(Icons.campaign_rounded,color:Colors.white,size:20)),
          const SizedBox(width:10),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Text('OFFICIAL ATTENDANCE NOTICE',style:TextStyle(color:cyOrange,
              fontSize:10,letterSpacing:.6,fontWeight:FontWeight.w900)),
            const SizedBox(height:4),
            Text(n.date,style:const TextStyle(color:cyNavy,
              fontWeight:FontWeight.w900,fontSize:15)),
          ])),
          const Icon(Icons.push_pin_rounded,color:cyOrange,size:16),
        ]),
        const SizedBox(height:12),
        Row(children:[
          Expanded(child:_countBox(n.presentCount,'PRESENT',
            const Color(0xFF138457),const Color(0xFFE7F8EF))),
          const SizedBox(width:9),
          Expanded(child:_countBox(n.absentCount,'ABSENT',
            const Color(0xFFBE4242),const Color(0xFFFFECEB))),
        ]),
        const SizedBox(height:12),
        Container(padding:const EdgeInsets.symmetric(horizontal:12,vertical:10),
          decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(11)),
          child:Row(children:[
            const Icon(Icons.schedule_rounded,color:cyOrange,size:17),
            const SizedBox(width:7),
            Expanded(child:Text(n.daysLabel+' + '+
              hourLabel(n.totalOvertime)+'h overtime',style:const TextStyle(
              color:cyNavy,fontSize:11,fontWeight:FontWeight.w900))),
          ])),
        const SizedBox(height:12),
        if(n.permit!=null)Padding(padding:const EdgeInsets.only(bottom:9),
          child:StatusPill('WORK PERMIT '+n.permit!.code,icon:Icons.verified_outlined)),
        Text('Published by '+s.person(n.authorId).name,
          style:const TextStyle(color:cyMuted,fontSize:10)),
        const SizedBox(height:10),
        if(n.workplace.isNotEmpty)Text('Workplace · '+n.workplace),
        AttendanceApprovalSummary(store:s,reportId:n.id,compact:true),
        if(s.isAdmin&&widget.teamId!=null)Align(
          alignment:Alignment.centerRight,
          child:TextButton.icon(onPressed:()=>_deleteTeamActivity('attendance',n.id),
            icon:const Icon(Icons.delete_forever_rounded,color:Color(0xFFB23C32)),
            label:const Text('Delete attendance permanently',style:TextStyle(
              color:Color(0xFFB23C32),fontSize:10)))),
        if(s.canApproveAttendance(n))...[
          const SizedBox(height:10),
          SizedBox(width:double.infinity,child:FilledButton.icon(
            key:ValueKey('review_attendance_'+n.id),
            onPressed:()async{
              try{if(s is ProductionAppStore)await s.ensurePermit(n.id);}
              catch(e){if(context.mounted)toast(context,'Permit unavailable: $e');}
              if(context.mounted)navigate(AttendanceRecordDetail(store:s,report:n,effective:s.isCurrentAttendance(n)));
            },
            icon:const Icon(Icons.verified_outlined,size:18),label:const Text('Review attendance'))),
        ],
        const SizedBox(height:10),
        InkWell(onTap:()=>_showReport(n),child:const Row(
          mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
          Text('VIEW MEMBER-WISE ATTENDANCE',style:TextStyle(
            color:cyOrange,fontWeight:FontWeight.w900,fontSize:10)),
          Icon(Icons.arrow_forward_rounded,color:cyOrange,size:17),
        ])),
      ]));
  }
  Widget _countBox(int amount,String title,Color tint,Color bg)=>Container(
    padding:const EdgeInsets.all(11),decoration:BoxDecoration(
      color:bg,borderRadius:BorderRadius.circular(12)),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(amount.toString(),style:TextStyle(fontSize:23,color:tint,fontWeight:FontWeight.w900)),
      const SizedBox(height:3),
      Text(title,style:TextStyle(fontSize:10,color:tint,fontWeight:FontWeight.w900))
    ]));
  void _showReport(AttendanceReport n){
    showModalBottomSheet(context:context,isScrollControlled:true,showDragHandle:true,
      backgroundColor:cyCanvas,builder:(ctx)=>SafeArea(child:FractionallySizedBox(
        heightFactor:.78,child:ListView(padding:const EdgeInsets.fromLTRB(19,5,19,24),children:[
          const Text('OFFICIAL ATTENDANCE',style:TextStyle(color:cyOrange,fontSize:10,
            fontWeight:FontWeight.w900,letterSpacing:1.5)),
          const SizedBox(height:7),
          Text(n.date,style:const TextStyle(fontWeight:FontWeight.w900,fontSize:24,color:cyNavy)),
          if(n.permit!=null)Padding(padding:const EdgeInsets.only(top:8),
            child:StatusPill('WORK PERMIT '+n.permit!.code,icon:Icons.verified_outlined)),
          const SizedBox(height:11),
          InfoBanner(n.daysLabel+' + '+hourLabel(n.totalOvertime)+
            ' hours overtime across '+n.presentCount.toString()+' present members',
            icon:Icons.schedule_rounded,color:cyOrange),
          const SizedBox(height:12),
          AttendanceApprovalSummary(store:widget.store,reportId:n.id),
          const SizedBox(height:15),
          for(final entry in n.present.entries)Padding(padding:const EdgeInsets.only(bottom:9),
            child:CyCard(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Row(children:[
                PersonAvatar(widget.store.person(entry.key)),const SizedBox(width:11),
                Expanded(child:Text(widget.store.person(entry.key).name,
                  style:const TextStyle(color:cyNavy,fontSize:12,fontWeight:FontWeight.w900))),
                StatusPill(entry.value?'PRESENT':'ABSENT',
                  tint:entry.value?const Color(0xFF138457):const Color(0xFFB63D3D),
                  background:entry.value?const Color(0xFFE7F8EF):const Color(0xFFFFECEB)),
              ]),
              const Divider(height:20),
              Row(children:[
                const Icon(Icons.access_time_rounded,color:cyOrange,size:16),
                const SizedBox(width:7),
                Text(n.hoursFor(entry.key)>=8?'1 day':hourLabel(n.hoursFor(entry.key))+' hours worked',
                  style:const TextStyle(color:cyNavy,fontWeight:FontWeight.w900,fontSize:11)),
                const Spacer(),
                if(entry.value&&n.hoursFor(entry.key)>=8)
                  const StatusPill('1 DAY',background:Color(0xFFE7F8EF),
                    tint:Color(0xFF138457)),
                if(!entry.value)const StatusPill('0 HOURS'),
                if(entry.value&&n.hoursFor(entry.key)<8)
                  const StatusPill('PARTIAL DAY'),
              ]),
              if(n.overtimeFor(entry.key)>0)Padding(
                padding:const EdgeInsets.only(top:10),
                child:StatusPill('+'+hourLabel(n.overtimeFor(entry.key))+'h OVERTIME',
                  icon:Icons.bolt_rounded)),
            ]))),
        ]))));
  }
  Widget _issues(List<GroupComplaint> issues,WorkGroup g){
    final visible=issues.where((i)=>issueFilter=='All'||i.status==issueFilter).toList();
    return ListView(padding:const EdgeInsets.fromLTRB(17,14,17,25),children:[
      const Text('ENGINEERING CHANNEL',style:TextStyle(color:cyPurple,
        fontWeight:FontWeight.w900,fontSize:10,letterSpacing:1.5)),
      const SizedBox(height:7),
      const Text('Issues & complaints.',style:TextStyle(color:cyNavy,
        fontWeight:FontWeight.w900,fontSize:23)),
      const SizedBox(height:7),
      const Text('Problems raised by engineers stay visible until resolved.',
        style:TextStyle(color:cyMuted,fontSize:11,height:1.6)),
      if(widget.store.canComplainTeam(g,widget.teamId))Padding(padding:const EdgeInsets.only(top:15),
        child:SizedBox(width:double.infinity,child:FilledButton.icon(
          onPressed:()=>navigate(ComplaintEditor(store:widget.store,groupId:g.id,teamId:widget.teamId)),
          icon:const Icon(Icons.add_rounded),label:const Text('RAISE AN ENGINEERING COMPLAINT')))),
      const SizedBox(height:12),
      Row(children:[
        Expanded(child:_smallMetric(issues.where((i)=>i.status=='Open').length,'OPEN',cyPurple)),
        const SizedBox(width:7),
        Expanded(child:_smallMetric(issues.where((i)=>i.status=='Under Review').length,'REVIEW',
          const Color(0xFFBB7A10))),
        const SizedBox(width:7),
        Expanded(child:_smallMetric(issues.where((i)=>i.status=='Resolved').length,'DONE',
          const Color(0xFF158458))),
      ]),
      const SizedBox(height:10),
      SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
        for(final f in ['All','Open','Under Review','Resolved'])Padding(
          padding:const EdgeInsets.only(right:7),
          child:ChoiceChip(label:Text(f,style:const TextStyle(fontSize:10,fontWeight:FontWeight.w800)),
            selected:issueFilter==f,selectedColor:cyNavy,
            labelStyle:TextStyle(color:issueFilter==f?Colors.white:cyMuted),
            onSelected:(_)=>setState(()=>issueFilter=f))),
      ])),
      const SizedBox(height:13),
      if(visible.isEmpty)const EmptyPanel(title:'No issues here',
        message:'Engineer complaints will be highlighted in this board.',
        icon:Icons.verified_outlined),
      for(final c in visible)Padding(padding:const EdgeInsets.only(bottom:10),
        child:_complaintCard(c)),
    ]);
  }
  Widget _smallMetric(int n,String label,Color tint)=>CyCard(
    padding:const EdgeInsets.symmetric(horizontal:10,vertical:13),
    child:Column(children:[
      Text(n.toString(),style:TextStyle(color:tint,fontSize:21,fontWeight:FontWeight.w900)),
      Text(label,style:TextStyle(color:tint,fontSize:9,fontWeight:FontWeight.w900))
    ]));
  Widget _complaintCard(GroupComplaint c,{bool inChat=false}){
    final status=c.status;
    final pillColor=status=='Resolved'?const Color(0xFF178D62):
      status=='Under Review'?const Color(0xFFA36A11):cyPurple;
    return CyCard(color:const Color(0xFFF7F5FF),child:Column(
      crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[
        Container(padding:const EdgeInsets.all(9),decoration:BoxDecoration(color:cyPurple,
          borderRadius:BorderRadius.circular(11)),
          child:const Icon(Icons.report_problem_rounded,color:Colors.white,size:20)),
        const SizedBox(width:10),
        const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('ENGINEER COMPLAINT',style:TextStyle(color:cyPurple,
            fontWeight:FontWeight.w900,fontSize:10,letterSpacing:.7)),
          SizedBox(height:3),
          Text('FIELD ISSUE REPORT',style:TextStyle(color:cyMuted,
            fontSize:9,fontWeight:FontWeight.w800)),
        ])),
        StatusPill(status.toUpperCase(),tint:pillColor,
          background:pillColor.withValues(alpha:.11)),
      ]),
      const SizedBox(height:11),
      Text(c.text,maxLines:inChat?4:null,overflow:inChat?TextOverflow.ellipsis:null,
        style:const TextStyle(color:cyNavy,fontSize:12,height:1.55,fontWeight:FontWeight.w600)),
      const SizedBox(height:10),
      Row(children:[
        PersonAvatar(widget.store.person(c.authorId),size:25),
        const SizedBox(width:7),
        Expanded(child:Text(widget.store.person(c.authorId).name,
          style:const TextStyle(color:cyMuted,fontSize:10))),
        InkWell(onTap:()=>_showComplaint(c),child:const Row(children:[
          Text('DETAILS',style:TextStyle(color:cyPurple,
            fontSize:10,fontWeight:FontWeight.w900)),
          SizedBox(width:4),
          Icon(Icons.arrow_forward_rounded,color:cyPurple,size:16),
        ])),
        if(widget.store.isAdmin&&widget.teamId!=null)IconButton(
          tooltip:'Delete issue permanently',
          onPressed:()=>_deleteTeamActivity('issue',c.id),
          icon:const Icon(Icons.delete_forever_rounded,color:Color(0xFFB23C32),size:19)),
      ])
    ]));
  }
  void _showComplaint(GroupComplaint c){
    showModalBottomSheet(context:context,isScrollControlled:true,showDragHandle:true,
      backgroundColor:cyCanvas,builder:(ctx)=>WorkforceReactive(store:widget.store,builder:(ctx,_){
        final match=widget.store.complaints.where((x)=>x.id==c.id);
        if(match.isEmpty)return const SizedBox.shrink();
        final item=match.first,canReview=widget.store.canPublishTeam(widget.store.group(widget.groupId),widget.teamId);
        return SafeArea(child:Padding(padding:const EdgeInsets.fromLTRB(20,8,20,30),
          child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Text('ENGINEERING INCIDENT',style:TextStyle(
              color:cyPurple,fontWeight:FontWeight.w900,fontSize:10,letterSpacing:1.5)),
            const SizedBox(height:9),
            const Text('Complaint details',style:TextStyle(
              color:cyNavy,fontSize:22,fontWeight:FontWeight.w900)),
            const SizedBox(height:13),
            CyCard(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              StatusPill(item.status.toUpperCase(),tint:cyPurple,
                background:const Color(0xFFF0EDFF)),
              const SizedBox(height:14),
              Text(item.text,style:const TextStyle(fontSize:13,color:cyNavy,height:1.6)),
              const SizedBox(height:12),
              Text('By '+widget.store.person(item.authorId).name+' · '+item.createdAt.substring(0,10),
                style:const TextStyle(fontSize:11,color:cyMuted)),
            ])),
            if(canReview)...[
              const SizedBox(height:17),
              const Text('UPDATE ISSUE STATUS',style:TextStyle(
                color:cyNavy,fontSize:11,fontWeight:FontWeight.w900)),
              const SizedBox(height:10),
              Wrap(spacing:8,runSpacing:8,children:[
                for(final status in ['Open','Under Review','Resolved'])
                  ChoiceChip(label:Text(status),selected:item.status==status,
                    onSelected:(_)async{
                      try{
                        if(widget.store is ProductionAppStore){
                          await (widget.store as ProductionAppStore)
                            .setComplaintStatusRemote(widget.groupId,item.id,status,teamId:widget.teamId);
                        }else{widget.store.setComplaintStatus(widget.groupId,item.id,status,teamId:widget.teamId);}
                      }catch(e){if(ctx.mounted)toast(ctx,'Status not saved: $e');}
                    }),
              ]),
            ],
            const SizedBox(height:20),
            SizedBox(width:double.infinity,child:OutlinedButton(
              onPressed:()=>Navigator.pop(ctx),child:const Text('CLOSE DETAILS')))
          ])));
      }));
  }
  Widget _people(WorkGroup g){
    final s=widget.store;
    return ListView(padding:const EdgeInsets.fromLTRB(17,14,17,25),children:[
      const Text('ASSIGNED TO THIS GROUP',style:TextStyle(color:cyOrange,
        fontSize:10,letterSpacing:1.4,fontWeight:FontWeight.w900)),
      const SizedBox(height:8),
      const Text('Teams and people.',style:TextStyle(color:cyNavy,
        fontSize:23,fontWeight:FontWeight.w900)),
      const SizedBox(height:7),
      Text(s.roomMemberIds(g,widget.teamId).length.toString()+' assigned Team members can access this conversation.',
        style:const TextStyle(color:cyMuted,fontSize:11)),
      if(s.isAdmin)Padding(padding:const EdgeInsets.only(top:15),
        child:SizedBox(width:double.infinity,child:FilledButton.icon(
          onPressed:()=>navigate(AssignmentEditor(store:s,groupId:g.id)),
          icon:const Icon(Icons.groups_2_outlined),
          label:const Text('MANAGE ASSIGNED TEAMS')))),
      const SizedBox(height:13),
      if(s.isAdmin&&g.teamAssignments.isNotEmpty)...[
        SectionTitle('Linked teams',action:'${g.teamAssignments.length} TEAMS'),
        for(final link in g.teamAssignments)Padding(
          padding:const EdgeInsets.only(bottom:8),
          child:CyCard(child:Row(children:[
            const Icon(Icons.groups_rounded,color:cyOrange),
            const SizedBox(width:10),
            Expanded(child:Text(
              s.teams.where((t)=>t.id==link.teamId).map((t)=>t.name)
                .firstOrNull??'Team removed',
              style:const TextStyle(fontWeight:FontWeight.w900,color:cyNavy))),
            StatusPill(link.role.toUpperCase())
          ]))),
      ],
      const SizedBox(height:17),
      if(widget.store.roomMemberIds(g,widget.teamId).isEmpty)const EmptyPanel(title:'No members assigned',
        message:'Choose one or more existing teams to populate this group.'),
      for(final a in g.members.where((m)=>widget.store.roomMemberIds(g,widget.teamId).contains(m.personId)))Padding(padding:const EdgeInsets.only(bottom:8),
        child:CyCard(child:Row(children:[
          PersonAvatar(s.person(a.personId)),const SizedBox(width:11),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(s.person(a.personId).name,style:const TextStyle(
              color:cyNavy,fontWeight:FontWeight.w900,fontSize:12)),
            const SizedBox(height:4),
            Text('Assigned '+a.assignedOn,style:const TextStyle(
              color:cyMuted,fontSize:10))
          ])),
          StatusPill(s.roomRole(g,widget.teamId,a.personId).toUpperCase()),
        ]))),
      const SizedBox(height:11),
      const InfoBanner('An admin manages group assignments. Supervisors publish attendance; '
        'engineers submit complaints; all assigned users can chat.'),
    ]);
  }
  String _time(String iso)=>iso.length>=16?iso.substring(11,16):iso;
}

class AttendanceEditor extends StatefulWidget{
  const AttendanceEditor({super.key,required this.store,required this.groupId,this.teamId});
  final AppStore store;final String groupId;final String? teamId;
  @override State<AttendanceEditor> createState()=>_AttendanceEditorState();
}
class _AttendanceEditorState extends State<AttendanceEditor> with WidgetsBindingObserver {
  DateTime date=DateTime.now();
  final status=<String,bool>{};
  final hours=<String,double>{};
  final overtime=<String,double>{};
  final invalidOvertime=<String>{};
  final overtimeFields=<String,TextEditingController>{};
  void adjustOvertime(String id,double delta) {
    final amount=((overtime[id]??0)+delta).clamp(0.0,16.0).toDouble();
    setState((){
      invalidOvertime.remove(id);
      overtime[id]=amount;
      overtimeFields[id]?.text=hourLabel(amount);
    });
  }
  @override void dispose(){
    WidgetsBinding.instance.removeObserver(this);
    _gateTimer?.cancel();
    for(final field in overtimeFields.values){field.dispose();}
    super.dispose();
  }
  PermitScan? permitScan;
  String? workedUnderCompany,reviewEngineerId;
  String permitNumber='',workplace='';
  bool scanning=false;
  bool get permitReady=>!scanning&&(permitScan!=null||permitNumber.length==5);
  AttendanceRoutingOptions? routing;
  String? routingError;
  bool publishing=false;
  bool checkingDay=false;
  AttendanceGate gate=const AttendanceGate('checking');
  Timer? _gateTimer;
  int dayCheck=0;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !publishing && !checkingDay) {
      unawaited(checkDay(date));
    } else if (state != AppLifecycleState.resumed) {
      _gateTimer?.cancel();
    }
  }

  Future<void> checkDay(DateTime next, {bool requestApproval = false}) async {
    if (publishing) return;
    _gateTimer?.cancel();
    final request=++dayCheck;
    setState(() {
      if (dayKey(next) != dayKey(date)) gate=const AttendanceGate('checking');
      date=next;
      checkingDay=true;
    });
    AttendanceGate result;
    try {
      result=await widget.store.attendanceGate(widget.groupId,widget.teamId,next,
          requestApproval:requestApproval);
    } catch (_) {
      result=const AttendanceGate('unavailable');
    }
    if (!mounted || request != dayCheck) return;
    setState(() { gate=result; checkingDay=false; });
    // The server sets the cutoff. The phone never grants access from its clock.
    final seconds = result.status == 'pending' ? 15 : result.recheckAfterSeconds;
    if (seconds != null && seconds > 0) {
      _gateTimer=Timer(Duration(seconds:seconds), () {
        if (mounted && !publishing && request == dayCheck) unawaited(checkDay(next));
      });
    }
  }

  Future<void> chooseDay()async{
    if(publishing)return;
    final chosen=await showDatePicker(context:context,initialDate:date,
      firstDate:DateTime(2020),lastDate:DateTime(2100));
    if(mounted&&chosen!=null&&!publishing)await checkDay(chosen);
  }

  @override void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.store is ProductionAppStore) {
      final local = DateTime.now().toUtc().add(const Duration(hours: 6));
      date = DateTime(local.year, local.month, local.day);
    }
    loadRouting();
    checkDay(date);
  }
  Future<void> loadRouting()async{
    setState(()=>routingError=null);
    try{
      final options=await widget.store.attendanceRouting(widget.groupId,widget.teamId);
      if(!mounted)return;
      final group=widget.store.group(widget.groupId);
      final eligible=widget.store.attendanceWorkerIds(group,widget.teamId).toSet();
      final ids=options.workerIds?.where(eligible.contains)??eligible;
      for(final field in overtimeFields.values){field.dispose();}
      invalidOvertime.clear();
      overtimeFields.clear();
      status.clear();
      hours.clear();
      overtime.clear();
      final permanent=options.permanentWorkerIds.toSet();
      setState((){
        routing=options;
        for(final id in ids){
          status[id]=permanent.contains(id);
          hours[id]=status[id]==true?8.0:0.0;
          overtime[id]=0;
          overtimeFields[id]=TextEditingController();
        }
      });
    }catch(e){if(mounted)setState(()=>routingError=e.toString());}
  }
  void setAttendance(String id,bool present){
    status[id]=present;
    hours[id]=present==true?8.0:0.0;
    overtime[id]=0;
    overtimeFields[id]?.clear();
    invalidOvertime.remove(id);
  }
  Future<void> publish()async{
    final scan=permitScan;
    final production=widget.store is ProductionAppStore;
    if(checkingDay||!gate.canPublish||invalidOvertime.isNotEmpty||!permitReady||publishing||status.isEmpty)return;
    final selectedDate=date;
    final selectedStatus=Map<String,bool>.of(status);
    final selectedHours=Map<String,double>.of(hours);
    final selectedOvertime=Map<String,double>.of(overtime);
    setState(()=>publishing=true);
    PermitEvidence? evidence;
    bool saved=false;
    try {
      evidence=scan!=null ? await scan.persist() : PermitEvidence(
        code:permitNumber,imagePath:'',scannedAt:DateTime.now().toUtc().toIso8601String());
      await widget.store.postAttendance(widget.groupId,selectedDate,selectedStatus,
        hours:selectedHours,overtimeHours:selectedOvertime,permit:evidence,teamId:widget.teamId,workplace:widget.store.isAdmin?workplace:null,workedUnderCompany:workedUnderCompany,reviewEngineerId:reviewEngineerId);
      saved=true;
      if(mounted)Navigator.pop(context);
    }catch(e){
      if(!saved&&evidence!=null&&evidence.imagePath.isNotEmpty){
        try{await File(evidence.imagePath).delete();}catch(_){}
      }
      if(mounted){
        if(e is AttendanceAlreadyPublished){
          _gateTimer?.cancel();
          setState(()=>gate=const AttendanceGate('published'));
        }else if(e is AttendanceLocked){
          _gateTimer?.cancel();
          setState(()=>gate=const AttendanceGate('locked'));
        }else{
          toast(context,'Unable to publish: '+e.toString());
        }
      }
    }finally{
      if(saved&&production&&evidence!=null&&evidence.imagePath.isNotEmpty){
        try{await File(evidence.imagePath).delete();}catch(_){}
      }
      if(mounted)setState(()=>publishing=false);
    }
  }
  String shiftDisplay(String id){
    if(status[id]==false)return 'Absent · 0 hours';
    return (overtime[id]??0)>0?'1 day + '+hourLabel(overtime[id]!)+'h overtime':'1 day';
  }
  Widget _lateAction() {
    final pending=gate.status=='pending';
    final ask=gate.status=='locked' || gate.status=='declined';
    final (message, action) = switch (gate.status) {
      'pending' => ('Waiting for admin approval. We’ll check automatically.', 'Check status'),
      'declined' => ('Admin declined this request. Check the team and work date.', 'Request again'),
      'locked' => ('Publishing is locked from 10:30 PM Bangladesh time and for past dates.', 'Request approval'),
      _ => ('Could not check this work date. Check your connection and try again.', 'Retry'),
    };
    return Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Semantics(liveRegion:true,child:InfoBanner(
        '${dayKey(date)} · $message', key:ValueKey('late_${gate.status}'),
        color:const Color(0xFF86500C),icon:pending?Icons.schedule_rounded:Icons.lock_outline_rounded)),
      const SizedBox(height:8),
      FilledButton.icon(key:const Key('late_attendance_action'),
        onPressed:checkingDay||publishing?null:()=>checkDay(date,requestApproval:ask),
        icon:Icon(ask?Icons.notifications_active_outlined:Icons.refresh_rounded),
        label:Text(checkingDay?'Please wait…':action)),
    ]);
  }
  @override Widget build(BuildContext context){
    final g=widget.store.group(widget.groupId);
    if(!widget.store.canPublishTeam(g,widget.teamId))return const Scaffold(body:Center(child:Text('Only this Team supervisor or Admin may publish attendance')));
    if(routing==null)return Scaffold(body:SafeArea(child:Column(children:[
      const AppPageHeader(title:'Publish attendance',subtitle:'OFFICIAL TEAM ATTENDANCE'),
      Expanded(child:Center(child:routingError==null?const CircularProgressIndicator():Column(mainAxisSize:MainAxisSize.min,children:[
        Text('Unable to load attendance options: '+routingError!),TextButton(onPressed:loadRouting,child:const Text('Retry'))
      ]))),
    ])));
    final options=routing!;
    final present=status.values.where((v)=>v==true).length,absent=status.values.where((v)=>v==false).length;
    final store=widget.store;
    final teamName=store.teams.where((team)=>team.id==widget.teamId).firstOrNull?.name;
    return Scaffold(body:SafeArea(child:Column(children:[
      const AppPageHeader(title:'Publish attendance',subtitle:'OFFICIAL TEAM ATTENDANCE'),
      Expanded(child:ListView(padding:const EdgeInsets.fromLTRB(19,4,19,24),children:[
        CyCard(color:cyNavy,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const StatusPill('OFFICIAL TEAM ATTENDANCE'),
          const SizedBox(height:13),
          const Text('Who attended today?',style:TextStyle(
            fontWeight:FontWeight.w900,fontSize:22,color:Colors.white)),
          const SizedBox(height:5),
          Text([g.name, ?teamName].join(' · '),style:const TextStyle(color:Color(0xFFBDCEDB),fontSize:12)),
          const SizedBox(height:15),
          OutlinedButton.icon(key:const Key('attendance_date'),onPressed:publishing||checkingDay?null:chooseDay,
            style:OutlinedButton.styleFrom(foregroundColor:Colors.white,
            side:const BorderSide(color:Colors.white38)),
            icon:const Icon(Icons.calendar_month_rounded),
            label:Text(dayKey(date)+'  ·  CHANGE DATE')),
        ])),
        const SizedBox(height:13),
        if(gate.status=='approved')
          const InfoBanner('Admin approved this work date. You can publish once.',
            key:Key('late_approved'),icon:Icons.check_circle_outline,color:Color(0xFF09664F))
        else if (!store.isAdmin && gate.status=='open')
          const InfoBanner('One report per team each day. Admin approval is required from 10:30 PM Bangladesh time.'),
        const SectionTitle('Worked under'),
        if(widget.store.isAdmin)TextFormField(key:const Key('workplace'),enabled:!publishing,maxLength:250,
          decoration:const InputDecoration(labelText:'Site, building or work area (optional)'),
          onChanged:(v)=>workplace=v),
        const SizedBox(height:10),
        DropdownButtonFormField<String>(key:const Key('worked_under_company'),isExpanded:true,
          initialValue:workedUnderCompany??'',decoration:const InputDecoration(labelText:'Company (optional)'),
          items:[const DropdownMenuItem(value:'',child:Text('Cytech (default)')),
            for(final c in options.companies)DropdownMenuItem(value:c,child:Text(c,overflow:TextOverflow.ellipsis))],
          onChanged:publishing?null:(v)=>setState(()=>workedUnderCompany=v==''?null:v)),
        const SizedBox(height:14),
        DropdownButtonFormField<String>(key:const Key('review_engineer'),isExpanded:true,
          initialValue:reviewEngineerId??'',decoration:const InputDecoration(labelText:'Engineer (optional)'),
          items:[const DropdownMenuItem(value:'',child:Text('No engineer')),
            for(final e in options.engineers.entries)DropdownMenuItem(value:e.key,child:Text(e.value,overflow:TextOverflow.ellipsis))],
          onChanged:publishing?null:(v)=>setState(()=>reviewEngineerId=v==''?null:v)),
        const SizedBox(height:10),
        InfoBanner(reviewEngineerId==null?'Publish under Cytech without engineer review.':
          'Send to ${options.engineers[reviewEngineerId]} for approval.'),
        const SectionTitle('Work permit'),
        WorkPermitField(key:const Key('work_permit_field'),locked:publishing,
          scanPhoto:store is ProductionAppStore?
            (path)=>store.scanAttendancePermit(widget.groupId,widget.teamId,path):null,
          onTyped:(number)=>setState(()=>permitNumber=number),
          onBusy:(busy)=>setState(()=>scanning=busy),
          onChanged:(scan)=>setState(()=>permitScan=scan)),
        const SizedBox(height:13),
        Row(children:[
          Expanded(child:CyCard(child:Column(children:[
            Text(present.toString(),style:const TextStyle(color:Color(0xFF138857),
              fontWeight:FontWeight.w900,fontSize:23)),
            const Text('PRESENT',style:TextStyle(color:Color(0xFF138857),
              fontSize:10,fontWeight:FontWeight.w900))
          ]))),
          const SizedBox(width:9),
          Expanded(child:CyCard(child:Column(children:[
            Text(absent.toString(),style:const TextStyle(color:Color(0xFFC34242),
              fontWeight:FontWeight.w900,fontSize:23)),
            const Text('ABSENT',style:TextStyle(color:Color(0xFFC34242),
              fontSize:10,fontWeight:FontWeight.w900))
          ]))),
        ]),
        const SectionTitle('Member attendance'),
        if(status.isEmpty)const EmptyPanel(title:'No workers assigned',
          message:'Ask Admin to assign a worker or supervisor. Engineers only review attendance.')
        else const InfoBanner('Check workers who are present. Unchecked workers are absent. Permanent workers start checked.'),
        const SizedBox(height:10),
        for(final id in status.keys)Padding(padding:const EdgeInsets.only(bottom:9),
          child:CyCard(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Material(type:MaterialType.transparency,child:CheckboxListTile(
              key:ValueKey('attendance_$id'),controlAffinity:ListTileControlAffinity.leading,
              value:status[id]!,activeColor:const Color(0xFF176A5C),contentPadding:EdgeInsets.zero,
              onChanged:publishing?null:(value)=>setState(()=>setAttendance(id,value==true)),
              title:Text(widget.store.person(id).name,style:const TextStyle(
                color:cyNavy,fontWeight:FontWeight.w900,fontSize:14)),
              subtitle:Text(widget.store.roomRole(g,widget.teamId,id).toUpperCase()+
                (options.permanentWorkerIds.contains(id)?' · Permanent':''),
                style:const TextStyle(color:cyMuted,fontSize:11,fontWeight:FontWeight.w700)),
              secondary:Text(status[id]!?'Present':'Absent',style:TextStyle(
                fontSize:12,fontWeight:FontWeight.w800,
                color:status[id]!?const Color(0xFF176A5C):cyMuted)),
            )),
            if(status[id]!)...[
              const Divider(height:21),
              Row(children:[
                const Icon(Icons.more_time_rounded,color:cyOrange,size:17),
                const SizedBox(width:7),
                const Expanded(child:Text('OVERTIME HOURS',style:TextStyle(
                  color:cyMuted,fontSize:10,fontWeight:FontWeight.w900))),
                IconButton(key:Key('overtime_minus_'+id),
                  onPressed:publishing?null:()=>adjustOvertime(id,-0.5),
                  visualDensity:VisualDensity.compact,
                  icon:const Icon(Icons.remove_circle_outline_rounded,color:cyOrange)),
                SizedBox(width:62,child:TextField(
                  key:Key('overtime_value_'+id),controller:overtimeFields[id],
                  enabled:!publishing,textAlign:TextAlign.center,
                  keyboardType:const TextInputType.numberWithOptions(decimal:true),
                  decoration:const InputDecoration(hintText:'0',isDense:true,contentPadding:EdgeInsets.symmetric(vertical:10)),
                  onChanged:(v)=>setState((){
                    final h=v.trim().isEmpty?0.0:double.tryParse(v.trim());
                    if(h==null||!h.isFinite||h<0||h>16||h*2%1!=0){
                      invalidOvertime.add(id);
                    }else{
                      invalidOvertime.remove(id);
                      overtime[id]=h;
                    }
                  }))),
                IconButton(key:Key('overtime_plus_'+id),
                  onPressed:publishing?null:()=>adjustOvertime(id,0.5),
                  visualDensity:VisualDensity.compact,
                  icon:const Icon(Icons.add_circle_rounded,color:cyOrange)),
              ]),
              Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:7),
                decoration:BoxDecoration(color:cyOrangeSoft,borderRadius:BorderRadius.circular(9)),
                child:Row(children:[
                  const Icon(Icons.verified_rounded,color:cyOrange,size:14),
                  const SizedBox(width:6),
                  Expanded(child:Text(invalidOvertime.contains(id)?'Use 0–16 hours in half-hour steps.':shiftDisplay(id),style:const TextStyle(
                    color:cyOrange,fontSize:10,fontWeight:FontWeight.w900))),
                ])),
            ],
          ]))),
        const SizedBox(height:12),
        const InfoBanner('Present counts as one day. Add overtime in half-hour steps.',color:cyOrange),
      ])),
      Container(color:Colors.white,padding:const EdgeInsets.fromLTRB(19,12,19,16),
        child:gate.published?Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Semantics(liveRegion:true,child:InfoBanner(AttendanceAlreadyPublished(date).toString(),
            key:const Key('attendance_duplicate'),icon:Icons.error_outline,color:const Color(0xFFAD2626))),
          const SizedBox(height:8),
          FilledButton.icon(key:const Key('attendance_choose_another_day'),
            onPressed:publishing?null:chooseDay,icon:const Icon(Icons.calendar_month_outlined),
            label:const Text('Change work date')),
        ]):!gate.canPublish && gate.status!='checking' ? _lateAction() :
          SizedBox(width:double.infinity,child:FilledButton.icon(
          key:const Key('publish_attendance'),
          onPressed:checkingDay||invalidOvertime.isNotEmpty||status.isEmpty||!permitReady||publishing?null:publish,
          icon:const Icon(Icons.campaign_rounded),
          label:Text(publishing?'SAVING ATTENDANCE…':checkingDay?'Checking work date…':scanning?'Reading permit…':
            invalidOvertime.isNotEmpty?'Check overtime':!permitReady?'Enter 5 permit digits':
            reviewEngineerId==null?'Publish under Cytech':'Send for approval')))),
    ])));
  }
}

class ComplaintEditor extends StatefulWidget{
  const ComplaintEditor({super.key,required this.store,required this.groupId,this.teamId});
  final AppStore store;final String groupId;final String? teamId;
  @override State<ComplaintEditor> createState()=>_ComplaintEditorState();
}
class _ComplaintEditorState extends State<ComplaintEditor>{
  final description=TextEditingController();
  @override void dispose(){description.dispose();super.dispose();}
  @override Widget build(BuildContext context){
    final g=widget.store.group(widget.groupId);
    if(!widget.store.canComplainTeam(g,widget.teamId))return const Scaffold(body:Center(child:Text('Only this Team engineers can submit complaints')));
    return Scaffold(body:SafeArea(child:Column(children:[
      const AppPageHeader(title:'Raise a complaint',subtitle:'ENGINEERING ISSUE REPORT'),
      Expanded(child:ListView(padding:const EdgeInsets.fromLTRB(19,5,19,25),children:[
        Container(padding:const EdgeInsets.all(19),decoration:BoxDecoration(
          color:cyNavy,borderRadius:BorderRadius.circular(20)),
          child:const Row(children:[
            CircleAvatar(radius:26,backgroundColor:Color(0xFF2A3E58),
              child:Icon(Icons.report_problem_rounded,color:cyOrange,size:27)),
            SizedBox(width:14),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text('SPEAK UP. STAY SAFE.',style:TextStyle(color:cyOrange,
                letterSpacing:1.1,fontSize:10,fontWeight:FontWeight.w900)),
              SizedBox(height:7),
              Text('Report a site or engineering concern to your entire group.',
                style:TextStyle(color:Colors.white,fontSize:12,height:1.6))
            ]))
          ])),
        const FormLabel('Complaint description'),
        TextField(key:const Key('complaint_description'),controller:description,
          textCapitalization:TextCapitalization.sentences,minLines:7,maxLines:11,
          decoration:const InputDecoration(
            hintText:'Explain what happened, where, and what should be addressed...')),
        const SizedBox(height:15),
        const InfoBanner('Your complaint appears as a highlighted card in group chat and the '
          'Issues board. Admins and supervisors can mark it Under Review or Resolved.',
          icon:Icons.info_outline_rounded,color:cyPurple),
      ])),
      Container(color:Colors.white,padding:const EdgeInsets.fromLTRB(19,12,19,16),
        child:SizedBox(width:double.infinity,child:FilledButton.icon(
          key:const Key('submit_complaint'),onPressed:()async{
            if(description.text.trim().isEmpty){toast(context,'Enter your complaint before submitting');return;}
            try{
              if(widget.store is ProductionAppStore){
                await (widget.store as ProductionAppStore)
                  .sendComplaintRemote(widget.groupId,description.text,teamId:widget.teamId);
              }else{widget.store.sendComplaint(widget.groupId,description.text,teamId:widget.teamId);}
              if(context.mounted)Navigator.pop(context);
            }catch(e){if(context.mounted)toast(context,'Complaint not saved: $e');}
          },
          icon:const Icon(Icons.send_rounded),label:const Text('SUBMIT COMPLAINT')))),
    ])));
  }
}

