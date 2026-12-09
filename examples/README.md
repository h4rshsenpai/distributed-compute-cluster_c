# Examples

Small programs to submit as jobs. Meson builds them into `build/examples/<name>`.

| Program | What it does |
|---|---|
| `hello` | prints a line and exits |
| `quick`, `medium`, `long` | run for 2 / 4 / 8 seconds, printing each second |
| `hold` | runs for 14 seconds (long enough for queued jobs to age) |
| `nap` | sleeps 100 s without using CPU |
| `counter` | counts 1..60, checkpointing to `$DCC_CHECKPOINT_DIR/state` every 5 steps; resumes from it after a migration |
| `spin` | burns CPU forever (killed by the wall-clock limit) |
| `segv` | segfaults |
| `exit3` | exits with code 3 |
| `leak` | allocates 10 MB a second |
| `forkbomb` | forks until it hits the process limit (stops at 1000) |

## Quick demo

```sh
./examples/demo.sh          # or: sudo ./examples/demo.sh  (jobs sandboxed as nobody)
```

It starts 1 scheduler (PRIORITY) and 2 workers (2 and 4 cores) on localhost.
Then it drives a client through `nodes`, a mix of priorities, a dependency, a
crashing job, `status`, `logs` and `cancel`, and shuts everything down. The
scheduler and worker logs are kept in a temp folder, and the script prints
its path at the end.

## Walkthrough by hand

The commands below are typed at the `client>` prompt and assume they're run
from the repository root. In separate terminals, start:

```sh
./build/scheduler 9000 FIFO             # or PRIORITY
sudo ./build/worker -cores 4 -ram 1024
./build/client
```

To verify the basics, run `nodes`, submit `./build/examples/long`, then `logs <id> -f`.

### FIFO

Use one worker with 4 cores. Submit these right after each other:

```sh
submit ./build/examples/medium -cores 1 -ram 50 -time 10 -prio 3
submit ./build/examples/quick  -cores 1 -ram 50 -time 10 -prio 3
submit ./build/examples/quick  -cores 1 -ram 50 -time 10 -prio 1
submit ./build/examples/quick  -cores 4 -ram 50 -time 10 -prio 2
submit ./build/examples/quick  -cores 1 -ram 50 -time 10 -prio 2
```

Expected: the first three run in submission order and the last two queue.
Job 4 (4 cores) blocks the queue head, so `cancel 4` and job 5 runs.

### Priority and aging

Restart the scheduler with `PRIORITY` and submit the same 5 jobs.
Expected order: 1, 3, 5, 2 (job 4 stays queued).

Aging: submit A and B:

```sh
submit ./build/examples/hold  -cores 1 -ram 50 -time 20 -prio 1
submit ./build/examples/quick -cores 1 -ram 50 -time 10 -prio 3
```

When the scheduler logs `Job <B> aged: ...`, submit C:

```sh
submit ./build/examples/quick -cores 1 -ram 50 -time 10 -prio 2
```

Expected completion order: A, B, C. B was promoted after waiting, so it runs before C.

### Heartbeats and failure detection

Submit `nap`, then kill the worker process running it.
Expected scheduler log: the job goes RUNNING → LOST → QUEUED, and the worker goes SUSPECTED → DEAD.

### Load-aware placement

With 2 workers (4 cores each):

```sh
submit ./build/examples/long -cores 1 -ram 50 -time 100 -prio 2
submit ./build/examples/long -cores 1 -ram 50 -time 100 -prio 2
```

Expected: the two jobs land on different workers.

### Sandboxing and limits

| Submit | Expected |
|---|---|
| `spin` | wall-clock timeout |
| `segv` | segmentation fault |
| `leak` | memory limit exceeded |
| `forkbomb` | process limit hit, job fails |

### Dependencies and groups

- Submit `medium`, then another `medium` with `-depends-on <first id>`. The second one waits.
- Failed dependency: submit `exit3`, then a job with `-depends-on <exit3 id>`. The dependent job fails too.
- Group dependency:

```sh
submit ./build/examples/medium -cores 1 -ram 50 -time 10 -prio 2 -group 3
submit ./build/examples/medium -cores 1 -ram 50 -time 10 -prio 2 -group 3
submit ./build/examples/quick  -cores 1 -ram 50 -time 10 -prio 2 -depends-on g3
```

### Drain

Start a second worker and submit `nap`. Type `drain` in the worker running it.
`nodes` shows that worker as `DRAINING`. It leaves once the job finishes.

### Preemption

Use one worker with 4 cores:

```sh
submit ./build/examples/long  -cores 4 -ram 50 -time 100 -prio 3 -preemptible
submit ./build/examples/hello -cores 4 -ram 50 -time 10 -prio 1
```

Expected: the first job is preempted, `hello` runs, then the first job resumes.

### Fair-share quotas

Use a FIFO scheduler, 1 worker (4 cores) and two clients logged in as `a1` and `a2`:

```sh
a1: submit ./build/examples/nap   -cores 3 -ram 50 -time 100 -prio 2
a2: submit ./build/examples/nap   -cores 1 -ram 50 -time 100 -prio 2
a1: submit ./build/examples/hello -cores 1 -ram 50 -time 10 -prio 2
a2: submit ./build/examples/hello -cores 1 -ram 50 -time 10 -prio 2
```

Cancel job 2 (a2's `nap`). Expected: job 3 is skipped (a1 already holds 3 of 4 cores) and job 4 runs.

### Cron jobs

Submit `hello` with `-every 5`. A copy runs every 5 seconds until `cancel-cron <id>`.

### Program cache

Start two workers with empty, separate caches: W1 with 2 cores and W2 with 8 cores.

```sh
DCC_CACHE_DIR=/tmp/w1cache sudo -E ./build/worker -cores 2 -ram 1024
DCC_CACHE_DIR=/tmp/w2cache sudo -E ./build/worker -cores 8 -ram 1024
```

Submit A, B, C and D right after each other:

```sh
submit ./build/examples/nap  -cores 3 -ram 50 -time 100 -prio 2
submit ./build/examples/nap  -cores 3 -ram 50 -time 100 -prio 2
submit ./build/examples/hold -cores 1 -ram 50 -time 30  -prio 2
submit ./build/examples/nap  -cores 1 -ram 50 -time 100 -prio 2
```

Expected: A and B go to W2. C goes to W1 because it's idle. D goes to W2 even
though W2 is busier, because `nap` is already cached there.

### Checkpoints and migration

With 2 workers, submit `counter`. After about 10 s, `status <id>` shows the
worker and the checkpoint number. Run `migrate <id>`. The job resumes on the
other worker from that checkpoint.
