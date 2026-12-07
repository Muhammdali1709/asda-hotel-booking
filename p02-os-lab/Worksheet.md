# P02 individual worksheet — process evidence and runtime ADR

**Name:** Muhammadali Raimjonov **Date:** 7 December 2026 **Operating system:** macOS 26.6.2 (Apple silicon)

**Pair partner:** none, I ran the lab alone **First role:** Operator and Observer **Role swap completed:** no (no partner)

All values below are **observed** on my own laptop unless the line says *supplied*. Python 3.14.5, terminal: zsh in Terminal.

## 1. Before running

1. In one sentence, what is the kernel responsible for in this exercise?

The kernel creates the child process, gives both processes CPU time and private memory, blocks the child while it waits for keyboard input, writes the output file through the filesystem, and tells the parent the child's exit code.

2. Which program is the parent and which is the child? What is each one’s job?

`starter/parent.py` is the parent: it starts `child.py` with the same Python, prints the child PID and waits. `starter/child.py` is the child: it prints its PID/PPID, burns CPU for 0.75 s, waits for Enter, writes `output/child-result.txt` and exits with code 7.

3. Prediction before the first run: What will `wait()` make the parent do?

The parent will stop at `child.wait()` and print nothing more until the child has exited; then it will print "child exit code was 7".

### My execution-boundary diagram

```text
user mode                                  | kernel mode
-------------------------------------------+-----------------------------------------
child.py (Python runtime, working RAM)     |
  bounded_cpu_work(): count += 1           |   (no kernel help: pure CPU + RAM)
  OUTPUT_FILE.write_text(...)              |
     -> Python io library                  |
     -> OS file interface (open/write/close) -> system call -> kernel filesystem
                                           |      -> storage (file on the SSD)
     <- result: bytes written / error  <---+------ return to user mode
```

- CPU: runs the counting loop and the interpreter.
- Working RAM: `iterations`, the strings, the interpreter itself. Released when the process ends.
- Saved file: `output/child-result.txt`. It stays after both processes end.
- The counting loop in `bounded_cpu_work` stays in user mode: it only adds numbers already in memory.

## 2. Evidence while the child waited for input

Command used in a second terminal while the child showed `CHILD: press Enter ...`:
`ps -o pid,ppid,stat,%cpu,vsz,rss,time,comm -p <child>,<parent>`, `ps -M -p <child>` (threads), `lsof -p <child>` (open files).

| Field | Your observation or “unavailable” |
| --- | --- |
| OS and Python versions, observation time | macOS 26.6.2, Python 3.14.5, 7 Dec 2026 18:49:09 (first run) |
| Observed / supplied / simulated | Observed |
| Command/tool used | `ps`, `ps -M`, `lsof` (macOS has no `/proc`) |
| Child PID | 3173 |
| Parent PID or PPID | 3172 (the child printed `PPID=3172`, `ps` agrees) |
| Process name | `Python` (the framework Python.app binary), command line `Python -u .../starter/child.py` |
| CPU value shown (with unit if shown) | `%CPU` 0.3 % at the moment of the sample; `TIME` 0:00.77 (min:sec of CPU used, mostly the 0.75 s loop) |
| Virtual memory value, if your tool exposes it | `VSZ` 435 268 496 KiB (address-space reservation, not real RAM) |
| Working set/RSS (resident memory), if exposed | `RSS` 17 408 KiB (about 17 MB in physical memory) |
| Thread count, if exposed | 1 (`ps -M` shows one row) |
| Handles/open resources, if exposed | 9 rows in `lsof` (stdin/stdout/stderr, the Python binary, libraries, current directory) |
| State/snapshot label, if exposed | `S` = sleeping (macOS `ps` label) |
| Why the child could not continue | `input()` asked for a line on stdin and no line had arrived yet |

Observed versus inferred: I **observed** PID 3173 with PPID 3172, state label `S`, almost no CPU and 0:00.77 of CPU time already used; I **infer** that the child was *blocked* waiting for input and that the parent was also blocked in `wait()`, because the `S` snapshot alone does not show the whole lifecycle.

## 3. Lifecycle for this run

```text
new → ready → running → blocked → ready → running → terminated
```

- Creation evidence (`Popen` or `fork`): parent printed `child PID is 3173`; child printed `PID=3173 PPID=3172`. In the fork demo the parent printed `parent created PID=3207` and the child after exec printed `PID=3207 PPID=3206`.
- Event that made the child wait: `input()` with no line on stdin (running → blocked).
- Event that let the child continue: I pressed Enter, the line arrived (blocked → ready), then the scheduler dispatched it again (ready → running).
- Exit result reported by parent: `PARENT: wait() returned; child exit code was 7.`
- What “reaped by parent” means here: the parent's `wait()` collected the child's exit status, so the kernel could drop the child's last record; before that the dead child would only be an exit record (a zombie), not runnable work.

The parent has its own story: running → blocked in `child.wait()`; the child's exit is the event that makes it ready again; then it runs, prints the code and terminates.

### Windows and POSIX comparison

- `fork()` creates a new process that is a copy of the caller; the parent gets the child PID, the child gets 0. Memory is private (copy-on-write), open files are inherited.
- `exec()` replaces the program inside that same process. Observed in `fork_exec_wait.py`: the forked PID 3207 kept the same PID after `execv` started `child.py`.
- `wait()`/`waitpid()` blocks the parent until the child ends and returns its status: `waited for PID=3207; exit code=7`.
- Windows has no fork. `CreateProcess` creates a new process with its first thread from a program path and startup settings in one call, and returns handles that the parent waits on and closes. Python's `subprocess.Popen` hides both: on Windows it calls `CreateProcess`, on macOS it may use `posix_spawn` or fork+exec. I did not run Windows; the Windows side is from the lesson (supplied).

## 4. Saved synthetic output

- Path you viewed: `p02-os-lab/output/child-result.txt`
- List two labels/values in the file: `child_pid=3226`, `requested_exit_code=7` (the file kept in the repo is from my last normal run, PID 3226 / PPID 3225).
- Why is this safe for the classroom lab? It only writes made-up lab values inside the lab folder; no real bookings, no personal data, no system settings.

## 5. Controlled change

- I changed: `EXIT_CODE`
- New value: 0 (from 7), then put 7 back
- My prediction: the parent will print `child exit code was 0` and will not print the "non-zero is intentional" line; the file will still be written, with `requested_exit_code=0`.
- Visible result: `CHILD: exiting with code 0.` then `PARENT: wait() returned; child exit code was 0.` and nothing else.
- Did the output file agree with the result? Yes: `requested_exit_code=0`, `child_pid=3195`, `parent_pid=3194`. The exit code and the file are two different outputs; changing the code did not delete or change the earlier file content except by writing a new run.
- Limitation: one run on one laptop; it says nothing about speed on other machines.

## 6. Runtime ADR — provisional project runtime

**Title:** Runtime choice for the future course project (hotel booking app from P03)

- **Decision.** Provisional choice: **Dart 3** (one of the six languages the course supports), console app first, HTTP later. C#/.NET stays the course's default alternative.

- **Context and evidence.** The team works on mixed laptops (macOS here, Windows in class). Dart SDK 3.13.7 is installed and `dart --version` works on my laptop; Dart runs the same on Windows, Linux and macOS, and the course gives a Dart tab for every code step. Evidence from today is only that processes, files and waits behave the same for any runtime; it is not a speed test of Dart or .NET.

- **Unknowns to check before committing:** which runtime the teacher will run for marking; whether the PostgreSQL and Redis client packages for Dart are good enough for the later practices; where the app will be deployed.

- **Consequence and trade-off of the provisional choice:** smaller community and fewer enterprise libraries than .NET or Java; if a later practice needs a library Dart lacks, I write more code myself. Reconsider if the course requires one shared language or a Dart package is missing for a required practice.

- **Supporting mini decision:** Why does this parent wait for its child before reporting the synthetic result? Because only after `wait()` returns is the child's exit code known and the file finished; printing earlier would report a result that may not exist yet, and waiting also reaps the child.

## 7. Exit check

- [x] I identified a PID and the parent/child relationship.
- [x] I explained why `input()` causes the child to wait.
- [x] I used an observation or honestly marked a tool unavailable.
- [x] I identified the intentional exit code and synthetic output file.
- [x] I completed the boundary diagram, lifecycle, Windows/POSIX comparison and ADR.
- [x] I explained ready versus blocked and why saved output survives exit.
- [x] I saved this worksheet in the location the teacher specified.

## My individual exit answer

Ready means the process has everything it needs and only waits for a CPU; blocked means it waits for an event, like the child waiting for my Enter. One kernel job is scheduling: it decides which ready process runs on the CPU. When the child exited, its private memory was freed, but `child-result.txt` stayed, because it was written to the filesystem through the kernel and lives on storage, not in the process.

## Raw output of my normal run

```text
PARENT: starting child with this Python runtime: .../Python.framework/Versions/3.14/bin/python3
PARENT: child PID is 3226; waiting for it to exit.
CHILD: started
CHILD: PID=3226 PPID=3225
CHILD: platform=Darwin Python=3.14.5
CHILD: CPU phase for 0.75 seconds...
CHILD: CPU phase complete (17502350 loop iterations).
CHILD: press Enter to continue and write synthetic lab output:
CHILD: wrote synthetic data to output/child-result.txt
CHILD: exiting with code 7.
PARENT: wait() returned; child exit code was 7.
PARENT: non-zero is intentional in this lab; the parent reports it and exits normally.
```

```text
  PID  PPID STAT  %CPU       VSZ    RSS      TIME COMM
 3225  3224 S      0.0 435270304  18544   0:00.02 Python   (parent)
 3226  3225 S      0.4 435268544  17488   0:00.77 Python   (child, waiting at input())
```
