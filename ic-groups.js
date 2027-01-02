/* R15.44 — reusable organisation-scoped talent groups. */
(function(root){
'use strict';
const e=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const arr=v=>Array.isArray(v)?v:[];
const today=()=>new Intl.DateTimeFormat('en-CA',{timeZone:'Asia/Kuala_Lumpur',year:'numeric',month:'2-digit',day:'2-digit'}).format(new Date());
const activeGroups=d=>arr(d?.groups).filter(g=>!g.closed_at);
const periods=(d,id)=>arr(d?.memberships).filter(m=>m.group_id===id);
const memberIds=(d,id)=>periods(d,id).filter(m=>!m.to_date).map(m=>m.person_id);
function actionStats(evidence,id){
 const latest=new Map();for(const x of arr(evidence)){if(!String(x.track_ref||'').startsWith('trm:group:'+id+':')||x.validation_state==='rejected')continue;const prev=latest.get(x.track_ref);if(!prev||((x.validation_state==='validated')!==(prev.validation_state==='validated')?x.validation_state==='validated':String(x.observed_at)>=String(prev.observed_at)))latest.set(x.track_ref,x)}
 const all=[...latest.values()];return {total:all.length,completed:all.filter(x=>x.validation_state==='validated'&&['completed','closed'].includes(x.status)).length,pending:all.filter(x=>x.validation_state==='pending').length,development:all.filter(x=>x.domain==='development').length};
}
const peopleFor=(d,id,people)=>{const ids=new Set(memberIds(d,id));return arr(people).filter(p=>ids.has(p.id))};
const memberships=(d,id)=>arr(d?.memberships).filter(m=>m.person_id===id).map(m=>({...m,group:arr(d?.groups).find(g=>g.id===m.group_id)})).filter(m=>m.group);
const states=new Map(),pending=new Map();
function startAdmission(org,ids){pending.set(org,[...new Set(ids)])}
function focusGroup(org,id){states.set(org,{id,tab:'members',q:'',type:'',dept:'',grade:'',distinction:'',assessment:'',otherGroup:''})}
const name=p=>p?.name||p?.display_name||'Unknown person';
const department=p=>p?.career?.department||p?.team||'';
const grade=p=>p?.career?.grade||p?.grade||'';
const label=(text,body)=>'<label>'+e(text)+body+'</label>';
const input=(n,v='',a='')=>'<input name="'+n+'" value="'+e(v)+'" '+a+'>';
const area=(n,v='',a='')=>'<textarea name="'+n+'" '+a+'>'+e(v)+'</textarea>';
const opt=(v,l=v,active=false)=>'<option value="'+e(v)+'" '+(active?'selected':'')+'>'+e(l)+'</option>';
const button=(s,a='',cls='')=>'<button type="button" '+a+' class="'+cls+'">'+e(s)+'</button>';
const nav='<nav class="ic-one-tabs ac-people-nav" aria-label="People navigation"><a href="#candidates">My People</a><a href="#candidates/groups" class="is-active" aria-current="page">Groups</a><a href="#candidates/actions">Action Centre</a><a href="#candidates/history">Activity History</a></nav>';
const categoryNames=['Talent pool','Succession','Intake','Development','Career','Special purpose','Custom'];
const statuses=m=>m.to_date?'Ended':'Active';
const table=(headers,rows)=>'<div class="icg-scroll"><table><thead><tr>'+headers.map(h=>'<th scope="col">'+e(h)+'</th>').join('')+'</tr></thead><tbody>'+rows.join('')+(rows.length?'':'<tr><td colspan="'+headers.length+'">No matching records.</td></tr>')+'</tbody></table></div>';
const cells=(xs)=>'<tr>'+xs.map(x=>'<td>'+x+'</td>').join('')+'</tr>';
function formDialog(host,title,html,onSubmit,live){
 const dialog=document.createElement('dialog');dialog.className='icg-dialog';dialog.innerHTML='<form><header><h2>'+e(title)+'</h2>'+button('Cancel','data-cancel')+'</header>'+html+'<p role="status" class="icg-message"></p><button class="icg-primary" type="submit">Save</button></form>';host.append(dialog);
 const f=dialog.querySelector('form'),out=f.querySelector('[role=status]'),submit=f.querySelector('[type=submit]');let busy=false;
 dialog.querySelector('[data-cancel]').onclick=()=>{if(!busy)dialog.close()};dialog.oncancel=ev=>{if(busy)ev.preventDefault()};dialog.onclose=()=>dialog.remove();
 f.onsubmit=async ev=>{ev.preventDefault();if(busy||!live())return;busy=true;submit.disabled=true;out.textContent='Saving…';try{await onSubmit(Object.fromEntries(new FormData(f)),f);if(dialog.isConnected)dialog.close()}catch(err){if(dialog.isConnected)out.textContent=err.message||String(err)}finally{busy=false;submit.disabled=false}};
 dialog.showModal();return dialog;
}
function assignDialog(host,d,g,people,live,done){
 const ps=peopleFor(d,g.id,people);if(!ps.length)return;
 const batch=root.crypto.randomUUID(),observed=new Date().toISOString();
 formDialog(host,'Assign group action — '+g.name,'<div class="icg-formgrid">'+label('Purpose','<select name="domain" required>'+['development','progression','risk','contribution'].map(x=>opt(x,({development:'Development / coaching',progression:'Career review',risk:'Retention / wellbeing',contribution:'Project / assignment'})[x])).join('')+'</select>')+label('Review date',input('review_date','','type="date" required'))+label('Subject',input('title','','maxlength="240" required'))+label('Accountable owner',input('owner','','maxlength="160" required'))+'</div>'+label('Notes',area('outcome','','required maxlength="2000"'))+'<p>Current members are selected. Uncheck anyone who should not receive this action.</p><div class="icg-checks">'+ps.map(p=>'<label><input type="checkbox" name="person_ids" value="'+e(p.id)+'" checked> '+e(name(p))+' <small>'+e(department(p))+'</small></label>').join('')+'</div>',async(f,form)=>{
  const ids=[...form.querySelectorAll('[name=person_ids]:checked')].map(x=>x.value);if(!ids.length)throw Error('Select at least one member.');
  delete f.person_ids;await root.ICWorkspace.groups('assign',{...f,group_id:g.id,revision:g.revision,person_ids:ids,batch_id:batch,observed_at:observed});if(live())done(ids.length);
 },live)
}
function render(host,people,source,opts={}){
 const org=opts.org,st=states.get(org)||{id:'',tab:'members',q:'',type:'',dept:'',grade:'',distinction:'',assessment:'',otherGroup:''};states.set(org,st);
 let data=source,checked=new Set(),notice='',busy=false;const byId=new Map(people.map(p=>[p.id,p]));
 host.innerHTML='<div class="icg"><header class="pagehead"><h1>Groups</h1></header>'+nav+'<div data-icg-body></div></div>';
 const panel=host.querySelector('.icg'),body=panel.querySelector('[data-icg-body]'),live=()=>panel.isConnected&&root.ICWorkspace.org?.id===org&&root.ICWorkspace.has('hr_admin')&&location.hash==='#candidates/groups';
 const current=()=>arr(data.groups).find(g=>g.id===st.id);
 const refresh=async()=>{const [fresh,sources]=await Promise.all([root.ICWorkspace.groups('read'),root.ICWorkspace.myPeopleSources().catch(()=>null)]);if(!live())return;data=fresh;if(sources)opts.management=sources.management;draw()};
 function groupForm(g){formDialog(panel,g?'Edit group':'Create group',label('Group name',input('name',g?.name,'required maxlength="120"'))+label('Category','<select name="category" required>'+[...new Set([...categoryNames,g?.category].filter(Boolean))].map(x=>opt(x,x,x===(g?.category||'Talent pool'))).join('')+'</select>')+label('Description',area('description',g?.description,'maxlength="1000"')),async f=>{const r=await root.ICWorkspace.groups(g?'edit':'create',g?{...f,group_id:g.id,revision:g.revision}:f);if(!live())return;st.id=r.group_id;st.tab=g?st.tab:'admission';st.q='';notice=g?'Group updated.':'Group created. Select people to admit.';await refresh();if(!g&&pending.has(org))open(st.id,'admission')},live)}
 function endOrAdmit(g,admit){
  const ids=[...checked];if(!ids.length)return;
  formDialog(panel,(admit?'Admit ':'End membership for ')+ids.length+' selected people',label(admit?'Admission date':'End date',input('date',today(),'type="date" required max="'+today()+'"'))+label(admit?'Admission reason':'Reason for ending membership',area('reason','','required maxlength="2000"')),async f=>{await root.ICWorkspace.groups(admit?'admit':'end',{...f,person_ids:ids,group_id:g.id,revision:g.revision});checked.clear();pending.delete(org);st.tab='members';notice=ids.length+(admit?' admitted.':' memberships ended.');await refresh()},live);
 }
 function correct(g,m){formDialog(panel,'Correct membership — '+name(byId.get(m.person_id)),label('From',input('from_date',m.from_date,'type="date" required max="'+today()+'"'))+(m.to_date?label('To',input('to_date',m.to_date,'type="date" required max="'+today()+'"')):'')+label('Admission reason',area('admission_reason',m.admission_reason,'required maxlength="2000"'))+(m.to_date?label('End reason',area('end_reason',m.end_reason,'required maxlength="2000"')):'')+label('Correction reason',area('correction_reason','','required maxlength="2000"')),async f=>{await root.ICWorkspace.groups('correct',{...f,to_date:f.to_date||null,group_id:g.id,revision:g.revision,membership_id:m.id,membership_revision:m.revision});notice='Membership corrected; audit retained.';await refresh()},live)}
 function close(g){formDialog(panel,'Close '+g.name,'<p>Ends all current memberships today. Previous periods and assignments are retained.</p>'+label('Reason',area('reason','','required maxlength="2000"')),async f=>{await root.ICWorkspace.groups('close',{...f,group_id:g.id,revision:g.revision});checked.clear();st.tab='history';notice='Group closed.';await refresh()},live)}
 function draw(){
  if(!live())return;const g=current(),gs=arr(data.groups),ms=arr(data.memberships);const message='<p role="status" class="icg-message">'+e(notice)+'</p>';
  if(!g){
   const found=gs.filter(x=>(!st.q||[x.name,x.category,x.description].join(' ').toLowerCase().includes(st.q.toLowerCase()))&&(!st.type||x.category===st.type));
   body.innerHTML='<div class="icg-metrics"><span>Groups <b>'+gs.length+'</b></span><span>Active groups <b>'+activeGroups(data).length+'</b></span><span>Current memberships <b>'+ms.filter(m=>!m.to_date).length+'</b></span><span>Past periods <b>'+ms.filter(m=>m.to_date).length+'</b></span></div>'+message+'<div class="icg-tools">'+button('+ Create group','data-create','icg-primary')+'<input data-search type="search" placeholder="Search groups" aria-label="Search groups" value="'+e(st.q)+'"><select data-type aria-label="Category">'+opt('','All categories')+[...new Set(gs.map(x=>x.category))].sort().map(x=>opt(x,x,x===st.type)).join('')+'</select></div>'+table(['Group','Category','Members','History','Status'],found.map(x=>cells([button(x.name,'data-group="'+e(x.id)+'"','icg-link'),e(x.category),button(String(memberIds(data,x.id).length),'data-group="'+e(x.id)+'"','icg-link'),button(String(periods(data,x.id).filter(m=>m.to_date).length),'data-history="'+e(x.id)+'"','icg-link'),x.closed_at?'Closed':'Active'])));
   body.querySelector('[data-search]').oninput=ev=>{st.q=ev.target.value;draw();const i=body.querySelector('[data-search]');i.focus();i.setSelectionRange(i.value.length,i.value.length)};body.querySelector('[data-type]').onchange=ev=>{st.type=ev.target.value;draw()};return;
  }
  const gm=periods(data,g.id),ids=new Set(memberIds(data,g.id)),s=st.tab,stats=actionStats(opts.management?.evidence,g.id);let ps=people.filter(p=>s==='admission'?!ids.has(p.id):ids.has(p.id));
  const q=st.q.toLowerCase(),matching=p=>(!q||[name(p),department(p),grade(p),p.employee_ref,p.career?.position].join(' ').toLowerCase().includes(q))&&(!st.dept||department(p)===st.dept)&&(!st.grade||grade(p)===st.grade)&&(!st.distinction||arr(opts.distinctions).some(x=>x.person_id===p.id&&x.state==='approved'&&x.code===st.distinction))&&(!st.assessment||(st.assessment==='completed'?arr(p.assignments).some(a=>a.status==='completed'):arr(p.assignments).some(a=>['assigned','in_progress'].includes(a.status))))&&(!st.otherGroup||memberIds(data,st.otherGroup).includes(p.id));
  ps=ps.filter(matching).sort((a,b)=>name(a).localeCompare(name(b)));
  const choice=(key,l,values)=>'<select data-filter="'+key+'" aria-label="'+e(l)+'">'+opt('',l)+values.map(([v,t])=>opt(v,t,st[key]===v)).join('')+'</select>';
  const filters='<div class="icg-tools"><input data-search type="search" placeholder="Search people" aria-label="Search people" value="'+e(st.q)+'">'+choice('dept','All departments',[...new Set(people.map(department).filter(Boolean))].sort().map(x=>[x,x]))+choice('grade','All grades',[...new Set(people.map(grade).filter(Boolean))].sort().map(x=>[x,x]))+choice('distinction','All distinctions',[['H','High Potential'],['S','Succession'],['R','Ready Now'],['M','Mentor'],['C','Contribution'],['D','Distinction']])+choice('assessment','All assessment statuses',[['completed','Has completed assessment'],['outstanding','Has outstanding assessment']])+choice('otherGroup','All group memberships',activeGroups(data).filter(x=>x.id!==g.id).map(x=>[x.id,x.name]))+'</div>';
  body.innerHTML='<div class="icg-tools">'+button('‹ Groups','data-back')+'<h2>'+e(g.name)+'</h2><span>'+e(g.category)+' · '+(g.closed_at?'Closed':'Active')+'</span><span class="icg-spacer"></span>'+button('Edit group','data-edit')+(!g.closed_at?button('Close group','data-close'):'')+'</div>'+(g.description?'<p>'+e(g.description)+'</p>':'')+'<div class="icg-metrics"><button data-tab="members">Current members <b>'+ids.size+'</b></button><button data-tab="admission" '+(g.closed_at?'disabled':'')+'>Available <b>'+people.filter(p=>!ids.has(p.id)).length+'</b></button><button data-tab="history">Past periods <b>'+gm.filter(m=>m.to_date).length+'</b></button>'+ '<span>Group actions completed <b>'+ (opts.management?stats.completed+' / '+stats.total:'—')+'</b></span>'+button('Open Action Centre','data-actions')+(!g.closed_at&&ids.size?button('+ Group action','data-assign','icg-primary'):'')+'</div>'+message+'<div class="icg-tabs">'+['members','admission','history'].map(t=>'<button data-tab="'+t+'" aria-pressed="'+(s===t)+'" '+(t==='admission'&&g.closed_at?'disabled':'')+'>'+e(({members:'Members',admission:'Admission',history:'History'})[t])+'</button>').join('')+'</div>'+filters;
  if(s==='history'){
   body.innerHTML+=table(['Person','From','To','Admission / end reason','Status',''],gm.filter(m=>matching(byId.get(m.person_id)||{})).map(m=>cells([e(name(byId.get(m.person_id))),e(m.from_date),e(m.to_date||'Ongoing'),e(m.admission_reason)+(m.end_reason?'<small>End: '+e(m.end_reason)+'</small>':''),statuses(m),button('Correct','data-correct="'+e(m.id)+'"')])));
  }else{
   body.innerHTML+='<div class="icg-tools"><span data-count>'+checked.size+' selected</span>'+button('Select visible','data-all')+button('Clear selection','data-clear')+(!g.closed_at?button(s==='admission'?'Admit selected':'End membership','data-membership','icg-primary'):'')+'</div>'+table(['','Person','Department','Grade',s==='members'?'From':'Reference',s==='members'?'':''],ps.map(p=>{const m=gm.find(x=>x.person_id===p.id&&!x.to_date);return cells(['<input type="checkbox" data-person="'+e(p.id)+'" aria-label="Select '+e(name(p))+'" '+(checked.has(p.id)?'checked':'')+'>',e(name(p)),e(department(p)),e(grade(p)),e(s==='members'?m?.from_date:p.employee_ref),m?button('Correct','data-correct="'+e(m.id)+'"'):''])}));
  }
  body.querySelector('[data-search]').oninput=ev=>{st.q=ev.target.value;draw();const i=body.querySelector('[data-search]');i.focus();i.setSelectionRange(i.value.length,i.value.length)};body.querySelectorAll('[data-filter]').forEach(x=>x.onchange=()=>{st[x.dataset.filter]=x.value;draw()});
  body.querySelectorAll('[data-person]').forEach(x=>x.onchange=()=>{x.checked?checked.add(x.dataset.person):checked.delete(x.dataset.person);body.querySelector('[data-count]').textContent=checked.size+' selected'});
 }
 function open(id,tab='members'){st.id=id;st.tab=tab;st.q='';st.dept=st.grade=st.distinction=st.assessment=st.otherGroup='';checked.clear();if(pending.has(org)&&!current()?.closed_at){st.tab='admission';const has=new Set(memberIds(data,id));for(const p of pending.get(org))if(byId.has(p)&&!has.has(p))checked.add(p)}draw()}
 panel.addEventListener('click',ev=>{const b=ev.target.closest('button');if(!b||b.disabled||!live()||busy)return;const d=b.dataset,g=current();
 if('create'in d)groupForm(null);else if('group'in d)open(d.group);else if('history'in d)open(d.history,'history');else if('back'in d){st.id='';st.q='';checked.clear();draw()}else if(g){if('edit'in d)groupForm(g);else if('close'in d)close(g);else if('tab'in d){st.tab=d.tab;checked.clear();draw()}else if('all'in d){body.querySelectorAll('[data-person]').forEach(x=>checked.add(x.dataset.person));draw()}else if('clear'in d){checked.clear();draw()}else if('membership'in d)endOrAdmit(g,st.tab==='admission');else if('correct'in d){const m=periods(data,g.id).find(x=>x.id===d.correct);if(m)correct(g,m)}else if('actions'in d){root.ICActivityDesk.setFilter(org,{groupId:g.id});location.hash='#candidates/actions'}else if('assign'in d)assignDialog(panel,data,g,people,live,n=>{notice=n+' actions submitted for validation.';refresh().catch(err=>{notice=err.message;draw()})})}
 });
 if(st.id&&!current())st.id='';
 if(pending.has(org)&&current()&&!current().closed_at)open(st.id,'admission');else draw();
}
function renderIntelligence(host,data,model,management,org){
 const work=root.ICActivityModel.work(model),gs=arr(data.groups);
 host.innerHTML='<div class="icg"><header class="pagehead"><h1>Group Intelligence</h1></header><nav class="ic-one-tabs"><a href="#reports/organisation">Talent Intelligence</a><a href="#reports/operations">Talent Operations</a><a href="#reports/groups" class="is-active" aria-current="page">Group Intelligence</a></nav><div class="icg-tools"><a href="#candidates/groups">Manage groups</a></div>'+table(['Group','Current members','Open actions (current members)','Group actions completed','Development actions','Pending validation'],gs.map(g=>{const ids=new Set(memberIds(data,g.id)),stats=actionStats(management?.evidence,g.id);return cells([button(g.name,'data-intel-group="'+e(g.id)+'"','icg-link'),String(ids.size),String(work.filter(r=>ids.has(r.personId)).length),management?stats.completed+' / '+stats.total:'—',management?String(stats.development):'—',management?String(stats.pending):'—'])}))+'</div>';host.querySelectorAll('[data-intel-group]').forEach(b=>b.onclick=()=>{if(root.ICWorkspace.org?.id!==org)return;focusGroup(org,b.dataset.intelGroup);location.hash='#candidates/groups'});
}
const api={actionStats,renderIntelligence,activeGroups,periods,memberIds,peopleFor,memberships,render,startAdmission,focusGroup,assignDialog};root.ICGroups=api;if(typeof module!=='undefined')module.exports=api;
})(typeof window!=='undefined'?window:globalThis);
