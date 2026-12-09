# Project spec

A summary of what the cluster does and the rules it follows. For build, run
and command usage, see the [README](../README.md).

## Components

| Program | Role |
|---|---|
| `scheduler` | Single coordinator. Holds the job queue, tracks workers, decides placement, relays output and events. |
| `worker` | Joins the cluster with a fixed number of cores, RAM (MB) and GPUs, and runs jobs in a sandbox. |
| `client` | Interactive prompt. Logs in with a username and submits and manages that user's jobs. |

All three talk over TCP with length-prefixed messages (`u32 len | u8 type | payload`).
Workers and clients find the scheduler by UDP broadcast on a discovery port
(default 9999): 3 attempts of 2 s each, then the host and port from the
command line. If the connection drops, both rediscover and reconnect.

## Jobs

A job asks for `-cores`, `-ram` (MB), `-time` (seconds of wall clock),
`-prio` (1 = highest … 3) and optionally `-gpu`. Its program is either a file
the scheduler reads and ships to the worker, or a bare command found in `PATH`.

### States

```
WAITING ──(dependencies done)──▶ QUEUED ──▶ RUNNING ──▶ COMPLETED
                                   ▲           │ ├────▶ FAILED
                                   │           │ └────▶ CANCELLED
                                   └── LOST ◀──┘ (worker died; requeued)
                                                 too many attempts ──▶ FAILED_PERMANENT
```

- The queue (QUEUED + WAITING) is bounded at 1024 jobs. When it's full, submits are rejected.
- A job whose worker dies is marked LOST and requeued. After 3 attempts it becomes FAILED_PERMANENT.

## Scheduling

A scheduling pass runs on every relevant event, and at least once a second.

**Ordering**
- **FIFO:** submission order.
- **PRIORITY:** lowest `-prio` first, FIFO within a priority. **Aging:** a
  queued job gains one priority level for every 10 s it waits, so
  low-priority jobs can't starve.

**Placement:** a worker qualifies if it is ALIVE (not SUSPECTED, DEAD or
DRAINING) and has enough free cores, RAM and GPUs. Among the qualifying
workers, the scheduler prefers, in order:
1. an idle worker,
2. a worker that already has the program cached,
3. lower CPU load (1-minute load average / cores),
4. fewer running jobs.

The scheduler logs why it picked one worker over the runner-up.

**Fair-share quota:** a user whose running jobs hold more than 50% of the
cluster's cores is skipped while another user under quota has a job queued.

**Preemption:** when a priority-1 job fits nowhere, the scheduler looks for a
worker where killing `-preemptible` jobs would free enough room. It kills just
enough of them, lowest priority first and newest first among equals. Preempted
jobs go back to QUEUED without using up an attempt. They wait until the
priority-1 job has started.

## Dependencies, groups and cron

- `-depends-on 1,2,g3` waits on those jobs, or on every job in group 3 at
  submit time. The job stays WAITING until all of them complete. If any of
  them fails or is cancelled, the dependent job fails too.
- `-group N` tags a job into a group.
- `-every S` makes a cron template: a new copy of the job is submitted every
  S seconds. `crons` lists the templates and `cancel-cron <id>` stops one.

## Worker health

- Workers send a heartbeat every 2 s with CPU load, job count and live
  telemetry for each job.
- 1 missed heartbeat (or a dropped connection) → SUSPECTED: no new jobs.
- 3 missed heartbeats → DEAD: its jobs are rescued (LOST → QUEUED).
- A heartbeat from a SUSPECTED worker brings it back to ALIVE.
- **Drain:** `drain` or Ctrl+C on a worker marks it DRAINING. It takes no new
  jobs, finishes the ones it has, then leaves. Leaving after a drain isn't
  treated as a failure.

## Running a job (worker)

Between `fork()` and `execvp()`, the child:
1. creates `/tmp/dcc_job_<id>`, copies the program in, and gives the directory to `nobody`;
2. drops privileges to `nobody` (when the worker runs as root), and checks they can't be regained;
3. sets `RLIMIT_CPU` (the time limit), `RLIMIT_AS` (the RAM limit) and `RLIMIT_NPROC` (64);
4. sends stdout and stderr to `output.log` and reads stdin from `/dev/null`.

A monitor thread then:
- reaps finished jobs (no zombies);
- enforces the wall-clock deadline and an RSS watchdog by killing the job's whole process group;
- samples live RAM, page faults and CPU time;
- streams new output every 500 ms.

When a job ends, the worker reports a plain-words diagnosis, such as "Exited
with code 3", "Terminated by signal 11 (SIGSEGV - Segmentation Fault)" or
"Wall-clock timeout exceeded". If the worker killed the job itself, it
reports the reason (timeout, memory, cancel, preempt, migrate) instead of the
signal. The job directory is then deleted.

## Output and telemetry

- `logs <id>` returns the output so far. `logs <id> -f` follows it live until the job ends.
- `status <id>` shows the state, worker, RAM (current or peak), page faults,
  CPU time, attempts, checkpoint number and failure reason.
- Job owners get `[Event]` lines for their jobs' state changes as they happen.

## Program cache

Programs are identified by the SHA-256 of their contents. The scheduler
tracks which programs each worker has cached. It sends a program in full
only the first time, and after that just its hash. Each worker keeps
`<name>-<sha256>` files in its cache folder (`DCC_CACHE_DIR`, default
`./cache`). The folder is capped by `DCC_CACHE_SIZE_MB` (default 512), and
the least recently used programs are evicted first. If a cached program has
gone missing, the worker asks for a full resend.

## Checkpoints and migration

- Each job gets `DCC_CHECKPOINT_DIR`. When the job writes
  `$DCC_CHECKPOINT_DIR/state` (up to 64 KB), the worker forwards it to the
  scheduler.
- `migrate <id>` sends SIGTERM to the running job, giving it a 2 s grace
  period to write a final checkpoint. The job then restarts on a different
  worker, with that checkpoint restored into its `DCC_CHECKPOINT_DIR`.
- A job rescued from a dead worker also restarts from its last checkpoint.
