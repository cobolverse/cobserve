// SPDX-License-Identifier: MIT
// TC-SENTRY-001 TC-SENTRY-002 TC-SENTRY-018 TC-SENTRY-019
const {chromium} = require('playwright-core')
const assert = require('node:assert/strict')
const {rows, token} = JSON.parse(require('node:fs').readFileSync(0,'utf8'))

async function check(browser, width) {
  const page = await browser.newPage({viewport:{width,height:880}})
  page.setDefaultTimeout(5000)
  const errors = []
  page.on('pageerror', e => errors.push(e.message))
  await page.goto('http://127.0.0.1:8080')
  const press = selector => page.press(selector,'Enter')
  const wait = text => page.waitForFunction(t => document.body.innerText.includes(t),text)
  await page.fill('#key',token)
  await press('#key')
  await press('#events')
  await page.waitForSelector('#more')
  await press('#more')
  await page.waitForSelector('#more',{state:'hidden'})
  await press('#refresh')
  await page.waitForSelector('#more')
  for (const event of rows) {
    await page.fill('#exact',event.eventId)
    await press('#exact')
    await wait(event.eventId)
    await page.waitForFunction(id=>document.querySelector('#eventData').textContent.includes(id),event.eventId)
    const text=await page.textContent('#eventData')
    assert(text.includes(event.level+' · '+event.label) && text.includes('Z'))
    assert(!text.includes('synthetic-canary'))
    assert.equal(await page.isVisible('#openTrace'),!!event.traceId)
    if (event.traceId) {
      assert(text.includes(event.traceId) && text.includes(event.spanId))
      await press('#openTrace')
      if (event.label==='COBOL_ERROR') {
        await wait('Event span')
        assert.equal(await page.getAttribute('.linked','id'),event.spanId)
        await press('#back')
        await wait('Recent events')
      } else {
        await wait('Trace missing or expired')
        assert(await page.isVisible('#event'))
      }
    }
  }
  assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth &&
    localStorage.length===0 && sessionStorage.length===0))
  const delayed=page.waitForRequest(req=>req.url().includes('/api/v1/events'))
  await page.route('**/api/v1/events/**',async route=>{
    await new Promise(resolve=>setTimeout(resolve,150))
    await route.continue().catch(()=>{})
  })
  await press('#refresh')
  await delayed
  await press('#out')
  await page.waitForTimeout(300)
  assert.equal(await page.textContent('#eventData'),'')
  assert.equal(await page.textContent('#rows'),'')
  await page.fill('#key','0'.repeat(64))
  await press('#key')
  await wait('Token rejected')
  assert.equal(await page.inputValue('#key'),'')
  assert.deepEqual(errors,[])
  await page.close()
  console.log('PASS Events, trace link, exact lookup, pagination and sign-out',width)
}
async function main(){
  const browser=await chromium.launch(process.env.BROWSER_EXE ?
    {executablePath:process.env.BROWSER_EXE} : {channel:'chrome'})
  try {for(const width of [1440,390]) await check(browser,width)}
  finally {await browser.close()}
}
main().catch(error=>{console.error(error);process.exitCode=1})
