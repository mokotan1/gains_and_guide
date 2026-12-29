// From the project root, run node scripts/barcode_viewer/verify.cjs after building.
const {chromium}=require('../../apps/web/node_modules/@playwright/test');
const {pathToFileURL}=require('url');
const fs=require('fs'),assert=require('assert/strict');
const dir='build/barcode-viewer-qa/';
fs.mkdirSync(dir,{recursive:true});
(async()=>{
const chrome='C:/Program Files/Google/Chrome/Application/chrome.exe';
const browser=await chromium.launch({executablePath:fs.existsSync(chrome)?chrome:undefined});
try{
for (const width of [1366,360]){
 const ctx=await browser.newContext({viewport:{width,height:width===360?800:920},deviceScaleFactor:1,hasTouch:width===360,isMobile:width===360,offline:true});
 const p=await ctx.newPage(),errors=[],net=[];
 p.setDefaultTimeout(4000);p.on('pageerror',e=>errors.push(e.message.slice(0,100)));p.on('request',r=>{if(r.url().startsWith('http'))net.push(r.url())});
 p.on('console',m=>{if(m.type()==='error')console.log(m.text().slice(0,130))});
 const url=pathToFileURL('outputs/barcode-viewer.html').href;
 await p.goto(url);await p.locator('#state.ready').waitFor({timeout:15000});
 const el=s=>p.locator(s), text=()=>el('#result').innerText(), click=s=>el(s).click();
 const query=async s=>{await el('#query').fill(s);await click('#go')};
 const snap=async name=>{await p.screenshot({path:dir+name+width+'.png',fullPage:true});assert(await p.evaluate(()=>document.documentElement.scrollWidth<=innerWidth))};
 await snap('initial');
 assert.equal(await el('#kcal').innerText(),'305');assert(await el('#add').isDisabled());
 await click('#confirm');await click('#add');assert.match(await el('#tray').innerText(),/305 kcal/);
 await query('8801001236731');assert.match(await text(),/디아망/);assert.equal(await el('#kcal').innerText(),'0');
 await el('#qty').fill('250');await click('#add');await snap('zero');
 await query('8800287260119');await el('#qty').fill('15');assert.equal(await el('#kcal').innerText(),'90');assert(await el('#add').isDisabled());
 await click('#confirm');await click('#add');assert.match(await el('#tray').innerText(),/395 kcal/);
 await query('8801007052793');assert.equal(await el('[data-choice]').count(),2);await click('[data-choice="1"]');assert.match(await text(),/사계절쌈장골드/);assert(await el('#add').isDisabled());
 await click('#recent');assert.match(await el('#list').innerText(),/제품 후보 2개/);
 await click('#confirm');await click('#back');await click('[data-choice="0"]');assert(await el('#add').isDisabled());
 await query('오뚜기밥');assert.match(await text(),/맛있는 오뚜기밥/);await snap('search');
 await query('8800000000008');assert.match(await text(),/찾지 못했어요/);
 await query('8801001236731');assert(await el('#add').isEnabled());await query('123');assert.equal(await el('#add').count(),0);assert.match(await el('#notice').innerText(),/검증/);
 await query('8809596190834');assert.match(await text(),/영양값 검토/);assert(await el('#add').isDisabled());
 await query('8801069216447');assert.match(await text(),/제품명 미확인/);
 await query('88001050');assert.match(await text(),/판정 보류/);assert.equal(await el('#add').count(),0);
 await query('00000020200107');assert.match(await text(),/영양정보가 부족/);
 await query('8801045890418');assert.equal(await el('#qty').inputValue(),'100');
 const image=await p.evaluate(()=>{
   const bits=[...document.querySelectorAll('.barcode rect')].map(r=>+r.getAttribute('x'));
   const c=document.createElement('canvas');c.width=702;c.height=300;const g=c.getContext('2d');
   g.fillStyle='#fff';g.fillRect(0,0,702,300);g.fillStyle='#000';for(const i of bits)g.fillRect(i*6,18,6,260);
   return c.toDataURL().split(',')[1];
 });
 await el('#query').fill('');await el('#file').setInputFiles({name:'synthetic.png',mimeType:'image/png',buffer:Buffer.from(image,'base64')});
 await p.waitForFunction(()=>document.querySelector('#query').value==='8801045890418');
 assert.equal(await el('#query').inputValue(),'8801045890418');
 await click('#recent');assert((await el('#list').innerText()).includes('오뚜기밥'));
 await el('#file').setInputFiles({name:'bad.png',mimeType:'image/png',buffer:Buffer.from('bad')});await p.getByText(/바코드를 읽지 못했습니다/).waitFor();assert.equal(await el('#add').count(),0);assert(await el('#tray').isVisible());
 await p.reload();await el('#state.ready').waitFor();assert(await el('#tray').isHidden());assert.deepEqual(errors,[]);assert.deepEqual(net,[]);
 await ctx.close();console.log(width,'PASS');
}
}finally{await browser.close()}
})().catch(e=>{console.log(e.message.slice(0,400),e.stack.split('\n').at(-1));process.exitCode=1})
