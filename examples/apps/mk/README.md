# mk: a small build tool

`mk` reads a build file with targets, their inputs and commands, works out the order, and runs what is needed on several
threads. A target is made again only when its commands or the content of its inputs have changed.

```
cypra run main.cyp -f demo/build.mk              make the first target
cypra run main.cyp -f demo/build.mk              a second time: everything is fresh
cypra run main.cyp -f demo/build.mk --plan       what could run at the same time
cypra run main.cyp -f demo/build.mk -k after sorted     go on after a failure
cypra run main.cyp -f demo/build.mk title=X -j 8 all    set a variable, use 8 threads
cypra build main.cyp -o mk                       a standalone program
```

The build file:

```
out = result                    a variable, used as ${out}
${out}/one.up: one.txt          a target and its inputs
    upper                       its commands, indented
!all: ${out}/one.up             "!" marks a phony target: it makes no file and always runs
    echo done
```

Built-in commands are `concat`, `upper`, `count`, `echo` and `fail`; anything else is a shell command.

| File | Content |
|---|---|
| `main.cyp` | command line and output |
| `mk/parser.cyp` | reads the build file, reports errors with line numbers |
| `mk/graph.cyp` | tasks, their order, cycles |
| `mk/cache.cyp` | fingerprints of targets, kept in `.mk-cache.json` |
| `mk/actions.cyp` | the commands |
| `mk/runner.cyp` | worker threads and channels |
| `mk/errors.cyp` | the exceptions |

Tests: `cypra test mk/graph.cyp`, and the same for `mk/parser.cyp` and `mk/runner.cyp`.
