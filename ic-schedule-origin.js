/* R14.5: one-time, organisation-scoped scheduling context; no personal notes or names in storage. */
(function(root){
'use strict';
const KEY='ic-r14-schedule-origin',kinds=new Set(['relationship','assessment','coaching','passport','management','campaign']);
const validId=x=>typeof x==='string'&&x.length>0&&x.length<=120&&/^[a-zA-Z0-9_-]+$/.test(x);
function context(v,now=Date.now()){
 if(!v||!validId(v.org)||!kinds.has(v.kind))throw Error('Invalid scheduling context');
 const r={org:v.org,kind:v.kind,personId:validId(v.personId)?v.personId:null,campaignId:validId(v.campaignId)?v.campaignId:null,sourceId:validId(v.sourceId)?v.sourceId:null,created:now};
 if(r.kind==='campaign'){if(!r.campaignId)throw Error('Campaign required')}
 else if(!r.personId)throw Error('Person required');
 if(['assessment','coaching','passport','management'].includes(r.kind)&&!r.sourceId)throw Error('Originating record required');
 return r;
}
function resolve(r,{people=[],campaigns=[],sources={},org}){
 if(!r||r.org!==org)return null;
 const p=people.find(x=>x.id===r.personId&&(!x.org_id||x.org_id===org)),c=campaigns.find(x=>x.id===r.campaignId&&(!x.org_id||x.org_id===org));
 const base={kind:r.kind,personId:p?.id||null,campaignId:c?.id||null,sourceId:r.sourceId,category:'development',title:'',owner:''};
 if(r.kind==='campaign')return c?{...base,category:'campaign',title:'Campaign session: '+c.name}:null;
 if(!p)return null;
 if(r.kind==='relationship')return {...base,sourceId:null,category:'progression',title:'Career discussion'};
 if(r.kind==='assessment'||r.kind==='coaching'){
  const a=(sources.bank?.organisation?.id===org?sources.bank.assignments||[]:[]).find(x=>x.assignment_id===r.sourceId&&x.person_id===p.id&&(!x.org_id||x.org_id===org)),legacy=(p.assignments||[]).find(x=>x.id===r.sourceId);
  const v=a||legacy;if(!v||v.status==='cancelled')return null;
  const product=a?(sources.bank.products||[]).find(x=>x.id===a.product_id)?.name||a.product_id:v.product;
  const cid=a?.campaign_id||legacy?.campaign_id||null;
  if(r.kind==='coaching'&&String(a?.product_id||product).toLowerCase()!=='vorse')return null;
  if(r.kind==='assessment'&&!['assigned','open','in_progress','planned'].includes(v.status))return null;
  return {...base,campaignId:campaigns.some(c=>c.id===cid)?cid:null,category:r.kind==='coaching'?'development':'assessment',title:r.kind==='coaching'?'Coaching session':product+' assessment session'};
 }
 if(r.kind==='passport'){
  const a=(sources.passport?.actions||[]).find(x=>x.id===r.sourceId&&x.person_id===p.id&&(!x.org_id||x.org_id===org)&&['open','in_progress'].includes(x.status));
  return a?{...base,category:'passport',title:a.title,owner:a.owner_label||a.owner_role||''}:null;
 }
 if(r.kind==='management'){
  const a=(sources.management?.organisation?.id===org?sources.management.evidence||[]:[]).find(x=>x.id===r.sourceId&&x.person_id===p.id&&(!x.org_id||x.org_id===org)&&x.validation_state==='validated'&&['development','progression','contribution','risk'].includes(x.domain)&&['open','in_progress','planned','assigned'].includes(x.status));
  return a?{...base,category:a.domain,title:a.title,owner:a.owner||''}:null;
 }
 return null;
}
function start(v){const org=root.ICWorkspace?.org?.id;if(!org||v.org!==org||!root.ICWorkspace.has('hr_admin'))return false;const r=context(v);root.sessionStorage.setItem(KEY,JSON.stringify(r));if(root.location.pathname.endsWith('/professional.html'))root.location.assign('./workspace.html#calendar');else root.location.hash='#calendar';return true}
function take(org){let r;try{const raw=root.sessionStorage.getItem(KEY);root.sessionStorage.removeItem(KEY);if(raw)r=JSON.parse(raw)}catch{return null}if(!r||r.org!==org||!Number.isFinite(r.created)||Date.now()-r.created>300000||r.created>Date.now())return null;try{return context(r,r.created)}catch{return null}}
const api={start,take,context,resolve};root.ICScheduleOrigin=api;if(typeof module!=='undefined')module.exports=api;
})(typeof window!=='undefined'?window:globalThis);
