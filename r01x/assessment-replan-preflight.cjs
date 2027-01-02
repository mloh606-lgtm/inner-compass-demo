/* Run from repository root: node r01x/assessment-replan-preflight.cjs
 * Offline source/model checks only; database and browser acceptance remain separate.
 */
'use strict';
const assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm'),path=require('node:path'),cp=require('node:child_process');
const root=path.resolve(__dirname,'..'),read=p=>fs.readFileSync(path.join(root,p),'utf8');
let n=0;const check=(condition,label)=>{assert.ok(condition,label);n++};
for(const p of ['ic-assessment-bank.js','ic-campaigns.js','ic-discovery.js','ic-my-people.js','ic-one-shell.js','ic-passport.js','ic-workspace-context.js']){cp.execFileSync(process.execPath,['--check',path.join(root,p)]);n++}
const bank=read('ic-assessment-bank.js'),inv=read('r01x/assessment-inventory-06.sql'),d04=read('r01x/assessment-result-processing-04.sql'),d03=read('r01x/campaign-operations-03.sql'),d05=read('r01x/talent-record-passport-05.sql');
check(bank.includes('<th>Code</th><th>Purpose</th><th>Category</th><th>Audience</th><th>Delivery method</th><th>Version</th>'),'six inventory columns');
check(bank.includes("sb.rpc('ic_assessment_inventory'"),'aggregate inventory endpoint');
check(!/jsonb_build_object\([^\n]*'person_id'/.test(inv),'no person-level inventory response');
check(inv.includes('count(distinct a.person_id)')&&inv.includes('count(distinct a.campaign_id)'),'unique utilisation counts');
check(inv.includes("auth.jwt()->>'aal'")&&inv.includes("m.access_role='hr_admin'"),'MFA and HR gate');
check(inv.includes("'read_only',p_org=sandbox"),'isolated demo read-only');
check(d03.includes('Every enrolled candidate needs an assessment assignment')&&d03.includes('Completed assignments must have original result evidence'),'closure checks');
check(d03.includes('Record all decisions and complete follow-ups before closing'),'review governance preserved');
check(d04.includes('primary key(org_id,competency_id)')&&d04.includes('owner_product is distinct from new.product_id'),'one owner');
check(d04.includes('r.completed_at desc')&&d04.includes('assessment_result_completion_identity'),'chronological identity');
check(d04.includes('scale_or_level_required')&&d04.includes('mapping_conflict'),'fail closed on incompatible evidence');
check(!/\b(update|insert into|delete from|truncate)\s+inner_compass\.results\b/i.test(d04),'no raw result mutation');
check(d05.includes("'superseded'")&&d05.includes("'current_sources'"),'passport current source status');
check(d05.includes('HR validation required'),'HR approval retained');
const model=require(path.join(root,'ic-my-people.js'));
const p={id:'p',name:'Test',career:{},assignments:[{id:'old',product:'APX',product_id:'apx',status:'completed',completed_at:'2026-01-01T00:00:00Z'},{id:'new',product:'APX',product_id:'apx',status:'completed',completed_at:'2026-12-01T00:00:00Z'},{id:'pending',product:'B.O.R.N.',product_id:'born',status:'assigned'}]},now=Date.parse('2027-01-02T00:00:00Z');
let a=model.model(p,{bankMode:'legacy_only'},now).assessments;
check(a.find(x=>x.id==='new').current===true&&a.find(x=>x.id==='old').current===false,'latest demo result');
check(a.find(x=>x.id==='pending').current===undefined,'pending not current');
a=model.model(p,{currentAssessments:{assignments:['new'],competencies:[{assignment_id:'new',code:'C',level:4,status:'current'}]}},now).assessments;
check(a.find(x=>x.id==='new').competencies[0].level===4&&a.find(x=>x.id==='old').competencies.length===0,'one current competency');
check(model.model(p,{},now).assessments[0].current===undefined,'unavailable evidence not guessed');
const ctx={window:{}};vm.createContext(ctx);vm.runInContext(read('ic-discovery.js'),ctx);const d=ctx.window.ICDiscovery;
const pathway={id:'P',org_id:'O',version:1,status:'approved'},req={id:'R',org_id:'O',pathway_id:'P',version:1,gate:3,mandatory:true,evidence_type:'assessment',instrument_ref:'apx'},base={pathway,personId:'p',requirements:[req],asOf:'2027-01-02T00:00:00Z'},cur={person_id:'p',pathway_id:'P',version:1,requirement_id:'R',observed_at:'2026-12-01T00:00:00Z'},ev={...cur,org_id:'O',source_kind:'assessment'};
const state=x=>d.evaluate({...base,...x}).gates[2].items[0].state;
check(state({currentSources:[cur]})==='available','available not verified');
check(state({currentSources:[cur],evidence:[{...ev,validation_state:'superseded'}]})==='available','superseded not verified');
check(state({currentSources:[cur],evidence:[{...ev,validation_state:'pending'}]})==='pending_validation','review required');
check(state({currentSources:[cur],evidence:[{...ev,validation_state:'validated'}]})==='verified','approved source verified');
check(state({currentSources:[{...cur,person_id:'other'}]})==='missing','other employee evidence not counted');
console.log(n+' offline source/model checks passed');
