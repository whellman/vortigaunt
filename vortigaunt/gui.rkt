#lang racket

;; Vortigaunt's GUI: a Genera-flavored coding-assistant console.
;;
;; Everything inside the frame is custom-drawn on our own canvases in
;; recovered CPTFONT/HL12 strikes: black-on-white, one bit, no gloss.
;; The transcript and status are paint-only; the input line owns caret
;; and editing logic. Chat runs on a background thread and reaches the
;; UI only through queue-callback; the tool loop is capped at 8 rounds.

(require racket/gui/base
         racket/string
         "font.rkt"
         "theme.rkt"
         "llm.rkt"
         "session.rkt"
         "tools.rkt")

(provide start)

;; ---------- fonts ----------

(define body-font (font-for 'cptfont))    ; assistant + input
(define user-font (font-for 'cptfontb))   ; user messages
(define tool-font (font-for 'cptfonti))   ; tool I/O
(define label-font (font-for 'hl12b))     ; block labels
(define status-font (font-for 'hl12))     ; status line

(define (line-height f)
  (+ (bdf-font-ascent f) (bdf-font-descent f) 2))

;; ---------- state ----------

(struct block (kind text) #:transparent) ; kind: 'user 'assistant 'tool 'system
(struct tline (font kind text) #:transparent)

(define *blocks* '())
(define *history* '())
(define *config* (config-from-env))
(define *busy?* #f)
(define *scroll-up* 0)      ; pixels scrolled back from the bottom
(define *vp-h* 0)           ; last painted transcript viewport height
(define *ui* (make-hasheq))
(define *done-sem* (make-semaphore 0))

;; ---------- transcript model ----------

(define (block-label k)
  (case k [(user) "USER"] [(assistant) "VORTIGAUNT"] [(tool) "TOOL"] [else "SYSTEM"]))

(define (block-font k)
  (case k [(user) user-font] [(tool) tool-font] [else body-font]))

(define (layout-lines width)
  (apply append
         (for/list ([b (in-list *blocks*)])
           (define f (block-font (block-kind b)))
           (cons (tline label-font (block-kind b) (block-label (block-kind b)))
                 (for/list ([ln (in-list (wrap-text f (block-text b) (- width 12)))])
                   (tline f (block-kind b) ln))))))

(define (append-block! kind text)
  (set! *blocks* (append *blocks* (list (block kind text))))
  (set! *scroll-up* 0) ; follow
  (refresh-transcript!))

(define (history-append! msg)
  (set! *history* (append *history* (list msg))))

(define (refresh-transcript!)
  (define c (hash-ref *ui* 'transcript))
  (when c (send c refresh)))

(define (refresh-input!)
  (define c (hash-ref *ui* 'input))
  (when c (send c refresh)))

(define (refresh-status!)
  (define c (hash-ref *ui* 'status))
  (when c (send c refresh)))

;; ---------- transcript painting ----------

(define (paint-transcript! dc)
  (define-values (w h) (send dc get-size))
  (define cw (inexact->exact (floor w)))
  (define ch (inexact->exact (floor h)))
  (set! *vp-h* ch)
  (send dc set-background theme-ground)
  (send dc clear)
  (define lines (layout-lines (- cw 16)))
  (define heights (for/list ([l (in-list lines)]) (line-height (tline-font l))))
  (define total (+ 12 (foldl + 0 heights)))
  (define max-scroll (max 0 (- total ch)))
  (set! *scroll-up* (min *scroll-up* max-scroll))
  (define offset (- max-scroll *scroll-up*))
  (let loop ([ls lines] [hs heights] [y 12])
    (unless (null? ls)
      (define lh (car hs))
      (when (and (> (+ y lh) offset) (< y (+ offset ch)))
        (define l (car ls))
        (draw-string! dc (tline-font l) (tline-text l)
                      8 (+ y (bdf-font-ascent (tline-font l)) (- offset))))
      (loop (cdr ls) (cdr hs) (+ y lh))))
  (draw-border! dc cw ch 2))

(define (handle-scroll! dy)
  ;; dy: positive = wheel up (scroll content back), negative = wheel down (follow)
  (unless (zero? dy)
    (set! *scroll-up* (max 0 (+ *scroll-up* (* dy 3 (line-height body-font)))))
    (refresh-transcript!)))

(define transcript-canvas%
  (class canvas%
    (define/override (on-paint)
      (paint-transcript! (send this get-dc)))
    (define/override (on-scroll se)
      ;; scroll-event% carries wheel motion as an event type (verified
      ;; against this build: get-direction is orientation only)
      (case (send se get-event-type)
        [(line-up) (handle-scroll! 1)]
        [(line-down) (handle-scroll! -1)]
        [(page-up) (handle-scroll! 3)]
        [(page-down) (handle-scroll! -3)]
        [else (void)]))
    (define/override (on-event me)
      (when (send me button-down? 'left)
        (send (hash-ref *ui* 'input) focus)))
    (super-new)))

;; ---------- input line ----------

(define *in-buffer* "")
(define *in-caret* 0) ; char index into *in-buffer*
(define *caret-on* #t)

(define (paint-input! dc)
  (define-values (w h) (send dc get-size))
  (define cw (inexact->exact (floor w)))
  (define ch (inexact->exact (floor h)))
  (send dc set-background theme-ground)
  (send dc clear)
  (define f body-font)
  (define y0 (- ch (bdf-font-descent f) 3)) ; baseline
  (define px (draw-string! dc f "> " 6 y0))
  ;; show the tail of the buffer that fits
  (define shown
    (let tail ([s *in-buffer*])
      (if (and (> (text-width f s) (- cw px 8)) (> (string-length s) 0))
          (tail (substring s 1))
          s)))
  (draw-string! dc f shown px y0)
  ;; block caret
  (define dropped (- (string-length *in-buffer*) (string-length shown)))
  (define ci (max 0 (- *in-caret* dropped)))
  (define cell-ch (if (< ci (string-length shown)) (string-ref shown ci) #\space))
  (define caret-x (+ px (text-width f (if (>= ci (string-length shown))
                                          shown
                                          (substring shown 0 ci)))))
  (define cell-w (glyph-advance (font-glyph f cell-ch)))
  (send dc set-pen theme-ink 1 'solid)
  (send dc set-brush theme-ink 'solid)
  (when *caret-on*
    (send dc draw-rectangle caret-x (- y0 (bdf-font-ascent f))
          cell-w (+ (bdf-font-ascent f) (bdf-font-descent f)))
    (unless (char=? cell-ch #\space)
      (draw-string! dc f (string cell-ch) caret-x y0 theme-ground)))
  (draw-border! dc cw ch 2))

(define input-canvas%
  (class canvas%
    (define/override (on-paint)
      (paint-input! (send this get-dc)))
    (define/override (on-char e)
      (handle-input-char e))
    (define/override (on-event me)
      (when (send me button-down? 'left) (send this focus))
      (when (send me button-down? 'middle) (paste-clipboard!)))
    (super-new)))

(define (handle-input-char e)
  ;; key events: graphic keys arrive as chars, special keys as symbols
  (define kc (send e get-key-code))
  (define n (string-length *in-buffer*))
  (cond
    [(or (eq? kc #\return) (eq? kc #\newline)) (submit!)]
    [(eq? kc #\backspace)
     (when (> *in-caret* 0)
       (set! *in-buffer* (string-append (substring *in-buffer* 0 (sub1 *in-caret*))
                                        (substring *in-buffer* *in-caret*)))
       (set! *in-caret* (sub1 *in-caret*))
       (refresh-input!))]
    [(or (eq? kc #\rubout) (eq? kc 'rubout))
     (when (< *in-caret* n)
       (set! *in-buffer* (string-append (substring *in-buffer* 0 *in-caret*)
                                        (substring *in-buffer* (add1 *in-caret*))))
       (refresh-input!))]
    [(eq? kc 'left)
     (set! *in-caret* (max 0 (sub1 *in-caret*))) (refresh-input!)]
    [(eq? kc 'right)
     (set! *in-caret* (min n (add1 *in-caret*))) (refresh-input!)]
    [(eq? kc 'home)
     (set! *in-caret* 0) (refresh-input!)]
    [(eq? kc 'end)
     (set! *in-caret* n) (refresh-input!)]
    [(eq? kc #\u0016) (paste-clipboard!)] ; Ctrl-V (must write #\u0016: `#\x16` reads as TWO datums — #\x and 16 — making the eq? call 3-argument and crashing on every plain keypress)
    [(and (char? kc) (char>=? kc #\space))
     (set! *in-buffer* (string-append (substring *in-buffer* 0 *in-caret*)
                                      (string kc)
                                      (substring *in-buffer* *in-caret*)))
     (set! *in-caret* (add1 *in-caret*))
     (refresh-input!)]))

(define (paste-clipboard!)
  ;; clipboard<%> requires an exact-integer timestamp
  (define s (send the-clipboard get-clipboard-string (current-milliseconds)))
  (when (string? s)
    (define clean (regexp-replace* #rx"[\r\n]+" s " "))
    (set! *in-buffer* (string-append (substring *in-buffer* 0 *in-caret*)
                                     clean
                                     (substring *in-buffer* *in-caret*)))
    (set! *in-caret* (+ *in-caret* (string-length clean)))
    (refresh-input!)))

;; ---------- status line ----------

(define (paint-status! dc)
  (define-values (w h) (send dc get-size))
  (define cw (inexact->exact (floor w)))
  (define ch (inexact->exact (floor h)))
  (send dc set-background theme-ground)
  (send dc clear)
  (define f status-font)
  (define model-name (or (llm-config-model *config*) "unset"))
  (define text (string-append "VORTIGAUNT 0.1  MODEL:" model-name
                              (if *busy?* "  BUSY" "  IDLE")))
  ;; trim from the right if it does not fit
  (let trim ([s text])
    (cond
      [(or (<= (text-width f s) (- cw 12)) (string=? s ""))
       (draw-string! dc f s 6 (+ (quotient (- ch (line-height f)) 2) (bdf-font-ascent f)))]
      [else (trim (substring s 0 (sub1 (string-length s))))]))
  (draw-border! dc cw ch 1))

(define status-canvas%
  (class canvas%
    (define/override (on-paint)
      (paint-status! (send this get-dc)))
    (super-new)))

;; ---------- the turn loop ----------

(define (truncate-str s n)
  (if (> (string-length s) n)
      (string-append (substring s 0 n) "...")
      s))

(define (turn-done!)
  (set! *busy?* #f)
  (refresh-status!))

(define (submit!)
  (define text (string-trim *in-buffer*))
  (set! *in-buffer* "")
  (set! *in-caret* 0)
  (refresh-input!)
  (unless (string=? text "")
    (if *busy?*
        (append-block! 'system "busy - still working on the previous turn")
        (begin
          (append-block! 'user text)
          (history-append! (hasheq 'role "user" 'content text))
          (spawn-turn!)))))

(define (spawn-turn!)
  (define missing (config-missing *config*))
  (cond
    [(pair? missing)
     (append-block!
      'system
      (string-append "not configured: " (string-join missing ", ")
                     " - set the environment variables and restart"))]
    [else
     (set! *busy?* #t)
     (refresh-status!)
     (thread (λ () (run-turn *history*)))]))

(define (run-turn messages)
  (define tools (map tool->jsexpr (all-tools)))
  (let loop ([depth 0] [messages messages])
    (cond
      [(> depth 8)
       (queue-callback
        (λ ()
          (append-block! 'system "tool loop cap (8 rounds) reached - stopping")
          (turn-done!))
        #t)]
      [else
       (define resp (chat! *config* messages tools))
       (cond
         [(llm-err? resp)
          (queue-callback
           (λ ()
             (append-block! 'system (string-append "error: " (truncate-str (llm-err-message resp) 400)))
             (turn-done!))
           #t)]
         [(null? (llm-ok-tool-calls resp))
          (define content (or (llm-ok-content resp) ""))
          (history-append! (hasheq 'role "assistant" 'content content))
          (queue-callback
           (λ ()
             (unless (string=? content "") (append-block! 'assistant content))
             (turn-done!))
           #t)]
         [else
          (define assistant-msg
            (hasheq 'role "assistant" 'content "" 'tool_calls (llm-ok-tool-calls resp)))
          (history-append! assistant-msg)
          (define results (execute-tool-calls (llm-ok-tool-calls resp)))
          (for ([m (in-list results)]) (history-append! m))
          (queue-callback
           (λ ()
             (for ([tc (in-list (llm-ok-tool-calls resp))])
               (define fn (hash-ref tc 'function hasheq))
               (append-block! 'tool
                              (string-append "@"
                                             (hash-ref fn 'name "?")
                                             " "
                                             (truncate-str (hash-ref fn 'arguments "") 80))))
             (for ([r (in-list results)])
               (append-block! 'tool (truncate-str (hash-ref r 'content) 300)))
             (refresh-status!))
           #t)
          (loop (add1 depth) (append messages (list assistant-msg) results))])])))

;; ---------- session ----------

(define (save-current-session!)
  (with-handlers ([exn:fail? (λ (e) (log-error (format "vortigaunt save failed: ~a" (exn-message e))))])
    (save-session! (vsession 1 (llm-config-model *config*) *history* '()))))

(define (restore-session!)
  (define s (load-session))
  (when s
    (set! *history* (vsession-history s))
    (for ([m (in-list (vsession-history s))])
      (define role (hash-ref m 'role ""))
      (define content (hash-ref m 'content ""))
      (case role
        [("user") (append-block! 'user content)]
        [("assistant")
         (cond
           [(pair? (hash-ref m 'tool_calls '()))
            (append-block! 'assistant "(tool calls)")]
           [(string=? content "") (void)]
           [else (append-block! 'assistant content)])]
        [("tool") (append-block! 'tool (truncate-str content 300))]
        [else (append-block! 'system content)]))
    (append-block! 'system (string-append "session restored from " (session-path)))))

;; ---------- frame ----------

(define app-frame%
  (class frame%
    (define/augment (on-close)
      (save-current-session!)
      (semaphore-post *done-sem*))
    (super-new)))

;; ---------- start ----------

(define (start)
  (define f (new app-frame% [label "VORTIGAUNT"] [min-width 760] [min-height 500]))
  (hash-set! *ui* 'frame f)
  (define vp (new vertical-panel% [parent f] [border 2] [spacing 1]))
  (define tc (new transcript-canvas% [parent vp] [min-height 360]))
  (define ic (new input-canvas% [parent vp] [min-height 34] [stretchable-height #f]))
  (define sc (new status-canvas% [parent vp] [min-height 24] [stretchable-height #f]))
  (hash-set! *ui* 'transcript tc)
  (hash-set! *ui* 'input ic)
  (hash-set! *ui* 'status sc)

  (append-block! 'system "VORTIGAUNT 0.1 - bootstrap console. Type a message; Enter sends. Ctrl-V or middle-click pastes.")
  (restore-session!)
  (define missing (config-missing *config*))
  (when (pair? missing)
    (append-block! 'system
                   (string-append "not configured: " (string-join missing ", ")
                                  " - the console runs, but the model cannot reply until these are set")))

  (start-blink!)
  (send f show #t)
  (send ic focus)
  (yield *done-sem*) ; pump events until the frame closes
  (send f show #f))

(define (start-blink!)
  (new timer%
       [notify-callback
        (λ ()
          (set! *caret-on* (not *caret-on*))
          (refresh-input!))]
       [interval 500]
       [just-once? #f]))

(module+ test
  ;; Headless regression tests: drive the input/scroll logic with synthetic
  ;; events against stub canvases and paint to bitmaps. No window is opened.
  ;; The parent module's state is read-only here, so the tests form one
  ;; continuous key sequence whose intermediate states stay predictable.
  (require rackunit)

  (define refreshes 0)
  (define stub-canvas%
    (class object%
      (super-new)
      (define/public (refresh) (set! refreshes (add1 refreshes)))))
  (hash-set! *ui* 'transcript (new stub-canvas%))
  (hash-set! *ui* 'input (new stub-canvas%))
  (hash-set! *ui* 'status (new stub-canvas%))

  (define (press kc)
    (handle-input-char (new key-event% [key-code kc])))

  ;; regression: plain characters must insert (the #\x16 reader bug made
  ;; every plain keypress a 3-argument eq? crash)
  (check-not-exn (λ () (press #\h)))
  (press #\i)
  (check-equal? *in-buffer* "hi")
  (check-equal? *in-caret* 2)

  ;; editing keys
  (press #\backspace)
  (check-equal? *in-buffer* "h")
  (check-equal? *in-caret* 1)
  (press 'left)
  (check-equal? *in-caret* 0)
  (press 'end)
  (check-equal? *in-caret* 1)
  (press 'home)
  (check-equal? *in-caret* 0)
  (press #\z)
  (check-equal? *in-buffer* "zh")
  (check-equal? *in-caret* 1)
  (press 'end)
  (check-equal? *in-caret* 2)
  (press 'right) ; at the end: no-op
  (check-equal? *in-caret* 2)

  ;; submit on Enter (unconfigured: honest system block, no crash)
  (define blocks-before (length *blocks*))
  (press #\return)
  (check-true (> (length *blocks*) blocks-before))
  (check-equal? *in-buffer* "")
  (check-equal? *in-caret* 0)

  ;; Ctrl-V clause: the char literal itself must not crash the dispatcher
  (check-not-exn (λ () (press #\u0016)))

  ;; scroll handling: up scrolls back, down follows, clamped at zero
  (check-not-exn (λ () (handle-scroll! 1)))
  (check-true (> *scroll-up* 0))
  (define up-val *scroll-up*)
  (handle-scroll! -1)
  (check-true (<= *scroll-up* up-val))
  (handle-scroll! -1)
  (handle-scroll! -1)
  (check-equal? *scroll-up* 0)

  ;; paint paths run headless against bitmap DCs
  (define bm (make-object bitmap% 400 34))
  (define dc (new bitmap-dc% [bitmap bm]))
  (check-not-exn (λ () (paint-input! dc)))
  (check-not-exn (λ () (paint-status! dc)))
  (define bm2 (make-object bitmap% 400 300))
  (define dc2 (new bitmap-dc% [bitmap bm2]))
  (check-not-exn (λ () (paint-transcript! dc2))))
