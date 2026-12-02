#lang racket

;; BDF bitmap-font engine for Vortigaunt's 1-bit display.
;;
;; Parses the vendored Unicode BDFs recovered from Genera 8.5 (see
;; assets/fonts/PROVENANCE.md) and blits one-bit glyph bitmaps with
;; racket/draw. No outline rasterizer, no anti-aliasing: pixels come
;; straight from the recovered FONT arrays.

(require racket/draw
         racket/runtime-path
         racket/string)

(provide (struct-out glyph)
         (struct-out bdf-font)
         load-bdf-font
         font-for
         font-glyph
         glyph-pixel
         glyph-bitmap
         text-width
         text-normalize
         wrap-text
         draw-string!
         bitmap-dark-rows)

;; ---------- data ----------

;; rows: list of raw bit-words (MSB-leftmost across the full byte row,
;; padding at the low end), one per bitmap row, top to bottom.
(struct glyph (code xoff yoff advance bb-w bb-h rows) #:transparent)
(struct bdf-font (name glyphs ascent descent fallback) #:transparent)

;; ---------- parsing ----------

(define (hex->word s)
  (string->number (string-trim s) 16))

(define (field line)
  ;; second token of a BDF keyword line
  (second (string-split (string-trim line))))

(define (parse-glyph in)
  ;; in is positioned right after a STARTCHAR line; consumes through ENDCHAR
  (let loop ([code #f] [advance 0] [bb-w 0] [bb-h 0] [xoff 0] [yoff 0] [rows '()])
    (define line (string-trim (read-line in 'any)))
    (cond
      [(eof-object? line) (error 'parse-bdf "EOF inside a glyph")]
      [(string-prefix? line "ENDCHAR")
       (glyph code xoff yoff advance bb-w bb-h (reverse rows))]
      [(string-prefix? line "ENCODING")
       (loop (string->number (field line)) advance bb-w bb-h xoff yoff rows)]
      [(string-prefix? line "DWIDTH")
       (loop code (string->number (field line)) bb-w bb-h xoff yoff rows)]
      [(string-prefix? line "BBX")
       (match-define (list w h x y) (map string->number (rest (string-split (string-trim line)))))
       (loop code advance w h x y rows)]
      [(string-prefix? line "BITMAP")
       ;; read bb-h hex rows
       (let row-loop ([n bb-h] [rs '()])
         (if (zero? n)
             (loop code advance bb-w bb-h xoff yoff rs)
             (row-loop (sub1 n) (cons (hex->word (string-trim (read-line in 'any))) rs))))]
      [else (loop code advance bb-w bb-h xoff yoff rows)])))

(define (parse-bdf in)
  (define name (box "unnamed"))
  (define ascent (box 0))
  (define descent (box 0))
  (define glyphs (make-hash))
  (let loop ()
    (define line (and (peek-char in) (string-trim (read-line in 'any))))
    (cond
      [(or (eof-object? line) (string-prefix? (or line "") "ENDFONT"))
       (bdf-font (unbox name) glyphs (unbox ascent) (unbox descent) #f)]
      [(string-prefix? line "FONT ")
       (set-box! name (substring line 5))
       (loop)]
      [(string-prefix? line "FONT_ASCENT")
       (set-box! ascent (string->number (field line)))
       (loop)]
      [(string-prefix? line "FONT_DESCENT")
       (set-box! descent (string->number (field line)))
       (loop)]
      [(string-prefix? line "STARTCHAR")
       (define g (parse-glyph in))
       (when (and (glyph-code g) (>= (glyph-code g) 0) (positive? (glyph-bb-w g)))
         (hash-set! glyphs (glyph-code g) g))
       (loop)]
      [else (loop)])))

(define (load-bdf-font path)
  (define f
    (call-with-input-file path
      (λ (in) (parse-bdf in))))
  (struct-copy bdf-font f [fallback (make-fallback-glyph f)]))

;; ---------- fallback (missing glyph) ----------

(define (make-fallback-glyph f)
  ;; hollow box filling the ascent, sitting on the baseline
  (define w 6)
  (define h (max 1 (bdf-font-ascent f)))
  (define (mid-row) (+ 1 (arithmetic-shift 1 (sub1 w))))  ; cols 0 and w-1
  (define rows
    (append (list (sub1 (arithmetic-shift 1 w)))          ; full row
            (build-list (max 0 (- h 2)) (λ (_) (mid-row)))
            (if (> h 1) (list (sub1 (arithmetic-shift 1 w))) '())))
  (glyph -1 0 0 8 w h rows))

;; ---------- access ----------

(define (font-glyph fnt ch)
  (hash-ref (bdf-font-glyphs fnt) (char->integer ch)
            (λ () (bdf-font-fallback fnt))))

(define (bytes-per-row g)
  (quotient (+ (glyph-bb-w g) 7) 8))

;; column col (0 = leftmost) of row row within the glyph bitmap
(define (glyph-pixel g col row)
  (= 1 (bitwise-and 1
                    (arithmetic-shift (list-ref (glyph-rows g) row)
                                      (- col (sub1 (* 8 (bytes-per-row g))))))))

;; ---------- text metrics ----------

(define (text-width fnt str)
  (for/sum ([ch (in-string str)])
    (glyph-advance (font-glyph fnt ch))))

;; normalize punctuation the recovered fonts lack onto their ASCII shapes
(define (text-normalize s)
  (for/fold ([s s])
            ([p (in-list
                 '((#px"[’‘‛]" . "'")
                   (#px"[“”„‟]" . "\"")
                   (#px"[–—]" . "-")
                   (#px"…" . "...")
                   (#px"[\u00A0\u2007\u202F]" . " ")
                   (#px"•·" . "*")))])
    (regexp-replace* (car p) s (cdr p))))

;; ---------- wrapping ----------

(define (hard-break fnt w max-w)
  ;; split a too-long word into pieces that each fit max-w
  (define n (string-length w))
  (let loop ([start 0] [lines '()])
    (if (>= start n)
        (reverse lines)
        (let find ([end start])
          (cond
            [(= end n)
             (loop n (cons (substring w start end) lines))]
            [(> (text-width fnt (substring w start (add1 end))) max-w)
             (if (= end start)
                 ;; single char wider than the line: emit it anyway
                 (loop (add1 start) (cons (substring w start (add1 start)) lines))
                 (loop end (cons (substring w start end) lines)))]
            [else (find (add1 end))])))))

(define (wrap-paragraph fnt para max-w)
  (cond
    [(string=? para "") (list "")]
    [else
     (define words (filter (λ (w) (not (string=? w ""))) (regexp-split #rx" +" para)))
     (let loop ([words words] [lines '()] [current ""])
       (cond
         [(null? words)
          (reverse (if (non-empty-string? current) (cons current lines) lines))]
         [(string=? current "")
          (cond
            [(<= (text-width fnt (car words)) max-w)
             (loop (cdr words) lines (car words))]
            [else
             (match-define (cons head tail) (hard-break fnt (car words) max-w))
             ;; head may itself be multi-piece; hard-break returns pieces each ≤ max-w
             (define pieces (hard-break fnt (car words) max-w))
             (loop (cdr words) (append (reverse (cdr pieces)) lines) (car pieces))])]
         [(<= (text-width fnt (string-append current " " (car words))) max-w)
          (loop (cdr words) lines (string-append current " " (car words)))]
         [else
          (loop words (cons current lines) "")]))]))

(define (wrap-text fnt str max-w)
  (apply append
         (for/list ([para (in-list (regexp-split #rx"\n" (text-normalize str)))])
           (wrap-paragraph fnt para max-w))))

;; ---------- blitting ----------

(define glyph-cache (make-weak-hash))

(define (make-glyph-bitmap g ink)
  (define bm (make-object bitmap% (max 1 (glyph-bb-w g)) (max 1 (glyph-bb-h g)) #f))
  (define dc (make-object bitmap-dc% bm))
  (send dc set-pen ink 1 'solid)
  (send dc set-brush ink 'solid)
  (when (and (positive? (glyph-bb-w g)) (positive? (glyph-bb-h g)))
    (for ([row (in-range (glyph-bb-h g))])
      (for ([col (in-range (glyph-bb-w g))]
            #:when (glyph-pixel g col row))
        (send dc draw-point col row))))
  (send dc set-bitmap #f)
  bm)

(define (glyph-bitmap g [ink "black"])
  (hash-ref! glyph-cache (cons g ink) (λ () (make-glyph-bitmap g ink))))

(define (draw-glyph! dc fnt ch x baseline [ink "black"])
  (define g (font-glyph fnt ch))
  (when (and (positive? (glyph-bb-w g)) (positive? (glyph-bb-h g)))
    (send dc draw-bitmap (glyph-bitmap g ink)
          (+ x (glyph-xoff g))
          (- baseline (glyph-yoff g) (glyph-bb-h g))))
  (+ x (glyph-advance g)))

;; draws str with baseline at y; returns the x past the last glyph
(define (draw-string! dc fnt str x baseline [ink "black"])
  (for/fold ([x x])
            ([ch (in-string str)])
    (draw-glyph! dc fnt ch x baseline ink)))

;; ---------- test helper ----------

;; returns a list of rows; each row a list of booleans (dark?)
(define (bitmap-dark-rows bm)
  (define w (send bm get-width))
  (define h (send bm get-height))
  (define buf (make-bytes (* 4 w h)))
  (define dc (make-object bitmap-dc% bm))
  (send dc get-argb-pixels 0 0 w h buf)
  (send dc set-bitmap #f)
  (for/list ([y (in-range h)])
    (for/list ([x (in-range w)])
      (< (bytes-ref buf (+ 1 (* 4 (+ (* y w) x)))) 128))))

;; ---------- vendored fonts ----------

(define-runtime-path font-directory (build-path ".." "assets" "fonts"))

(define font-table (make-weak-hash))

(define (font-for name)
  (unless (member name '(cptfont cptfontb cptfonti hl12 hl12b))
    (error 'font-for "unknown vendored font: ~a" name))
  (hash-ref! font-table name
             (λ () (load-bdf-font (build-path font-directory (format "~a.bdf" name))))))

(module+ test
  (require rackunit)

  (define f (font-for 'cptfont))
  (check-equal? (bdf-font-ascent f) 10)
  (check-equal? (bdf-font-descent f) 2)

  (define a (hash-ref (bdf-font-glyphs f) 65))
  (check-equal? (glyph-advance a) 8)
  (check-equal? (glyph-bb-w a) 6)
  (check-equal? (glyph-bb-h a) 9)
  ;; hard-coded from the vendored BDF: rows of 'A' (78 84 84 84 FC 84 84 84 84)
  (check-equal? (glyph-rows a) (list 120 132 132 132 252 132 132 132 132))
  (check-equal? (glyph-pixel a 0 0) #f)   ; .####.
  (check-equal? (glyph-pixel a 1 0) #t)
  (check-equal? (glyph-pixel a 5 0) #f)
  (check-equal? (glyph-pixel a 0 1) #t)   ; #....#
  (check-equal? (glyph-pixel a 5 1) #t)
  (check-equal? (glyph-pixel a 1 1) #f)

  (check-equal? (text-width f "A") 8)
  (check-equal? (text-width f "AA") 16)

  ;; rendering "A" onto a white tile reproduces the BDF rows exactly
  (define bm (make-object bitmap% 10 14 #f))
  (define dc (make-object bitmap-dc% bm))
  (send dc set-background "white")
  (send dc clear)
  (void (draw-string! dc f "A" 0 10))
  (send dc set-bitmap #f)
  (define rows (bitmap-dark-rows bm))
  ;; glyph lands at x=1 (xoff), top row y=1 (baseline 10, yoff 0, height 9)
  (for ([i (in-range 9)])
    (check-equal? (take (drop (list-ref rows (+ 1 i)) 1) 6)
                  (for/list ([col (in-range 6)]) (glyph-pixel a col i))
                  (format "row ~a of rendered A" i)))

  ;; fallback for a char the font lacks
  (define fb (font-glyph f #\中))
  (check-equal? (glyph-advance fb) 8)
  (check-equal? (text-width f "中") 8)

  ;; wrapping
  (define lines (wrap-text f "the quick brown fox" 40))
  (check-true (and (pair? lines) (foldl (λ (l acc) (and acc (<= (text-width f l) 40))) #t lines)))
  (check-equal? (wrap-text f "one two\nthree" 400) (list "one two" "three"))
  (check-equal? (wrap-text f "" 100) (list ""))
  (check-true (pair? (wrap-text f (make-string 40 #\x) 30))) ; hard break
  )
