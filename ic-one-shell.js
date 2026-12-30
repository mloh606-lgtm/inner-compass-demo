/* Inner Compass ONE R00: shared navigation, no data or scoring changes. */
window.ICOne=(()=>{
 const main=(r)=>'./workspace.html?v=one-r00#'+r, pro=(r)=>'./professional.html?v=one-r00#'+r;
 const primary=[['home','Home',main('home')],['overview','Overview',main('overview')],['candidates','People',main('candidates')],['assessments','Assessments',main('assessments')],['campaigns','Campaigns',main('assessments/campaign')],['professional','Professional',pro('ic7_coach')],['reports','Talent Intelligence',main('reports')],['self','Self-service',main('self')],['settings','Settings',main('settings')]];
 function links(host,items,active){if(!host)return;host.replaceChildren();for(const [id,title,href] of items){const a=document.createElement('a');a.href=href;a.textContent=title;if(id===active){a.classList.add('is-active');a.setAttribute('aria-current','page')}host.append(a)}}
 function nav(host,active){if(!host)return;host.className='ic-one-nav';links(host,primary,active)}
 function tabs(host,items,active){if(!host)return;host.className='ic-one-tabs no-print';host.setAttribute('aria-label','Section navigation');links(host,items,active)}
 function professional(route){
 const people=['ic2_people'], assessments=['ic2_bank','ic2_records','ic2_exchange'], system=['ic7_system','toolkit','release','delivery','qb','uat','survey'];
 if(people.includes(route))return ['candidates',route,[['central','Candidate register',main('candidates')],['ic2_people','Career records',pro('ic2_people')]]];
 if(assessments.includes(route))return ['settings',route,[['bank','Organisation Bank',main('assessments/organisation/catalogue')],['ic2_bank','Legacy catalogue',pro('ic2_bank')],['ic2_records','Legacy records',pro('ic2_records')],['ic2_exchange','Legacy exchange',pro('ic2_exchange')]]];
 if(system.includes(route))return ['settings','ic7_system',[['settings','Connections & accounts',main('settings')],['ic7_system','Professional tools',pro('ic7_system')]]];
 const active=['ic7_candidate','questionnaire'].includes(route)?'ic7_candidate':['ic7_reports','report','client','briefing','printcenter'].includes(route)?'ic7_reports':['ic7_hr','admin'].includes(route)?'ic7_hr':'ic7_coach';
 return ['professional',active,[['ic7_coach','Coaching',pro('ic7_coach')],['ic7_candidate','VORSE assessments',pro('ic7_candidate')],['ic7_reports','Professional reports',pro('ic7_reports')],['ic7_hr','VORSE records',pro('ic7_hr')]]];
 }
 return {main,pro,nav,tabs,professional};
})();
