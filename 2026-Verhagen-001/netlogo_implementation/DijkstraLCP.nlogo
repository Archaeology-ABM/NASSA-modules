extensions [ nw gis array ]

breed [ nodes node ]
undirected-link-breed [ edges edge ]

globals [ raster src dst lcp graph-built? heap-key heap-val heap-n ]
patches-own [ cost passable? acc-cost prev closed? ]    ; cost < 0 = barrier
edges-own   [ weight ]

to setup
  clear-all
  import-continuous-raster
  gis:apply-raster raster cost

  ask patches [
    if not ((cost <= 0) or (cost >= 0)) [ set cost -1 ]   ; NoData (NaN) becomes a barrier
    set passable? (cost >= 0)
  ]
  paint-cost
  set graph-built? false
end

to go
  set src patch random(gis:width-of raster - 1) random(gis:height-of raster - 1)      ; can be replaced with any patches of interest
  set dst patch random(gis:width-of raster - 1) random(gis:height-of raster - 1)

 ifelse method = "nw extension" [
    if not graph-built? [ build-graph ] ; the graph only needs building once per cost surface
    set lcp least-cost-path-nw src dst
    ask patch-set lcp [ set pcolor red ]
    print least-cost-nw src dst
    ; the full surface is not computed here: accumulate-cost-nw was slower than the
    ; patch-only surface in the benchmark; use "patch only" for surfaces
    ask patches [ set acc-cost 1e30 ]
  ]
  [
    ifelse method = "patch A*" [
      set lcp least-cost-path-astar src dst   ; stops at dst: partial surface
      ask patch-set lcp [ set pcolor pink ]
      print [ acc-cost ] of dst
    ]
    [
      accumulate-cost src
      set lcp path-from-surface dst
      print [ acc-cost ] of dst
    ]
  ]

  ifelse method = "nw extension" [ paint-cost ] [ paint-acc-cost ]
  ask patch-set lcp [ set pcolor blue ]
  ; benchmark
  ; compare-astar
  ; compare-methods
end

;; IMPORT CONTINUOUS RASTER
;; ------------------------------------------------------------------
;; Loads a raster dataset containing continuous numeric values (e.g.
;; elevation or cost surfaces). The NetLogo world is resized to match
;; the raster dimensions, and each patch corresponds to one raster cell.
;;
;; Replace the file path below with the location of your own .asc file

to import-continuous-raster
  set raster gis:load-dataset "./tobler_cost.asc"

  gis:set-world-envelope (gis:envelope-of raster)

  resize-world 0 (gis:width-of raster - 1) 0 (gis:height-of raster - 1)
  set-patch-size 1
end

;; ---------------------------------------------------------------------
;; Shared cost of one step between neighbouring patches p and q
;; (distance * mean of the two cells' costs). Both methods use this, so they stay consistent.
;; ---------------------------------------------------------------------

to-report move-weight [ p q ]
  report ([ distance q ] of p) * (([ cost ] of p + [ cost ] of q) / 2)
end

;; ---------------------------------------------------------------------
;; 1. Patch-only version: Dijkstra with a binary heap (lazy deletion)
;; Unreachable patches keep acc-cost = 1e30.
;; ---------------------------------------------------------------------

to accumulate-cost [ src-patch ]
  ask patches [ set acc-cost 1e30  set prev nobody ]
  ask src-patch [ set acc-cost 0 ]
  heap-init
  heap-push 0 src-patch

  while [ heap-n > 0 ] [
    let top heap-pop
    let current item 1 top
    if item 0 top <= [ acc-cost ] of current [      ; skip outdated heap entries
      ask current [
        let base acc-cost
        let c cost
        ask neighbors with [ passable? ] [
          let new-cost base + (distance myself) * ((c + cost) / 2)
          if new-cost < acc-cost [
            set acc-cost new-cost
            set prev myself
            heap-push new-cost self
          ]
        ]
      ]
    ]
  ]
end

to-report path-from-surface [ dst-patch ]
  if [ acc-cost ] of dst-patch >= 1e30 [ report [] ]
  report path-to-source dst-patch
end

to-report path-to-source [ p ]
  let path (list p)
  while [ [ prev ] of p != nobody ] [
    set p [ prev ] of p
    set path fput p path
  ]
  report path
end

;; A* from src-patch to dst-patch (patch only). The search stops when dst-patch is reached, so
;; acc-cost is only filled for the patches explored (the others keep 1e30).
;; Heuristic: octile distance (length of the shortest 8-connected route on an empty grid) times
;; the lowest cost in the raster. It never overestimates, so the route is a least-cost path.
to-report least-cost-path-astar [ src-patch dst-patch ]
  let min-cost min [ cost ] of patches with [ passable? ]
  let dst-x [ pxcor ] of dst-patch
  let dst-y [ pycor ] of dst-patch
  let diag-extra (sqrt 2) - 1
  ask patches [ set acc-cost 1e30  set prev nobody  set closed? false ]
  ask src-patch [ set acc-cost 0 ]
  heap-init
  heap-push 0 src-patch

  while [ heap-n > 0 ] [
    let current item 1 heap-pop
    if not [ closed? ] of current [           ; skip outdated heap entries
      ask current [ set closed? true ]
      if current = dst-patch [ report path-to-source dst-patch ]
      ask current [
        let base acc-cost
        let c cost
        ask neighbors with [ passable? and not closed? ] [
          let new-cost base + (distance myself) * ((c + cost) / 2)
          if new-cost < acc-cost [
            set acc-cost new-cost
            set prev myself
            let d-x abs (pxcor - dst-x)
            let d-y abs (pycor - dst-y)
            heap-push (new-cost + min-cost * ((max (list d-x d-y)) + diag-extra * (min (list d-x d-y)))) self
          ]
        ]
      ]
    ]
  ]
  report []                                   ; no route found
end

;; --- binary min-heap (array extension): keys = costs, values = patches ---

to heap-init
  ; each directed patch-to-patch move can add at most one entry, so 8 per patch is enough
  let cap 8 * count patches + 1
  set heap-key array:from-list n-values cap [ 0 ]
  set heap-val array:from-list n-values cap [ 0 ]
  set heap-n 0
end

to heap-push [ k v ]
  let i heap-n
  set heap-n heap-n + 1
  let sifting? true
  while [ sifting? and i > 0 ] [
    let parent floor ((i - 1) / 2)
    ifelse array:item heap-key parent > k [
      array:set heap-key i array:item heap-key parent
      array:set heap-val i array:item heap-val parent
      set i parent
    ]
    [ set sifting? false ]
  ]
  array:set heap-key i k
  array:set heap-val i v
end

to-report heap-pop      ; reports (list key value) of the cheapest entry
  let top-k array:item heap-key 0
  let top-v array:item heap-val 0
  set heap-n heap-n - 1
  if heap-n > 0 [
    let k array:item heap-key heap-n
    let v array:item heap-val heap-n
    let i 0
    let sifting? true
    while [ sifting? ] [
      let child 2 * i + 1
      ifelse child >= heap-n
      [ set sifting? false ]
      [
        if child + 1 < heap-n and array:item heap-key (child + 1) < array:item heap-key child [
          set child child + 1
        ]
        ifelse array:item heap-key child < k [
          array:set heap-key i array:item heap-key child
          array:set heap-val i array:item heap-val child
          set i child
        ]
        [ set sifting? false ]
      ]
    ]
    array:set heap-key i k
    array:set heap-val i v
  ]
  report (list top-k top-v)
end

;; ---------------------------------------------------------------------
;; 2. nw version
;; ---------------------------------------------------------------------

;; Build the graph once from the cost surface (rebuild only if cost changes)
to build-graph
  ask nodes [ die ]                          ; links die with their nodes

  ask patches with [ passable? ] [
    sprout-nodes 1 [ set hidden? true ]
  ]

  ; link each node to its neighbours; "who >" makes every pair be created once
  ; and the weight is set at creation, so no second pass over all edges is needed
  ask nodes [
    let me self
    ask (nodes-on neighbors) with [ who > [ who ] of me ] [
      create-edge-with me [
        set hidden? true
        set weight move-weight ([ patch-here ] of end1) ([ patch-here ] of end2)
      ]
    ]
  ]

  nw:set-context nodes edges
  set graph-built? true
end

;; Least-cost path between two patches (list of patches, source to destination)
to-report least-cost-path-nw [ src-patch dst-patch ]
  let a one-of nodes-on src-patch
  let b one-of nodes-on dst-patch
  if a = nobody or b = nobody [ report [] ]     ; source or destination is a barrier

  let route [ nw:turtles-on-weighted-path-to b weight ] of a
  if not is-list? route [ report [] ]           ; no path
  report map [ n -> [ patch-here ] of n ] route
end

;; Total cost of that path (false if unreachable)
to-report least-cost-nw [ src-patch dst-patch ]
  let a one-of nodes-on src-patch
  let b one-of nodes-on dst-patch
  if a = nobody or b = nobody [ report false ]
  report [ nw:weighted-distance-to b weight ] of a
end

;; Accumulated cost surface from one source; unreachable patches keep 1e30,
;; the same convention as the patch-only version.
;; NOTE: this makes one nw query per node. On a 750 x 676 raster it took about 47 s after the path
;; query, far less than one search per node would need, so the extension appears to reuse the
;; shortest-path tree for a given source (this is not stated in its documentation).
to accumulate-cost-nw [ src-patch ]
  let a one-of nodes-on src-patch
  ask patches [ set acc-cost 1e30 ]
  if a = nobody [ stop ]
  ask nodes [
    let d [ nw:weighted-distance-to myself weight ] of a
    if is-number? d [ ask patch-here [ set acc-cost d ] ]   ; false = unreachable
  ]
end

;; ---------------------------------------------------------------------
;; Display and checks
;; ---------------------------------------------------------------------

to paint-cost
  let cells patches with [ passable? ]
  let lo min [ cost ] of cells      ; computed once, not once per patch
  let hi max [ cost ] of cells
  ask cells [ set pcolor scale-color red cost lo hi ]
  ask patches with [ not passable? ] [ set pcolor black ]
end

to paint-acc-cost
  let reached patches with [ acc-cost < 1e30 ]
  if not any? reached [ stop ]
  let lo min [ acc-cost ] of reached
  let hi max [ acc-cost ] of reached
  ask reached [ set pcolor scale-color green acc-cost lo hi ]
  ask patches with [ acc-cost >= 1e30 ] [ set pcolor black ]
end

;; Times the main steps of each method on the current raster (results in the Command Center)
to benchmark
  let s patch random(gis:width-of raster - 1) random(gis:height-of raster - 1)      ; can be replaced with any patches of interest
  let d patch random(gis:width-of raster - 1) random(gis:height-of raster - 1)
  reset-timer
  accumulate-cost s
  print (word "patch-only, full surface:        " timer " s")
  reset-timer
  let p least-cost-path-astar s d
  print (word "patch A*, one path:               " timer " s")
  reset-timer
  build-graph
  print (word "nw, build-graph (once):          " timer " s")
  reset-timer
  let r least-cost-path-nw s d
  print (word "nw, one path query:              " timer " s")
  reset-timer
  accumulate-cost-nw s
  print (word "nw, full surface (one query/node): " timer " s")
end

;; Runs both methods from the same source and prints the largest difference
;; between the two accumulated cost surfaces (should be ~0)
;; Checks that A* and Dijkstra give the same path cost for the same source and destination
to compare-astar
  let s patch random(gis:width-of raster - 1) random(gis:height-of raster - 1)      ; can be replaced with any patches of interest
  let d patch random(gis:width-of raster - 1) random(gis:height-of raster - 1)
  accumulate-cost s
  let dijkstra-cost [ acc-cost ] of d
  let route least-cost-path-astar s d
  print (word "Dijkstra: " dijkstra-cost "   A*: " [ acc-cost ] of d)
end

to compare-methods
  if not graph-built? [ build-graph ]
  let s patch random(gis:width-of raster - 1) random(gis:height-of raster - 1)      ; can be replaced with any patches of interest
  accumulate-cost s
  let patch-costs map [ p -> [ acc-cost ] of p ] sort patches
  accumulate-cost-nw s
  let nw-costs map [ p -> [ acc-cost ] of p ] sort patches
  print (max (map [ [ a b ] -> abs (a - b) ] patch-costs nw-costs))
end
@#$#@#$#@
GRAPHICS-WINDOW
195
16
953
701
-1
-1
1.0
1
10
1
1
1
0
0
0
1
0
749
0
675
0
0
1
ticks
30.0

BUTTON
17
15
91
48
NIL
setup
NIL
1
T
OBSERVER
NIL
NIL
NIL
NIL
1

BUTTON
104
16
167
49
NIL
go
NIL
1
T
OBSERVER
NIL
NIL
NIL
NIL
1

CHOOSER
25
64
163
109
method
method
"patch only" "patch A*" "nw extension"
2

@#$#@#$#@
## WHAT IS IT?

(a general understanding of what the model is trying to show or explain)

## HOW IT WORKS

(what rules the agents use to create the overall behavior of the model)

## HOW TO USE IT

(how to use the model, including a description of each of the items in the Interface tab)

## THINGS TO NOTICE

(suggested things for the user to notice while running the model)

## THINGS TO TRY

(suggested things for the user to try to do (move sliders, switches, etc.) with the model)

## EXTENDING THE MODEL

(suggested things to add or change in the Code tab to make the model more complicated, detailed, accurate, etc.)

## NETLOGO FEATURES

(interesting or unusual features of NetLogo that the model uses, particularly in the Code tab; or where workarounds were needed for missing features)

## RELATED MODELS

(models in the NetLogo Models Library and elsewhere which are of related interest)

## CREDITS AND REFERENCES

(a reference to the model's URL on the web if it has one, as well as any other necessary credits, citations, and links)
@#$#@#$#@
default
true
0
Polygon -7500403 true true 150 5 40 250 150 205 260 250

airplane
true
0
Polygon -7500403 true true 150 0 135 15 120 60 120 105 15 165 15 195 120 180 135 240 105 270 120 285 150 270 180 285 210 270 165 240 180 180 285 195 285 165 180 105 180 60 165 15

arrow
true
0
Polygon -7500403 true true 150 0 0 150 105 150 105 293 195 293 195 150 300 150

box
false
0
Polygon -7500403 true true 150 285 285 225 285 75 150 135
Polygon -7500403 true true 150 135 15 75 150 15 285 75
Polygon -7500403 true true 15 75 15 225 150 285 150 135
Line -16777216 false 150 285 150 135
Line -16777216 false 150 135 15 75
Line -16777216 false 150 135 285 75

bug
true
0
Circle -7500403 true true 96 182 108
Circle -7500403 true true 110 127 80
Circle -7500403 true true 110 75 80
Line -7500403 true 150 100 80 30
Line -7500403 true 150 100 220 30

butterfly
true
0
Polygon -7500403 true true 150 165 209 199 225 225 225 255 195 270 165 255 150 240
Polygon -7500403 true true 150 165 89 198 75 225 75 255 105 270 135 255 150 240
Polygon -7500403 true true 139 148 100 105 55 90 25 90 10 105 10 135 25 180 40 195 85 194 139 163
Polygon -7500403 true true 162 150 200 105 245 90 275 90 290 105 290 135 275 180 260 195 215 195 162 165
Polygon -16777216 true false 150 255 135 225 120 150 135 120 150 105 165 120 180 150 165 225
Circle -16777216 true false 135 90 30
Line -16777216 false 150 105 195 60
Line -16777216 false 150 105 105 60

car
false
0
Polygon -7500403 true true 300 180 279 164 261 144 240 135 226 132 213 106 203 84 185 63 159 50 135 50 75 60 0 150 0 165 0 225 300 225 300 180
Circle -16777216 true false 180 180 90
Circle -16777216 true false 30 180 90
Polygon -16777216 true false 162 80 132 78 134 135 209 135 194 105 189 96 180 89
Circle -7500403 true true 47 195 58
Circle -7500403 true true 195 195 58

circle
false
0
Circle -7500403 true true 0 0 300

circle 2
false
0
Circle -7500403 true true 0 0 300
Circle -16777216 true false 30 30 240

cow
false
0
Polygon -7500403 true true 200 193 197 249 179 249 177 196 166 187 140 189 93 191 78 179 72 211 49 209 48 181 37 149 25 120 25 89 45 72 103 84 179 75 198 76 252 64 272 81 293 103 285 121 255 121 242 118 224 167
Polygon -7500403 true true 73 210 86 251 62 249 48 208
Polygon -7500403 true true 25 114 16 195 9 204 23 213 25 200 39 123

cylinder
false
0
Circle -7500403 true true 0 0 300

dot
false
0
Circle -7500403 true true 90 90 120

face happy
false
0
Circle -7500403 true true 8 8 285
Circle -16777216 true false 60 75 60
Circle -16777216 true false 180 75 60
Polygon -16777216 true false 150 255 90 239 62 213 47 191 67 179 90 203 109 218 150 225 192 218 210 203 227 181 251 194 236 217 212 240

face neutral
false
0
Circle -7500403 true true 8 7 285
Circle -16777216 true false 60 75 60
Circle -16777216 true false 180 75 60
Rectangle -16777216 true false 60 195 240 225

face sad
false
0
Circle -7500403 true true 8 8 285
Circle -16777216 true false 60 75 60
Circle -16777216 true false 180 75 60
Polygon -16777216 true false 150 168 90 184 62 210 47 232 67 244 90 220 109 205 150 198 192 205 210 220 227 242 251 229 236 206 212 183

fish
false
0
Polygon -1 true false 44 131 21 87 15 86 0 120 15 150 0 180 13 214 20 212 45 166
Polygon -1 true false 135 195 119 235 95 218 76 210 46 204 60 165
Polygon -1 true false 75 45 83 77 71 103 86 114 166 78 135 60
Polygon -7500403 true true 30 136 151 77 226 81 280 119 292 146 292 160 287 170 270 195 195 210 151 212 30 166
Circle -16777216 true false 215 106 30

flag
false
0
Rectangle -7500403 true true 60 15 75 300
Polygon -7500403 true true 90 150 270 90 90 30
Line -7500403 true 75 135 90 135
Line -7500403 true 75 45 90 45

flower
false
0
Polygon -10899396 true false 135 120 165 165 180 210 180 240 150 300 165 300 195 240 195 195 165 135
Circle -7500403 true true 85 132 38
Circle -7500403 true true 130 147 38
Circle -7500403 true true 192 85 38
Circle -7500403 true true 85 40 38
Circle -7500403 true true 177 40 38
Circle -7500403 true true 177 132 38
Circle -7500403 true true 70 85 38
Circle -7500403 true true 130 25 38
Circle -7500403 true true 96 51 108
Circle -16777216 true false 113 68 74
Polygon -10899396 true false 189 233 219 188 249 173 279 188 234 218
Polygon -10899396 true false 180 255 150 210 105 210 75 240 135 240

house
false
0
Rectangle -7500403 true true 45 120 255 285
Rectangle -16777216 true false 120 210 180 285
Polygon -7500403 true true 15 120 150 15 285 120
Line -16777216 false 30 120 270 120

leaf
false
0
Polygon -7500403 true true 150 210 135 195 120 210 60 210 30 195 60 180 60 165 15 135 30 120 15 105 40 104 45 90 60 90 90 105 105 120 120 120 105 60 120 60 135 30 150 15 165 30 180 60 195 60 180 120 195 120 210 105 240 90 255 90 263 104 285 105 270 120 285 135 240 165 240 180 270 195 240 210 180 210 165 195
Polygon -7500403 true true 135 195 135 240 120 255 105 255 105 285 135 285 165 240 165 195

line
true
0
Line -7500403 true 150 0 150 300

line half
true
0
Line -7500403 true 150 0 150 150

pentagon
false
0
Polygon -7500403 true true 150 15 15 120 60 285 240 285 285 120

person
false
0
Circle -7500403 true true 110 5 80
Polygon -7500403 true true 105 90 120 195 90 285 105 300 135 300 150 225 165 300 195 300 210 285 180 195 195 90
Rectangle -7500403 true true 127 79 172 94
Polygon -7500403 true true 195 90 240 150 225 180 165 105
Polygon -7500403 true true 105 90 60 150 75 180 135 105

plant
false
0
Rectangle -7500403 true true 135 90 165 300
Polygon -7500403 true true 135 255 90 210 45 195 75 255 135 285
Polygon -7500403 true true 165 255 210 210 255 195 225 255 165 285
Polygon -7500403 true true 135 180 90 135 45 120 75 180 135 210
Polygon -7500403 true true 165 180 165 210 225 180 255 120 210 135
Polygon -7500403 true true 135 105 90 60 45 45 75 105 135 135
Polygon -7500403 true true 165 105 165 135 225 105 255 45 210 60
Polygon -7500403 true true 135 90 120 45 150 15 180 45 165 90

sheep
false
15
Circle -1 true true 203 65 88
Circle -1 true true 70 65 162
Circle -1 true true 150 105 120
Polygon -7500403 true false 218 120 240 165 255 165 278 120
Circle -7500403 true false 214 72 67
Rectangle -1 true true 164 223 179 298
Polygon -1 true true 45 285 30 285 30 240 15 195 45 210
Circle -1 true true 3 83 150
Rectangle -1 true true 65 221 80 296
Polygon -1 true true 195 285 210 285 210 240 240 210 195 210
Polygon -7500403 true false 276 85 285 105 302 99 294 83
Polygon -7500403 true false 219 85 210 105 193 99 201 83

square
false
0
Rectangle -7500403 true true 30 30 270 270

square 2
false
0
Rectangle -7500403 true true 30 30 270 270
Rectangle -16777216 true false 60 60 240 240

star
false
0
Polygon -7500403 true true 151 1 185 108 298 108 207 175 242 282 151 216 59 282 94 175 3 108 116 108

target
false
0
Circle -7500403 true true 0 0 300
Circle -16777216 true false 30 30 240
Circle -7500403 true true 60 60 180
Circle -16777216 true false 90 90 120
Circle -7500403 true true 120 120 60

tree
false
0
Circle -7500403 true true 118 3 94
Rectangle -6459832 true false 120 195 180 300
Circle -7500403 true true 65 21 108
Circle -7500403 true true 116 41 127
Circle -7500403 true true 45 90 120
Circle -7500403 true true 104 74 152

triangle
false
0
Polygon -7500403 true true 150 30 15 255 285 255

triangle 2
false
0
Polygon -7500403 true true 150 30 15 255 285 255
Polygon -16777216 true false 151 99 225 223 75 224

truck
false
0
Rectangle -7500403 true true 4 45 195 187
Polygon -7500403 true true 296 193 296 150 259 134 244 104 208 104 207 194
Rectangle -1 true false 195 60 195 105
Polygon -16777216 true false 238 112 252 141 219 141 218 112
Circle -16777216 true false 234 174 42
Rectangle -7500403 true true 181 185 214 194
Circle -16777216 true false 144 174 42
Circle -16777216 true false 24 174 42
Circle -7500403 false true 24 174 42
Circle -7500403 false true 144 174 42
Circle -7500403 false true 234 174 42

turtle
true
0
Polygon -10899396 true false 215 204 240 233 246 254 228 266 215 252 193 210
Polygon -10899396 true false 195 90 225 75 245 75 260 89 269 108 261 124 240 105 225 105 210 105
Polygon -10899396 true false 105 90 75 75 55 75 40 89 31 108 39 124 60 105 75 105 90 105
Polygon -10899396 true false 132 85 134 64 107 51 108 17 150 2 192 18 192 52 169 65 172 87
Polygon -10899396 true false 85 204 60 233 54 254 72 266 85 252 107 210
Polygon -7500403 true true 119 75 179 75 209 101 224 135 220 225 175 261 128 261 81 224 74 135 88 99

wheel
false
0
Circle -7500403 true true 3 3 294
Circle -16777216 true false 30 30 240
Line -7500403 true 150 285 150 15
Line -7500403 true 15 150 285 150
Circle -7500403 true true 120 120 60
Line -7500403 true 216 40 79 269
Line -7500403 true 40 84 269 221
Line -7500403 true 40 216 269 79
Line -7500403 true 84 40 221 269

wolf
false
0
Polygon -16777216 true false 253 133 245 131 245 133
Polygon -7500403 true true 2 194 13 197 30 191 38 193 38 205 20 226 20 257 27 265 38 266 40 260 31 253 31 230 60 206 68 198 75 209 66 228 65 243 82 261 84 268 100 267 103 261 77 239 79 231 100 207 98 196 119 201 143 202 160 195 166 210 172 213 173 238 167 251 160 248 154 265 169 264 178 247 186 240 198 260 200 271 217 271 219 262 207 258 195 230 192 198 210 184 227 164 242 144 259 145 284 151 277 141 293 140 299 134 297 127 273 119 270 105
Polygon -7500403 true true -1 195 14 180 36 166 40 153 53 140 82 131 134 133 159 126 188 115 227 108 236 102 238 98 268 86 269 92 281 87 269 103 269 113

x
false
0
Polygon -7500403 true true 270 75 225 30 30 225 75 270
Polygon -7500403 true true 30 75 75 30 270 225 225 270
@#$#@#$#@
NetLogo 6.4.0
@#$#@#$#@
@#$#@#$#@
@#$#@#$#@
@#$#@#$#@
@#$#@#$#@
default
0.0
-0.2 0 0.0 1.0
0.0 1 1.0 0.0
0.2 0 0.0 1.0
link direction
true
0
Line -7500403 true 150 150 90 180
Line -7500403 true 150 150 210 180
@#$#@#$#@
0
@#$#@#$#@
