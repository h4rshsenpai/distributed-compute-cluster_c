# Distributed Compute Cluster

A small cluster job scheduler written in C. A **scheduler** accepts jobs from
**clients** and places them on **workers**, which run each job in a sandbox
and stream its output and live resource usage back. Everything talks over a
simple length-prefixed binary protocol on TCP, and components find each
other with a UDP broadcast.

## Features

- **Scheduling:** FIFO or priority policy with aging, a bounded queue, and
  load-aware placement that prefers idle workers and workers that already
  have the program cached
- **Fault tolerance:** worker heartbeats (ALIVE → SUSPECTED → DEAD); jobs on
  a dead worker are requeued, with a retry limit
- **Preemption:** a priority-1 job can evict `-preemptible` jobs, which
  resume later
- **Checkpoints and migration:** jobs write state to `$DCC_CHECKPOINT_DIR`,
  and `migrate` moves a running job to another worker, resuming from its last
  checkpoint
- **Dependencies and groups:** `-depends-on 1,2,g3`; a failed dependency fails
  the jobs that depend on it
- **Fair-share quotas** per user, and **cron jobs** (`-every S`)
- **Sandboxing:** each job gets its own directory and runs as `nobody` with
  `RLIMIT_CPU/AS/NPROC`, plus wall-clock and RSS watchdogs. Crashes are
  explained in plain words ("Terminated by signal 11 (SIGSEGV)")
- **Program cache:** programs are content-addressed (SHA-256) and shipped
  to a worker once, in a size-capped cache
- **Live output and telemetry:** `logs -f`, plus RAM, page faults and CPU
  time in `status`
- **Graceful drain:** a worker finishes its jobs before it leaves

```
            UDP discovery
 client ─────────────────────▶ scheduler ◀──────── heartbeats, job events, output
   │    submit/status/logs/…    │   │
   └────────────── TCP ─────────┘   │  start/kill job, program (once), checkpoint
                                    ▼
                         worker ─ worker ─ worker
                           │
                           └─ fork → sandbox (nobody, rlimits) → execvp(job)
```

## Requirements

- Linux (macOS works for the worker's job runner)
- A C compiler with C23 support (GCC 14+ or Clang 18+)
- [Meson](https://mesonbuild.com/) and [Ninja](https://ninja-build.org/)

```sh
sudo dnf install gcc meson ninja-build              # Fedora
sudo apt install build-essential meson ninja-build  # Ubuntu/Debian
```

## Build and test

From the repository root:

```sh
meson setup build        # once
meson compile -C build   # build/scheduler, build/worker, build/client, build/jobctl, build/examples/*
meson test -C build      # job-runner smoke tests
```

## Quick demo

```sh
./examples/demo.sh
```

It starts a scheduler and two workers on localhost, drives a client through a
few jobs (priorities, a dependency, a crash, `logs`, `cancel`), then shuts
everything down. [`examples/README.md`](examples/README.md) has a walkthrough
of each feature by hand.

## Running

```sh
./build/scheduler <port> <FIFO|PRIORITY> [-discovery-port <port>]
sudo ./build/worker [<scheduler_ip> <scheduler_port>] -cores <num> -ram <MB> [-gpu <num>] [-discovery-port <port>]
./build/client [<scheduler_ip> <scheduler_port>] [-user <username>] [-discovery-port <port>]
```

Workers and clients find the scheduler with a UDP broadcast on the discovery
port (default 9999). The ip/port on their command line is only a fallback.
Without `sudo`, the worker prints a warning and runs jobs without dropping
privileges.

If you run several workers on one machine, give each one its own cache folder:

```sh
DCC_CACHE_DIR=/tmp/w1cache ./build/worker -cores 2 -ram 1024
DCC_CACHE_DIR=/tmp/w2cache DCC_CACHE_SIZE_MB=2 ./build/worker -cores 2 -ram 1024
```

Type `drain` (or press Ctrl+C) in a worker to let it finish its jobs and leave.

## Client commands

| Command | What it does |
|---|---|
| `nodes` | every worker: state, free/total cores, RAM, GPUs, running jobs |
| `submit <binary> -cores N -ram MB -time S -prio 1-3 [flags] [-- args]` | submit a job (or a cron template with `-every`) |
| `status <job_id>` | state, worker, live RAM / page faults / CPU time, checkpoint, failure reason |
| `logs <job_id> [-f]` | output so far; `-f` follows it live until the job ends or Ctrl+C |
| `cancel <job_id>` | cancel a QUEUED, WAITING or RUNNING job |
| `migrate <job_id>` | stop a RUNNING job and resume it from its checkpoint on another worker |
| `crons` / `cancel-cron <id>` | list cron templates / stop future copies of one |

Optional submit flags: `-gpu N`, `-depends-on 1,2,g3` (jobs, or every job in a
group at submit time), `-group N`, `-preemptible`, `-every S`.

`<binary>` is either a path the scheduler can read (it is hashed, sent to the
worker once and cached there) or a bare command found in `PATH`, like `ls`.

## Layout

| Path | What it does |
|---|---|
| `src/common/` | framing (`u32 len, u8 type, payload`), encoders, message types: shared by all three programs |
| `src/shared/` | job-event encoding shared by the scheduler and the client |
| `src/scheduler/main.c` | event loop (`select()` over every socket, at least one scheduling pass a second) |
| `src/scheduler/policy.c` | the scheduling pass: aging, ordering, preempt hold, quota, match, choose, preempt |
| `src/scheduler/jobs.c`, `deps.c` | submit (bounded queue of 1024), status, dependencies and groups |
| `src/scheduler/job_events.c` | job state changes reported by workers, `[Event]`s to job owners |
| `src/scheduler/heartbeat.c` | worker heartbeats, SUSPECTED/DEAD, job rescue with a retry limit of 3 |
| `src/scheduler/control.c`, `preempt.c` | cancel, migrate, checkpoints; preemption |
| `src/scheduler/binaries.c`, `cron.c` | program hashing and per-worker cache tracking; cron templates |
| `src/client/` | discovery, login and reconnect, the `client>` prompt and commands |
| `src/worker/` | the worker: networking (`worker.c`), sandboxed job runner, telemetry, cache. See [`src/worker/README.md`](src/worker/README.md) |
| `examples/` | sample jobs, `demo.sh`, feature walkthrough |
| `docs/project-spec.md` | what the cluster does and the rules it follows |

## Credits

Built as a two-person team project:

- **Scheduler and client:** [h4rshsenpai](https://github.com/h4rshsenpai)
- **Worker** (networking, sandboxed job runner, telemetry, program cache): [akshit0942b](https://github.com/akshit0942b)

Released under the [MIT License](LICENSE).
