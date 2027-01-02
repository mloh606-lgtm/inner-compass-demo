/* R14.2: compact operational register over existing authorised records. */
(function(root){
'use strict';
const labels={all:'All open work',overdue:'Overdue',today:'Today',upcoming:'Upcoming',awaiting_review:'Awaiting review',unscheduled:'No due date'};
const rank={overdue:0,today:1,awaiting_review:2,upcoming:3,unscheduled:4};
const sourceLabels={legacy:'Existing assignments',bank:'Assessment Bank',management:'Relationship evidence',passport:'IDEAS Passport',distinctions:'Distinctions',campaigns:'Campaigns',campaignFollowups:'Campaign follow-ups',professional:'Professional appointments',appointments:'Calendar appointments'};
const esc=v=>String(v??'—').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const lower=v=>String(v??'').toLocaleLowerCase();
const count=(rows)=>Object.fromEntries(Object.keys(labels).map(k=>[k,k==='all'?rows.length:rows.filter(r=>r.bucket===k).length]));
function filter(rows,f={}){
 const q=lower(f.q).trim();
 return rows.filter(r=>(!Array.isArray(f.personIds)||f.personIds.includes(r.personId)||(f.groupId&&r.groupId===f.groupId))&&(!f.bucket||f.bucket==='all'||f.bucket===r.bucket)&&(!f.category||f.category===r.category)&&(!f.department||f.department===r.department)&&(!f.owner||(f.owner==='__unassigned__'?!r.owner:f.owner===r.owner))&&(!q||lower([r.title,r.person,r.department,r.owner].join(' ')).includes(q)));
}
function ordered(rows,sort='priority',descending=false){const value=r=>sort==='priority'?rank[r.bucket]:sort==='due'?(r.due||null):sort==='person'?r.person:sort==='owner'?r.owner:r[sort];return rows.slice().sort((a,b)=>{
 const x=value(a),y=value(b);if(x==null)return y==null?0:1;if(y==null)return -1;const k=typeof x==='number'&&typeof y==='number'?x-y:String(x).localeCompare(String(y),undefined,{numeric:true,sensitivity:'base'});
 return k*(descending?-1:1)||String(a.due||'9999').localeCompare(String(b.due||'9999'))||a.title.localeCompare(b.title)||String(a.id).localeCompare(String(b.id))
})}
const states=new Map();
const uniques=xs=>[...new Set(xs.filter(Boolean))].sort((a,b)=>a.localeCompare(b));
function render(host,model,{onOpen,onRefresh,groups,people=[]}={}){
 const org=model.org,rows=root.ICActivityModel.work(model),st=states.get(org)||{q:'',bucket:'all',category:'',department:'',owner:'',page:1,size:20,sort:'priority',desc:false};
 states.set(org,st);const gs=Array.isArray(groups?.groups)?groups.groups:[];const groupBy=id=>gs.find(g=>g.id===id);const syncGroup=()=>{if(st.groupId)st.personIds=groupBy(st.groupId)?root.ICGroups.memberIds(groups,st.groupId):[]};syncGroup();if(st.category&&!rows.some(r=>r.category===st.category))st.category='';if(st.department&&!rows.some(r=>r.department===st.department))st.department='';if(st.owner&&st.owner!=='__unassigned__'&&!rows.some(r=>r.owner===st.owner))st.owner='';const cat=root.ICActivityModel.categories;
 const options=(values,value,format=x=>x)=>values.map(v=>'<option value="'+esc(v)+'"'+(v===value?' selected':'')+'>'+esc(format(v))+'</option>').join('');
 const select=(id,label,values,current,format=x=>x)=>'<label><span>'+esc(label)+'</span><select id="'+id+'" aria-label="'+esc(label)+'">'+options(values,current,format)+'</select></label>';
 host.innerHTML='<div class="ac-desk"><header class="pagehead ac-head"><div class="ac-title"><h1>Action Centre</h1><button type="button" data-ac-reload>Refresh</button></div><nav class="ic-one-tabs ac-nav" aria-label="People navigation"><a href="#candidates">My People</a><a href="#candidates/groups">Groups</a><a href="#candidates/actions" class="is-active" aria-current="page">Action Centre</a><a href="#candidates/history">Activity History</a></nav><div class="ac-metrics" aria-label="Work status"></div><div class="ac-filters"><label class="ac-search"><span>Search</span><input type="search" id="ac-search" placeholder="Person, action or owner" value="'+esc(st.q)+'"></label>'+select('ac-category','Category',['',...uniques(rows.map(r=>r.category))],st.category,x=>cat[x]||'All categories')+select('ac-dept','Department',['',...uniques(rows.map(r=>r.department))],st.department,x=>x||'All departments')+select('ac-group','Group',['',...gs.map(g=>g.id)],st.groupId||'',x=>groupBy(x)?.name||'All groups')+select('ac-owner','Owner',['','__unassigned__',...uniques(rows.map(r=>r.owner))],st.owner,x=>x==='__unassigned__'?'Unassigned':x||'All owners')+'<button type="button" data-ac-group-action '+(groups?'':'disabled')+'>Assign group action</button><button type="button" data-ac-clear>Clear filters</button></div><div class="ac-tools"><span role="status" class="ac-count"></span><div class="ac-pages"></div>'+select('ac-size','Rows',['10','20','50'],String(st.size))+'<details class="ac-coverage"><summary>Source coverage</summary><ul>'+Object.entries(model.coverage).map(([k,v])=>'<li>'+esc(sourceLabels[k]||k)+': '+esc(v.replaceAll('_',' '))+'</li>').join('')+'</ul></details></div><p class="ac-limits" role="status"></p></header><div class="ac-scroll"><table class="ac-table"><thead></thead><tbody></tbody></table></div></div>';
 const panel=host.querySelector('.ac-desk'),q=s=>panel.querySelector(s),live=()=>panel.isConnected&&root.ICWorkspace?.org?.id===org&&root.ICWorkspace.has('hr_admin')&&location.hash==='#candidates/actions';
 const bad=Object.entries(model.coverage).filter(([k,v])=>v==='partial'||v==='unavailable');
 q('.ac-limits').textContent=bad.length?'Partial coverage: '+bad.map(([k])=>sourceLabels[k]||k).join(', ')+'. Totals reflect available records only.':'Totals reflect integrated sources only.';
 const columns=[['due','Due'],['person','Person / group'],['title','Action'],['category','Category'],['owner','Owner'],['priority','Status']];
 function draw(){
  const cohort=filter(rows,{...st,bucket:'all'}),totals=count(cohort);
  q('.ac-metrics').innerHTML=Object.entries(labels).map(([k,label])=>'<button type="button" class="ac-metric ac-'+k+'" data-ac-bucket="'+k+'" aria-pressed="'+(st.bucket===k)+'"><span>'+label+'</span><strong>'+totals[k]+'</strong></button>').join('');
  const found=ordered(filter(rows,st),st.sort,st.desc),pages=Math.max(1,Math.ceil(found.length/st.size));st.page=Math.max(1,Math.min(st.page,pages));const start=(st.page-1)*st.size,end=Math.min(start+st.size,found.length),visible=found.slice(start,end);
  q('.ac-count').textContent=(st.groupId?(groupBy(st.groupId)?.name||'Group unavailable')+' · ':Array.isArray(st.personIds)?'My People selection · ':'')+(found.length?found.length+' actions · '+(start+1)+'–'+end:'0 matching actions');
  q('.ac-pages').innerHTML='<button type="button" aria-label="Previous page" data-ac-page="'+(st.page-1)+'" '+(st.page===1?'disabled':'')+'>‹</button><span>'+st.page+' / '+pages+'</span><button type="button" aria-label="Next page" data-ac-page="'+(st.page+1)+'" '+(st.page===pages?'disabled':'')+'>›</button>';
  q('thead').innerHTML='<tr>'+columns.map(([k,l])=>'<th scope="col" aria-sort="'+(st.sort===k?(st.desc?'descending':'ascending'):'none')+'"><button type="button" data-ac-sort="'+k+'">'+l+(st.sort===k?(st.desc?' ↓':' ↑'):' ↕')+'</button></th>').join('')+'<th scope="col">Open</th></tr>';
  q('tbody').innerHTML=visible.length?visible.map(r=>'<tr><td class="ac-date">'+esc(r.due||'—')+'</td><td><strong>'+esc(r.person||'Campaign')+'</strong>'+(r.department?'<small>'+esc(r.department)+'</small>':'')+'</td><td><button type="button" class="ac-action" data-ac-open="'+esc(r.id)+'">'+esc(r.title)+'</button></td><td>'+esc(cat[r.category]||r.category)+'</td><td>'+esc(r.owner||'Unassigned')+'</td><td><span class="ac-status ac-'+r.bucket+'">'+esc(r.bucket==='overdue'?r.overdueDays+'d overdue':labels[r.bucket])+'</span></td><td><button type="button" class="ac-open" data-ac-open="'+esc(r.id)+'" aria-label="'+esc('Open '+r.title)+'">Open →</button></td></tr>').join(''):'<tr><td colspan="7" class="ac-empty">'+(bad.length?'No matching actions in available records.':'No matching actions.')+'</td></tr>';
 }
 const reset=()=>{st.page=1;draw()};q('#ac-group').onchange=ev=>{st.groupId=ev.target.value;st.personIds=null;syncGroup();reset()};
 q('#ac-search').oninput=ev=>{st.q=ev.target.value;reset()};for(const [id,k] of [['ac-category','category'],['ac-dept','department'],['ac-owner','owner'],['ac-size','size']])q('#'+id).onchange=ev=>{st[k]=k==='size'?Number(ev.target.value):ev.target.value;reset()};
 panel.addEventListener('click',ev=>{const b=ev.target.closest('button');if(!b||b.disabled||!live())return;const d=b.dataset;
 if('acBucket'in d){st.bucket=d.acBucket;if(st.bucket==='overdue'){st.sort='due';st.desc=false}reset()}else if('acPage'in d){st.page=Number(d.acPage);draw()}else if('acSort'in d){st.desc=st.sort===d.acSort?!st.desc:false;st.sort=d.acSort;reset()}else if('acClear'in d){Object.assign(st,{q:'',bucket:'all',category:'',department:'',owner:'',personIds:null,groupId:'',page:1});q('#ac-search').value='';for(const id of ['ac-category','ac-dept','ac-owner','ac-group'])q('#'+id).value='';draw()}else if('acGroupAction'in d){const g=groupBy(st.groupId);if(!g||g.closed_at){q('.ac-limits').textContent='Select an active group first.';q('#ac-group').focus();return}if(!root.ICGroups.memberIds(groups,g.id).length){q('.ac-limits').textContent='This group has no current members.';return}root.ICGroups.assignDialog(panel,groups,g,people,live,()=>onRefresh?.())}else if('acReload'in d){onRefresh?.()}else if('acOpen'in d){const r=rows.find(x=>x.id===d.acOpen);if(r)onOpen?.(r)}
 });
 draw();
}
let sourceBack=null;
function markSource(org,hash,returnTo='#candidates/actions'){sourceBack={org,hash,returnTo:['#calendar','#candidates/history'].includes(returnTo)?returnTo:'#candidates/actions'}}
function returnFromSource(org,hash){return sourceBack?.org===org&&sourceBack.hash===hash}
function sourceReturnRoute(org,hash){return returnFromSource(org,hash)?sourceBack.returnTo:null}
function setFilter(org,patch){states.set(org,{q:'',bucket:'all',category:'',department:'',owner:'',page:1,size:20,sort:'priority',desc:false,...patch})}
const api={setFilter,render,filter,count,ordered,labels,markSource,returnFromSource,sourceReturnRoute};root.ICActivityDesk=api;if(typeof module!=='undefined')module.exports=api;
})(typeof window!=='undefined'?window:globalThis);
