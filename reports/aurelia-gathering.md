# pvwvuow/aurelia-gathering

result: FAILED: tests (nothing released)
commit: 0bb92280a0002b5108500a255804fd98b06a60d8
version: 0.12.3

```
static checks ok: AureliaGather 0.12.3, 11 files in the TOC
smoke ok: AureliaGather on retail (1182 widgets, 9 events, 336 handlers run, 40 chat lines)
test ok: tests/t1_gather.lua on retail
test ok: tests/t2_why.lua on retail
smoke ok: AureliaGather on classic (1182 widgets, 9 events, 336 handlers run, 40 chat lines)
FAILED on classic: tests/t1_gather.lua:226: check failed: standing at the red spawn point: still led there at first (got table: 0x5a912a460750, want table: 0x5a912a456e70)
stack traceback:
	[C]: in function 'error'
	/home/runner/work/addon-hub/addon-hub/shared/wow.lua:19: in function 'eq'
	tests/t1_gather.lua:226: in main chunk
	[C]: in function 'dofile'
	/home/runner/work/addon-hub/addon-hub/shared/wow.lua:863: in function </home/runner/work/addon-hub/addon-hub/shared/wow.lua:858>
	[C]: in function 'xpcall'
	/home/runner/work/addon-hub/addon-hub/shared/wow.lua:858: in main chunk
	[C]: ?
```
