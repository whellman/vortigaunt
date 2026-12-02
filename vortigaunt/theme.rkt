#lang racket

;; The monochrome theme: one bit, no gloss.
;;
;; White ground, black ink, thick black borders. Grey is stipple — a
;; checkered bitmap tiled over secondary regions, in the Genera manner.
;; Nothing here touches racket/gui; canvases consume these primitives.

(require racket/draw)

(provide theme-ink
         theme-ground
         border-width
         stipple-tile
         fill-stipple!
         draw-border!)

(define theme-ink "black")
(define theme-ground "white")
(define border-width 2)

;; ---------- stipple ----------

;; a 4x4 tile with the classic 50% checker pattern
(define stipple-tile
  (let ()
    (define bm (make-object bitmap% 4 4 #f))
    (define dc (make-object bitmap-dc% bm))
    (send dc set-pen theme-ink 1 'solid)
    (send dc set-brush theme-ink 'solid)
    (for* ([x (in-range 4)] [y (in-range 4)]
           #:when (= 1 (modulo (+ x y) 2)))
      (send dc draw-point x y))
    (send dc set-bitmap #f)
    bm))

;; tile the stipple pattern over a region (callers clear the ground first)
(define (fill-stipple! dc x y w h)
  (when (and (> w 0) (> h 0))
    (for ([ty (in-range y (+ y h) 4)])
      (for ([tx (in-range x (+ x w) 4)])
        (send dc draw-bitmap stipple-tile tx ty)))))

;; ---------- borders ----------

;; Genera-style frame: thick black outline, drawn inside the given extent
(define (draw-border! dc w h [width border-width])
  (define pen (make-object pen% theme-ink width 'solid))
  (send dc set-pen pen)
  (send dc set-brush (make-object brush% theme-ground 'transparent))
  (define half (quotient width 2))
  (send dc draw-rectangle half half (- w width) (- h width)))
