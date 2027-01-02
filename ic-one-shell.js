/* Inner Compass ONE R00: shared navigation, no data or scoring changes. */
window.ICOne=(()=>{
 const main=(r)=>'./workspace.html?v=one-r111#'+r, pro=(r)=>'./professional.html?v=one-r111#'+r;
 const primary=[['reports','Talent Intelligence',main('reports')],['candidates','People',main('candidates')],['assessments','Assessments',main('assessments/organisation/catalogue')],['calendar','Calendar',main('calendar')],['professional','Coaching',main('professional/overview')],['self','Self-service',main('self')],['settings','Settings',main('settings')]];
 function links(host,items,active){if(!host)return;host.replaceChildren();for(const [id,title,href] of items){const a=document.createElement('a');a.href=href;a.textContent=title;if(id===active){a.classList.add('is-active');a.setAttribute('aria-current','page')}host.append(a)}}
 function nav(host,active){if(!host)return;host.className='ic-one-nav';links(host,primary,(active==='overview'||active==='campaigns')?'assessments':active==='home'?'reports':active)}
 function tabs(host,items,active){if(!host)return;host.className='ic-one-tabs no-print';host.setAttribute('aria-label','Section navigation');links(host,items,active)}
 function professional(route){
 const people=['ic2_people'], assessments=['ic2_bank','ic2_records','ic2_exchange'], system=['ic7_system','toolkit','release','delivery','qb','uat','survey'];
 if(people.includes(route))return ['candidates',route,[['central','My People',main('candidates')],['ic2_people','Career records',pro('ic2_people')]]];
 if(assessments.includes(route))return ['settings',route,[['bank','Organisation Bank',main('assessments/organisation/catalogue')],['ic2_bank','Legacy catalogue',pro('ic2_bank')],['ic2_records','Legacy records',pro('ic2_records')],['ic2_exchange','Legacy exchange',pro('ic2_exchange')]]];
 if(system.includes(route))return ['settings','ic7_system',[['settings','Connections & accounts',main('settings')],['ic7_system','Professional tools',pro('ic7_system')]]];
 const active=['soap','notes'].includes(route)?'soap':['record','ic7_candidate','questionnaire','ic7_reports','report','client','briefing','printcenter','ic7_hr','admin'].includes(route)?'record':'ic7_coach';
 return ['professional',active,[['ic7_coach','Overview',pro('ic7_coach')],['record','Clients',pro('record')],['soap','Sessions',pro('soap')],['development','Development',main('reports/development')],['calendar','Calendar',main('calendar')]]];
 }
 function assessmentHeader(active){
 const items=[['catalogue','Inventory','#assessments/organisation/catalogue'],['registration','Cohort registration','#campaigns/registration'],['register','Campaigns','#campaigns/register'],['followup','Tracker','#campaigns/followup'],['analysis','Analysis','#campaigns/analysis']];
 return '<div class="pagehead ic-assessment-title"><div><h1>Assessments</h1></div></div><nav class="ic-one-tabs ic-assessment-tabs no-print" aria-label="Assessment navigation">'+items.map(([id,title,href])=>'<a href="'+href+'"'+(id===active?' class="is-active" aria-current="page"':'')+'>'+title+'</a>').join('')+'</nav>';
 }
 return {main,pro,nav,tabs,professional,assessmentHeader};
})();

/* R11.1: IDEAS is a live navigation guide on Talent Intelligence, not an assessment stage. */
(()=>{function mount(){const h=document.querySelector('.shell #view .r02>.pagehead');if(!h||!location.hash.startsWith('#reports')||h.querySelector('.r11-ideas'))return;const nav=document.createElement('nav');nav.className='r11-ideas';nav.setAttribute('aria-label','IDEAS talent management methodology');const mark=document.createElement('strong');mark.textContent='IDEAS';nav.append(mark);for(const [letter,label,desc,route] of [['I','Identify','Identify your talent and development needs','candidates'],['D','Develop','Development plans, learning and coaching','reports/development'],['E','Explore','Explore practical opportunities and progression','reports/progression'],['A','Apply','Performance, projects and contribution','reports/contribution'],['S','Story','Evidence of growth in the Talent Passport','candidates/passport']]){const a=document.createElement('a');a.href=ICOne.main(route);a.title=desc;a.setAttribute('aria-label',label+' — '+desc);const chip=document.createElement('span');chip.textContent=letter;chip.setAttribute('aria-hidden','true');a.append(chip,document.createTextNode(label));nav.append(a)}(h.querySelector('.ti-utilities > div')||h).append(nav)}function init(){const view=document.querySelector('.shell #view');if(!view)return;new MutationObserver(mount).observe(view,{childList:true,subtree:true});mount()}if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',init,{once:true});else init()})();
