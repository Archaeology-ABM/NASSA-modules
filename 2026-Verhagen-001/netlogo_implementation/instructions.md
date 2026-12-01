# Instructions

## Requirements

- NetLogo 6.4.0 (the model was saved in this version).
- Extensions bundled with NetLogo: `nw`, `gis` and `array`.

## Input data

Put the cost raster in the `input` folder (next to `DijkstraLCP.nlogo`) as `tobler_cost.asc`, in ESRI ASCII grid format. The model reads it with the relative path `./input//tobler_cost.asc`.
- The raster is read using the `import-continuous-raster` procedure; be aware that the NetLogo `gis` extension will not accept all real-world projections
- The raster values are used directly as costs per unit distance. Negative values and NoData cells are barriers.

## Running the model

1. Open `DijkstraLCP.nlogo`.
2. Choose a `method` in the chooser: "patch only" (full cost-distance surface and path), "patch A*" (path only, stops at the destination) or "nw extension" (path only). Run `benchmark` on your raster to compare them.
3. Click `setup`. This loads the raster, converts NoData to barriers and shades the patches by cost.
4. Click `go`. The model:
   - computes the least-cost path from the source patch to the destination patch;
   - prints the total cost of the path to the Command Center;
   - with "patch only", shades patches by accumulated cost (green); with "patch A*", shades only the patches the search explored; with "nw extension", shades them by cost (red) because no surface is computed;
   - draws the least-cost path in blue. Unreachable patches and barriers are black.
5. To use other locations, edit `src` and `dst` in the `go` procedure (for example `set src one-of patches`).

## Useful procedures

| Procedure | Description |
| --- | --- |
| `accumulate-cost [ src-patch ]` | Full cost-distance surface from a patch (patch-only), stored in `acc-cost` |
| `path-from-surface [ dst-patch ]` | Least-cost path to any patch after `accumulate-cost`, as a list of patches |
| `least-cost-path-astar [ src dst ]` | A* least-cost path (patch only); stops at `dst`, so `acc-cost` is only filled for explored patches |
| `build-graph` | Builds the nw graph (done automatically in `go` when needed) |
| `least-cost-path-nw [ src dst ]` | Least-cost path using the nw extension |
| `least-cost-nw [ src dst ]` | Total path cost using the nw extension |
| `accumulate-cost-nw [ src-patch ]` | Cost-distance surface using the nw extension |
| `benchmark` | Prints the time taken by the patch-only surface, the nw graph build, one nw path query and the nw surface |
| `compare-astar` | Prints the Dijkstra and A* path costs for the same source and destination (should be equal) |
| `compare-methods` | Prints the largest difference between the two methods' surfaces |

## Notes

- After changing the raster or running `setup` again, the graph is rebuilt automatically the next time `go` is run with the nw method.
- Unreachable patches have `acc-cost = 1e30` in both methods.
- The `output/` folder is for example results (for instance a CSV with the path coordinates).
