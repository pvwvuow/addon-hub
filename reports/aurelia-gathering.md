# pvwvuow/aurelia-gathering

result: FAILED: tests (nothing released)
commit: d39477d7174caed423f98ede9788509effd8e2f1
version: 0.12.0

```
static checks ok: AureliaGather 0.12.0, 11 files in the TOC
smoke ok: AureliaGather on retail (1179 widgets, 9 events, 336 handlers run, 40 chat lines)
FAILED on retail: tests/t1_gather.lua:366: check failed: the node the game has picked is led to on the screen (got nil, want aim)
stack traceback:
	[C]: in function 'error'
	/home/runner/work/addon-hub/addon-hub/shared/wow.lua:19: in function 'eq'
	tests/t1_gather.lua:366: in main chunk
	[C]: in function 'dofile'
	/home/runner/work/addon-hub/addon-hub/shared/wow.lua:863: in function </home/runner/work/addon-hub/addon-hub/shared/wow.lua:858>
	[C]: in function 'xpcall'
	/home/runner/work/addon-hub/addon-hub/shared/wow.lua:858: in main chunk
	[C]: ?
```
