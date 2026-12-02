#lang racket

;; Bayer 8x8 ordered dithering to one bit.
;;
;; Pure deterministic pixel mapping: luminance > threshold => ink.
;; The threshold comes from the classic recursive Bayer matrix, so
;; a 50% grey always renders as the era-correct checkerboard.

(require racket/draw)

(provide bayer-matrix
         bayer-threshold
         make-test-bitmap
         bayer-dither
         bitmap-dark-rows)

;; ---------- matrix ----------

;; classic recursive Bayer: B(2n) interleaves rows of the four scaled
;; quadrants (0,2 / 3,1) so ranks 0..2n-1 each appear exactly once
(define bayer-matrix
  (let ()
    (define (bayer k)
      (if (= k 1)
          '((0))
          (let ([p (bayer (quotient k 2))])
            (define (q f) (for/list ([r p]) (for/list ([v r]) (+ (* 4 v) f))))
            (define n (length p))
            (define top (for/list ([i (in-range n)]) (append (list-ref (q 0) i) (list-ref (q 2) i))))
            (define bot (for/list ([i (in-range n)]) (append (list-ref (q 3) i) (list-ref (q 1) i))))
            (append top bot))))
    (bayer 8)))

(define (bayer-threshold x y)
  ;; monotone threshold fraction in (0,1) for pixel (x,y)
  (/ (+ 0.5 (list-ref (list-ref bayer-matrix (modulo y 8)) (modulo x 8))) 64))

;; ---------- dithering ----------

(define (luminance a r g b)
  ;; a is respected minimally: transparent pixels render as white
  (if (< a 128)
      255
      (+ (* 0.299 r) (* 0.587 g) (* 0.114 b))))

(define (bitmap-argb bm)
  (define w (send bm get-width))
  (define h (send bm get-height))
  (define buf (make-bytes (* 4 w h)))
  (define dc (make-object bitmap-dc% bm))
  (send dc get-argb-pixels 0 0 w h buf)
  (send dc set-bitmap #f)
  (values w h buf))

;; src: any bitmap%. returns a new black-on-white bitmap, every pixel on or off.
(define (bayer-dither src)
  (define-values (w h buf) (bitmap-argb src))
  (define out (make-object bitmap% w h #f))
  (define dc (make-object bitmap-dc% out))
  (send dc set-background "white")
  (send dc clear)
  (send dc set-pen "black" 1 'solid)
  (send dc set-brush "black" 'solid)
  (for ([y (in-range h)])
    (for ([x (in-range w)]
          #:when (< (luminance (bytes-ref buf (* 4 (+ (* y w) x)))
                               (bytes-ref buf (+ 1 (* 4 (+ (* y w) x))))
                               (bytes-ref buf (+ 2 (* 4 (+ (* y w) x))))
                               (bytes-ref buf (+ 3 (* 4 (+ (* y w) x)))))
                    (* 255 (bayer-threshold x y))))
      (send dc draw-point x y)))
  (send dc set-bitmap #f)
  out)

;; ---------- helpers (shared with tests and gui) ----------

;; build a solid-color test bitmap without needing file fixtures
(define (make-test-bitmap w h color)
  (define bm (make-object bitmap% w h #f))
  (define dc (make-object bitmap-dc% bm))
  (send dc set-background color)
  (send dc clear)
  (send dc set-bitmap #f)
  bm)

;; returns a list of rows; each row a list of booleans (dark?)
(define (bitmap-dark-rows bm)
  (define-values (w h buf) (bitmap-argb bm))
  (for/list ([y (in-range h)])
    (for/list ([x (in-range w)])
      (< (bytes-ref buf (+ 1 (* 4 (+ (* y w) x)))) 128))))

(module+ test
  (require rackunit)

  ;; matrix sanity: 8x8, ranks 0..63 each exactly once
  (check-equal? (length bayer-matrix) 8)
  (check-true (andmap (λ (r) (= (length r) 8)) bayer-matrix))
  (check-equal? (sort (flatten bayer-matrix) <) (range 64))

  ;; threshold is monotone per (x,y) and bounded
  (check-true (for/and ([y 8]) (for/and ([x 8])
                (let ([t (bayer-threshold x y)])
                  (and (< 0 t) (< t 1))))))

  ;; white stays white, black stays black
  (define white-bm (make-test-bitmap 16 16 "white"))
  (check-false (ormap (λ (r) (ormap (λ (p) p) r)) (bitmap-dark-rows (bayer-dither white-bm))))
  (define black-bm (make-test-bitmap 16 16 "black"))
  (check-true (andmap (λ (r) (andmap (λ (p) p) r)) (bitmap-dark-rows (bayer-dither black-bm))))

  ;; 50% grey becomes the checkerboard: on iff matrix rank >= 32,
  ;; so exactly half of each 8x8 tile is ink; corners are deterministic
  (define grey-bm (make-test-bitmap 8 8 (make-object color% 128 128 128)))
  (define drows (bitmap-dark-rows (bayer-dither grey-bm)))
  (check-equal? (count (λ (p) p) (flatten drows)) 32)
  (check-equal? (list-ref (list-ref drows 0) 0) #f)  ; rank 0 tile position: light
  (check-equal? (list-ref (list-ref drows 7) 0) #t)  ; rank 63 tile position: ink

  ;; determinism: same input, same output, bit for bit
  (check-equal? (bitmap-dark-rows (bayer-dither grey-bm)) drows)
  )
