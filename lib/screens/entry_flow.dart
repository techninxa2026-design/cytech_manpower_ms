import 'package:flutter/material.dart';
import '../core/app_store.dart';
import '../core/production_app_store.dart';
import '../core/cytech_theme.dart';
import '../core/manpower_api.dart';

class EntryFlow extends StatefulWidget{
  const EntryFlow({super.key,required this.store});
  final AppStore store;
  @override State<EntryFlow> createState()=>_EntryFlowState();
}
class _EntryFlowState extends State<EntryFlow>{
  String step='splash';
  String requestedRole='member';
  final username=TextEditingController();
  final password=TextEditingController();
  final confirmation=TextEditingController();
  final fullName=TextEditingController();
  final authFormKey=GlobalKey<FormState>();
  bool submitting=false;
  bool showPassword=false;
  bool showConfirmation=false;
  static final _handlePattern=RegExp(r'^[a-z0-9_.-]{3,60}$');
  static final _emailPattern=RegExp(
    r'^[a-z0-9](?:[a-z0-9._+-]{0,62}[a-z0-9])?@[a-z0-9](?:[a-z0-9-]*[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]*[a-z0-9])?)+$');
  @override void dispose(){username.dispose();password.dispose();confirmation.dispose();fullName.dispose();super.dispose();}
  @override Widget build(BuildContext context){
    return switch(step){
      'login'=>_auth(false),
      'register'=>_auth(true),
      _=>_splash(),
    };
  }
  String? _usernameError(String? value,{required bool registering}){
    final username=(value??'').trim().toLowerCase();
    if(username.isEmpty)return 'Enter your username or email.';
    if(registering&&username.length>80)return 'Use no more than 80 characters.';
    if(registering&&!_handlePattern.hasMatch(username)&&!_emailPattern.hasMatch(username)){
      return 'Use a 3–60 character username or a valid email address.';
    }
    return null;
  }
  String? _passwordError(String? value,{required bool registering}){
    if(value==null||value.isEmpty)return 'Enter your password.';
    if(registering&&value.length<8)return 'Use at least 8 characters.';
    if(registering&&value.length>128)return 'Use no more than 128 characters.';
    return null;
  }
  Future<void> _submitAuth(bool register)async{
    if(submitting)return;
    if(widget.store is ProductionAppStore){
      if(!(authFormKey.currentState?.validate()??false))return;
      FocusManager.instance.primaryFocus?.unfocus();
      setState(()=>submitting=true);
      try{
        final message = await (widget.store as ProductionAppStore).authenticate(
          username:username.text,password:password.text,
          name:fullName.text,requestedRole:requestedRole,registering:register);
        if(register && mounted){
          password.clear();
          confirmation.clear();
          setState(()=>step='login');
          toast(context,message??'Account request sent. You can sign in after an administrator assigns your access.');
        }
      }catch(e){
        final message=e is ManpowerApiException
          ?e.message:'Unable to connect to Cytech. Check your connection and try again.';
        if(mounted)toast(context,message);
      }finally{if(mounted)setState(()=>submitting=false);}
    }else{
      widget.store.enter(username:username.text,registering:register);
    }
  }
  Widget _splash()=>Scaffold(backgroundColor:cyNavy,body:SafeArea(child:LayoutBuilder(
    builder:(context,bounds)=>SingleChildScrollView(child:ConstrainedBox(
      constraints:BoxConstraints(minHeight:bounds.maxHeight),
      child:Padding(padding:const EdgeInsets.symmetric(horizontal:25,vertical:24),child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          const BrandLockup(dark:true),
          SizedBox(height:bounds.maxHeight<700?18:80),
          SizedBox(height:bounds.maxHeight<700?182:255,child:Stack(alignment:Alignment.center,children:[
            Positioned(top:bounds.maxHeight<700?0:15,child:Container(
               width:bounds.maxHeight<700?175:226,height:bounds.maxHeight<700?175:226,
              decoration:BoxDecoration(shape:BoxShape.circle,
                gradient:RadialGradient(colors:[cyOrange.withValues(alpha:.78),cyOrange.withValues(alpha:.09)])))),
            Transform.rotate(angle:-.10,child:Container(
               width:251,
               padding:const EdgeInsets.all(17),
              decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(23),
                boxShadow:const [BoxShadow(color:Color(0x45000000),blurRadius:28,offset:Offset(0,16))]),
              child:Column(mainAxisSize:MainAxisSize.min,
                crossAxisAlignment:CrossAxisAlignment.start,children:[
                Row(children:[
                  const Icon(Icons.groups_2_rounded,color:cyOrange),
                  const SizedBox(width:9),
                  const Expanded(child:Text('Site Operations',style:TextStyle(
                    color:cyNavy,fontSize:15,fontWeight:FontWeight.w900))),
                  const Icon(Icons.check_circle,color:Color(0xFF18A06A),size:17)
                ]),
                const SizedBox(height:11),
                const Text('WORKFORCE OPERATIONS',style:TextStyle(
                  color:cyMuted,fontWeight:FontWeight.w800,letterSpacing:1.2,fontSize:9)),
                const SizedBox(height:10),
                Row(children:[
                  if(widget.store is ProductionAppStore)...[
                    const Icon(Icons.shield_outlined,color:cyOrange,size:24),
                    const SizedBox(width:7),
                    const Expanded(child:Text('Secure access',maxLines:1,
                      overflow:TextOverflow.ellipsis,style:TextStyle(
                        color:cyNavy,fontWeight:FontWeight.w700,fontSize:11))),
                  ]else...[
                    Expanded(child:Row(children:[
                      for(final id in ['ayesha','fahim','nabila'])
                        Padding(padding:const EdgeInsets.only(right:3),
                          child:PersonAvatar(widget.store.person(id),size:24)),
                    ])),
                    const SizedBox(width:5),
                    const Flexible(child:Text('SECURE ACCESS',maxLines:1,
                      overflow:TextOverflow.ellipsis,style:TextStyle(
                        color:cyOrange,fontSize:10,fontWeight:FontWeight.w900)))
                  ]
                ])
              ]))),
            Positioned(bottom:0,right:0,child:Transform.rotate(angle:.09,child:Container(
              width:bounds.maxHeight<700?182:205,padding:const EdgeInsets.all(14),
              decoration:BoxDecoration(color:const Color(0xFF183951),
                border:Border.all(color:Colors.white24),borderRadius:BorderRadius.circular(16)),
              child:const Row(children:[
                Icon(Icons.fact_check_rounded,color:cyOrange,size:24),SizedBox(width:10),
                Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Text('Attendance workflow',style:TextStyle(color:Colors.white,
                    fontSize:12,fontWeight:FontWeight.w900)),
                  Text('Official team notice',style:TextStyle(
                    color:Color(0xFFAABDD0),fontSize:10))
                ]))
              ])))),
          ])),
          SizedBox(height:bounds.maxHeight<700?18:35),
          const Text('YOUR PEOPLE.\nONE POWERFUL\nWORKSPACE.',style:TextStyle(
            color:Colors.white,fontSize:33,height:1.12,letterSpacing:-1.6,fontWeight:FontWeight.w900)),
          const SizedBox(height:13),
          const Text('Manage teams, coordinate on-site groups and keep important updates in focus.',
            style:TextStyle(color:Color(0xFFBDD0DF),height:1.7,fontSize:13)),
          const SizedBox(height:25),
          SizedBox(width:double.infinity,child:FilledButton(
            onPressed:()=>setState(()=>step='register'),
            child:const Row(mainAxisAlignment:MainAxisAlignment.center,children:[
              Text('GET STARTED'),SizedBox(width:10),Icon(Icons.arrow_forward_rounded,size:18)
            ]))),
          const SizedBox(height:10),
          SizedBox(width:double.infinity,child:OutlinedButton(
            style:OutlinedButton.styleFrom(foregroundColor:Colors.white,
              side:const BorderSide(color:Colors.white30)),
            onPressed:()=>setState(()=>step='login'),child:const Text('I ALREADY HAVE AN ACCOUNT'))),
        ])),
      )))));
  Widget _auth(bool register)=>Scaffold(body:SafeArea(child:LayoutBuilder(
    builder:(context,bounds){
      final compact=bounds.maxHeight<700;
      final horizontal=bounds.maxWidth<360?17.0:bounds.maxWidth<420?21.0:26.0;
      return SingleChildScrollView(
        keyboardDismissBehavior:ScrollViewKeyboardDismissBehavior.onDrag,
        padding:EdgeInsets.fromLTRB(horizontal,compact?12:22,horizontal,24),
        child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:500),
          child:Form(key:authFormKey,child:AutofillGroup(child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              IconButton(onPressed:()=>setState(()=>step='splash'),
                icon:const Icon(Icons.arrow_back_ios_new_rounded,size:19),
                style:IconButton.styleFrom(backgroundColor:Colors.white)),
              SizedBox(height:compact?10:20),
              BrandMark(size:compact?48:58),
              SizedBox(height:compact?15:26),
              Text(register?'JOIN THE WORKFORCE':'WELCOME BACK',
                style:const TextStyle(color:cyOrange,fontSize:11,letterSpacing:1.8,fontWeight:FontWeight.w900)),
              const SizedBox(height:8),
              Text(register?'Create account.':'Sign in to Cytech.',
                style:TextStyle(color:cyNavy,fontSize:compact?28:31,
                  fontWeight:FontWeight.w900,letterSpacing:-1.5)),
              const SizedBox(height:7),
              Text(register?'Join the Cytech manpower community and start collaborating.':
                'All your teams, groups and site updates in one place.',
                style:const TextStyle(fontSize:13,color:cyMuted,height:1.55)),
              SizedBox(height:compact?14:21),
              if(register)...[
                const FormLabel('Full name'),
                TextFormField(controller:fullName,autofillHints:const [AutofillHints.name],
                  keyboardType:TextInputType.name,textCapitalization:TextCapitalization.words,
                  textInputAction:TextInputAction.next,maxLength:120,
                  validator:widget.store is ProductionAppStore ? (value){
                    final name=(value??'').trim();
                    if(name.length<2)return 'Enter your full name.';
                    if(name.length>120)return 'Use no more than 120 characters.';
                    return null;
                  } : null,
                  decoration:const InputDecoration(prefixIcon:Icon(Icons.badge_outlined),
                    hintText:'Your full name',counterText:'')),
                const FormLabel('Select your role'),
                DropdownButtonFormField<String>(
                  key:const Key('register_role'),
                  isExpanded:true,
                  initialValue:requestedRole,
                  decoration:const InputDecoration(prefixIcon:Icon(Icons.badge_outlined)),
                  items:const [
                    DropdownMenuItem(value:'member',child:Text('Member')),
                    DropdownMenuItem(value:'supervisor',child:Text('Supervisor')),
                    DropdownMenuItem(value:'engineer',child:Text('Engineer'))
                  ],
                  onChanged:submitting?null:(role){
                    if(role!=null)setState(()=>requestedRole=role);
                  },
                ),
                const SizedBox(height:7),
                Text(switch(requestedRole){
                  'supervisor'=>'Supervisors publish attendance and notices in assigned groups.',
                  'engineer'=>'Engineers report issues and review attendance in assigned groups.',
                  _=>'Members receive assigned work notices and group conversations.'
                },style:const TextStyle(color:cyMuted,fontSize:11,height:1.45)),
                const SizedBox(height:8),
                const InfoBanner(
                  'Your requested role becomes active after an administrator assigns you to a group.',
                  color:cyNavy),
              ],
              const FormLabel('Username'),
              TextFormField(key:const Key('auth_username'),controller:username,
                autofillHints:const [AutofillHints.username],
                autocorrect:false,enableSuggestions:false,maxLength:80,
                textInputAction:TextInputAction.next,
                validator:widget.store is ProductionAppStore
                  ?(value)=>_usernameError(value,registering:register):null,
                decoration:const InputDecoration(prefixIcon:Icon(Icons.person_outline_rounded),
                  hintText:'Enter username or email',counterText:'')),
              const FormLabel('Password'),
              TextFormField(key:const Key('auth_password'),controller:password,
                obscureText:!showPassword,autocorrect:false,enableSuggestions:false,
                maxLength:register?128:null,
                autofillHints:[register?AutofillHints.newPassword:AutofillHints.password],
                textInputAction:register?TextInputAction.next:TextInputAction.done,
                onFieldSubmitted:register?null:(_)=>_submitAuth(false),
                validator:widget.store is ProductionAppStore
                  ?(value)=>_passwordError(value,registering:register):null,
                decoration:InputDecoration(prefixIcon:const Icon(Icons.lock_outline_rounded),
                  hintText:'Enter password',counterText:'',
                  helperText:register?'At least 8 characters':null,
                  suffixIcon:IconButton(
                    key:const Key('toggle_password_visibility'),
                    tooltip:showPassword?'Hide password':'Show password',
                    onPressed:()=>setState(()=>showPassword=!showPassword),
                    icon:Icon(showPassword?Icons.visibility_off_outlined:Icons.visibility_outlined)))),
              if(register)...[
                const FormLabel('Confirm password'),
                TextFormField(controller:confirmation,obscureText:!showConfirmation,
                  autocorrect:false,enableSuggestions:false,maxLength:128,
                  autofillHints:const [AutofillHints.newPassword],
                  textInputAction:TextInputAction.done,
                  onFieldSubmitted:(_)=>_submitAuth(true),
                  validator:widget.store is ProductionAppStore ? (value){
                    if(value==null||value.isEmpty)return 'Confirm your password.';
                    if(value!=password.text)return 'Passwords do not match.';
                    return null;
                  } : null,
                  decoration:InputDecoration(prefixIcon:const Icon(Icons.verified_user_outlined),
                    hintText:'Repeat password',counterText:'',
                    suffixIcon:IconButton(
                      key:const Key('toggle_confirmation_visibility'),
                      tooltip:showConfirmation?'Hide confirmation':'Show confirmation',
                      onPressed:()=>setState(()=>showConfirmation=!showConfirmation),
                      icon:Icon(showConfirmation?Icons.visibility_off_outlined:Icons.visibility_outlined)))),
              ],
              SizedBox(height:compact?16:26),
              SizedBox(width:double.infinity,child:FilledButton(
                key:Key(register?'register_continue':'login_continue'),
                onPressed:submitting?null:()=>_submitAuth(register),
                child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
                  Flexible(child:Text(submitting?'CONNECTING…':register?'CREATE ACCOUNT':'SIGN IN',
                    maxLines:1,overflow:TextOverflow.ellipsis)),
                  const SizedBox(width:9),const Icon(Icons.arrow_forward_rounded,size:17)
                ]))),
              const SizedBox(height:10),
              Center(child:Wrap(alignment:WrapAlignment.center,
                crossAxisAlignment:WrapCrossAlignment.center,spacing:2,children:[
                  Text(register?'Already a member?':'New to Cytech?',
                    style:const TextStyle(color:cyMuted,fontSize:12)),
                  TextButton(onPressed:submitting?null:()=>setState(()=>step=register?'login':'register'),
                    child:Text(register?'Sign in':'Register'))
                ])),
            ]))))),
      );
    })));
}
