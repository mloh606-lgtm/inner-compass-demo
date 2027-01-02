/* R14.6: source-scoped operational history and dated workload summaries, not talent scoring. */
(function(root){
'use strict';
const arr=x=>Array.isArray(x)?x:[],s=x=>typeof x==='string'?x.trim():'',scope=(r,org)=>r&&(!r.org_id||r.org_id===org);
const eventNames={assessment_completed:'Assessment completed',evidence_observed:'Evidence recorded',evidence_reviewed:'Evidence review',passport_created:'Passport action created',passport_status:'Passport action status',campaign_enrolled:'Campaign enrolment',campaign_calibrated:'Calibration recorded',campaign_decided:'Decision recorded',campaign_followup:'Campaign follow-up completed',campaign_closed:'Campaign closed',recognition_nominated:'Nomination recorded',recognition_decided:'Distinction decision',recognition_revoked:'Recognition period ended',appointment_created:'Appointment scheduled',appointment_updated:'Appointment rescheduled / edited',appointment_completed:'Appointment completed',appointment_cancelled:'Appointment cancelled'};
const names={D:'Distinction',H:'High Potential',S:'Succession',R:'Ready Now',M:'Mentor',C:'Contribution'};
const statuses={validated:'Validated',pending:'Pending validation',rejected:'Rejected',approved:'Approved',revoked:'Ended',completed:'Completed',closed:'Closed',cancelled:'Cancelled',scheduled:'Scheduled',open:'Open',in_progress:'In progress',planned:'Planned',assigned:'Assigned'};
function project(model,{people=[],sources={},campaigns=null,campaignDetails=[],appointments=null,now=Date.now()}={}){
 const org=model.org,persons=new Map(people.filter(p=>scope(p,org)&&s(p.id)).map(p=>[p.id,p])),events=new Map();
 const validPerson=r=>scope(r,org)&&persons.has(r.person_id);
 const add=(kind,id,fields)=>{
  if(!s(id)||!s(fields.title)||!Object.hasOwn(eventNames,kind))return;
  if(fields.personId&&!persons.has(fields.personId))return;
  if(typeof fields.at==='string'&&Number.isFinite(Date.parse(fields.at))&&Date.parse(fields.at)>now)return;
  const p=persons.get(fields.personId),at=typeof fields.at==='string'&&Number.isFinite(Date.parse(fields.at))&&Date.parse(fields.at)<=now?fields.at:null;
  const uid=JSON.stringify([org,kind,id]);events.set(uid,{id:uid,sourceId:id,org,kind,title:fields.title,category:fields.category,personId:p?.id||null,person:p?.name||null,department:p?.career?.department||p?.team||null,owner:fields.owner||null,status:fields.status||null,at,day:at?(root.ICActivityModel.date(at)||root.ICActivityModel.localDay(Date.parse(at),model.zone)):null,dateMeaning:fields.dateMeaning||'Recorded event',route:fields.route||null});
 };
 for(const a of model.activities)if(a.org===org&&a.source==='assessment'&&a.status==='completed')add('assessment_completed',a.sourceId,{...a,at:a.observed,dateMeaning:'Completion date'});
 const m=sources.management;
 if(m?.organisation?.id===org&&Array.isArray(m.evidence)){
  for(const r of m.evidence){if(!validPerson(r)||!['development','contribution','progression','risk','succession','critical_role','signal'].includes(r.domain)||!s(r.id))continue;
   const category=r.domain,route={kind:'person',personId:r.person_id,recordId:r.id,tab:r.domain==='contribution'?'Portfolio':'Relationship'};
   const fields={title:r.title||'Talent evidence',personId:r.person_id,category,owner:r.owner,route};
   add('evidence_observed',r.id,{...fields,at:r.observed_at,status:r.validation_state,dateMeaning:'Observation date'});
   if(['validated','rejected'].includes(r.validation_state))add('evidence_reviewed',r.id,{...fields,at:r.validated_at,status:r.validation_state,dateMeaning:'Validation date'});
  }
 }
 const p=sources.passport;
 if(p&&Array.isArray(p.people)&&Array.isArray(p.actions)&&(!p.org_id||p.org_id===org)&&(!p.organisation?.id||p.organisation.id===org))for(const a of p.actions){
  if(!validPerson(a))continue;
  const fields={title:a.title,personId:a.person_id,category:'passport',owner:a.owner_label||a.owner_role,route:{kind:'passport',personId:a.person_id,actionId:a.id}};
  add('passport_created',a.id,{...fields,status:'open',at:a.created_at,dateMeaning:'Creation date'});
  if(['in_progress','completed','closed','cancelled'].includes(a.status))add('passport_status',a.id,{...fields,status:a.status,at:a.completed_at||a.updated_at,dateMeaning:a.completed_at?'Completion date':'Last recorded update'});
 }
 if(Array.isArray(sources.distinctions))for(const r of sources.distinctions){
  if(!validPerson(r)||r.org_id!==org||!Object.hasOwn(names,r.code))continue;
  const fields={title:names[r.code],category:'distinction',personId:r.person_id,route:{kind:'person',personId:r.person_id,recordId:r.id,tab:'Portfolio'}};
  add('recognition_nominated',r.id,{...fields,status:'pending',at:r.nominated_at,dateMeaning:'Nomination date'});
  if(['approved','rejected','revoked'].includes(r.state))add('recognition_decided',r.id,{...fields,status:r.state==='revoked'?'approved':r.state,at:r.decided_at,dateMeaning:'Decision date'});
  if(r.state==='revoked')add('recognition_revoked',r.id,{...fields,status:'revoked',at:r.revoked_at,dateMeaning:'Recognition end date'});
 }
 if(campaigns?.org_id===org){
  const cs=new Map(arr(campaigns.campaigns).filter(c=>scope(c,org)&&s(c.id)).map(c=>[c.id,c]));
  for(const d of arr(campaignDetails)){const c=cs.get(d?.campaign_id);if(!c||d.org_id!==org)continue;
   if(d.review?.stage==='closed'||c.stage==='closed')add('campaign_closed',c.id,{title:c.name,category:'campaign',status:'closed',at:d.review?.closed_at,dateMeaning:'Closure date',route:{kind:'campaign',campaignId:c.id}});
   for(const a of arr(d.members)){
    if(!validPerson(a))continue;const id=JSON.stringify([c.id,a.person_id]),fields={title:c.name,personId:a.person_id,category:'campaign',route:{kind:'campaign',campaignId:c.id,personId:a.person_id}};
    if(a.enrolled_at)add('campaign_enrolled',id,{...fields,at:a.enrolled_at,dateMeaning:'Enrolment date'});
    if(a.calibrated_at)add('campaign_calibrated',id,{...fields,at:a.calibrated_at,dateMeaning:'Calibration date'});
    if(a.state==='decided'||a.decided_at)add('campaign_decided',id,{...fields,at:a.decided_at,dateMeaning:'Decision date'});
    if(a.action_state==='completed')add('campaign_followup',id,{...fields,title:a.action_title||c.name,owner:a.action_owner,status:'completed',at:a.completed_at,dateMeaning:'Completion date'});
   }
  }
 }
 if(appointments?.org_id===org&&Array.isArray(appointments.events)){
  const activityById=new Map(model.activities.filter(a=>a.org===org&&a.source==='appointment').map(a=>[a.sourceId,a]));
  const availableAudit=Array.isArray(appointments.history),auditIds=new Set();
  const kinds={create:'appointment_created',update:'appointment_updated',complete:'appointment_completed',cancel:'appointment_cancelled'};
  if(availableAudit)for(const a of appointments.history){const ev=activityById.get(a.event_id);if(!ev||a.org_id!==org||!Object.hasOwn(kinds,a.action)||!s(a.id))continue;
   auditIds.add(a.event_id);add(kinds[a.action],a.id,{...ev,at:a.occurred_at,status:a.status,dateMeaning:'Audit timestamp'});
  }
  for(const r of appointments.events){const ev=activityById.get(r.id);if(!ev||auditIds.has(r.id))continue;
   add('appointment_created',r.id,{...ev,at:r.created_at,status:'scheduled',dateMeaning:'Creation date'});
   if(r.status==='completed'||r.status==='cancelled')add(r.status==='completed'?'appointment_completed':'appointment_cancelled',r.id,{...ev,at:r.updated_at,status:r.status,dateMeaning:'Last recorded update'});
   else if(r.revision>1)add('appointment_updated',r.id,{...ev,at:r.updated_at,status:r.status,dateMeaning:'Last recorded update'});
  }
 }
 const history=[...events.values()].sort((a,b)=>(b.at?Date.parse(b.at):-Infinity)-(a.at?Date.parse(a.at):-Infinity)||a.title.localeCompare(b.title)||a.id.localeCompare(b.id));
 return {org,zone:model.zone,today:model.today,coverage:{...model.coverage,campaignHistory:campaigns?.org_id===org?(arr(campaigns.campaigns).some(c=>scope(c,org)&&['open','closed'].includes(c.stage)&&!arr(campaignDetails).some(d=>d?.org_id===org&&d.campaign_id===c.id))?'partial':'available'):'unavailable',appointmentHistory:appointments?.org_id===org&&Array.isArray(appointments.history)?'available':appointments?.org_id===org&&Array.isArray(appointments.events)?'partial':'unavailable'},events:history};
}
function filter(rows,f={}){
 const q=s(f.q).toLocaleLowerCase();
 return rows.filter(r=>(!q||[r.title,r.person,r.owner,r.department].join(' ').toLocaleLowerCase().includes(q))&&(!f.kind||r.kind===f.kind)&&(!f.category||r.category===f.category)&&(!f.department||r.department===f.department)&&(!f.from||r.day&&r.day>=f.from)&&(!f.to||r.day&&r.day<=f.to));
}
const dayPlus=(d,n)=>{const t=new Date(d+'T00:00:00Z');t.setUTCDate(t.getUTCDate()+n);return t.toISOString().slice(0,10)};
function summarize(model,history,department=''){
 if(model.org!==history.org)throw Error('Organisation mismatch');
 const work=root.ICActivityModel.work(model).filter(a=>!department||a.department===department),events=history.events.filter(a=>!department||a.department===department),from=model.today.slice(0,7)+'-01',to=dayPlus(model.today,6);
 const scheduled=root.ICActivityModel.agenda(model,model.today,to).filter(a=>a.kind==='appointment'&&a.status==='open'&&(!department||a.department===department));
 const byCategory=Object.entries(root.ICActivityModel.categories).map(([id,label])=>({id,label,open:work.filter(a=>a.category===id).length,overdue:work.filter(a=>a.category===id&&a.bucket==='overdue').length,review:work.filter(a=>a.category===id&&a.bucket==='awaiting_review').length})).filter(a=>a.open>0);
 const completionKinds=new Set(['assessment_completed','campaign_followup','appointment_completed']);
 return {open:work.length,overdue:work.filter(a=>a.bucket==='overdue').length,today:work.filter(a=>a.bucket==='today').length,review:work.filter(a=>a.bucket==='awaiting_review').length,unscheduled:work.filter(a=>a.bucket==='unscheduled').length,appointments:scheduled.length,recorded:events.filter(a=>a.day&&a.day>=from&&a.day<=model.today).length,completed:events.filter(a=>completionKinds.has(a.kind)&&a.dateMeaning!=='Last recorded update'&&a.day&&a.day>=from&&a.day<=model.today).length,undated:events.filter(a=>!a.day).length,byCategory,from,to};
}
const api={project,filter,summarize,eventNames,statuses,dayPlus};root.ICActivityHistory=api;if(typeof module!=='undefined')module.exports=api;
})(typeof window!=='undefined'?window:globalThis);
