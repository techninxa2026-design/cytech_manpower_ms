import 'package:flutter/material.dart';
import '../core/app_store.dart';
import '../core/production_app_store.dart';
import '../core/cytech_theme.dart';

/// Server-managed workforce users: only a Manpower Admin can mutate accounts.
class UsersCenter extends StatefulWidget {
  const UsersCenter({super.key, required this.store});
  final AppStore store;
  @override State<UsersCenter> createState()=>_UsersCenterState();
}
class _UsersCenterState extends State<UsersCenter> {
  String search='';
  bool busy=false;
  AppStore get store=>widget.store;
  ProductionAppStore? get production=>
    store is ProductionAppStore ? store as ProductionAppStore : null;
  static const roles=<String,String>{
    'member':'Member','supervisor':'Supervisor / Team Leader','engineer':'Engineer'
  };
  Future<void> save(Future<void> Function() operation) async {
    if(busy)return;
    setState(()=>busy=true);
    try{
      await operation();
      if(mounted){
        Navigator.of(context).pop();
        toast(context,'Changes saved to Cytech Server.');
      }
    }catch(e){if(mounted)toast(context,'Save failed: $e');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Widget roleDropdown(String role,ValueChanged<String?> change,{bool allowLeader=true,bool allowEngineer=true})=>
    DropdownButtonFormField<String>(
      isExpanded:true,initialValue:roles.containsKey(role)?role:'member',
      decoration:const InputDecoration(labelText:'Workforce role'),
      items:roles.entries.map((entry)=>DropdownMenuItem(
        value:entry.key,enabled:(allowLeader||entry.key!='supervisor')&&(allowEngineer||entry.key!='engineer'),
        child:Text(entry.value,overflow:TextOverflow.ellipsis))).toList(),
      onChanged:change);
  Future<void> edit(Person person) async {
    final name=TextEditingController(text:person.name);
    final username=TextEditingController(text:person.username);
    final password=TextEditingController();
    final wage=TextEditingController(text:person.hourlyRate?.toString()??'');
    var role=person.requestedRole,active=person.isActive;
    try{
      await showModalBottomSheet<void>(context:context,useSafeArea:true,
        isScrollControlled:true,showDragHandle:true,backgroundColor:cyCanvas,
        builder:(sheet)=>StatefulBuilder(builder:(sheet,update)=>
          SingleChildScrollView(padding:EdgeInsets.fromLTRB(20,12,20,
            MediaQuery.of(sheet).viewInsets.bottom+25),
            child:Column(mainAxisSize:MainAxisSize.min,
              crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              const Text('Manage user',style:TextStyle(fontSize:23,
                fontWeight:FontWeight.w900,color:cyNavy)),
              const SizedBox(height:15),
              TextField(controller:name,decoration:const InputDecoration(labelText:'Full name')),
              const SizedBox(height:11),
              TextField(controller:username,decoration:const InputDecoration(labelText:'Username')),
              const SizedBox(height:11),
              roleDropdown(role,(v){if(v!=null)update(()=>role=v);}),
              const SizedBox(height:11),
              TextField(controller:wage,
                keyboardType:const TextInputType.numberWithOptions(decimal:true),
                decoration:const InputDecoration(labelText:'Hourly wage (BDT)',hintText:'Optional')),
              const SizedBox(height:11),
              TextField(controller:password,obscureText:true,
                decoration:const InputDecoration(labelText:'Reset password (optional)')),
              const SizedBox(height:10),
              SwitchListTile.adaptive(title:const Text('Account enabled'),
                subtitle:const Text('Disable account to block future sign-in.'),
                value:active,
                onChanged:person.id==store.currentUserId?null:(v)=>update(()=>active=v)),
              const InfoBanner('Requested role is not an approved group role. '
                'Use Assign role to approve access for a specific team.',
                color:cyNavy),
              const SizedBox(height:14),
              FilledButton(
                onPressed:busy||production==null?null:()async{
                  final rate=wage.text.trim().isEmpty?null:double.tryParse(wage.text.trim());
                  if(name.text.trim().length<2||username.text.trim().length<3||
                    (wage.text.trim().isNotEmpty&&rate==null)||
                    (rate!=null&&(rate<0||rate>1000000))||
                    (password.text.isNotEmpty&&password.text.length<8)){
                    toast(sheet,'Invalid name, username, password or wage.');return;
                  }
                  await save(()=>production!.manageUserRemote(
                    id:person.id,name:name.text.trim(),username:username.text.trim(),
                    requestedRole:role,active:active,
                    hourlyRate:rate,password:password.text));
                },
                child:Text(busy?'SAVING…':'SAVE USER'),
              ),
            ]))),
      );
    }finally{name.dispose();username.dispose();password.dispose();wage.dispose();}
  }
  Future<void> assign(Person person) async {
    if(store.teams.isEmpty||store.groups.isEmpty){
      toast(context,'Create a team and group before assigning a user.');return;
    }
    String? team;
    WorkGroup? group;
    final preferred=roles.containsKey(person.requestedRole)?person.requestedRole:'member';
    var role=preferred;
    List<CrewTeam> choices(WorkGroup? selected){
      if(selected==null)return [];
      if(selected.teamAssignments.isEmpty)return store.teams;
      final ids=selected.teamAssignments.map((l)=>l.teamId).toSet();
      return store.teams.where((t)=>ids.contains(t.id)).toList();
    }
    String? blocked;
    bool engineerTaken=false;
    String? saveError;
    var savingRole=false;
    void pickTeam(String? id){
      team=id;
      final selected=group;
      final current=selected==null?'':store.roomRole(selected,
        selected.teamAssignments.isEmpty?null:id,person.id);
      saveError=null;
      blocked=id==null?null:store.leadershipConflict(person.id,id,groupId:selected?.id);
      final assigned=store.teams.where((t)=>t.id==id).firstOrNull?.responsibleEngineerId;
      engineerTaken=assigned!=null&&assigned!=person.id;
      role=roles.containsKey(current)?current:preferred;
      if(engineerTaken&&role=='engineer')role='member';
      if(blocked!=null&&role=='supervisor')role='member';
    }
    await showModalBottomSheet<void>(context:context,useSafeArea:true,
      isScrollControlled:true,showDragHandle:true,backgroundColor:cyCanvas,
      builder:(sheet)=>StatefulBuilder(builder:(sheet,update)=>
        SingleChildScrollView(padding:EdgeInsets.fromLTRB(20,12,20,
          MediaQuery.of(sheet).viewInsets.bottom+25),
          child:Column(mainAxisSize:MainAxisSize.min,
            crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            const Text('Assign a team role',style:TextStyle(
              fontSize:23,fontWeight:FontWeight.w900,color:cyNavy)),
            const SizedBox(height:7),
            Text(person.name,style:const TextStyle(color:cyMuted)),
            const SizedBox(height:15),
            DropdownButtonFormField<String>(
              key:const ValueKey('assign_group'),isExpanded:true,
              initialValue:group?.id,decoration:const InputDecoration(labelText:'Group'),
              items:store.groups.map((g)=>DropdownMenuItem(value:g.id,
                child:Text(g.name,overflow:TextOverflow.ellipsis))).toList(),
              onChanged:savingRole?null:(v){if(v!=null)update((){
                group=store.group(v);
                final teams=choices(group);
                pickTeam(teams.length==1?teams.single.id:null);
              });}),
            const SizedBox(height:11),
            DropdownButtonFormField<String>(
              key:ValueKey(group?.id),isExpanded:true,
              initialValue:team,decoration:const InputDecoration(labelText:'Team'),
              items:choices(group).map((t)=>DropdownMenuItem(value:t.id,
                child:Text(t.name,overflow:TextOverflow.ellipsis))).toList(),
              onChanged:group==null||savingRole?null:(v)=>update(()=>pickTeam(v))),
            const SizedBox(height:11),
            if(team!=null)KeyedSubtree(
              key:ValueKey([group?.id,team,blocked,engineerTaken,role].join('/')),
              child:roleDropdown(role,(v){if(v!=null)update((){
                role=v;saveError=null;
              });},allowLeader:blocked==null,allowEngineer:!engineerTaken)),
            const SizedBox(height:14),
            if(engineerTaken)const InfoBanner(
              'This team already has an engineer. You can change the engineer in Teams.',color:cyNavy),
            InfoBanner(saveError??blocked??'Each person can lead one team across all groups. '
              'To transfer leadership, change the current leader to Member first.',
              color:blocked==null&&saveError==null?cyNavy:const Color(0xFF963E13)),
            const SizedBox(height:14),
            FilledButton(onPressed:savingRole||production==null||team==null||group==null?null:()async{
              update((){savingRole=true;saveError=null;});
              try{
                await production!.assignUserRemote(
                  userId:person.id,teamId:team!,groupId:group!.id,role:role);
                if(sheet.mounted)Navigator.of(sheet).pop();
                if(mounted)toast(context,'Team role saved.');
              }catch(error){
                if(sheet.mounted)update((){
                  savingRole=false;
                  pickTeam(team);
                  saveError=error.toString();
                });
              }
            },child:Text(savingRole?'SAVING…':'SAVE TEAM ROLE')),
          ]))),
    );
  }
  Future<void> deletePerson(Person person) async {
    if(!store.isAdmin || production==null || person.isAdmin ||
        person.id==store.currentUserId)return;
    final confirm=TextEditingController();
    try{
      final accepted=await showDialog<bool>(context:context,
        builder:(dialogContext)=>StatefulBuilder(builder:(dialogContext,update)=>
          AlertDialog(
            title:const Row(children:[
              Icon(Icons.warning_amber_rounded,color:Color(0xFFB82926)),
              SizedBox(width:9),
              Expanded(child:Text('Permanently delete this account?',style:TextStyle(
                fontWeight:FontWeight.w900,color:cyNavy))),
            ]),
            content:SingleChildScrollView(child:Column(
              mainAxisSize:MainAxisSize.min,
              crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text('Permanently delete '+person.name+' from the database and free the username '+person.username+'?',
                style:const TextStyle(fontWeight:FontWeight.w700,color:cyNavy)),
              const SizedBox(height:12),
              const Text('This removes the account, sign-in sessions, team/group '
                'assignments and notification access. Web and Android sign-in '
                'will stop. Historical attendance, payroll, approvals and Work '
                'Permits remain as business records. This cannot be undone.',
                style:TextStyle(color:cyMuted,fontSize:12,height:1.5)),
              const SizedBox(height:15),
              Text('Type the username to confirm: '+person.username,
                style:const TextStyle(color:cyNavy,fontSize:12,
                  fontWeight:FontWeight.w800)),
              const SizedBox(height:8),
              TextField(controller:confirm,autocorrect:false,
                enableSuggestions:false,onChanged:(_)=>update((){}),
                decoration:const InputDecoration(
                  hintText:'Enter exact username',isDense:true)),
            ])),
            actions:[
              TextButton(onPressed:()=>Navigator.pop(dialogContext,false),
                child:const Text('CANCEL')),
              FilledButton(
                style:FilledButton.styleFrom(backgroundColor:const Color(0xFFB82926)),
                onPressed:confirm.text.trim().toLowerCase()==person.username.toLowerCase()
                  ? ()=>Navigator.pop(dialogContext,true):null,
                child:const Text('DELETE PERMANENTLY')),
            ],
          ),
        ),
      );
      if(accepted!=true || !mounted)return;
      setState(()=>busy=true);
      try{
        await production!.deleteUserRemote(person.id);
        if(mounted)toast(context,'User permanently deleted. Username is available.');
      }catch(e){
        if(mounted)toast(context,'Unable to delete user: $e');
      }finally{
        if(mounted)setState(()=>busy=false);
      }
    }finally{confirm.dispose();}
  }

  Future<void> create() async {
    final name=TextEditingController();
    final username=TextEditingController();
    final password=TextEditingController();
    final wage=TextEditingController();
    var role='member';
    try{
      await showModalBottomSheet<void>(context:context,useSafeArea:true,
        isScrollControlled:true,showDragHandle:true,backgroundColor:cyCanvas,
        builder:(sheet)=>StatefulBuilder(builder:(sheet,update)=>
          SingleChildScrollView(padding:EdgeInsets.fromLTRB(20,12,20,
            MediaQuery.of(sheet).viewInsets.bottom+25),
            child:Column(mainAxisSize:MainAxisSize.min,
              crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              const Text('Create worker',style:TextStyle(fontSize:23,
                fontWeight:FontWeight.w900,color:cyNavy)),
              const SizedBox(height:14),
              TextField(controller:name,decoration:const InputDecoration(labelText:'Full name')),
              const SizedBox(height:11),
              TextField(controller:username,decoration:const InputDecoration(labelText:'Username')),
              const SizedBox(height:11),
              TextField(controller:password,obscureText:true,
                decoration:const InputDecoration(labelText:'Initial password')),
              const SizedBox(height:11),
              roleDropdown(role,(v){if(v!=null)update(()=>role=v);}),
              const SizedBox(height:11),
              TextField(controller:wage,
                keyboardType:const TextInputType.numberWithOptions(decimal:true),
                decoration:const InputDecoration(labelText:'Hourly wage (BDT)')),
              const SizedBox(height:17),
              FilledButton(onPressed:busy||production==null?null:()async{
                final rate=double.tryParse(wage.text.trim());
                if(name.text.trim().length<2||username.text.trim().length<3||
                  password.text.length<8||rate==null||rate<0||rate>1000000){
                  toast(sheet,'Full name, username, password (8+ chars) and valid wage required.');
                  return;
                }
                await save(()async{
                  await production!.registerWorkerRemote(
                    name:name.text.trim(),username:username.text.trim(),
                    password:password.text,hourlyRate:rate,requestedRole:role);
                });
              },child:Text(busy?'CREATING…':'CREATE WORKER')),
            ]))),
      );
    }finally{name.dispose();username.dispose();password.dispose();wage.dispose();}
  }
  @override Widget build(BuildContext context) {
    if(!store.isAdmin)return const Center(child:Text('Admin access required.'));
    final term=search.trim().toLowerCase();
    final sections=<String,List<Person>>{'Engineers':[],'Workers':[],'Administrators':[]};
    for(final person in store.people){
      final category=person.isAdmin?'Administrators':store.isEngineerProfile(person)?'Engineers':'Workers';
      final tags=[person.name,person.username,category,roles[person.requestedRole]??person.requestedRole,
        if(person.isDeleted)'removed legacy account',
        for(final team in store.teams)if(team.memberIds.contains(person.id))team.name,
        for(final g in store.groups)if(g.roleOf(person.id).isNotEmpty)
          [g.name,roles[g.roleOf(person.id)]].join(' ')];
      if(tags.join(' ').toLowerCase().contains(term))sections[category]!.add(person);
    }
    for(final list in sections.values){
      list.sort((a,b)=>a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }
    final assigned=store.groups.expand((g)=>g.members.map((m)=>m.personId)).toSet();
    return ListView(padding:const EdgeInsets.fromLTRB(16,6,16,120),children:[
      Container(padding:const EdgeInsets.all(21),
        decoration:BoxDecoration(gradient:const LinearGradient(
          colors:[cyNavy,Color(0xFF1B4A64)]),
          borderRadius:BorderRadius.circular(21)),child:Column(
          crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('WORKFORCE DIRECTORY',style:TextStyle(color:cyOrange,
            fontSize:10,fontWeight:FontWeight.w900,letterSpacing:1.2)),
          const SizedBox(height:9),
          const Text('Users & roles',style:TextStyle(
            color:Colors.white,fontSize:27,fontWeight:FontWeight.w900)),
          const SizedBox(height:12),
          const Text('Manage accounts registered on web or Android. Group '
            'permissions become active only after approval.',
            style:TextStyle(color:Color(0xFFC5D5E0),height:1.6)),
          const SizedBox(height:15),
          Wrap(spacing:7,runSpacing:7,children:[
            StatusPill(store.people.length.toString()+' ACCOUNTS',
              tint:Colors.white,background:const Color(0xFF29485E)),
            StatusPill(store.people.where((p)=>p.isActive&&!p.isDeleted).length.toString()+' ACTIVE',
              tint:Colors.white,background:const Color(0xFF25634C)),
            StatusPill(store.people.where((p)=>!p.isDeleted&&!p.isAdmin&&!assigned.contains(p.id))
              .length.toString()+' PENDING',
              tint:Colors.white,background:const Color(0xFF71502D)),
            StatusPill(store.people.where((p)=>p.isDeleted).length.toString()+' LEGACY REMOVED',
              tint:Colors.white,background:const Color(0xFF713A3A)),
          ]),
        ])),
      const SizedBox(height:13),
      FilledButton.icon(onPressed:busy||production==null?null:create,
        icon:const Icon(Icons.person_add_alt_1_rounded),
        label:const Text('REGISTER WORKER')),
      const SizedBox(height:14),
      TextField(onChanged:(v)=>setState(()=>search=v),
        decoration:const InputDecoration(prefixIcon:Icon(Icons.search),
          hintText:'Name, username, team or role')),
      const SizedBox(height:14),
      if(sections.values.every((list)=>list.isEmpty))const CyCard(child:Text('No users found.')),
      for(final section in sections.entries.where((e)=>e.value.isNotEmpty))...[
        Padding(padding:const EdgeInsets.only(top:12,bottom:12),child:Row(children:[
          Semantics(header:true,child:Text(section.key,key:ValueKey(section.key),
            style:const TextStyle(fontSize:18,fontWeight:FontWeight.w800,color:cyNavy))),
          const SizedBox(width:10),
          StatusPill(section.value.length.toString(),
            tint:section.key=='Engineers'?const Color(0xFF095F58):cyNavy,
            background:section.key=='Engineers'?const Color(0xFFDCF3ED):const Color(0xFFE1EAF3)),
          const SizedBox(width:10),const Expanded(child:Divider()),
        ])),
      for(final person in section.value)Padding(key:ValueKey('account_'+person.id),padding:const EdgeInsets.only(bottom:11),
        child:CyCard(child:Column(crossAxisAlignment:CrossAxisAlignment.start,
          children:[
          Row(children:[
            PersonAvatar(person,size:44),const SizedBox(width:10),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,
              children:[
              Text(person.name,style:const TextStyle(color:cyNavy,
                fontSize:14,fontWeight:FontWeight.w900)),
              Text(person.username,style:const TextStyle(color:cyMuted,fontSize:11))
            ])),
            StatusPill(person.isDeleted?'REMOVED':person.isActive?'ACTIVE':'DISABLED',
              tint:person.isActive&&!person.isDeleted
                ?const Color(0xFF087D53):const Color(0xFFAF3232),
              background:person.isActive&&!person.isDeleted
                ?const Color(0xFFE4F7E9):const Color(0xFFFFE7E7))
          ]),
          const SizedBox(height:10),
          Wrap(spacing:6,runSpacing:6,children:[
            StatusPill(person.isAdmin?'MANPOWER ADMIN':
              'REQUESTED · '+(roles[person.requestedRole]??person.requestedRole).toUpperCase()),
            if(!person.isAdmin&&!assigned.contains(person.id))
              const StatusPill('AWAITING ASSIGNMENT',
                tint:Color(0xFF8C5B18),background:Color(0xFFFFF0D6))
          ]),
          for(final group in store.groups.where((g)=>g.members.any((m)=>m.personId==person.id)))...[
            if(group.teamAssignments.isEmpty)
              Padding(padding:const EdgeInsets.only(top:7),
                child:Text([group.name,roles[group.roleOf(person.id)]].join(' · '),
                  style:const TextStyle(color:cyMuted,fontSize:11))),
            for(final link in group.teamAssignments.where((l)=>
                store.roomRole(group,l.teamId,person.id).isNotEmpty))
              Padding(padding:const EdgeInsets.only(top:7),
                child:Text([group.name,store.team(link.teamId).name,
                  roles[store.roomRole(group,link.teamId,person.id)]].join(' · '),
                  style:const TextStyle(color:cyMuted,fontSize:11))),
          ],
          if(person.isAdmin&&person.id!=store.currentUserId)
            const Padding(padding:EdgeInsets.only(top:10),
              child:Text('Other administrator accounts are protected. '
                'Only the corporate admin can change global access.',
                style:TextStyle(fontSize:11,color:cyMuted,height:1.5))),
          if(person.isDeleted)const Padding(padding:EdgeInsets.only(top:10),
            child:InfoBanner('This legacy account still occupies its username. '
              'Permanently delete it here to release that username.',
              color:Color(0xFF9F332C))),
          if(!person.isDeleted)const Divider(height:23),
          if(!person.isDeleted)Row(children:[
            Expanded(child:OutlinedButton.icon(
              onPressed:busy||production==null||
                (person.isAdmin&&person.id!=store.currentUserId)
                  ? null : ()=>edit(person),
              icon:const Icon(Icons.manage_accounts_outlined,size:16),
              label:const Text('EDIT'))),
            const SizedBox(width:9),
            Expanded(child:FilledButton.tonalIcon(
              onPressed:busy||production==null||!person.isActive||person.isDeleted||
                person.isAdmin?null:()=>assign(person),
              icon:const Icon(Icons.verified_user_outlined,size:16),
              label:const Text('ASSIGN ROLE'))),
          ]),
          if(!person.isAdmin&&person.id!=store.currentUserId)
            Align(alignment:Alignment.centerRight,child:TextButton.icon(
              onPressed:busy||production==null?null:()=>deletePerson(person),
              icon:const Icon(Icons.delete_outline_rounded,size:17),
              style:TextButton.styleFrom(foregroundColor:const Color(0xFFB82926)),
              label:const Text('Permanently delete'))),
        ]))),
      ],
    ]);
  }
}
