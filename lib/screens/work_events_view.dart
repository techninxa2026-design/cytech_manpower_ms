import 'dart:typed_data';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:get/get.dart';

import '../core/app_store.dart';
import '../core/production_app_store.dart';
import '../core/cytech_theme.dart';

/// One GetX controller per opened Team room. Only Work Event observers rebuild
/// when the server snapshot changes; no route recreation or scroll reset.
class TeamWorkEventsController extends GetxController {
  TeamWorkEventsController(this.store,this.groupId,this.teamId);
  final AppStore store;
  final String groupId,teamId;
  final RxList<WorkEvent> records=<WorkEvent>[].obs;
  final RxBool busy=false.obs;
  final RxBool refreshing=false.obs;
  final RxBool composerOpen=false.obs;
  final editing=Rxn<WorkEvent>();
  final scroll=ScrollController();
  final Rx<DateTime> startDate=DateTime.now().obs;
  final Rxn<DateTime> endDate=Rxn<DateTime>();
  final RxSet<String> selectedWorkers=<String>{}.obs;
  final Rxn<PlatformFile> pickedFile=Rxn<PlatformFile>();
  final title=TextEditingController();
  final poCount=TextEditingController();
  String _lastSignature='';

  @override void onInit(){super.onInit();store.addListener(_sync);_sync();}
  void _sync(){
    if(isClosed)return;
    final next=store.workEventsFor(groupId,teamId);
    final fingerprint=next.map((e)=>'${e.id}:${e.version}:${e.title}:${e.startDate}:${e.endedAt}:${e.endDate}:${e.requiredWorkerCount}:${e.completedWorkerCount}:${e.memberIds.join(",")}:${e.canViewDetails}:${e.canLinkAttendance}:${e.documentName}')
        .join('|');
    if(fingerprint==_lastSignature)return;
    _lastSignature=fingerprint;
    records.assignAll(next);
  }
  bool get canCreate=>store.isAdmin&&store.groups.any((g)=>g.id==groupId&&store.canEnterTeam(g,teamId));
  bool get canFinish=>store.isAdmin;
  bool get canViewPo=>store.isAdmin||store.canReviewGroup(groupId);
  List<String> get workers{
    final g=store.groups.where((g)=>g.id==groupId).firstOrNull;
    return g==null?[]:store.attendanceWorkerIds(g,teamId);
  }
  void toggleMember(String id){
    if(selectedWorkers.contains(id)){selectedWorkers.remove(id);}
    else{selectedWorkers.add(id);}
  }
  void resetForm(){
    editing.value=null;
    title.clear();poCount.clear();selectedWorkers.clear();pickedFile.value=null;
    startDate.value=DateTime.now();endDate.value=null;
  }
  void edit(WorkEvent event){
    if(busy.value||!canCreate||event.completed||event.groupId!=groupId||event.teamId!=teamId)return;
    editing.value=event;
    title.text=event.title;
    poCount.text=event.requiredWorkerCount?.toString()??'';
    startDate.value=DateTime.parse(event.startDate);
    endDate.value=DateTime.tryParse(event.endDate??'');
    pickedFile.value=null;
    final allowed=workers.toSet();
    selectedWorkers..clear()..addAll(event.memberIds.where(allowed.contains));
    composerOpen.value=true;
    if(scroll.hasClients)scroll.jumpTo(0);
  }
  void closeComposer(){
    composerOpen.value=false;
    resetForm();
  }
  Future<void> chooseDate(BuildContext context,{required bool ending})async{
    final chosen=await showDatePicker(context:context,
      initialDate:ending?endDate.value??startDate.value:startDate.value,
      firstDate:DateTime(2020),lastDate:DateTime(2035));
    if(chosen==null)return;
    if(ending){endDate.value=chosen;}
    else{
      startDate.value=chosen;
      if(endDate.value!=null&&DateUtils.dateOnly(endDate.value!).isBefore(DateUtils.dateOnly(chosen)))
        endDate.value=null;
    }
  }
  Future<void> chooseFile()async {
    final result=await FilePicker.platform.pickFiles(type:FileType.custom,
      allowedExtensions:['pdf','doc','docx','txt','png','jpg','jpeg'],withData:false);
    if(result==null||result.files.isEmpty)return;
    final file=result.files.single;
    if(file.size<=0||file.size>5*1024*1024)
      throw StateError('Document must be between 1 byte and 5 MB.');
    pickedFile.value=file;
  }
  Future<void> save()async{
    if(busy.value)return;
    if(!canCreate)throw StateError('Only Admin can manage work events.');
    final current=editing.value;
    final text=title.text.trim(),start=startDate.value,end=endDate.value;
    if(text.length<3||text.length>160)throw ArgumentError('Work title must be 3–160 characters.');
    if(end!=null&&DateUtils.dateOnly(end).isBefore(DateUtils.dateOnly(start)))
      throw ArgumentError('End date cannot be before start.');
    if(selectedWorkers.isEmpty||selectedWorkers.any((id)=>!workers.contains(id)))
      throw ArgumentError('Select at least one assigned Team worker.');
    final rawTarget=poCount.text.trim();
    final target=int.tryParse(rawTarget);
    if(rawTarget.isNotEmpty&&(target==null||target<1||target>2147483647)){
      throw ArgumentError('Enter a positive whole number for the worker target.');
    }
    busy.value=true;
    try{
      if(store is ProductionAppStore){
        final file=pickedFile.value;
        final bytes=file==null?null:(file.bytes ??
          await File(file.path??(throw StateError('The selected document is not readable.')))
            .readAsBytes());
        if(bytes!=null&&(bytes.length>5*1024*1024||bytes.isEmpty))
          throw StateError('Document must not exceed 5MB.');
        await (store as ProductionAppStore).createWorkEventRemote(
          groupId:groupId,teamId:teamId,title:text,requiredWorkerCount:target,editing:current,
          startDate:start,endDate:end,memberIds:selectedWorkers.toList(),
          documentBytes:bytes,documentName:file?.name);
      }else{
        store.createWorkEvent(groupId:groupId,teamId:teamId,title:text,requiredWorkerCount:target,editing:current,
          startDate:start,endDate:end,
          memberIds:selectedWorkers.toList(),documentName:pickedFile.value?.name);
      }
      if(!isClosed)closeComposer();
    }finally{busy.value=false;}
  }

  Future<void> finish(WorkEvent e) async {
    if(busy.value)return;
    if(!canFinish)throw StateError('Only Admin can end Work Events.');
    if(!e.canEnd)throw StateError('Work Event cannot finish before its planned ending date.');
    busy.value=true;
    try{
      if(store is ProductionAppStore){
        await (store as ProductionAppStore).endWorkEventRemote(groupId,teamId,e.id);
      }else{store.endWorkEvent(groupId,teamId,e.id);}
    }finally{busy.value=false;}
  }
  Future<void> delete(String kind,String id)async{
    if(!store.isAdmin)throw StateError('Admin only.');
    if(busy.value)return;
    busy.value=true;
    try{
      if(store is ProductionAppStore){
        await (store as ProductionAppStore).permanentlyDeleteActivityRemote(
          groupId,teamId,kind,id);
      }else{store.deleteTeamActivity(groupId,teamId,kind,id);}
    }finally{busy.value=false;}
  }
  Future<void> saveDocument(WorkEvent e)async{
    if(!canViewPo||!e.canViewDetails)throw StateError('PO document access denied.');
    if(e.documentName==null||!e.hasDocument)
      throw StateError('No document attached.');
    if(store is! ProductionAppStore)
      throw StateError('Documents are only downloadable from the production server.');
    busy.value=true;
    try{
      final data=await (store as ProductionAppStore)
        .downloadWorkEventDocumentRemote(groupId,teamId,e.id);
      if(data.length>5*1024*1024||data.isEmpty)
        throw StateError('Server returned an invalid document.');
      final destination=await FilePicker.platform.saveFile(
        fileName:e.documentName!,bytes:Uint8List.fromList(data));
      if(destination==null)throw StateError('Saving was cancelled.');
    }finally{busy.value=false;}
  }
  Future<void> refresh()async{
    if(store is! ProductionAppStore||refreshing.value)return;
    refreshing.value=true;
    try{await (store as ProductionAppStore).refresh();}
    finally{refreshing.value=false;}
  }
  @override void onClose(){
    store.removeListener(_sync);
    scroll.dispose();title.dispose();poCount.dispose();
    super.onClose();
  }
}

class TeamWorkEventsPanel extends StatelessWidget {
  const TeamWorkEventsPanel({super.key,required this.controller});
  final TeamWorkEventsController controller;
  Future<void> _guard(BuildContext context,Future<void> Function() action,
      {String success='Saved'})async{
    try{await action();if(context.mounted){
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(success)));}}
    catch(e){if(context.mounted){
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Action not completed: $e')));}}
  }
  Future<void> _confirm(BuildContext context,String message,Future<void> Function() action)async{
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Permanent deletion'),
      content:Text(message),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('CANCEL')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('DELETE PERMANENTLY'))]));
    if(ok==true&&context.mounted)await _guard(context,action,success:'Permanently deleted from the server');
  }
  String _date(String? v)=>v==null||v.length<10?'Not specified':v.substring(0,10);
  @override Widget build(BuildContext context)=>Obx((){
    final records=controller.records.toList(),canCreate=controller.canCreate;
    return RefreshIndicator(onRefresh:controller.refresh,child:ListView(
      controller:controller.scroll,padding:const EdgeInsets.fromLTRB(17,16,17,28),children:[
        const Text('TEAM PROJECT TIMELINE',style:TextStyle(
          color:cyOrange,fontSize:10,fontWeight:FontWeight.w900,letterSpacing:1.3)),
        const SizedBox(height:6),
        const Text('Work events',style:TextStyle(
          color:cyNavy,fontSize:23,fontWeight:FontWeight.w900)),
        const SizedBox(height:7),
        Text(controller.canViewPo?'Start and end dates, crew and private work documents.':'Task titles and starting dates.',
          style:TextStyle(fontSize:12,color:cyMuted,height:1.5)),
        const SizedBox(height:13),
        if(controller.canViewPo)Row(children:[
          Expanded(child:_metric('${records.where((e)=>!e.completed).length}',
            'ACTIVE / UPCOMING',cyOrange)),
          const SizedBox(width:9),
          Expanded(child:_metric('${records.where((e)=>e.completed).length}',
            'COMPLETED',const Color(0xFF23845D))),
        ]),
        if(canCreate)Padding(padding:const EdgeInsets.only(top:14),
          child:FilledButton.icon(
            key:const Key('declare_work_event'),
            onPressed:controller.busy.value?null:(){
              if(controller.composerOpen.value){controller.closeComposer();}
              else{controller.composerOpen.value=true;}
            },
            icon:Icon(controller.composerOpen.value?Icons.close:Icons.add_circle_outline),
            label:Text(!controller.composerOpen.value?'DECLARE WORK EVENT':
              controller.editing.value==null?'CANCEL':'CANCEL EDIT'))),
        if(canCreate&&controller.composerOpen.value)AbsorbPointer(
          absorbing:controller.busy.value,child:_composer(context)),
        const SizedBox(height:17),
        if(records.isEmpty)const Padding(padding:EdgeInsets.only(top:22),
          child:Center(child:Text('No Work Events yet. Team activity will appear here.',
            style:TextStyle(color:cyMuted)))),
        for(final event in records)Padding(padding:const EdgeInsets.only(bottom:12),
          child:_eventCard(context,event)),
      ]));
  });
  Widget _metric(String n,String label,Color color)=>Container(
    padding:const EdgeInsets.symmetric(horizontal:14,vertical:15),
    decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(15),
      border:Border.all(color:cyLine)),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(n,style:TextStyle(fontSize:25,fontWeight:FontWeight.w900,color:color)),
      Text(label,style:TextStyle(fontSize:9,fontWeight:FontWeight.w800,color:color))
    ]));
  Widget _panel({Key? key,EdgeInsets margin=EdgeInsets.zero,required List<Widget> children})=>Card(
    key:key,margin:margin,color:Colors.white,elevation:0,
    shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(18),side:const BorderSide(color:cyLine)),
    child:Padding(padding:const EdgeInsets.all(16),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:children)));
  Widget _composer(BuildContext context)=>_panel(
    margin:const EdgeInsets.only(top:12),children:[
      Text(controller.editing.value==null?'DECLARE NEW WORK':'EDIT WORK EVENT',style:const TextStyle(color:cyNavy,
        fontWeight:FontWeight.w900,fontSize:16)),
      const SizedBox(height:12),
      TextField(key:const Key('work_event_title'),controller:controller.title,maxLength:160,
        decoration:const InputDecoration(labelText:'Work event title *')),
      TextField(key:const Key('work_event_target'),controller:controller.poCount,keyboardType:TextInputType.number,
        decoration:InputDecoration(labelText:'Worker target (optional)',hintText:'e.g. 20',
          helperMaxLines:4,helperText:controller.editing.value==null?
            'You can start with 2 workers for a target of 20. Leave blank to use the starting crew size.':
            'Change the target and crew separately. A blank target stays unchanged. Reaching the target completes the event.')),
      const SizedBox(height:14),
      Row(children:[
        Expanded(child:OutlinedButton.icon(
          onPressed:()=>controller.chooseDate(context,ending:false),
          icon:const Icon(Icons.calendar_today_rounded,size:16),
          label:Text('Starts ${_date(controller.startDate.value.toIso8601String())}'))),
        const SizedBox(width:8),
        Expanded(child:OutlinedButton.icon(
          onPressed:()=>controller.chooseDate(context,ending:true),
          icon:const Icon(Icons.event_available_rounded,size:16),
          label:Text(controller.endDate.value==null?'Ending: Optional':
            'Ends ${_date(controller.endDate.value!.toIso8601String())}'))),
      ]),
      if(controller.endDate.value!=null)Align(alignment:Alignment.centerRight,
        child:TextButton(onPressed:()=>controller.endDate.value=null,
          child:const Text('Clear ending date'))),
      const SizedBox(height:9),
      Text('ASSIGNED WORKERS · ${controller.selectedWorkers.length}',style:const TextStyle(fontSize:11,color:cyNavy,
        fontWeight:FontWeight.w900)),
      const SizedBox(height:7),
      for(final id in controller.workers)CheckboxListTile(
        key:ValueKey('event_worker_$id'),dense:true,contentPadding:const EdgeInsets.symmetric(horizontal:6),
        shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(10)),
        selectedTileColor:const Color(0xFFE9F7F1),activeColor:const Color(0xFF176A5C),
        selected:controller.selectedWorkers.contains(id),value:controller.selectedWorkers.contains(id),
        onChanged:(_)=>controller.toggleMember(id),
        title:Text(controller.store.person(id).name,
          style:const TextStyle(fontWeight:FontWeight.w700,fontSize:12)),
        subtitle:Text(controller.store.roomRole(
          controller.store.group(controller.groupId),controller.teamId,id)),
        controlAffinity:ListTileControlAffinity.leading,
      ),
      const SizedBox(height:9),
      if(controller.editing.value?.hasDocument==true&&controller.pickedFile.value==null)
        Padding(padding:const EdgeInsets.only(bottom:8),
          child:Text('Keeping ${controller.editing.value!.documentName} unless you replace it.',
            style:const TextStyle(color:cyMuted,fontSize:12))),
      OutlinedButton.icon(onPressed:()=>_guard(context,controller.chooseFile,
        success:'Document selected'),icon:const Icon(Icons.attach_file_rounded),
        label:Text(controller.pickedFile.value?.name??(controller.editing.value?.hasDocument==true?
          'Replace document':'Attach document (optional)'),maxLines:2,overflow:TextOverflow.ellipsis)),
      const SizedBox(height:5),
      const Text('PDF, DOC, DOCX, TXT, JPG or PNG · 5 MB maximum',
        style:TextStyle(color:cyMuted,fontSize:10)),
      const SizedBox(height:15),
      SizedBox(width:double.infinity,child:FilledButton(
        key:const Key('save_work_event'),onPressed:controller.busy.value?null:()=>
          _guard(context,controller.save,success:controller.editing.value==null?
            'Work event created. Team notified.':'Work event updated. Team notified.'),
        child:Text(controller.busy.value?'SAVING…':controller.editing.value==null?
          'PUBLISH EVENT & NOTIFY TEAM':'SAVE CHANGES & NOTIFY TEAM',textAlign:TextAlign.center))),
    ]);
  Widget _eventCard(BuildContext context,WorkEvent e)=>!controller.canViewPo||!e.canViewDetails?
    CyCard(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(e.title,style:const TextStyle(fontWeight:FontWeight.w900,color:cyNavy)),
      const SizedBox(height:8),Text('Start: ${_date(e.startDate)}')
    ])):_panel(key:ValueKey('work_event_${e.id}'),children:[
      Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Container(padding:const EdgeInsets.all(10),decoration:BoxDecoration(
          color:cyOrangeSoft,borderRadius:BorderRadius.circular(12)),
          child:const Icon(Icons.event_note_rounded,color:cyOrange)),
        const SizedBox(width:10),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(e.title,style:const TextStyle(color:cyNavy,
            fontWeight:FontWeight.w900,fontSize:15)),
          const SizedBox(height:5),
          Text(e.completed?'COMPLETED':e.canEnd?'READY TO END':'SCHEDULED / ACTIVE',
            style:TextStyle(color:e.completed?const Color(0xFF188859):cyOrange,
              fontWeight:FontWeight.w800,fontSize:10)),
        ]))
      ]),
      const SizedBox(height:12),
      Row(children:[
        Expanded(child:_datePill('START',_date(e.startDate))),
        const SizedBox(width:7),
        Expanded(child:_datePill('PLANNED END',_date(e.endDate))),
      ]),
      const SizedBox(height:13),
      if(e.requiredWorkerCount!=null)...[
        Text('PO progress: ${e.completedWorkerCount} / ${e.requiredWorkerCount} workers',style:const TextStyle(fontWeight:FontWeight.w800)),
        LinearProgressIndicator(value:(e.completedWorkerCount/e.requiredWorkerCount!).clamp(0.0,1.0).toDouble()),
        const SizedBox(height:12),
      ],
      Text('ASSIGNED WORKERS · ${e.memberIds.length}',style:const TextStyle(fontSize:10,
        color:cyMuted,fontWeight:FontWeight.w900)),
      const SizedBox(height:6),
      Wrap(spacing:6,runSpacing:6,children:[
        for(final id in e.memberIds)Chip(label:Text(e.memberNames[id]??controller.store.person(id).name),
          materialTapTargetSize:MaterialTapTargetSize.shrinkWrap),
      ]),
      if(e.hasDocument)Padding(padding:const EdgeInsets.only(top:9),
        child:TextButton.icon(onPressed:controller.busy.value?null:()=>
          _guard(context,()=>controller.saveDocument(e),success:'Document saved'),
          icon:const Icon(Icons.download_rounded),
          label:Text('SAVE DOCUMENT · ${e.documentName}'))),
      const SizedBox(height:6),
      Text('Declared by ${e.createdByName}',style:const TextStyle(fontSize:10,color:cyMuted)),
      if(e.completed)Padding(padding:const EdgeInsets.only(top:10),
        child:Text('Ended: ${_date(e.endedAt)}',
          style:const TextStyle(fontSize:11,color:Color(0xFF188859),fontWeight:FontWeight.w800))),
      if(controller.canCreate&&!e.completed&&!controller.composerOpen.value)
        Padding(padding:const EdgeInsets.only(top:12),
          child:OutlinedButton.icon(key:ValueKey('edit_work_event_${e.id}'),
            onPressed:controller.busy.value?null:()=>controller.edit(e),
            icon:const Icon(Icons.edit_outlined),label:const Text('Edit work event'))),
      if(controller.canFinish&&!e.completed&&e.requiredWorkerCount==null)Padding(padding:const EdgeInsets.only(top:12),
        child:SizedBox(width:double.infinity,child:OutlinedButton.icon(
          onPressed:(!e.canEnd||controller.busy.value)?null:()async{
            final answer=await showDialog<bool>(context:context,builder:(ctx)=>
              AlertDialog(title:const Text('Complete this Work Event?'),
                content:Text('Notify everyone that "${e.title}" has ended?'),
                actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),
                  child:const Text('CANCEL')),
                  FilledButton(onPressed:()=>Navigator.pop(ctx,true),
                    child:const Text('END WORK EVENT'))]));
            if(answer==true&&context.mounted)await _guard(context,
              ()=>controller.finish(e),success:'Work event ended and Team notified');
          },icon:const Icon(Icons.task_alt_rounded),
          label:const Text('END WORK EVENT')))),
      if(controller.store.isAdmin)Padding(padding:const EdgeInsets.only(top:8),
        child:TextButton.icon(
          onPressed:()=>_confirm(context,'Permanently erase this Work Event, its document and related SQL records?',
            ()=>controller.delete('workevent',e.id)),
          icon:const Icon(Icons.delete_forever_rounded,color:Color(0xFFAF3531)),
          label:const Text('Delete permanently',
            style:TextStyle(color:Color(0xFFAF3531))))),
    ]);
  Widget _datePill(String label,String date)=>Container(
    padding:const EdgeInsets.all(11),decoration:BoxDecoration(
      color:const Color(0xFFF0F8F5),borderRadius:BorderRadius.circular(12)),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(label,style:const TextStyle(color:cyMuted,fontSize:9,fontWeight:FontWeight.w800)),
      const SizedBox(height:5),
      Text(date,style:const TextStyle(color:cyNavy,fontSize:11,fontWeight:FontWeight.w900)),
    ]));
}

