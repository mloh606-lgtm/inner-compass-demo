const assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
const js=fs.readFileSync(path.join(__dirname,'../ic-campaigns.js'),'utf8');
const ctx={window:{}};vm.createContext(ctx);vm.runInContext(js,ctx);
const c=ctx.window.ICCampaigns;
assert.equal(c.summary([{actions_open:2},{actions_open:3}]).actions,5);
assert.equal(c.pageRows([],0).caption,'0 records');
for(const token of ['data-action-filter','data-calendar','data-indicator','data-history','detailCache.clear()','getDetail(selected)','d.org_id!==org','d.campaign_id!==id',"ICWorkspace.has('hr_admin')",'Incomplete history','Partial coverage','No automatic transfer'])assert.ok(js.includes(token),token);
console.log('PASS R10 action centre contract checks');
