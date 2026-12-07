# pvwvuow/aurelia-gathering

result: FAILED: tests (nothing released)
commit: 432ec5ff27d7d6cadac48b32b556a0a63ca8e4c0
version: 0.12.3

```
static checks ok: AureliaGather 0.12.3, 11 files in the TOC
smoke ok: AureliaGather on retail (1182 widgets, 9 events, 336 handlers run, 40 chat lines)
test ok: tests/t1_gather.lua on retail
test ok: tests/t2_why.lua on retail
smoke ok: AureliaGather on classic (1182 widgets, 9 events, 336 handlers run, 40 chat lines)
FAILED on classic: tests/t1_gather.lua:226: check failed: standing at the red spawn point: still led there at first
stack traceback:
	[C]: in function 'error'
	/home/runner/work/addon-hub/addon-hub/shared/wow.lua:18: in function 'ok'
	tests/t1_gather.lua:226: in main chunk
	[C]: in function 'dofile'
	/home/runner/work/addon-hub/addon-hub/shared/wow.lua:863: in function </home/runner/work/addon-hub/addon-hub/shared/wow.lua:858>
	[C]: in function 'xpcall'
	/home/runner/work/addon-hub/addon-hub/shared/wow.lua:858: in main chunk
	[C]: ?
```
