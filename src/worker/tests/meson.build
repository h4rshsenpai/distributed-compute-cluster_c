# Small programs that misbehave on purpose. Built at -O0 so the compiler
# keeps the deliberate crashes (NULL write, divide by zero).
test_progs = ['hello', 'infinite_loop', 'sleeper', 'memleak', 'segfault',
              'fpe', 'exit_code', 'escape', 'forker']
test_bins = []
foreach p : test_progs
  test_bins += executable(p, 'progs' / p + '.c',
    c_args: ['-O0'],
    override_options: ['c_std=gnu11', 'warning_level=0'])
endforeach

test('worker-smoke', files('run_tests.sh'),
  args: [jobctl, meson.current_build_dir()],
  depends: test_bins,
  timeout: 120)
