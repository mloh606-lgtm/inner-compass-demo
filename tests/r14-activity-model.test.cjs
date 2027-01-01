const assert=require('node:assert/strict'),{build,work,agenda,localDay,date}=require('../ic-activity-model.js');
const org='o1',other='o2',now=Date.parse('2027-01-01T16:30:00Z');
const people=[{id:'p1',org_id:org,name:'Employee 1',career:{department:'Operations'},assignments:[{id:'a1',product:'APX',status:'assigned',due_date:'2027-01-01'},{id:'a2',product:'BORN',status:'assigned'}]},{id:'p2',org_id:other,name:'Outside',assignments:[]}];
const sources={bank:{organisation:{id:org},products:[{id:'apx',name:'APX'}],assignments:[{assignment_id:'a1',person_id:'p1',product_id:'apx',status:'completed',due_date:'2027-01-01'},{assignment_id:'outside',person_id:'p2',product_id:'apx',status:'assigned'}]},
 management:{organisation:{id:org},evidence:[
 {id:'old',person_id:'p1',domain:'development',track_ref:'track',title:'Old',observed_at:'2026-12-01',validation_state:'validated',status:'open'},
 {id:'new',person_id:'p1',domain:'development',track_ref:'track',title:'Latest',observed_at:'2026-12-02',validation_state:'validated',status:'completed'},
 {id:'pending',person_id:'p1',domain:'development',track_ref:'track',title:'New request',observed_at:'2026-12-03',validation_state:'pending',status:'completed',review_date:'2027-01-01'},
 {id:'risk',person_id:'p1',domain:'risk',track_ref:'risk',title:'Follow-up',observed_at:'2026-12-04',validation_state:'validated',status:'open',review_date:'2027-01-02'},
 {id:'future',person_id:'p1',domain:'risk',title:'Future',observed_at:'2027-03-01',validation_state:'validated',status:'open'}]},
 passport:{people:[{id:'p1'}],actions:[{id:'ps1',org_id:org,person_id:'p1',title:'Reviewed passport',status:'open',due_date:'2027-01-01'},{id:'ps2',org_id:other,person_id:'p1',title:'Outside',status:'open'}]},
 distinctions:[{id:'d1',org_id:org,person_id:'p1',code:'D',state:'pending',review_date:'2027-01-01'},{id:'d2',org_id:org,person_id:'p1',code:'M',state:'approved',review_date:'2027-01-04'},{id:'d3',org_id:org,person_id:'p1',code:'R',state:'revoked',review_date:'2027-01-04'}]};
const campaigns={org_id:org,campaigns:[{id:'c1',name:'Campaign',stage:'open',start_date:'2027-01-01',due_date:'2027-01-08',decided:1,actions_open:1},{id:'c2',name:'Other',stage:'open',actions_open:1}]};
const campaignDetails=[{org_id:org,campaign_id:'c1',members:[{person_id:'p1',action_state:'open',action_title:'Review outcome',action_due:'2027-01-03',action_owner:'HR'}],assignments:[{assignment_id:'a1',person_id:'p1'}]},{org_id:other,campaign_id:'c2',members:[{person_id:'p1',action_state:'open',action_title:'Wrong org'}]}];
const args={org,people,sources,campaigns,campaignDetails,now};
const before=JSON.stringify(args),m=build(args),rows=m.activities,by=s=>rows.find(x=>x.sourceId===s),w=work(m);
assert.equal(m.today,'2027-01-02');assert.equal(localDay(now,'UTC'),'2027-01-01');assert.equal(date('2027-02-30'),null);assert.equal(date('2028-02-29'),'2028-02-29');
assert.equal(rows.filter(x=>x.source==='assessment'&&x.sourceId==='a1').length,1);assert.equal(by('a1').status,'completed');assert.equal(by('a2').status,'open');
assert.equal(by('outside'),undefined);assert.equal(by('ps2'),undefined);assert.equal(m.coverage.bank,'partial');assert.equal(m.coverage.passport,'partial');
assert.equal(by('old'),undefined);assert.equal(by('new').status,'completed');assert.equal(by('pending').status,'awaiting_review');assert.equal(by('pending').due,null);assert.equal(by('future'),undefined);
assert.equal(by('d1').status,'awaiting_review');assert.equal(by('d2').due,'2027-01-04');assert.equal(by('d3'),undefined);assert.equal(by('d1').route.tab,'Portfolio');assert.equal(by('d2').route.tab,'Portfolio');
assert.equal(w.find(x=>x.sourceId==='a2').bucket,'unscheduled');assert.equal(w.find(x=>x.sourceId==='risk').bucket,'today');assert.equal(w.find(x=>x.sourceId==='ps1').bucket,'overdue');assert.equal(w.find(x=>x.sourceId==='d2').bucket,'upcoming');assert.equal(w.find(x=>x.sourceId==='pending').bucket,'awaiting_review');
assert.equal(w.some(x=>x.sourceId==='a1'),false);assert.equal(w.some(x=>x.source==='campaign_period'),false);
assert.equal(agenda(m,'2027-01-02','2027-01-02').some(x=>x.kind==='period'&&x.campaignId==='c1'),true);
assert.equal(agenda(m,'2027-01-02','2027-01-02').some(x=>x.kind==='deadline'&&x.sourceId==='risk'),true);
assert.equal(agenda(m,'2027-01-01','2027-01-09').some(x=>x.kind==='appointment'),false);
assert.equal(m.coverage.campaignFollowups,'partial');assert.equal(rows.some(x=>x.title==='Wrong org'),false);
assert.equal(build({org,people,now}).coverage.bank,'unavailable');assert.throws(()=>build({org}));assert.throws(()=>agenda(m,'2027-02-31','2027-03-02'));
assert.equal(JSON.stringify(args),before);assert.equal(new Set(rows.map(x=>x.id)).size,rows.length);
const wrong=build({org,people,sources:{bank:{organisation:{id:other},assignments:[]},passport:{org_id:other,people:[],actions:[]}},now});assert.equal(wrong.coverage.bank,'unavailable');assert.equal(wrong.coverage.passport,'unavailable');
console.log('R14.1: 38 activity projection, UTC/local-day, deduplication, status and isolation assertions passed');
