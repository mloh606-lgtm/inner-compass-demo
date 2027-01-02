/* R15.45 — shared people selection model, scoped to one editor instance. */
(function(root){
'use strict';
const arr=v=>Array.isArray(v)?v:[];
const norm=v=>String(v??'').trim().toLowerCase();
const dept=p=>p.career?.department||p.department||p.team||'';
const grade=p=>p.career?.grade||p.grade||'';
const name=p=>p.name||p.display_name||'';
function create(people,initial=[],options={}){
 const byId=new Map(arr(people).filter(p=>p&&p.id).map(p=>[p.id,p]));
 const original=new Set(arr(initial));const members=new Set(original);
 const selected={available:new Set(),members:new Set()};
 const filters={available:{},members:{}};
 const sideOf=id=>members.has(id)?'members':'available';
 const validSide=s=>{if(!Object.hasOwn(selected,s))throw Error('Invalid selection side');return s};
 function visible(side){validSide(side);const f=filters[side],q=norm(f.q);return [...byId.values()].filter(p=>sideOf(p.id)===side&&(!q||norm([name(p),dept(p),grade(p),p.employee_ref,p.career?.position].join(' ')).includes(q))&&(!f.department||dept(p)===f.department)&&(!f.grade||grade(p)===f.grade)&&(!f.distinction||options.hasDistinction?.(p,f.distinction))&&(!f.assessment||options.hasAssessment?.(p,f.assessment))&&(!f.group||options.inGroup?.(p,f.group))).sort((a,b)=>name(a).localeCompare(name(b))||String(a.id).localeCompare(String(b.id)))}
 function select(side,id,on=true){validSide(side);if(!byId.has(id)||sideOf(id)!==side)return false;on?selected[side].add(id):selected[side].delete(id);return true}
 function move(side){validSide(side);const ids=[...selected[side]];for(const id of ids){if(sideOf(id)!==side||!byId.has(id))continue;side==='available'?members.add(id):members.delete(id)}selected[side].clear();return changes()}
 function changes(){return {include:[...members].filter(id=>!original.has(id)),exclude:[...original].filter(id=>!members.has(id))}}
 return {visible,select,move,changes,filter(side,f){validSide(side);filters[side]={...filters[side],...f};return visible(side)},selectVisible(side,ids){validSide(side);const allowed=new Set(visible(side).map(p=>p.id));for(const id of ids??allowed)if(allowed.has(id))select(side,id);},clear(side){selected[validSide(side)].clear()},selected(side){return [...selected[validSide(side)]]},memberIds(){return [...members]},reset(){members.clear();for(const id of original)members.add(id);selected.available.clear();selected.members.clear()},counts(){return {members:members.size,available:[...byId.keys()].filter(id=>!members.has(id)).length}}};
}
const api={create};root.ICPeopleSelector=api;if(typeof module!=='undefined')module.exports=api;
})(typeof window!=='undefined'?window:globalThis);
