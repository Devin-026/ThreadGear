const fs=require('node:fs'),z=require('node:zlib'),path=require('node:path'),crypto=require('node:crypto')
const home=path.join(require('node:os').homedir(),'.codex')
function read(file){try{return JSON.parse(fs.readFileSync(path.join(home,file),'utf8'))}catch{return {}}}
const g=read('.codex-global-state.json'),projects=g['local-projects']||{},assign=g['thread-project-assignments']||{}
let account='未识别',plan='套餐未知'
try{
 const a=read('auth.json').tokens,info=JSON.parse(Buffer.from(a.id_token.split('.')[1],'base64url'))
 const b=info['https://api.openai.com/auth']
 if(b.chatgpt_user_id&&b.chatgpt_account_id){
 account='本地账号 '+crypto.createHash('sha256').update(JSON.stringify([b.chatgpt_user_id,b.chatgpt_account_id])).digest('hex').slice(0,10)
 if(['plus','pro','free','business','enterprise'].includes(b.chatgpt_plan_type))plan=b.chatgpt_plan_type
 if(info.exp*1000<Date.now())plan='登录信息待核实'
 }
}catch{}
const db=new(require('node:sqlite').DatabaseSync)(path.join(home,'state_5.sqlite'),{readOnly:true})
db.exec('PRAGMA query_only=ON')
const rows=db.prepare(`SELECT id,substr(title,1,100) title,model,reasoning_effort effort,archived,rollout_path,project_id, (preview<>'' AND attached_thread_parent_id IS NULL AND source IN ('cli','vscode','{"custom":"atlas"}','{"custom":"chatgpt"}')) interactive FROM threads ORDER BY updated_at_ms DESC`).all()
db.close()
const items=rows.map(r=>{
 let speed='未知',note='无同 ID 设置记录',last
 try{
 let p=r.rollout_path
 if(!fs.existsSync(p))p+='.zst'
 p=fs.realpathSync(p)
 if(!['sessions','archived_sessions'].some(x=>p.startsWith(path.join(home,x)+'/'))||!p.match(/\.jsonl(\.zst)?$/)||fs.statSync(p).size>128*1024*1024)throw Error()
 let buf=fs.readFileSync(p)
 if(p.endsWith('.zst'))buf=z.zstdDecompressSync(buf,{maxOutputLength:192*1024*1024})
 for(let i=0,j;i<buf.length;i=j+1){
 j=buf.indexOf(10,i);if(j<0)j=buf.length
 if(!buf.subarray(i,Math.min(j,i+180)).includes('"thread_settings_applied"'))continue
 let e=JSON.parse(buf.toString('utf8',i,j))
 if(e.type==='event_msg'&&e.payload.type==='thread_settings_applied'&&e.payload.thread_id===r.id)last=e.payload.thread_settings
 }
 if(last){
 speed=({priority:'Fast',default:'Normal'})[last.service_tier]||'未知'
 note=last.model!==r.model||last.reasoning_effort!==r.effort?'库与设置记录不一致':speed==='未知'?'速度未知':''
 }
 }catch{note='会话不可读或超限'}
 const pid=r.project_id||assign[r.id]?.projectId
 return {id:r.id,title:r.title||'未命名',model:r.model||'未知',effort:r.effort||'未知',speed,note,archived:!!r.archived,interactive:!!r.interactive,project:projects[pid]?.name||'未匹配项目',pid:pid||'-'}
})
const models=(read('models_cache.json').models||[]).map(m=>({id:m.slug,levels:(m.supported_reasoning_levels||[]).map(x=>x.effort),fast:!!m.service_tiers?.some(t=>t.id==='priority')}))
console.log(JSON.stringify({items,account,plan,models}))
