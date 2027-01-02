/* R14.3: universal calendar for authorised activity projections. Dates are local civil dates. */
(function(root){
'use strict';
const modes=['day','week','month','agenda'], labels={day:'Day',week:'Week',month:'Month',agenda:'Agenda'};
const days=['Mon','Tue','Wed','Thu','Fri','Sat','Sun'];
const sourceNames={legacy:'Existing assignments',bank:'Assessment Bank',management:'Relationship evidence',passport:'IDEAS Passport',distinctions:'Distinctions',campaigns:'Campaigns',campaignFollowups:'Campaign follow-ups',professional:'Professional appointments',appointments:'Calendar appointments'};
const esc=v=>String(v??'—').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const civil=d=>new Date(d+'T00:00:00Z'),iso=d=>d.toISOString().slice(0,10);
function addDays(d,n){const t=civil(d);t.setUTCDate(t.getUTCDate()+n);return iso(t)}
function addMonths(d,n){const t=civil(d),day=t.getUTCDate();t.setUTCDate(1);t.setUTCMonth(t.getUTCMonth()+n);const last=new Date(Date.UTC(t.getUTCFullYear(),t.getUTCMonth()+1,0)).getUTCDate();t.setUTCDate(Math.min(day,last));return iso(t)}
function monday(d){return addDays(d,-((civil(d).getUTCDay()+6)%7))}
function range(mode,d){
 if(mode==='day')return {from:d,to:d};
 if(mode==='week'){const from=monday(d);return {from,to:addDays(from,6)}}
 if(mode==='agenda')return {from:d,to:addDays(d,29)};
 const first=d.slice(0,7)+'-01',last=addDays(addMonths(first,1),-1);
 return {from:monday(first),to:addDays(monday(last),6),month:d.slice(0,7)};
}
function navigate(mode,d,n){return mode==='month'?addMonths(d,n):addDays(d,n*(mode==='week'?7:mode==='agenda'?30:1))}
function dayList(from,to){const a=[];for(let d=from;d<=to;d=addDays(d,1)){if(a.length>=42)throw Error('Calendar range too large');a.push(d)}return a}
function filter(events,f={}){
 return events.filter(a=>(!f.category||a.category===f.category)&&(!f.department||a.department===f.department)&&(!f.person||a.personId===f.person)&&(!f.owner||(f.owner==='__unassigned__'?!a.owner:a.owner===f.owner))&&(!f.campaign||a.campaignId===f.campaign)&&(!f.kind||a.kind===f.kind)&&(!f.openOnly||a.status==='open'||a.status==='awaiting_review'));
}
function eventDays(a,from,to){const start=a.kind==='period'?a.start:a.kind==='appointment'?a.localStart:a.due,end=a.kind==='period'?a.end:a.kind==='appointment'?(a.localEnd||a.localStart):a.due;return {start:start<from?from:start,end:end>to?to:end}}
function periodLanes(events,from,to){
 const sorted=events.filter(a=>a.kind==='period').map(a=>({...a,...eventDays(a,from,to)})).filter(a=>a.start&&a.end&&a.start<=a.end).sort((a,b)=>a.start.localeCompare(b.start)||b.end.localeCompare(a.end)||a.id.localeCompare(b.id));
 const lanes=[];for(const a of sorted){let lane=lanes.findIndex(items=>items.at(-1).end<a.start);if(lane<0){lane=lanes.length;lanes.push([])}lanes[lane].push(a)}return lanes;
}
function dateText(d,opts={day:'numeric',month:'short'}){return new Intl.DateTimeFormat('en-GB',{...opts,timeZone:'UTC'}).format(civil(d))}
function sortEvents(a,b){return (a.due||a.start||a.localStart||'9999').localeCompare(b.due||b.start||b.localStart||'9999')||String(a.startTime||'').localeCompare(String(b.startTime||''))||a.title.localeCompare(b.title)}
const eventType={period:'Campaign period',deadline:'Deadline',appointment:'Appointment'};
const states=new Map(),unique=xs=>[...new Set(xs.filter(Boolean))].sort((a,b)=>a.localeCompare(b));
let incomingCampaign=null;
function focusCampaign(org,campaignId){incomingCampaign={org,campaignId}}
function render(host,model,{onOpen,onRefresh,onSave,people=[],campaigns=[],origin=null,originMissing=false}={}){
 const org=model.org,cat=root.ICActivityModel.categories,st=states.get(org)||{mode:'week',anchor:model.today,category:'',department:'',person:'',owner:'',campaign:'',kind:'',openOnly:true,selected:''};
 states.set(org,st);const request=incomingCampaign;incomingCampaign=null;const writable=!!onSave&&['available','partial'].includes(model.coverage.appointments)&&model.zone==='Asia/Kuala_Lumpur';
 const activities=model.activities,personOptions=new Map(activities.filter(a=>a.personId).map(a=>[a.personId,a.person||a.personId])),campaignOptions=new Map(activities.filter(a=>a.campaignId).map(a=>[a.campaignId,a.source==='campaign_period'?a.title:a.source==='campaign_review'?a.title.replace(/^Review: /,''):a.campaignId]));
 // The period or review title always wins over a member's follow-up label.
 for(const a of activities)if(a.campaignId&&a.source==='campaign_period')campaignOptions.set(a.campaignId,a.title);
 for(const a of activities)if(a.campaignId&&a.source==='campaign_review'&&campaignOptions.get(a.campaignId)===a.campaignId)campaignOptions.set(a.campaignId,a.title.replace(/^Review: /,''));
 const select=(id,label,values,current,fmt=x=>x)=>'<label><span>'+esc(label)+'</span><select id="'+id+'" aria-label="'+esc(label)+'">'+values.map(v=>'<option value="'+esc(v)+'"'+(v===current?' selected':'')+'>'+esc(fmt(v))+'</option>').join('')+'</select></label>';
 const filters=[['category','Category',['',...unique(activities.map(a=>a.category))],x=>cat[x]||'All categories'],['department','Department',['',...unique(activities.map(a=>a.department))],x=>x||'All departments'],['person','Person',['',...personOptions.keys()],x=>personOptions.get(x)||'Everyone'],['owner','Owner',['','__unassigned__',...unique(activities.map(a=>a.owner))],x=>x==='__unassigned__'?'Unassigned':x||'All owners'],['campaign','Campaign',['',...campaignOptions.keys()],x=>campaignOptions.get(x)||'All campaigns'],['kind','Entry type',['','period','deadline','appointment'],x=>eventType[x]||'All entry types']];
 for(const [k,,vals] of filters)if(!vals.includes(st[k]))st[k]='';
 host.innerHTML='<div class="uc-calendar"><header class="pagehead uc-head"><div class="uc-title"><h1>Calendar</h1><div class="uc-title-actions"><button type="button" data-uc-new '+(writable?'':'disabled title="Scheduling service not available"')+' class="uc-primary">+ Appointment</button><button type="button" data-uc-refresh>Refresh</button></div></div><div class="uc-tools"><div class="uc-modes" aria-label="Calendar view">'+modes.map(m=>'<button type="button" data-uc-mode="'+m+'" aria-pressed="'+(m===st.mode)+'">'+labels[m]+'</button>').join('')+'</div><h2 class="uc-range"></h2><div class="uc-nav"><button type="button" data-uc-step="-1" aria-label="Previous interval">‹</button><button type="button" data-uc-today>Today</button><button type="button" data-uc-step="1" aria-label="Next interval">›</button><input type="date" id="uc-date" aria-label="Go to date" value="'+esc(st.anchor)+'"></div></div><div class="uc-filters">'+filters.map(([k,l,values,fmt])=>select('uc-'+k,l,values,st[k],fmt)).join('')+'<label class="uc-completed"><input type="checkbox" id="uc-open" '+(st.openOnly?'checked':'')+'> Open only</label><button type="button" data-uc-clear>Clear</button></div><div class="uc-summary"><span class="uc-totals" role="status"></span><span class="uc-zone">'+esc(model.zone)+'</span><details><summary>Source coverage</summary><ul>'+Object.entries(model.coverage).map(([k,v])=>'<li>'+esc(sourceNames[k]||k)+': '+esc(v.replaceAll('_',' '))+'</li>').join('')+'</ul></details></div><p class="uc-notice" role="status"></p></header><div class="uc-layout"><div class="uc-body"></div><aside class="uc-detail" hidden></aside></div></div>';
 const panel=host.querySelector('.uc-calendar'),q=s=>panel.querySelector(s),live=()=>panel.isConnected&&root.ICWorkspace?.org?.id===org&&root.ICWorkspace.has('hr_admin')&&location.hash==='#calendar';
 const missing=Object.entries(model.coverage).filter(([,v])=>v==='partial'||v==='unavailable');
 q('.uc-notice').textContent=(missing.length?'Partial data: '+missing.map(([k])=>sourceNames[k]||k).join(', ')+'. ':'')+(!writable?'Timed appointment scheduling is not connected yet.':'');
 let currentEvents=[];
 const schedule=(event=null,campaignId='',source=null)=>{if(writable)root.ICCalendarScheduling.editor(panel,{event,anchor:st.anchor,people,campaigns,categories:cat,campaignId,origin:source,onSave,onDone:onRefresh,live})};
 const change=(event,action)=>{if(writable)root.ICCalendarScheduling.changeStatus(panel,{event,action,onSave,onDone:onRefresh,live})};

 const eventButton=(a,extra='')=>'<button type="button" class="uc-event uc-'+esc(a.category)+' uc-'+esc(a.kind)+'" data-uc-event="'+esc(a.id)+'" '+extra+' title="'+esc(eventType[a.kind]+': '+a.title)+'"><span>'+esc(a.kind==='appointment'?(a.startTime||'Time not recorded'):a.kind==='period'?'Period':'Due')+'</span> '+esc(a.title)+'</button>';
 const row=(a)=>'<tr><td>'+esc(a.kind==='period'?a.start+' – '+a.end:a.kind==='appointment'?(a.localStart+' '+(a.startTime||'')):a.due)+'</td><td>'+esc(eventType[a.kind])+'</td><td>'+eventButton(a)+'</td><td>'+esc(a.person||'Campaign')+'</td><td>'+esc(a.owner||'Unassigned')+'</td></tr>';
 function agendaTable(events){return '<div class="uc-agenda"><table><thead><tr><th>Date / time</th><th>Type</th><th>Activity</th><th>Person / group</th><th>Owner</th></tr></thead><tbody>'+(events.length?events.slice().sort(sortEvents).map(row).join(''):'<tr><td colspan="5" class="uc-empty">No matching entries in available records.</td></tr>')+'</tbody></table></div>'}
 function weekGrid(ds,events,month){
  const from=ds[0],to=ds.at(-1),lanes=periodLanes(events,from,to);
  const periodHtml=lanes.map(lane=>'<div class="uc-period-lane">'+lane.map(a=>{const col=ds.indexOf(a.start)+1,span=ds.indexOf(a.end)-col+2;return eventButton(a,'style="grid-column:'+col+' / span '+span+'"')}).join('')+'</div>').join('');
  return '<div class="uc-week">'+(periodHtml?'<div class="uc-periods">'+periodHtml+'</div>':'')+'<div class="uc-week-grid">'+ds.map((d,i)=>{
   const daily=events.filter(a=>a.kind!=='period'&&eventDays(a,from,to).start<=d&&eventDays(a,from,to).end>=d&&((a.kind==='deadline'&&a.due===d)||a.kind==='appointment'));
   const cap=month?3:8,visible=daily.slice(0,cap);
   return '<div class="uc-day'+(month&&!d.startsWith(month)?' uc-outside':'')+(d===model.today?' uc-current':'')+'"><button type="button" class="uc-day-number" data-uc-day="'+d+'" aria-label="'+esc(dateText(d,{weekday:'long',day:'numeric',month:'long',year:'numeric'}))+'">'+Number(d.slice(-2))+'</button>'+visible.map(a=>eventButton(a)).join('')+(daily.length>cap?'<button type="button" class="uc-more" data-uc-day="'+d+'">+'+(daily.length-cap)+' more</button>':'')+'</div>'
  }).join('')+'</div></div>';
 }
 function detail(){
  const box=q('.uc-detail'),a=currentEvents.find(x=>x.id===st.selected);box.hidden=!a;panel.classList.toggle('uc-folded',!!a);
  if(!a){box.innerHTML='';return}
  box.innerHTML='<div class="uc-detail-head"><h2>'+esc(a.title)+'</h2><button type="button" data-uc-close>Close</button></div><span class="uc-detail-type">'+esc(eventType[a.kind])+'</span><dl><dt>When</dt><dd>'+esc(a.kind==='period'?a.start+' – '+a.end:a.kind==='appointment'?a.localStart+' '+(a.startTime||'')+' – '+(a.endTime||''):a.due)+'</dd><dt>Person</dt><dd>'+esc(a.person||'Campaign')+'</dd><dt>Department</dt><dd>'+esc(a.department||'Not recorded')+'</dd><dt>Owner</dt><dd>'+esc(a.owner||'Unassigned')+'</dd><dt>Status</dt><dd>'+esc(a.status.replaceAll('_',' '))+'</dd>'+(a.kind==='appointment'?'<dt>Venue</dt><dd>'+esc(a.location||'Not recorded')+'</dd>':'')+'</dl>'+(a.route?'<button type="button" class="uc-primary" data-uc-open="'+esc(a.id)+'">Open originating record →</button>':'')+(a.kind==='appointment'&&a.status==='open'&&writable?'<div class="uc-event-actions"><button type="button" data-uc-edit="'+esc(a.id)+'">Reschedule / edit</button><button type="button" data-uc-cancel="'+esc(a.id)+'">Cancel appointment</button>'+(Date.parse(a.endAt)<=Date.now()?'<button type="button" data-uc-complete="'+esc(a.id)+'">Mark complete</button>':'')+'</div>':'');
 }
 function draw(){
  const r=range(st.mode,st.anchor);currentEvents=filter(root.ICActivityModel.agenda(model,r.from,r.to),st);
  q('.uc-range').textContent=st.mode==='month'?dateText(st.anchor,{month:'long',year:'numeric'}):st.mode==='day'?dateText(st.anchor,{weekday:'long',day:'numeric',month:'long',year:'numeric'}):dateText(r.from)+' – '+dateText(r.to,{day:'numeric',month:'short',year:'numeric'});
  q('#uc-date').value=st.anchor;q('.uc-totals').textContent=currentEvents.length+' entries · '+currentEvents.filter(x=>x.kind==='deadline').length+' deadlines · '+currentEvents.filter(x=>x.kind==='period').length+' periods · '+currentEvents.filter(x=>x.kind==='appointment').length+' appointments';
  panel.querySelectorAll('[data-uc-mode]').forEach(b=>b.setAttribute('aria-pressed',String(b.dataset.ucMode===st.mode)));
  if(st.mode==='agenda'||st.mode==='day')q('.uc-body').innerHTML=agendaTable(currentEvents);
  else{const ds=dayList(r.from,r.to),groups=[];for(let i=0;i<ds.length;i+=7){const week=ds.slice(i,i+7),f=week[0],t=week.at(-1);groups.push(weekGrid(week,currentEvents.filter(a=>{const d=eventDays(a,r.from,r.to);return d.start<=t&&d.end>=f}),r.month))}
   q('.uc-body').innerHTML='<div class="uc-grid-scroll uc-mode-'+st.mode+'"><div class="uc-weekdays">'+days.map(x=>'<span>'+x+'</span>').join('')+'</div>'+groups.join('')+'</div>'}
  detail();
 }
 for(const [k] of filters)q('#uc-'+k).onchange=ev=>{st[k]=ev.target.value;st.selected='';draw()};
 q('#uc-open').onchange=ev=>{st.openOnly=ev.target.checked;st.selected='';draw()};q('#uc-date').onchange=ev=>{if(root.ICActivityModel.date(ev.target.value)){st.anchor=ev.target.value;st.selected='';draw()}};
 panel.addEventListener('click',ev=>{const b=ev.target.closest('button');if(!b||!live())return;const d=b.dataset;
  if('ucMode'in d){st.mode=d.ucMode;st.selected='';draw()}else if('ucStep'in d){st.anchor=navigate(st.mode,st.anchor,Number(d.ucStep));st.selected='';draw()}else if('ucToday'in d){st.anchor=model.today;st.selected='';draw()}else if('ucDay'in d){st.anchor=d.ucDay;st.mode='day';st.selected='';draw()}else if('ucEvent'in d){st.selected=d.ucEvent;detail()}else if('ucClose'in d){st.selected='';detail()}else if('ucOpen'in d){const a=currentEvents.find(x=>x.id===d.ucOpen);if(a)onOpen?.(a)}else if('ucNew'in d){schedule()}else if('ucEdit'in d){const a=currentEvents.find(x=>x.id===d.ucEdit);if(a?.kind==='appointment')schedule(a)}else if('ucCancel'in d||'ucComplete'in d){const a=currentEvents.find(x=>x.id===(d.ucCancel||d.ucComplete));if(a?.kind==='appointment')change(a,'ucCancel'in d?'cancel':'complete')}else if('ucRefresh'in d){onRefresh?.()}else if('ucClear'in d){for(const [k] of filters){st[k]='';q('#uc-'+k).value=''}st.openOnly=true;q('#uc-open').checked=true;st.selected='';draw()}
 });
 draw();
 if(origin){if(writable)schedule(null,'',origin);else q('.uc-notice').textContent+=' Source scheduling requires the appointment service.';}else if(originMissing){q('.uc-notice').textContent+=' Originating record is no longer available; no appointment was created.';}else if(request?.org===org&&campaigns.some(c=>c.id===request.campaignId)){const c=campaigns.find(x=>x.id===request.campaignId);if(writable)schedule(null,request.campaignId,{kind:'campaign',campaignId:c.id,personId:null,category:'campaign',title:'Campaign session: '+c.name});else q('.uc-notice').textContent+=' Campaign scheduling requires the appointment service.';}
}
const api={render,range,navigate,addDays,addMonths,monday,dayList,filter,periodLanes,eventDays,focusCampaign};root.ICCalendar=api;if(typeof module!=='undefined')module.exports=api;
})(typeof window!=='undefined'?window:globalThis);
