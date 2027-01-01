const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const {model,filtered}=require('../ic-my-people.js');
const names=['Adam Roslan','Muhammad Aiman Hakim bin Abdul Rahman','Nurul Izzati binti Muhammad Zulkifli Abdul Rahman','Krishnan a/l Subramaniam Rajagopal','Tan Mei Ling','Anak Nama Sangat Panjang Dengan Banyak Perkataan Tambahan Untuk Pengujian'];
const people=names.map((name,i)=>({id:'p'+i,name,employee_ref:'TG-00'+(i+1),career:{department:'Operations',position:'Senior Manager',grade:'M2'},assignments:[]}));
const modeled=people.map(p=>model(p,{}));
assert.equal(filtered(modeled,{q:'Zulkifli Abdul Rahman'})[0].name,names[2]);
assert.equal(filtered(modeled,{q:'TG-003'})[0].name,names[2]);
assert.ok(modeled.every((p,i)=>p.name===names[i]&&!Object.hasOwn(p,'preferredName')));
console.log('Registered-name model and search passed');
if(process.argv.includes('--browser')) (async()=>{
const {chromium}=require('playwright');
const b=await chromium.launch({headless:true,...(process.env.CHROMIUM_PATH?{executablePath:process.env.CHROMIUM_PATH}:{}),args:['--no-sandbox']});
const root=path.join(__dirname,'..'),html=fs.readFileSync(path.join(root,'workspace.html'),'utf8');
const css=[...html.matchAll(/<link rel="stylesheet" href="\.\/([^"?]+)\?[^"]+">/g)].map(x=>fs.readFileSync(path.join(root,x[1]),'utf8')).join('\n')+html.match(/<style>([\s\S]*?)<\/style>/)[1];
for(const width of [1440,1186,1024,390]){
const page=await b.newPage({viewport:{width,height:900}}); const errors=[];page.on('pageerror',e=>errors.push(e.message));
await page.setContent('<style>'+css+'</style><body class="ic-one"><div class="shell"><aside class="sidebar"></aside><header class="topbar"></header><main><div id="view"></div></main></div></body>');
await page.addScriptTag({path:path.join(root,'ic-my-people.js')});
await page.evaluate(people=>{window.ICWorkspace={org:{id:'org1'}};ICMyPeople.render(document.querySelector('#view'),people,{},{org:'org1',openPortrait:()=>{}})},people);
const metrics=await page.locator('.mp-row:not(.mp-column-head)').evaluateAll(rows=>rows.map(row=>{const n=row.querySelector('.mp-person strong'),id=row.querySelector('.mp-employee-ref'),pos=row.querySelector('.mp-position'),c=getComputedStyle(n);return {name:n.textContent,title:n.title,lines:n.offsetHeight/parseFloat(c.lineHeight),idX:id.getBoundingClientRect().x,idW:id.getBoundingClientRect().width,posX:pos.getBoundingClientRect().x,overflow:row.scrollWidth-row.clientWidth}}));
assert.equal(metrics.length,names.length);
assert.ok(metrics.every(m=>m.name===m.title&&m.lines<=2.1&&m.idX===metrics[0].idX&&m.idW===72&&m.posX===metrics[0].posX&&m.overflow<=2),JSON.stringify(metrics));
assert.ok(metrics.some(m=>m.lines>1.5),JSON.stringify(metrics));
await page.locator('#mp-search').fill('Zulkifli Abdul Rahman');
assert.equal(await page.locator('.mp-person strong').textContent(),names[2]);
await page.locator('[data-mp-person]').click();
assert.equal(await page.locator('.mp-title h1').textContent(),names[2]);
assert.deepEqual(errors,[]);
console.log(width+'px: name wrapping, column alignment, search and full detail name passed');await page.close();
}
await b.close();
})().catch(e=>{console.error(e);process.exit(1)});
