part of 'creative_editor.dart';

String _typeNumber(double n) => n.toStringAsFixed(3)
    .replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');

const _fontSteps = <double>[8,10,11,12,13,14,16,18,20,22,24,28,32,36,42,48,60,72,96,120,144,160];

class _DecimalOption extends StatefulWidget {
  const _DecimalOption(this.label, this.initial, this.steps, this.change, {this.unit});
  final String label;
  final double initial;
  final List<double> steps;
  final ValueChanged<double> change;
  final String? unit;
  @override
  State<_DecimalOption> createState() => _DecimalOptionState();
}

class _DecimalOptionState extends State<_DecimalOption> {
  late final controller = TextEditingController(text: _typeNumber(widget.initial));
  double? parse(String text) {
    final n = double.tryParse(text.trim().replaceAll(',', '.'));
    if (n == null || !n.isFinite) return null;
    if (text == _typeNumber(widget.initial) && widget.initial.isFinite) {
      return widget.initial;
    }
    if (n < widget.steps.first || n > widget.steps.last) return null;
    return n;
  }

  @override
  void didUpdateWidget(covariant _DecimalOption oldWidget) {
    super.didUpdateWidget(oldWidget);
    final parsed = parse(controller.text);
    if (oldWidget.initial != widget.initial &&
        (parsed == null || (parsed - widget.initial).abs() > .000001)) {
      controller.text = _typeNumber(widget.initial);
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(children: [
        Expanded(child: Text(widget.label, style: const TextStyle(color: hdsInk))),
        const SizedBox(width: 8),
        Flexible(child: TextFormField(
          key: ValueKey('number-${widget.label}'),
          controller: controller,
          keyboardType: TextInputType.numberWithOptions(decimal: true, signed: widget.steps.first < 0),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(widget.steps.first < 0 ? '[0-9.,-]' : '[0-9.,]'))],
          onTap: () => controller.selection = TextSelection(baseOffset: 0, extentOffset: controller.text.length),
          autovalidateMode: AutovalidateMode.onUserInteraction,
          validator: (s) => parse(s ?? '') == null
              ? '${_typeNumber(widget.steps.first)} – ${_typeNumber(widget.steps.last)}' : null,
          onChanged: (s) {
            final n = parse(s);
            if (n != null) widget.change(n);
          },
          style: const TextStyle(color: hdsInk, fontWeight: FontWeight.w600),
          decoration: InputDecoration(
            filled: true, fillColor: hdsField,
            isDense: true,
            contentPadding: const EdgeInsets.fromLTRB(12,14,0,14),
            border: OutlineInputBorder(borderSide: BorderSide.none,borderRadius: BorderRadius.circular(12)),
            suffixText: widget.unit,
            suffixIcon: PopupMenuButton<double>(
              tooltip: '${widget.label} presets',
              icon: const Icon(Icons.expand_more_rounded, color: hdsInk),
              color: hdsField,
              initialValue: parse(controller.text),
              itemBuilder: (_) => [
                for (final n in widget.steps)
                  PopupMenuItem(value:n, child:Text(_typeNumber(n), style:const TextStyle(color:hdsInk))),
              ],
              onSelected: (n) {
                FocusScope.of(context).unfocus();
                controller.text = _typeNumber(n);
                widget.change(n);
              },
            ),
          ),
        )),
      ]),
    );
  }
}

Future<double?> journalSizeSheet(BuildContext context, double initial) {
  var value = initial.clamp(8.0, 160.0).toDouble();
  final form = GlobalKey<FormState>();
  return showModalBottomSheet<double>(
    context:context, isScrollControlled:true, showDragHandle:true, backgroundColor:homeGlass,
    builder:(c) => Theme(data:hdsDarkTheme(c),child:SafeArea(child:SingleChildScrollView(
      padding:EdgeInsets.fromLTRB(20,0,20,16+MediaQuery.viewInsetsOf(c).bottom),
      child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,
        crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          _DecimalOption('Font size', value, _fontSteps, (v)=>value=v),
          const SizedBox(height:10),
          FilledButton(onPressed:(){
            if (form.currentState!.validate()) Navigator.pop(c,value);
          },child:const Text('Apply')),
        ],
      )),
    ))),
  );
}

/// All journal swatches use the same HSV state. In particular, dragging through
/// white or black must not throw away the hue chosen by the user.
Future<int?> quickJournalColor(
  BuildContext context, int initial, {
  required String title, int? paper, List<int>? history, bool clear = false,
}) {
  final studio = history != null;
  var hsv = HSVColor.fromColor(Color(initial).withAlpha(255));
  var custom = false;
  var recent = false;
  const palette = <int>[
    0xff000000,0xff172661,0xff651a30,0xff084432,0xff452356,0xff762f07,
    ...journalColors,0xffb5deff,0xffffdea6,0xff30343a,
  ];
  return showModalBottomSheet<int>(
    context:context,backgroundColor:homeGlass,showDragHandle:true,
    isScrollControlled:true, useSafeArea:true,
    builder:(outer)=> Theme(data:hdsDarkTheme(outer),child:StatefulBuilder(
      builder:(c,update) {
        final ink=hsv.toColor().toARGB32();
        final readable=paper==null || _contrast(paper,ink)>=4.5;
        final values=recent ? history! : (studio ? _inkPalette : palette);
        void choose(int color) {
          if (studio) {
            Navigator.pop(c,color);
          } else {
            update(()=>hsv=HSVColor.fromColor(Color(color)));
          }
        }
        return SafeArea(child:SingleChildScrollView(
          padding:EdgeInsets.fromLTRB(16,0,16,16+MediaQuery.viewInsetsOf(c).bottom),
          child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Row(children:[
              Expanded(child:Text(title,style:const TextStyle(color:hdsInk,fontSize:19,fontWeight:FontWeight.bold))),
              if(studio) TextButton(
                onPressed:()=>update((){recent=!recent;custom=false;}),
                child:Text(recent?'Presets':'History'),
              ),
              Container(width:42,height:32,decoration:BoxDecoration(color:Color(ink),
                borderRadius:BorderRadius.circular(9),border:Border.all(color:hdsLine))),
            ]),
            const SizedBox(height:10),
            if (values.isEmpty)
              const Text('Recent colors will appear here.',style:TextStyle(color:hdsMuted)),
            Wrap(spacing:3,runSpacing:4,children:[
              for(final v in values.toSet())
                if(paper==null || _contrast(paper,v)>=4.5)
                  IconButton(
                    tooltip:'${studio?'Ink #':'Color '}${v.toRadixString(16).substring(2)}',
                    onPressed:()=>choose(v),
                    style:IconButton.styleFrom(minimumSize:const Size.square(42),
                      tapTargetSize:MaterialTapTargetSize.shrinkWrap,padding:const EdgeInsets.all(3)),
                    icon:Container(width:36,height:36,decoration:BoxDecoration(
                      color:Color(v),shape:BoxShape.circle,
                      border:Border.all(color:ink==v?homeHighlight:hdsLine,width:ink==v?2:1)),
                      child:ink==v?Icon(Icons.check_rounded,color:readableNoteInk(v,null),size:20):null),
                  ),
            ]),
            TextButton.icon(
              onPressed:()=>update((){custom=!custom;recent=false;}),
              icon:Icon(custom?Icons.expand_less:Icons.expand_more,color:homeHighlight),
              label:const Text('Custom color',style:TextStyle(color:homeHighlight)),
            ),
            if(custom)...[
              _ColorPlane(hsv,(next)=>update(()=>hsv=next)),
              Center(child:Text('#${(ink & 0xffffff).toRadixString(16).padLeft(6,'0').toUpperCase()}',
                style:const TextStyle(color:hdsInk))),
            ],
            if(!readable)const Text('Choose a lighter or darker color for readable text.',style:TextStyle(color:homeHighlight)),
            if(clear) TextButton.icon(onPressed:()=>Navigator.pop(c,0),icon:const Icon(Icons.format_color_reset),label:const Text('Clear highlight')),
            if(!studio||custom)...[
              const SizedBox(height:10),
              FilledButton(onPressed:readable?()=>Navigator.pop(c,ink):null,child:Text(studio?'Apply color':'Apply')),
            ],
          ]),
        ));
      },
    )),
  );
}

class _ColorPlane extends StatelessWidget {
  const _ColorPlane(this.hsv,this.onChange);
  final HSVColor hsv;
  final ValueChanged<HSVColor> onChange;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder:(c,box){
    final width=box.maxWidth;
    const height=128.0;
    void plane(Offset p){
      onChange(hsv.withSaturation((p.dx/width).clamp(0.0,1.0))
        .withValue((1-p.dy/height).clamp(0.0,1.0)));
    }
    void hue(Offset p) => onChange(hsv.withHue((360*p.dx/width).clamp(0.0,359.99)));
    Widget handle(Color color)=>Container(width:18,height:18,decoration:BoxDecoration(
      color:color,shape:BoxShape.circle,border:Border.all(color:Colors.white,width:2),
      boxShadow:const [BoxShadow(color:Colors.black54,blurRadius:2,spreadRadius:1)]));
    final pure=HSVColor.fromAHSV(1,hsv.hue,1,1).toColor();
    return Column(children:[
      GestureDetector(
        key:const ValueKey('color-plane'),behavior:HitTestBehavior.opaque,
        onTapDown:(d)=>plane(d.localPosition),onPanUpdate:(d)=>plane(d.localPosition),
        child:SizedBox(height:height,width:width,child:Stack(children:[
          Positioned.fill(child:DecoratedBox(decoration:BoxDecoration(
            borderRadius:BorderRadius.circular(12),
            gradient:LinearGradient(colors:[Colors.white,pure])),
            child:DecoratedBox(decoration:BoxDecoration(
              borderRadius:BorderRadius.circular(12),
              gradient:const LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,
                colors:[Colors.transparent,Colors.black]))))),
          Positioned(left:(width-18)*hsv.saturation,top:(height-18)*(1-hsv.value),child:handle(hsv.toColor())),
        ])),
      ),
      GestureDetector(
        key:const ValueKey('adjust-Hue'),behavior:HitTestBehavior.opaque,
        onTapDown:(d)=>hue(d.localPosition),onHorizontalDragUpdate:(d)=>hue(d.localPosition),
        child:SizedBox(height:42,width:width,child:Stack(alignment:Alignment.center,children:[
          Container(height:9,decoration:BoxDecoration(borderRadius:BorderRadius.circular(8),
            gradient:LinearGradient(colors:[for(int i=0;i<=6;i++) HSVColor.fromAHSV(1,i*60.0,1,1).toColor()]))),
          Positioned(left:(width-18)*hsv.hue/360,top:12,child:handle(pure)),
        ])),
      ),
    ]);
  });
}
