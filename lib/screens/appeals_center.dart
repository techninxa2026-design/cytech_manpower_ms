import 'package:flutter/material.dart';
import '../core/app_store.dart';
import '../core/production_app_store.dart';
import '../core/cytech_theme.dart';

const appealReasons=<String,String>{
  'illness':'Illness / sick leave',
  'family_emergency':'Family emergency',
  'urgent_personal':'Urgent personal matter',
  'medical_appointment':'Medical appointment',
  'transport_issue':'Transport disruption',
  'other':'Other reason',
};

String appealStateText(String value)=>switch(value){
  'pending_engineer'=>'Awaiting Engineer',
  'pending_admin'=>'Awaiting Admin',
  'approved'=>'Fully approved',
  'rejected'=>'Rejected',
  'cancelled'=>'Cancelled',
  _=>'Unknown',
};

class AppealsHomeCard extends StatefulWidget {
  const AppealsHomeCard({super.key,required this.store,required this.onOpen});
  final AppStore store;
  final VoidCallback onOpen;
  @override State<AppealsHomeCard> createState()=>_AppealsHomeCardState();
}
class _AppealsHomeCardState extends State<AppealsHomeCard>{
  int pending=0;
  bool loading=false;
  @override void initState(){
    super.initState();
    widget.store.addListener(_onStoreChanged);
    _load();
  }
  void _onStoreChanged(){
    if(widget.store.signedIn && widget.store.canViewAppeals && !loading){
      _load();
    }
  }
  @override void didUpdateWidget(covariant AppealsHomeCard oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.store!=widget.store){
      oldWidget.store.removeListener(_onStoreChanged);
      widget.store.addListener(_onStoreChanged);
      _load();
    }
  }
  @override void dispose(){
    widget.store.removeListener(_onStoreChanged);
    super.dispose();
  }
  Future<void> _load() async {
    if(loading || widget.store is! ProductionAppStore || !widget.store.signedIn)return;
    if(mounted)setState(()=>loading=true);
    try{
      final items=await (widget.store as ProductionAppStore).loadAppealsRemote();
      if(!mounted)return;
      setState((){
        pending=items.where((a)=>widget.store.isAdmin
          ? a['canAdminReview']==true
          : widget.store.hasEngineerRole
            ? a['canEngineerReview']==true
            : a['memberId']==widget.store.currentUserId &&
              (a['status']=='pending_engineer'||a['status']=='pending_admin')
        ).length;
      });
    }catch(_){/* The inbox shows a retryable error; do not hide the entry point. */}
    finally{if(mounted)setState(()=>loading=false);}
  }
  @override Widget build(BuildContext context){
    final store=widget.store;
    if(!store.canViewAppeals)return const SizedBox.shrink();
    return Padding(padding:const EdgeInsets.only(bottom:17),
      child:CyCard(color:cyNavy,child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[
            const Icon(Icons.mark_email_unread_outlined,color:cyOrange,size:24),
            const SizedBox(width:9),
            Expanded(child:Text(store.isAdmin?'APPEALS · FINAL APPROVAL':
              store.hasEngineerRole?'MEMBER APPEALS · ENGINEER REVIEW':
              'MEMBER SELF-SERVICE · APPEAL',
              style:const TextStyle(color:Colors.white,fontSize:11,fontWeight:FontWeight.w900))),
            if(pending>0)StatusPill(pending.toString()+' PENDING',
              background:cyOrangeSoft,tint:cyOrange),
          ]),
          const SizedBox(height:12),
          Text(store.canAppeal?'Need to request leave or report an urgency?':
            pending>0?'There are member appeals awaiting review.':
              'Review member appeals and decision history.',
            style:const TextStyle(color:Colors.white,fontSize:15,
              fontWeight:FontWeight.w900)),
          const SizedBox(height:7),
          Text(store.canAppeal?
              'Select a reason and date. Both Engineer and Admin must approve.':
              'A first-stage Engineer approval is not a final Admin approval.',
            style:const TextStyle(color:Color(0xFFB6CFDE),fontSize:11,height:1.5)),
          const SizedBox(height:13),
          Row(children:[
            Expanded(child:OutlinedButton(
              onPressed:widget.onOpen,
              style:OutlinedButton.styleFrom(foregroundColor:Colors.white,
                side:const BorderSide(color:Color(0xFF7390A4))),
              child:Text(store.canAppeal?'MY APPEALS':'REVIEW APPEALS'))),
            if(store.canAppeal)...[
              const SizedBox(width:9),
              Expanded(child:FilledButton.icon(
                onPressed:()async{
                  final submitted=await showDialog<bool>(
                    context:context,builder:(_)=>AppealFormDialog(store:store));
                  if(submitted==true){await _load();widget.onOpen();}
                },
                icon:const Icon(Icons.add_rounded,size:17),
                label:const Text('NEW APPEAL'))),
            ],
            if(loading)const Padding(padding:EdgeInsets.only(left:9),
              child:SizedBox(width:16,height:16,child:CircularProgressIndicator(strokeWidth:2))),
          ]),
        ])));
  }
}

class AppealsCenter extends StatefulWidget {
  const AppealsCenter({super.key,required this.store});
  final AppStore store;
  @override State<AppealsCenter> createState()=>_AppealsCenterState();
}
class _AppealsCenterState extends State<AppealsCenter>{
  List<Map<String,dynamic>> appeals=[];
  bool loading=false;
  String? error;
  @override void initState(){super.initState();_load();}
  Future<void> _load()async {
    if(widget.store is! ProductionAppStore){
      if(mounted)setState(()=>error='Appeals require the connected Cytech API.');
      return;
    }
    setState((){loading=true;error=null;});
    try{
      final list=await (widget.store as ProductionAppStore).loadAppealsRemote();
      if(mounted)setState(()=>appeals=list);
    }catch(e){if(mounted)setState(()=>error='Could not load appeals: $e');}
    finally{if(mounted)setState(()=>loading=false);}
  }
  Future<void> _create()async{
    final done=await showDialog<bool>(context:context,
      builder:(_)=>AppealFormDialog(store:widget.store));
    if(done==true)await _load();
  }
  Future<void> _action(Map<String,dynamic> item,String operation,{bool? approve})async{
    final wording=operation=='cancel'?'Cancel this appeal?':
      approve==true?'Approve at '+operation+' stage?':'Reject this appeal?';
    final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(wording),
      content:const Text('This decision is recorded in the shared Cytech system.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Back')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirm'))]));
    if(confirmed!=true||!mounted)return;
    final store=widget.store;
    if(store is! ProductionAppStore)return;
    try{
      if(operation=='cancel')await store.cancelAppealRemote(item['id'].toString());
      else await store.decideAppealRemote(item['id'].toString(),
        stage:operation,approve:approve==true);
      if(mounted)toast(context,'Appeal updated on the server.');
      await _load();
    }catch(e){if(mounted)toast(context,'Could not update appeal: $e');}
  }
  @override Widget build(BuildContext context){
    final store=widget.store;
    final own=store.canAppeal;
    return RefreshIndicator(onRefresh:_load,child:ListView(
      padding:const EdgeInsets.fromLTRB(18,8,18,120),children:[
        CyCard(color:cyNavy,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('WORKFORCE / APPEALS',style:TextStyle(color:cyOrange,
            fontSize:10,fontWeight:FontWeight.w900,letterSpacing:1.4)),
          const SizedBox(height:9),
          Text(store.isAdmin?'Final approval & audit':
            store.hasEngineerRole?'Engineer appeal reviews':'My appeal requests',
            style:const TextStyle(color:Colors.white,fontSize:23,fontWeight:FontWeight.w900)),
          const SizedBox(height:8),
          const Text('Every appeal requires Engineer approval and then Admin approval. '
            'A rejection or cancellation ends the request.',
            style:TextStyle(color:Color(0xFFBED0DD),fontSize:12,height:1.6)),
        ])),
        const SizedBox(height:13),
        if(own)FilledButton.icon(
          key:const Key('new_appeal_button'),
          onPressed:_create,icon:const Icon(Icons.add_rounded),
          label:const Text('SUBMIT APPEAL')),
        Row(children:[
          Expanded(child:SectionTitle('Appeal history',action:appeals.length.toString()+' REQUESTS')),
          IconButton(onPressed:_load,tooltip:'Refresh appeals',
            icon:const Icon(Icons.refresh_rounded)),
        ]),
        if(loading)const LinearProgressIndicator(),
        if(error!=null)CyCard(child:Column(children:[
          Text(error!,style:const TextStyle(color:Colors.red)),
          TextButton(onPressed:_load,child:const Text('Retry'))
        ])),
        if(!loading&&error==null&&appeals.isEmpty)
          const EmptyPanel(title:'No appeals yet',
            message:'Submitted requests and approvals will appear here.',
            icon:Icons.mark_email_read_outlined),
        for(final a in appeals)Padding(padding:const EdgeInsets.only(bottom:11),
          child:CyCard(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text(a['memberName']?.toString()??'Member',
                  style:const TextStyle(fontSize:14,color:cyNavy,fontWeight:FontWeight.w900)),
                const SizedBox(height:4),
                Text((a['groupName']?.toString()??'Group')+' · '+(a['date']?.toString()??''),
                  style:const TextStyle(color:cyMuted,fontSize:11)),
              ])),
              StatusPill(appealStateText(a['status']?.toString()??''),
                background:a['status']=='approved'?const Color(0xFFDEF6E7):
                  a['status']=='rejected'?const Color(0xFFFFE2E1):cyOrangeSoft,
                tint:a['status']=='approved'?const Color(0xFF137B4D):
                  a['status']=='rejected'?const Color(0xFFB91C1C):cyOrange),
            ]),
            const SizedBox(height:13),
            Text(appealReasons[a['category']]??(a['category']?.toString()??'Other'),
              style:const TextStyle(color:cyNavy,fontSize:13,fontWeight:FontWeight.w900)),
            if((a['explanation']?.toString()??'').trim().isNotEmpty)...[
              const SizedBox(height:6),
              Text(a['explanation'].toString(),style:const TextStyle(
                color:cyMuted,fontSize:12,height:1.5)),
            ],
            const Divider(height:24),
            Row(children:[
              Expanded(child:_decision('ENGINEER',a['engineerDecision']?.toString()??'pending')),
              Expanded(child:_decision('ADMIN',a['adminDecision']?.toString()??'pending')),
            ]),
            if(a['canCancel']==true||a['canEngineerReview']==true||a['canAdminReview']==true)...[
              const SizedBox(height:12),
              Wrap(spacing:8,runSpacing:8,children:[
                if(a['canCancel']==true)OutlinedButton(
                  onPressed:()=>_action(a,'cancel'),child:const Text('Cancel appeal')),
                if(a['canEngineerReview']==true)...[
                  FilledButton(onPressed:()=>_action(a,'engineer',approve:true),
                    child:const Text('Engineer approve')),
                  OutlinedButton(onPressed:()=>_action(a,'engineer',approve:false),
                    child:const Text('Reject')),
                ],
                if(a['canAdminReview']==true)...[
                  FilledButton(onPressed:()=>_action(a,'admin',approve:true),
                    child:const Text('Admin approve')),
                  OutlinedButton(onPressed:()=>_action(a,'admin',approve:false),
                    child:const Text('Reject')),
                ],
              ]),
            ],
          ]))),
      ]));
  }
  Widget _decision(String role,String value)=>Column(crossAxisAlignment:CrossAxisAlignment.start,
    children:[Text(role,style:const TextStyle(color:cyMuted,fontSize:10,fontWeight:FontWeight.w700)),
      const SizedBox(height:4),
      Text(value.toUpperCase(),style:TextStyle(fontSize:11,fontWeight:FontWeight.w900,
        color:value=='approved'?const Color(0xFF137B4D):
          value=='rejected'?const Color(0xFFB91C1C):cyNavy))]);
}

class AppealFormDialog extends StatefulWidget {
  const AppealFormDialog({super.key,required this.store});
  final AppStore store;
  @override State<AppealFormDialog> createState()=>_AppealFormDialogState();
}
class _AppealFormDialogState extends State<AppealFormDialog>{
  late String groupId;
  String category='illness';
  DateTime date=DateTime(DateTime.now().year,DateTime.now().month,DateTime.now().day);
  final details=TextEditingController();
  bool sending=false;
  @override void initState(){
    super.initState();
    final groups=widget.store.visibleGroups.where(
      (g)=>g.roleOf(widget.store.currentUserId)=='member').toList();
    groupId=groups.isEmpty?'':groups.first.id;
  }
  @override void dispose(){details.dispose();super.dispose();}
  Future<void> _chooseDate()async{
    final now=DateTime.now();
    final d=DateTime(now.year,now.month,now.day);
    final result=await showDatePicker(context:context,initialDate:date,
      firstDate:d.subtract(const Duration(days:7)),
      lastDate:d.add(const Duration(days:90)));
    if(result!=null)setState(()=>date=result);
  }
  Future<void> _submit()async{
    if(groupId.isEmpty){toast(context,'Choose an assigned member group.');return;}
    if(category=='other'&&details.text.trim().length<5){
      toast(context,'Explain the other reason in at least 5 characters.');return;
    }
    if(widget.store is! ProductionAppStore){
      toast(context,'Appeals require a connected account.');return;
    }
    setState(()=>sending=true);
    try{
      await (widget.store as ProductionAppStore).submitAppealRemote(
        groupId:groupId,workDate:date,category:category,explanation:details.text);
      if(mounted)Navigator.pop(context,true);
    }catch(e){if(mounted)toast(context,'Appeal not submitted: $e');}
    finally{if(mounted)setState(()=>sending=false);}
  }
  @override Widget build(BuildContext context){
    final groups=widget.store.visibleGroups.where(
      (g)=>g.roleOf(widget.store.currentUserId)=='member').toList();
    return AlertDialog(
      title:const Text('Submit an appeal'),
      content:SingleChildScrollView(child:SizedBox(width:420,child:Column(
        mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('Engineer approval is first. Only Admin approval makes this final.',
            style:TextStyle(color:cyMuted,fontSize:12,height:1.5)),
          const SizedBox(height:12),
          const Text('Group',style:TextStyle(fontWeight:FontWeight.w800)),
          DropdownButtonFormField<String>(key:const Key('appeal_group'),
            initialValue:groupId.isEmpty?null:groupId,
            items:groups.map((g)=>DropdownMenuItem(
              value:g.id,child:Text(g.name,overflow:TextOverflow.ellipsis))).toList(),
            onChanged:sending?null:(v)=>setState(()=>groupId=v??'')),
          const SizedBox(height:10),
          const Text('Work date',style:TextStyle(fontWeight:FontWeight.w800)),
          OutlinedButton.icon(onPressed:sending?null:_chooseDate,
            icon:const Icon(Icons.event_rounded),label:Text(dayKey(date))),
          const SizedBox(height:10),
          const Text('Reason',style:TextStyle(fontWeight:FontWeight.w800)),
          DropdownButtonFormField<String>(
            key:const Key('appeal_reason'),
            initialValue:category,
            items:appealReasons.entries.map((e)=>DropdownMenuItem(
              value:e.key,child:Text(e.value,overflow:TextOverflow.ellipsis))).toList(),
            onChanged:sending?null:(v)=>setState(()=>category=v??'illness'),
            isExpanded:true),
          const SizedBox(height:10),
          TextField(controller:details,maxLines:3,maxLength:1000,
            decoration:InputDecoration(
              labelText:category=='other'?'Explanation (required)':'Additional details (optional)',
              hintText:'Explain briefly without unnecessary sensitive information')),
          const Text('You can cancel while either approval is pending.',
            style:TextStyle(color:cyMuted,fontSize:11)),
        ]))),
      actions:[
        TextButton(onPressed:sending?null:()=>Navigator.pop(context,false),
          child:const Text('Cancel')),
        FilledButton(key:const Key('submit_appeal'),
          onPressed:sending?null:_submit,
          child:Text(sending?'Submitting…':'Submit appeal')),
      ],
    );
  }
}
