# Running on a smaller PC (32 GB of RAM, 8 GB card)

Aimed at a PC like: Intel i7-12700, 32 GB DDR5, NVIDIA RTX 3070 (8 GB).
**This preset has not been measured on such a PC yet.** The numbers below are
estimates from the README's 7900 XTX measurements. Please replace them with
your own.

## Start it

```powershell
scripts\play.ps1 -Exe <your copy's executable> -LowSpec -More @{VICTORY_PANEL='1'}
```

`-LowSpec` sets:

| What | Why |
|---|---|
| `--console series-s` | The title gets 7.6 GB of console memory instead of 13.5 GB and renders at 1080p output (FidelityFX from about 720p). Chosen for memory: 37 GB peak RAM on the 7900 XTX PC, the lowest measured, against 42 GB for Series X at 1080p. Series X at 1080p was faster there, though (40/43 ms standing/walking against 43/64 ms), so compare both (see below). |
| `VICTORY_PORT_CONSTANTS/DESCRIPTORS/CBV/GUARD/JOURNAL=1` | Renderer patches 1, 2, 5, 6 and 7, the set the README's best numbers were measured with (45 ms a frame, against 57-75 ms in the same scene before the patches). |
| `VICTORY_RESIDENCY=1` | Host-memory budgets. With 32 GB of RAM or less they switch to a smaller PC's: texture prefetch is capped, idle staging and scratch memory are freed under pressure, and only 128 MiB of scratch is kept instead of 1 GiB. |
| `VICTORY_RIPE_BLOCKS=6` | Makes 384 MiB of texture blocks ahead instead of 768 MiB. Don't set it to 0, which brought back device losses. |

In the code, empty texture blocks kept on cards with a budget under 16 GiB
are capped at an eighth of the budget (about 900 MiB on an 8 GB card)
instead of 4 GiB. Cards with 16 GiB or more behave as before.

Ray tracing stays off: it cost the 7900 XTX half its frame rate and needs
more VRAM than 8 GB.

## What to expect

- **The CPU sets the floor.** The single submitting thread takes about 40 ms
  a frame on an i9-12900K, and an i7-12700's P-cores run about the same
  speed. So about 22 fps is the ceiling on any card.
- **The card.** The 7900 XTX needed about 36 ms of card time a frame. A 3070
  has roughly half its raster speed. On the Series S profile, estimate
  60 to 75 ms, about 13 to 16 fps, so 15 fps is on the edge.
- **Memory is the bigger risk.** The README measured 30 GB of private memory,
  37 GB peak, and 10.5 GB of VRAM. On 32 GB / 8 GB that means paging,
  hitches and possibly out-of-memory errors. Before you start:
  - close the browser and launchers;
  - set a page file of at least 32 GB on an NVMe drive (System → About →
    Advanced system settings → Performance → Advanced → Virtual memory);
  - leave Windows' hardware-accelerated GPU scheduling on.
- **NVIDIA has not been tested by this fork.** Several fixes were measured
  only on AMD, and comments in the code note behavior that is AMD-specific
  (for example, raw loads past a view don't fault there). Device losses,
  black textures or flicker that don't happen on AMD are possible. Try
  `-Safe` first if anything is wrong.

## If it's still under 15 fps

In order of likely gain:

1. `-Console series-x -More @{VICTORY_OUTPUT='1920x1080'}`: Series X at 1080p
   output. It was faster on the 7900 XTX, especially walking, but needs about
   5 GB more RAM. Whether that pays off on 32 GB is what to measure.
2. `-More @{VICTORY_OUTPUT='1280x720'}`: a smaller output size. It is
   documented for the Series X profile, so try it with `-Console series-x`
   too and compare. It was not measured on Series S.
3. Run `victory shaders` and `victory warm --used` before playing, so
   pipelines aren't built mid-game (the first run of a build stutters).

Read the numbers from the panel (`VICTORY_PANEL=1`, F3 toggles it) after a
couple of minutes in the same street the README used.
