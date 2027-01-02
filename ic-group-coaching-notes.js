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
 if(!live())return;const rev=++revision,valid=()=>live()&&rev===revision;directory.hidden=true;panel.hidden=false;let selected=null,records=[],pending=null,busy=false,loaded=false;
 const back=button('‹ Coaching groups',()=>{if(busy||!canLeave())return;++revision;panel.replaceChildren();panel.hidden=true;directory.hidden=false}),heading=el('h2',g.name),grid=el('div'),left=el('section'),right=el('section'),find=el('input'),members=el('div'),form=el('form'),name=el('h3','Select a candidate'),date=el('input'),note=el('textarea'),save=el('button','Save note'),feedback=el('p'),historyTitle=el('h3','Group coaching notes'),historyHost=el('div'),all=button('All group notes',()=>{if(busy||!canLeave())return;select(null)});
 grid.className='ic-group-notes-grid';left.className='ic-group-notes-roster';right.className='ic-group-notes-editor';members.className='ic-group-notes-members';
 find.type='search';find.placeholder='Find candidate';find.setAttribute('aria-label','Find candidate');date.type='date';date.required=true;note.required=true;note.maxLength=10000;note.rows=5;note.style.cssText='display:block;width:100%;box-sizing:border-box';save.type='submit';feedback.setAttribute('role','status');
 const dl=el('label','Date '),nl=el('label','Coaching notes');dl.className='ic-group-notes-date';nl.className='ic-group-notes-field';dl.append(date);nl.append(note);save.className='ic-group-notes-save';form.append(dl,nl,save,feedback);form.hidden=true;
 left.append(el('h3','Candidates · '+g.members.length),find,members,all);const identity=el('p');identity.className='ic-group-note-identity';right.append(name,identity,form,historyTitle,historyHost);grid.append(left,right);panel.replaceChildren(...(initialGroup?[grid]:[back,heading,grid]));
 function dirty(){return !!note.value.trim()}function canLeave(){return !dirty()||confirm('Discard unsaved coaching note?')}
 function today(){const d=day();return d.year+'-'+d.month+'-'+d.day}
 function drawMembers(){members.replaceChildren();const q=find.value.trim().toLowerCase(),t=el('table'),b=el('tbody');t.className='ic-group-notes-roster-table';
 for(const p of g.members.filter(p=>[p.name,p.employee_ref].join(' ').toLowerCase().includes(q))){const row=el('tr'),cell=el('td'),btn=button(p.name,()=>{if(busy||p.id===selected?.id||!canLeave())return;select(p)});btn.setAttribute('aria-pressed',String(p.id===selected?.id));btn.className='ic-group-candidate-link';cell.append(btn,el('small',p.employee_ref||''));const count=el('td',loaded?String(records.filter(n=>n.person_id===p.id).length):'—');count.title='Recorded notes';row.append(cell,count);b.append(row)}
 t.append(b);members.append(t);if(!b.children.length)members.append(el('p','No matching candidates.'))}
 function drawHistory(){historyTitle.textContent=selected?'Previous coaching notes':'Group coaching notes';if(selected?.assigned===false||!workspace.has('coach')||g.canRead===false){historyHost.textContent='Private notes require an authorised coach assignment.';return}if(loaded)history(historyHost,selected?records.filter(n=>n.person_id===selected.id):records)}
 function select(p){selected=p;pending=null;form.hidden=!p||g.closed||p.assigned===false||!workspace.has('coach');form.dataset.soapDirty='false';note.value='';date.value=today();date.max=today();note.disabled=date.disabled=save.disabled=false;feedback.textContent='';name.textContent=p?p.name:'Group notes';identity.textContent=p?[p.employee_ref,p.career?.position,p.career?.department].filter(Boolean).join(' · '):'';drawMembers();drawHistory();if(p&&!form.hidden)note.focus()}
 async function reload(){try{const result=await workspace.groupCoachingNotes('group',{group:g.id});if(!valid())return;records=result;loaded=true;drawMembers();drawHistory()}catch(_){if(valid()){loaded=false;historyHost.textContent='Notes unavailable. Refresh to retry.'}}}
 find.oninput=drawMembers;form.oninput=()=>{form.dataset.soapDirty=String(dirty())};
 form.onsubmit=async event=>{event.preventDefault();if(!valid()||busy||!selected||selected.assigned===false||!workspace.has('coach')||g.closed||!note.value.trim())return;
 const payload={group:g.id,person:selected.id,note:note.value.trim(),date:date.value};if(!pending)pending={...payload,id:crypto.randomUUID()};
 if(pending.note!==payload.note||pending.date!==payload.date){feedback.textContent='Retry the unchanged note first to avoid duplicates.';return}
 busy=true;save.disabled=true;note.disabled=date.disabled=true;feedback.textContent='Saving…';
 try{await workspace.groupCoachingNotes('save',pending);if(!valid())return;pending=null;note.value='';form.dataset.soapDirty='false';feedback.textContent='Saved.';note.disabled=date.disabled=false;await reload()}
 catch(_){if(valid())feedback.textContent='Save not confirmed. Retry the same note.'}
 finally{busy=false;if(valid())save.disabled=false}
 };
 drawMembers();if(g.members.length)select(g.members[0]);if(!workspace.has('coach')||g.canRead===false){drawHistory();return}historyHost.textContent='Loading notes…';await reload();
 }
 if(initialGroup){const target=groups.find(g=>g.id===initialGroup.id);if(target)await open(target);else host.textContent='Group unavailable.'}
}
root.ICGroupCoachingNotes={mount,mountHistory,history};
})(window);
