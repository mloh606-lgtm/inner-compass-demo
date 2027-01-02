/* R15.47 increment 6: group coaching, one note and two views. */
(function(root){'use strict';
const el=(tag,text)=>{const x=document.createElement(tag);if(text!=null)x.textContent=text;return x};
const button=(label,fn)=>{const x=el('button',label);x.type='button';x.onclick=fn;return x};
const day=()=>new Intl.DateTimeFormat('en-CA',{timeZone:'Asia/Kuala_Lumpur',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(new Date()).filter(p=>p.type!=='literal').reduce((a,p)=>(a[p.type]=p.value,a),{});
function history(host,rows,{person=false}={}){
 host.replaceChildren();if(!rows.length){host.append(el('p','No coaching notes recorded.'));return}
 const table=el('table'),head=el('thead'),tr=el('tr'),body=el('tbody');
 table.style.width='100%';['Date',person?'Group':'Candidate','Coaching notes'].forEach(v=>tr.append(el('th',v)));head.append(tr);
 for(const n of rows){const r=el('tr'),note=el('td',n.note);note.style.cssText='white-space:pre-wrap;overflow-wrap:anywhere';r.append(el('td',n.date),el('td',person?n.group_name:n.person_name),note);body.append(r)}
 table.append(head,body);host.append(table);
}
async function mountHistory(host,workspace,person,live){
 if(!workspace.has('coach'))return;host.textContent='Loading coaching notes…';
 try{const records=await workspace.groupCoachingNotes('person',{person});if(live()&&host.isConnected&&workspace.has('coach'))history(host,records,{person:true})}
 catch(_){if(live()&&host.isConnected)host.textContent='Coaching notes unavailable. Refresh to retry.'}
}
async function mount(host,{workspace,active,initialGroup=null}){
 const org=workspace.org?.id,live=()=>active()&&workspace.org?.id===org&&(workspace.has('coach')||workspace.has('hr_admin'))&&host.isConnected;
 host.textContent='Loading coaching groups…';let groups;
 try{
 groups=workspace.has('coach')?await workspace.groupCoachingNotes('directory'):[];
 if(initialGroup&&workspace.has('hr_admin')){
  const existing=groups.find(g=>g.id===initialGroup.id),assigned=new Set((existing?.members||[]).map(p=>p.id));
  groups=[{id:initialGroup.id,name:initialGroup.name,closed:!!initialGroup.closed,members:initialGroup.clients.map(p=>({...p,assigned:assigned.has(p.id)})),canRead:!!existing}];
 }else if(workspace.has('hr_admin')){
  const [roster,people]=await Promise.all([workspace.groups('read'),workspace.transport?workspace.rpc('professional',null,{},org).then(d=>d?.snapshot?.people||d?.people):workspace.coachingPeople()]);
  const known=new Map(groups.map(g=>[g.id,g])),byPerson=new Map(people.map(p=>[p.id,p]));
  for(const g of roster.groups.filter(g=>String(g.category).toLowerCase()==='coaching')){
   const existing=known.get(g.id),assigned=new Set((existing?.members||[]).map(p=>p.id));
   const members=roster.memberships.filter(m=>m.group_id===g.id&&!m.to_date&&byPerson.has(m.person_id)).map(m=>({...byPerson.get(m.person_id),assigned:assigned.has(m.person_id)}));
   known.set(g.id,{id:g.id,name:g.name,closed:!!g.closed_at,members,canRead:!!existing});
  }
  groups=[...known.values()];
 }
 }catch(_){if(live())host.textContent='Coaching groups unavailable. Refresh to retry.';return}
 if(!live())return;
 const directory=el('section'),title=el('h2','Coaching groups'),search=el('input'),list=el('div'),panel=el('section');panel.className='ic-group-notes-panel';
 search.type='search';search.placeholder='Find coaching group';search.setAttribute('aria-label','Find coaching group');
 directory.append(title,search,list);host.replaceChildren(directory,panel);panel.hidden=true;
 function drawGroups(){const q=search.value.trim().toLowerCase();list.replaceChildren();const table=el('table'),h=el('thead'),tr=el('tr'),b=el('tbody');table.style.width='100%';['Group','Candidates','Status'].forEach(v=>tr.append(el('th',v)));h.append(tr);
 for(const g of groups.filter(g=>g.name.toLowerCase().includes(q))){const r=el('tr'),c=el('td');c.append(button(g.name,()=>open(g)));r.append(c,el('td',String(g.members.length)),el('td',g.closed?'Closed':'Active'));b.append(r)}
 table.append(h,b);list.append(table);if(!b.children.length)list.append(el('p','No coaching groups available.'))}
 search.oninput=drawGroups;drawGroups();
 let revision=0;
 async function open(g){
 if(!live())return;const rev=++revision,valid=()=>live()&&rev===revision;directory.hidden=true;panel.hidden=false;let selected=null,records=[],pending=null,busy=false,loaded=false,loadFailed=false,mode='soap';
 const soapFields=[['S — Subjective','Candidate’s perspective and concerns'],['O — Objective','Observations and evidence'],['A — Assessment','Coach’s professional interpretation'],['P — Plan','Agreed actions and follow-up']];
 const back=button('‹ Coaching groups',()=>{if(busy||!canLeave())return;++revision;panel.replaceChildren();panel.hidden=true;directory.hidden=false}),heading=el('h2',g.name),left=el('section'),find=el('input'),members=el('div'),dialog=el('dialog'),header=el('header'),title=el('div'),name=el('h3','Coaching notes'),identity=el('p'),controls=el('div'),close=button('Close',()=>{if(!busy&&canLeave())dismiss()}),form=el('form'),date=el('input'),note=el('textarea'),soap=el('div'),free=el('label','Coaching notes'),modes=el('div'),soapButton=button('SOAP notes',()=>switchMode('soap')),freeButton=button('Free-form notes',()=>switchMode('free')),save=el('button','Save note'),saveNext=el('button','Save & next'),feedback=el('p'),historyTitle=el('h3','Previous coaching notes'),historyHost=el('div'),footer=el('div'),body=el('div'),resize=button('↘ Drag to resize',()=>{}),previous=button('‹ Previous candidate',()=>move(-1)),next=button('Next candidate ›',()=>move(1)),all=button('All group notes',()=>openCandidate(null));
 left.className='ic-note-workbench-roster';members.className='ic-group-notes-members';dialog.className='ic-coaching-note-dialog ic-note-workbench';dialog.setAttribute('aria-label','Coaching notes');header.className='ic-note-dialog-header';identity.className='ic-group-note-identity';controls.className='ic-note-dialog-controls';modes.className='ic-note-formats';soap.className='ic-note-soap-fields';footer.className='ic-note-dialog-footer';body.className='ic-note-dialog-body';resize.className='ic-note-resize-handle';resize.title='Drag to resize the window, or use arrow keys';resize.setAttribute('aria-label','Resize coaching notes window using arrow keys or drag');historyHost.className='ic-note-history';
 find.type='search';find.placeholder='Find candidate';find.setAttribute('aria-label','Find candidate');date.type='date';date.required=true;note.maxLength=10000;note.rows=5;save.type=saveNext.type='submit';save.className=saveNext.className='ic-group-notes-save';feedback.setAttribute('role','status');
 const fields=soapFields.map(([label,hint])=>{const L=el('label',label),field=el('textarea');field.rows=2;field.maxLength=10000;field.placeholder=hint;L.className='ic-group-notes-field';L.append(field);soap.append(L);return field});
 const addNote=button('+ Add note',()=>beginNote()),cancelNote=button('Cancel',()=>{if(!canLeave())return;resetDraft();form.hidden=true;updateNavigation();addNote.focus()}),writeStatus=el('p'),permission=el('p');permission.className='ic-note-permission';permission.setAttribute('role','status');addNote.className='ic-note-add-primary';writeStatus.className='ic-note-workbench-status';writeStatus.setAttribute('role','status');const dl=el('label','Session date ');dl.className='ic-group-notes-date';dl.append(date);free.className='ic-group-notes-field';free.append(note);modes.append(soapButton,freeButton);const actions=el('div');actions.className='ic-note-save-row';actions.append(save,saveNext,cancelNote,feedback);form.append(modes,dl,soap,free,actions);form.hidden=true;
 const groupTitle=el('h3',g.name),groupSubtitle=el('p',g.members.length+' candidates · Coaching notes');groupSubtitle.className='ic-group-note-identity';title.append(groupTitle,groupSubtitle);controls.append(close);header.append(title,controls);const navigation=el('div');navigation.className='ic-note-candidate-nav';navigation.append(previous,next);footer.append(navigation,resize);const split=el('div'),candidateHeader=el('div'),candidateIdentity=el('div');split.className='ic-note-workbench-split';candidateHeader.className='ic-note-workbench-candidate';candidateIdentity.append(name,identity);candidateHeader.append(candidateIdentity,addNote);body.append(candidateHeader,permission,writeStatus,form,historyTitle,historyHost);left.append(el('h3','Candidates'),find,members,all);split.append(left,body);dialog.append(header,split,footer);const launch=button('Open coaching notes',()=>openCandidate(g.members[0]||null));launch.className='ic-note-add';panel.replaceChildren(...(initialGroup?[launch,dialog]:[back,heading,launch,dialog]));
 function today(){const d=day();return d.year+'-'+d.month+'-'+d.day}
 function dirty(){return !!note.value.trim()||fields.some(f=>f.value.trim())}
 function canLeave(){if(busy)return false;return !dirty()||confirm(pending?'The save was not confirmed. Discard this draft?':'Discard unsaved coaching note?')}
 function resetDraft(){pending=null;note.value='';fields.forEach(f=>{f.value=''});date.value=today();date.max=today();setLocked(false);form.dataset.soapDirty='false';feedback.textContent=''}
 function setLocked(locked){for(const x of [note,date,...fields,soapButton,freeButton])x.disabled=locked}
 function setMode(value){if(busy||pending)return;mode=value;soap.hidden=mode!=='soap';free.hidden=mode!=='free';soapButton.setAttribute('aria-pressed',String(mode==='soap'));freeButton.setAttribute('aria-pressed',String(mode==='free'))}
 function switchMode(value){if(value===mode||busy||pending)return;if(dirty()&&!confirm('Switch note format and discard this unsaved draft?'))return;resetDraft();setMode(value)}
 function serialise(){if(mode==='free')return note.value.trim();return fields.some(f=>f.value.trim())?soapFields.map(([label],i)=>label+'\n'+(fields[i].value.trim()||'—')).join('\n\n'):''}
 function dismiss(){resetDraft();form.hidden=true;dialog.close();selected=null;drawMembers();if(!initialGroup){++revision;panel.replaceChildren();panel.hidden=true;directory.hidden=false}else launch.focus()}
 function drawMembers(){members.replaceChildren();const q=find.value.trim().toLowerCase();
 for(const p of g.members.filter(p=>[p.name,p.employee_ref].join(' ').toLowerCase().includes(q))){const row=button('',()=>openCandidate(p)),label=el('span'),count=el('small',loaded&&p.assigned!==false?String(records.filter(n=>n.person_id===p.id).length):'—');row.className='ic-note-person';row.setAttribute('aria-pressed',String(p.id===selected?.id));label.append(el('strong',p.name),el('small',p.employee_ref||''));count.className='ic-note-person-count';count.title='Recorded notes';row.append(label,count);members.append(row)}
 if(!members.children.length)members.append(el('p','No matching candidates.'))}
 function drawHistory(){const coach=workspace.has('coach'),readable=coach&&selected?.assigned!==false&&g.canRead!==false;historyTitle.textContent=selected?'Previous coaching notes':'Group coaching notes';historyTitle.hidden=historyHost.hidden=!readable;permission.dataset.state=readable?(mayWrite(selected)?'write':'read'):'blocked';permission.textContent=!coach?'You cannot read or add coaching notes. Your account is not authorised as a coach.':!readable?'You cannot read or add coaching notes. You are not assigned to '+(selected?'this candidate':'this group')+'.':g.closed?'Read-only: this coaching group is closed.':!selected?'You can read your group notes. Select a candidate to add a note.':'You can read your previous notes and add a coaching note.';if(!readable){historyHost.replaceChildren();return}if(loaded)history(historyHost,selected?records.filter(n=>n.person_id===selected.id):records);else historyHost.textContent=loadFailed?'Previous notes could not be loaded. Reopen the group to retry.':'Loading previous notes…'}
 function mayWrite(p){return !!p&&!g.closed&&p.assigned!==false&&g.canRead!==false&&workspace.has('coach')}
 function candidateIndex(){return g.members.findIndex(p=>p.id===selected?.id)}
 function updateNavigation(){const i=candidateIndex();previous.disabled=busy||i<=0;next.disabled=busy||i<0||i>=g.members.length-1;saveNext.disabled=busy||next.disabled;save.disabled=busy;close.disabled=busy;cancelNote.disabled=busy;addNote.disabled=busy||!mayWrite(selected);addNote.hidden=form.hidden===false||!selected;addNote.title=mayWrite(selected)?'Add coaching note':g.closed?'Group closed':'Authorised coach assignment required'}
 function select(p){selected=p;resetDraft();setMode(mode);form.hidden=true;writeStatus.textContent='';name.textContent=p?p.name:'All group notes';identity.textContent=p?[p.employee_ref,p.career?.position,p.career?.department].filter(Boolean).join(' · '):g.name;drawMembers();drawHistory();updateNavigation()}
 function beginNote(){if(!valid()||busy||!mayWrite(selected))return;writeStatus.textContent='';resetDraft();setMode(mode);form.hidden=false;updateNavigation();(mode==='soap'?fields[0]:note).focus()}
 function openCandidate(p){if(!valid()||busy||!canLeave())return;select(p);if(!dialog.open)dialog.showModal()}
 function move(delta){const i=candidateIndex()+delta;if(i<0||i>=g.members.length||!canLeave())return;select(g.members[i])}
 async function reload(){try{const result=await workspace.groupCoachingNotes('group',{group:g.id});if(!valid())return;records=result;loaded=true;loadFailed=false;drawMembers();drawHistory()}catch(_){if(valid()){loaded=false;loadFailed=true;drawHistory()}}}
 let dragging=null,moving=null;header.tabIndex=0;header.title='Drag the title bar to move this window';header.setAttribute('aria-label','Drag the title bar to move the window, or use arrow keys');
 function moveTo(r,x,y){const left=Math.max(0,Math.min(Math.max(0,root.innerWidth-r.width),x)),top=Math.max(0,Math.min(Math.max(0,root.innerHeight-r.height),y));Object.assign(dialog.style,{margin:'0',left:left+'px',top:top+'px',right:'auto',bottom:'auto',width:r.width+'px',height:r.height+'px'})}
 header.addEventListener('pointerdown',event=>{if(event.button!==0||event.target.closest('button,input,select,a'))return;event.preventDefault();const r=dialog.getBoundingClientRect();moving={id:event.pointerId,x:event.clientX,y:event.clientY,r};header.setPointerCapture(event.pointerId)});
 header.addEventListener('pointermove',event=>{if(!moving||moving.id!==event.pointerId)return;moveTo(moving.r,moving.r.left+event.clientX-moving.x,moving.r.top+event.clientY-moving.y)});
 for(const type of ['pointerup','pointercancel','lostpointercapture'])header.addEventListener(type,()=>{moving=null});
 header.addEventListener('keydown',event=>{if(event.target!==header)return;const delta={ArrowLeft:[-20,0],ArrowRight:[20,0],ArrowUp:[0,-20],ArrowDown:[0,20]}[event.key];if(!delta)return;event.preventDefault();const r=dialog.getBoundingClientRect();moveTo(r,r.left+delta[0],r.top+delta[1])});
 function resizeTo(r,w,h){const maxW=Math.max(1,root.innerWidth-r.left-8),maxH=Math.max(1,root.innerHeight-r.top-8);const minW=Math.min(420,maxW),minH=Math.min(300,maxH);Object.assign(dialog.style,{margin:'0',left:r.left+'px',top:r.top+'px',right:'auto',bottom:'auto',width:Math.max(minW,Math.min(maxW,w))+'px',height:Math.max(minH,Math.min(maxH,h))+'px'})}
 resize.addEventListener('pointerdown',event=>{if(event.button!==0)return;event.preventDefault();const r=dialog.getBoundingClientRect();dragging={id:event.pointerId,x:event.clientX,y:event.clientY,r};resize.setPointerCapture(event.pointerId);resizeTo(r,r.width,r.height)});
 resize.addEventListener('pointermove',event=>{if(!dragging||event.pointerId!==dragging.id)return;resizeTo(dragging.r,dragging.r.width+event.clientX-dragging.x,dragging.r.height+event.clientY-dragging.y)});
 for(const type of ['pointerup','pointercancel','lostpointercapture'])resize.addEventListener(type,()=>{dragging=null});
 resize.addEventListener('keydown',event=>{const delta={ArrowLeft:[-20,0],ArrowRight:[20,0],ArrowUp:[0,-20],ArrowDown:[0,20]}[event.key];if(!delta)return;event.preventDefault();const r=dialog.getBoundingClientRect();resizeTo(r,r.width+delta[0],r.height+delta[1])});
 dialog.addEventListener('cancel',event=>{event.preventDefault();if(!busy&&canLeave())dismiss()});
 find.oninput=drawMembers;form.oninput=()=>{form.dataset.soapDirty=String(dirty())};
 form.onsubmit=async event=>{event.preventDefault();if(!valid()||busy||!mayWrite(selected))return;const value=serialise();if(!value)return void(feedback.textContent='Enter a coaching note.');if(value.length>10000)return void(feedback.textContent='Coaching note exceeds 10,000 characters.');const advance=event.submitter===saveNext;
 const payload={group:g.id,person:selected.id,note:value,date:date.value};if(!pending)pending={...payload,id:crypto.randomUUID()};
 if(pending.note!==payload.note||pending.date!==payload.date){feedback.textContent='Retry the unchanged note first to avoid duplicates.';return}
 busy=true;setLocked(true);updateNavigation();feedback.textContent='Saving…';
 try{await workspace.groupCoachingNotes('save',pending);if(!valid())return;const i=candidateIndex();resetDraft();setLocked(true);await reload();if(!valid())return;if(advance&&i+1<g.members.length){busy=false;select(g.members[i+1]);if(mayWrite(selected))beginNote()}else{form.hidden=true;writeStatus.textContent='Note saved.'}}
 catch(_){if(valid())feedback.textContent='Save not confirmed. Retry the same note.'}
 finally{busy=false;if(valid()){if(!pending)setLocked(false);updateNavigation()}}
 };
 drawMembers();setMode('soap');openCandidate(g.members[0]||null);if(workspace.has('coach')&&g.canRead!==false)await reload();
 }

 if(initialGroup){const target=groups.find(g=>g.id===initialGroup.id);if(target)await open(target);else host.textContent='Group unavailable.'}
}
async function mountRegister(host,{workspace,active}){
 const org=workspace.org?.id,live=()=>active()&&host.isConnected&&workspace.org?.id===org&&workspace.has('coach');
 host.replaceChildren();const section=el('section'),title=el('h2','Coaching notes'),tools=el('div'),search=el('input'),group=el('select'),from=el('input'),to=el('input'),clear=button('Clear',()=>{search.value=group.value=from.value=to.value='';paint()}),status=el('p'),register=el('div');section.className='ic-coaching-notes-register';tools.className='ic-coaching-notes-tools';register.className='ic-coaching-notes-results';status.className='ic-coaching-notes-status';status.setAttribute('role','status');section.append(title,tools,status,register);host.append(section);
 if(!workspace.has('coach')){tools.hidden=true;status.textContent='You cannot read coaching notes. Your account is not authorised as a coach.';return}
 search.type='search';search.placeholder='Search candidate, group or note text';search.setAttribute('aria-label','Search coaching notes');group.setAttribute('aria-label','Filter coaching group');from.type=to.type='date';from.setAttribute('aria-label','Notes from date');to.setAttribute('aria-label','Notes to date');const lab=(name,node)=>{const l=el('label',name);l.append(node);return l};const opt=(v,label)=>{const o=el('option',label);o.value=v;group.append(o)};opt('','All groups');tools.append(search,group,lab('From',from),lab('To',to),clear);
 let records=[],failed=0,ready=false;
 function paint(){if(!live()||!ready)return;register.replaceChildren();const q=search.value.trim().toLowerCase(),rows=records.filter(n=>(!group.value||n.group_id===group.value)&&(!from.value||n.date>=from.value)&&(!to.value||n.date<=to.value)&&(!q||[n.person_name,n.group_name,n.date,n.note].join(' ').toLowerCase().includes(q)));status.textContent=rows.length+' of '+records.length+' authorised notes'+(failed?' · '+failed+' group'+(failed===1?'':'s')+' could not be loaded; results may be incomplete.':'');
 if(!rows.length){register.append(el('p','No matching coaching notes.'));return}
 const table=el('table'),head=el('thead'),tr=el('tr'),body=el('tbody');['Date','Candidate','Group','Coaching note'].forEach(v=>tr.append(el('th',v)));head.append(tr);for(const n of rows){const row=el('tr'),cell=el('td'),detail=el('details'),note=String(n.note??''),summary=el('summary',note.replace(/\s+/g,' ').slice(0,150)+(note.replace(/\s+/g,' ').length>150?'…':'')),full=el('div',note);full.className='ic-coaching-note-full';detail.append(summary,full);cell.append(detail);row.append(el('td',n.date),el('td',n.person_name),el('td',n.group_name),cell);body.append(row)}table.append(head,body);register.append(table)}
 search.oninput=paint;group.onchange=from.onchange=to.onchange=paint;status.textContent='Loading authorised coaching notes…';try{const groups=await workspace.groupCoachingNotes('directory');if(!live())return;const collected=[];for(let i=0;i<groups.length;i+=6){const batch=await Promise.allSettled(groups.slice(i,i+6).map(g=>workspace.groupCoachingNotes('group',{group:g.id})));if(!live())return;for(const result of batch){if(result.status==='fulfilled'&&Array.isArray(result.value))collected.push(...result.value);else failed++}}records=[...new Map(collected.map(n=>[n.id,n])).values()].sort((a,b)=>String(b.date).localeCompare(String(a.date))||String(b.created_at).localeCompare(String(a.created_at)));const labels=new Map(groups.map(g=>[g.id,g.name]));for(const n of records)if(!labels.has(n.group_id))labels.set(n.group_id,n.group_name);for(const [id,name] of [...labels].sort((a,b)=>String(a[1]).localeCompare(String(b[1]))))opt(id,name);ready=true;paint()}catch(_){if(live())status.textContent='Coaching notes could not be loaded. Reopen Notes to retry.'}
}
root.ICGroupCoachingNotes={mount,mountHistory,history,mountRegister};
})(window);
