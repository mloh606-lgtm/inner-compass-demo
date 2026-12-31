/* R07.5: evidence maturity only; not a performance rating or promotion decision. */
window.ICDiscovery=(()=>{
 const names=['Identify','Profile','Assess','Triangulate','Validate'];
 const labels={missing:'Missing',pending_validation:'Review pending',expired:'Expired',verified:'Verified'};
 function evaluate({pathway,personId,requirements=[],evidence=[],asOf}){
  if(!pathway||pathway.status!=='approved')return {visibility:null,state:'not_configured',gates:[],nextAction:'Confirm applicable approved pathway'};
  if(!personId||!Number.isFinite(Date.parse(asOf)))throw Error('Employee and evaluation date required');
  const now=Date.parse(asOf),req=requirements.filter(r=>r.pathway_id===pathway.id&&r.version===pathway.version&&r.org_id===pathway.org_id);
  const gates=names.map((name,i)=>{
   const items=req.filter(r=>r.gate===i+1).map(r=>{
    const matches=evidence.filter(x=>x.person_id===personId&&x.pathway_id===pathway.id&&x.version===pathway.version&&x.requirement_id===r.id&&x.org_id===r.org_id&&Number.isFinite(Date.parse(x.observed_at))&&Date.parse(x.observed_at)<=now).sort((a,b)=>Date.parse(b.observed_at)-Date.parse(a.observed_at));
    const valid=matches.find(x=>x.validation_state==='validated'&&(!r.validity_days||now-Date.parse(x.observed_at)<=r.validity_days*86400000));
    const expired=matches.some(x=>x.validation_state==='validated');
    const pending=matches.some(x=>x.validation_state==='pending');
    return {id:r.id,mandatory:r.mandatory,state:valid?'verified':pending?'pending_validation':expired?'expired':'missing',label:r.instrument_ref||r.curriculum_ref||r.evidence_type,sourceKind:valid?.source_kind};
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
  return {visibility,state:configured?'evaluated':'not_configured',gates,nextAction:!configured?'Complete pathway configuration':item?'Gate '+next.gate+' — '+labels[item.state]+': '+item.label:next?'Gate '+next.gate+' — corroborate independent evidence':complete?'Maintain current evidence':'Review pathway standards'};
 }
 function rows(d){return d.people.map(p=>{const active=d.assignments.filter(a=>a.person_id===p.id).map(a=>d.pathways.find(x=>x.id===a.pathway_id&&x.version===a.version&&x.status==='approved')).filter(Boolean);
 const pathway=active.length===1?active[0]:null;const evaluation=evaluate({pathway,personId:p.id,requirements:d.requirements,evidence:d.evidence,asOf:d.asOf});
 if(active.length>1){evaluation.state='conflict';evaluation.nextAction='Resolve conflicting approved pathways'}
 return {p,pathway,evaluation,actions:d.actions.filter(a=>a.person_id===p.id)};})}
 return Object.freeze({evaluate,rows,names});
})();
