'use strict';
const $ = id => document.getElementById(id);
const icon = name => '<svg aria-hidden="true"><use href="#'+name+'"/></svg>';
const esc = x => String(x??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const norm = s => s.normalize('NFKC').toLowerCase().replace(/\s+/g,'');
const fmt = n => n == null ? '—' : n.toLocaleString('ko-KR',{maximumFractionDigits:2});
const number = key => key.startsWith('000000') ? key.slice(6) : key.startsWith('0') ? key.slice(1) : key;
const samples = ['08801045890418','08801001236731','08800287260119','08801007052793'];
const names = ['오뚜기밥 210g','디아망','서천 명품 식탁곱창김','사계절쌈장'];
const tags = {found:'확정 제품',check:'영양값 검토',hint:'참고값',alias:'제품명 확인',blank:'영양정보 부족',choice:'후보 선택',conflict:'판정 보류'};
const arts = [
  '<rect width="50" height="50" fill="#f9ebe2"/><path fill="#fff" stroke="#e1cfc1" stroke-width="1" d="M9 26Q9 18 14 18Q14 13 20 14Q25 9 30 14Q37 12 38 19Q42 20 41 26Z"/><path fill="#ce553c" d="M7 24H43Q41 38 25 39Q9 38 7 24"/><path d="M17 38H33V40H17Z" fill="#8a3e35"/><path fill="#ffc499" d="M9 27H41L40 29H10Z"/>',
  '<rect width="50" height="50" fill="#e4f1f9"/><path fill="#92cadd" d="M20 12H30V16L34 22V39Q34 43 25 42Q16 43 16 39V22L20 16Z"/><path fill="#288da4" d="M19 8H31V13H19ZM16 23H34V34H16Z"/><circle fill="white" cx="25" cy="28" r="3"/><path fill="#c9f1ff" d="M19 19H21V39H19Z"/>',
  '<rect width="50" height="50" fill="#e5f0df"/><g transform="rotate(-12,25,25)"><rect x="11" y="9" width="26" height="32" rx="2" fill="#405c3b"/><path fill="#6e8856" d="M11 14H37V18H11ZM11 35H37V37H11Z"/><rect x="16" y="19" width="16" height="13" rx="1" fill="#fff3cb"/><path fill="#a78c4b" d="M19 22H29V24H19ZM19 26H26V28H19Z"/></g>',
  '<rect width="50" height="50" fill="#f8efd8"/><path fill="#7b9b57" d="M8 20H42L39 38H11Z"/><rect x="6" y="15" width="38" height="7" rx="2" fill="#2b6844"/><rect x="14" y="24" width="22" height="11" rx="2" fill="#ffdfa0"/><path fill="#b66636" d="M17 27H33V30H17Z"/>'
];
const art = i => '<svg class="art" aria-hidden="true" viewBox="0 0 50 50">'+arts[i]+'</svg>';
let rows, byId, index, active, recent=[], tray=[], demo=true;
function valid(code){
  return /^(?:\d{8}|\d{12,14})$/.test(code) && !/^0+$/.test(code) &&
    [...code].reverse().reduce((s,d,i)=>s+Number(d)*(i%2?3:1),0)%10===0;
}
function bars(code){
  // EAN-13 symbol, including leading-digit parity and quiet zones.
  if(code.length!==13) return '<div class="barcode">'+code+'</div>';
  const L=['0001101','0011001','0010011','0111101','0100011','0110001','0101111','0111011','0110111','0001011'];
  const parity=['LLLLLL','LLGLGG','LLGGLG','LLGGGL','LGLLGG','LGGLLG','LGGGLL','LGLGLG','LGLGGL','LGGLGL'][+code[0]];
  const invert=s=>s.replace(/[01]/g,d=>d==='0'?'1':'0');
  const left=[...code.slice(1,7)].map((d,i)=>parity[i]==='L'?L[d]:[...invert(L[d])].reverse().join('')).join('');
  const bits='101'+left+'01010'+invert([...code.slice(7)].map(d=>L[d]).join(''))+'101';
  return '<div class="barcode"><svg viewBox="0 0 117 30" preserveAspectRatio="none" aria-hidden="true" shape-rendering="crispEdges">'+
    [...bits].map((b,i)=>b==='1'?'<rect x="'+(11+i)+'" width="1" height="30"/>':'').join('')+'</svg>'+code+'</div>';
}
function list(){
  $('demos').setAttribute('aria-pressed',demo);$('recent').setAttribute('aria-pressed',!demo);
  const ids=demo?samples:recent;
  $('list').innerHTML=ids.map((k,i)=>{
    const [,kind,items]=byId.get(k);
    const title=items.length>1?'제품 후보 '+items.length+'개':items[0]?.[0]||'제품명 미확인';
    return '<button class="line" data-id="'+k+'" aria-current="'+(k===active)+'">'+(demo?art(i):icon('search'))+
      '<span>'+esc(demo?names[i]:title)+'<small>'+number(k)+' · '+tags[kind]+'</small></span>'+icon('right')+'</button>';
  }).join('')||'<p class="empty">이 화면에서 조회한 제품이 표시됩니다.</p>';
}
function note(s){return '<div class="note">'+icon('info')+'<span>'+esc(s)+'</span></div>'}
function pill(kind){return '<span class="pill '+(kind==='found'?'ok':['blank','conflict'].includes(kind)?'neutral':'')+'">'+tags[kind]+'</span>'}
function warn(text=''){$('notice').textContent=text;$('notice').hidden=!text}
function resetResult(){
  if(!byId)return;
  active=null;
  list();
  $('result').textContent='조회할 제품의 번호나 이름을 입력하고 돋보기를 눌러 주세요.';
}
function focusResult(){
  $('result').focus({preventScroll:true});
  if(matchMedia('(max-width:710px)').matches) $('result').scrollIntoView({block:'start'});
}
function pick(key,choice=null,example=false){
  warn();active=key;
  const [id,kind,items]=byId.get(key);
  if(!example){
    $('query').value=number(id);
    recent=[key,...recent.filter(k=>k!==key)].slice(0,6);
  }
  list();
  const out=$('result');
  if((kind==='choice'||kind==='conflict'||items.length>1)&&choice===null){
    const options=kind==='choice';
    out.innerHTML='<div class="row"><div>'+pill(kind)+'<h2>'+(options?'어떤 제품인가요?':'제품 확인이 필요해요')+'</h2></div>'+bars(number(id))+'</div>'+
      note(options?'포장에 적힌 제품명과 제조사가 모두 일치하는 제품을 선택하세요.':'바코드만으로 영양정보를 연결할 수 없습니다. 포장에 적힌 내용을 확인하세요.')+
      items.map(([name,maker,category,retired,p],i)=>{
        const text='<span>'+esc(name)+'<small>'+esc([maker,category,retired?'생산 종료 이력':''].filter(Boolean).join(' · '))+'</small>'+
          (p?'<small>'+p[0]+p[1]+'당 '+fmt(p[2])+' kcal · 참고값</small>':'')+'</span>';
        return options?'<button class="select" data-choice="'+i+'">'+text+icon('right')+'</button>':'<div class="select">'+text+'</div>';
      }).join('');
    return;
  }
  const [name,maker,category,retired,p]=items[choice??0]||['제품 정보 부족'];
  const exact=kind==='found';
  const head=(choice!==null?'<button id="back">‹ 다른 후보 보기</button>':'')+
    '<div class="row"><div>'+pill(choice!==null?'hint':kind)+'<h2>'+esc(name)+'</h2><p class="maker">'+esc([maker,category,retired?'생산 종료·폐업 이력':''].filter(Boolean).join(' · '))+'</p></div>'+bars(number(id))+'</div>';
  if(!p){
    out.innerHTML=head+note('등록된 바코드지만 영양정보가 부족해 계산할 수 없습니다.');return;
  }
  const [basis,unit,kcal,c,protein,fat,date,match]=p;
  const reason=kind==='check'?'바코드는 일치하지만 열량과 영양성분의 비율이 검산 기준을 벗어납니다. 원본 수치를 포장과 비교하세요.':
    kind==='alias'?'제조사와 품목보고번호가 같지만 제품명 표기가 다릅니다. 포장과 비교하세요.':
    match==='name'?'제품명으로 추정한 값입니다. 포장의 제품명과 영양표를 확인하세요.':'과거 자료에 연결된 참고값입니다. 현재 포장의 영양표와 비교하세요.';
  const qty=example&&key===samples[0]?210:basis;
  out.innerHTML=head+(exact?'':note(reason))+
    '<div class="portion"><div class="row"><div><label for="qty">섭취량'+(example?' 예시':'')+'</label><small>'+basis+unit+'당 '+fmt(kcal)+' kcal</small></div>'+
    '<div class="amount"><input type="number" min="0.01" max="10000" step="any" inputmode="decimal" id="qty" value="'+qty+'">'+unit+'</div></div></div>'+
    '<div class="calc"><div class="sub" id="basis"></div><div class="energy"><strong id="kcal"></strong> kcal</div><div class="macro">'+
    ['탄수화물','단백질','지방'].map((t,i)=>'<div><span style="--dot:'+['#ffb579','#86dcd1','#ffe196'][i]+'">'+t+'</span><b id="m'+i+'"></b>g</div>').join('')+
    '</div></div><p class="source">식약처 '+esc(date)+(exact||kind==='check'?' · 영양정보 연결':'년 · '+(match==='report'?'품목보고번호 일치':'이름 기준 추정'))+
    (example?' · 조회 예시':'')+'</p>'+
    (exact?'':'<label class="confirm"><input id="confirm" type="checkbox">포장의 제품명·제조사와 영양표가 일치해요</label>')+
    '<button class="primary" id="add">'+icon('bag')+'이 화면의 계산 목록에 담기</button>';
  const values=[kcal,c,protein,fat];
  function calc(){
    const q=$('qty').valueAsNumber, ok=$('qty').validity.valid&&q>0&&q<=10000;
    $('basis').textContent=ok?fmt(q)+unit+' 기준 '+(exact?'열량':'참고 열량'):'0.01~10,000 사이의 양을 입력하세요.';
    const scaled=values.map(v=>ok&&v!=null?v*q/basis:null);
    $('kcal').textContent=ok?fmt(Math.round(scaled[0])):'—';
    scaled.slice(1).forEach((n,i)=>$('m'+i).textContent=fmt(n));
    $('add').disabled=!ok||(!exact&&!$('confirm').checked);
    return {q,scaled};
  }
  $('qty').oninput=calc;
  if(!exact)$('confirm').onchange=calc;
  calc();
  $('add').onclick=()=>{
    const {q,scaled}=calc();
    if($('add').disabled)return;
    tray.push({name,unit,q,scaled,exact});
    renderTray();
    if(!exact){$('confirm').checked=false;calc()}
    $('tray').scrollIntoView({block:'nearest'});
  };
}
function renderTray(){
  const panel=$('tray');
  panel.hidden=!tray.length;
  const total=[0,1,2,3].map(i=>tray.some(x=>x.scaled[i]==null)?null:tray.reduce((s,x)=>s+x.scaled[i],0));
  panel.innerHTML='<h3>계산 목록 · '+tray.length+'개</h3>'+tray.map((x,i)=>'<div class="row"><span>'+esc(x.name)+'<small>'+fmt(x.q)+x.unit+' · '+fmt(Math.round(x.scaled[0]))+' kcal'+(x.exact?'':' · 포장 확인')+'</small></span><button data-del="'+i+'">빼기</button></div>').join('')+
    '<div class="summary"><strong>합계 '+fmt(Math.round(total[0]))+' kcal</strong><span>탄 '+fmt(total[1])+'g · 단 '+fmt(total[2])+'g · 지 '+fmt(total[3])+'g</span></div><small>앱에 저장되지 않으며 새로고침하면 사라집니다.</small>';
}

let request=0;
function lookup(input){
  warn();resetResult();
  const term=norm(input);
  if(!term){warn('바코드 번호나 제품명을 입력하세요.');return}
  const code=term.replaceAll('-','');
  if(/^\d+$/.test(code)){
    if(!valid(code)){warn('번호 길이나 검증 숫자가 맞지 않습니다. 바코드 아래 숫자를 확인하세요.');return}
    const key=code.padStart(14,'0');
    if(byId.has(key)) pick(key);
    else{
      active=null;list();
      $('result').innerHTML='<h2>국내 자료에서 찾지 못했어요</h2><p class="maker">'+code+'</p>'+note('이 파일에 없는 번호입니다. 다른 국가의 자료와 최신 등록 내역은 포함되지 않을 수 있습니다.');
    }
  }else{
    active=null;list();
    // Build the name index only when needed, keeping simple lookups light.
    index??=rows.map(r=>r[2].map(d=>norm(d[0]+' '+d[1])).join('|'));
    const hits=[];
    for(let i=0;i<rows.length;i++)if(index[i].includes(term))hits.push(rows[i]);
    const priority={found:0,check:1,alias:1,hint:2,choice:3,blank:4,conflict:5};
    hits.sort((a,b)=>priority[a[1]]-priority[b[1]]);
    let count=0;
    function show(){
      count+=20;
      $('result').innerHTML='<h2>검색 결과 '+fmt(hits.length)+'개</h2><p class="maker">'+esc(input)+' · '+(hits.length?'번호와 포장을 비교한 뒤 제품을 선택하세요.':'더 짧은 이름 또는 제조사로 검색하세요.')+'</p>'+
        hits.slice(0,count).map(([key,kind,group])=>{
          const d=group.find(v=>norm(v[0]+' '+v[1]).includes(term))||group[0];
          return '<button class="select" data-id="'+key+'"><span>'+esc(d[0])+'<small>'+esc(d[1])+' · '+number(key)+'</small></span>'+pill(kind)+'</button>';
        }).join('')+(hits.length>count?'<button id="more">더 보기</button>':'');
      if($('more'))$('more').onclick=show;
    }
    show();
  }
  focusResult();
}
$('form').onsubmit=e=>{e.preventDefault();if(!byId)return;request++;lookup($('query').value.trim())};
$('query').oninput=()=>{request++;warn();resetResult()};
$('about').onclick=()=>$('help').showModal();
$('close').onclick=()=>$('help').close();
$('demos').onclick=()=>{if(byId){demo=true;list()}};
$('recent').onclick=()=>{if(byId){demo=false;list()}};
document.addEventListener('click',e=>{
  const b=e.target.closest('button');
  if(!b)return;
  if(b.dataset.id){
    request++;
    const example=demo&&$('list').contains(b);
    if(example)$('query').value='';
    pick(b.dataset.id,null,example);focusResult();
  }else if(b.dataset.choice!==undefined||b.id==='back'){
    request++;pick(active,b.id==='back'?null:Number(b.dataset.choice));focusResult();
  }else if(b.dataset.del!==undefined){tray.splice(Number(b.dataset.del),1);renderTray()}
});
async function decodePhoto(file){
  if(file.size>25*1024*1024)throw Error('large');
  const bmp=await createImageBitmap(file);
  try{
    const canvas=document.createElement('canvas');
    const ctx=canvas.getContext('2d',{willReadFrequently:true});
    const scale=Math.min(1,1920/Math.max(bmp.width,bmp.height));
    const w=Math.max(1,Math.round(bmp.width*scale)),h=Math.max(1,Math.round(bmp.height*scale));
    const hints=new Map();
    hints.set(ZXing.DecodeHintType.TRY_HARDER,true);
    hints.set(ZXing.DecodeHintType.POSSIBLE_FORMATS,['EAN_13','EAN_8','UPC_A','ITF','CODE_128'].map(k=>ZXing.BarcodeFormat[k]));
    const reader=new ZXing.MultiFormatReader();
    for(const angle of [0,Math.PI/2,-0.14,0.14]){
      canvas.width=angle===Math.PI/2?h:w;canvas.height=angle===Math.PI/2?w:h;
      ctx.fillStyle='#fff';ctx.fillRect(0,0,canvas.width,canvas.height);
      ctx.translate(canvas.width/2,canvas.height/2);ctx.rotate(angle);ctx.drawImage(bmp,-w/2,-h/2,w,h);
      const source=new ZXing.HTMLCanvasElementLuminanceSource(canvas);
      try{
        const code=reader.decode(new ZXing.BinaryBitmap(new ZXing.HybridBinarizer(source)),hints).getText();
        if(valid(code))return code;
      }catch{/* Try another orientation. */}
    }
  }finally{bmp.close()}
}
$('photo').onclick=()=>$('file').click();
$('file').onchange=async e=>{
  const file=e.target.files[0];e.target.value='';
  if(!file)return;
  const token=++request;
  $('query').value='';resetResult();
  warn('사진에서 바코드를 읽고 있어요…');
  try{
    const code=await decodePhoto(file);
    if(token!==request)return;
    if(!code)throw Error('unreadable');
    $('query').value=code;lookup(code);
  }catch(err){
    if(token===request)warn(err.message==='large'?'25MB 이하의 사진을 선택하세요.':'바코드를 읽지 못했습니다. 밝은 곳에서 가까이 찍거나 번호를 입력하세요.');
  }
};
async function start(){
  const el=$('data');
  const packed=Uint8Array.from(atob(el.textContent),ch=>ch.charCodeAt(0));
  el.remove();
  const stream=new Blob([packed]).stream().pipeThrough(new DecompressionStream('gzip'));
  rows=await new Response(stream).json();
  if(rows.length!==228037)throw Error('catalog');
  byId=new Map(rows.map(r=>[r[0],r]));
  pick(samples[0],null,true);
  $('state').textContent='오프라인 · '+fmt(rows.length)+'개';
  $('state').className='ready';
  $('go').disabled=false;$('photo').disabled=false;
}
start().catch(()=>{
  $('state').textContent='자료 열기 실패';
  $('result').textContent='최신 Chrome 또는 Edge 브라우저에서 파일을 다시 열어 주세요.';
});
