project('dcc', 'c', default_options: ['c_std=c23', 'warning_level=2'])

threads = dependency('threads')

common_src = files('src/common/common.c')
shared_src = files('src/shared/job_event.c')

# the scheduler hashes programs with the worker's SHA-256
sched_inc = include_directories('src/common', 'src/shared', 'src/scheduler', 'src/worker')
sched_src = files(
  'src/scheduler/binaries.c',
  'src/scheduler/control.c',
  'src/scheduler/cron.c',
  'src/scheduler/deps.c',
  'src/scheduler/discovery.c',
  'src/scheduler/heartbeat.c',
  'src/scheduler/job_events.c',
  'src/scheduler/jobs.c',
  'src/scheduler/logs.c',
  'src/scheduler/main.c',
  'src/scheduler/policy.c',
  'src/scheduler/preempt.c',
  'src/scheduler/session.c',
  'src/scheduler/workers.c',
  'src/worker/sha256.c',
)

client_inc = include_directories('src/common', 'src/shared', 'src/client')
client_src = files(
  'src/client/discovery.c',
  'src/client/jobs.c',
  'src/client/logs.c',
  'src/client/main.c',
  'src/client/repl.c',
)

worker_inc = include_directories('src/common', 'src/worker', 'src/worker/common')
# the job runner, shared by the worker and the jobctl harness
runner_src = files(
  'src/worker/common/job.c',
  'src/worker/common/log.c',
  'src/worker/diagnosis.c',
  'src/worker/job_runner.c',
  'src/worker/sandbox.c',
  'src/worker/telemetry.c',
)
worker_src = files(
  'src/worker/worker.c',
  'src/worker/cache.c',
  'src/worker/sha256.c',
)

executable('scheduler', sched_src, shared_src, common_src,
  include_directories: sched_inc)
executable('client', client_src, shared_src, common_src,
  include_directories: client_inc)
executable('worker', worker_src, runner_src, common_src,
  include_directories: worker_inc,
  dependencies: threads)

# jobctl: drives the job runner locally, without a scheduler
jobctl = executable('jobctl', 'src/worker/tools/jobctl.c', runner_src,
  include_directories: worker_inc,
  dependencies: threads)

# programs for the demo and for trying the cluster by hand: build/examples/<name>
subdir('examples')

# job-runner smoke tests: build/worker-tests/<name>, run with `meson test -C build`
subdir('src/worker/tests')
