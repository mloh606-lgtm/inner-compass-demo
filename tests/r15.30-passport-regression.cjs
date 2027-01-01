/* R15.30 regression: isolated generated fixture, no employee data or remote writes. */
const assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
const root=path.resolve(__dirname,'..');global.window=global;
vm.runInThisContext(fs.readFileSync(path.join(root,'ic-discovery.js'),'utf8'));
vm.runInThisContext(fs.readFileSync(path.join(root,'ic-my-people.js'),'utf8'));
const org_id='10000000-0000-4000-8000-000000000001',pathway_id='75000000-0000-4000-8000-000000000001',version=1,asOf='2027-01-02T00:00:00Z';
const people=Array.from({length:60},(_,i)=>({id:'fixture-'+i,employee_ref:'T-'+String(i).padStart(2,'0'),name:'Test '+i,career:{}}));
const requirements=[[1,'identity',null,true],[2,'career',null,true],[3,'assessment','apx',true],[3,'assessment','born',false],[3,'assessment','leadersignature',false],[3,'assessment','vorse',false],[4,'contribution',null,true],[4,'observation',null,true],[5,'management_review',null,true]].map(([gate,evidence_type,instrument_ref,mandatory],i)=>({org_id,pathway_id,version,id:'req-'+i,gate,evidence_type,instrument_ref,mandatory,validation_required:true}));
const evidence=[];for(let i=0;i<60;i++)for(const r of requirements){if(r.gate<=2||(r.instrument_ref==='apx'&&i<18)||(r.evidence_type==='contribution'&&i<3)||(r.evidence_type==='observation'&&i<15)||(r.instrument_ref==='vorse'&&i<40)){evidence.push({org_id,pathway_id,version,id:'ev-'+i+'-'+r.id,person_id:people[i].id,requirement_id:r.id,source_kind:r.gate<=2?'manual':r.evidence_type,validation_state:'pending',observed_at:asOf})}}
const d={asOf,people,requirements,evidence,actions:[],pathways:[{org_id,id:pathway_id,version,status:'approved'}],assignments:people.map(p=>({org_id,pathway_id,version,person_id:p.id}))};
const plan=ICDiscovery.transportPlan(d),ids=new Set(plan.flatMap(p=>p.ids)),sim=structuredClone(d);
assert.equal(plan.length,60);assert.equal(ids.size,116);assert.equal(ICDiscovery.transportPlan({...d,people:d.people.slice(0,59)}).length,0);
for(const x of sim.evidence)if(ids.has(x.id))x.validation_state='validated';
const rows=ICDiscovery.rows(sim),counts=Array.from({length:6},(_,i)=>rows.filter(r=>ICDiscovery.currentGate(r.evaluation)===i+1).length);
assert.deepEqual(counts,[8,12,22,15,3,0]);assert(d.evidence.every(x=>x.validation_state==='pending'));
for(const r of rows)assert.deepEqual(ICMyPeople.model(r.p,{passport:sim}).stages,ICMyPeople.model(r.p,{passport:d}).stages);
assert.deepEqual([0,1,2,3,4].map(ICMyPeople.ideaTab),[1,3,0,4,2]);
const native={id:'u',employee_ref:'X',name:'X',career:{},assignments:[{id:'apx',status:'completed',source:'native',version:'1'}]};
const sources={management:{evidence:['development','contribution'].map((domain,i)=>({id:'native-'+i,person_id:'u',domain,status:'completed',validation_state:'validated',observed_at:'2026-12-01'}))}};
assert.deepEqual(ICMyPeople.model(native,sources,Date.parse(asOf)).stages,[true,true,true,true,true]);
sources.management.evidence[0].validation_state='pending';
assert.deepEqual(ICMyPeople.model(native,sources,Date.parse(asOf)).stages,[true,false,true,true,true]);
const r=rows.find(x=>ICDiscovery.currentGate(x.evaluation)===5);
sim.evidence.push({org_id,pathway_id,version,id:'test-management-only',person_id:r.p.id,requirement_id:requirements[8].id,source_kind:'manual',validation_state:'validated',observed_at:asOf});
assert.equal(ICDiscovery.currentGate(ICDiscovery.rows(sim).find(x=>x.p.id===r.p.id).evaluation),6);
const dup=structuredClone(d);dup.assignments.push(dup.assignments[0]);assert.equal(ICDiscovery.currentGate(ICDiscovery.rows(dup)[0].evaluation),null);
const other=structuredClone(d);other.pathways[0].org_id='other';assert.equal(ICDiscovery.transportPlan(other).length,0);
console.log('R15.30: generated 60-person progression, 116 decisions, independent source-based register, completion and conflict checks passed.');
