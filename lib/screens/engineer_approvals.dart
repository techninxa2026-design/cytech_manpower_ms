import 'package:flutter/material.dart';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import '../core/workforce_reactive.dart';
import '../core/app_store.dart';
import '../core/production_app_store.dart';
import '../core/cytech_theme.dart';
import '../core/payroll.dart';
import 'attendance_records.dart';
import '../core/attendance_selection.dart';
import 'attendance_download.dart';
import 'attendance_approval_widgets.dart';

class EngineerApprovalsCenter extends StatefulWidget{
  const EngineerApprovalsCenter({super.key,required this.store});
  final AppStore store;
  @override State<EngineerApprovalsCenter> createState()=>_EngineerApprovalsCenterState();
}
class _EngineerApprovalsCenterState extends State<EngineerApprovalsCenter>{
  bool completed=false,showIssues=false,showPo=false;
  String search='';
  @override Widget build(BuildContext context)=>WorkforceReactive(store:widget.store,builder:(context,_){
    final s=widget.store;
    if(!s.hasEngineerRole)return const Center(child:Text('Assigned engineers only'));
    final pending=s.engineerPendingAttendance,approved=s.engineerApprovedAttendance;
    final issues=s.engineerIssues;
    final po=s.workEvents.where((e)=>s.canReviewGroup(e.groupId)&&e.canViewDetails).toList()..sort((a,b)=>b.startDate.compareTo(a.startDate));
    final q=search.trim().toLowerCase();
    final visible=(completed?approved:pending)
      .where((a)=>AttendanceSelection.matches(s,a,query:search)).toList();
    return ListView(key:const Key('engineer_approval_list'),padding:const EdgeInsets.fromLTRB(17,6,17,110),children:[
      CyCard(color:cyNavy,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Row(children:[
          Icon(Icons.verified_user_rounded,color:cyOrange,size:20),SizedBox(width:8),
          Expanded(child:Text('ENGINEERING / GROUP REPORTS',style:TextStyle(
            color:cyOrange,fontSize:10,fontWeight:FontWeight.w900,letterSpacing:1))),
        ]),
        const SizedBox(height:13),
        Text(pending.isEmpty?'You are all caught up.':pending.length.toString()+
          (pending.length==1?' attendance notice needs':' attendance notices need')+' your approval.',
          style:const TextStyle(color:Colors.white,fontSize:24,fontWeight:FontWeight.w900,height:1.2)),
        const SizedBox(height:8),
        const Text('Review structured attendance and issue reports from your assigned engineering groups.',
          style:TextStyle(color:Color(0xFFBDD0DF),fontSize:12,height:1.6)),
        const SizedBox(height:17),
        Row(children:[
          Expanded(child:_metric(pending.length,'PENDING',cyOrange)),
          const SizedBox(width:8),
          Expanded(child:_metric(approved.length,'APPROVED',const Color(0xFF82D6AE))),
        ]),
      ])),
      const SizedBox(height:14),
      Wrap(spacing:8,children:[
        ChoiceChip(key:const Key('approval_pending_tab'),label:Text('Pending ('+pending.length.toString()+')'),
          selected:!completed&&!showIssues&&!showPo,onSelected:(_)=>setState((){completed=false;showIssues=false;showPo=false;})),
        ChoiceChip(key:const Key('approval_completed_tab'),label:Text('Approved ('+approved.length.toString()+')'),
          selected:completed&&!showIssues&&!showPo,onSelected:(_)=>setState((){completed=true;showIssues=false;showPo=false;})),
        ChoiceChip(key:const Key('engineer_issues_tab'),label:Text('Issues ('+issues.length.toString()+')'),
          selected:showIssues,onSelected:(_)=>setState((){showIssues=true;showPo=false;})),
        ChoiceChip(key:const Key("engineer_po_tab"),label:Text("Work Events / PO ("+po.length.toString()+")"),selected:showPo,onSelected:(_)=>setState((){showPo=true;showIssues=false;})),
      ]),
      const SizedBox(height:12),
      TextField(key:const Key('approval_search'),onChanged:(v)=>setState(()=>search=v),
        decoration:const InputDecoration(prefixIcon:Icon(Icons.search_rounded),
          hintText:'Search group, team, date, permit, worker or issue')),
      if(showPo)...[
        const SectionTitle('Work Events / PO'),
        if(po.isEmpty)const EmptyPanel(title:'No work events',message:'Work Events from assigned groups appear here.'),
        for(final event in po.where((e)=>[e.title,e.teamName,s.group(e.groupId).name,e.startDate].any((v)=>v.toLowerCase().contains(q))))
          Padding(padding:const EdgeInsets.only(bottom:11),child:CyCard(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(event.title,style:const TextStyle(color:cyNavy,fontWeight:FontWeight.w900,fontSize:16)),
            Text(s.group(event.groupId).name+' · '+event.teamName),
            Text('Starts: '+event.startDate),
            if(event.endDate!=null)Text('Planned end: '+event.endDate!),
            StatusPill(event.completed?'COMPLETED':'ACTIVE / UPCOMING'),
            if(event.endedAt!=null)Text('Completed: '+event.endedAt!.split('T').first),
            if(event.requiredWorkerCount!=null)Text('PO manpower: ${event.completedWorkerCount} / ${event.requiredWorkerCount}'),
            Text('Assigned workers: '+event.memberIds.map((id)=>event.memberNames[id]??s.person(id).name).join(', ')),
            if(event.hasDocument&&s is ProductionAppStore)TextButton.icon(
              icon:const Icon(Icons.download),label:Text(event.documentName??'PO document'),
              onPressed:()async{
                try{
                  final bytes=await s.downloadWorkEventDocumentRemote(event.groupId,event.teamId,event.id);
                  await FilePicker.platform.saveFile(fileName:event.documentName??'PO.pdf',bytes:Uint8List.fromList(bytes));
                }catch(e){if(context.mounted)toast(context,'Download failed: $e');}
              }),
          ]))),
      ]else if(showIssues)...[
        const SectionTitle('Issue / incident reports'),
        if(issues.isEmpty)const EmptyPanel(title:'No issue reports',message:'Assigned group incident reports will appear here.'),
        for(final issue in issues.where((i)=>[s.group(i.groupId).name,i.teamName,i.authorName,i.text,i.status,i.createdAt]
            .any((v)=>v.toLowerCase().contains(q))))Padding(padding:const EdgeInsets.only(bottom:11),child:CyCard(
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(s.group(issue.groupId).name+(issue.teamName.isNotEmpty?' · '+issue.teamName:''),style:const TextStyle(color:cyNavy,fontWeight:FontWeight.w900)),
            const SizedBox(height:6),
            Text((issue.authorName.isNotEmpty?issue.authorName:s.person(issue.authorId).name)+' · '+issue.createdAt.replaceFirst('T',' ').split('.').first,style:const TextStyle(color:cyMuted,fontSize:11)),
            const SizedBox(height:8),StatusPill(issue.status),
            const SizedBox(height:8),Text(issue.text),
          ]))),
      ]else...[
      OutlinedButton.icon(key:const Key('approval_download'),
        icon:const Icon(Icons.download_outlined),
        label:Text(completed?'Download approved reports':'Download pending reports'),
        onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>AttendanceDownloadPage(
          store:s,initialDay:visible.firstOrNull?.date,query:search,engineerApproved:completed)))),
      SectionTitle(completed?'Approval history':'Awaiting your approval',action:visible.length.toString()+' RECORDS'),
      if(visible.isEmpty)EmptyPanel(title:search.isNotEmpty?'No matching notices':
        completed?'No approvals yet':'No pending approvals',
        message:search.isNotEmpty?'Try a different search.':completed?
          'Your approved attendance notices will be saved here.':
          'New attendance from your assigned groups will appear here.',
        icon:Icons.verified_outlined),
      for(final a in visible)Padding(padding:const EdgeInsets.only(bottom:11),child:CyCard(
        onTap:()=>_open(context,a),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[
            const Icon(Icons.fact_check_outlined,color:cyOrange,size:30),
            const SizedBox(width:10),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(attendanceGroupName(s,a),style:const TextStyle(color:cyNavy,fontSize:14,fontWeight:FontWeight.w900)),
              const SizedBox(height:4),
              if(a.workplace.isNotEmpty)Text(a.workplace),
              if(a.workedUnderCompany.isNotEmpty)Text(a.workedUnderCompany+" · "+a.reviewEngineerName,style:const TextStyle(color:cyMuted,fontSize:11)),
              Text(a.date+' · '+(a.publisherName.isNotEmpty?a.publisherName:s.person(a.authorId).name),style:const TextStyle(color:cyMuted,fontSize:11)),
            ])),
            const Icon(Icons.chevron_right_rounded,color:cyMuted),
          ]),
          const Divider(height:22),
          Wrap(spacing:6,runSpacing:6,children:[
            StatusPill(a.permit==null?'LEGACY · NO PERMIT':'PTW '+a.permit!.code),
            StatusPill(a.presentCount.toString()+' present',tint:const Color(0xFF138457),background:const Color(0xFFE7F8EF)),
            StatusPill(a.absentCount.toString()+' absent',tint:const Color(0xFFB63D3D),background:const Color(0xFFFFECEB)),
            StatusPill(a.daysLabel+' + '+hourLabel(a.totalOvertime)+'h OT'),
          ]),
          const SizedBox(height:11),
          AttendanceApprovalSummary(store:s,reportId:a.id,compact:true),
          const SizedBox(height:10),
          SizedBox(width:double.infinity,child:OutlinedButton.icon(
            key:ValueKey('engineer_review_'+a.id),
            onPressed:()=>_open(context,a),icon:Icon(completed?Icons.visibility_outlined:Icons.fact_check_rounded,size:17),
            label:Text(completed?'View approval':'Review attendance'))),
        ]))),
      ],
      if(s is ProductionAppStore)
        const InfoBanner('Approvals are individual and saved to the Cytech server. '
          'A corrected attendance notice starts a fresh review.',color:cyNavy)
      else
        const InfoBanner('Approvals are individual. A corrected notice starts a new review. '
          'Approvals stay on this device until a backend is connected.'),
    ]);
  });
  Widget _metric(int n,String label,Color tint)=>Container(padding:const EdgeInsets.all(12),
    decoration:BoxDecoration(color:Colors.white.withValues(alpha:.08),borderRadius:BorderRadius.circular(13)),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(n.toString(),style:TextStyle(color:tint,fontSize:25,fontWeight:FontWeight.w900)),
      Text(label,style:const TextStyle(color:Colors.white70,fontSize:10,fontWeight:FontWeight.w800)),
    ]));
  Future<void> _open(BuildContext context,AttendanceReport a)async{
    try{
      if(widget.store is ProductionAppStore){
        await (widget.store as ProductionAppStore).ensurePermit(a.id);
      }
    }catch(e){if(context.mounted)toast(context,'Permit download unavailable: $e');}
    if(context.mounted)Navigator.push(context,MaterialPageRoute(
      builder:(_)=>AttendanceRecordDetail(store:widget.store,report:a,
        effective:widget.store.isCurrentAttendance(a))));
  }
}

