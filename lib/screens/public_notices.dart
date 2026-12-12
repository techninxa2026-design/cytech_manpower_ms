import 'package:flutter/material.dart';
import '../core/app_store.dart';
import '../core/production_app_store.dart';
import '../core/cytech_theme.dart';
import 'permanent_work.dart';

class WorkNoticeCenter extends StatefulWidget{
  const WorkNoticeCenter({super.key,required this.store});
  final AppStore store;
  @override State<WorkNoticeCenter> createState()=>_WorkNoticeCenterState();
}
class _WorkNoticeCenterState extends State<WorkNoticeCenter>{
  bool assignmentsOnly=false;
  @override Widget build(BuildContext context){
    final store=widget.store;
    final items=store.visibleWorkNotices.where((n)=>!assignmentsOnly||n.memberIds.contains(store.currentUserId)).toList();
    return ListView(padding:const EdgeInsets.fromLTRB(18,6,18,115),children:[
      Container(padding:const EdgeInsets.all(19),decoration:BoxDecoration(
        color:cyNavy,borderRadius:BorderRadius.circular(21)),child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[
            Container(padding:const EdgeInsets.all(10),decoration:BoxDecoration(
              color:cyOrange.withValues(alpha:.19),borderRadius:BorderRadius.circular(13)),
              child:const Icon(Icons.campaign_rounded,color:cyOrange,size:23)),
            const Spacer(),
            const StatusPill('WORK ASSIGNMENTS',background:Color(0xFF20445C),tint:Colors.white),
          ]),
          const SizedBox(height:16),
          const Text('Know where.\nKnow when.',style:TextStyle(color:Colors.white,
            fontSize:25,height:1.1,fontWeight:FontWeight.w900)),
          const SizedBox(height:8),
          const Text('Official company reporting details for your workforce.',
            style:TextStyle(color:Color(0xFFBED0DF),fontSize:12,height:1.6)),
        ])),
      const SizedBox(height:13),
      if(store.canPublishWorkNotice)SizedBox(width:double.infinity,
        child:FilledButton.icon(key:const Key('create_public_notice'),
          onPressed:()=>Navigator.push(context,MaterialPageRoute(
            builder:(_)=>WorkNoticeEditor(store:store))),
          icon:const Icon(Icons.add_rounded),
          label:const Text('PUBLISH PUBLIC WORK NOTICE'))),
      if(store.canPublishWorkNotice)Padding(
        padding:const EdgeInsets.only(top:9,bottom:8),
        child:OutlinedButton.icon(key:const Key('manage_permanent_workers'),
          onPressed:()=>Navigator.push(context,MaterialPageRoute(
            builder:(_)=>PermanentWorkCenter(store:store))),
          icon:const Icon(Icons.verified_user_outlined),
          label:const Text('PERMANENT WORKERS & ENGINEER APPROVALS'))),
      SectionTitle('Published notices',action:items.length.toString()+' NOTICES'),
      Row(children:[
        Expanded(child:ChoiceChip(label:const Text('Relevant notices'),
          selected:!assignmentsOnly,onSelected:(_)=>setState(()=>assignmentsOnly=false))),
        const SizedBox(width:8),
        Expanded(child:ChoiceChip(label:const Text('My assignments'),
          selected:assignmentsOnly,onSelected:(_)=>setState(()=>assignmentsOnly=true))),
      ]),
      const SizedBox(height:12),
      if(items.isEmpty)const EmptyPanel(title:'No work notices yet',
        message:'Upcoming company, location and reporting details will be shown here.',
        icon:Icons.campaign_outlined),
      for(final n in items)Padding(padding:const EdgeInsets.only(bottom:11),
        child:CyCard(onTap:()=>_details(context,n),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[
            Container(padding:const EdgeInsets.all(9),decoration:BoxDecoration(
              color:cyOrangeSoft,borderRadius:BorderRadius.circular(11)),
              child:const Icon(Icons.apartment_rounded,color:cyOrange,size:23)),
            const SizedBox(width:10),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              const Text('OFFICIAL WORK NOTICE',style:TextStyle(color:cyOrange,fontSize:9,
                fontWeight:FontWeight.w900,letterSpacing:1)),
              const SizedBox(height:4),
              Text(n.company,maxLines:1,overflow:TextOverflow.ellipsis,
                style:const TextStyle(fontSize:14,fontWeight:FontWeight.w900,color:cyNavy)),
            ])),
            StatusPill(n.date,icon:Icons.event_rounded),
          ]),
          const SizedBox(height:13),
          Row(children:[
            const Icon(Icons.location_on_outlined,color:cyMuted,size:15),
            const SizedBox(width:6),
            Expanded(child:Text(n.location,style:const TextStyle(
              fontSize:12,color:cyInk,fontWeight:FontWeight.w700))),
          ]),
          const SizedBox(height:8),
          Row(children:[
            const Icon(Icons.access_time_filled_rounded,color:cyOrange,size:15),
            const SizedBox(width:6),
            Expanded(child:Text('Report at '+n.reportingTime,maxLines:1,
              overflow:TextOverflow.ellipsis,style:const TextStyle(
                fontSize:12,color:cyNavy,fontWeight:FontWeight.w900))),
            const SizedBox(width:7),
            Text(n.memberIds.length.toString()+' workers',maxLines:1,
              style:const TextStyle(color:cyMuted,fontSize:10,fontWeight:FontWeight.w800))
          ]),
          if(n.memberIds.contains(store.currentUserId))...[
            const Divider(height:23),
            const Row(children:[
              Icon(Icons.check_circle_rounded,color:Color(0xFF119764),size:16),
              SizedBox(width:6),Text('YOU ARE ASSIGNED',style:TextStyle(
                color:Color(0xFF119764),fontWeight:FontWeight.w900,fontSize:10))
            ])
          ]else if(store.canPublishWorkNotice)...[
            const SizedBox(height:9),
            AvatarStack(ids:n.memberIds,store:store),
          ],
        ]))),
    ]);
  }
  void _details(BuildContext context,WorkNotice notice){
    final store=widget.store;
    showModalBottomSheet(context:context,isScrollControlled:true,showDragHandle:true,
      backgroundColor:cyCanvas,builder:(ctx)=>SafeArea(child:FractionallySizedBox(
        heightFactor:.72,child:ListView(padding:const EdgeInsets.fromLTRB(20,6,20,30),children:[
          const Text('CYTECH / WORK NOTICE',style:TextStyle(color:cyOrange,
            fontSize:10,letterSpacing:1.5,fontWeight:FontWeight.w900)),
          const SizedBox(height:7),
          Text(notice.company,style:const TextStyle(color:cyNavy,
            fontSize:23,fontWeight:FontWeight.w900)),
          const SizedBox(height:14),
          CyCard(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            _detail(Icons.event_rounded,'WORK DATE',notice.date),
            const Divider(height:25),
            _detail(Icons.access_time_rounded,'REPORTING TIME',notice.reportingTime),
            const Divider(height:25),
            _detail(Icons.location_on_rounded,'WORK LOCATION',notice.location),
            if(notice.instructions.isNotEmpty)...[
              const Divider(height:25),
              _detail(Icons.info_outline_rounded,'INSTRUCTIONS',notice.instructions),
            ],
          ])),
          SectionTitle('Assigned workers',action:notice.memberIds.length.toString()+' MEMBERS'),
          for(final id in notice.memberIds)Padding(padding:const EdgeInsets.only(bottom:7),
            child:CyCard(child:Row(children:[
              PersonAvatar(store.person(id)),const SizedBox(width:10),
              Expanded(child:Text(store.person(id).name,style:const TextStyle(
                fontSize:12,fontWeight:FontWeight.w900,color:cyNavy))),
              if(id==store.currentUserId)const StatusPill('YOU')
            ]))),
          const SizedBox(height:13),
          Text('Published by '+store.person(notice.authorId).name,
            style:const TextStyle(color:cyMuted,fontSize:11)),
        ]))));
  }
  Widget _detail(IconData icon,String label,String text)=>Row(
    crossAxisAlignment:CrossAxisAlignment.start,children:[
    Icon(icon,color:cyOrange,size:21),const SizedBox(width:11),
    Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(label,style:const TextStyle(color:cyMuted,fontSize:9,
        fontWeight:FontWeight.w900,letterSpacing:1)),
      const SizedBox(height:5),
      Text(text,style:const TextStyle(color:cyNavy,
        fontSize:13,fontWeight:FontWeight.w800,height:1.5)),
    ]))
  ]);
}

class WorkNoticeEditor extends StatefulWidget{
  const WorkNoticeEditor({super.key,required this.store});
  final AppStore store;
  @override State<WorkNoticeEditor> createState()=>_WorkNoticeEditorState();
}
class _WorkNoticeEditorState extends State<WorkNoticeEditor>{
  final company=TextEditingController(),location=TextEditingController(),
    instructions=TextEditingController(),search=TextEditingController();
  final selected=<String>{};
  final markPermanent=<String>{};
  DateTime date=DateTime.now();
  TimeOfDay time=const TimeOfDay(hour:8,minute:0);
  String teamFilter='';
  @override void dispose(){company.dispose();location.dispose();instructions.dispose();search.dispose();super.dispose();}
  Future<void> chooseDate()async{
    final next=await showDatePicker(context:context,initialDate:date,
      firstDate:DateTime(2020),lastDate:DateTime(2100));
    if(next!=null)setState(()=>date=next);
  }
  Future<void> chooseTime()async{
    final next=await showTimePicker(context:context,initialTime:time);
    if(next!=null)setState(()=>time=next);
  }
  String get formattedTime=>time.hour.toString().padLeft(2,'0')+':'+time.minute.toString().padLeft(2,'0');
  @override Widget build(BuildContext context){
    final store=widget.store;
    if(!store.canPublishWorkNotice)return const Scaffold(body:Center(
      child:Text('Engineer, Supervisor or Admin access required')));
    final ownedTeams=store.visibleTeams;
    final effectiveTeamId=teamFilter.isNotEmpty?teamFilter:
      (ownedTeams.length==1?ownedTeams.single.id:'');
    final teamIds=effectiveTeamId.isEmpty?<String>[]:store.team(effectiveTeamId).memberIds;
    final people=teamIds.toSet().map(store.person).where((p)=>
      !p.isDeleted&&p.isActive&&
      (p.name.toLowerCase().contains(search.text.toLowerCase())||
      p.username.toLowerCase().contains(search.text.toLowerCase()))).toList();
    return Scaffold(body:SafeArea(child:Column(children:[
      const AppPageHeader(title:'Publish work notice',subtitle:'ENGINEER / SUPERVISOR / ADMIN'),
      Expanded(child:ListView(padding:const EdgeInsets.fromLTRB(19,5,19,25),children:[
        CyCard(color:cyNavy,child:const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('NEW COMPANY ASSIGNMENT',style:TextStyle(color:cyOrange,fontSize:10,
            letterSpacing:1.3,fontWeight:FontWeight.w900)),
          SizedBox(height:8),
          Text('Tell workers exactly\nwhere to report.',style:TextStyle(
            color:Colors.white,fontSize:22,height:1.2,fontWeight:FontWeight.w900)),
          SizedBox(height:9),
          Text('Selected workers will see this notice in their Public Notices screen.',
            style:TextStyle(color:Color(0xFFB5C9D7),fontSize:11,height:1.6)),
        ])),
        const FormLabel('Company name *'),
        TextField(key:const Key('work_company'),controller:company,
          decoration:const InputDecoration(hintText:'e.g. MasterWave Industries',
            prefixIcon:Icon(Icons.apartment_rounded))),
        const FormLabel('Work site / location *'),
        TextField(key:const Key('work_location'),controller:location,
          decoration:const InputDecoration(hintText:'Site address or project location',
            prefixIcon:Icon(Icons.place_outlined))),
        const FormLabel('Reporting date & time'),
        Row(children:[
          Expanded(child:CyCard(onTap:chooseDate,child:Row(children:[
            const Icon(Icons.calendar_month_rounded,color:cyOrange),
            const SizedBox(width:8),
            Expanded(child:Text(dayKey(date),style:const TextStyle(
              fontSize:11,fontWeight:FontWeight.w900,color:cyNavy)))
          ]))),
          const SizedBox(width:8),
          Expanded(child:CyCard(onTap:chooseTime,child:Row(children:[
            const Icon(Icons.access_time_rounded,color:cyOrange),
            const SizedBox(width:8),
            Expanded(child:Text(formattedTime,style:const TextStyle(
              fontSize:11,fontWeight:FontWeight.w900,color:cyNavy)))
          ])))
        ]),
        const FormLabel('Instructions (optional)'),
        TextField(controller:instructions,maxLines:3,minLines:2,
          decoration:const InputDecoration(hintText:'Uniform, safety gear, gate entrance, contact person...')),
        SectionTitle('Select team members',action:selected.length.toString()+' SELECTED'),
        DropdownButtonFormField<String>(
          key:const Key('notice_team'),
          initialValue:effectiveTeamId.isEmpty?null:effectiveTeamId,
          isExpanded:true,
          hint:const Text('Choose the responsible team'),
          items:ownedTeams.map((t)=>DropdownMenuItem(
            value:t.id,child:Text(t.name,overflow:TextOverflow.ellipsis))).toList(),
          onChanged:(v)=>setState((){
            selected.clear();markPermanent.clear();
            teamFilter=v??'';
          })),
        const SizedBox(height:9),
        TextField(controller:search,onChanged:(_)=>setState((){}),
          decoration:const InputDecoration(prefixIcon:Icon(Icons.search_rounded),
            hintText:'Search registered team members')),
        const SizedBox(height:10),
        if(people.isEmpty)const EmptyPanel(title:'No workers found',
          message:'Create a team and add registered users first.'),
        for(final p in people)Padding(padding:const EdgeInsets.only(bottom:8),
          child:CyCard(
            color:selected.contains(p.id)?const Color(0xFFFFF8F4):Colors.white,
            onTap:()=>setState((){if(!selected.add(p.id)){selected.remove(p.id);markPermanent.remove(p.id);}}),
            child:Row(children:[
              PersonAvatar(p),const SizedBox(width:10),
              Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text(p.name,style:const TextStyle(fontSize:12,fontWeight:FontWeight.w900,color:cyNavy)),
                Text('@'+p.username,style:const TextStyle(color:cyMuted,fontSize:10))
              ])),
              if(store.hasEngineerRole&&!store.isAdmin&&store is ProductionAppStore)
                Column(mainAxisSize:MainAxisSize.min,children:[
                  Checkbox(key:ValueKey('permanent_flag_${p.id}'),
                    value:markPermanent.contains(p.id),
                    onChanged:selected.contains(p.id)?(v)=>setState((){
                      if(v==true){markPermanent.add(p.id);}else{markPermanent.remove(p.id);}
                    }):null,activeColor:const Color(0xFF176A5C)),
                  const Text('PERMANENT',style:TextStyle(
                    fontWeight:FontWeight.w800,fontSize:8,color:Color(0xFF176A5C))),
                ])
              else Icon(selected.contains(p.id)?Icons.check_box_rounded:Icons.check_box_outline_blank_rounded,
                color:selected.contains(p.id)?cyOrange:cyMuted),
            ]))),
      ])),
      Container(color:Colors.white,padding:const EdgeInsets.fromLTRB(18,10,18,15),child:Column(
        mainAxisSize:MainAxisSize.min,children:[
          Text(selected.length.toString()+' workers selected',style:const TextStyle(
            color:cyMuted,fontSize:11)),
          const SizedBox(height:7),
          if(store is ProductionAppStore)Padding(
            padding:const EdgeInsets.only(bottom:9),
            child:SizedBox(width:double.infinity,child:OutlinedButton.icon(
              key:const Key('request_permanent_approval'),
              icon:const Icon(Icons.verified_user_outlined),
              label:const Text('REQUEST ENGINEER APPROVAL'),
              onPressed:()async{
                try{
                  if(effectiveTeamId.isEmpty||selected.isEmpty)
                    throw StateError('Choose a team and workers first.');
                  await store.requestPermanentApprovalRemote(
                    teamId:effectiveTeamId,date:date,company:company.text,
                    location:location.text,memberIds:selected.toList());
                  if(context.mounted)toast(context,
                    'Sent for Engineer approval. Publish after approval.');
                }catch(e){if(context.mounted)toast(context,e.toString());}
              },
            ))),
          const SizedBox(height:7),
          SizedBox(width:double.infinity,child:FilledButton.icon(
            key:const Key('publish_work_notice'),icon:const Icon(Icons.campaign_rounded),
            label:const Text('PUBLISH WORK NOTICE'),
            onPressed:()async{
              try{
                if(effectiveTeamId.isEmpty)throw StateError('Choose the responsible team.');
                if(selected.isEmpty)throw StateError('Select at least one team member.');
                if(!selected.every(teamIds.contains)){
                  throw StateError('Selected workers must belong to the chosen team.');
                }
                if(store is ProductionAppStore){
                  await store.createWorkNoticeRemote(company:company.text,location:location.text,date:date,
                    reportingTime:formattedTime,memberIds:selected.toList(),
                    teamId:effectiveTeamId,instructions:instructions.text,
                    permanentMemberIds:markPermanent.where(selected.contains).toList());
                }else{
                  store.createWorkNotice(company:company.text,location:location.text,date:date,
                    reportingTime:formattedTime,memberIds:selected.toList(),instructions:instructions.text);
                }
                if(context.mounted)Navigator.pop(context);
              }catch(e){if(context.mounted)toast(context,e.toString().replaceFirst('Invalid argument(s): ',''));}
            })),
        ]))
    ])));
  }
}
