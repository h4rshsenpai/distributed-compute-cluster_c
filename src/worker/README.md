# Worker

The worker joins the cluster (`worker.c`: discovery, registration,
heartbeats, the program cache, checkpoints, drain) and runs jobs through the
job runner. The job runner isolates jobs, limits them, captures their output,
cancels them, measures them and explains why they died. `worker.c` plugs
into it through the callbacks in `job_runner.h`.

## Layout

| Path | What it does |
|---|---|
| `worker.c`, `worker_proto.h` | networking: discovery, registration, heartbeats, job start/kill, checkpoints, drain |
| `cache.[ch]`, `sha256.[ch]` | content-addressed program cache, capped by size |
| `common/protocol.[ch]` | worker-side message layouts |
| `common/log.[ch]` | `log_line()`, the single timestamped logger |
| `common/job.[ch]` | Job states, kill reasons, job spec / telemetry / result structs shared by all programs |
| `sandbox.[ch]` | job directory, `chown`, drop to `nobody`, `RLIMIT_CPU/AS/NPROC`, output redirect |
| `job_runner.[ch]` | `fork()` + `execvp()`, monitor thread: reaping, wall-clock deadline, RSS watchdog, output streaming, cancel |
| `telemetry.[ch]` | live RSS / page faults / CPU time (`proc_pidinfo` on macOS, `/proc` on Linux) |
| `diagnosis.[ch]` | turns a `waitpid()` status into plain words |
| `tools/jobctl.c` | Local harness that drives the job runner without a scheduler |
| `tests/progs/` | Small programs that misbehave on purpose |
| `tests/run_tests.sh` | Automated smoke tests (`meson test`) |

## Build and test

Everything is built by the top-level Meson build (run from the repository root):

```sh
meson compile -C build   # builds build/worker and build/jobctl
meson test -C build      # builds the test programs and runs the smoke tests
# same tests, with privilege dropping to nobody:
sudo src/worker/tests/run_tests.sh build/jobctl build/src/worker/tests
```

## Trying it by hand

```sh
sudo ./build/jobctl
jobctl> run 1 -ram 100 -time 5 ./build/src/worker/tests/hello
jobctl> run 2 -ram 100 -time 3 ./build/src/worker/tests/infinite_loop
jobctl> run 3 -ram 80 -time 30 ./build/src/worker/tests/memleak
jobctl> status 3
jobctl> run 4 -ram 100 -time 60 ./build/src/worker/tests/sleeper 60
jobctl> cancel 4
jobctl> run 5 -ram 100 -time 5 ./build/src/worker/tests/escape
jobctl> run 6 -ram 100 -time 5 ls -la
```

A program given as a path (contains `/`) is treated like a binary that was
transferred to the worker and is copied into the job directory. A bare name
such as `ls` is run through `PATH` without a copy.

## How a job runs

In the child, between `fork()` and `execvp()`, in this order:

1. `mkdir /tmp/dcc_job_<id>`, `chdir` into it, copy the binary in, `chown` the directory to `nobody`
2. `setgroups`, `setgid`, `setuid` to `nobody` (verified: the child must not be able to regain root)
3. `setrlimit(RLIMIT_CPU, time)`: SIGXCPU at the soft limit, SIGKILL one second later
4. `setrlimit(RLIMIT_AS, ram MB)`
5. `setrlimit(RLIMIT_NPROC, 64)`
6. stdout/stderr go to `output.log`, stdin comes from `/dev/null`, other inherited fds are closed

If any step fails, the child writes the step and `errno` to a close-on-exec
pipe and exits. The parent reports that as the diagnosis instead of running
the job. EOF on the pipe means `execvp()` succeeded.

A single monitor thread wakes every 100 ms and:

- reaps finished jobs with `wait4(WNOHANG)`, so there are no zombies;
- samples live telemetry for each running job;
- SIGKILLs the job's process group when the wall-clock deadline passes, or when resident memory goes over `-ram`;
- every 500 ms, forwards new bytes of `output.log` through `on_output()`.

When a job ends, the rest of its output is sent first, then `on_finished()`
with the diagnosis and the final peak RAM and CPU time. After that,
`/tmp/dcc_job_<id>` is deleted.

If the worker killed the job itself (timeout, memory, cancel, and later
preemption or migration), the result carries that reason instead of a bare
signal number.

## Platform notes

- **Root:** only root can switch users. Without `sudo`, the runner prints a
  warning and skips the `chown` and step 2. Jobs then run as you and can
  write to your home directory (the `escape` test shows this).
- **RLIMIT_NPROC** counts processes per *user*. All jobs run as `nobody`, so
  they share the budget of 64. Without `sudo` the limit applies to your own
  user, which usually already has more than 64 processes. A job's `fork()`
  then fails immediately (the `forker` test shows this).
- **macOS ignores RLIMIT_AS.** The RSS watchdog enforces `-ram` there. It
  runs on Linux too, where the address-space limit normally triggers first.
  macOS compresses memory, so RSS can be lower than what a program
  allocated.
- **First run on macOS:** a freshly copied binary is scanned before its
  first exec, which can take about a second. That time counts toward `-time`.
- Integer division by zero does not trap on ARM, so `tests/progs/fpe.c`
  raises SIGFPE itself when the division doesn't trap.
- The worker must not set `SIGCHLD` to `SIG_IGN`, otherwise `wait4()`
  cannot collect exit statuses.
