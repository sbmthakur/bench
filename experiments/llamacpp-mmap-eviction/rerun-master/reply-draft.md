<!-- posted 2026-12-08 to ggml-org/llama.cpp#33970 -->

retested on master (3b602ce5b, has #34101 and #34106) with the same command and `repro.py prompts --n 60`, sorry for the delay @ggerganov. it matches what @ServeurpersoCom said.

with the default `--cache-ram` the server's memory still grows by the same amount per prompt as before (MemAvailable 25.8 -> 21.1 GiB over 18 prompts, vs 25.8 -> 21.3 over 19 on b12973), and page cache refaults stayed above 30 MiB/s for a minute by prompt 18, so i stopped it there. with `--cache-ram 4096` all 60 prompts finished in under 4 minutes and memory levels off at about 22 GiB. so on this machine it's the 8 GiB default budget, and a smaller `--cache-ram` fixes it. fine with it staying closed.

_Written with Claude_
