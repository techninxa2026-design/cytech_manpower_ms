import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../core/app_store.dart';
import '../core/attendance_selection.dart';
import '../core/cytech_theme.dart';
import '../core/daily_attendance_pdf.dart';
import '../core/payroll.dart';
import '../core/production_app_store.dart';

class AttendanceDownloadPage extends StatefulWidget {
  const AttendanceDownloadPage({super.key,required this.store,this.groupId,this.teamId,
    this.initialDay,this.initialEnd,this.engineerApproved,this.query='',this.permitFilter='all'});
  final AppStore store;
  final String? groupId,teamId,initialDay,initialEnd;
  final bool? engineerApproved;
  final String query,permitFilter;
  @override State<AttendanceDownloadPage> createState()=>_AttendanceDownloadPageState();
}

class _AttendanceDownloadPageState extends State<AttendanceDownloadPage> {
  late DateTime start,end;
  late final String account;
  List<AttendanceReport> rows=const [];
  bool loading=true,saving=false,failed=false;
  int generation=0;
  String get from=>dayKey(start);
  String get through=>dayKey(end);
  String get period=>from==through?from:from+' to '+through;
  bool get sameAccount=>widget.store.signedIn && account==widget.store.currentUserId;

  @override void initState(){
    super.initState();
    account=widget.store.currentUserId;
    start=DateTime.tryParse(widget.initialDay??'')??DateUtils.dateOnly(DateTime.now());
    end=DateTime.tryParse(widget.initialEnd??'')??start;
    if(end.isBefore(start))end=start;
    load();
  }

  Future<void> load()async{
    final ticket=++generation;
    final store=widget.store;
    setState((){loading=true;failed=false;rows=const [];});
    try{
      final source=store is ProductionAppStore?
        await store.reportsForDates(from,through,groupId:widget.groupId,teamId:widget.teamId):
        store.attendance;
      if(!mounted||ticket!=generation)return;
      if(!sameAccount)throw StateError('Account changed');
      final filtered=source.where((a)=>AttendanceSelection.allowed(store,a)&&
        AttendanceSelection.matches(store,a,from:from,through:through,groupId:widget.groupId,
          teamId:widget.teamId,query:widget.query,permitFilter:widget.permitFilter,
          engineerApproved:widget.engineerApproved)).toList()
        ..sort((a,b){
          final date=a.date.compareTo(b.date);
          if(date!=0)return date;
          final group=a.groupName.compareTo(b.groupName);
          return group!=0?group:a.teamName.compareTo(b.teamName);
        });
      setState((){rows=filtered;loading=false;});
    }catch(_){
      if(mounted&&ticket==generation)setState((){loading=false;failed=true;});
    }
  }

  Future<void> choose(bool range)async{
    if(range){
      final value=await showDateRangePicker(context:context,firstDate:DateTime(2020),
        lastDate:DateTime(2100),initialDateRange:DateTimeRange(start:start,end:end));
      if(!mounted||value==null)return;
      start=value.start;
      end=value.end;
    }else{
      final value=await showDatePicker(context:context,initialDate:start,
        firstDate:DateTime(2020),lastDate:DateTime(2100));
      if(!mounted||value==null)return;
      start=end=value;
    }
    await load();
  }

  Future<void> save(bool pdf)async{
    if(!sameAccount||loading||saving||rows.isEmpty)return;
    final snapshot=List<AttendanceReport>.unmodifiable(rows);
    final store=widget.store;
    final name='Cytech_Attendance_'+from+(from==through?'':'_to_'+through)+(pdf?'.pdf':'.csv');
    setState(()=>saving=true);
    try{
      final bytes=pdf?await DailyAttendancePdf.buildSelection(store,snapshot,period,groupId:widget.groupId):
        AttendanceSelection.csv(store,snapshot);
      if(!mounted||!sameAccount)return;
      final path=await FilePicker.platform.saveFile(dialogTitle:'Save attendance report',
        fileName:name,bytes:bytes);
      if(mounted&&path!=null)toast(context,'Attendance report saved.');
    }catch(_){
      if(mounted)toast(context,'Could not save the file. Check storage or try a shorter date range.');
    }finally{
      if(mounted)setState(()=>saving=false);
    }
  }

  @override Widget build(BuildContext context)=>Scaffold(body:SafeArea(child:Column(children:[
    const AppPageHeader(title:'Download report',subtitle:'Attendance'),
    Expanded(child:ListenableBuilder(listenable:widget.store,builder:(context,_){
      if(!sameAccount)return const Center(child:Text('Sign in again to view attendance.'));
      final ready=!saving&&!loading&&rows.isNotEmpty;
      return ListView.builder(padding:const EdgeInsets.fromLTRB(17,10,17,32),itemCount:rows.length+1,
        itemBuilder:(context,index){
          if(index==0)return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            CyCard(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              const Text('Work dates',style:TextStyle(color:cyMuted,fontWeight:FontWeight.w700)),
              const SizedBox(height:5),
              Text(period,key:const Key('report_period'),style:const TextStyle(
                color:cyNavy,fontSize:18,fontWeight:FontWeight.w900)),
              const SizedBox(height:10),
              Wrap(spacing:8,runSpacing:6,children:[
                OutlinedButton.icon(key:const Key('report_day'),onPressed:saving?null:()=>choose(false),
                  icon:const Icon(Icons.today_outlined,size:18),label:const Text('One day')),
                OutlinedButton.icon(key:const Key('report_range'),onPressed:saving?null:()=>choose(true),
                  icon:const Icon(Icons.date_range,size:18),label:const Text('Date range')),
              ]),
              if(widget.engineerApproved!=null)Text(widget.engineerApproved!?'Approved by you':'Awaiting your approval'),
              if(widget.query.trim().isNotEmpty)Text('Search • '+widget.query.trim()),
              if(widget.permitFilter!='all')Text(widget.permitFilter=='verified'?'Permit available':'Missing permit'),
            ])),
            const SizedBox(height:16),
            if(loading)const LinearProgressIndicator()
            else if(failed)...[
              const InfoBanner('Could not load attendance. Check your connection and try again.'),
              TextButton(onPressed:load,child:const Text('Retry')),
            ]else if(rows.isEmpty)const EmptyPanel(title:'No matching attendance',
              message:'Choose a different day or range, or change your filters.',icon:Icons.event_busy)
            else ...[
              Text(rows.length.toString()+(rows.length==1?' current report':' current reports'),
                style:const TextStyle(fontWeight:FontWeight.w900,color:cyNavy,fontSize:18)),
              const SizedBox(height:6),
              Text(rows.fold<int>(0,(n,a)=>n+a.presentCount).toString()+' present  ·  '+
                rows.fold<int>(0,(n,a)=>n+a.absentCount).toString()+' absent  ·  '+
                hourLabel(rows.fold<double>(0,(n,a)=>n+a.totalOvertime))+' h overtime'),
              const SizedBox(height:12),
              Wrap(spacing:10,runSpacing:7,children:[
                FilledButton.icon(key:const Key('report_pdf'),onPressed:ready?()=>save(true):null,
                  icon:const Icon(Icons.picture_as_pdf_outlined,size:18),label:const Text('Save PDF')),
                OutlinedButton.icon(key:const Key('report_csv'),onPressed:ready?()=>save(false):null,
                  icon:const Icon(Icons.download_outlined,size:18),label:const Text('Save CSV')),
              ]),
              if(saving)const LinearProgressIndicator(),
              const SizedBox(height:12),
              const Text('Includes each listed team and its workers. Permit numbers are included. Photos are omitted.',
                style:TextStyle(color:cyMuted,fontSize:12,height:1.5)),
              const SizedBox(height:12),
            ]
          ]);
          final a=rows[index-1];
          return Padding(padding:const EdgeInsets.only(bottom:10),child:CyCard(child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text([a.date,AttendanceSelection.groupName(widget.store,a),if(a.teamName.isNotEmpty)a.teamName].join(' · '),
                style:const TextStyle(color:cyNavy,fontWeight:FontWeight.w800)),
              const SizedBox(height:5),
              Text([a.presentCount.toString()+' present',a.absentCount.toString()+' absent',
                if(a.permit!=null)'Permit '+a.permit!.code].join(' · '),style:const TextStyle(color:cyMuted)),
            ])));
        });
    })),
  ])));
}
