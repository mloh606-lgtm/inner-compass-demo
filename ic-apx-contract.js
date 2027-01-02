/* APX analytical contract. Synthetic fixture only; never an assessment result importer. */
(function(root){
'use strict';
const readiness=['Ready Now','Ready Later','In Development'];
const grid=['Role Expert','Key Contributor','Accelerated Talent','Strong Performer','Core Talent','Rising Talent','Dilemma','Development Required','Development Capability'];
const numeric=['operating_range','range_width','s_point','r_point','overall_score','role_fit','flex','tilt','vi','or','st','sy'];
function validate(r){const errors=[];if(!r||typeof r!=='object')return ['Invalid record'];for(const k of ['person_id','version','source'])if(typeof r[k]!=='string'||!r[k].trim())errors.push(k+' required');if(!readiness.includes(r.readiness))errors.push('Unknown readiness');if(!grid.includes(r.grid))errors.push('Unknown grid');for(const k of numeric)if(r[k]!=null&&(typeof r[k]!=='number'||!Number.isFinite(r[k])))errors.push(k+' must be numeric or null');return errors}
function fixture(){const rows=[];const counts=[51,115,20],gridCounts=[2,21,58,2,16,47,4,14,22];const categories=grid.flatMap((g,i)=>Array(gridCounts[i]).fill(g));for(let i=0;i<186;i++){const j=(i*37)%186;rows.push({person_id:'SYN-'+String(i+1).padStart(3,'0'),name:'Sample participant '+String(i+1).padStart(3,'0'),department:['Operations','Finance','Commercial','People','Technology'][i%5],grade:['M1','M2'][i%2],version:'SYNTHETIC-APX-1',source:'synthetic_fixture',readiness:readiness[j<counts[0]?0:j<counts[0]+counts[1]?1:2],grid:categories[(i*53)%186],...Object.fromEntries(numeric.map(k=>[k,null]))})}return rows}
const api={readiness,grid,numeric,validate,fixture};if(typeof module!=='undefined')module.exports=api;else root.ICAPXContract=api;
})(typeof window!=='undefined'?window:globalThis);
