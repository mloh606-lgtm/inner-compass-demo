/* One authenticated organisation context; membership remains enforced on every RPC. */
window.ICWorkspace=(()=>{
 const T='10000000-0000-4000-8000-000000000001';let sb,org,allowed=[],initial;
 const esc=x=>String(x??'—').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
 async function rpc(action,assignment=null,payload={},id=org?.id||null){const {data,error}=await sb.rpc('ic_r052_workspace',{p_org:id,p_action:action,p_assignment:assignment,p_payload:payload});if(error)throw Error(error.message);return data}
 async function init(){if(initial)return initial;return initial=(async()=>{
  const {createClient}=await import('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.89.0/+esm');
  sb=createClient('https://eqjhqcculoejgsfkosyo.supabase.co','sb_publishable_ZDCzvoTnCY8bSql-B7rAlg_Kl_n4SK3',{auth:{storageKey:'ic6-secure-auth',persistSession:true,autoRefreshToken:true,detectSessionInUrl:false}});
  const {data}=await sb.auth.getSession();if(!data?.session)throw Error('Sign in and verify your authenticator.');
  allowed=await rpc('organisations');if(!Array.isArray(allowed)||!allowed.length)throw Error('No active organisation membership. Verify MFA or contact your administrator.');
  const selected=ICOrganisation.choose(allowed);org=allowed.find(o=>o.id===selected);if(org)ICOrganisation.set(org.id);
  const uid=data.session.user.id;sb.auth.onAuthStateChange((event,session)=>{if(event==='SIGNED_OUT'||(!session||session.user.id!==uid)){ICOrganisation.clear();document.body.replaceChildren();location.replace('./secure.html?account=1')}});
  return org;
 })()}
 function switchTo(id){if(!allowed.some(o=>o.id===id))return;ICOrganisation.set(id);document.body.style.visibility='hidden';location.reload()}
 function selector(host){if(!host)return;host.innerHTML='<label>Organisation <select aria-label="Select organisation"><option value="">Select organisation</option>'+allowed.map(o=>'<option value="'+esc(o.id)+'">'+esc(o.name)+'</option>').join('')+'</select></label>';const el=host.querySelector('select');el.value=org?.id||'';el.onchange=()=>switchTo(el.value)}
 function gate(host,error){host.innerHTML='<section><h1>Inner Compass</h1><p>'+esc(error?.message||'Select an authorised organisation to continue.')+'</p><div id="ic-select-org"></div><p><a href="./secure.html?account=1">Account Management / sign in</a></p></section>';selector(host.querySelector('#ic-select-org'))}
 async function curriculum(action,payload={}){if(!org||!org.roles.includes('hr_admin'))throw Error('HR administrator required');const {data,error}=await sb.rpc('ic_r072_curriculum',{p_org:org.id,p_action:action,p_payload:payload});if(error)throw Error(error.message);return data}
 async function passport(action,payload={}){if(!org)throw Error('Organisation required');const {data,error}=await sb.rpc('ic_r075_passport',{p_org:org.id,p_action:action,p_payload:payload});if(error)throw Error(error.message);return data}
 async function campaigns(action,payload={}){if(!org||!org.roles.includes('hr_admin'))throw Error('HR administrator required');const {data,error}=await sb.rpc('ic_r09_campaigns',{p_org:org.id,p_action:action,p_payload:payload});if(error)throw Error(error.message);return data}
 async function submitRelationshipEvidence(id,record){
  if(!org||org.id!==id||!org.roles.includes('hr_admin'))throw Error('HR administrator access required');
  const envelope={schema:'ic.talent.exchange.v2',org_id:id,records:[record]};
  const {data:preview,error:previewError}=await sb.rpc('ic_r03_management',{p_org:id,p_action:'preview',p_payload:envelope});if(previewError)throw Error(previewError.message);if(preview?.records!==1)throw Error('Server did not confirm one validated record');
  if(org?.id!==id||!org.roles.includes('hr_admin'))throw Error('Organisation changed');
  const {data,error}=await sb.rpc('ic_r03_management',{p_org:id,p_action:'import',p_payload:envelope});if(error)throw Error(error.message);return data;
 }
 async function groups(action,payload={}){
  if(!org||!org.roles.includes('hr_admin'))throw Error('HR administrator required');
  const id=org.id;const {data,error}=await sb.rpc('ic_r1544_groups',{p_org:id,p_action:action,p_payload:payload});
  if(error)throw Error(error.message);if(org?.id!==id||!org.roles.includes('hr_admin')||data?.org_id!==id)throw Error('Group organisation mismatch');
  if(action==='read'&&(!Array.isArray(data.groups)||!Array.isArray(data.memberships)))throw Error('Invalid group register');
  if(action!=='read'&&data.ok!==true)throw Error('Group save not confirmed');return data;
 }
 async function distinctions(action,payload={}){
  if(!org||!org.roles.includes('hr_admin'))throw Error('HR administrator required');
  const id=org.id;
  const {data,error}=await sb.rpc('ic_r13_distinctions',{p_org:id,p_action:action,p_payload:payload});
  if(error)throw Error(error.message);
  if(org?.id!==id)throw Error('Organisation changed');
  return data;
 }
 async function myPeopleSources(){
  if(!org||!org.roles.includes('hr_admin'))throw Error('HR administrator required');
  const id=org.id;
  const read=async(name,payload={})=>{const {data,error}=await sb.rpc(name,{p_org:id,p_action:'read',p_payload:payload});if(error)throw Error(error.message);return data};
  // The production bank intentionally excludes Transport Group's isolated practice records.
  const legacyOnly=id===T;
  const result=await Promise.allSettled([read('ic_r03_management'),read('ic_r075_passport',{scope:'hr'}),legacyOnly?Promise.resolve(null):read('ic_r01_bank'),distinctions('read'),legacyOnly?Promise.resolve(null):sb.rpc('ic_assessment_current',{p_org:id}).then(({data,error})=>{if(error)throw Error(error.message);return data})]);
  const get=i=>result[i].status==='fulfilled'?result[i].value:null;
  const m=get(0),p=get(1),b=get(2),d=get(3),current=get(4);if(org?.id!==id||!org.roles.includes('hr_admin'))throw Error('Organisation changed');
  return {currentAssessments:Array.isArray(current?.assignments)&&Array.isArray(current?.competencies)?current:null,bankMode:legacyOnly?'legacy_only':'organisation_bank',management:m?.organisation?.id===id&&Array.isArray(m.evidence)?m:null,passport:Array.isArray(p?.people)&&Array.isArray(p?.actions)?p:null,bank:b?.organisation?.id===id&&Array.isArray(b.assignments)?b:null,distinctions:Array.isArray(d)?d.filter(x=>x.org_id===id):null};
 }
 // R14.1: scoped read-only source loader; downstream projections never grant access.
 async function calendarEvents(action,payload={}){
  if(!org||!org.roles.includes('hr_admin'))throw Error('HR administrator required');
  const id=org.id;const {data,error}=await sb.rpc('ic_r14_calendar',{p_org:id,p_action:action,p_payload:payload});
  if(error)throw Error(error.message);if(org?.id!==id||!org.roles.includes('hr_admin')||data?.org_id!==id)throw Error('Calendar organisation mismatch');
  if(action==='read'){if(!Array.isArray(data.events))throw Error('Invalid calendar response')}
  else if(data.ok!==true||data.event?.org_id!==id||data.event?.id!==payload.id)throw Error('Calendar save not confirmed');
  return data;
 }
 async function activitySources(){
  if(!org||!org.roles.includes('hr_admin'))throw Error('HR administrator required');
  const id=org.id,assertScope=()=>{if(org?.id!==id||!org.roles.includes('hr_admin'))throw Error('Organisation changed')};
  const [base,cycles,calendar]=await Promise.allSettled([myPeopleSources(),campaigns('read'),calendarEvents('read')]);assertScope();
  const sources=base.status==='fulfilled'?base.value:{management:null,passport:null,bank:null,distinctions:null};
  const result=cycles.status==='fulfilled'&&cycles.value?.org_id===id&&Array.isArray(cycles.value.campaigns)?cycles.value:null;
  const campaignDetails=[];
  if(result){
   const needed=result.campaigns.filter(c=>c?.id&&(!c.org_id||c.org_id===id)&&(['open','closed'].includes(c.stage)||Number(c.decided||0)>0||Number(c.actions_open||0)>0));
   for(let i=0;i<needed.length;i+=4){
    assertScope();
    const batch=await Promise.allSettled(needed.slice(i,i+4).map(async c=>{
     const d=await campaigns('detail',{campaign_id:c.id});
     if(d?.org_id!==id||d.campaign_id!==c.id||!Array.isArray(d.members))throw Error('Campaign response mismatch');return d;
    }));
    assertScope();for(const b of batch)if(b.status==='fulfilled')campaignDetails.push(b.value);
   }
  }
  assertScope();return {org:id,sources,campaigns:result,campaignDetails,appointments:calendar.status==='fulfilled'?calendar.value:null};
 }
 async function delivery(action,payload={}){if(!org||!org.roles.includes('hr_admin'))throw Error('HR administrator required');const id=org.id;const {data,error}=await sb.rpc('ic_delivery_setup',{p_org:id,p_action:action,p_payload:payload});if(error)throw Error(error.message);if(org?.id!==id)throw Error('Organisation changed');return data}
 async function deliverySubmissions(deliveryId){if(!org||!org.roles.includes('hr_admin'))throw Error('HR administrator required');const id=org.id;const {data,error}=await sb.rpc('ic_delivery_submissions',{p_org:id,p_delivery:deliveryId});if(error)throw Error(error.message);if(org?.id!==id||!Array.isArray(data))throw Error('Invalid submission register');return data}
 async function deliveryReconcile(deliveryId,attempt=null,assignment=null,reason=null){if(!org||!org.roles.includes('hr_admin'))throw Error('HR administrator required');const id=org.id;const {data,error}=await sb.rpc('ic_delivery_reconcile',{p_org:id,p_delivery:deliveryId,p_attempt:attempt,p_assignment:assignment,p_reason:reason});if(error)throw Error(error.message);if(org?.id!==id||!org.roles.includes('hr_admin')||(attempt?data?.ok!==true:!Array.isArray(data)))throw Error('Invalid reconciliation response');return data}
 async function deliveryPublish(deliveryId,attempt){if(!org||!org.roles.includes('hr_admin'))throw Error('HR administrator required');const id=org.id;const {data,error}=await sb.rpc('ic_delivery_publish',{p_org:id,p_delivery:deliveryId,p_attempt:attempt});if(error)throw Error(error.message);if(org?.id!==id||!org.roles.includes('hr_admin')||data?.ok!==true||data?.status!=='Published')throw Error('Publication not confirmed');return data}
 async function nadiReport(deliveryId,attempt){if(!org||!org.roles.includes('hr_admin'))throw Error('HR administrator required');const id=org.id;const {data,error}=await sb.rpc('ic_nadi_report',{p_org:id,p_delivery:deliveryId,p_attempt:attempt});if(error)throw Error(error.message);if(org?.id!==id||!org.roles.includes('hr_admin')||data?.version!=='5.2.0')throw Error('Report unavailable');return data}
 async function cohortAdmin(kind,action,payload={}){if(!org||!org.roles.includes('hr_admin'))throw Error('HR administrator required');if(!['master','members','sessions','setup'].includes(kind))throw Error('Invalid cohort register');const id=org.id;const {data,error}=await sb.rpc('ic_cohort_'+kind,{p_org:id,p_action:action,p_payload:payload});if(error)throw Error(error.message);if(org?.id!==id||data?.org_id!==id)throw Error('Organisation changed');return data}
 async function updateCoachingIntervention(person,record,values){if(!org||!org.roles.includes('coach'))throw Error('Assigned coach access required');const id=org.id;const {data,error}=await sb.rpc('ic_coaching_intervention_update',{p_org:id,p_person:person,p_id:record.id,p_revision:record.revision,p_objectives:values.objectives,p_status:values.status,p_outcome:values.outcome});if(error)throw Error(error.message);if(org?.id!==id||!org.roles.includes('coach')||data?.ok!==true)throw Error('Update not confirmed');return data}
 async function legacyCoachingHistory(person){if(!org||!org.roles.includes('coach'))throw Error('Assigned coach access required');const id=org.id;const {data,error}=await sb.rpc('ic_coaching_legacy_history',{p_org:id,p_person:person});if(error)throw Error(error.message);if(org?.id!==id||!org.roles.includes('coach')||!Array.isArray(data))throw Error('History unavailable');return data}
 async function coachingDevelopmentRegister(){if(!org||!org.roles.includes('coach'))throw Error('Assigned coach access required');const id=org.id;const {data,error}=await sb.rpc('ic_coaching_development_register',{p_org:id});if(error)throw Error(error.message);if(org?.id!==id||!org.roles.includes('coach')||!Array.isArray(data))throw Error('Development register unavailable');return data}
 async function interventionSessions(person,intervention,action='read',session=null,record=null){if(!org||!org.roles.includes('coach'))throw Error('Assigned coach access required');const id=org.id;const {data,error}=await sb.rpc('ic_intervention_sessions',{p_org:id,p_person:person,p_intervention:intervention,p_action:action,p_session:session,p_record:record});if(error)throw Error(error.message);if(org?.id!==id||!org.roles.includes('coach')||(action==='read'?!Array.isArray(data):data?.ok!==true||data.id!==session))throw Error('Session response not confirmed');return data}
 async function startCoachingAction(person,action){if(!org||!org.roles.includes('coach'))throw Error('Assigned coach access required');const id=org.id;const {data,error}=await sb.rpc('ic_start_coaching_action',{p_org:id,p_person:person,p_action:action});if(error)throw Error(error.message);if(org?.id!==id||!org.roles.includes('coach')||data?.ok!==true||data.person_id!==person)throw Error('Creation not confirmed');return data}
 async function coachingInterventions(person,action='read',title=null,assessment=null){if(!org||!org.roles.includes('coach'))throw Error('Assigned coach access required');const id=org.id;const {data,error}=await sb.rpc('ic_coaching_interventions',{p_org:id,p_person:person,p_action:action,p_title:title,p_assessment:assessment});if(error)throw Error(error.message);if(org?.id!==id||!org.roles.includes('coach'))throw Error('Organisation or role changed');if(action==='read'?!Array.isArray(data):data?.ok!==true||data.person_id!==person)throw Error('Intervention response not confirmed');return data}
 async function coachingSessions(assignment,action='read',record=null){if(!org||!org.roles.includes('coach'))throw Error('Assigned coach access required');const id=org.id;const {data,error}=await sb.rpc('ic_coaching_sessions',{p_org:id,p_assignment:assignment,p_action:action,p_record:record});if(error)throw Error(error.message);if(org?.id!==id||!org.roles.includes('coach'))throw Error('Organisation or role changed');if(action==='read'?!Array.isArray(data):data?.ok!==true)throw Error('Coaching response not confirmed');return data}
 async function coachingClientSnapshot(person){if(!org||!org.roles.includes('coach'))throw Error('Assigned coach access required');const id=org.id;const {data,error}=await sb.rpc('ic_coaching_client_snapshot',{p_org:id,p_person:person});if(error)throw Error(error.message);if(org?.id!==id||!org.roles.includes('coach')||!Array.isArray(data?.interventions)||!Array.isArray(data?.legacy))throw Error('Client snapshot unavailable');return data}
 async function coachingPeople(){if(!org||!org.roles.some(r=>['hr_admin','coach','assessor'].includes(r)))throw Error('Professional access required');const id=org.id,roles=org.roles.slice().sort().join(',');const {data,error}=await sb.rpc('ic_coaching_people',{p_org:id});if(error)throw Error(error.message);if(org?.id!==id||org.roles.slice().sort().join(',')!==roles||!Array.isArray(data))throw Error('People scope not confirmed');return data}
 async function myCoachingInterventions(){if(!org||!org.roles.includes('employee'))throw Error('Employee access required');const id=org.id;const {data,error}=await sb.rpc('ic_my_coaching_interventions',{p_org:id});if(error)throw Error(error.message);if(org?.id!==id||!org.roles.includes('employee')||!Array.isArray(data))throw Error('Intervention scope not confirmed');return data}
 async function myCoachingAppointments(){if(!org||!org.roles.includes('employee'))throw Error('Employee access required');const id=org.id;const {data,error}=await sb.rpc('ic_my_coaching_appointments',{p_org:id});if(error)throw Error(error.message);if(org?.id!==id||!org.roles.includes('employee')||!Array.isArray(data))throw Error('Appointment scope not confirmed');return data}
 async function scheduleCoachingGroup(group,coach,id,start,location){if(!org||!org.roles.includes('hr_admin')||!org.roles.includes('system_admin'))throw Error('System administrator with HR access required');const scope=org.id;const {data,error}=await sb.rpc('ic_schedule_coaching_group',{p_org:scope,p_group:group,p_coach:coach,p_id:id,p_start:start,p_location:location});if(error)throw Error(error.message);if(org?.id!==scope||!org.roles.includes('hr_admin')||!org.roles.includes('system_admin')||data?.org_id!==scope||data?.ok!==true||data.event?.id!==id||data.event?.coaching_group_id!==group)throw Error('Session save not confirmed');return data.event}
 async function coachingGroupAccess(action,groupId,coachId=null,progress=()=>{}){
  if(!org||!org.roles.includes('system_admin')||!org.roles.includes('hr_admin'))throw Error('System administrator with HR access required');
  const scope=org.id,check=()=>{if(org?.id!==scope||!org.roles.includes('system_admin')||!org.roles.includes('hr_admin'))throw Error('Organisation or permissions changed')};
  const call=async(name,args={})=>{check();const {data,error}=await sb.rpc(name,{p_org:scope,...args});if(error)throw Error(error.message);check();return data};
  const [register,memberships]=await Promise.all([groups('read'),call('ic6_admin_memberships')]);check();
  const group=register.groups.find(g=>g.id===groupId&&String(g.category).toLowerCase()==='coaching'&&!g.closed_at);
  if(!group)throw Error('Active coaching group required');
  const ids=[...new Set(register.memberships.filter(m=>m.group_id===groupId&&!m.to_date).map(m=>m.person_id))];
  if(memberships?.organisation?.id!==scope||!Array.isArray(memberships.memberships))throw Error('Coach register not confirmed');
  const coaches=scope===T?[]:memberships.memberships.filter(m=>m.role==='coach'&&m.active===true).map(m=>({id:m.user_id,label:m.email||m.user_id}));
  if(action==='list')return {coaches,count:ids.length,restricted:scope===T};
  if(action!=='assign'||!coaches.some(x=>x.id===coachId)||!ids.length)throw Error('Choose an active coach and non-empty group');
  const access=await call('ic6_admin_candidate_access');if(!Array.isArray(access?.grants))throw Error('Existing coach assignment register unavailable');
  const assigned=new Set(access.grants.filter(g=>g.user_id===coachId&&g.role==='coach').map(g=>g.person_id));let completed=ids.filter(id=>assigned.has(id)).length;
  try{for(const person of ids){if(assigned.has(person))continue;const result=await call('ic6_set_candidate_access',{p_user:coachId,p_role:'coach',p_person:person,p_active:true});if(result!==true)throw Error('Assignment not confirmed');completed++;progress(completed,ids.length)}}
  catch(err){throw Error(completed+' of '+ids.length+' candidate assignments confirmed. Retry to assign the remainder. '+err.message)}
  return {count:ids.length,assigned:completed};
 }
 async function groupCoachingNotes(action,{group=null,person=null,id=null,note=null,date=null}={}){if(!org||!org.roles.includes('coach'))throw Error('Assigned coach access required');const scope=org.id;const {data,error}=await sb.rpc('ic_group_coaching_notes',{p_org:scope,p_action:action,p_group:group,p_person:person,p_id:id,p_note:note,p_date:date});if(error)throw Error(error.message);if(org?.id!==scope||!org.roles.includes('coach')||(action==='save'?data?.ok!==true||data.id!==id:!Array.isArray(data)))throw Error('Coaching note response not confirmed');return data}
 return {scheduleCoachingGroup,coachingGroupAccess,groupCoachingNotes,coachingClientSnapshot,coachingPeople,myCoachingInterventions,myCoachingAppointments,coachingSessions,coachingDevelopmentRegister,legacyCoachingHistory,interventionSessions,startCoachingAction,coachingInterventions,updateCoachingIntervention,cohortAdmin,nadiReport,deliveryPublish,deliveryReconcile,deliverySubmissions,delivery,init,rpc,curriculum,passport,campaigns,groups,submitRelationshipEvidence,myPeopleSources,activitySources,calendarEvents,distinctions,selector,gate,switchTo,get org(){return org},get transport(){return org?.id===T&&org.roles.includes('hr_admin')},has:role=>!!org?.roles.includes(role),esc};
})();


