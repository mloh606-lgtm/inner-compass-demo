/* R12: read-only relationship register. No scores, portraits, or record writes. */
(function(root){
'use strict';
const arr=v=>Array.isArray(v)?v:[], esc=x=>String(x??'—').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const norm=s=>String(s??'').trim().toLowerCase(), active=s=>['assigned','open','in_progress','planned','in progress'].includes(norm(s)), completed=s=>['completed','closed'].includes(norm(s));
const distinctionLabels=Object.freeze({D:'Distinction',H:'High Potential',S:'Succession',R:'Ready Now',M:'Mentor',C:'Contribution'});
function recognition(p,records,org){
 if(!Array.isArray(records))return null;
 return records.filter(x=>x&&x.person_id===p.id&&(!org||x.org_id===org)&&Object.hasOwn(distinctionLabels,x.code));
}
function awarded(records){return Object.keys(distinctionLabels).filter(code=>arr(records).some(x=>x.code===code&&x.state==='approved'))}
const labels=['Identify','Develop','Explore','Apply','Story'];
const explanations=['Induction or entry qualification confirmed','At least one completed course','At least one live work assignment','Validated evidence of applied capability','At least three of the first four confirmed'];
const code=s=>({apx:'APX',born:'BRN',vorse:'VOR',leadersignature:'LS',pipo360:'360'}[norm(s).replace(/[^a-z0-9]/g,'')]||String(s||'ACT').replace(/[^a-z0-9]/gi,'').slice(0,3).toUpperCase()||'ACT');
const validDate=(v,now)=>!!v&&Number.isFinite(Date.parse(v))&&Date.parse(v)<=now;
function months(v,now){if(!validDate(v,now))return null;const a=new Date(v),b=new Date(now);return (b.getFullYear()-a.getFullYear())*12+b.getMonth()-a.getMonth()-(b.getDate()<a.getDate()?1:0)}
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
 for(const a of arr(ps?.actions).filter(same).filter(a=>active(a.status)))actions.push({id:a.id,kind:'passport',code:'ACT',title:a.title,status:a.status,due:a.due_date,source:'IDEAS Passport',owner:a.owner_label||a.owner_role});
 for(const r of mr.filter(r=>['development','contribution','progression'].includes(r.domain)&&active(r.status)))actions.push({id:r.id,kind:'management',code:({development:'DEV',contribution:'PRJ',progression:'REV'})[r.domain],title:r.title,status:r.status,due:r.review_date,source:'Talent evidence',owner:r.owner,domain:r.domain});
 for(const [i,a] of interventions.entries())if(active(a.status))actions.push({id:'demo-'+i,kind:'portfolio',code:({training:'TRN',coaching:'COA','project / assignment':'PRJ'})[norm(a.type)]||'ACT',title:a.title,status:a.status,source:'Illustrative portfolio',due:a.date||null});
 const appraisals=arr(d?.appraisals).filter(x=>typeof x.rating==='number'&&Number.isFinite(x.rating)&&Number.isFinite(x.scale)&&x.scale>0&&x.rating>=0&&x.rating<=x.scale&&x.period).sort(byDate);
 const age=months(d?.birth_date||c.birth_date,now);
 const profile=arr(m?.people).find(x=>x.id===p.id);
 actions.sort((a,b)=>actionRank(a,now)-actionRank(b,now)||String(a.due||'9999').localeCompare(String(b.due||'9999')));
 return {p,id:p.id,name:p.name||'Unnamed',ref:p.employee_ref,team:c.department||profile?.team||p.team||'',position:c.position||profile?.role||'',grade:c.grade||'',age:age===null?'—':Math.floor(age/12),tenure:duration(c.joined,now),role:duration(c.appointed,now),gradeTime:duration(c.gradeSince,now),appraisal:appraisals.at(-1),stages,assessments,actions,recognition:recognition(p,sources.distinctions,m?.organisation?.id||p.org_id),coverageKnown:Array.isArray(p.assignments)&&Array.isArray(bank?.assignments),actionKnown:Array.isArray(bank?.assignments)&&Array.isArray(ps?.actions)&&Array.isArray(m?.evidence)&&Array.isArray(p.assignments),portrait:!!p.career};
}
function actionRank(a,now=Date.now()){const day=new Date(now).toISOString().slice(0,10),due=String(a.due||'').slice(0,10);return due&&/^\d{4}-\d{2}-\d{2}$/.test(due)?due<day?0:1:2}
function displayDate(v){return v?String(v).slice(0,10):''}
function actionLabel(a){if(a.kind==='assessment')return a.bank?'Review assignment':'Record assessment follow-up';if(a.kind==='passport')return 'Update action';if(a.kind==='management')return 'Record progress';return 'Review portfolio item'}
function filtered(rows,f={}){const q=norm(f.q);return rows.filter(r=>(!q||norm([r.name,r.ref,r.team,r.position].join(' ')).includes(q))&&(!f.team||r.team===f.team)&&(!f.letter||norm(r.name).startsWith(norm(f.letter)))&&(!Number.isInteger(f.stage)||r.stages[f.stage]===true)&&(!f.distinction||awarded(r.recognition).includes(f.distinction))&&(!f.scope||f.scope==='all'||(f.scope==='attention'?r.actions.length>0:f.scope==='overdue'?r.actions.some(a=>actionRank(a)===0):r.actions.length===0&&r.actionKnown))).sort((a,b)=>a.name.localeCompare(b.name,undefined,{sensitivity:'base'})||String(a.id).localeCompare(String(b.id)))}
const status=s=>String(s??'Unknown').replaceAll('_',' ').replace(/^./,x=>x.toUpperCase());
let focus=null;
function setFocus(org,id,ref,assignmentId){focus={org,id,ref,assignmentId}}
function takeFocus(org){const f=focus;focus=null;return f?.org===org?f:null}
const registerStates=new Map();
const tabs=['Talent Card','Identity','Career','Relationship','Portfolio','IDEAS Passport'];
const missing='Not recorded';
function recordData(r,sources){
 const p=r.p,c=p.career||{},profile=arr(sources.management?.people).find(x=>x.id===p.id)||{},d=c.synthetic===true&&c.portrait_demo?.synthetic===true?c.portrait_demo:null;
 const allEvidence=arr(sources.management?.evidence).filter(x=>x.person_id===p.id),evidence=allEvidence.filter(x=>x.validation_state==='validated'),pending=allEvidence.filter(x=>x.validation_state==='pending');
 const hr=d?.hr_profile||{},identity={manager:c.manager||c.reporting_to||c.manager_name||profile.reporting_to,supervises:c.direct_reports||c.supervises||profile.direct_reports,responsibilities:c.responsibilities||profile.responsibilities,location:c.location,employment:c.employment,jobFamily:c.job_family||hr.job_family,qualification:c.qualification||hr.qualification,certification:c.certification||hr.certification,workingStyle:c.working_style,personality:c.personality_evidence,aspirations:c.aspirations||c.career_interest||hr.career_interest,mobility:c.mobility_preference||hr.mobility_preference};
 const history=[...arr(c.history),...arr(c.employment_history),...arr(c.career_history)].filter(x=>x&&typeof x==='object');
 const milestones=[['Appointment',c.appointed,c.position],['Joined organisation',c.joined,c.company],['Grade effective',c.gradeSince,c.grade],['Last promotion',c.lastPromotion||c.last_promotion,c.grade]].filter(x=>x[1]).map(([type,date,title])=>({type,date,title}));
 const timeline=[...history,...milestones].sort((a,b)=>String(b.date||b.start_date||'').localeCompare(String(a.date||a.start_date||'')));
 const appraisals=arr(d?.appraisals).concat(arr(c.appraisals)).slice().sort((a,b)=>byDate(b,a));
 const portfolio=evidence.filter(x=>x.domain==='contribution').map(x=>({title:x.title,date:x.observed_at,status:x.status,outcome:x.outcome,owner:x.owner})).concat(arr(d?.interventions).filter(x=>norm(x.type)==='project / assignment'));
 return {c,profile,identity,evidence,pending,timeline,appraisals,portfolio};
}
function render(host,people,sources={},opts={}){
 const rows=people.map(p=>model(p,sources)),org=opts.org;
 const st=registerStates.get(org)||{f:{q:'',team:'',letter:'',stage:null,scope:'all'},page:1,size:20,checked:new Set(),groups:new Map(),views:new Map(),group:'',scroll:0};
 registerStates.set(org,st);
 const f=st.f;if(!Array.isArray(sources.distinctions))f.distinction='';const ids=new Set(rows.map(r=>r.id));for(const id of st.checked)if(!ids.has(id))st.checked.delete(id);
 let selected=null,tab=0,selectedAction=null;
 const live=()=>root.ICWorkspace?.org?.id===org&&host.querySelector('.mp-register')===panel;
 const e=esc,teamNames=[...new Set(rows.map(r=>r.team).filter(Boolean))].sort();
 const btn=(label,attrs='')=>'<button type="button" '+attrs+'>'+label+'</button>';
 const stateText=x=>x===true?'Confirmed':x===false?'Not met in available records':'Not confirmed';
 const circles=r=>'<div class="mp-circles">'+r.stages.map((v,i)=>'<button type="button" data-mp-idea="'+i+'" data-mp-id="'+e(r.id)+'" class="mp-circle '+(v===true?'yes':v===null?'unknown':'no')+'" title="'+e(labels[i]+': '+stateText(v))+'" aria-label="'+e(labels[i]+': '+stateText(v))+'">'+(v===true?'✓':i+1)+'</button>').join('')+'</div>';
 const badges=r=>{
  if(r.recognition===null)return '<span title="Recognition source unavailable" aria-label="Recognition source unavailable">—</span>';
  const codes=awarded(r.recognition);if(!codes.length)return '<span title="No approved distinctions">—</span>';
  const mark=(label,title)=>btn(e(label),'class="mp-badge" data-mp-distinction="'+e(r.id)+'" title="'+e(title)+'" aria-label="'+e(title)+'"');
  return '<div class="mp-badges">'+codes.slice(0,codes.length>3?2:3).map(c=>mark(c,distinctionLabels[c])).join('')+(codes.length>3?mark('+'+(codes.length-2),codes.slice(2).map(c=>distinctionLabels[c]).join(', ')):'')+'</div>';
 };
 const empty=t=>'<p class="mp-empty-state">'+e(t||missing)+'</p>';
 const field=(k,v)=>'<div class="mp-field"><small>'+e(k)+'</small><strong>'+e(Array.isArray(v)?v.join(', ')||missing:v??missing)+'</strong></div>';
 const section=(title,html)=>'<section><h3>'+e(title)+'</h3>'+html+'</section>';
 const line=(a,b,c)=>'<div class="mp-detail-line"><b>'+e(a||missing)+'</b><span>'+e(b||'')+'</span><small>'+e(c||'')+'</small></div>';
 const dataList=(items)=>items.length?items.join(''):empty();
 host.innerHTML='<div class="mp-register"><div class="pagehead mp-header" id="mp-header"></div><div class="mp-fold" id="mp-fold" hidden></div><div class="mp-body" id="mp-body"></div></div>';
 const panel=host.querySelector('.mp-register'),q=s=>panel.querySelector(s),body=q('#mp-body'),fold=q('#mp-fold'),head=q('#mp-header');
 const list=()=>{const out=filtered(rows,f).filter(r=>!st.group||st.groups.get(st.group)?.has(r.id));const k=st.sort||'name',v=r=>k==='appraisal'?(r.appraisal?r.appraisal.rating/r.appraisal.scale:null):k==='stages'?r.stages.filter(x=>x===true).length:k==='assessments'?r.assessments.filter(a=>a.status==='completed').length:['tenure','role','gradeTime'].includes(k)?(r[k]==='—'?null:(Number(/(\d+)y/.exec(r[k])?.[1]||0)*12+Number(/(\d+)m/.exec(r[k])?.[1]||0))):r[k];return out.sort((a,b)=>{const x=v(a),y=v(b);if(x==null||x==='—')return y==null||y==='—'?0:1;if(y==null||y==='—')return -1;return (typeof x==='number'&&typeof y==='number'?x-y:String(x).localeCompare(String(y),undefined,{numeric:true,sensitivity:'base'}))*(st.desc?-1:1)})};
 const pageRows=()=>list().slice((st.page-1)*st.size,st.page*st.size);
 const parent=host.closest('main')||host;
 function persist(){st.scroll=parent.scrollTop}
 function openCard(r){if(opts.openPortrait&&r.portrait)opts.openPortrait(r.p)}
 function open(r,t=0,idx=null,showCard=true){if(!selected)persist();selected=r.id;tab=t;selectedAction=idx;draw();parent.scrollTop=0;if(t===0&&showCard)openCard(r)}
 function back(){selected=null;tab=0;draw();parent.scrollTop=st.scroll}
 function go(r,hash,focusKind,assignmentId){if(!live())return;st.returnRecord={id:r.id,tab};if(focusKind)setFocus(org,r.id,r.ref,assignmentId);location.hash=hash}
 function listHeader(){
  head.innerHTML='<div class="mp-title"><div><h1>My People</h1><p>Talent Relationship Management</p><a href="./talent-registrar-guide.html" target="_blank" rel="noopener">Operating guide ↗</a></div></div><div class="mp-controls"><input type="search" id="mp-search" placeholder="Search name, ID, department or position" aria-label="Search people"><select id="mp-team" aria-label="Department"><option value="">All departments</option>'+teamNames.map(t=>'<option value="'+e(t)+'">'+e(t)+'</option>').join('')+'</select><select id="mp-scope" aria-label="Relationship status"><option value="all">Everyone</option><option value="attention">Needs attention</option><option value="overdue">Overdue</option><option value="current">Up to date</option></select><select id="mp-distinction-filter" aria-label="Distinction" '+(Array.isArray(sources.distinctions)?'':'disabled')+'><option value="">All distinctions</option>'+Object.entries(distinctionLabels).map(([c,l])=>'<option value="'+c+'">'+e(l)+'</option>').join('')+'</select><select id="mp-group" aria-label="Groups"><option value="">All groups</option>'+[...st.groups.keys()].map(x=>'<option>'+e(x)+'</option>').join('')+'</select><select id="mp-views" aria-label="Saved views"><option value="">Saved views</option>'+[...st.views.keys()].map(x=>'<option>'+e(x)+'</option>').join('')+'</select>'+btn('Save view','data-save-view')+'</div><div class="mp-ideas"><b>IDEAS Stage</b>'+labels.map((x,i)=>btn('<span>'+x[0]+'</span> '+x,'data-stage="'+i+'" aria-pressed="'+(f.stage===i)+'" title="'+e(explanations[i])+'"')).join('')+'<details><summary>Guide</summary><div>'+labels.map((x,i)=>'<p><b>'+x+'</b> — '+explanations[i]+'</p>').join('')+'<p>✓ Confirmed; numbered circles indicate unconfirmed stages. Story requires three confirmed stages. Tiles are ordered by recorded due date; overdue first. Unknown dates appear last.</p></div></details></div><div class="mp-alpha" aria-label="First letter of name">'+['All',...'ABCDEFGHIJKLMNOPQRSTUVWXYZ'].map(x=>btn(x,'data-letter="'+(x==='All'?'':x)+'" aria-pressed="'+(f.letter===(x==='All'?'':x))+'"')).join('')+'</div><div class="mp-pagebar"><span id="mp-count" role="status"></span><div id="mp-pages" aria-label="Page navigation"></div><label>Rows <select id="mp-size">'+[10,20,50].map(n=>'<option'+(n===st.size?' selected':'')+'>'+n+'</option>').join('')+'</select></label></div><div class="mp-selection" id="mp-selection"></div><div id="mp-message" role="status"></div>';
  q('#mp-search').value=f.q;q('#mp-team').value=f.team;q('#mp-scope').value=f.scope;q('#mp-group').value=st.group;q('#mp-distinction-filter').value=f.distinction||'';q('#mp-distinction-filter').onchange=ev=>{f.distinction=ev.target.value;reset(false)};
  q('#mp-search').oninput=ev=>{f.q=ev.target.value;reset(false)};q('#mp-team').onchange=ev=>{f.team=ev.target.value;reset(false)};q('#mp-scope').onchange=ev=>{f.scope=ev.target.value;reset(false)};q('#mp-size').onchange=ev=>{st.size=Number(ev.target.value);reset(false)};q('#mp-group').onchange=ev=>{st.group=ev.target.value;reset(false)};
  q('#mp-views').onchange=ev=>{const v=st.views.get(ev.target.value);if(v){Object.assign(f,v.f);if(!Array.isArray(sources.distinctions))f.distinction='';st.group=v.group;st.size=v.size;st.sort=v.sort;st.desc=v.desc;st.page=1;draw()}};
 }
 const headers=['','Employee','Position','Grade','Age','Tenure','In role','In grade','Last appraisal','IDEAS Stage','Assessments','Distinctions']; const sortKeys=['','name','position','grade','age','tenure','role','gradeTime','appraisal','stages','assessments',''];
 function selection(){const el=q('#mp-selection');if(!el)return;el.innerHTML=st.checked.size?'<b>'+st.checked.size+' selected</b> '+btn('Create group','data-create-group')+' '+(st.group?btn('Remove from group','data-remove-group')+' ':'')+btn('Clear selection','data-clear-selection')+'<small>Groups and saved views are held for this signed-in workspace session.</small>':''}
 function drawList(rebuild=true){
  if(rebuild)listHeader();
  const all=list(),pages=Math.max(1,Math.ceil(all.length/st.size));st.page=Math.max(1,Math.min(st.page,pages));
  q('#mp-count').textContent=all.length+' people'+(all.length?' · '+((st.page-1)*st.size+1)+'–'+Math.min(st.page*st.size,all.length):'');
  q('#mp-pages').innerHTML=Array.from({length:pages},(_,i)=>btn(i+1,'data-mp-page="'+(i+1)+'" aria-current="'+(i+1===st.page?'page':'false')+'"')).join('');
  const rowHtml=r=>'<article class="mp-row"><div><input type="checkbox" data-check="'+e(r.id)+'" aria-label="Select '+e(r.name)+'" '+(st.checked.has(r.id)?'checked':'')+'></div><div class="mp-person">'+btn('<strong title="'+e(r.ref+' · '+r.team)+'">'+e(r.name)+'</strong>','data-mp-person="'+e(r.id)+'"')+'</div><div class="mp-position" title="'+e(r.position)+'">'+e(r.position||'—')+'</div><div class="mp-grade">'+e(r.grade||'—')+'</div>'+[r.age,r.tenure,r.role,r.gradeTime].map((x,i)=>'<div class="mp-stat" data-label="'+headers[i+4]+'">'+e(x)+'</div>').join('')+'<div class="mp-appraisal" data-label="Last appraisal"><strong>'+e(r.appraisal?r.appraisal.rating+'/'+r.appraisal.scale:'—')+'</strong><small>'+e(r.appraisal?.period||'')+'</small></div><div class="mp-stage" data-label="IDEAS Stage">'+circles(r)+'</div><div class="mp-assess" data-label="Assessments">'+btn('<strong>'+r.assessments.filter(a=>a.status==='completed').length+'/'+r.assessments.length+'</strong>','data-mp-assess="'+e(r.id)+'" title="Completed / recorded assessments'+(r.coverageKnown?'':'; partial source coverage')+'"')+(r.coverageKnown?'':'<small>Partial</small>')+'</div><div class="mp-distinction">'+badges(r)+'</div><div class="mp-actions"><span class="mp-action-caption">Actions:</span><div class="mp-tiles">'+(r.actions.length?r.actions.slice(0,8).map((a,i)=>btn(e(a.code),'class="mp-tile'+(i===0?' first':'')+'" data-mp-tile="'+i+'" data-mp-id="'+e(r.id)+'" title="'+e(a.title)+'" aria-label="'+e(a.title)+'"')).join('')+(r.actions.length>8?btn('+'+(r.actions.length-8),'data-mp-more="'+e(r.id)+'" class="mp-overflow"'):''):'<span class="mp-empty">'+(r.actionKnown?'No outstanding actions':'Action coverage not confirmed')+'</span>')+'</div></div><div class="mp-record-buttons">'+btn('Open actions →','data-mp-desk="'+e(r.id)+'"')+'</div></article>';
  body.innerHTML='<div class="mp-row mp-column-head" role="row">'+headers.map((h,i)=>'<div role="columnheader"'+(sortKeys[i]?' aria-sort="'+((st.sort||'name')===sortKeys[i]?(st.desc?'descending':'ascending'):'none')+'"':'')+'>'+(i===0?'<input type="checkbox" id="mp-check-all" aria-label="Select visible records" '+(pageRows().length&&pageRows().every(r=>st.checked.has(r.id))?'checked':'')+'>':sortKeys[i]?btn(e(h)+((st.sort||'name')===sortKeys[i]?(st.desc?' ↓':' ↑'):' ↕'),'data-sort="'+sortKeys[i]+'"'):e(h))+'</div>').join('')+'</div>'+ (pageRows().map(rowHtml).join('')||empty('No people match these filters.'));
  selection();
 }
 function reset(rebuild=true){st.page=1;drawList(rebuild)}
 function drawDetail(r){
  const data=recordData(r,sources),{c,profile,identity,evidence,pending,timeline,appraisals,portfolio}=data,all=list(),i=all.findIndex(x=>x.id===r.id);
  head.innerHTML='<div class="mp-title"><div>'+btn('← Return to My People','data-mp-back')+'<h1>'+e(r.name)+'</h1><p>'+e([r.ref,r.position,r.team,r.grade].filter(Boolean).join(' · '))+'</p></div><div class="mp-prevnext">'+btn('← Previous','data-mp-prev '+(i<=0?'disabled':''))+ '<span>'+ (i+1)+' / '+all.length+'</span>'+btn('Next →','data-mp-next '+(i<0||i>=all.length-1?'disabled':''))+'</div></div><div class="mp-tabs" role="tablist">'+tabs.map((t,n)=>btn(e(t),'role="tab" data-tab="'+n+'" aria-selected="'+(tab===n)+'"')).join('')+'</div><div class="mp-record-summary"><b>IDEAS Stage</b>'+circles(r)+'<span class="mp-summary-count">'+r.actions.length+' open actions</span><div class="mp-tiles">'+r.actions.slice(0,8).map((a,n)=>btn(e(a.code),'class="mp-tile" data-mp-detail-tile="'+n+'" title="'+e(a.title)+'" aria-label="'+e(a.title)+'"')).join('')+'</div></div>';
  let html='';
  if(tab===0)html=section('Talent Card',opts.openPortrait&&r.portrait?btn('Open original Talent Card','data-mp-portrait class="mp-primary"')+'<p>Close the Talent Card to return to the six record tabs.</p>':empty('Talent Card is not available for this record.'));
  if(tab===1)html=section('Organisational context',field('Reporting to',identity.manager)+field('Supervises',identity.supervises)+field('Responsibilities',identity.responsibilities)+field('Location',identity.location)+field('Employment',identity.employment)+field('Job family',identity.jobFamily))+section('Personal context',field('Working style',identity.workingStyle)+field('Personality evidence',identity.personality)+field('Career interest',identity.aspirations)+field('Mobility preference',identity.mobility)+field('Qualification',identity.qualification)+field('Certification / training',identity.certification))+section('Recorded assessments',dataList(r.assessments.map(a=>line(a.product,status(a.status),a.version||a.source))));
  if(tab===2)html=section('Career timeline',dataList(timeline.map(x=>line(x.type||x.title,x.date||x.start_date,x.title||x.position||x.description))))+section('Appraisal history',dataList(appraisals.map(x=>line(x.period,x.rating!=null&&x.scale!=null?x.rating+' / '+x.scale:missing,x.note||x.comment||x.notes))))+section('Current appointment',field('Previous role',c.previous)+field('Position',r.position||null)+field('Time in role',r.role)+field('Time in grade',r.gradeTime)+ '<a href="./professional.html?v=one-r00#ic2_people">Open existing career records workspace</a>');
  if(tab===3){const a=selectedAction===null?null:r.actions[selectedAction];html='<section class="mp-workdesk"><h3>Next actions</h3><div class="mp-desk-toolbar">'+btn('Record conversation','data-mp-note')+' '+btn('Schedule follow-up','data-mp-follow')+'</div><p class="mp-owner">Relationship owner: '+e(c.relationship_owner||profile.relationship_owner||missing)+'</p>'+dataList(r.actions.map((a,i)=>'<div class="mp-workline'+(selectedAction===i?' mp-active-action':'')+'">'+btn('<b>'+e(a.code)+'</b> '+e(a.title)+' <small>'+e(status(a.status))+(a.owner?' · '+e(a.owner):'')+(a.due?' · '+e(displayDate(a.due)):' · No due date')+'</small>','class="mp-queue-item" data-mp-detail-tile="'+i+'"')+btn(e(actionLabel(a)),'data-mp-run="'+i+'" class="mp-action-link"')+'</div>'))+'</section><section class="mp-timeline"><h3>Relationship timeline</h3>'+dataList([...evidence,...pending].sort((a,b)=>String(b.observed_at).localeCompare(String(a.observed_at))).map(x=>line(x.title,displayDate(x.observed_at),(x.validation_state==='pending'?'Pending validation · ':'')+(x.outcome||status(x.status)))))+'</section>';}
  if(tab===3)html+=section('Distinctions',r.recognition===null?empty('Recognition source unavailable.'):dataList(r.recognition.map(x=>line(distinctionLabels[x.code],status(x.state),[x.reason,x.target_role,x.evidence_ref,x.review_date?'Review '+x.review_date:''].filter(Boolean).join(' · ')))));
  if(tab===4)html=section('Live projects and assignments',dataList(portfolio.filter(x=>['open','assigned','in_progress','in progress'].includes(norm(x.status))).map(x=>line(x.title,status(x.status),x.outcome||x.note))))+section('Completed projects and contributions',dataList(portfolio.filter(x=>completed(x.status)).map(x=>line(x.title,x.date,x.outcome||x.note))))+section('Planned and other contributions',dataList(portfolio.filter(x=>!['open','assigned','in_progress','in progress'].includes(norm(x.status))&&!completed(x.status)).map(x=>line(x.title,status(x.status),x.outcome||x.note))));
  if(tab===5)html='<section class="mp-passport-host"><div id="mp-native-passport"></div></section>';
  fold.innerHTML='<div class="mp-detail-grid" role="tabpanel" aria-label="'+e(tabs[tab])+'">'+html+'</div>';
  if(tab===5){const target=fold.querySelector('#mp-native-passport');if(root.ICPassport)root.ICPassport.render(target,'hr',false,{personId:r.id,actionId:r.actions[selectedAction]?.kind==='passport'?r.actions[selectedAction].id:null,onBack:()=>{tab=3;draw()}});else target.innerHTML=btn('Open IDEAS Passport','data-mp-passport');}
 }
 function openAction(r,n){const a=r.actions[n];if(!a)return;selectedAction=n;
  if(a.kind==='assessment'&&a.bank){go(r,'#assessments/organisation/pipeline',true,a.id);return}
  if(a.kind==='passport'){tab=5;draw();return}
  if(a.kind==='portfolio'){tab=4;draw();return}
  if(tab!==3){tab=3;draw()}
  quickEntry(r,a,'follow');
 }
 function quickEntry(r,a,mode){
  if(!opts.submitEvidence)return;
  const old=panel.querySelector('.mp-quick');if(old)old.remove();
  const d=document.createElement('dialog');d.className='mp-quick';
  const existing=a?.kind==='management'?arr(sources.management?.evidence).find(x=>x.id===a.id&&x.person_id===r.id&&x.validation_state==='validated'):null;
  const title=mode==='note'?'Record conversation':existing?'Record progress':'Schedule follow-up';
  d.innerHTML='<form><div class="mp-quick-head"><h2>'+e(title)+'</h2>'+btn('Cancel','data-cancel')+'</div><p>'+e(r.name)+(a?' · '+e(a.title):'')+'</p><label>Purpose<select name="domain" required><option value="">Select purpose</option><option value="development">Development / coaching</option><option value="progression">Career review</option><option value="risk">Retention / wellbeing</option><option value="contribution">Project / assignment</option></select></label><label>Subject<input name="title" maxlength="240" required value="'+e(existing?.title||a?.title||'')+'"></label><label>Notes<textarea name="outcome" rows="3" maxlength="2000" required></textarea></label><div class="mp-quick-fields"><label>Accountable owner<input name="owner" maxlength="160" required value="'+e(a?.owner||'')+'"></label><label>Review date<input name="review_date" type="date" required value="'+e(displayDate(a?.due))+'"></label></div><label>Status<select name="status">'+(mode==='note'?'<option value="completed">Conversation recorded</option><option value="open">Follow-up required</option>':'<option value="open">Open</option><option value="in_progress">In progress</option>'+(existing?'<option value="completed">Completed (submit for review)</option>':''))+'</select></label><p class="mp-quick-note">Submits to the existing evidence toolkit for validation. Does not complete an assessment or automatically qualify an IDEAS stage.</p><p role="status" class="mp-quick-message"></p><button type="submit" class="mp-primary">Submit for review</button></form>';
  panel.append(d);const form=d.querySelector('form'),out=d.querySelector('[role=status]');if(existing){form.elements.domain.value=existing.domain;form.elements.domain.disabled=true}else if(a?.kind==='assessment')form.elements.domain.value='development';
  if(existing)form.elements.status.value=existing.status==='in_progress'?'in_progress':'open';
  const submissionId=root.crypto.randomUUID(),observedAt=new Date().toISOString();let busy=false;
  d.querySelector('[data-cancel]').onclick=()=>{if(!busy)d.close()};d.addEventListener('cancel',ev=>{if(busy)ev.preventDefault()});d.onclose=()=>d.remove();
  form.onsubmit=async ev=>{ev.preventDefault();if(busy||!live())return;const f=Object.fromEntries(new FormData(form));if(existing)f.domain=existing.domain;const rec={kind:'evidence',person_id:r.id,domain:f.domain,track_ref:existing?.track_ref||'trm:'+submissionId,title:f.title,status:f.status,owner:f.owner,review_date:f.review_date,observed_at:observedAt,source_system:'Inner Compass TRM',source_ref:submissionId,outcome:f.outcome};if(existing?.role_ref)rec.role_ref=existing.role_ref;
   busy=true;form.querySelector('[type=submit]').disabled=true;out.textContent='Validating…';try{await opts.submitEvidence(org,rec);if(!live()||!d.isConnected)return;out.textContent='Submitted for validation.';st.returnRecord={id:r.id,tab:3};d.close();opts.refresh?.()}catch(err){if(d.isConnected)out.textContent='Not confirmed: '+(err.message||err)}finally{busy=false;if(d.isConnected)form.querySelector('[type=submit]').disabled=false}
  };d.showModal();
 }
 function draw(){const r=rows.find(x=>x.id===selected);body.hidden=!!r;fold.hidden=!r;if(r)drawDetail(r);else drawList()}
 function promptName(message){const v=root.prompt(message);return typeof v==='string'?v.trim().slice(0,60):''}
 panel.addEventListener('change',ev=>{if(!live())return;const x=ev.target;if(x.matches('[data-check]')){if(x.checked)st.checked.add(x.dataset.check);else st.checked.delete(x.dataset.check);selection();q('#mp-check-all').checked=pageRows().every(r=>st.checked.has(r.id))}else if(x.id==='mp-check-all'){for(const r of pageRows()){if(x.checked)st.checked.add(r.id);else st.checked.delete(r.id)}drawList(false)}});
 panel.addEventListener('click',ev=>{const b=ev.target.closest('button');if(!b||b.disabled||!live())return;const d=b.dataset,r=rows.find(x=>x.id===selected),find=id=>rows.find(x=>x.id===id);
 if('mpIdea'in d){const x=find(d.mpId);if(x){const i=Number(d.mpIdea);const dialog=document.createElement('dialog');dialog.className='mp-quick';dialog.innerHTML='<div class="mp-quick-head"><h2>'+e(labels[i])+'</h2>'+btn('Return','data-idea-close')+'</div><p>'+e(x.name)+'</p><p>'+e(explanations[i])+'</p><p><strong>'+e(stateText(x.stages[i]))+'</strong></p>'+btn('Review IDEAS Passport','data-idea-review class="mp-primary"');panel.append(dialog);dialog.querySelector('[data-idea-close]').onclick=()=>dialog.close();dialog.querySelector('[data-idea-review]').onclick=()=>{dialog.close();open(x,5,null,false)};dialog.onclose=()=>dialog.remove();dialog.showModal()}}else if('mpDistinction'in d){const x=find(d.mpDistinction);if(x){open(x,3,null,false);fold.querySelector('section:last-child')?.scrollIntoView({block:'nearest'})}}else if('sort'in d){st.desc=(st.sort||'name')===d.sort?!st.desc:false;st.sort=d.sort;reset(false)}else if('stage'in d){const i=Number(d.stage);f.stage=f.stage===i?null:i;reset()}else if('letter'in d){f.letter=d.letter;reset()}else if('mpPage'in d){st.page=Number(d.mpPage);drawList(false)}else if('mpPerson'in d||'mpCard'in d){const x=find(d.mpPerson||d.mpCard);if(x)open(x)}else if('mpDesk'in d||'mpAssess'in d){const x=find(d.mpDesk||d.mpAssess);if(x)open(x,'mpDesk'in d?3:1,null,false)}else if('mpTile'in d||'mpMore'in d){const x=find(d.mpId||d.mpMore);if(x){open(x,3,'mpTile'in d?Number(d.mpTile):null,false);if('mpTile'in d)openAction(x,Number(d.mpTile))}}else if('mpBack'in d){back()}else if(r&&'tab'in d){tab=Number(d.tab);selectedAction=null;draw();if(tab===0)openCard(r)}else if(r&&('mpPrev'in d||'mpNext'in d)){const all=list(),x=all[all.findIndex(x=>x.id===r.id)+('mpPrev'in d?-1:1)];if(x){st.page=Math.floor(all.indexOf(x)/st.size)+1;open(x,tab,null,tab===0)}}else if(r&&'mpPortrait'in d){openCard(r)}else if(r&&('mpDetailTile'in d||'mpRun'in d)){openAction(r,Number(d.mpDetailTile??d.mpRun))}else if(r&&('mpNote'in d||'mpFollow'in d)){quickEntry(r,null,'mpNote'in d?'note':'follow')}else if(r&&'mpPassport'in d){go(r,'#candidates/passport',true)}
 else if('clearSelection'in d){st.checked.clear();drawList(false)}else if('createGroup'in d){const name=promptName('Name this group');if(name&&!st.groups.has(name)){st.groups.set(name,new Set(st.checked));st.checked.clear();st.group=name;reset()}}else if('removeGroup'in d){for(const id of st.checked)st.groups.get(st.group)?.delete(id);st.checked.clear();reset()}else if('saveView'in d){const name=promptName('Name this view');if(name){st.views.set(name,{f:{...f},group:st.group,size:st.size,sort:st.sort,desc:st.desc});drawList();q('#mp-views').value=name}}
 });
 if(st.returnRecord&&ids.has(st.returnRecord.id)){selected=st.returnRecord.id;tab=st.returnRecord.tab;st.returnRecord=null;}
 draw();parent.scrollTop=selected?0:st.scroll;
}
const api={recognition,awarded,model,story,filtered,recordData,actionRank,actionLabel,render,setFocus,takeFocus};root.ICMyPeople=api;if(typeof module!=='undefined')module.exports=api;
})(typeof window!=='undefined'?window:globalThis);



