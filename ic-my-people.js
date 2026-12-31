/* R12: read-only relationship register. No scores, portraits, or record writes. */
(function(root){
'use strict';
const arr=v=>Array.isArray(v)?v:[], esc=x=>String(x??'—').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const norm=s=>String(s??'').trim().toLowerCase(), active=s=>['assigned','open','in_progress','planned','in progress'].includes(norm(s)), completed=s=>['completed','closed'].includes(norm(s));
const labels=['Identify','Develop','Explore','Apply','Story'];
const explanations=['Induction or entry qualification confirmed','At least one completed course','At least one live work assignment','Validated evidence of applied capability','At least three of the first four confirmed'];
const code=s=>({apx:'APX',born:'BRN',vorse:'VOR',leadersignature:'LS',pipo360:'360'}[norm(s).replace(/[^a-z0-9]/g,'')]||String(s||'ACT').replace(/[^a-z0-9]/gi,'').slice(0,3).toUpperCase()||'ACT');
const validDate=(v,now)=>!!v&&Number.isFinite(Date.parse(v))&&Date.parse(v)<=now;
function months(v,now){if(!validDate(v,now))return null;const a=new Date(v),b=new Date(now);return (b.getUTCFullYear()-a.getUTCFullYear())*12+b.getUTCMonth()-a.getUTCMonth()-(b.getUTCDate()<a.getUTCDate()?1:0)}
const duration=(v,n)=>{const m=months(v,n);return m===null?'—':Math.floor(m/12)+'y '+m%12+'m'};
const byDate=(a,b)=>String(a.period??a.observed_at??'').localeCompare(String(b.period??b.observed_at??''));
const tri=(yes,known)=>yes?true:known?false:null;
function story(stages){const yes=stages.filter(x=>x===true).length,unknown=stages.filter(x=>x===null).length;return yes>=3?true:yes+unknown<3?false:null}
function latest(records){const m=new Map();for(const r of records.slice().sort((a,b)=>byDate(b,a)||String(b.id).localeCompare(String(a.id)))){const k=JSON.stringify([r.domain,r.person_id,r.role_ref,r.track_ref]);if(!m.has(k))m.set(k,r)}return [...m.values()]}
function model(p,sources={},now=Date.now()){
 const c=p.career||{},d=c.synthetic===true&&c.portrait_demo?.synthetic===true?c.portrait_demo:null;
 const interventions=arr(d?.interventions);
 const m=sources.management,ps=sources.passport,bank=sources.bank;
 const same=x=>x.person_id===p.id;
 const mr=latest(arr(m?.evidence).filter(x=>same(x)&&x.validation_state==='validated'&&validDate(x.observed_at,now)));
 const pr=arr(ps?.requirements), pe=arr(ps?.evidence).filter(x=>same(x)&&x.validation_state==='validated'&&validDate(x.observed_at,now));
 const verified=(kind)=>pe.some(x=>{const r=pr.find(r=>r.id===x.requirement_id&&r.pathway_id===x.pathway_id&&r.version===x.version&&r.org_id===x.org_id);return r&&(!r.validity_days||now-Date.parse(x.observed_at)<=r.validity_days*86400000)&&kind(r,x)});
 const reqText=r=>[r.evidence_type,r.instrument_ref,r.curriculum_ref].map(norm).join(' ');
 const induction=verified(r=>/\b(induction|entry[ _-]?(exam|assessment|qualification))\b/.test(reqText(r)));
 const trained=interventions.some(a=>norm(a.type)==='training'&&completed(a.status))||mr.some(r=>r.domain==='development'&&/^r05:[^:]+:training:[^:]+$/.test(r.track_ref)&&completed(r.status))||verified(r=>/\b(course|training)\b/.test(reqText(r)));
 const live=interventions.some(a=>norm(a.type)==='project / assignment'&&norm(a.status)==='in progress')||mr.some(r=>r.domain==='contribution'&&r.status==='in_progress');
 const applied=verified(r=>r.evidence_type==='contribution')||mr.some(r=>r.domain==='contribution'&&completed(r.status)&&typeof r.outcome==='string'&&r.outcome.trim().length>0);
 // Missing induction/application records do not establish a negative. Known demo portfolio allows negative D/E only for that portfolio.
 const stages=[tri(induction,false),tri(trained,!!d&&Array.isArray(d.interventions)&&Array.isArray(m?.evidence)),tri(live,!!d&&Array.isArray(d.interventions)&&Array.isArray(m?.evidence)),tri(applied,false)];
 stages.push(story(stages));
 const byId=new Map();for(const a of arr(p.assignments)){if(a.id)byId.set(a.id,{id:a.id,product:a.product,status:a.status,source:a.source,version:a.version,due:a.due_date,legacy:true})}
 for(const a of arr(bank?.assignments).filter(same)){const id=a.assignment_id;if(!id)continue;const prev=byId.get(id);byId.set(id,{...prev,id,product:bank.products?.find(x=>x.id===a.product_id)?.name||prev?.product||a.product_id,status:a.status,source:a.result?.source||prev?.source,version:a.result?.version||prev?.version,due:a.due_date,bank:true})}
 const assessments=[...byId.values()].filter(a=>a.status!=='cancelled');
 if(assessments.some(a=>a.status==='completed'&&/^(induction|entry[ _-]?(exam|assessment|qualification))$/i.test(String(a.product||'').trim()))){stages[0]=true;stages[4]=story(stages.slice(0,4))}
 const actions=assessments.filter(a=>active(a.status)).map(a=>({id:a.id,kind:'assessment',code:code(a.product),title:a.product,status:a.status,due:a.due,source:'Assessment assignment',bank:a.bank}));
 for(const a of arr(ps?.actions).filter(same).filter(a=>active(a.status)))actions.push({id:a.id,kind:'passport',code:'ACT',title:a.title,status:a.status,due:a.due_date,source:'Talent Passport',owner:a.owner_label||a.owner_role});
 for(const r of mr.filter(r=>['development','contribution','progression'].includes(r.domain)&&active(r.status)))actions.push({id:r.id,kind:'management',code:({development:'DEV',contribution:'PRJ',progression:'REV'})[r.domain],title:r.title,status:r.status,due:r.review_date,source:'Talent evidence',owner:r.owner,domain:r.domain});
 for(const [i,a] of interventions.entries())if(active(a.status))actions.push({id:'demo-'+i,kind:'portfolio',code:({training:'TRN',coaching:'COA','project / assignment':'PRJ'})[norm(a.type)]||'ACT',title:a.title,status:a.status,source:'Illustrative portfolio',due:null});
 const appraisals=arr(d?.appraisals).filter(x=>typeof x.rating==='number'&&Number.isFinite(x.rating)&&Number.isFinite(x.scale)&&x.scale>0&&x.rating>=0&&x.rating<=x.scale&&x.period).sort(byDate);
 const age=months(d?.birth_date||c.birth_date,now);
 const profile=arr(m?.people).find(x=>x.id===p.id);
 return {p,id:p.id,name:p.name||'Unnamed',ref:p.employee_ref,team:c.department||profile?.team||p.team||'',position:c.position||profile?.role||'',grade:c.grade||'',age:age===null?'—':Math.floor(age/12),tenure:duration(c.joined,now),role:duration(c.appointed,now),gradeTime:duration(c.gradeSince,now),appraisal:appraisals.at(-1),stages,assessments,actions,coverageKnown:Array.isArray(p.assignments)&&Array.isArray(bank?.assignments),actionKnown:Array.isArray(bank?.assignments)&&Array.isArray(ps?.actions)&&Array.isArray(m?.evidence)&&Array.isArray(p.assignments),portrait:!!p.career};
}
function filtered(rows,f={}){const q=norm(f.q);return rows.filter(r=>(!q||norm([r.name,r.ref,r.team,r.position].join(' ')).includes(q))&&(!f.team||r.team===f.team)&&(!f.letter||norm(r.name).startsWith(norm(f.letter)))&&(!Number.isInteger(f.stage)||r.stages[f.stage]===true)&&(!f.scope||f.scope==='all'||(f.scope==='attention'?r.actions.length>0:r.actions.length===0&&r.actionKnown))).sort((a,b)=>a.name.localeCompare(b.name,undefined,{sensitivity:'base'})||String(a.id).localeCompare(String(b.id)))}
const status=s=>String(s??'Unknown').replaceAll('_',' ').replace(/^./,x=>x.toUpperCase());
let focus=null;
function setFocus(org,id,ref){focus={org,id,ref}}
function takeFocus(org){const f=focus;focus=null;return f?.org===org?f:null}
const registerStates=new Map();
const tabs=['Talent Card','Identity','Career','Relationship','Portfolio','IDEAS Passport'];
const missing='Not recorded';
function recordData(r,sources){
 const p=r.p,c=p.career||{},profile=arr(sources.management?.people).find(x=>x.id===p.id)||{},d=c.synthetic===true&&c.portrait_demo?.synthetic===true?c.portrait_demo:null;
 const evidence=arr(sources.management?.evidence).filter(x=>x.person_id===p.id&&x.validation_state==='validated');
 const history=[...arr(c.history),...arr(c.employment_history),...arr(c.career_history)].filter(x=>x&&typeof x==='object');
 const milestones=[['Appointment',c.appointed,c.position],['Joined organisation',c.joined,c.company],['Grade effective',c.gradeSince,c.grade],['Last promotion',c.lastPromotion||c.last_promotion,c.grade]].filter(x=>x[1]).map(([type,date,title])=>({type,date,title}));
 const timeline=[...history,...milestones].sort((a,b)=>String(b.date||b.start_date||'').localeCompare(String(a.date||a.start_date||'')));
 const appraisals=arr(d?.appraisals).concat(arr(c.appraisals)).slice().sort((a,b)=>byDate(b,a));
 const portfolio=evidence.filter(x=>x.domain==='contribution').map(x=>({title:x.title,date:x.observed_at,status:x.status,outcome:x.outcome,owner:x.owner})).concat(arr(d?.interventions).filter(x=>norm(x.type)==='project / assignment'));
 return {c,profile,evidence,timeline,appraisals,portfolio};
}
function render(host,people,sources={},opts={}){
 const rows=people.map(p=>model(p,sources)),org=opts.org;
 const st=registerStates.get(org)||{f:{q:'',team:'',letter:'',stage:null,scope:'all'},page:1,size:20,checked:new Set(),groups:new Map(),views:new Map(),group:'',scroll:0};
 registerStates.set(org,st);
 const f=st.f,ids=new Set(rows.map(r=>r.id));for(const id of st.checked)if(!ids.has(id))st.checked.delete(id);
 let selected=null,tab=0,selectedAction=null;
 const live=()=>root.ICWorkspace?.org?.id===org&&host.querySelector('.mp-register')===panel;
 const e=esc,teamNames=[...new Set(rows.map(r=>r.team).filter(Boolean))].sort();
 const btn=(label,attrs='')=>'<button type="button" '+attrs+'>'+label+'</button>';
 const stateText=x=>x===true?'Confirmed':x===false?'Not met in available records':'Not confirmed';
 const circles=r=>'<div class="mp-circles">'+r.stages.map((v,i)=>'<span class="mp-circle '+(v===true?'yes':v===null?'unknown':'no')+'" title="'+e(labels[i]+': '+stateText(v))+'" role="img" aria-label="'+e(labels[i]+': '+stateText(v))+'">'+(v===true?'✓':i+1)+'</span>').join('')+'</div>';
 const empty=t=>'<p class="mp-empty-state">'+e(t||missing)+'</p>';
 const field=(k,v)=>'<div class="mp-field"><small>'+e(k)+'</small><strong>'+e(Array.isArray(v)?v.join(', ')||missing:v??missing)+'</strong></div>';
 const section=(title,html)=>'<section><h3>'+e(title)+'</h3>'+html+'</section>';
 const line=(a,b,c)=>'<div class="mp-detail-line"><b>'+e(a||missing)+'</b><span>'+e(b||'')+'</span><small>'+e(c||'')+'</small></div>';
 const dataList=(items)=>items.length?items.join(''):empty();
 host.innerHTML='<div class="mp-register"><div class="pagehead mp-header" id="mp-header"></div><div class="mp-fold" id="mp-fold" hidden></div><div class="mp-body" id="mp-body"></div></div>';
 const panel=host.querySelector('.mp-register'),q=s=>panel.querySelector(s),body=q('#mp-body'),fold=q('#mp-fold'),head=q('#mp-header');
 const list=()=>filtered(rows,f).filter(r=>!st.group||st.groups.get(st.group)?.has(r.id));
 const pageRows=()=>list().slice((st.page-1)*st.size,st.page*st.size);
 const parent=host.closest('main')||host;
 function persist(){st.scroll=parent.scrollTop}
 function openCard(r){if(opts.openPortrait&&r.portrait)opts.openPortrait(r.p)}
 function open(r,t=0,idx=null,showCard=true){if(!selected)persist();selected=r.id;tab=t;selectedAction=idx;draw();parent.scrollTop=0;if(t===0&&showCard)openCard(r)}
 function back(){selected=null;tab=0;draw();parent.scrollTop=st.scroll}
 function go(r,hash,focusKind){if(!live())return;st.returnRecord={id:r.id,tab};if(focusKind)setFocus(org,r.id,r.ref);location.hash=hash}
 function listHeader(){
  head.innerHTML='<div class="mp-title"><div><h1>My People</h1><p>Talent Relationship Management</p></div><a href="#reports/organisation">Talent Intelligence</a></div><div class="mp-controls"><input type="search" id="mp-search" placeholder="Search name, ID, department or position" aria-label="Search people"><select id="mp-team" aria-label="Department"><option value="">All departments</option>'+teamNames.map(t=>'<option value="'+e(t)+'">'+e(t)+'</option>').join('')+'</select><select id="mp-scope" aria-label="Relationship status"><option value="all">Everyone</option><option value="attention">Needs attention</option><option value="current">Up to date</option></select><select id="mp-group" aria-label="Groups"><option value="">All groups</option>'+[...st.groups.keys()].map(x=>'<option>'+e(x)+'</option>').join('')+'</select><select id="mp-views" aria-label="Saved views"><option value="">Saved views</option>'+[...st.views.keys()].map(x=>'<option>'+e(x)+'</option>').join('')+'</select>'+btn('Save view','data-save-view')+'</div><div class="mp-ideas"><b>IDEAS Stage</b>'+labels.map((x,i)=>btn('<span>'+x[0]+'</span> '+x,'data-stage="'+i+'" aria-pressed="'+(f.stage===i)+'" title="'+e(explanations[i])+'"')).join('')+'<details><summary>Guide</summary><div>'+labels.map((x,i)=>'<p><b>'+x+'</b> — '+explanations[i]+'</p>').join('')+'<p>✓ Confirmed; numbered circles indicate unconfirmed stages. Story requires three confirmed stages. Tiles show recorded open actions, not priority.</p></div></details></div><div class="mp-alpha" aria-label="First letter of name">'+['All',...'ABCDEFGHIJKLMNOPQRSTUVWXYZ'].map(x=>btn(x,'data-letter="'+(x==='All'?'':x)+'" aria-pressed="'+(f.letter===(x==='All'?'':x))+'"')).join('')+'</div><div class="mp-pagebar"><span id="mp-count" role="status"></span><div id="mp-pages" aria-label="Page navigation"></div><label>Rows <select id="mp-size">'+[10,20,50].map(n=>'<option'+(n===st.size?' selected':'')+'>'+n+'</option>').join('')+'</select></label></div><div class="mp-selection" id="mp-selection"></div><div id="mp-message" role="status"></div>';
  q('#mp-search').value=f.q;q('#mp-team').value=f.team;q('#mp-scope').value=f.scope;q('#mp-group').value=st.group;
  q('#mp-search').oninput=ev=>{f.q=ev.target.value;reset(false)};q('#mp-team').onchange=ev=>{f.team=ev.target.value;reset(false)};q('#mp-scope').onchange=ev=>{f.scope=ev.target.value;reset(false)};q('#mp-size').onchange=ev=>{st.size=Number(ev.target.value);reset(false)};q('#mp-group').onchange=ev=>{st.group=ev.target.value;reset(false)};
  q('#mp-views').onchange=ev=>{const v=st.views.get(ev.target.value);if(v){Object.assign(f,v.f);st.group=v.group;st.size=v.size;st.page=1;draw()}};
 }
 const headers=['','Employee','Position / grade','Age','Tenure','In role','In grade','Last appraisal','IDEAS Stage','Assessments','Next actions','Record'];
 function selection(){const el=q('#mp-selection');if(!el)return;el.innerHTML=st.checked.size?'<b>'+st.checked.size+' selected</b> '+btn('Create group','data-create-group')+' '+(st.group?btn('Remove from group','data-remove-group')+' ':'')+btn('Clear selection','data-clear-selection')+'<small>Groups and saved views are held for this signed-in workspace session.</small>':''}
 function drawList(rebuild=true){
  if(rebuild)listHeader();
  const all=list(),pages=Math.max(1,Math.ceil(all.length/st.size));st.page=Math.max(1,Math.min(st.page,pages));
  q('#mp-count').textContent=all.length+' people'+(all.length?' · '+((st.page-1)*st.size+1)+'–'+Math.min(st.page*st.size,all.length):'');
  q('#mp-pages').innerHTML=Array.from({length:pages},(_,i)=>btn(i+1,'data-mp-page="'+(i+1)+'" aria-current="'+(i+1===st.page?'page':'false')+'"')).join('');
  const rowHtml=r=>'<article class="mp-row"><div><input type="checkbox" data-check="'+e(r.id)+'" aria-label="Select '+e(r.name)+'" '+(st.checked.has(r.id)?'checked':'')+'></div><div class="mp-person">'+btn('<strong>'+e(r.name)+'</strong><small>'+e(r.ref)+' · '+e(r.team||'—')+'</small>','data-mp-person="'+e(r.id)+'"')+'</div><div class="mp-position"><strong>'+e(r.position||'—')+'</strong><small>'+e(r.grade||'—')+'</small></div>'+[r.age,r.tenure,r.role,r.gradeTime].map((x,i)=>'<div class="mp-stat" data-label="'+headers[i+3]+'">'+e(x)+'</div>').join('')+'<div class="mp-appraisal" data-label="Last appraisal"><strong>'+e(r.appraisal?r.appraisal.rating+'/'+r.appraisal.scale:'—')+'</strong><small>'+e(r.appraisal?.period||'')+'</small></div><div class="mp-stage" data-label="IDEAS Stage">'+circles(r)+'</div><div class="mp-assess" data-label="Assessments">'+btn('<strong>'+r.assessments.filter(a=>a.status==='completed').length+'/'+r.assessments.length+'</strong>','data-mp-person="'+e(r.id)+'" title="Completed / recorded assessments'+(r.coverageKnown?'':'; partial source coverage')+'"')+(r.coverageKnown?'':'<small>Partial</small>')+'</div><div class="mp-actions" data-label="Next actions"><div class="mp-tiles">'+(r.actions.length?r.actions.slice(0,8).map((a,i)=>btn(e(a.code),'class="mp-tile" data-mp-tile="'+i+'" data-mp-id="'+e(r.id)+'" title="'+e(a.title)+'" aria-label="'+e(a.title)+'"')).join('')+(r.actions.length>8?btn('+'+(r.actions.length-8),'data-mp-more="'+e(r.id)+'" class="mp-overflow"'):''):'<span class="mp-empty">'+(r.actionKnown?'None recorded':'Not confirmed')+'</span>')+'</div></div><div class="mp-record-buttons">'+btn('Talent Card','data-mp-card="'+e(r.id)+'" '+(!opts.openPortrait||!r.portrait?'disabled':''))+btn('Open','data-mp-person="'+e(r.id)+'"')+'</div></article>';
  body.innerHTML='<div class="mp-row mp-column-head">'+headers.map((h,i)=>'<div>'+(i===0?'<input type="checkbox" id="mp-check-all" aria-label="Select visible records" '+(pageRows().length&&pageRows().every(r=>st.checked.has(r.id))?'checked':'')+'>':e(h))+'</div>').join('')+'</div>'+ (pageRows().map(rowHtml).join('')||empty('No people match these filters.'));
  selection();
 }
 function reset(rebuild=true){st.page=1;drawList(rebuild)}
 function drawDetail(r){
  const data=recordData(r,sources),{c,profile,evidence,timeline,appraisals,portfolio}=data,all=list(),i=all.findIndex(x=>x.id===r.id);
  head.innerHTML='<div class="mp-title"><div>'+btn('← My People','data-mp-back')+'<h1>'+e(r.name)+'</h1><p>'+e([r.ref,r.position,r.team,r.grade].filter(Boolean).join(' · '))+'</p></div><div class="mp-prevnext">'+btn('← Previous','data-mp-prev '+(i<=0?'disabled':''))+ '<span>'+ (i+1)+' / '+all.length+'</span>'+btn('Next →','data-mp-next '+(i<0||i>=all.length-1?'disabled':''))+'</div></div><div class="mp-tabs" role="tablist">'+tabs.map((t,n)=>btn(e(t),'role="tab" data-tab="'+n+'" aria-selected="'+(tab===n)+'"')).join('')+'</div>';
  let html='';
  if(tab===0)html=section('Talent Card',opts.openPortrait&&r.portrait?btn('Open original Talent Card','data-mp-portrait class="mp-primary"')+'<p>Close the Talent Card to return to the six record tabs.</p>':empty('Talent Card is not available for this record.'));
  if(tab===1)html=section('Organisational context',field('Department',r.team||null)+field('Position',r.position||null)+field('Grade',r.grade||null)+field('Reporting to',c.reporting_to||c.manager_name||profile.reporting_to)+field('Supervises',c.direct_reports||c.supervises||profile.direct_reports)+field('Responsibilities',c.responsibilities||profile.responsibilities))+section('Personal context',field('Working style',c.working_style)+field('Personality evidence',c.personality_evidence)+field('Aspirations',c.aspirations||c.career_interest)+field('Mobility preference',c.mobility_preference)+field('Tenure',r.tenure))+section('Recorded assessments',dataList(r.assessments.map(a=>line(a.product,status(a.status),a.version||a.source))));
  if(tab===2)html=section('Career timeline',dataList(timeline.map(x=>line(x.type||x.title,x.date||x.start_date,x.title||x.position||x.description))))+section('Appraisal history',dataList(appraisals.map(x=>line(x.period,x.rating!=null&&x.scale!=null?x.rating+' / '+x.scale:missing,x.comment||x.notes))))+section('Current appointment',field('Position',r.position||null)+field('Time in role',r.role)+field('Time in grade',r.gradeTime)+ '<a href="./professional.html?v=one-r00#ic2_people">Open existing career records workspace</a>');
  if(tab===3){const a=selectedAction===null?null:r.actions[selectedAction];html=section('IDEAS Stage',circles(r)+dataList(labels.map((x,i)=>line(x,stateText(r.stages[i]),explanations[i]))))+section('Relationship ownership and follow-ups',field('Relationship owner',c.relationship_owner||profile.relationship_owner)+dataList(r.actions.map((a,i)=>btn('<b>'+e(a.code)+'</b> '+e(a.title)+' <small>'+e(status(a.status))+' · '+e(a.owner||missing)+' · '+e(a.due||missing)+'</small>','class="mp-queue-item" data-mp-detail-tile="'+i+'" aria-pressed="'+(selectedAction===i)+'"')))+(a?'<div class="mp-action-detail">'+field('Source',a.source)+field('Due date',a.due)+field('Owner',a.owner)+btn('Open source workflow','data-mp-workflow')+'</div>':''))+section('Activity history',dataList(evidence.slice().sort((a,b)=>String(b.observed_at).localeCompare(String(a.observed_at))).map(x=>line(x.title,x.observed_at,x.outcome||status(x.status)))));}
  if(tab===4)html=section('Live projects and assignments',dataList(portfolio.filter(x=>active(x.status)).map(x=>line(x.title,status(x.status),x.outcome||x.note))))+section('Completed projects and contributions',dataList(portfolio.filter(x=>completed(x.status)).map(x=>line(x.title,x.date,x.outcome||x.note))))+section('Other recorded contributions',dataList(portfolio.filter(x=>!active(x.status)&&!completed(x.status)).map(x=>line(x.title,status(x.status),x.outcome||x.note))));
  if(tab===5)html=section('IDEAS qualification',circles(r)+dataList(labels.map((x,i)=>line(x,stateText(r.stages[i]),explanations[i]))))+'<section class="mp-passport-host"><div id="mp-native-passport"></div></section>';
  fold.innerHTML='<div class="mp-detail-grid" role="tabpanel" aria-label="'+e(tabs[tab])+'">'+html+'</div>';
  if(tab===5){const target=fold.querySelector('#mp-native-passport');if(root.ICPassport)root.ICPassport.render(target,'hr',false,{personId:r.id,onBack:()=>{tab=3;draw()}});else target.innerHTML=btn('Open IDEAS Passport','data-mp-passport');}
 }
 function draw(){const r=rows.find(x=>x.id===selected);body.hidden=!!r;fold.hidden=!r;if(r)drawDetail(r);else drawList()}
 function promptName(message){const v=root.prompt(message);return typeof v==='string'?v.trim().slice(0,60):''}
 panel.addEventListener('change',ev=>{if(!live())return;const x=ev.target;if(x.matches('[data-check]')){if(x.checked)st.checked.add(x.dataset.check);else st.checked.delete(x.dataset.check);selection();q('#mp-check-all').checked=pageRows().every(r=>st.checked.has(r.id))}else if(x.id==='mp-check-all'){for(const r of pageRows()){if(x.checked)st.checked.add(r.id);else st.checked.delete(r.id)}drawList(false)}});
 panel.addEventListener('click',ev=>{const b=ev.target.closest('button');if(!b||b.disabled||!live())return;const d=b.dataset,r=rows.find(x=>x.id===selected),find=id=>rows.find(x=>x.id===id);
 if('stage'in d){const i=Number(d.stage);f.stage=f.stage===i?null:i;reset()}else if('letter'in d){f.letter=d.letter;reset()}else if('mpPage'in d){st.page=Number(d.mpPage);drawList(false)}else if('mpPerson'in d||'mpCard'in d){const x=find(d.mpPerson||d.mpCard);if(x)open(x)}else if('mpTile'in d||'mpMore'in d){const x=find(d.mpId||d.mpMore);if(x)open(x,3,'mpTile'in d?Number(d.mpTile):null,false)}else if('mpBack'in d){back()}else if(r&&'tab'in d){tab=Number(d.tab);selectedAction=null;draw();if(tab===0)openCard(r)}else if(r&&('mpPrev'in d||'mpNext'in d)){const all=list(),x=all[all.findIndex(x=>x.id===r.id)+('mpPrev'in d?-1:1)];if(x){st.page=Math.floor(all.indexOf(x)/st.size)+1;open(x,tab,null,tab===0)}}else if(r&&'mpPortrait'in d){openCard(r)}else if(r&&'mpDetailTile'in d){selectedAction=Number(d.mpDetailTile);draw()}else if(r&&'mpPassport'in d){go(r,'#candidates/passport',true)}else if(r&&'mpWorkflow'in d){const a=r.actions[selectedAction];if(!a)return;if(a.kind==='passport')go(r,'#candidates/passport',true);else if(a.kind==='assessment'&&!a.bank)openCard(r);else if(a.kind==='assessment')go(r,'#assessments/organisation/pipeline',true);else if(a.kind==='portfolio')openCard(r);else if(a.kind==='management')go(r,'#reports/'+a.domain,false)}
 else if('clearSelection'in d){st.checked.clear();drawList(false)}else if('createGroup'in d){const name=promptName('Name this group');if(name&&!st.groups.has(name)){st.groups.set(name,new Set(st.checked));st.checked.clear();st.group=name;reset()}}else if('removeGroup'in d){for(const id of st.checked)st.groups.get(st.group)?.delete(id);st.checked.clear();reset()}else if('saveView'in d){const name=promptName('Name this view');if(name){st.views.set(name,{f:{...f},group:st.group,size:st.size});drawList();q('#mp-views').value=name}}
 });
 if(st.returnRecord&&ids.has(st.returnRecord.id)){selected=st.returnRecord.id;tab=st.returnRecord.tab;st.returnRecord=null;}
 draw();parent.scrollTop=selected?0:st.scroll;
}
const api={model,story,filtered,recordData,render,setFocus,takeFocus};root.ICMyPeople=api;if(typeof module!=='undefined')module.exports=api;
})(typeof window!=='undefined'?window:globalThis);

