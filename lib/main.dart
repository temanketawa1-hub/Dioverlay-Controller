import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xml/xml.dart';

void main() => runApp(const DioRemoteApp());

const bg = Color(0xFF11141A);
const panel = Color(0xFF1B202A);
const blue = Color(0xFF268BFF);
const green = Color(0xFF25C77A);
const red = Color(0xFFFF4658);

class DioRemoteApp extends StatelessWidget {
  const DioRemoteApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'DioRemote',
    debugShowCheckedModeBanner: false,
    theme: ThemeData.dark().copyWith(
      scaffoldBackgroundColor: bg,
      colorScheme: ColorScheme.fromSeed(seedColor: blue, brightness: Brightness.dark),
      useMaterial3: true,
    ),
    home: const RemoteHome(),
  );
}

class RemoteButton {
  String id, title, icon, action, input, color;
  RemoteButton({required this.id, required this.title, required this.icon,
    required this.action, this.input='', required this.color});
  Map<String,dynamic> toJson()=>{'id':id,'title':title,'icon':icon,'action':action,'input':input,'color':color};
  factory RemoteButton.fromJson(Map<String,dynamic> j)=>RemoteButton(
    id:j['id']??DateTime.now().microsecondsSinceEpoch.toString(),
    title:j['title']??'BUTTON', icon:j['icon']??'⚡', action:j['action']??'Cut',
    input:j['input']??'', color:j['color']??'343B48');
}

Color parseColor(String s){try{return Color(int.parse('FF$s',radix:16));}catch(_){return panel;}}

String? _firstText(XmlDocument doc, String tag) {
  final elements = doc.findAllElements(tag);
  return elements.isEmpty ? null : elements.first.innerText;
}

class RemoteHome extends StatefulWidget {
  const RemoteHome({super.key});
  @override State<RemoteHome> createState()=>_RemoteHomeState();
}
class _RemoteHomeState extends State<RemoteHome> {
  final ipCtrl=TextEditingController(text:'192.168.1.100');
  final portCtrl=TextEditingController(text:'8088');
  final buttons=<RemoteButton>[];
  Timer? poller;
  bool connected=false, busy=false, showMonitors=true;
  String status='Not connected', preview='—', program='—';
  double master=0, cam1=0, cam2=-3, cam3=-6;
  final client=http.Client();

  @override void initState(){super.initState(); _load(); }
  @override void dispose(){poller?.cancel();client.close();ipCtrl.dispose();portCtrl.dispose();super.dispose();}

  Future<void> _load() async {
    final p=await SharedPreferences.getInstance();
    ipCtrl.text=p.getString('vmixIp')??ipCtrl.text;
    portCtrl.text=p.getString('vmixPort')??portCtrl.text;
    final raw=p.getString('buttons');
    if(raw!=null){try{buttons.addAll((jsonDecode(raw) as List).map((e)=>RemoteButton.fromJson(e)));}catch(_){}}
    if(buttons.isEmpty){
      buttons.addAll([
        RemoteButton(id:'1',title:'CAM 1',icon:'📷',action:'PreviewInput',input:'1',color:'26384F'),
        RemoteButton(id:'2',title:'CAM 2',icon:'📷',action:'PreviewInput',input:'2',color:'26384F'),
        RemoteButton(id:'3',title:'CAM 3',icon:'📷',action:'PreviewInput',input:'3',color:'26384F'),
        RemoteButton(id:'4',title:'CAM 4',icon:'📷',action:'PreviewInput',input:'4',color:'26384F'),
        RemoteButton(id:'5',title:'CUT',icon:'✂',action:'Cut',color:'075E43'),
        RemoteButton(id:'6',title:'FADE',icon:'⏩',action:'Fade',color:'123E79'),
        RemoteButton(id:'7',title:'LOWER THIRD',icon:'▱',action:'OverlayInput1In',color:'4A3A20'),
        RemoteButton(id:'8',title:'HIDE ALL',icon:'◉',action:'OverlayInput1Out',color:'343B48'),
        RemoteButton(id:'9',title:'FTB',icon:'◐',action:'FadeToBlack',color:'343B48'),
        RemoteButton(id:'10',title:'REC',icon:'●',action:'StartRecording',color:'572631'),
        RemoteButton(id:'11',title:'STREAM',icon:'◉',action:'StartStreaming',color:'343B48'),
      ]);
    }
    if(mounted)setState((){});
  }
  Future<void> _save() async {
    final p=await SharedPreferences.getInstance();
    await p.setString('buttons',jsonEncode(buttons.map((b)=>b.toJson()).toList()));
  }
  String get base=>'http://${ipCtrl.text.trim()}:${portCtrl.text.trim()}';
  Future<String> _get(String path) async {
    final r=await client.get(Uri.parse('$base$path')).timeout(const Duration(seconds:5));
    if(r.statusCode!=200) throw Exception('HTTP ${r.statusCode}');
    return r.body;
  }
  Future<void> connect() async {
    setState(()=>busy=true);
    final sp=await SharedPreferences.getInstance();
    await sp.setString('vmixIp',ipCtrl.text.trim());
    await sp.setString('vmixPort',portCtrl.text.trim());
    try{
      final body=await _get('/api/');
      final doc=XmlDocument.parse(body);
      final p=_firstText(doc,'preview')??'—';
      final a=_firstText(doc,'active')??'—';
      setState((){connected=true;status='Connected';preview=p;program=a;});
      poller?.cancel(); poller=Timer.periodic(const Duration(seconds:2),(_)=>refresh());
    }catch(e){setState(() { connected=false; status='Gagal menghubungi $base. Cek IP PC, port ($e)'; });}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> refresh() async {
    try{
      final body=await _get('/api/');
      final doc=XmlDocument.parse(body);
      if(!mounted)return;
      setState((){
        preview=_firstText(doc, 'preview')??preview;
        program=_firstText(doc, 'active')??program;
        connected=true; status='Connected';
      });
    }catch(_){if(mounted)setState(() { connected=false; status='Disconnected'; });}
  }
  Future<void> runAction(RemoteButton b) async {
    try{
      final q=<String,String>{'Function':b.action};
      if(b.input.isNotEmpty)q['Input']=b.input;
      await _get('/api/?${Uri(queryParameters:q).query}');
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content:Text('${b.title} sent to vMix'),duration:const Duration(milliseconds:900)));
      await refresh();
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Command failed: $e')));}
  }
  // MASTER → SetMasterVolume; CAM n → SetVolume dengan Input nomor n (sesuai API vMix).
  Future<void> setVolume(String bus,double value) async {
    final v=value.toStringAsFixed(1);
    final q=bus=='MASTER'
      ?{'Function':'SetMasterVolume','Value':v}
      :{'Function':'SetVolume','Input':bus.replaceAll(RegExp(r'[^0-9]'),''),'Value':v};
    try{await _get('/api/?${Uri(queryParameters:q).query}');}catch(_){}
  }
  Future<void> editButton([RemoteButton? old]) async {
    final name=TextEditingController(text:old?.title??'NEW BUTTON');
    final action=TextEditingController(text:old?.action??'Cut');
    final input=TextEditingController(text:old?.input??'');
    final icon=TextEditingController(text:old?.icon??'⚡');
    final color=TextEditingController(text:old?.color??'26384F');
    final result=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      backgroundColor:panel,title:Text(old==null?'Add shortcut':'Edit shortcut'),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:name,decoration:const InputDecoration(labelText:'Button name')),
        TextField(controller:action,decoration:const InputDecoration(labelText:'vMix API Function')),
        TextField(controller:input,decoration:const InputDecoration(labelText:'Input number (optional)')),
        TextField(controller:icon,decoration:const InputDecoration(labelText:'Icon / emoji')),
        TextField(controller:color,decoration:const InputDecoration(labelText:'Color hex (without #)')),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Save'))]));
    if(result==true){
      setState((){
        if(old==null)buttons.add(RemoteButton(id:DateTime.now().microsecondsSinceEpoch.toString(),title:name.text,icon:icon.text,action:action.text,input:input.text,color:color.text));
        else {old.title=name.text;old.action=action.text;old.input=input.text;old.icon=icon.text;old.color=color.text;}
      });_save();
    }
  }

  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(backgroundColor:bg,title:titleRow(),actions:[
      IconButton(tooltip:'Toggle monitors',onPressed:()=>setState(()=>showMonitors=!showMonitors),icon:Icon(showMonitors?Icons.monitor:Icons.monitor_outlined)),
      IconButton(tooltip:'Connection',onPressed:connectionDialog,icon:const Icon(Icons.settings_ethernet)),
    ]),
    body:SafeArea(child:LayoutBuilder(builder:(context,c){
      final wide=c.maxWidth>700;
      return Column(children:[
        if(showMonitors)Padding(padding:const EdgeInsets.fromLTRB(12,4,12,8),child:Row(children:[
          Expanded(child:monitor('PREVIEW',preview,green)),
          const SizedBox(width:8),
          Expanded(child:monitor('PROGRAM',program,red)),
        ])),
        Expanded(child:Row(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Expanded(child:Padding(padding:const EdgeInsets.fromLTRB(12,4,8,10),child:ReorderableGrid(
            buttons:buttons,onReorder:(a,b){setState(()=>buttons.insert(b,buttons.removeAt(a)));_save();},
            onTap:runAction,onEdit:editButton,onAdd:()=>editButton(),
          ))),
          if(wide)SizedBox(width:190,child:audioPanel()),
        ])),
        if(!wide)SizedBox(height:112,child:audioPanel(compact:true)),
        Padding(padding:const EdgeInsets.fromLTRB(12,0,12,8),child:Row(children:[
          Expanded(child:Text(status,style:TextStyle(color:connected?green:Colors.orange,fontSize:12))),
          TextButton.icon(onPressed:()=>setState(()=>showMonitors=!showMonitors),icon:const Icon(Icons.visibility,size:16),label:Text(showMonitors?'Hide monitors':'Show monitors')),
          TextButton.icon(onPressed:()=>editButton(),icon:const Icon(Icons.add),label:const Text('Add')),
        ]))
      ]);
    })),
  );
  Widget titleRow()=>Row(children:[
    const Icon(Icons.control_camera,color:blue),const SizedBox(width:8),
    const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('DioRemote',style:TextStyle(fontWeight:FontWeight.w800,fontSize:19)),
      Text('vMix Macro Controller',style:TextStyle(fontSize:10,color:Colors.white54))
    ])),
    Container(width:8,height:8,decoration:BoxDecoration(color:connected?green:Colors.orange,shape:BoxShape.circle)),
    const SizedBox(width:6),Text(connected?'ONLINE':'OFFLINE',style:const TextStyle(fontSize:10))
  ]);
  Widget monitor(String label,String value,Color c)=>Container(height:82,decoration:BoxDecoration(color:panel,border:Border.all(color:c,width:1.5),borderRadius:BorderRadius.circular(12)),padding:const EdgeInsets.all(9),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Row(children:[Container(width:7,height:7,decoration:BoxDecoration(color:c,shape:BoxShape.circle)),const SizedBox(width:6),Text(label,style:TextStyle(color:c,fontWeight:FontWeight.bold,fontSize:11))]),
    const Spacer(),Text('Input $value',style:const TextStyle(fontWeight:FontWeight.w600,fontSize:14)),const Spacer()
  ]));
  Widget audioPanel({bool compact=false}) {
    final items=[['MASTER',master],['CAM 1',cam1],['CAM 2',cam2],['CAM 3',cam3]];
    return Container(margin:const EdgeInsets.fromLTRB(4,4,12,8),padding:const EdgeInsets.all(8),decoration:BoxDecoration(color:panel,borderRadius:BorderRadius.circular(12)),child:compact?Row(children:items.map((e)=>Expanded(child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
      Text(e[0] as String,style:const TextStyle(fontSize:9)),Slider(value:((e[1] as double)+60).clamp(0,60),min:0,max:60,onChanged:(v){setState(()=>_setLocal(e[0] as String,v-60));},onChangeEnd:(v)=>setVolume(e[0] as String,v-60))
    ]))).toList()):Column(children:[
      const Row(children:[Icon(Icons.volume_up,size:18),SizedBox(width:6),Text('AUDIO',style:TextStyle(fontWeight:FontWeight.bold))]),
      const Divider(),
      ...items.map((e)=>Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(e[0] as String,style:const TextStyle(fontSize:11)),Expanded(child:Slider(value:((e[1] as double)+60).clamp(0,60),min:0,max:60,onChanged:(v)=>setState(()=>_setLocal(e[0] as String,v-60)),onChangeEnd:(v)=>setVolume(e[0] as String,v-60)))
      ])))
    ]));
  }
  void _setLocal(String key,double v){switch(key){case'MASTER':master=v;case'CAM 1':cam1=v;case'CAM 2':cam2=v;case'CAM 3':cam3=v;}}
  Future<void> connectionDialog() async {
    await showDialog(context:context,builder:(ctx)=>AlertDialog(backgroundColor:panel,title:const Text('Connect to vMix'),content:Column(mainAxisSize:MainAxisSize.min,children:[
      TextField(controller:ipCtrl,decoration:const InputDecoration(labelText:'PC IP address')),
      TextField(controller:portCtrl,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'API port',hintText:'8088')),
      const SizedBox(height:8),const Text('LAN/Wi-Fi or USB tethering. For USB, enable USB tethering on Android and use the PC address shown by Windows.',style:TextStyle(fontSize:11,color:Colors.white60))
    ]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Close')),FilledButton(onPressed:(){Navigator.pop(ctx);connect();},child:const Text('Connect'))]));
  }
}

class ReorderableGrid extends StatelessWidget {
  final List<RemoteButton> buttons;
  final void Function(int,int) onReorder;
  final void Function(RemoteButton) onTap,onEdit;
  final VoidCallback onAdd;
  const ReorderableGrid({super.key,required this.buttons,required this.onReorder,required this.onTap,required this.onEdit,required this.onAdd});
  @override Widget build(BuildContext context)=>GridView.builder(
    itemCount:buttons.length+1,
    gridDelegate:const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent:160,mainAxisSpacing:9,crossAxisSpacing:9,childAspectRatio:1.18),
    itemBuilder:(ctx,i){
      if(i==buttons.length)return InkWell(onTap:onAdd,child:Container(decoration:BoxDecoration(border:Border.all(color:Colors.white24),borderRadius:BorderRadius.circular(12)),child:const Center(child:Column(mainAxisSize:MainAxisSize.min,children:[Icon(Icons.add,size:28),Text('ADD BUTTON',style:TextStyle(fontSize:10))]))));
      final b=buttons[i];
      return DragTarget<int>(onAcceptWithDetails:(d)=>onReorder(d.data,i),builder:(ctx,_,__)=>LongPressDraggable<int>(
        data:i,feedback:Material(color:Colors.transparent,child:SizedBox(width:130,height:100,child:buttonCard(b))),
        child:InkWell(onTap:()=>onTap(b),onLongPress:()=>onEdit(b),child:buttonCard(b))));
    });
  Widget buttonCard(RemoteButton b)=>Container(decoration:BoxDecoration(color:parseColor(b.color),borderRadius:BorderRadius.circular(12),border:Border.all(color:Colors.white12)),padding:const EdgeInsets.all(8),child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
    Text(b.icon,style:const TextStyle(fontSize:25)),const SizedBox(height:8),Text(b.title,textAlign:TextAlign.center,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11,fontWeight:FontWeight.bold))
  ]));
}
