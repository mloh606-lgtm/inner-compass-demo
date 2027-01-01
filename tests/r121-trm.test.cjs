const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const {model,story,filtered,recordData}=require('../ic-my-people.js');
const now=Date.parse('2027-01-01'),org='org1';
const p={id:'p1',name:'Aisha',employee_ref:'E001',career:{department:'Operations',position:'Manager',grade:'M1',joined:'2020-01-01',appointed:'2022-01-01',gradeSince:'2024-01-01',birth_date:'1980-01-01',synthetic:true,portrait_demo:{synthetic:true,interventions:[{type:'Training',status:'Completed'},{type:'Project / assignment',status:'In progress',title:'Project X'}],appraisals:[{period:'2025',rating:3,scale:5},{period:'2026',rating:4,scale:5}]}},assignments:Array.from({length:10},(_,i)=>({id:'a'+i,product:i===0?'B.O.R.N.':'APX',status:'assigned'}))};
const sources={management:{evidence:[{id:'e',person_id:'p1',validation_state:'validated',observed_at:'2026-01-01',domain:'contribution',status:'completed',outcome:'Validated outcome',track_ref:'abc'}],people:[]},passport:{requirements:[{id:'r',pathway_id:'p',version:1,org_id:org,evidence_type:'induction'}],evidence:[{person_id:'p1',requirement_id:'r',pathway_id:'p',version:1,org_id:org,validation_state:'validated',observed_at:'2026-01-01'}],actions:[]},bank:{assignments:[],products:[]}};
const r=model(p,sources,now);assert.deepEqual(r.stages,[true,true,true,true,true]);assert.equal(r.actions.length,11);assert.equal(r.actions[0].code,'BRN');assert.equal(r.appraisal.rating,4);assert.equal(r.tenure,'7y 0m');assert.equal(r.age,47);assert.equal(story([true,true,true,null]),true);assert.equal(story([true,false,false,null]),false);assert.equal(story([true,true,null,false]),null);
const no=model({id:'p2',name:'Bob',assignments:[]},{},now);assert.deepEqual(no.stages,[null,null,null,null,null]);assert.equal(filtered([r,no],{scope:'current'}).length,0);assert.equal(filtered([r,no],{scope:'attention'})[0],r);assert.equal(filtered([r,no],{letter:'B'})[0],no);assert.equal(filtered([r,no],{stage:2})[0],r);assert.equal(filtered([r,no],{q:'e001'})[0],r);assert.equal(filtered([r,no],{team:'Operations'})[0],r);
const changed=structuredClone(sources);changed.bank.assignments=[{assignment_id:'a0',person_id:'p1',product_id:'born',status:'completed'}];assert.equal(model(p,changed,now).actions.length,10);changed.bank.assignments[0].person_id='other';assert.equal(model(p,changed,now).actions.length,11);
console.log('R12 model: 17 assertions passed');

const detail=recordData(r,sources);assert.equal(detail.portfolio.length,2);assert.equal(detail.timeline.length,3);assert.equal(detail.appraisals.length,2);assert.equal(recordData(no,{}).portfolio.length,0);assert.ok(!detail.evidence.some(x=>x.person_id!=='p1'));
const baselineHtml=fs.readFileSync(path.join(__dirname,'..','workspace.html'),'utf8');const protectedCard=baselineHtml.slice(baselineHtml.indexOf('function openCard(p){'),baselineHtml.indexOf('}const pocQuestions=')+1);assert.equal(require('node:crypto').createHash('sha256').update(protectedCard).digest('hex'),'1ae99f098928c35ed7b608d9a7fa0d75f0010a2a96f7d8b432e053486dbaed7f');console.log('Career, portfolio, and Talent Card regression assertions passed');
if(process.argv.includes('--browser'))(async()=>{
 const {chromium}=require('playwright');const browser=await chromium.launch({headless:true,...(process.env.CHROMIUM_PATH?{executablePath:process.env.CHROMIUM_PATH}:{}),args:['--no-sandbox']});
 const html=fs.readFileSync(path.join(__dirname,'..','workspace.html'),'utf8'),css=html.match(/<style>([\s\S]*?)<\/style>/)[1]+['ic-one-shell.css','ic-r111.css','ic-my-people.css'].map(f=>fs.readFileSync(path.join(__dirname,'..',f),'utf8')).join('\n');
 const script=fs.readFileSync(path.join(__dirname,'..','ic-my-people.js'),'utf8');
 for(const [width,height] of [[1440,900],[1024,768],[390,844]]){
  const page=await browser.newPage({viewport:{width,height}});const faults=[];page.on('pageerror',e=>faults.push(e.message));
  await page.setContent('<style>'+css+'</style><body class="ic-one"><div class="shell"><aside class="sidebar"><div class="brand"><strong>Inner Compass</strong></div><nav class="ic-one-nav"><a>Talent Intelligence</a><a class="is-active">People</a></nav></aside><header class="topbar">Inner Compass / My People</header><main><div id="view"></div></main></div></body>');
  await page.addScriptTag({content:script});await page.evaluate(({p,sources,org})=>{window.ICWorkspace={org:{id:org}};const records=[p,...Array.from({length:53},(_,i)=>({id:'x'+i,name:i===0?'Bob 00 Muhammad Aiman bin Abdul Rahman bin Abdullah':'Bob '+String(i).padStart(2,'0'),employee_ref:'REF'+i,career:{department:'Finance',position:'Senior Executive',grade:'J3'},assignments:[]}))];ICMyPeople.render(document.querySelector('#view'),records,sources,{org,openPortrait:()=>window.opened=true});},{p,sources,org});
  assert.equal(await page.locator('.mp-row:not(.mp-column-head)').count(),20);assert.equal(await page.locator('.mp-row:not(.mp-column-head)').first().locator('.mp-tile').count(),8);assert.equal(await page.locator('.mp-overflow').textContent(),'+3');
  // R14.10 — IDs occupy their own aligned column, even with a long name.
  const refs=await page.locator('.mp-row:not(.mp-column-head) .mp-employee-ref').evaluateAll(items=>items.map(x=>({left:x.getBoundingClientRect().left,width:x.getBoundingClientRect().width})));
  assert.equal(refs.length,20);assert.ok(refs.every(x=>Math.abs(x.left-refs[0].left)<1&&Math.abs(x.width-refs[0].width)<1));
  assert.equal(await page.getByText('Bob 00 Muhammad Aiman bin Abdul Rahman bin Abdullah',{exact:true}).getAttribute('title'),'Bob 00 Muhammad Aiman bin Abdul Rahman bin Abdullah');
  await page.locator('[data-sort="ref"]').click();assert.equal(await page.locator('.mp-row:not(.mp-column-head) .mp-employee-ref').first().textContent(),'E001');
  await page.locator('[data-sort="ref"]').click();assert.equal(await page.locator('.mp-row:not(.mp-column-head) .mp-employee-ref').first().textContent(),'REF52');
  await page.locator('[data-sort="name"]').click();
  assert.equal(await page.locator('#mp-pages button').count(),3);
  await page.locator('#mp-size').selectOption('50');assert.equal(await page.locator('.mp-row:not(.mp-column-head)').count(),50);await page.locator('#mp-pages button').last().click();assert.equal(await page.locator('.mp-row:not(.mp-column-head)').count(),4);
  await page.getByRole('button',{name:'A',exact:true}).click();assert.equal(await page.locator('.mp-row:not(.mp-column-head)').count(),1);
  await page.locator('.mp-tile').first().click();assert.equal(await page.locator('.mp-queue-item').count(),11);assert.equal(await page.locator('.mp-tabs button').count(),6);
  await page.getByRole('tab',{name:'Identity'}).click();assert.ok(await page.getByText('Reporting to',{exact:true}).isVisible());
  await page.getByRole('tab',{name:'Career'}).click();assert.ok(await page.getByText('Career timeline',{exact:true}).isVisible());
  await page.getByRole('tab',{name:'Talent Card'}).click();assert.equal(await page.evaluate(()=>window.opened),true);
  await page.getByRole('button',{name:'My People'}).click();assert.equal(await page.locator('.mp-row:not(.mp-column-head)').count(),1);
  await page.locator('[data-check]').first().check();assert.ok(await page.getByText('1 selected').isVisible());
  page.once('dialog',d=>d.accept('Review group'));await page.getByRole('button',{name:'Create group'}).click();assert.equal(await page.locator('#mp-group').inputValue(),'Review group');
  await page.locator('#mp-group').selectOption('');await page.locator('[data-letter=""]').click();
  await page.locator('#mp-pages button').last().click();await page.locator('[data-mp-person]').first().click();await page.getByRole('button',{name:'My People'}).click();assert.equal(await page.locator('#mp-pages [aria-current=page]').textContent(),'2');
  await page.locator('[data-letter="A"]').click();
  await page.locator('#mp-search').fill('nothing');assert.equal(await page.locator('.mp-row:not(.mp-column-head)').count(),0);await page.locator('#mp-search').fill('');
  const geometry=await page.evaluate(()=>{let s=document.querySelector('.shell'),r=document.querySelector('.mp-row:not(.mp-column-head)'),t=document.querySelector('.mp-actions'),main=document.querySelector('main');return {ratio:s.offsetWidth/s.offsetHeight,row:r.scrollWidth-r.clientWidth,actions:t.scrollWidth-t.clientWidth,main:main.scrollWidth-main.clientWidth,document:document.documentElement.scrollWidth-innerWidth}});
  assert.ok(geometry.row<=2&&geometry.actions<=2&&geometry.main<=2&&geometry.document<=2,JSON.stringify(geometry));if(width>=800)assert.ok(Math.abs(geometry.ratio-297/210)<.01,JSON.stringify(geometry));
  await page.screenshot({path:'/tmp/r12-'+width+'.png'});assert.deepEqual(faults,[]);console.log(width+'×'+height,JSON.stringify(geometry),'passed');await page.close();
 }
 await browser.close();
})().catch(e=>{console.error(e);process.exit(1)});
