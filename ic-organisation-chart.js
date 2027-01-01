/* R15.3 read-only reporting projection. Only authoritative workspace records are used. */
(function(root){
'use strict';
const esc=x=>String(x??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const norm=x=>String(x??'').trim().toLowerCase();
const text=x=>typeof x==='string'||typeof x==='number'?String(x).trim():'';
const scope=(p,org)=>p&&(!p.org_id||p.org_id===org)&&(!p.organisation_id||p.organisation_id===org);
function build(people,profiles=[],org){
 const byProfile=new Map(profiles.filter(p=>scope(p,org)).map(p=>[p.id,p]));
 const nodes=new Map();
 for(const p of people.filter(p=>scope(p,org))){
  if(!p.id||nodes.has(p.id))continue;
  const c=p.career||{},h=byProfile.get(p.id)||{},manager=c.manager||c.reporting_to||c.manager_name||h.reporting_to;
  const ref=text(p.employee_ref),name=text(p.name||p.display_name),team=text(c.department||h.team||p.team);
  const managerId=text(c.manager_id||c.reporting_to_id||c.supervisor_id||h.manager_id||h.reporting_to_id||(manager&&typeof manager==='object'?(manager.id||manager.person_id):''));
  const managerRef=text(c.manager_employee_ref||c.supervisor_ref||(manager&&typeof manager==='object'?manager.employee_ref:''));
  nodes.set(p.id,{id:p.id,name:name||'Unnamed',ref,team,position:text(c.position||h.role||p.position),grade:text(c.grade),managerId,managerRef,managerLabel:text(typeof manager==='object'?manager?.name||manager?.label:manager),reportsLabel:c.direct_reports||c.supervises||h.direct_reports||null,parent:null,reason:'',children:[]});
 }
 const values=[...nodes.values()];
 const unique=(key,val)=>{const found=values.filter(p=>norm(p[key])===norm(val));return found.length===1?found[0]:null};
 for(const x of values){
  let parent=null;
  if(x.managerId){parent=nodes.get(x.managerId)||null;x.reason=parent?'':'Unresolved manager ID'}
  else if(x.managerRef){parent=unique('ref',x.managerRef);x.reason=parent?'':'Unresolved manager reference'}
  else if(x.managerLabel){parent=unique('ref',x.managerLabel)||unique('name',x.managerLabel);x.reason=parent?'':'Recorded reporting role / name'}
  else x.reason='Manager not recorded';
  if(parent?.id===x.id){parent=null;x.reason='Self-reporting reference — review required'}
  x.parent=parent?.id||null;
 }
 // Reject every edge in a detected cycle, without altering the stored data.
 for(const x of values){
  const path=[],seen=new Map();let cur=x;
  while(cur&&cur.parent){if(seen.has(cur.id)){for(const id of path.slice(seen.get(cur.id))){const n=nodes.get(id);n.parent=null;n.reason='Circular reporting — review required'}break}seen.set(cur.id,path.length);path.push(cur.id);cur=nodes.get(cur.parent)}
 }
 for(const x of values)if(x.parent)nodes.get(x.parent).children.push(x.id);
 const cmp=(a,b)=>a.name.localeCompare(b.name,undefined,{sensitivity:'base'})||a.id.localeCompare(b.id);
 const groups=new Map();
 for(const x of values.filter(x=>!x.parent)){
  const recorded=x.reason==='Recorded reporting role / name';
  // Textual role labels are group boundaries, not person records or inferred appointments.
  const key=JSON.stringify([recorded?'role':'unresolved',norm(x.team),recorded?norm(x.managerLabel):x.reason]);
  if(!groups.has(key))groups.set(key,{key,kind:recorded?'role':'unresolved',team:x.team||'Department not recorded',label:recorded?x.managerLabel:x.reason,roots:[]});
  groups.get(key).roots.push(x.id);
 }
 for(const x of values)x.children.sort((a,b)=>cmp(nodes.get(a),nodes.get(b)));
 const ordered=[...groups.values()].sort((a,b)=>a.kind.localeCompare(b.kind)||a.team.localeCompare(b.team)||a.label.localeCompare(b.label));for(const g of ordered)g.roots.sort((a,b)=>cmp(nodes.get(a),nodes.get(b)));
 return {nodes,groups:ordered,count:values.length,resolved:values.filter(x=>x.parent).length,recordedRoles:ordered.filter(g=>g.kind==='role').length,unresolved:ordered.filter(g=>g.kind==='unresolved').reduce((s,g)=>s+g.roots.length,0)};
}
const personHTML=(x,attr)=>'<button type="button" class="ic-org-person" '+attr+'="'+esc(x.id)+'"><strong>'+esc(x.name)+'</strong><span>'+esc([x.ref,x.position,x.grade].filter(Boolean).join(' · ')||'Position not recorded')+'</span></button>';
function immediate(graph,id){
 const x=graph.nodes.get(id);if(!x)return '<p>Reporting information unavailable.</p>';
 const parent=x.parent?graph.nodes.get(x.parent):null;
 const group=graph.groups.find(g=>g.roots.includes(id)&&g.kind==='role');
 const peers=(parent?parent.children:group?.roots||[]).filter(k=>k!==id).map(k=>graph.nodes.get(k));
 const manager=parent?personHTML(parent,'data-mp-jump'):'<div class="ic-org-role"><strong>'+esc(x.managerLabel||'Manager not recorded')+'</strong><small>'+esc(x.reason==='Recorded reporting role / name'?'Recorded label · person not identified':x.reason)+'</small></div>';
 const branch=k=>{const n=graph.nodes.get(k);return '<li>'+personHTML(n,'data-mp-jump')+(n.children.length?'<details class="ic-org-branch"><summary>'+n.children.length+' direct report'+(n.children.length===1?'':'s')+'</summary><ul>'+n.children.map(branch).join('')+'</ul></details>':'')+'</li>'};
 const reports=x.children.length?'<ul class="ic-org-subordinates" aria-label="Subordinate reporting hierarchy">'+x.children.map(branch).join('')+'</ul>':'';
 const countBelow=n=>n.children.reduce((sum,k)=>sum+1+countBelow(graph.nodes.get(k)),0);
 const total=countBelow(x);
 const reportsLabel=Array.isArray(x.reportsLabel)?x.reportsLabel.filter(v=>typeof v==='string').join(', '):text(x.reportsLabel);
 return '<div class="ic-org-context"><div class="ic-org-context-level"><small>Reporting to</small>'+manager+'</div><div class="ic-org-stem" aria-hidden="true"></div><div class="ic-org-current"><strong>'+esc(x.name)+'</strong><span>'+esc([x.ref,x.position].filter(Boolean).join(' · '))+'</span></div><div class="ic-org-stem" aria-hidden="true"></div><div class="ic-org-context-level"><small>Direct reports'+(reports?' ('+x.children.length+') · '+total+' in reporting tree':'')+'</small>'+(reports||'<div class="ic-org-note">'+esc(reportsLabel||'Not recorded')+(reportsLabel&&norm(reportsLabel)!=='no direct reports'?' · Individual links not recorded':'')+'</div>')+'</div>'+(peers.length?'<details><summary>'+esc(parent?'Peers':'Others reporting to the same recorded role')+' ('+peers.length+')</summary><div class="ic-org-related">'+(peers.map(p=>personHTML(p,'data-mp-jump')).join('')||'<p>No linked records.</p>')+'</div></details>':'')+'<a href="#reports/organisation-chart">View full organisation chart →</a></div>';
}
function render(host,graph,{onOpen}={}){
 host.innerHTML='<div class="ic-org-workspace"><div class="pagehead ic-org-header"><div><h1>Organisation chart</h1><p>Recorded reporting relationships</p></div><a href="#reports/organisation">Talent Intelligence</a><a href="#candidates">My People</a></div><div class="ic-org-controls"><input type="search" id="ic-org-search" aria-label="Search the organisation chart" placeholder="Search name, ID, position or reporting role"><select id="ic-org-team" aria-label="Department"><option value="">All departments</option>'+[...new Set([...graph.nodes.values()].map(x=>x.team).filter(Boolean))].sort().map(x=>'<option value="'+esc(x)+'">'+esc(x)+'</option>').join('')+'</select><button type="button" id="ic-org-expand">Expand all</button><button type="button" id="ic-org-collapse">Collapse all</button></div><div class="ic-org-summary" aria-live="polite"></div><div class="ic-org-canvas"></div></div>';
 const q=s=>host.querySelector(s),canvas=q('.ic-org-canvas'),search=q('#ic-org-search'),team=q('#ic-org-team');
 let expanded=true;
 function draw(){
  const term=norm(search.value),dept=team.value,match=x=>(!dept||x.team===dept)&&(!term||norm([x.name,x.ref,x.position,x.team,x.managerLabel].join(' ')).includes(term));
  const included=new Set(),matched=new Set([...graph.nodes.values()].filter(match).map(x=>x.id));
  for(const id of matched){let x=graph.nodes.get(id);while(x&&!included.has(x.id)){included.add(x.id);x=graph.nodes.get(x.parent)}}
  function branch(id){const x=graph.nodes.get(id);if(!x||!included.has(id))return '';const children=x.children.filter(k=>included.has(k));return '<li>'+personHTML(x,'data-org-person')+(children.length?'<details '+(expanded?'open':'')+'><summary>'+children.length+' direct reports</summary><ul>'+children.map(branch).join('')+'</ul></details>':'')+'</li>'}
  const groups=graph.groups.filter(g=>g.roots.some(id=>included.has(id))),groupHTML=g=>'<section class="ic-org-group"><details '+(expanded?'open':'')+'><summary class="ic-org-group-label"><strong>'+esc(g.label)+'</strong><small>'+esc(g.team)+' · '+(g.kind==='role'?'Recorded role / name, incumbent not identified':'Unresolved reporting')+'</small></summary><ul class="ic-org-tree">'+g.roots.map(branch).join('')+'</ul></details></section>';
  q('.ic-org-summary').textContent=matched.size+' of '+graph.count+' people · '+graph.resolved+' person-to-person links · '+graph.recordedRoles+' recorded reporting groups · '+graph.unresolved+' unresolved records';
  canvas.innerHTML=(groups.length?'<div class="ic-org-grid">'+groups.filter(g=>g.kind==='role').map(groupHTML).join('')+'</div>'+(groups.some(g=>g.kind==='unresolved')?'<h2 class="ic-org-unresolved-title">Unresolved reporting</h2><div class="ic-org-grid">'+groups.filter(g=>g.kind==='unresolved').map(groupHTML).join('')+'</div>':''):'<p>No matching people.</p>');
 }
 search.addEventListener('input',draw);team.addEventListener('change',draw);q('#ic-org-expand').onclick=()=>{expanded=true;draw()};q('#ic-org-collapse').onclick=()=>{expanded=false;draw()};canvas.addEventListener('click',ev=>{const b=ev.target.closest('[data-org-person]');if(b&&graph.nodes.has(b.dataset.orgPerson))onOpen?.(b.dataset.orgPerson)});draw();
}
// Native VORSE preference counts only; missing / inconsistent results are not imputed.
const dimensions=[['V','Vitality'],['O','Ownership'],['R','Reason'],['S','Sensitivity'],['E','Exploration']];
function personality(person){
 const assignments=(Array.isArray(person?.assignments)?person.assignments:[]).filter(a=>norm(a.product)==='vorse'&&a.status==='completed'&&a.scores&&dimensions.every(([k])=>Number.isInteger(a.scores.wins?.[k])&&a.scores.wins[k]>=0&&a.scores.wins[k]<=12));
 const a=assignments.sort((a,b)=>String(b.completed_at||b.updated_at||'').localeCompare(String(a.completed_at||a.updated_at||'')))[0];
 if(!a)return '<p class="ic-org-note">No completed VORSE preference profile with all five recorded scores.</p>';
 const scores=dimensions.map(([k])=>a.scores.wins[k]);
 const pt=(i,v)=>{const angle=(i*72-90)*Math.PI/180;return [(120+v*7*Math.cos(angle)).toFixed(2),(108+v*7*Math.sin(angle)).toFixed(2)]};
 const polygon=v=>dimensions.map((_,i)=>pt(i,Array.isArray(v)?v[i]:v).join(',')).join(' ');
 const svg='<svg role="img" aria-label="'+esc(dimensions.map(([,label],i)=>label+' '+scores[i]+' of 12').join(', '))+'" viewBox="0 0 240 226" class="ic-personality-radar">'+[3,6,9,12].map(v=>'<polygon points="'+polygon(v)+'" fill="none" stroke="#cdd8d1" stroke-width="1"/>').join('')+dimensions.map((_,i)=>'<line x1="120" y1="108" x2="'+pt(i,12)[0]+'" y2="'+pt(i,12)[1]+'" stroke="#cdd8d1"/>').join('')+'<polygon points="'+polygon(scores)+'" fill="#23615d" fill-opacity=".18" stroke="#23615d" stroke-width="2.5"/>'+dimensions.map(([k],i)=>'<circle cx="'+pt(i,scores[i])[0]+'" cy="'+pt(i,scores[i])[1]+'" r="3.5" fill="#23615d"/><text x="'+pt(i,14)[0]+'" y="'+(Number(pt(i,14)[1])+4)+'" text-anchor="middle" font-size="13" font-weight="700" fill="#123d42">'+k+'</text>').join('')+'</svg>';
 return '<div class="ic-personality"><div>'+svg+'<small>Native preference counts · 0–12 on each axis</small></div><div class="ic-personality-key">'+dimensions.map(([,label],i)=>'<div><span>'+label+'</span><strong>'+scores[i]+' / 12</strong></div>').join('')+'<p>Illustrates recorded preferences, not competency, performance or suitability.</p></div></div>';
}
const api={build,immediate,render,personality};root.ICOrgChart=api;if(typeof module!=='undefined')module.exports=api;
})(typeof window!=='undefined'?window:globalThis);
