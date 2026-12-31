// SPDX-License-Identifier: MIT
// NODE_PATH must include playwright-core. Requires a local Chrome installation.
const { chromium } = require('playwright-core')
const assert = require('node:assert/strict')
const fs = require('node:fs'), path = require('node:path')
const root = path.resolve(__dirname, '../../site')
const prefix = '/cobserve/'
const server = require('node:http').createServer((req, res) => {
  const p = new URL(req.url, 'http://localhost').pathname
  const f = path.resolve(root, p.slice(prefix.length) || 'index.html')
  if (!p.startsWith(prefix) || !f.startsWith(root + path.sep) || !fs.statSync(f,{throwIfNoEntry:false})?.isFile())
    return res.writeHead(404).end()
  const mime = {'.js':'text/javascript','.css':'text/css','.html':'text/html','.json':'application/json','.svg':'image/svg+xml'}
  res.writeHead(200,{'Content-Type':(mime[path.extname(f)]||'text/plain')+'; charset=utf-8'})
  fs.createReadStream(f).pipe(res)
})
async function check(width, gpu) {
  const browser = await chromium.launch({channel:'chrome',args:gpu?
    ['--use-gl=angle','--use-angle=swiftshader','--enable-unsafe-swiftshader','--ignore-gpu-blocklist']:['--disable-webgl']})
  try {
    const page = await browser.newPage({viewport:{width,height:850},reducedMotion:'reduce'})
    const errors = []
    page.on('pageerror',e=>errors.push(e.message))
    page.on('console',e=>{if(e.type()==='error') console.error(e.text().slice(0,400))})
    const url = 'http://127.0.0.1:'+server.address().port+prefix
    await page.goto(url)
    if(gpu) await page.waitForFunction(()=>window.sceneReady===true,null,{timeout:30000})
    for(const id of ['demo','install','api','architecture','examples','benchmarks'])
      await page.locator('#'+id).first().waitFor({state:'attached'})
    for(const name of [/step/i,/reset/i]) {
      const b=page.getByRole('button',{name}).first()
      await b.focus()
      assert(await b.isEnabled())
      await page.keyboard.press('Enter')
    }
    assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+2),'horizontal overflow')
    const extra=path.join(__dirname,'scenario.cjs')
    if(fs.existsSync(extra)) await require(extra)({page,gpu,width,assert,url})
    assert.deepEqual(errors,[])
    console.log('PASS',url,width,gpu?'WebGL':'fallback')
  } finally { await browser.close() }
}
server.listen(0,'127.0.0.1',async()=>{
  try { for(const width of [1440,390]) await check(width,true); await check(390,false) }
  catch(e){console.error(e);process.exitCode=1}
  finally {server.close()}
})
