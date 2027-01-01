// SPDX-License-Identifier: MIT
// TC-STORE-036 TC-STORE-037 TC-STORE-038 TC-STORE-039
// Dedicated test database. Only artificial services and labels.
const {chromium}=require('playwright-core'),fs=require('node:fs'),assert=require('node:assert/strict')
const read=name=>fs.readFileSync(process.env.TEST_KEYS+'/'+name,'utf8').trim()
const traceId=require('node:crypto').randomBytes(16).toString('hex')
const base=9007199254740993n
const span=(n,parent,a,b)=>({traceId,spanId:String(n).repeat(16),parentSpanId:String(parent).repeat(16),
  name:'ARITH',startTimeUnixNano:String(base+BigInt(a)),endTimeUnixNano:String(base+BigInt(b)),status:{code:n===2?2:1}})
async function main(){
 const response=await fetch('http://127.0.0.1:4320/v1/traces',{method:'POST',headers:{
 'Content-Type':'application/json','Authorization':'Bearer '+read('ingest')},
 body:JSON.stringify({resourceSpans:[{resource:{attributes:[{key:'service.name',value:{stringValue:'cobench'}}]},
 scopeSpans:[{spans:[span(1,2,0,4),span(2,1,1,3),span(3,4,2,2)]}]}]})})
 assert.equal(response.status,200)
 const browser=await chromium.launch({channel:'chrome'})
 try{for(const width of [1440,390]){
 const page=await browser.newPage({viewport:{width,height:844},reducedMotion:'reduce'})
 const errors=[]
 page.on('pageerror',e=>errors.push(e.message))
 await page.goto('http://127.0.0.1:8080/')
 await page.fill('#key',read('read'));await page.press('#key','Enter')
 await page.waitForSelector('#rows .line')
 await page.fill('#exact',traceId);await page.press('#exact','Enter')
 await page.waitForSelector('i')
 const line=page.locator('#rows .line')
 assert.equal(await line.count(),3)
 assert.match(await line.nth(2).textContent(),/parent missing/)
 const t=await line.nth(1).locator('.track').boundingBox(),b=await line.nth(1).locator('i').boundingBox()
 assert(Math.abs(b.x-t.x-t.width/4)<1&&Math.abs(b.width-t.width/2)<1)
 await line.nth(1).press('Enter')
 assert.match(await page.textContent('#detail'),/parent cycle/)
 await page.press('#text','Space')
 assert.match(await line.nth(1).textContent(),/Offset 1 ns/)
 assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth&&localStorage.length===0&&sessionStorage.length===0))
 await page.press('#out','Enter')
 assert.equal(await page.inputValue('#key'),'')
 await page.fill('#key','0'.repeat(64));await page.press('#key','Enter')
 await page.waitForFunction(()=>document.querySelector('#msg').textContent.includes('rejected'))
 assert.deepEqual(errors,[])
 console.log('PASS authenticated live UI, geometry, cycles, sign-out and 401',width)
 await page.close()
 }}finally{await browser.close()}
}
main().catch(e=>{console.error(e);process.exitCode=1})
