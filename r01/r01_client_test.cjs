const assert=require('node:assert/strict');
const fs=require('node:fs');
const vm=require('node:vm');
const scope={window:{}};vm.createContext(scope);vm.runInContext(fs.readFileSync('ic-assessment-bank.js','utf8'),scope);
const validate=scope.window.ICAssessmentBank.validate;
const bank={organisation:{id:'org-1'},assignments:['apx','born','leadersignature','pipo360','vorse'].map(p=>({assignment_id:'a-'+p,person_id:'person-1',product_id:p,status:'assigned'}))};
const rows=bank.assignments.slice(0,4).map(a=>({assignment_id:a.assignment_id,person_id:a.person_id,product_id:a.product_id,version:'provider-v1',completed_at:'2025-01-01T00:00:00Z',native_scores:{original:42,scale:'native'},dimensions:{},strengths:[],development:[]}));
const valid={schema:'ic.assessment.exchange.v1',org_id:'org-1',source:'Provider export',records:rows};
assert.equal(validate(valid,bank),valid);
const cases=[
 {...valid,org_id:'org-2'}, {...valid,source:''}, {...valid,source:'Synthetic demonstration'}, {...valid,records:[]},
 {...valid,records:[rows[0],rows[0]]}, {...valid,records:[{...rows[0],person_id:'wrong'}]},
 {...valid,records:[{...rows[0],assignment_id:'a-vorse',product_id:'vorse'}]},
 {...valid,records:[{...rows[0],version:''}]}, {...valid,records:[{...rows[0],completed_at:'2099-01-01'}]},
 {...valid,records:[{...rows[0],native_scores:{}}]}, {...valid,records:[{...rows[0],native_scores:{synthetic:true}}]},
 {...valid,records:[{...rows[0],dimensions:[]}]}, {...valid,records:[{...rows[0],strengths:{}}]},
 {...valid,records:[{...rows[0],development:'text'}]}
];
for(const item of cases)assert.throws(()=>validate(item,bank));
assert.deepEqual(rows[0].native_scores,{original:42,scale:'native'});
console.log('PASS: valid four-product import + '+cases.length+' client-side rejection cases; original scores unchanged.');
