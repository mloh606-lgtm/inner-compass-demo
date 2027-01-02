
const assert = require('node:assert/strict');
const fs = require('node:fs'), {execFileSync} = require('node:child_process');
const base = process.argv[2] ? fs.readFileSync(process.argv[2],'utf8') : execFileSync('git',['show','fd3cae9ad46aecf9483d718edfd0376acea3d8c3'],{encoding:'utf8'});
const source = fs.readFileSync(process.argv[3] || 'ic-talent-management.js','utf8');
const fixture = {"d":{"organisation":{"id":"org","name":"Transport Group"},"people":[{"id":"a","name":"Adam","team":"Ops","role":"R"},{"id":"b","name":"B","team":"HR","role":"R"},{"id":"c","name":"C","team":"Ops","role":"R"}],"library":[{"id":"c1","name":"Planning","code":"PLAN","active":true,"scale_version":"1"}],"roles":[{"role_ref":"R","competency_id":"c1","required_level":3,"critical":true}],"teams":[{"team_ref":"Ops","competency_id":"c1","required_depth":2}],"coverage":[{"team_ref":"Ops","competency_id":"c1","name":"Planning","qualified":1,"required_depth":2,"confirmed_shortfall":1,"critical":true,"evidenced":2,"unverified_people":1}],"observations":[{"person_id":"a","competency_id":"c1","scale_version":"1","observed_at":"2026-01-01","observed_level":2,"validation_state":"validated"},{"person_id":"a","competency_id":"c1","scale_version":"1","observed_at":"2026-05-01","observed_level":3,"validation_state":"validated"}],"evidence":[{"id":"0","domain":"risk","person_id":"a","role_ref":"R","track_ref":"plan","title":"risk","observed_at":"2026-03-01","review_date":"2026-12-01","status":"open","validation_state":"validated","baseline":2,"latest":3,"unit":"count"},{"id":"1","domain":"development","person_id":"a","role_ref":"R","track_ref":"plan","title":"development","observed_at":"2026-03-01","review_date":"2026-12-01","status":"completed","validation_state":"validated","baseline":2,"latest":3,"unit":"count"},{"id":"2","domain":"progression","person_id":"a","role_ref":"R","track_ref":"plan","title":"progression","observed_at":"2026-03-01","review_date":"2026-12-01","status":"open","validation_state":"validated","baseline":2,"latest":3,"unit":"count"},{"id":"3","domain":"contribution","person_id":"a","role_ref":"R","track_ref":"plan","title":"contribution","observed_at":"2026-03-01","review_date":"2026-12-01","status":"completed","validation_state":"validated","baseline":2,"latest":3,"unit":"count"},{"id":"4","domain":"signal","person_id":"a","role_ref":"R","track_ref":"plan","title":"signal","observed_at":"2026-03-01","review_date":"2026-12-01","status":"open","validation_state":"validated","baseline":2,"latest":3,"unit":"count"},{"id":"5","domain":"critical_role","person_id":"a","role_ref":"R","track_ref":"plan","title":"critical_role","observed_at":"2026-03-01","review_date":"2026-12-01","status":"completed","validation_state":"validated","baseline":2,"latest":3,"unit":"count"},{"id":"6","domain":"succession","person_id":"a","role_ref":"R","track_ref":"plan","title":"succession","observed_at":"2026-03-01","review_date":"2026-12-01","status":"open","validation_state":"validated","baseline":2,"latest":3,"unit":"count"},{"id":"pending","domain":"risk","person_id":"a","role_ref":"R","track_ref":"plan","title":"risk","observed_at":"2026-03-01","review_date":"2026-12-01","status":"open","validation_state":"pending","baseline":2,"latest":3,"unit":"count"}]},"s":{"positions":[{"id":"pos","department":"Ops","is_critical":true}],"nominations":[{"person_id":"a","position_id":"pos","status":"approved","readiness":"ready_now"}]}};
const {d,s}=fixture;
function moduleFrom(src){const w={};new Function('window',src)(w);return w.ICTalentManagement}
const before=moduleFrom(base),after=moduleFrom(source);
let count=0;
const eq=(a,b,label)=>{assert.equal(JSON.stringify(a),JSON.stringify(b),label);count++};
const now=Date.parse('2027-01-03');
for(const team of ['','Ops','HR','none'])for(const comp of ['','c1'])for(let i=0;i<8;i++)for(const mode of i===2?['coverage','dependency','progress','role']:i===3?['needs','plans','effect']:[''])
 eq(after.analytics(d,i,team,comp,mode),before.analytics(d,i,team,comp,mode),'analytics '+i+'/'+team+'/'+mode);
for(const team of ['','Ops','HR','none'])for(const person of ['','a','b'])for(const succession of [null,s]){
 eq(after.investmentData(d,team,person,succession,now),before.investmentData(d,team,person,succession,now),'investment');
 for(const mode of ['teams','person','outcomes'])eq(after.investmentHTML(d,team,person,mode,succession,succession?'ready':'error',0,now),before.investmentHTML(d,team,person,mode,succession,succession?'ready':'error',0,now),'investment HTML');
}
const removeAttention=h=>h.replace(/<section><h2>Management attention<\/h2>[\s\S]*?<\/section>/,'');
const oldOverview=before.investmentHTML(d,'','','overview',s,'ready',0,now),newOverview=after.investmentHTML(d,'','','overview',s,'ready',0,now);
eq(removeAttention(newOverview),removeAttention(oldOverview),'overview non-attention content');
assert(newOverview.indexOf('Management attention')<newOverview.indexOf('Development effectiveness'));
assert(newOverview.includes('href="#settings/talent-evidence"'));
const block=(src,start,end)=>src.slice(src.indexOf(start),src.indexOf(end,src.indexOf(start)));
for(const [start,end] of [['function intelligenceData(','function competencyIntelligence('],['function developmentData(','function developmentIntelligence('],['function investmentData(','function investmentHTML('],['function analytics(','function envelope('],['function envelope(','function batches('],['async function personSuccession(','return {personSuccession']])
 eq(block(source,start,end),block(base,start,end),start+' unchanged');
// Browser-independent DOM contract harness. No network, real personal data or write RPCs.
class El {
 constructor(tag='div',attrs={},parent=null){this.tag=tag;this.attrs=attrs;this.parent=parent;this.children=[];this._text='';this._value=undefined;this.dataset={};for(const [k,v] of Object.entries(attrs))if(k.startsWith('data-'))this.dataset[k.slice(5).replace(/-([a-z])/g,(_,x)=>x.toUpperCase())]=v;this.hidden='hidden'in attrs;this.classList={toggle:(c,on)=>{const set=new Set((this.attrs.class||'').split(/\s+/).filter(Boolean));on?set.add(c):set.delete(c);this.attrs.class=[...set].join(' ')}};}
 get isConnected(){return this.parent?this.parent.isConnected:true}
 set innerHTML(html){this.children=[];this._text='';this._value=undefined;const stack=[this];for(const token of html.match(/<[^>]+>|[^<]+/g)||[]){if(token.startsWith('</')){if(stack.length>1)stack.pop();continue}if(token.startsWith('<')){const m=token.match(/^<([\w-]+)([\s\S]*?)\/?\s*>$/);if(!m)continue;let attrs={};for(const a of m[2].matchAll(/([^\s=]+)(?:\s*=\s*"([^"]*)")?/g))attrs[a[1]]=a[2]??'';const e=new El(m[1],attrs,stack.at(-1));stack.at(-1).children.push(e);if(!['input','br','hr','img','meta','link'].includes(e.tag))stack.push(e)}else stack.at(-1)._text+=token}}
 get textContent(){return this._text+this.children.map(c=>c.textContent).join('')}
 set textContent(t){this.children=[];this._text=String(t)}
 get options(){return this.querySelectorAll('option')}
 get value(){return this._value??(this.tag==='select'?this.options[0]?.attrs.value||'':this.attrs.value||'')}
 set value(v){this._value=String(v)}
 matches(s){if(s.startsWith('#'))return this.attrs.id===s.slice(1);if(s.startsWith('.'))return (this.attrs.class||'').split(/\s+/).includes(s.slice(1));if(s.startsWith('['))return s.slice(1,-1) in this.attrs;return this.tag===s}
 querySelectorAll(s){return this.children.flatMap(c=>[...(c.matches(s)?[c]:[]),...c.querySelectorAll(s)])}
 querySelector(s){return this.querySelectorAll(s)[0]||null}
 contains(e){return this===e||this.children.some(c=>c.contains(e))}
 setAttribute(k,v){this.attrs[k]=String(v)}
 replaceChildren(){this.children=[];this._text=''}
}
const tick=()=>new Promise(resolve=>setImmediate(resolve));
async function harness({org='org',hr=true,allowed=['org','other'],response=d,hash='#reports/organisation'}={}){
 const host=new El(),calls=[],location={hash},workspace={org:{id:org},has:()=>hr},w={};
 let pendingContinuity;
 const mockClient=()=>Promise.resolve({rpc:async(name,params)=>{
  calls.push({name,params});
  if(name==='ic_r03_management'&&params.p_action==='organisations')return {data:allowed.map(id=>({id,name:id}))};
  if(name==='ic_r03_management'&&params.p_action==='read')return {data:response};
  if(name==='ic_r06_succession_read')return {data:{org_id:org,positions:[],nominations:[]}};
  throw new Error('Unexpected RPC '+name);
 }});
 const mod=source.replace(/ const client=\(\)=>[^\n]+;/,' const client=mockClient;');
 new Function('window','ICWorkspace','ICOrganisation','location','document','mockClient',mod)(w,workspace,{choose:()=>{throw Error('Must use workspace organisation')},set:()=>{throw Error('Must not change organisation')}},location,{querySelector:()=>null},mockClient);
 w.ICTalentManagement.render(host);await tick();await tick();return {host,calls,workspace};
}
(async()=>{
 const {host,calls}=await harness();
 const q=s=>host.querySelector(s),tabs=host.querySelectorAll('[data-r02-tab]'),active=()=>tabs.find(b=>b.attrs['aria-pressed']==='true')?.textContent;
 eq(tabs.map(b=>b.textContent),['Overview','Discovery','Progression','Continuity','Contribution','Signals'],'six domains');
 eq(active(),'Overview','initial selection');
 assert(!q('#r02-org'));assert(calls.some(c=>c.params.p_action==='read'&&c.params.p_org==='org'));
 tabs[1].onclick();eq(active(),'Discovery','Discovery active');assert(!q('#ti-discovery-link').hidden);assert(!q('#r04-mode').hidden);
 tabs[2].onclick();eq(active(),'Progression','Progression active');assert(!q('#r02-domain-view').hidden);q('#r02-domain-view').value='4';q('#r02-domain-view').onchange();eq(active(),'Progression','career progression stays in domain');assert(q('#r05-mode').hidden);
 tabs[4].onclick();eq(active(),'Contribution','Contribution active');assert(q('#ti-discovery-link').hidden);
 tabs[5].onclick();eq(active(),'Signals','Signals active');q('#r02-domain-view').value='7';q('#r02-domain-view').onchange();eq(active(),'Signals','research stays in domain');assert(q('#r02-analytics').textContent.includes('Not validated'));
 const rejected=await harness({org:'outside'});assert(!rejected.calls.some(c=>c.params.p_action==='read'));
 const nonHR=await harness({hr:false});assert(!nonHR.calls.some(c=>c.params.p_action==='read'));
 const mismatch=await harness({response:{...d,organisation:{id:'other'}}});assert(mismatch.host.querySelector('#r02-status').textContent.includes('mismatch'));assert(!mismatch.host.querySelector('#r02-analytics'));
 const discoveryHost=new El(),discoveryWindow={},scopeCalls=[];new Function('window','ICWorkspace','ICPassport',source)(discoveryWindow,{org:{id:'org'},has:()=>true},{render:(target,scope)=>scopeCalls.push([target.attrs.id,scope])});discoveryWindow.ICTalentManagement.renderDiscovery(discoveryHost);eq(scopeCalls,[['ti-discovery-body','hr']],'embedded authorised discovery');eq(discoveryHost.querySelectorAll('a').filter(x=>x.attrs['aria-current']==='page').map(x=>x.textContent),['Discovery'],'embedded active domain');
 const direct=await harness({hash:'#reports/progression'});assert(direct.host.querySelectorAll('[data-r02-tab]').find(b=>b.attrs['aria-pressed']==='true').textContent==='Progression');
 console.log(count+' parity and navigation assertions passed, plus scope, role, mismatch and direct-route assertions.');
})().catch(e=>{console.error(e);process.exitCode=1});
