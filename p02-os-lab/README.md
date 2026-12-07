# P02 · OS introduction, kernels and process lifecycle

The course lab (`starter/`) run on my laptop: a parent starts a child process, the child waits for Enter, writes a synthetic file and exits with code 7; the parent waits and reports it.

```bash
python3 -u ./starter/parent.py
python3 -u ./starter/fork_exec_wait.py
```

- [Worksheet.md](Worksheet.md): my evidence (PIDs, `ps` output, lifecycle, fork/exec/wait vs CreateProcess, the EXIT_CODE change) and the runtime ADR.
- [output/child-result.txt](output/child-result.txt): the file written by my last normal run.
