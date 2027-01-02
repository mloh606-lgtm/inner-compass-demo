/* R07.5: evidence maturity only; not a performance rating or promotion decision. */
window.ICDiscovery=(()=>{
 const names=['Identify','Develop','Explore','Apply','Story'];
 const labels={missing:'Missing',pending_validation:'Review pending',available:'Current evidence available',expired:'Expired',verified:'Verified'};
 function evaluate({pathway,personId,requirements=[],evidence=[],currentSources=[],asOf}){
  if(!pathway||pathway.status!=='approved')return {visibility:null,state:'not_configured',gates:[],nextAction:'Confirm applicable approved pathway'};
  if(!personId||!Number.isFinite(Date.parse(asOf)))throw Error('Employee and evaluation date required');
  const now=Date.parse(asOf),req=requirements.filter(r=>r.pathway_id===pathway.id&&r.version===pathway.version&&r.org_id===pathway.org_id);
  const gates=names.map((name,i)=>{
   const items=req.filter(r=>r.gate===i+1).map(r=>{
    const matches=evidence.filter(x=>x.person_id===personId&&x.pathway_id===pathway.id&&x.version===pathway.version&&x.requirement_id===r.id&&x.org_id===r.org_id&&Number.isFinite(Date.parse(x.observed_at))&&Date.parse(x.observed_at)<=now).sort((a,b)=>Date.parse(b.observed_at)-Date.parse(a.observed_at));
    const valid=matches.find(x=>x.validation_state==='validated'&&(!r.validity_days||now-Date.parse(x.observed_at)<=r.validity_days*86400000));
    const expired=matches.some(x=>x.validation_state==='validated');
    const pending=matches.some(x=>x.validation_state==='pending');const available=currentSources.some(x=>x.person_id===personId&&x.pathway_id===pathway.id&&x.version===pathway.version&&x.requirement_id===r.id&&Number.isFinite(Date.parse(x.observed_at))&&Date.parse(x.observed_at)<=now&&(!r.validity_days||now-Date.parse(x.observed_at)<=r.validity_days*86400000));
    return {id:r.id,mandatory:r.mandatory,state:valid?'verified':pending?'pending_validation':available?'available':expired?'expired':'missing',label:r.instrument_ref||r.curriculum_ref||r.evidence_type,sourceKind:valid?.source_kind};
   });
   const mandatory=items.filter(x=>x.mandatory);
   let state=!items.length?'not_configured':!mandatory.length?'not_applicable':mandatory.every(x=>x.state==='verified')?'verified':'open';
   if(i===3&&state==='verified'&&new Set(mandatory.map(x=>x.sourceKind).filter(x=>x&&x!=='manual')).size<2)state='open';
   return {gate:i+1,name,items,state};
  });
  const configured=gates.every(g=>g.state!=='not_configured')&&gates[3].items.filter(x=>x.mandatory).length>=2&&gates[4].items.some(x=>x.mandatory);
  const done=n=>gates[n-1].state==='verified',complete=gates.every(g=>['verified','not_applicable'].includes(g.state));
  const visibility=!configured?null:complete&&[1,2,3,4,5].every(done)?'A':done(1)&&done(2)&&done(3)?'B':gates.some(g=>g.items.some(x=>x.state==='verified'))?'C':'D';
  const next=gates.find(g=>g.state==='open'),item=next?.items.find(x=>x.mandatory&&x.state!=='verified');
  return {visibility,state:configured?'evaluated':'not_configured',gates,nextAction:!configured?'Complete pathway configuration':item?next.name+' — '+labels[item.state]+': '+item.label:next?next.name+' — corroborate independent evidence':complete?'Maintain current evidence':'Review pathway standards'};
 }
 function rows(d){return d.people.map(p=>{const active=d.assignments.filter(a=>a.person_id===p.id).map(a=>d.pathways.find(x=>x.id===a.pathway_id&&x.version===a.version&&x.status==='approved')).filter(Boolean);
 const pathway=active.length===1?active[0]:null;const evaluation=evaluate({pathway,personId:p.id,requirements:d.requirements,evidence:d.evidence,currentSources:d.current_sources||[],asOf:d.asOf});
 if(active.length>1){evaluation.state='conflict';evaluation.nextAction='Resolve conflicting approved pathways'}
 return {p,pathway,evaluation,actions:d.actions.filter(a=>a.person_id===p.id)};})}
 // Canonical indicators: the Passport and register share the same gate evaluation.
 function stageStates(evaluation){
  if(!evaluation||evaluation.state!=='evaluated')return names.map(()=>null);
  return names.map((_,i)=>{const gate=evaluation.gates[i];return gate?.state==='verified'||gate?.state==='not_applicable'?true:gate?.state==='open'?false:null});
 }
 function currentGate(evaluation){
  const states=stageStates(evaluation);return states.every(x=>x===true)?6:states.some(x=>x===null)?null:states.findIndex(x=>x===false)+1;
 }
 // UAT plan only: no validation or progression writes. Existing source coverage bounds targets.
 function transportPlan(d){
  const rs=rows(d).filter(x=>x.pathway?.id==='75000000-0000-4000-8000-000000000001'&&x.pathway.org_id==='10000000-0000-4000-8000-000000000001'&&x.pathway.version===1);
  if(rs.length!==60)return [];
  const plans=rs.map(row=>{
   const entries=d.evidence.filter(x=>x.person_id===row.p.id&&x.pathway_id===row.pathway.id&&x.version===row.pathway.version&&x.org_id===row.pathway.org_id&&['pending','validated'].includes(x.validation_state)&&Number.isFinite(Date.parse(x.observed_at))&&Date.parse(x.observed_at)<=Date.parse(d.asOf));
   const eligible=(req)=>entries.filter(x=>x.requirement_id===req.id&&( ['assessment','observation','contribution'].includes(req.evidence_type)?x.source_kind===req.evidence_type:x.source_kind==='manual')&&(!req.validity_days||Date.parse(d.asOf)-Date.parse(x.observed_at)<=req.validity_days*86400000)).sort((a,b)=>(a.validation_state==='validated'?0:1)-(b.validation_state==='validated'?0:1)||Date.parse(b.observed_at)-Date.parse(a.observed_at)||a.id.localeCompare(b.id))[0];
   const reqs=d.requirements.filter(r=>r.org_id===row.pathway.org_id&&r.pathway_id===row.pathway.id&&r.version===row.pathway.version&&r.mandatory);
   const available=g=>{const rr=reqs.filter(r=>r.gate===g);return rr.length>0&&rr.every(r=>eligible(r))};
   let ceiling=1;while(ceiling<=5&&available(ceiling))ceiling++;
   return {row,reqs,eligible,ceiling};
  }).sort((a,b)=>b.ceiling-a.ceiling||a.row.p.employee_ref.localeCompare(b.row.p.employee_ref)||a.row.p.id.localeCompare(b.row.p.id));
  return plans.map((p,i)=>{
   const intended=i<3?5:i<18?4:i<40?3:i<52?2:1;
   const target=Math.min(intended,p.ceiling),ids=p.reqs.filter(r=>r.gate<target).map(r=>p.eligible(r)).filter(x=>x?.validation_state==='pending').map(x=>x.id);
   return {person_id:p.row.p.id,target,ids};
  });
 }
 return Object.freeze({evaluate,rows,names,stageStates,currentGate,transportPlan});
})();
