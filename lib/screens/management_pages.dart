import 'dart:convert';
import 'package:flutter/material.dart';
import '../core/workforce_reactive.dart';
import 'package:image_picker/image_picker.dart';
import '../core/app_store.dart';
import '../core/production_app_store.dart';
import '../core/cytech_theme.dart';

class TeamDetail extends StatelessWidget{
  const TeamDetail({super.key,required this.store,required this.teamId});
  final AppStore store;final String teamId;
  @override Widget build(BuildContext context)=>WorkforceReactive(store:store,builder:(context,_){
    final matching=store.visibleTeams.where((t)=>t.id==teamId);
    if(matching.isEmpty)return const Scaffold(body:Center(child:Text('Team no longer exists')));
    final team=matching.first;
    final leader=store.leaderOf(team.id);
    return Scaffold(body:SafeArea(child:Column(children:[
      AppPageHeader(title:team.name,subtitle:'TEAM OVERVIEW',actions:[
        if(store.isAdmin)IconButton(
          onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>
            TeamEditor(store:store,teamId:team.id))),
          icon:const Icon(Icons.edit_outlined,color:cyOrange)),
      ]),
      Expanded(child:ListView(padding:const EdgeInsets.fromLTRB(19,10,19,30),children:[
        CyCard(color:cyNavy,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const StatusPill('ACTIVE TEAM'),
          const SizedBox(height:15),
          Text(team.name,style:const TextStyle(color:Colors.white,fontSize:24,fontWeight:FontWeight.w900)),
          const SizedBox(height:6),
          Text(leader==null?'Team Leader · Unassigned':'Team Leader · '+store.person(leader).name,
            style:const TextStyle(color:Colors.white,fontSize:13,fontWeight:FontWeight.w700)),
          const SizedBox(height:6),
          Text(team.description.isEmpty?'Manpower workforce team':team.description,
            style:const TextStyle(color:Color(0xFFBBD0DD),fontSize:12,height:1.6)),
          const SizedBox(height:15),
          Row(children:[
            AvatarStack(ids:team.memberIds,store:store),const Spacer(),
            Text(team.memberIds.length.toString()+' MEMBERS',style:const TextStyle(
              color:Colors.white,fontSize:11,fontWeight:FontWeight.w900))
          ])
        ])),
        SectionTitle('Team members',action:team.memberIds.length.toString()+' PEOPLE'),
        if(team.memberIds.isEmpty)const EmptyPanel(title:'No members assigned',
          message:'The admin can edit this team and add registered users.'),
        for(final id in team.memberIds)
          Padding(padding:const EdgeInsets.only(bottom:8),child:CyCard(child:Row(children:[
            PersonAvatar(store.person(id)),const SizedBox(width:12),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(store.person(id).name,style:const TextStyle(
                fontSize:13,fontWeight:FontWeight.w900,color:cyNavy)),
              const SizedBox(height:4),
              Text('@'+store.person(id).username,style:const TextStyle(color:cyMuted,fontSize:11))
            ])),
            const StatusPill('REGISTERED'),
          ]))),
        if(store.isAdmin)...[
          const SizedBox(height:17),
          SizedBox(width:double.infinity,child:FilledButton.icon(
            onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>
              TeamEditor(store:store,teamId:teamId))),
            icon:const Icon(Icons.edit_rounded),label:const Text('EDIT TEAM & MEMBERS'))),
          const SizedBox(height:14),
          TextButton.icon(onPressed:()async{
            final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
              title:const Text('Delete team?'),
              content:const Text('This team will be removed. Existing group assignments remain unchanged.'),
              actions:[
                TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('CANCEL')),
                FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('DELETE')),
              ]));
            if(yes==true){
              try{
                if(store is ProductionAppStore)await (store as ProductionAppStore).deleteTeamRemote(teamId);
                else{store.deleteTeam(teamId);}
                if(context.mounted)Navigator.pop(context);
              }catch(e){if(context.mounted)toast(context,'Unable to delete team: $e');}
            }
          },icon:const Icon(Icons.delete_outline_rounded,color:Colors.redAccent),
            label:const Text('Delete team',style:TextStyle(color:Colors.redAccent))),
        ]
      ])),
    ])));
  });
}

class TeamEditor extends StatefulWidget{
  const TeamEditor({super.key,required this.store,this.teamId});
  final AppStore store;
  final String? teamId;
  @override State<TeamEditor> createState()=>_TeamEditorState();
}

class _TeamEditorState extends State<TeamEditor>{
  late final TextEditingController name,description,search;
  late final Set<String> members,permanentMembers;
  String? responsibleEngineerId;
  bool saving=false;

  @override void initState(){
    super.initState();
    final old=widget.teamId==null?null:widget.store.team(widget.teamId!);
    name=TextEditingController(text:old?.name??'');
    description=TextEditingController(text:old?.description??'');
    search=TextEditingController();
    members=(old?.memberIds??[]).toSet();
    permanentMembers=(old?.permanentMemberIds??[]).where((id)=>
        widget.store.isWorker(widget.store.person(id))).toSet();
    responsibleEngineerId=old?.permanentEngineerId;
  }

  @override void dispose(){
    name.dispose();description.dispose();search.dispose();super.dispose();
  }

  bool _engineerCandidate(Person p)=>p.isActive&&!p.isDeleted&&!p.isAdmin&&
    (p.requestedRole=='engineer'||widget.store.groups.any(
      (g)=>g.roleOf(p.id)=='engineer'));

  void _toggleMember(String id,bool selected){
    setState((){
      if(selected){members.add(id);}else{
        members.remove(id);
        permanentMembers.remove(id);
        if(responsibleEngineerId==id)responsibleEngineerId=null;
      }
    });
  }

  void _togglePermanent(String id,bool permanent){
    setState((){
      if(permanent){permanentMembers.add(id);}else{permanentMembers.remove(id);}
      if(permanent&&responsibleEngineerId==null){
        final candidates=widget.store.people.where((p)=>
          members.contains(p.id)&&_engineerCandidate(p)&&!permanentMembers.contains(p.id)).toList();
        if(candidates.length==1)responsibleEngineerId=candidates.single.id;
      }
    });
  }

  Future<void> _save()async{
    if(saving)return;
    if(name.text.trim().isEmpty){toast(context,'Please enter a team name');return;}
    if(members.isEmpty){toast(context,'Select at least one team member');return;}
    if(permanentMembers.isNotEmpty&&
      (responsibleEngineerId==null||!members.contains(responsibleEngineerId)||
        permanentMembers.contains(responsibleEngineerId))){
      toast(context,'Select the responsible Engineer from the team. The Engineer cannot be their own permanent worker.');
      return;
    }
    setState(()=>saving=true);
    try{
      if(widget.store is ProductionAppStore){
        await (widget.store as ProductionAppStore).saveTeamRemote(
          id:widget.teamId,name:name.text,description:description.text,
          members:members.toList(),permanentMembers:permanentMembers.toList(),
          permanentEngineerId:permanentMembers.isEmpty?null:responsibleEngineerId);
      }else{
        widget.store.saveTeam(id:widget.teamId,name:name.text,
          description:description.text,members:members.toList(),
          permanentMembers:permanentMembers.toList(),
          permanentEngineerId:permanentMembers.isEmpty?null:responsibleEngineerId);
      }
      if(mounted){toast(context,'Team and permanent workers saved');Navigator.pop(context);}
    }catch(e){if(mounted)toast(context,'Could not save team: $e');}
    finally{if(mounted)setState(()=>saving=false);}
  }

  @override Widget build(BuildContext context){
    if(!widget.store.isAdmin)return const Scaffold(body:Center(
      child:Text('Admin access required')));
    final people=widget.store.people.where((p)=>!p.isAdmin&&!p.isDeleted&&p.isActive&&
      (p.name.toLowerCase().contains(search.text.toLowerCase())||
       p.username.toLowerCase().contains(search.text.toLowerCase()))).toList();
    final ownerCandidates=widget.store.people.where((p)=>
      members.contains(p.id)&&_engineerCandidate(p)&&!permanentMembers.contains(p.id)).toList();
    final ownerValue=ownerCandidates.any((p)=>p.id==responsibleEngineerId)
      ?responsibleEngineerId:null;
    return Scaffold(body:SafeArea(child:Column(children:[
      AppPageHeader(title:widget.teamId==null?'Create new team':'Edit team',
        subtitle:'WORKFORCE MANAGEMENT'),
      Expanded(child:ListView(padding:const EdgeInsets.fromLTRB(19,4,19,24),children:[
        Container(padding:const EdgeInsets.all(19),decoration:BoxDecoration(
          color:cyNavy,borderRadius:BorderRadius.circular(20)),
          child:const Row(children:[
            CircleAvatar(radius:24,backgroundColor:Color(0xFF23425C),
              child:Icon(Icons.engineering_outlined,color:cyOrange,size:27)),
            SizedBox(width:14),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text('BUILD YOUR CREW',style:TextStyle(color:cyOrange,
                fontWeight:FontWeight.w900,fontSize:10,letterSpacing:1.5)),
              SizedBox(height:5),
              Text('Select each worker and decide whether they are permanent for this team.',
                style:TextStyle(color:Colors.white,fontSize:12,height:1.5))
            ]))
          ])),
        const FormLabel('Team name'),
        TextField(key:const Key('team_name'),controller:name,
          decoration:const InputDecoration(hintText:'e.g. Electrical Maintenance Team')),
        const FormLabel('Description'),
        TextField(controller:description,minLines:2,maxLines:3,
          decoration:const InputDecoration(hintText:'What does this team handle?')),
        SectionTitle('Select registered members',action:
          '${members.length} SELECTED · ${permanentMembers.length} PERMANENT'),
        TextField(controller:search,onChanged:(_)=>setState((){}),
          decoration:const InputDecoration(prefixIcon:Icon(Icons.search_rounded),
            hintText:'Search by name or username')),
        const SizedBox(height:10),
        if(people.any(_engineerCandidate))...[
          const FormLabel('Engineers'),
          const Text('Select engineers for team access and approvals.',
            style:TextStyle(fontSize:12,color:cyMuted)),
          for(final p in people.where(_engineerCandidate))
            CheckboxListTile(key:ValueKey('team_engineer_${p.id}'),
              contentPadding:EdgeInsets.zero,secondary:PersonAvatar(p),
              title:Text(p.name),subtitle:Text('@${p.username}'),
              value:members.contains(p.id),activeColor:cyOrange,
              onChanged:(v)=>_toggleMember(p.id,v==true)),
        ],
        if(people.any((p)=>widget.store.isWorker(p)))const FormLabel('Workers'),
        for(final p in people.where((p)=>widget.store.isWorker(p)))
          Padding(padding:const EdgeInsets.only(bottom:8),child:CyCard(
            color:members.contains(p.id)?const Color(0xFFF0F9F4):Colors.white,
            child:Column(children:[
              Row(children:[
                PersonAvatar(p),const SizedBox(width:10),
                Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Text(p.name,style:const TextStyle(fontWeight:FontWeight.w900,
                    fontSize:12,color:cyNavy)),
                  Text('@${p.username}',style:const TextStyle(color:cyMuted,fontSize:10))
                ])),
                Checkbox(key:ValueKey('team_select_${p.id}'),
                  value:members.contains(p.id),activeColor:cyOrange,
                  onChanged:(v)=>_toggleMember(p.id,v==true)),
              ]),
              Row(children:[
                const Icon(Icons.lock_outline_rounded,
                  size:17,color:Color(0xFF176A5C)),
                const SizedBox(width:8),
                const Expanded(child:Text('Permanent worker for this team',
                  style:TextStyle(fontSize:11,fontWeight:FontWeight.w800,
                    color:Color(0xFF176A5C)))),
                Switch.adaptive(key:ValueKey('team_permanent_${p.id}'),
                  value:permanentMembers.contains(p.id),
                  onChanged:members.contains(p.id)?(v)=>_togglePermanent(p.id,v):null),
              ]),
            ]))),
        if(people.isEmpty)const EmptyPanel(title:'No matching users',
          message:'Create a worker account in Accounts, then return to this team.'),
        if(permanentMembers.isNotEmpty)...[
          const FormLabel('Responsible Engineer *'),
          DropdownButtonFormField<String>(
            key:ValueKey('team_engineer_${members.length}_${ownerValue??'none'}'),
            initialValue:ownerValue,
            isExpanded:true,
            decoration:const InputDecoration(prefixIcon:Icon(Icons.engineering_rounded),
              helperText:'The selected Engineer approves outside-site assignments.'),
            hint:const Text('Choose an Engineer selected for this team'),
            items:ownerCandidates.map((p)=>DropdownMenuItem<String>(
              value:p.id,child:Text(p.name,overflow:TextOverflow.ellipsis))).toList(),
            onChanged:(v)=>setState(()=>responsibleEngineerId=v)),
          const SizedBox(height:8),
          const InfoBanner('Permanent workers stay in this team. Another company, '
            'site or publisher must obtain the responsible Engineer\'s approval '
            'before publishing an outside-work notice.'),
        ],
      ])),
      Container(color:Colors.white,padding:const EdgeInsets.fromLTRB(19,12,19,16),
        child:SizedBox(width:double.infinity,child:FilledButton.icon(
          key:const Key('save_team'),onPressed:saving?null:_save,
          icon:saving?const SizedBox(width:18,height:18,child:CircularProgressIndicator(
            strokeWidth:2,color:Colors.white)):
            const Icon(Icons.check_circle_outline_rounded),
          label:Text(saving?'SAVING...':widget.teamId==null?'CREATE TEAM':'SAVE TEAM')))),
    ])));
  }
}

class GroupEditor extends StatefulWidget{
  const GroupEditor({super.key,required this.store,this.groupId});
  final AppStore store;final String? groupId;
  @override State<GroupEditor> createState()=>_GroupEditorState();
}
class _GroupEditorState extends State<GroupEditor>{
  late final TextEditingController name,description;
  String? image;
  bool picking=false;
  @override void initState(){
    super.initState();
    final old=widget.groupId==null?null:widget.store.group(widget.groupId!);
    name=TextEditingController(text:old?.name??'');
    description=TextEditingController(text:old?.description??'');
    image=old?.imageBase64;
  }
  @override void dispose(){name.dispose();description.dispose();super.dispose();}
  Future<void> pickImage()async{
    if(picking)return;
    setState(()=>picking=true);
    try{
      final file=await ImagePicker().pickImage(
        source:ImageSource.gallery,maxWidth:640,maxHeight:640,imageQuality:62);
      if(file!=null){
        final bytes=await file.readAsBytes();
        if(bytes.length>900000){
          if(mounted)toast(context,'Please choose an image under 900 KB after compression.');
        }else if(mounted){setState(()=>image=base64Encode(bytes));}
      }
    }catch(_){if(mounted)toast(context,'Unable to open gallery on this device.');}
    finally{if(mounted)setState(()=>picking=false);}
  }
  @override Widget build(BuildContext context){
    if(!widget.store.isAdmin)return const Scaffold(body:Center(child:Text('Admin access required')));
    return Scaffold(body:SafeArea(child:Column(children:[
      AppPageHeader(title:widget.groupId==null?'Create group':'Edit group',subtitle:'GROUP WORKSPACE'),
      Expanded(child:ListView(padding:const EdgeInsets.fromLTRB(19,5,19,25),children:[
        Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(color:cyNavy,
          borderRadius:BorderRadius.circular(20)),child:Column(
          crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Text('BUILD A WORKSPACE',style:TextStyle(color:cyOrange,fontSize:10,
              fontWeight:FontWeight.w900,letterSpacing:1.5)),
            const SizedBox(height:8),
            const Text('A home for your people, daily reports & engineering issues.',
              style:TextStyle(color:Colors.white,fontSize:18,
                fontWeight:FontWeight.w900,height:1.35)),
            const SizedBox(height:12),
            Row(children:[
              const Icon(Icons.chat_bubble_outline_rounded,color:cyOrange,size:16),
              const SizedBox(width:7),
              Text('CHAT + NOTICES + COMPLAINTS',style:TextStyle(
                color:Colors.white.withValues(alpha:.75),fontSize:10,
                fontWeight:FontWeight.w800)),
            ])
          ])),
        const FormLabel('Group name'),
        TextField(key:const Key('group_name'),controller:name,
          decoration:const InputDecoration(hintText:'e.g. Project Alpha Site Crew')),
        const FormLabel('Description (optional)'),
        TextField(controller:description,maxLines:3,minLines:2,
          decoration:const InputDecoration(hintText:'Purpose, shift or site information')),
        const FormLabel('Group picture (optional)'),
        CyCard(onTap:pickImage,child:Row(children:[
          if(image!=null)ClipRRect(borderRadius:BorderRadius.circular(12),
            child:Image.memory(base64Decode(image!),width:65,height:65,fit:BoxFit.cover))
          else Container(width:65,height:65,decoration:BoxDecoration(
            gradient:const LinearGradient(colors:[cyNavy,cyNavyLight]),
            borderRadius:BorderRadius.circular(12)),
            child:const Icon(Icons.groups_2_rounded,color:cyOrange,size:32)),
          const SizedBox(width:13),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(image==null?'Illustrated cover included':'Custom cover selected',
              style:const TextStyle(fontWeight:FontWeight.w900,color:cyNavy,fontSize:12)),
            const SizedBox(height:5),
            Text(picking?'Opening gallery...':'Tap to choose an image from gallery',
              style:const TextStyle(color:cyMuted,fontSize:10)),
          ])),
          const Icon(Icons.add_photo_alternate_outlined,color:cyOrange),
        ])),
        if(image!=null)Align(alignment:Alignment.centerRight,child:TextButton(
          onPressed:()=>setState(()=>image=null),
          child:const Text('Use illustrated cover instead'))),
        const SizedBox(height:17),
        const InfoBanner('New groups start empty. On the next screen select one or more '
          'existing Teams, and choose the group role policy and assignment date.'),
      ])),
      Container(color:Colors.white,padding:const EdgeInsets.fromLTRB(19,12,19,16),
        child:SizedBox(width:double.infinity,child:FilledButton.icon(
          key:const Key('save_group'),onPressed:()async{
            if(name.text.trim().isEmpty){toast(context,'Please give the group a name');return;}
            try{
              final id=widget.store is ProductionAppStore?
                await (widget.store as ProductionAppStore).saveGroupRemote(id:widget.groupId,
                  name:name.text,description:description.text,imageBase64:image??''):
                widget.store.saveGroup(id:widget.groupId,
                  name:name.text,description:description.text,imageBase64:image??'');
              if(!context.mounted)return;
              if(widget.groupId==null){
                Navigator.pushReplacement(context,MaterialPageRoute(builder:(_)=>
                  AssignmentEditor(store:widget.store,groupId:id)));
              }else{Navigator.pop(context);}
            }catch(e){if(context.mounted)toast(context,'Could not save group: $e');}
          },
          icon:const Icon(Icons.arrow_forward_rounded),
          label:Text(widget.groupId==null?'CONTINUE TO TEAMS':'SAVE CHANGES')))),
    ])));
  }
}

class AssignmentEditor extends StatefulWidget {
  const AssignmentEditor({super.key,required this.store,required this.groupId});
  final AppStore store;
  final String groupId;
  @override State<AssignmentEditor> createState()=>_AssignmentEditorState();
}

class _AssignmentEditorState extends State<AssignmentEditor> {
  late final Set<String> selected;
  late final Map<String,String> roles;
  late final Map<String,String> dates;
  late final TextEditingController search;
  bool saving=false;

  @override void initState(){
    super.initState();
    final original=widget.store.group(widget.groupId).teamAssignments;
    selected=original.map((t)=>t.teamId).toSet();
    roles={for(final t in original)t.teamId:t.role=='supervisor'?'member':t.role};
    dates={for(final t in original)t.teamId:t.assignedOn};
    search=TextEditingController();
  }
  @override void dispose(){search.dispose();super.dispose();}

  Future<void> chooseDate(String teamId)async{
    final existing=DateTime.tryParse(dates[teamId]??'')??DateTime.now();
    final chosen=await showDatePicker(context:context,initialDate:existing,
      firstDate:DateTime(2020),lastDate:DateTime(2100),helpText:'Team assignment date');
    if(chosen!=null&&mounted)setState(()=>dates[teamId]=dayKey(chosen));
  }

  Future<void> _saveTeamSelection() async {
    if(saving)return;
    final group=widget.store.group(widget.groupId);
    final previouslyLinked=group.teamAssignments.map((link)=>link.teamId).toSet();

    // Never turn an unchanged legacy roster into an empty group.
    if(selected.isEmpty&&previouslyLinked.isEmpty){
      toast(context,'Select at least one created Team before saving.');
      return;
    }

    final removedCount=previouslyLinked.difference(selected).length;
    final replacingManualRoster=previouslyLinked.isEmpty&&group.members.isNotEmpty;
    if(replacingManualRoster||removedCount>0){
      final title=replacingManualRoster
          ?'Replace individual group assignments?'
          :selected.isEmpty
              ?'Remove all assigned teams?'
              :'Remove ${removedCount} linked team${removedCount==1?"":"s"}?';
      final detail=replacingManualRoster
          ?'This group has ${group.members.length} individually assigned people. Linking Teams will replace its live roster with active workers in those Teams. Attendance and payroll history will remain.'
          :selected.isEmpty
              ?'This will remove all linked Teams and revoke current worker access to this group. Attendance and payroll history will remain.'
              :'Workers not present in another linked Team will lose access to this group. Attendance and payroll history will remain.';
      final confirmed=await showDialog<bool>(
        context:context,
        builder:(dialogContext)=>AlertDialog(
          title:Text(title),
          content:Text(detail),
          actions:[
            TextButton(onPressed:()=>Navigator.pop(dialogContext,false),
              child:const Text('CANCEL')),
            FilledButton(onPressed:()=>Navigator.pop(dialogContext,true),
              child:const Text('CONFIRM CHANGES')),
          ],
        ),
      );
      if(confirmed!=true||!mounted)return;
    }

    setState(()=>saving=true);
    final links=selected.map((id)=>GroupTeamAssignment(
      teamId:id,role:roles[id]??'auto',
      assignedOn:dates[id]??dayKey(DateTime.now()))).toList();
    try{
      if(widget.store is ProductionAppStore){
        await (widget.store as ProductionAppStore)
            .saveGroupTeamsRemote(widget.groupId,links);
      }else{
        widget.store.saveGroupTeams(widget.groupId,links);
      }
      if(mounted){
        toast(context,'Group teams and worker permissions updated');
        Navigator.pop(context);
      }
    }catch(e){
      if(mounted)toast(context,'Cannot assign teams: $e');
    }finally{
      if(mounted)setState(()=>saving=false);
    }
  }

  @override Widget build(BuildContext context){
    if(!widget.store.isAdmin)return const Scaffold(body:Center(
      child:Text('Administrator access required')));
    final group=widget.store.group(widget.groupId);
    final filtered=widget.store.teams.where((t)=>
      t.name.toLowerCase().contains(search.text.toLowerCase())||
      t.description.toLowerCase().contains(search.text.toLowerCase())).toList();
    // Match server reconciliation: inactive/deleted/Admin accounts do not get access.
    final eligibleWorkerIds=widget.store.people
        .where((person)=>person.isActive&&!person.isDeleted&&!person.isAdmin)
        .map((person)=>person.id).toSet();
    final totalWorkers=<String>{};
    for(final team in widget.store.teams.where((t)=>selected.contains(t.id))){
      totalWorkers.addAll(team.memberIds.where(eligibleWorkerIds.contains));
    }
    return Scaffold(body:SafeArea(child:Column(children:[
      AppPageHeader(title:'Assign existing teams',subtitle:group.name),
      Expanded(child:ListView(
        padding:const EdgeInsets.fromLTRB(19,6,19,26),children:[
        CyCard(color:cyNavy,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Icon(Icons.groups_2_outlined,color:cyOrange,size:30),
          const SizedBox(height:10),
          const Text('SELECT CREATED TEAMS',style:TextStyle(color:Colors.white,
            fontSize:19,fontWeight:FontWeight.w900)),
          const SizedBox(height:7),
          const Text('Choose one or more teams. Their active workers receive group access '
            'automatically for chat, attendance and role-based tasks.',
            style:TextStyle(color:Color(0xFFCBDBE3),fontSize:12,height:1.5)),
        ])),
        const SizedBox(height:12),
        SectionTitle('Available teams',action:
          '${selected.length} TEAMS · ${totalWorkers.length} WORKERS'),
        TextField(controller:search,onChanged:(_)=>setState((){}),
          decoration:const InputDecoration(
            prefixIcon:Icon(Icons.search_rounded),
            hintText:'Search teams by name or description')),
        const SizedBox(height:12),
        if(widget.store.teams.isEmpty)const EmptyPanel(
          title:'No teams created',
          message:'Open Teams, create a team and add its workers before linking it to a group.'),
        for(final team in filtered)
          Padding(padding:const EdgeInsets.only(bottom:9),child:CyCard(
            color:selected.contains(team.id)?const Color(0xFFF2F9F5):Colors.white,
            child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              InkWell(key:ValueKey('select_group_team_${team.id}'),
                onTap:()=>setState((){
                  if(!selected.add(team.id))selected.remove(team.id);
                  roles.putIfAbsent(team.id,()=>'auto');
                  dates.putIfAbsent(team.id,()=>dayKey(DateTime.now()));
                }),child:Row(children:[
                CircleAvatar(backgroundColor:const Color(0xFFFCE7D9),
                  child:Text(team.name.isEmpty?'T':team.name[0].toUpperCase(),
                    style:const TextStyle(fontWeight:FontWeight.w900,color:cyOrange))),
                const SizedBox(width:10),
                Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Text(team.name,style:const TextStyle(
                    color:cyNavy,fontSize:14,fontWeight:FontWeight.w900)),
                  const SizedBox(height:4),
                  Text('${team.memberIds.where(eligibleWorkerIds.contains).toSet().length} active workers',
                    style:const TextStyle(color:cyMuted,fontSize:11))
                ])),
                Icon(selected.contains(team.id)?Icons.check_circle_rounded:
                  Icons.radio_button_unchecked_rounded,
                  color:selected.contains(team.id)?const Color(0xFF176A5C):cyMuted),
              ])),
              if(selected.contains(team.id))...[
                const Divider(height:22),
                const Text('GROUP ROLE POLICY',style:TextStyle(
                  color:cyMuted,fontSize:10,fontWeight:FontWeight.w900)),
                DropdownButtonFormField<String>(
                  key:ValueKey('group_team_role_${team.id}'),
                  initialValue:roles[team.id]??'auto',
                  isExpanded:true,
                  decoration:const InputDecoration(
                    helperText:'Choose one Team Leader in Users & roles.',helperMaxLines:2),
                  items:const [
                    DropdownMenuItem(value:'auto',child:Text('Registered engineers and members',overflow:TextOverflow.ellipsis)),
                    DropdownMenuItem(value:'member',child:Text('All Members')),
                    DropdownMenuItem(value:'engineer',child:Text('All Engineers')),
                  ],
                  onChanged:(v)=>setState(()=>roles[team.id]=v??'auto'),
                ),
                const SizedBox(height:9),
                Row(children:[
                  Expanded(child:Text('Assigned: ${dates[team.id]??dayKey(DateTime.now())}',
                    style:const TextStyle(fontSize:11,color:cyMuted))),
                  OutlinedButton.icon(
                    onPressed:()=>chooseDate(team.id),
                    icon:const Icon(Icons.calendar_month_rounded,size:16),
                    label:const Text('Change date'))
                ]),
              ]
            ]))),
        if(filtered.isEmpty&&widget.store.teams.isNotEmpty)
          const EmptyPanel(title:'No matching teams',message:'Try another team name.'),
        const SizedBox(height:8),
        const InfoBanner('Linking teams synchronizes the group member list. '
          'Removing a linked team also removes its workers unless another linked '
          'team still includes them. Historical attendance and payroll remain intact.'),
      ])),
      Container(color:Colors.white,padding:const EdgeInsets.fromLTRB(19,12,19,16),
        child:SizedBox(width:double.infinity,child:FilledButton.icon(
          key:const Key('save_assignments'),onPressed:saving?null:_saveTeamSelection,
          icon:saving?const SizedBox(width:18,height:18,
            child:CircularProgressIndicator(strokeWidth:2,color:Colors.white)):
              const Icon(Icons.verified_outlined),
          label:Text(saving?'SAVING...':'SAVE GROUP TEAMS')))),
    ])));
  }
}
