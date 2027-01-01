/* R14.4 appointment form. Malaysia civil time, explicit offsets, existing source references. */
(function(root){
'use strict';
const esc=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const dateOK=v=>{if(!/^\d{4}-\d{2}-\d{2}$/.test(v))return false;const d=new Date(v+'T00:00:00Z');return Number.isFinite(+d)&&d.toISOString().slice(0,10)===v};
const text=v=>String(v??'').trim();
function malaysiaInstant(v){
 if(typeof v!=='string'||!/^\d{4}-\d{2}-\d{2}T(?:[01]\d|2[0-3]):[0-5]\d$/.test(v)||!dateOK(v.slice(0,10)))throw Error('Choose a valid date and time.');
 return new Date(v+':00+08:00').toISOString();
}
function localInput(v){const d=new Date(v);if(!Number.isFinite(+d))return '';const p=Object.fromEntries(new Intl.DateTimeFormat('en-CA',{timeZone:'Asia/Kuala_Lumpur',year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',minute:'2-digit',hourCycle:'h23'}).formatToParts(d).map(x=>[x.type,x.value]));return p.year+'-'+p.month+'-'+p.day+'T'+p.hour+':'+p.minute}
function payload(values,{id,revision,people=[],campaigns=[],categories={},origin=null}){
 const title=text(values.title),category=text(values.category),person_id=text(values.person_id)||null,campaign_id=text(values.campaign_id)||null,owner_label=text(values.owner_label)||null,location_label=text(values.location_label)||null;
 if(!text(id)||!title||title.length>240||!Object.hasOwn(categories,category))throw Error('Enter a valid title and category.');
 if(person_id&&!people.some(p=>p.id===person_id))throw Error('Select a person in this organisation.');
 if(campaign_id&&!campaigns.some(c=>c.id===campaign_id))throw Error('Select a campaign in this organisation.');
 if(category==='campaign'&&!campaign_id)throw Error('Select the originating campaign.');
 if((owner_label?.length||0)>200||(location_label?.length||0)>240)throw Error('Owner or location is too long.');
 const start_at=malaysiaInstant(values.start),end_at=malaysiaInstant(values.end);
 if(Date.parse(end_at)<=Date.parse(start_at)||Date.parse(end_at)-Date.parse(start_at)>31*86400000)throw Error('End must be after start, within 31 days.');
 const out={id,title,category,person_id,campaign_id,owner_label,location_label,start_at,end_at};
 if(origin&&origin.kind!=='calendar'){
  if(category!==origin.category||person_id!==(origin.personId||null)||campaign_id!==(origin.campaignId||null))throw Error('Originating record cannot be changed.');
  out.origin_kind=origin.kind;
  if(['assessment','coaching'].includes(origin.kind))out.assignment_id=origin.sourceId;
  if(origin.kind==='passport')out.passport_action_id=origin.sourceId;
  if(origin.kind==='management')out.management_evidence_id=origin.sourceId;
 }

 if(revision!==undefined){if(!Number.isSafeInteger(revision)||revision<1)throw Error('Refresh the Calendar before changing this appointment.');out.revision=revision}
 return out;
}
function options(xs,key,value,selected){return xs.map(x=>'<option value="'+esc(key(x))+'" '+(key(x)===selected?'selected':'')+'>'+esc(value(x))+'</option>').join('')}
function editor(panel,{event=null,anchor,people=[],campaigns=[],categories={},campaignId='',origin=null,onSave,onDone,live}){
 if(!onSave||!live())return;
 const dlg=document.createElement('dialog');dlg.className='uc-schedule-dialog';
 const id=event?.sourceId||root.crypto.randomUUID(),revision=event?.revision;
 const locked=event?.originKind&&event.originKind!=='calendar'?{kind:event.originKind,personId:event.personId,campaignId:event.campaignId,sourceId:event.originSourceId,category:event.category}:origin;
 const person=event?.personId||locked?.personId||'',campaign=event?.campaignId||locked?.campaignId||campaignId||'',category=event?.category||locked?.category||(campaign?'campaign':'development');
 const defaultStart=anchor+'T09:00',defaultEnd=anchor+'T10:00';
 dlg.innerHTML='<form><div class="uc-schedule-head"><h2>'+esc(event?'Edit appointment':'New appointment')+'</h2><button type="button" data-dismiss>Close</button></div><label>Activity title <input name="title" required maxlength="240" value="'+esc(event?.title||locked?.title||'')+'"></label><label>Category <select name="category" required>'+options(Object.keys(categories),x=>x,x=>categories[x],category)+'</select></label><div class="uc-schedule-grid"><label>Person (optional)<select name="person_id"><option value="">Organisation / group</option>'+options(people,p=>p.id,p=>p.name,person)+'</select></label><label>Campaign (optional)<select name="campaign_id"><option value="">No campaign</option>'+options(campaigns,c=>c.id,c=>c.name,campaign)+'</select></label><label>Starts · Malaysia time<input name="start" type="datetime-local" required value="'+esc(event?localInput(event.startAt):defaultStart)+'"></label><label>Ends · Malaysia time<input name="end" type="datetime-local" required value="'+esc(event?localInput(event.endAt):defaultEnd)+'"></label><label>Owner <input name="owner_label" maxlength="200" value="'+esc(event?.owner||locked?.owner||'')+'"></label><label>Location / venue <input name="location_label" maxlength="240" value="'+esc(event?.location||'')+'"></label></div><p class="uc-schedule-note">This schedules time only. It does not complete an assessment, qualify IDEAS or change a campaign decision.</p><p role="status"></p><button type="submit" class="uc-primary">'+(event?'Save changes':'Schedule')+'</button></form>';
 panel.append(dlg);const form=dlg.querySelector('form'),out=dlg.querySelector('[role=status]'),submit=form.querySelector('[type=submit]');let busy=false;
 if(locked&&locked.kind!=='calendar'){for(const k of ['category','person_id','campaign_id'])form.elements[k].disabled=true;}
 dlg.querySelector('[data-dismiss]').onclick=()=>{if(!busy)dlg.close()};dlg.addEventListener('cancel',e=>{if(busy)e.preventDefault()});dlg.onclose=()=>dlg.remove();
 form.onsubmit=async e=>{e.preventDefault();if(busy||!live())return;let data;try{const vals=Object.fromEntries(new FormData(form));if(locked){vals.category=locked.category;vals.person_id=locked.personId;vals.campaign_id=locked.campaignId}data=payload(vals,{id,revision,people,campaigns,categories,origin:locked})}catch(err){out.textContent=err.message;return}
  busy=true;submit.disabled=true;out.textContent='Saving…';try{await onSave(event?'update':'create',data);if(!live()||!dlg.isConnected)return;dlg.close();onDone?.()}catch(err){if(dlg.isConnected)out.textContent='Not confirmed: '+err.message+' Refresh before retrying a changed appointment.'}finally{busy=false;if(dlg.isConnected)submit.disabled=false}
 };dlg.showModal();
}
function changeStatus(panel,{event,action,onSave,onDone,live}){
 if(!event||event.status!=='open'||!['cancel','complete'].includes(action)||!onSave||!live())return;
 const dlg=document.createElement('dialog');dlg.className='uc-schedule-dialog';dlg.innerHTML='<form><div class="uc-schedule-head"><h2>'+esc(action==='cancel'?'Cancel appointment':'Complete appointment')+'</h2><button type="button" data-dismiss>Close</button></div><p>'+esc(event.title)+'</p>'+(action==='cancel'?'<label>Reason <textarea name="reason" required maxlength="1000"></textarea></label><p>Cancellation retains the original appointment in history.</p>':'<p>This records completion of the appointment only; it does not validate talent evidence or assessment results.</p>')+'<p role="status"></p><button type="submit" class="uc-primary">Confirm '+esc(action)+'</button></form>';
 panel.append(dlg);const form=dlg.querySelector('form'),out=dlg.querySelector('[role=status]'),submit=form.querySelector('[type=submit]');let busy=false;
 dlg.querySelector('[data-dismiss]').onclick=()=>{if(!busy)dlg.close()};dlg.addEventListener('cancel',e=>{if(busy)e.preventDefault()});dlg.onclose=()=>dlg.remove();
 form.onsubmit=async e=>{e.preventDefault();if(busy||!live())return;const reason=text(form.elements.reason?.value);if(action==='cancel'&&!reason){out.textContent='Enter a reason.';return}
  busy=true;submit.disabled=true;out.textContent='Saving…';try{await onSave(action,{id:event.sourceId,revision:event.revision,...(action==='cancel'?{reason}:{})});if(!live()||!dlg.isConnected)return;dlg.close();onDone?.()}catch(err){if(dlg.isConnected)out.textContent='Not confirmed: '+err.message}finally{busy=false;if(dlg.isConnected)submit.disabled=false}
 };dlg.showModal();
}
const api={malaysiaInstant,localInput,payload,editor,changeStatus};root.ICCalendarScheduling=api;if(typeof module!=='undefined')module.exports=api;
})(typeof window!=='undefined'?window:globalThis);
