/// Independent visual check. Generates a self-contained HTML fixture for a
/// browser to compare SVG, browser TTF and the pure Dart TTF rasterizer.
/// The browser is a validation tool, not a runtime/build dependency.
import 'dart:convert';
import 'dart:io';
import '../lib/dart_quill_icon_font.dart';

void main(List<String> args) {
  final root = args.isEmpty ? 'assets/icones2' : args[0];
  final out = args.length > 1 ? args[1] : '/tmp/quill-font-visual-check.html';
  final bytes = File('$root/font/quill-icons.ttf').readAsBytesSync();
  final font = TrueTypeIconFont(bytes),
      raster = IconFontRasterizer(TrueTypeIconFont(bytes), samples: 32);
  final manifest = jsonDecode(File('$root/manifest.json').readAsStringSync())
      as Map<String, dynamic>;
  final mappings =
      (jsonDecode(File('$root/font/codepoints.json').readAsStringSync())
          as Map)['codePoints'] as Map;
  final rows = <Map<String, dynamic>>[];
  for (final entry in manifest['icons'] as List) {
    final name = entry['id'] as String, cp = mappings[name] as int;
    rows.add({
      'name': name,
      'cp': cp,
      'svg': base64.encode(File('$root/${entry['file']}').readAsBytesSync()),
      'png': {
        for (final size in [16, 20, 24, 32, 48])
          '$size': base64.encode(
              raster.render(cp, size: size, background: 0xffffffff).toPng())
      }
    });
  }
  final data = {
    'font': base64.encode(bytes),
    'ascent': font.ascent / font.unitsPerEm,
    'icons': rows
  };
  final html =
      '''<!doctype html><meta charset="utf-8"><title>SVG / TTF / Dart raster validation</title>
<body><pre id="results">running</pre><script>
const data=${jsonEncode(data)};
$_script
</script></body>''';
  File(out).writeAsStringSync(html);
  stdout.writeln('${rows.length} icons, five sizes → $out');
}

const _script = r'''
(async()=>{
try {
const face=new FontFace('Review',Uint8Array.from(atob(data.font),c=>c.charCodeAt(0)));
await face.load();document.fonts.add(face);await document.fonts.ready;
const canvas=document.createElement('canvas'),ctx=canvas.getContext('2d',{willReadFrequently:true});
const load=(url)=>new Promise((resolve,reject)=>{const image=new Image();image.onload=()=>resolve(image);image.onerror=reject;image.src=url});
const metrics=[];
function error(a,b){let sum=0,max=0;for(let i=0;i<a.length;i+=4){for(let c=0;c<3;c++){const d=Math.abs(a[i+c]-b[i+c]);sum+=d;max=Math.max(max,d)}}return {mae:sum/(a.length/4*3),max};}
function reset(size){canvas.width=canvas.height=size;ctx.fillStyle='white';ctx.fillRect(0,0,size,size);}
for(const icon of data.icons){
 const svg=await load('data:image/svg+xml;base64,'+icon.svg);
 for(const size of [16,20,24,32,48]){
  reset(size);ctx.drawImage(svg,0,0,size,size);const reference=ctx.getImageData(0,0,size,size).data;
  reset(size);ctx.font=size+'px Review';ctx.fillStyle='#3b3b3b';ctx.textBaseline='alphabetic';ctx.fillText(String.fromCodePoint(icon.cp),0,size*data.ascent);
  const native=ctx.getImageData(0,0,size,size).data;
  const png=await load('data:image/png;base64,'+icon.png[size]);reset(size);ctx.drawImage(png,0,0);const dart=ctx.getImageData(0,0,size,size).data;
  metrics.push({name:icon.name,size,dart:error(reference,dart),native:error(reference,native),dartVsNative:error(native,dart)});
 }
}
const mean=(field)=>metrics.reduce((s,m)=>s+m[field].mae,0)/metrics.length;
document.getElementById('results').textContent=JSON.stringify({fontLoaded:face.status,count:metrics.length,mean:{dart:mean('dart'),native:mean('native'),dartVsNative:mean('dartVsNative')},worstDart:[...metrics].sort((a,b)=>b.dart.mae-a.dart.mae).slice(0,30),worstNative:[...metrics].sort((a,b)=>b.native.mae-a.native.mae).slice(0,10),bySize:[16,20,24,32,48].map(size=>({size,dartMAE:metrics.filter(m=>m.size===size).reduce((a,m)=>a+m.dart.mae,0)/data.icons.length})),metrics});
} catch(error){document.getElementById('results').textContent=JSON.stringify({error:String(error),stack:error.stack});}
})();
''';
