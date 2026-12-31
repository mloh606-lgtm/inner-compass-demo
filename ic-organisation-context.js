/* Organisation preference only. The server authorises every request independently.
   Session storage is tab-scoped and never trusted as a membership or role. */
window.ICOrganisation=(()=>{
 const key='ic-one-org-r051', valid=id=>/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id||'');
 const get=()=>{try{const id=sessionStorage.getItem(key);return valid(id)?id:''}catch{return ''}};
 const set=id=>{try{if(valid(id))sessionStorage.setItem(key,id);else sessionStorage.removeItem(key)}catch{}};
 const choose=(allowed,preferred=get())=>{const ids=allowed.map(x=>typeof x==='string'?x:x.id);return preferred?(ids.includes(preferred)?preferred:''):(ids.length===1?ids[0]:'')};
 return {get,set,choose,clear:()=>set('')};
})();
