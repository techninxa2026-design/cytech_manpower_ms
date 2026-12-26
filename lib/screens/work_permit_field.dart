import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:image_picker/image_picker.dart';
import '../core/cytech_theme.dart';
import '../core/permit_scanner.dart';

/// A typed code or a verified photo. Production uses the same OCR as publication.
class WorkPermitField extends StatefulWidget {
  const WorkPermitField({super.key,required this.onChanged,this.locked=false,
    this.onTyped,this.onBusy,this.scanPhoto,this.pickImage});
  final ValueChanged<PermitScan?> onChanged;
  final ValueChanged<String>? onTyped;
  final ValueChanged<bool>? onBusy;
  final Future<String> Function(String path)? scanPhoto;
  final Future<XFile?> Function(ImageSource source)? pickImage;
  final bool locked;
  @override State<WorkPermitField> createState()=>_WorkPermitFieldState();
}

class _WorkPermitFieldState extends State<WorkPermitField> with AutomaticKeepAliveClientMixin {
  final code=TextEditingController();
  PermitScan? scan;
  bool busy=false;
  String? error;
  @override bool get wantKeepAlive=>true;
  @override void dispose(){code.dispose();super.dispose();}

  void clearPhoto(){
    setState((){scan=null;error=null;code.clear();});
    widget.onChanged(null);
    widget.onTyped?.call('');
  }

  Future<void> pick(ImageSource source) async {
    if(busy||widget.locked)return;
    FocusScope.of(context).unfocus();
    setState((){busy=true;error=null;});
    widget.onBusy?.call(true);
    try {
      final picked=await (widget.pickImage?.call(source)??ImagePicker().pickImage(
        source:source,maxWidth:3200,maxHeight:3200,imageQuality:97));
      if(!mounted||picked==null)return;
      clearPhoto();
      final read=widget.scanPhoto;
      if(await picked.length()>20*1024*1024)throw const PermitScanException('Choose a photo up to 20 MB.');
      final bytes=await picked.readAsBytes();
      if(!mounted)return;
      final next=read==null?await PermitScanner().scan(bytes):
          PermitScan.fromServer(await read(picked.path),bytes);
      if(!mounted)return;
      setState((){scan=next;code.text=next.code;});
      widget.onChanged(next);
    }catch(e){
      if(mounted){
        clearPhoto();
        setState(()=>error=e is PermitScanException?e.message:
          'Could not scan this photo. Retake the whole page in good light or enter the five digits.');
      }
    }finally{
      if(mounted){
        setState(()=>busy=false);
        widget.onBusy?.call(false);
      }
    }
  }

  void preview(PermitScan s){
    showDialog<void>(context:context,builder:(ctx)=>Dialog.fullscreen(
      backgroundColor:cyNavy,child:SafeArea(child:Column(children:[
        Row(children:[
          IconButton(onPressed:()=>Navigator.pop(ctx),
            icon:const Icon(Icons.close_rounded,color:Colors.white)),
          const Expanded(child:Text('Work Permit · zoom to inspect',
            style:TextStyle(color:Colors.white,fontWeight:FontWeight.w800))),
        ]),
        Expanded(child:InteractiveViewer(minScale:1,maxScale:6,
          child:Center(child:Image.memory(s.photo,fit:BoxFit.contain)))),
      ]))));
  }

  @override Widget build(BuildContext context){
    super.build(context);
    final s=scan,enabled=!busy&&!widget.locked;
    return CyCard(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      TextFormField(key:const Key('permit_number'),controller:code,
        enabled:enabled,readOnly:s!=null,keyboardType:TextInputType.number,maxLength:5,
        inputFormatters:[FilteringTextInputFormatter.digitsOnly],
        decoration:InputDecoration(labelText:'Five-digit permit number',hintText:'01234',
          counterText:'',suffixIcon:s==null?null:const Icon(Icons.check_circle,color:Color(0xFF176A5C))),
        onChanged:(value){
          if(error!=null)setState(()=>error=null);
          widget.onTyped?.call(value);
        }),
      const SizedBox(height:10),
      if(s!=null)...[
        InkWell(onTap:()=>preview(s),child:ClipRRect(
          borderRadius:BorderRadius.circular(12),
          child:Image.memory(s.photo,height:155,fit:BoxFit.contain))),
        const SizedBox(height:6),
        const Text('Check the number against the photo. Tap the photo to zoom.',
          style:TextStyle(color:cyMuted,fontSize:12)),
        TextButton.icon(key:const Key('remove_permit_photo'),
          onPressed:enabled?clearPhoto:null,icon:const Icon(Icons.close),label:const Text('Remove photo')),
      ]else if(!busy)const Text('Or scan a full-page photo to fill the number automatically.',
        style:TextStyle(color:cyMuted,height:1.4,fontSize:12)),
      if(busy)...[
        const LinearProgressIndicator(),
        const SizedBox(height:8),
        const Text('Reading the permit number…',semanticsLabel:'Reading the permit number'),
      ],
      if(error!=null)InfoBanner(error!,icon:Icons.warning_amber_rounded,color:const Color(0xFFB63D3D)),
      const SizedBox(height:10),
      Wrap(spacing:10,runSpacing:6,children:[
        FilledButton.icon(key:const Key('permit_camera'),
          onPressed:enabled?()=>pick(ImageSource.camera):null,
          icon:const Icon(Icons.camera_alt_outlined,size:18),
          label:Text(s==null?'Camera':'Retake')),
        OutlinedButton.icon(key:const Key('permit_gallery'),
          onPressed:enabled?()=>pick(ImageSource.gallery):null,
          icon:const Icon(Icons.photo_library_outlined,size:18),label:const Text('Gallery')),
      ]),
    ]));
  }
}
