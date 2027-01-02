/* R14.1: read-only activity projection. Source records remain canonical. */
(function(root){
'use strict';
const arr=v=>Array.isArray(v)?v:[], str=x=>typeof x==='string'?x.trim():'';
const openStates=new Set(['assigned','open','in_progress','planned']);
const doneStates=new Set(['completed','closed']);
const state=s=>openStates.has(s)?'open':doneStates.has(s)?'completed':s==='cancelled'?'cancelled':null;
const date=v=>{if(typeof v!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(v))return null;const d=new Date(v+'T00:00:00Z');return Number.isFinite(+d)&&d.toISOString().slice(0,10)===v?v:null};
const stamp=v=>typeof v==='string'&&Number.isFinite(Date.parse(v))?v:null;
const localDay=(now=Date.now(),zone='Asia/Kuala_Lumpur')=>{const a=new Intl.DateTimeFormat('en-CA',{timeZone:zone,year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(now);const p=Object.fromEntries(a.map(x=>[x.type,x.value]));return p.year+'-'+p.month+'-'+p.day};
const key=(...v)=>JSON.stringify(v);
const categories=Object.freeze({assessment:'Assessment',development:'Development',progression:'Career review',contribution:'Project / assignment',risk:'Retention follow-up',passport:'IDEAS Passport',campaign:'Campaign',distinction:'Recognition'});
const names=Object.freeze({D:'Distinction',H:'High Potential',S:'Succession',R:'Ready Now',M:'Mentor',C:'Contribution'});
const scope=(r,org)=>r&&(!r.org_id||r.org_id===org);
function build({org,people,sources={},campaigns=null,campaignDetails=[],appointments=null,now=Date.now(),zone='Asia/Kuala_Lumpur'}={}){
 if(!str(org)||!Array.isArray(people))throw Error('Authorised organisation and people snapshot required');
 const today=localDay(now,zone),persons=new Map(people.filter(p=>scope(p,org)&&str(p.id)).map(p=>[p.id,p]));
 const personOK=r=>scope(r,org)&&persons.has(r.person_id);
 const rows=new Map(),coverage={legacy:people.every(p=>Array.isArray(p.assignments))?'available':'partial',bank:sources.bankMode==='legacy_only'?'legacy_only':'unavailable',management:'unavailable',passport:'unavailable',distinctions:'unavailable',campaigns:'unavailable',campaignFollowups:'unavailable',professional:'not_integrated',appointments:'unavailable'};
 const add=(source,id,category,fields)=>{
  if(!str(id)||!str(fields.title)||!fields.status)return;
  const subject=fields.personId?persons.get(fields.personId):null;
  if(fields.personId&&!subject)return;
  const uid=key(org,source,id);
  rows.set(uid,{id:uid,org,source,sourceId:id,category,title:fields.title,personId:fields.personId||null,person:subject?.name||null,department:subject?.career?.department||subject?.team||null,owner:str(fields.owner)||null,campaignId:fields.campaignId||null,groupId:fields.groupId||null,status:fields.status,task:fields.task!==false,due:date(fields.due),start:date(fields.start),end:date(fields.end),observed:stamp(fields.observed),route:fields.route});
 };
 // A canonical bank assignment replaces the same legacy assignment; never duplicate it by campaign.
 const assignments=new Map(),conflicted=new Set();
 function putAssignment(id,pid,a,bank){
  if(!str(id)||!persons.has(pid)||conflicted.has(id))return;
  const prev=assignments.get(id);
  if(prev&&prev.pid!==pid){assignments.delete(id);conflicted.add(id);coverage[bank?'bank':'legacy']='partial';return}
  assignments.set(id,{pid,a,bank});
 }
 for(const p of persons.values())for(const a of arr(p.assignments))if(scope(a,org))putAssignment(a.id,p.id,a,false);
 const bank=sources.bank;
 if(bank?.organisation?.id===org&&Array.isArray(bank.assignments)){
  coverage.bank='available';for(const a of bank.assignments){if(!personOK(a)){coverage.bank='partial';continue}putAssignment(a.assignment_id,a.person_id,a,true)}
 }
 for(const [id,{pid,a,bank:isBank}] of assignments){
  const product=isBank?arr(bank.products).find(p=>p.id===a.product_id)?.name||a.product_id:a.product;
  add('assessment',id,'assessment',{title:str(product)||'Assessment assignment',status:state(a.status),personId:pid,due:a.due_date,owner:a.owner_label||a.owner||a.assigned_to_label,campaignId:a.campaign_id,observed:a.completed_at||a.result?.completed_at,route:{kind:isBank?'assessment':'person',personId:pid,assignmentId:id,tab:'Relationship'}});
 }
 for(const p of persons.values())if(p.career?.synthetic===true&&p.career.portrait_demo?.synthetic===true){
  for(const [i,a] of arr(p.career.portrait_demo.interventions).entries()){
   const due=date(a.due_date);if(!due)continue;
   const category=String(a.type||'').toLowerCase()==='project / assignment'?'contribution':'development',id='demo-'+i;
   add('portfolio',key(p.id,id),category,{title:a.title,status:state(String(a.status||'').toLowerCase().replaceAll(' ','_')),personId:p.id,due,owner:a.owner_label||a.owner,route:{kind:'person',personId:p.id,recordId:id,tab:'Relationship'}});
  }
 }
 const m=sources.management;
 if(m?.organisation?.id===org&&Array.isArray(m.evidence)){
  coverage.management='available';const current=new Map();const groupOf=r=>/^trm:group:([0-9a-f-]{36}):/i.exec(String(r.track_ref||''))?.[1]||null;
  for(const r of m.evidence){
   if(!scope(r,org)){coverage.management='partial';continue}
   // Organisation-level critical-role and other non-action evidence belongs to intelligence, not the person work register.
   if(!str(r.id)||!Object.hasOwn(categories,r.domain)||!['development','contribution','progression','risk'].includes(r.domain))continue;
   if(!personOK(r)){coverage.management='partial';continue}
   if(r.validation_state==='pending'){
    // A validation request is work for a reviewer, not an approved talent action or completed evidence.
    add('evidence_review',r.id,r.domain,{title:'Validate: '+(str(r.title)||'Evidence'),status:'awaiting_review',personId:r.person_id,groupId:groupOf(r),observed:r.observed_at,route:{kind:'evidence',personId:r.person_id,recordId:r.id}});continue;
   }
   if(r.validation_state!=='validated'||!stamp(r.observed_at)||Date.parse(r.observed_at)>now)continue;
   const track=key(r.person_id,r.domain,r.role_ref||null,r.track_ref||r.id),prev=current.get(track);
   if(!prev||Date.parse(r.observed_at)>Date.parse(prev.observed_at)||(Date.parse(r.observed_at)===Date.parse(prev.observed_at)&&r.id>prev.id))current.set(track,r);
  }
  for(const r of current.values())add('management',r.id,r.domain,{title:r.title,status:state(r.status),personId:r.person_id,groupId:groupOf(r),due:r.review_date,owner:r.owner,observed:r.observed_at,route:{kind:'person',personId:r.person_id,recordId:r.id,tab:'Relationship'}});
 }
 const p=sources.passport;
 if(p&&Array.isArray(p.people)&&Array.isArray(p.actions)&&(!p.org_id||p.org_id===org)&&(!p.organisation?.id||p.organisation.id===org)){
  coverage.passport='available';for(const a of p.actions){if(!personOK(a)){coverage.passport='partial';continue}
   add('passport',a.id,'passport',{title:a.title,status:state(a.status),personId:a.person_id,due:a.due_date,owner:a.owner_label||a.owner_role,observed:a.completed_at,route:{kind:'passport',personId:a.person_id,actionId:a.id}});
  }
 }
 if(Array.isArray(sources.distinctions)){
  coverage.distinctions='available';for(const r of sources.distinctions){if(!personOK(r)||r.org_id!==org){coverage.distinctions='partial';continue}if(!Object.hasOwn(names,r.code))continue;
   if(r.state==='pending')add('distinction_review',r.id,'distinction',{title:'Review nomination: '+names[r.code],status:'awaiting_review',personId:r.person_id,observed:r.nominated_at,route:{kind:'person',personId:r.person_id,recordId:r.id,tab:'Portfolio'}});
   if(r.state==='approved'&&date(r.review_date))add('distinction',r.id,'distinction',{title:'Review distinction: '+names[r.code],status:'open',personId:r.person_id,due:r.review_date,route:{kind:'person',personId:r.person_id,recordId:r.id,tab:'Portfolio'}});
  }
 }
 if(campaigns?.org_id===org&&Array.isArray(campaigns.campaigns)){
  coverage.campaigns='available';coverage.campaignFollowups='available';const seen=new Set(),byDetail=new Map(arr(campaignDetails).filter(d=>d?.org_id===org&&str(d.campaign_id)&&Array.isArray(d.members)).map(d=>[d.campaign_id,d]));
  for(const c of campaigns.campaigns){
   if(!scope(c,org)||!str(c.id)){coverage.campaigns='partial';continue}if(seen.has(c.id))continue;seen.add(c.id);
   const d=byDetail.get(c.id),start=date(d?.review?.start_date)||date(c.start_date),due=date(d?.review?.due_date)||date(c.due_date);const status=state(c.stage);
   if(status&&start&&due&&start<=due)add('campaign_period',c.id,'campaign',{title:c.name,status,task:false,start,end:due,campaignId:c.id,route:{kind:'campaign',campaignId:c.id}});
   if(status&&due)add('campaign_review',c.id,'campaign',{title:'Review: '+c.name,status,due,campaignId:c.id,route:{kind:'campaign',campaignId:c.id}});
   if(!d){if(c.stage==='open'&&!start)coverage.campaigns='partial';if(Number(c.decided||0)>0||Number(c.actions_open||0)>0)coverage.campaignFollowups='partial';continue}
   for(const a of d.members){if(!personOK(a)){coverage.campaignFollowups='partial';continue}if(!['open','completed'].includes(a.action_state))continue;
    add('campaign_followup',key(c.id,a.person_id),'campaign',{title:a.action_title,status:state(a.action_state),personId:a.person_id,owner:a.action_owner,due:a.action_due,campaignId:c.id,route:{kind:'campaign',campaignId:c.id,personId:a.person_id}});
   }
  }
 }
 if(appointments?.org_id===org&&Array.isArray(appointments.events)){
  coverage.appointments='available';
  for(const ev of appointments.events){
   if(!ev||ev.org_id!==org||!str(ev.id)||!str(ev.title)||!Object.hasOwn(categories,ev.category)||!['scheduled','completed','cancelled'].includes(ev.status)||(!Number.isSafeInteger(ev.revision)||ev.revision<1)){coverage.appointments='partial';continue}
   if(ev.person_id&&!persons.has(ev.person_id)){coverage.appointments='partial';continue}
   const originKind=ev.origin_kind||'calendar',originSourceId=ev.assignment_id||ev.passport_action_id||ev.management_evidence_id||null;
   const route=originKind==='assessment'?{kind:'assessment',personId:ev.person_id,assignmentId:originSourceId}:originKind==='coaching'?{kind:'coaching',personId:ev.person_id,assignmentId:originSourceId}:originKind==='passport'?{kind:'passport',personId:ev.person_id,actionId:originSourceId}:originKind==='management'?{kind:'person',personId:ev.person_id,recordId:originSourceId,tab:ev.category==='contribution'?'Portfolio':'Relationship'}:ev.campaign_id?{kind:'campaign',campaignId:ev.campaign_id,personId:ev.person_id||null}:ev.person_id?{kind:'person',personId:ev.person_id,tab:'Relationship'}:null;
   const a={id:key(org,'appointment',ev.id),org,source:'appointment',sourceId:ev.id,category:ev.category,title:ev.title,personId:ev.person_id||null,person:persons.get(ev.person_id)?.name||null,department:persons.get(ev.person_id)?.career?.department||persons.get(ev.person_id)?.team||null,owner:ev.owner_label||null,location:ev.location_label||null,campaignId:ev.campaign_id||null,status:ev.status==='scheduled'?'open':ev.status,task:false,startAt:ev.start_at,endAt:ev.end_at,revision:ev.revision,originKind,originSourceId,route};
   if(!appointment(a,zone)){coverage.appointments='partial';continue}rows.set(a.id,a);
  }
 }
 const activities=[...rows.values()].sort((a,b)=>(a.due||a.start||'9999').localeCompare(b.due||b.start||'9999')||a.title.localeCompare(b.title)||a.id.localeCompare(b.id));
 return {org,today,zone,coverage,activities};
}
function classify(a,today){if(a.status==='awaiting_review')return 'awaiting_review';if(a.status!=='open')return a.status;if(!a.due)return 'unscheduled';return a.due<today?'overdue':a.due===today?'today':'upcoming'}
function work(model){return model.activities.filter(a=>a.task&&['open','awaiting_review'].includes(a.status)).map(a=>{const bucket=classify(a,model.today);return {...a,bucket,overdueDays:bucket==='overdue'?(Date.parse(model.today)-Date.parse(a.due))/86400000:0}})}
// A timed appointment is only recognised from explicit timestamped records, not deadlines.
function appointment(a,zone){const start=a.startAt,end=a.endAt,hasZone=v=>typeof v==='string'&&/(Z|[+-]\d{2}:\d{2})$/.test(v)&&Number.isFinite(Date.parse(v));if(!hasZone(start)||!hasZone(end)||Date.parse(end)<=Date.parse(start))return null;
 const fmt=new Intl.DateTimeFormat('en-GB',{timeZone:zone,hour:'2-digit',minute:'2-digit',hourCycle:'h23'});
 return {...a,kind:'appointment',localStart:localDay(Date.parse(start),zone),localEnd:localDay(Date.parse(end)-1,zone),startTime:fmt.format(Date.parse(start)),endTime:fmt.format(Date.parse(end))};
}
function agenda(model,from,to){if(!date(from)||!date(to)||from>to)throw Error('Invalid calendar range');return model.activities.flatMap(a=>{
 if(a.status==='cancelled')return [];
 if(a.source==='appointment'){const event=appointment(a,model.zone);return event&&event.localStart<=to&&event.localEnd>=from?[event]:[];}
 if(a.start&&a.end&&a.start<=to&&a.end>=from)return [{...a,kind:'period'}];
 if(a.due&&a.due>=from&&a.due<=to)return [{...a,kind:'deadline'}];return [];
})}
const api={build,work,agenda,appointment,classify,date,localDay,categories};root.ICActivityModel=api;if(typeof module!=='undefined')module.exports=api;
})(typeof window!=='undefined'?window:globalThis);
