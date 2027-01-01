const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const {range,navigate,addDays,addMonths,monday,dayList,filter,periodLanes,eventDays}=require('../ic-calendar.js');
const {agenda,appointment}=require('../ic-activity-model.js');
const {markSource,sourceReturnRoute}=require('../ic-activity-desk.js');
assert.deepEqual(range('week','2027-01-01'),{from:'2026-12-28',to:'2027-01-03'});
assert.deepEqual(range('day','2027-01-01'),{from:'2027-01-01',to:'2027-01-01'});
assert.deepEqual(range('agenda','2027-01-01'),{from:'2027-01-01',to:'2027-01-30'});
assert.deepEqual(range('month','2027-01-01'),{from:'2026-12-28',to:'2027-01-31',month:'2027-01'});
assert.equal(dayList('2026-12-28','2027-01-31').length,35);
assert.equal(addMonths('2027-01-31',1),'2027-02-28');assert.equal(addMonths('2028-01-31',1),'2028-02-29');assert.equal(addDays('2026-12-31',1),'2027-01-01');
assert.equal(navigate('week','2027-01-01',1),'2027-01-08');assert.equal(navigate('month','2027-01-01',-1),'2026-12-01');assert.equal(monday('2027-01-03'),'2026-12-28');
const activities=[{id:'p1',title:'Campaign A',source:'campaign_period',start:'2026-12-30',end:'2027-01-05',status:'open',category:'campaign'},
{id:'p2',title:'Campaign B',source:'campaign_period',start:'2027-01-01',end:'2027-01-04',status:'open',category:'campaign'},
{id:'p3',title:'Campaign C',source:'campaign_period',start:'2027-01-06',end:'2027-01-06',status:'open',category:'campaign'},
{id:'d1',title:'APX due',source:'assessment',due:'2027-01-02',status:'open',category:'assessment',personId:'person',owner:null},
{id:'d2',title:'Completed',source:'assessment',due:'2027-01-03',status:'completed',category:'assessment',personId:'person'},
{id:'cancel',title:'Cancelled',source:'assessment',due:'2027-01-02',status:'cancelled'},
{id:'a1',title:'Scheduled conversation',source:'appointment',startAt:'2027-01-01T16:00:00Z',endAt:'2027-01-01T17:00:00Z',status:'open',category:'progression',personId:'person',owner:'HR'}];
const model={zone:'Asia/Kuala_Lumpur',activities},entries=agenda(model,'2027-01-01','2027-01-07');
assert.equal(entries.length,6);assert.equal(entries.find(x=>x.id==='a1').kind,'appointment');assert.equal(entries.find(x=>x.id==='d1').kind,'deadline');
assert.equal(entries.find(x=>x.id==='a1').localStart,'2027-01-02');assert.equal(entries.find(x=>x.id==='a1').startTime,'00:00');assert.equal(entries.find(x=>x.id==='a1').endTime,'01:00');
assert.equal(appointment({...activities[6],startAt:'2027-01-01T16:00:00'},model.zone),null);assert.equal(appointment({...activities[6],endAt:'2027-01-01T15:00:00Z'},model.zone),null);
assert.equal(appointment({...activities[6],startAt:'2027-01-01T15:00:00Z',endAt:'2027-01-01T16:00:00Z'},model.zone).localEnd,'2027-01-01');
assert.equal(filter(entries,{openOnly:true}).length,5);assert.deepEqual(filter(entries,{person:'person',kind:'appointment'}).map(x=>x.id),['a1']);assert.deepEqual(filter(entries,{owner:'__unassigned__',category:'assessment',openOnly:true}).map(x=>x.id),['d1']);
const lanes=periodLanes(entries,'2027-01-01','2027-01-07');assert.equal(lanes.length,2);assert.equal(lanes.flat().length,3);assert.equal(lanes[0][0].start,'2027-01-01');assert.equal(lanes[0][1].id,'p3');assert.deepEqual(eventDays(entries.find(x=>x.id==='p1'),'2027-01-01','2027-01-03'),{start:'2027-01-01',end:'2027-01-03'});
markSource('org','#campaigns/review','#calendar');assert.equal(sourceReturnRoute('org','#campaigns/review'),'#calendar');assert.equal(sourceReturnRoute('other','#campaigns/review'),null);markSource('org','#campaigns/review','https://other.example');assert.equal(sourceReturnRoute('org','#campaigns/review'),'#candidates/actions');
const read=f=>fs.readFileSync(path.resolve(__dirname,'..',f),'utf8'),html=read('workspace.html');
assert.match(html,/if\(page==='calendar'\)/);assert.match(html,/ICCalendar\.render\(view,ICActivityModel\.build/);assert.match(html,/openActivitySource\(r,ps,org,'#calendar'\)/);assert.match(read('ic-one-shell.js'),/\['calendar','Calendar',main\('calendar'\)\]/);assert.match(read('ic-my-people.js'),/Return to Calendar/);
const renderer=html.slice(html.indexOf('function openCard(p)'),html.indexOf('const pocQuestions='));
assert.equal(crypto.createHash('sha256').update(renderer).digest('hex'),'913576298cd99715f6eec6dff8da47ee40537dd3344f1464379ec1fafeb7176a');
console.log('R14.3: 37 calendar date, period, appointment, filter, source navigation and protected card assertions passed');
