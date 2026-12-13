import 'package:flutter/material.dart';
import '../core/app_store.dart';
import '../core/production_app_store.dart';
import '../core/cytech_theme.dart';

// Displays only records returned from the authenticated, role-scoped API.
// Another Engineer's home company and worksite never enter this client view.
class PermanentWorkCenter extends StatefulWidget {
  const PermanentWorkCenter({super.key,required this.store});
  final AppStore store;
  @override State<PermanentWorkCenter> createState()=>_PermanentWorkCenterState();
}

class _PermanentWorkCenterState extends State<PermanentWorkCenter> {
  List<Map<String,dynamic>> permanent=[];
  List<Map<String,dynamic>> requests=[];
  bool loading=false;
  String? error;

  @override void initState(){super.initState();_load();}
  Future<void> _load() async {
    if(widget.store is! ProductionAppStore){
      setState(()=>error='Sign in to the connected Cytech Manpower service.');
      return;
    }
    if(loading)return;
    setState((){loading=true;error=null;});
    try {
      final payload=await (widget.store as ProductionAppStore).loadPermanentWorkRemote();
      if(!mounted)return;
      setState((){
        permanent=(payload['permanent'] as List? ?? [])
          .map((e)=>Map<String,dynamic>.from(e as Map)).toList();
        requests=(payload['requests'] as List? ?? [])
          .map((e)=>Map<String,dynamic>.from(e as Map)).toList();
      });
    } catch(e){if(mounted)setState(()=>error='Unable to load work permissions: $e');}
    finally{if(mounted)setState(()=>loading=false);}
  }

  Future<void> _decide(String id,bool approve) async {
    try {
      await (widget.store as ProductionAppStore)
        .reviewPermanentRequestRemote(id,approve:approve);
      if(mounted)toast(context,approve?'One-time assignment approved':'Request rejected');
      await _load();
    }catch(e){if(mounted)toast(context,e.toString());}
  }

  Future<void> _release(Map<String,dynamic> item) async {
    final confirmed=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
      title:const Text('Remove permanent status?'),
      content:const Text('This worker will be free for other work assignments. '
        'Pending permissions for this Engineer will be invalidated.'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Release worker'))
      ]));
    if(confirmed!=true||!mounted)return;
    try {
      await (widget.store as ProductionAppStore).setPermanentWorkerRemote(
        workerId:item['workerId'].toString(),company:item['company'].toString(),
        location:item['location'].toString(),active:false);
      if(mounted)toast(context,'Permanent status removed');
      await _load();
    }catch(e){if(mounted)toast(context,e.toString());}
  }

  @override Widget build(BuildContext context) {
    final store=widget.store;
    if(!store.canPublishWorkNotice)return const Scaffold(body:Center(
      child:Text('Engineer, Supervisor or Admin access required.')));
    return Scaffold(appBar:AppBar(title:const Text('Permanent workforce')),
      body:RefreshIndicator(onRefresh:_load,child:ListView(
        physics:const AlwaysScrollableScrollPhysics(),
        padding:const EdgeInsets.fromLTRB(17,12,17,35),children:[
        CyCard(color:cyNavy,child:const Column(
          crossAxisAlignment:CrossAxisAlignment.start,children:[
          Icon(Icons.verified_user_rounded,color:cyOrange,size:30),
          SizedBox(height:9),
          Text('Protect your permanent crew.',style:TextStyle(color:Colors.white,
            fontSize:21,fontWeight:FontWeight.w900)),
          SizedBox(height:7),
          Text('Another publisher requesting different company or site work requires a '
            'single-use approval from the owning Engineer before booking. '
            'The approval is bound to the exact worker, location and date.',
            style:TextStyle(color:Color(0xFFCBDBE3),fontSize:12,height:1.5))
        ])),
        if(loading)const Padding(padding:EdgeInsets.symmetric(vertical:12),
          child:LinearProgressIndicator()),
        if(error!=null)Padding(padding:const EdgeInsets.symmetric(vertical:10),
          child:Text(error!,style:const TextStyle(color:Colors.red))),
        const SizedBox(height:12),
        if(store.hasEngineerRole || store.isAdmin)...[
          SectionTitle(store.isAdmin?'Permanent workers (audit)':'My permanent workers',
            action:permanent.length.toString()+' ACTIVE'),
          if(permanent.isEmpty)const EmptyPanel(title:'No permanent workers yet',
            message:'Select workers and enable Make permanent in a new work notice.'),
          for(final item in permanent)Padding(
            padding:const EdgeInsets.only(bottom:9),child:CyCard(child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              Row(children:[
                const Icon(Icons.engineering_rounded,color:cyOrange),
                const SizedBox(width:9),
                Expanded(child:Text(item['workerName']?.toString()??'Worker',
                  style:const TextStyle(fontWeight:FontWeight.w900,color:cyNavy,fontSize:15))),
                const StatusPill('PERMANENT'),
              ]),
              const SizedBox(height:6),
              Text(item['teamName']?.toString()??item['company']?.toString()??'',
                style:const TextStyle(fontWeight:FontWeight.w700)),
              if(item['teamId']==null)
                Text(item['location']?.toString()??'',
                  style:const TextStyle(color:cyMuted,fontSize:12))
              else const Text('Permanent is managed by Admin in Edit Team.',
                style:TextStyle(fontSize:11,color:cyMuted)),
              if(item['teamId']==null&&store.hasEngineerRole&&!store.isAdmin)Align(
                alignment:Alignment.centerRight,
                child:TextButton.icon(key:ValueKey('release_permanent_${item['workerId']}'),
                  onPressed:()=>_release(item),icon:const Icon(Icons.lock_open_outlined),
                  label:const Text('Remove permanent'))),
            ]))),
        ],
        const SizedBox(height:13),
        SectionTitle('Site approval requests',action:requests.where((r)=>r['status']=='pending').length.toString()+' PENDING'),
        if(requests.isEmpty)const EmptyPanel(title:'No outside-site requests',
          message:'Use Request Engineer approval in the work notice editor when needed.'),
        for(final item in requests)Padding(
          padding:const EdgeInsets.only(bottom:9),child:CyCard(child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              Row(children:[
                Expanded(child:Text(item['workerName']?.toString()??'Worker',
                  style:const TextStyle(color:cyNavy,fontWeight:FontWeight.w900,fontSize:14))),
                StatusPill((item['status']?.toString()??'pending').toUpperCase()),
              ]),
              const SizedBox(height:7),
              Text(item['company']?.toString()??'',style:const TextStyle(fontWeight:FontWeight.w700)),
              Text(item['location']?.toString()??'',style:const TextStyle(color:cyMuted)),
              Text('Work date: ${item['date']} · Requested by ${item['requesterName']}',
                style:const TextStyle(fontSize:11,color:cyMuted)),
              if(item['canReview']==true)...[
                const SizedBox(height:10),
                Row(children:[
                  Expanded(child:FilledButton(
                    key:ValueKey('approve_permanent_${item['id']}'),
                    onPressed:()=>_decide(item['id'].toString(),true),
                    child:const Text('APPROVE ONCE'))),
                  const SizedBox(width:8),
                  TextButton(onPressed:()=>_decide(item['id'].toString(),false),
                    child:const Text('Reject')),
                ])
              ],
            ]))),
      ])));
  }
}
