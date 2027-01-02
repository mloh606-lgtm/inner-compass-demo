// Browser-based regression fixture; no production credentials or network calls.
const assert = require('node:assert/strict');
const fs = require('node:fs'), http = require('node:http'), path = require('node:path');
const { chromium } = require('playwright');
const root=path.resolve(__dirname,'..'), read=p=>fs.readFileSync(path.join(root,p),'utf8');
const raw=read('tests/ti-universal.test.cjs');
const fixture=JSON.parse(raw.match(/const fixture = (.*);\nconst \{d,s\}/)[1]);
const {d,s}=fixture;
d.people.forEach((p,i)=>Object.assign(p,{name:['Amina Example','Bala Example','Chen Example'][i],employee_ref:'QA-00'+(i+1)}));
Object.assign(s,{org_id:'org',positions:[{id:'pos',title:'Operations Director',department:'Ops',incumbent_name:'Amina Example',incumbent_id:'a',is_key:true,is_critical:true,criticality_reason:'Continuity planning'}],nominations:[{id:'nom',person_id:'b',person_name:'Bala Example',position_id:'pos',status:'approved',readiness:'ready_now',review_due:'2027-06-30'}],people:d.people});
const pathway={id:'path',version:1,org_id:'org',status:'approved',name:'QA pathway'};
const requirements=[[1,'identity'],[2,'career'],[3,'assessment'],[4,'observation'],[4,'contribution'],[5,'management_review']].map(([gate,evidence_type],i)=>({id:'req'+i,pathway_id:'path',version:1,org_id:'org',gate,mandatory:true,evidence_type}));
const ps={people:d.people,pathways:[pathway],assignments:d.people.map(p=>({person_id:p.id,pathway_id:'path',version:1})),requirements,evidence:[],actions:[],current_sources:[],asOf:'2027-01-03'};
d.people.forEach((p,i)=>requirements.slice(0,i+1).forEach(r=>ps.evidence.push({id:p.id+'-'+r.id,person_id:p.id,pathway_id:'path',version:1,org_id:'org',requirement_id:r.id,observed_at:'2026-12-28',validation_state:i===0?'pending':'validated',source_kind:'manual',source_ref:'QA evidence'})));
const w=read('workspace.html');
const styles=[...w.matchAll(/<style\b([^>]*)>([\s\S]*?)<\/style>|<link[^>]+href="\.\/([^"?]+\.css)(?:\?[^"]*)?"[^>]*>/g)].map(m=>m[2]!==undefined?'<style '+m[1]+'>'+m[2]+'</style>':'<style>'+read(m[3])+'</style>').join('\n');
const mod=read('ic-talent-management.js').replace(/ const client=\(\)=>[^\n]+;/,' const client=mockClient;');
assert(mod.includes('const client=mockClient;'));
const js=s=>'<script>'+s.replace(/<\/script/gi,'<\\/script')+'</script>';
const shell=w.match(/<div class="shell"><aside class="sidebar">[\s\S]*?<main><div id="view"><\/div><\/main><\/div>/)[0].replace(/<script>[\s\S]*?<\/script>/g,'').replace('<strong id="breadcrumb">Home','<strong id="breadcrumb">Talent Intelligence');
const setup='const fixture='+JSON.stringify(fixture)+';const ps='+JSON.stringify(ps)+';'+
"window.ICWorkspace={org:{id:'org',name:'Transport Group'},has:()=>true,transport:false,esc:x=>String(x??'').replace(/[&<>\"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','\"':'&quot;',\"'\":'&#39;'}[c])),passport:async(action)=>{if(action==='read')return ps;throw Error('QA is read-only')}};window.ICOrganisation={choose:()=>{throw Error('Wrong organisation path')},set:()=>{throw Error('Wrong organisation path')}};const mockClient=()=>Promise.resolve({rpc:async(name,p)=>{if(p.p_action==='organisations')return {data:[{id:'org',name:'Transport Group'}]};if(name==='ic_r03_management'&&p.p_action==='read')return {data:fixture.d};if(name==='ic_r06_succession_read')return {data:fixture.s};return {error:{message:'QA is read-only'}}}});";
const boot="function qaRender(){const v=document.querySelector('#view');ICOne.nav(document.querySelector('.sidebar nav'),'reports');if(location.hash==='#reports/discovery')ICTalentManagement.renderDiscovery(v);else ICTalentManagement.render(v)}window.addEventListener('hashchange',qaRender);qaRender();";
const html='<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Isolated Intelligence QA</title>'+styles+'</head><body class="ic-one">'+shell+js(setup)+['ic-one-shell.js','ic-discovery.js','ic-passport.js'].map(p=>js(read(p))).join('')+js(mod)+js(boot)+'</body></html>';
const server=http.createServer((req,res)=>{res.setHeader('Content-Type','text/html; charset=utf-8');res.end(html)});
const out=path.join(root,'ti-qa-screens');fs.mkdirSync(out,{recursive:true});
(async()=>{
 await new Promise(r=>server.listen(0,'127.0.0.1',r));const url='http://127.0.0.1:'+server.address().port;
 const browser=await chromium.launch({headless:true});const page=await browser.newPage({viewport:{width:1366,height:768}});
 const errors=[];page.on('pageerror',e=>errors.push(e.message));
 await page.route('**/*',route=>route.request().url().startsWith(url)?route.continue():route.abort());
 const check=async(name)=>{
   await page.locator('.ti-domains').waitFor();
   const rects=await page.locator('.ti-domains').evaluate(el=>{const r=el.getBoundingClientRect();return {w:r.width,client:el.clientWidth,scroll:el.scrollWidth,x:r.x,doc:document.documentElement.scrollWidth,viewport:innerWidth}});
   assert(rects.scroll<=rects.client+2,'Domain bar overflows: '+name+' '+JSON.stringify(rects));assert(rects.doc<=rects.viewport+2,'Document overflows: '+name+' '+JSON.stringify(rects));
   await page.screenshot({path:path.join(out,name+'.png'),fullPage:true});
   console.log(name+': '+JSON.stringify(rects));
 };
 try{
  await page.goto(url+'/#reports/organisation');await page.locator('#r02-analytics').getByText('Management attention',{exact:true}).waitFor();await check('01-overview');
  for(const [label,marker,name] of [['Discovery','Coverage','02-discovery'],['Progression','Development','03-progression'],['Continuity','Succession coverage matrix','04-continuity'],['Contribution','Contribution','05-contribution'],['Signals','Risk','06-signals']]){
    await page.locator('.ti-domains').getByRole('button',{name:label,exact:true}).click();
    await page.locator('#r02-analytics').getByText(marker,{exact:false}).first().waitFor();assert.equal(await page.locator('.ti-domains').getByRole('button',{name:label,exact:true}).getAttribute('aria-pressed'),'true');await check(name);
  }
  await page.locator('.ti-domains').getByRole('button',{name:'Discovery',exact:true}).click();await page.locator('#ti-discovery-link').selectOption('#reports/discovery');await page.locator('#ps-rows tr').first().waitFor();await check('07-discovery-register');await page.locator('#ps-queue').click();await check('08-discovery-queue');
  await page.setViewportSize({width:1122,height:794});await page.goto(url+'/#reports/organisation');await page.locator('#r02-analytics').getByText('Management attention',{exact:true}).waitFor();await check('09-overview-a4-viewport');
  assert.deepEqual(errors,[]);console.log('Visual browser fixture passed six domains, Discovery register and queue, and two viewport checks. No live backend used.');
 }finally{await browser.close();server.close()}
})().catch(e=>{console.error(e);server.close();process.exitCode=1});
