/* Coaching population: read-only projection of authorised group and person records. */
(function(root){
'use strict';
function population(data,people){
 if(!Array.isArray(data?.groups)||!Array.isArray(data?.memberships)||!Array.isArray(people))throw Error('Coaching population unavailable');
 const authorised=new Map(people.filter(p=>p?.id).map(p=>[p.id,p]));
 const groups=data.groups.filter(g=>!g.closed_at&&String(g.category).toLowerCase()==='coaching').map(g=>{
 const ids=new Set(data.memberships.filter(m=>m.group_id===g.id&&!m.to_date&&authorised.has(m.person_id)).map(m=>m.person_id));
 return {id:g.id,name:g.name,description:g.description||'',clients:[...ids].map(id=>authorised.get(id))};
 });
 return {groups,clients:[...new Map(groups.flatMap(g=>g.clients.map(p=>[p.id,p]))).values()]};
}
async function load(workspace,people){
 if(!workspace.has('hr_admin'))throw Error('Group access requires HR administrator');
 const org=workspace.org?.id;
 const [data,records]=await Promise.all([workspace.groups('read'),people()]);
 if(workspace.org?.id!==org||!workspace.has('hr_admin'))throw Error('Organisation or access changed');
 return population(data,records);
}
const api={population,load};
root.ICCoachingPopulation=api;
if(typeof module!=='undefined')module.exports=api;
})(typeof window!=='undefined'?window:globalThis);
