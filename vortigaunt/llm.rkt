#lang racket

;; OpenAI-compatible chat-completions client.
;;
;; Pure shaping (build-request / parse-response) is unit-tested offline with
;; canned payloads; the one impure function is chat!, which speaks net/url.

(require net/url
         json
         racket/port
         racket/string)

(provide (struct-out llm-config)
         (struct-out llm-ok)
         (struct-out llm-err)
         config-from-env
         config-missing
         chat-url
         build-request
         parse-response
         chat!)

;; ---------- config ----------

(struct llm-config (base-url api-key model) #:transparent)

(define (config-from-env)
  (llm-config (or (getenv "VORTIGUANT_BASE_URL") "https://api.openai.com/v1")
              (getenv "VORTIGUANT_API_KEY")
              (getenv "VORTIGUANT_MODEL")))

;; names of required env vars that are not set (honesty for the transcript)
(define (config-missing cfg)
  (append (if (llm-config-api-key cfg) '() '("VORTIGUANT_API_KEY"))
          (if (llm-config-model cfg) '() '("VORTIGUANT_MODEL"))))

(define (chat-url base-url)
  (string-append (string-trim base-url "/") "/chat/completions"))

;; ---------- request shaping ----------

;; messages: jsexpr list (role/content); tools: jsexpr list of function specs
(define (build-request model messages tools)
  (define base (hasheq 'model model 'messages messages))
  (if (pair? tools)
      (hash-set* base 'tools tools 'temperature 0.2)
      base))

;; ---------- response parsing ----------

(struct llm-ok (content tool-calls) #:transparent)
(struct llm-err (message) #:transparent)

(define (parse-response jsexpr)
  (cond
    [(not (hash? jsexpr))
     (llm-err (format "malformed response payload: ~a" jsexpr))]
    [(hash-ref jsexpr 'error #f)
     => (λ (err)
          (llm-err (cond
                     [(hash? err) (format "~a" (hash-ref err 'message err))]
                     [else (format "~a" err)])))]
    [(null? (hash-ref jsexpr 'choices '()))
     (llm-err "response carried no choices")]
    [else
     (define choice (first (hash-ref jsexpr 'choices)))
     (define msg (hash-ref choice 'message hasheq))
     (define content (hash-ref msg 'content #f))
     (llm-ok (if (eq? content 'null) #f content)
             (hash-ref msg 'tool_calls '()))]))

;; ---------- the one impure call ----------

(define (chat! cfg messages tools)
  (with-handlers ([exn:fail? (λ (e) (llm-err (exn-message e)))])
    (define body (jsexpr->bytes
                  (build-request (llm-config-model cfg) messages tools)))
    (define headers
      (list "Content-Type: application/json"
            (string-append "Authorization: Bearer "
                           (or (llm-config-api-key cfg) ""))))
    (define in (post-pure-port (string->url (chat-url (llm-config-base-url cfg)))
                               body headers))
    (define payload (port->bytes in))
    (close-input-port in)
    (define jsexpr (read-json (open-input-bytes payload)))
    (parse-response jsexpr)))

(module+ test
  (require rackunit)

  ;; --- request shaping ---
  (define req (build-request "test-model"
                             (list (hasheq 'role "user" 'content "hi"))
                             '()))
  (check-equal? (hash-ref req 'model) "test-model")
  (check-equal? (hash-ref req 'messages)
                (list (hasheq 'role "user" 'content "hi")))
  (check-false (hash-has-key? req 'tools))
  (check-equal? (hash-has-key? (build-request "m" '() (list (hasheq 'a 1))) 'tools) #t)

  ;; --- parsing: plain content ---
  (define plain (parse-response
                 (string->jsexpr
                  "{\"choices\":[{\"message\":{\"content\":\"hello\"}}]}")))
  (check-true (llm-ok? plain))
  (check-equal? (llm-ok-content plain) "hello")
  (check-equal? (llm-ok-tool-calls plain) '())

  ;; --- parsing: tool calls ---
  (define with-tools
    (parse-response
     (string->jsexpr
      "{\"choices\":[{\"message\":{\"content\":null,\"tool_calls\":[{\"id\":\"c1\",\"function\":{\"name\":\"webfetch\",\"arguments\":\"{\\\"url\\\":\\\"https://x\\\"}\"}}]}}]}")))
  (check-true (llm-ok? with-tools))
  (check-equal? (llm-ok-content with-tools) #f)
  (check-equal? (length (llm-ok-tool-calls with-tools)) 1)
  (check-equal? (hash-ref (hash-ref (first (llm-ok-tool-calls with-tools)) 'function) 'name)
                "webfetch")

  ;; --- parsing: error payload ---
  (check-true (llm-err? (parse-response (string->jsexpr "{\"error\":{\"message\":\"bad key\"}}"))))
  (check-equal? (llm-err-message (parse-response (string->jsexpr "{\"error\":{\"message\":\"bad key\"}}")))
                "bad key")

  ;; --- parsing: degenerate payloads ---
  (check-true (llm-err? (parse-response (string->jsexpr "{}"))))
  (check-true (llm-err? (parse-response "not even json")))
  (check-true (llm-err? (parse-response (string->jsexpr "{\"choices\":[]}"))))

  ;; --- config honesty ---
  (define bare (llm-config "https://x/v1" #f #f))
  (check-equal? (config-missing bare)
                (list "VORTIGUANT_API_KEY" "VORTIGUANT_MODEL"))
  (check-equal? (config-missing (llm-config "https://x/v1" "k" "m")) '())

  (check-equal? (chat-url "https://api.example.com/v1")
                "https://api.example.com/v1/chat/completions")
  (check-equal? (chat-url "https://api.example.com/v1/")
                "https://api.example.com/v1/chat/completions")
  )
