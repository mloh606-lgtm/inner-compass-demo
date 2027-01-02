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
 if(!live())return;const rev=++revision,valid=()=>live()&&rev===revision;directory.hidden=true;panel.hidden=false;let selected=null,records=[],pending=null,busy=false,loaded=false,mode='soap';
 const soapFields=[['S — Subjective','Candidate’s perspective and concerns'],['O — Objective','Observations and evidence'],['A — Assessment','Coach’s professional interpretation'],['P — Plan','Agreed actions and follow-up']];
 const back=button('‹ Coaching groups',()=>{if(busy||!canLeave())return;++revision;panel.replaceChildren();panel.hidden=true;directory.hidden=false}),heading=el('h2',g.name),left=el('section'),find=el('input'),members=el('div'),dialog=el('dialog'),header=el('header'),title=el('div'),name=el('h3','Coaching notes'),identity=el('p'),controls=el('div'),maximise=button('Maximise',()=>{const expanded=dialog.classList.toggle('ic-note-maximised');maximise.textContent=expanded?'Restore':'Maximise';maximise.setAttribute('aria-pressed',String(expanded))}),close=button('Close',()=>{if(!busy&&canLeave())dismiss()}),form=el('form'),date=el('input'),note=el('textarea'),soap=el('div'),free=el('label','Coaching notes'),modes=el('div'),soapButton=button('SOAP notes',()=>switchMode('soap')),freeButton=button('Free-form notes',()=>switchMode('free')),save=el('button','Save note'),saveNext=el('button','Save & next'),feedback=el('p'),historyTitle=el('h3','Previous coaching notes'),historyHost=el('div'),footer=el('div'),previous=button('‹ Previous candidate',()=>move(-1)),next=button('Next candidate ›',()=>move(1)),all=button('All group notes',()=>openCandidate(null));
 left.className='ic-group-notes-roster ic-group-notes-full-roster';members.className='ic-group-notes-members';dialog.className='ic-coaching-note-dialog';dialog.setAttribute('aria-label','Coaching notes');header.className='ic-note-dialog-header';identity.className='ic-group-note-identity';controls.className='ic-note-dialog-controls';modes.className='ic-note-formats';soap.className='ic-note-soap-fields';footer.className='ic-note-dialog-footer';historyHost.className='ic-note-history';
 find.type='search';find.placeholder='Find candidate';find.setAttribute('aria-label','Find candidate');date.type='date';date.required=true;note.maxLength=10000;note.rows=5;save.type=saveNext.type='submit';save.className=saveNext.className='ic-group-notes-save';feedback.setAttribute('role','status');
 const fields=soapFields.map(([label,hint])=>{const L=el('label',label),field=el('textarea');field.rows=2;field.maxLength=10000;field.placeholder=hint;L.className='ic-group-notes-field';L.append(field);soap.append(L);return field});
 const dl=el('label','Session date ');dl.className='ic-group-notes-date';dl.append(date);free.className='ic-group-notes-field';free.append(note);modes.append(soapButton,freeButton);const actions=el('div');actions.className='ic-note-save-row';actions.append(save,saveNext,feedback);form.append(modes,dl,soap,free,actions);form.hidden=true;
 title.append(name,identity);controls.append(maximise,close);header.append(title,controls);footer.append(previous,next);dialog.append(header,form,historyTitle,historyHost,footer);left.append(el('h3','Candidates · '+g.members.length),find,members,all);panel.replaceChildren(...(initialGroup?[left,dialog]:[back,heading,left,dialog]));
 function today(){const d=day();return d.year+'-'+d.month+'-'+d.day}
 function dirty(){return !!note.value.trim()||fields.some(f=>f.value.trim())}
 function canLeave(){if(busy)return false;return !dirty()||confirm(pending?'The save was not confirmed. Discard this draft?':'Discard unsaved coaching note?')}
 function resetDraft(){pending=null;note.value='';fields.forEach(f=>{f.value=''});date.value=today();date.max=today();setLocked(false);form.dataset.soapDirty='false';feedback.textContent=''}
 function setLocked(locked){for(const x of [note,date,...fields,soapButton,freeButton])x.disabled=locked}
 function setMode(value){if(busy||pending)return;mode=value;soap.hidden=mode!=='soap';free.hidden=mode!=='free';soapButton.setAttribute('aria-pressed',String(mode==='soap'));freeButton.setAttribute('aria-pressed',String(mode==='free'))}
 function switchMode(value){if(value===mode||busy||pending)return;if(dirty()&&!confirm('Switch note format and discard this unsaved draft?'))return;resetDraft();setMode(value)}
 function serialise(){if(mode==='free')return note.value.trim();return fields.some(f=>f.value.trim())?soapFields.map(([label],i)=>label+'\n'+(fields[i].value.trim()||'—')).join('\n\n'):''}
 function dismiss(){resetDraft();dialog.close();selected=null;drawMembers()}
 function drawMembers(){members.replaceChildren();const q=find.value.trim().toLowerCase(),t=el('table'),head=el('thead'),hr=el('tr'),b=el('tbody');t.className='ic-group-notes-roster-table';hr.append(el('th','Candidate'),el('th','Notes'));head.append(hr);
 for(const p of g.members.filter(p=>[p.name,p.employee_ref].join(' ').toLowerCase().includes(q))){const row=el('tr'),cell=el('td'),btn=button(p.name,()=>openCandidate(p));btn.setAttribute('aria-pressed',String(p.id===selected?.id));btn.className='ic-group-candidate-link';cell.append(btn,el('small',p.employee_ref||''));const count=el('td',loaded&&p.assigned!==false?String(records.filter(n=>n.person_id===p.id).length):'—');count.title='Recorded notes';row.append(cell,count);b.append(row)}
 t.append(head,b);members.append(t);if(!b.children.length)members.append(el('p','No matching candidates.'))}
 function drawHistory(){historyTitle.textContent=selected?'Previous coaching notes':'Group coaching notes';if(selected?.assigned===false||!workspace.has('coach')||g.canRead===false){historyHost.textContent='Private notes require an authorised coach assignment.';return}if(loaded)history(historyHost,selected?records.filter(n=>n.person_id===selected.id):records);else historyHost.textContent='Notes unavailable or loading…'}
 function candidateIndex(){return g.members.findIndex(p=>p.id===selected?.id)}
 function updateNavigation(){const i=candidateIndex();previous.disabled=busy||i<=0;next.disabled=busy||i<0||i>=g.members.length-1;saveNext.disabled=busy||next.disabled;save.disabled=busy;close.disabled=busy}
 function select(p){selected=p;resetDraft();setMode(mode);form.hidden=!p||g.closed||p.assigned===false||!workspace.has('coach');name.textContent=p?p.name:'Group coaching notes';identity.textContent=p?[p.employee_ref,p.career?.position,p.career?.department].filter(Boolean).join(' · '):g.name;drawMembers();drawHistory();updateNavigation()}
 function openCandidate(p){if(!valid()||busy||!canLeave())return;select(p);if(!dialog.open)dialog.showModal()}
 function move(delta){const i=candidateIndex()+delta;if(i<0||i>=g.members.length||!canLeave())return;select(g.members[i])}
 async function reload(){try{const result=await workspace.groupCoachingNotes('group',{group:g.id});if(!valid())return;records=result;loaded=true;drawMembers();drawHistory()}catch(_){if(valid()){loaded=false;drawHistory()}}}
 dialog.addEventListener('cancel',event=>{event.preventDefault();if(!busy&&canLeave())dismiss()});
 find.oninput=drawMembers;form.oninput=()=>{form.dataset.soapDirty=String(dirty())};
 form.onsubmit=async event=>{event.preventDefault();if(!valid()||busy||!selected||selected.assigned===false||!workspace.has('coach')||g.closed)return;const value=serialise();if(!value)return void(feedback.textContent='Enter a coaching note.');if(value.length>10000)return void(feedback.textContent='Coaching note exceeds 10,000 characters.');const advance=event.submitter===saveNext;
 const payload={group:g.id,person:selected.id,note:value,date:date.value};if(!pending)pending={...payload,id:crypto.randomUUID()};
 if(pending.note!==payload.note||pending.date!==payload.date){feedback.textContent='Retry the unchanged note first to avoid duplicates.';return}
 busy=true;setLocked(true);updateNavigation();feedback.textContent='Saving…';
 try{await workspace.groupCoachingNotes('save',pending);if(!valid())return;const i=candidateIndex();resetDraft();setLocked(true);await reload();if(!valid())return;if(advance&&i+1<g.members.length){busy=false;select(g.members[i+1])}else feedback.textContent='Saved.'}
 catch(_){if(valid())feedback.textContent='Save not confirmed. Retry the same note.'}
 finally{busy=false;if(valid()){if(!pending)setLocked(false);updateNavigation()}}
 };
 drawMembers();setMode('soap');if(workspace.has('coach')&&g.canRead!==false)await reload();
 }

 if(initialGroup){const target=groups.find(g=>g.id===initialGroup.id);if(target)await open(target);else host.textContent='Group unavailable.'}
}
root.ICGroupCoachingNotes={mount,mountHistory,history};
})(window);
