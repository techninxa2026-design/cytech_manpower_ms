import 'package:flutter/material.dart';
import '../core/app_store.dart';
import '../core/production_app_store.dart';
import '../core/cytech_theme.dart';

class WorkerAvailabilityCenter extends StatefulWidget {
  const WorkerAvailabilityCenter({super.key,required this.store});
  final AppStore store;
  @override State<WorkerAvailabilityCenter> createState()=>_WorkerAvailabilityCenterState();
}
class _WorkerAvailabilityCenterState extends State<WorkerAvailabilityCenter>{
  DateTime date=DateTime(DateTime.now().year,DateTime.now().month,DateTime.now().day);
  final search=TextEditingController();
  String filter='all';
  List<Map<String,dynamic>> workers=[];
  bool loading=false;
  String? error;
  @override void initState(){super.initState();_load();}
  @override void dispose(){search.dispose();super.dispose();}
  Future<void> _load()async{
    if(widget.store is! ProductionAppStore){
      setState(()=>error='A connected Cytech account is required to check availability.');
      return;
    }
    setState((){loading=true;error=null;});
    try{
      final result=await (widget.store as ProductionAppStore).loadAvailabilityRemote(date);
      if(mounted)setState(()=>workers=result);
    }catch(e){if(mounted)setState(()=>error='Availability could not be loaded: $e');}
    finally{if(mounted)setState(()=>loading=false);}
  }
  Future<void> _chooseDate()async{
    final chosen=await showDatePicker(context:context,initialDate:date,
      firstDate:DateTime(2020),lastDate:DateTime(2100));
    if(chosen!=null){setState(()=>date=chosen);await _load();}
  }
  @override Widget build(BuildContext context){
    if(!widget.store.canViewAvailability)return const Center(
      child:Text('Supervisor, Engineer or Admin role required'));
    final available=workers.where((r)=>r['available']==true).length;
    final booked=workers.length-available;
    final query=search.text.trim().toLowerCase();
    final shown=workers.where((r){
      if(filter=='available'&&r['available']!=true)return false;
      if(filter=='unavailable'&&r['available']==true)return false;
      return (r['name']?.toString()??'').toLowerCase().contains(query);
    }).toList();
    return RefreshIndicator(onRefresh:_load,child:ListView(
      padding:const EdgeInsets.fromLTRB(18,8,18,115),children:[
      CyCard(color:cyNavy,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('WORKFORCE / DAILY PLANNING',
          style:TextStyle(color:cyOrange,fontSize:10,letterSpacing:1.4,fontWeight:FontWeight.w900)),
        const SizedBox(height:9),
        const Text('Who is available?',style:TextStyle(
          color:Colors.white,fontSize:25,fontWeight:FontWeight.w900)),
        const SizedBox(height:8),
        const Text('A work notice reserves the whole selected date. '
          'Other teams\' work details remain private.',
          style:TextStyle(color:Color(0xFFBED0DF),fontSize:12,height:1.6)),
        const SizedBox(height:14),
        OutlinedButton.icon(key:const Key('availability_date'),
          onPressed:_chooseDate,icon:const Icon(Icons.event_rounded),
          style:OutlinedButton.styleFrom(foregroundColor:Colors.white,
            side:const BorderSide(color:Color(0xFF849BAE))),
          label:Text(dayKey(date))),
      ])),
      const SizedBox(height:13),
      Row(children:[
        Expanded(child:_metric(available,'AVAILABLE',const Color(0xFF147B4A))),
        const SizedBox(width:8),
        Expanded(child:_metric(booked,'NOT AVAILABLE',const Color(0xFFB43A35))),
        const SizedBox(width:8),
        Expanded(child:_metric(workers.length,'WORKERS',cyNavy)),
      ]),
      const SizedBox(height:13),
      TextField(key:const Key('availability_search'),controller:search,
        onChanged:(_)=>setState((){}),
        decoration:const InputDecoration(prefixIcon:Icon(Icons.search_rounded),
          hintText:'Search by worker name')),
      const SizedBox(height:8),
      SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
        _chip('All','all'),const SizedBox(width:7),
        _chip('Available','available'),const SizedBox(width:7),
        _chip('Not available','unavailable'),
      ])),
      if(loading)...[const SizedBox(height:10),const LinearProgressIndicator()],
      if(error!=null)...[
        const SizedBox(height:12),
        CyCard(child:Column(children:[
          Text(error!,style:const TextStyle(color:Colors.red,fontSize:12)),
          TextButton(onPressed:_load,child:const Text('Retry')),
        ])),
      ],
      SectionTitle('Workers',action:shown.length.toString()+' FOUND'),
      if(!loading&&error==null&&shown.isEmpty)
        const EmptyPanel(title:'No matching workers',
          message:'Try another date or search term.',icon:Icons.people_outline),
      for(final worker in shown)Padding(
        padding:const EdgeInsets.only(bottom:9),
        child:CyCard(child:Row(children:[
          Container(width:39,height:39,alignment:Alignment.center,
            decoration:BoxDecoration(color:cyOrangeSoft,
              borderRadius:BorderRadius.circular(13)),
            child:Text((worker['name']?.toString().isNotEmpty==true
              ?worker['name'].toString().substring(0,1):'?').toUpperCase(),
              style:const TextStyle(color:cyOrange,fontWeight:FontWeight.w900))),
          const SizedBox(width:11),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(worker['name']?.toString()??'Worker',
              style:const TextStyle(color:cyNavy,fontSize:13,fontWeight:FontWeight.w900)),
            if(worker['available']!=true)...[
              const SizedBox(height:4),
              Text(worker['status']=='approved_leave'?'Approved leave':
                worker['status']=='permanent_approval_required'
                  ?'Permanent worker · Engineer approval required':
                worker['teamName']!=null ?
                  'Working with '+worker['teamName'].toString() :
                  'Assigned work · details private',
                style:const TextStyle(color:cyMuted,fontSize:10)),
              if(widget.store.isAdmin&&worker['company']!=null)
                Text(worker['company'].toString(),style:const TextStyle(
                  color:cyMuted,fontSize:10)),
            ],
          ])),
          const SizedBox(width:8),
          StatusPill(worker['available']==true?'AVAILABLE':'NOT AVAILABLE',
            background:worker['available']==true?const Color(0xFFE1F7EB):
              const Color(0xFFFFE9E8),
            tint:worker['available']==true?const Color(0xFF117B4B):
              const Color(0xFFAF3832)),
        ]))),
      const SizedBox(height:10),
      const Text('Privacy: only authorized members of the assigned team can see '
        'which team is working. Other teams only see that the worker is unavailable.',
        style:TextStyle(color:cyMuted,fontSize:11,height:1.6)),
    ]));
  }
  Widget _metric(int n,String label,Color ink)=>CyCard(
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(n.toString(),style:TextStyle(color:ink,fontSize:20,fontWeight:FontWeight.w900)),
      Text(label,maxLines:2,style:const TextStyle(color:cyMuted,
        fontSize:9,fontWeight:FontWeight.w900)),
    ]));
  Widget _chip(String name,String value)=>ChoiceChip(
    label:Text(name),selected:filter==value,
    onSelected:(_)=>setState(()=>filter=value));
}
