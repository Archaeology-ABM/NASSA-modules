# Design details

## Purpose

Given a raster of costs, the module computes the accumulated cost of travelling from a source cell to every other cell (a cost-distance surface) and the least-cost path from the source to a destination.

## Cost model

Each raster cell holds a cost per unit distance. The cost of moving between two neighbouring cells p and q is

    step cost = distance(p, q) * (cost(p) + cost(q)) / 2

with distance measured between cell centres in patch units (1 for orthogonal and sqrt(2) for diagonal moves). Movement is 8-connected. Cells with `cost < 0` are barriers, and NoData (NaN) cells are converted to `-1` on loading. The world does not wrap, so paths cannot cross the edges.

Costs are isotropic and non-negative, which is what Dijkstra's algorithm requires.

## Implementation 1: patch only

`accumulate-cost` runs Dijkstra's algorithm from a source patch.
- Every patch has an accumulated cost (`acc-cost`, initially 1e30) and a predecessor (`prev`).
- The frontier is a binary min-heap held in two arrays (array extension): costs and patches. When a cheaper route to a patch is found, a new entry is pushed and the old entry stays in the heap. Outdated entries are skipped when popped (lazy deletion).
- Each directed patch-to-patch move is relaxed at most once, so the arrays are sized at 8 entries per patch.
- The search continues until the heap is empty, so the result is the full cost-distance surface. The least-cost path to any destination is read from the `prev` pointers (`path-from-surface`).

## Implementation 2: patch A*

`least-cost-path-astar` uses the same step costs and heap as implementation 1, but orders the heap by `cost so far + heuristic` and stops when the destination is taken from the heap.
- Heuristic: the octile distance to the destination (the length of the shortest 8-connected route on an empty grid) multiplied by the lowest cost value in the raster. Every real step costs at least that much per unit distance, so the heuristic never overestimates and is consistent, and the path found is a least-cost path with the same cost as Dijkstra's.
- The heuristic is only informative when the lowest cost is well above zero. With a lowest cost of zero it reduces to Dijkstra's algorithm with early exit.
- Patches are marked `closed?` when taken from the heap, and outdated heap entries are skipped.
- Only a partial `acc-cost` surface is produced (the explored patches).

## Implementation 3: nw extension

- `build-graph` creates one node per passable patch and one undirected link per pair of neighbouring passable patches. The link `weight` is the step cost. The graph is built once after `setup` and has to be rebuilt only when the cost surface changes.
- `least-cost-path-nw` and `least-cost-nw` use `nw:turtles-on-weighted-path-to` and `nw:weighted-distance-to`.
- `accumulate-cost-nw` queries the weighted distance from the source node to every node and writes the result to the patches. Unreachable patches get 1e30, the same convention as the patch-only method. The nw extension has no primitive that returns weighted distances to all nodes at once, so this makes one query per node. The timings below suggest that the extension reuses the shortest-path tree for a given source, although its documentation does not say so, and `go` does not call this procedure.
- The graph has roughly 4 links per cell with 8-connectivity, so memory use grows quickly with raster size.

## Verification

`compare-methods` runs both methods from the same source and prints the largest absolute difference between the two accumulated-cost surfaces. It should be zero or negligible (floating-point rounding).

## Limitations

- Costs are isotropic. Slope-dependent walking costs, where uphill and downhill differ, would need directed links and a cost function per move.
- Source and destination are set in the `go` procedure and need editing to change.
- Relative performance of the two methods should be measured on the user's own raster with the `benchmark` procedure.

## Benchmark

Single run on a 750 x 676 cell raster (about 507,000 patches):

| Step | Time |
| --- | --- |
| patch-only, full cost-distance surface | 16.8 s |
| patch A\*, one path | 5.354 s |
| nw, `build-graph` (once) | 134.0 s |
| nw, one path query | 18.3 s |
| nw, full surface (one query per node, after the path query) | 33.1 s |

On this raster the patch-only method was clearly faster: it gave the full surface in 16.8 s, while nw needed about 168 s (graph build plus one path query) for a single path. These are single timings, so they include warm-up and display effects, and they will differ between machines and rasters.
- Large rasters are limited by NetLogo's memory and speed, as each cell is a patch and, in the nw method, also a turtle with links.
