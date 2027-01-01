const fs=require('fs'),vm=require('vm'),assert=require('assert/strict'),pathUtil=require('node:path');const root=pathUtil.resolve(__dirname,'..');
class Element{
 constructor(tag='div',attrs={}){this.tag=tag;this.attrs=attrs;this.dataset={};for(const [k,v] of Object.entries(attrs))if(k.startsWith('data-'))this.dataset[k.slice(5).replace(/-([a-z])/g,(_,x)=>x.toUpperCase())]=v;this.children=[];this.style={};this.isConnected=true;this.textContent=''}
 set innerHTML(v){this.html=v;this.children=[];const stack=[this];for(const match of v.matchAll(/<(\/?)(\w+)([^>]*?)>/g)){const [,close,tag,raw]=match;if(close){if(stack.length>1)stack.pop();continue}const attrs={};for(const a of raw.matchAll(/([\w-]+)="([^"]*)"/g))attrs[a[1]]=a[2];const node=new Element(tag,attrs);stack.at(-1).children.push(node);if(!['input','br','hr','img','meta','link'].includes(tag))stack.push(node)}}
 get innerHTML(){return this.html||''}
 matches(s){if(s.startsWith('#'))return this.attrs.id===s.slice(1);if(s.startsWith('.'))return (this.attrs.class||'').split(' ').includes(s.slice(1));if(s.startsWith('['))return s.slice(1,-1) in this.attrs;return this.tag===s}
 querySelectorAll(s){return this.children.flatMap(x=>[...(x.matches(s)?[x]:[]),...x.querySelectorAll(s)])}
 querySelector(s){return this.querySelectorAll(s)[0]||null}
 setAttribute(k,v){this.attrs[k]=v}
 remove(){this.isConnected=false}
 before(){}
}
const host=new Element(),window={};global.window=window;global.document={createElement:t=>new Element(t)};vm.runInThisContext(fs.readFileSync(pathUtil.join(root,'ic-discovery.js'),'utf8'));global.ICDiscovery=window.ICDiscovery;
const org='o',path='p',person='u',asOf='2027-01-02T00:00:00Z';const requirementTypes=['identity','career','assessment','observation','management_review','contribution'];const reqs=requirementTypes.map((evidence_type,i)=>({id:'r'+i,org_id:org,pathway_id:path,version:1,gate:i===5?4:i+1,evidence_type,mandatory:true}));
global.ICWorkspace={org:{id:org},esc:x=>String(x??''),passport:async action=>action==='read'?{asOf,people:[{id:person,name:'Test'}],pathways:[{id:path,org_id:org,version:1,status:'approved'}],assignments:[{person_id:person,pathway_id:path,org_id:org,version:1}],requirements:reqs,evidence:[],actions:[]}:[]};
vm.runInThisContext(fs.readFileSync(pathUtil.join(root,'ic-passport.js'),'utf8'));
(async()=>{window.ICMyPeople={takeFocus:()=>({id:person})};await window.ICPassport.render(host,'hr',false);const body=host.querySelector('#ps-body');const stages=body.querySelectorAll('[data-ps-gate]');assert.equal(stages.length,5);for(let i=0;i<5;i++){stages[i].onclick();assert.equal(stages.filter(b=>b.attrs['aria-pressed']==='true').length,1);assert.equal(stages[i].attrs['aria-pressed'],'true');assert(body.querySelector('#ps-stagepanel').innerHTML.includes('<h2>'+ICDiscovery.names[i]+'</h2>'));}assert.deepEqual(ICDiscovery.names,['Identify','Develop','Explore','Apply','Story']);console.log('All five stage clicks move the selection and refresh the matching panel.');})().catch(e=>{console.error(e);process.exitCode=1});
