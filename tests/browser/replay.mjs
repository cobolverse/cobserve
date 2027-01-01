// SPDX-License-Identifier: MIT
import {run} from '../../site/engine/src/tables.js'
import {readFileSync} from 'node:fs'
import {execFileSync} from 'node:child_process'
import assert from 'node:assert/strict'
const {L,RUN}=run(readFileSync('site/state/REPLAY.cob','utf8'),{},'REPLAY.cob')
const rows=execFileSync('build/checkreplay',{encoding:'utf8'}).trim().split('\n')
assert.equal(rows.length,5000)
for(const row of rows){
 const [start,end,tick,phase,position]=row.split(' ').map(Number)
 Object.assign(L,{START_AT:start,STOP_AT:end,TICK_NOW:tick});RUN()
 assert.equal(L.PHASE_ID,phase)
 assert.equal(Math.trunc(L.POSITION_PCT),position)
}
console.log('5000 replay vectors agree')
