#lang racket

;; Session persistence: the no-hidden-state rule.
;;
;; A session is a plain, human-readable .rktd script:
;;   (vortigaunt-session VERSION MODEL HISTORY FORMS)
;; Chat history is a jsexpr list; forms are the Racket expressions the
;; harness has evaluated in itself (filled by @eval in Phase 2). Replaying
;; history restores the transcript; replaying forms rebuilds program state.

(provide (struct-out vsession)
         session-path
         save-session!
         load-session)

(struct vsession (version model history forms) #:transparent)

(define session-version 1)

(define (session-path)
  (or (getenv "VORTIGUANT_SESSION")
      (path->string (build-path (current-directory) "session.rktd"))))

(define (save-session! s [path (session-path)])
  (with-output-to-file path
    (λ ()
      (write (list 'vortigaunt-session
                   session-version
                   (vsession-model s)
                   (vsession-history s)
                   (vsession-forms s))))
    #:exists 'replace)
  path)

(define (load-session [path (session-path)])
  (with-handlers ([exn:fail? (λ (_) #f)])
    (define data (with-input-from-file path read))
    (match data
      [(list 'vortigaunt-session (== session-version)
             ;; model may be #f when the harness was saved unconfigured
             (? (λ (m) (or (string? m) (not m))) model)
             (? list? history)
             (? list? forms))
       (vsession session-version model history forms)]
      ;; any other shape is simply no session — not a crash
      [_ #f])))

(module+ test
  (require rackunit)

  (define path (make-temporary-file "vort-session-~a.rktd"))

  ;; round trip through a temp file
  (define s (vsession 1 "test-model"
                      (list (hasheq 'role "user" 'content "hello")
                            (hasheq 'role "assistant" 'content "greetings"))
                      (list "(define x 42)")))
  (check-false (load-session path)) ; missing file is honest #f
  (void (save-session! s path))
  (define s2 (load-session path))
  (check-true (vsession? s2))
  (check-equal? (vsession-model s2) "test-model")
  (check-equal? (vsession-history s2) (vsession-history s))
  (check-equal? (vsession-forms s2) (vsession-forms s))

  ;; corruption reads as no session, never a crash
  (with-output-to-file path #:exists 'replace
    (λ () (displayln "(not-a-session 99)")))
  (check-false (load-session path))
  (with-output-to-file path #:exists 'replace
    (λ () (displayln "(vortigaunt-session 2 \"m\" \"not a list\" '())")))
  (check-false (load-session path))

  ;; the file is plain text a human can read
  (define text (with-input-from-file path port->string))
  (check-true (string-contains? text "vortigaunt-session"))

  ;; model #f is a legitimate unconfigured session (regression: a bare
  ;; raise on non-string model crashed startup on every relaunch)
  (with-output-to-file path #:exists 'replace
    (λ () (displayln "(vortigaunt-session 1 #f () ())")))
  (define s3 (load-session path))
  (check-true (vsession? s3))
  (check-equal? (vsession-model s3) #f)

  (delete-file path))
