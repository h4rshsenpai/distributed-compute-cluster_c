# Sample jobs: build/examples/<name>
examples = ['counter', 'exit3', 'forkbomb', 'hello', 'hold', 'leak', 'long',
            'medium', 'nap', 'quick', 'segv', 'spin']
foreach e : examples
  executable(e, e + '.c', override_options: ['c_std=gnu11'])
endforeach
