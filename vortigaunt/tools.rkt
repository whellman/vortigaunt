#lang racket

;; The tool registry.
;;
;; Wire names are ASCII (OpenAI's function-name charset is restrictive);
;; the @ prefix is a display-layer convention in the Scribble tradition.
;; Phase 1 registers the four charter tools as honest stubs; the loop
;; itself lives in gui.rkt, which orchestrates llm + tools + transcript.

(require json)

(provide (struct-out tool)
         register-tool!
         all-tools
         tool-by-name
         tool->jsexpr
         run-tool
         execute-tool-calls)

(struct tool (name description parameters handler) #:transparent)

(define registry (make-hash))

(define (register-tool! t)
  (hash-set! registry (tool-name t) t))

;; deterministic wire order
(define (all-tools)
  (sort (hash-values registry) symbol<? #:key tool-name))

(define (tool-by-name name)
  (hash-ref registry name #f))

;; ---------- wire format ----------

(define (tool->jsexpr t)
  (hasheq 'type "function"
          'function (hasheq 'name (symbol->string (tool-name t))
                            'description (tool-description t)
                            'parameters (tool-parameters t))))

;; ---------- execution ----------

(define (run-tool name args-json-string)
  (with-handlers ([exn:fail? (λ (e) (format "error: ~a" (exn-message e)))])
    (define t (tool-by-name (if (symbol? name) name (string->symbol name))))
    (cond
      [(not t) (format "error: no such tool ~a" name)]
      [else
       (define args
         (if (non-empty-string? args-json-string)
             (read-json (open-input-string args-json-string))
             (hasheq)))
       (format "~a" ((tool-handler t) args))])))

;; OpenAI tool_calls -> history messages (role "tool")
(define (execute-tool-calls calls)
  (for/list ([c (in-list calls)])
    (define fn (hash-ref c 'function hasheq))
    (hasheq 'role "tool"
            'tool_call_id (hash-ref c 'id "")
            'name (hash-ref fn 'name "")
            'content (run-tool (hash-ref fn 'name "")
                               (hash-ref fn 'arguments "")))))

;; ---------- phase 1 tools (stubs) ----------

(define not-yet "not implemented in this build — lands in Phase 2")

(define webfetch-tool
  (tool 'webfetch
        "Fetch a URL over HTTP(S) and return the raw response text."
        (hasheq 'type "object"
                'properties (hasheq 'url (hasheq 'type "string"
                                                  'description "the URL to fetch"))
                'required (list "url"))
        (λ (args) not-yet)))

(define websearch-tool
  (tool 'websearch
        "Search the web (DuckDuckGo HTML scrape in Phase 2) and return result titles/URLs."
        (hasheq 'type "object"
                'properties (hasheq 'query (hasheq 'type "string"
                                                   'description "the search query"))
                'required (list "query"))
        (λ (args) not-yet)))

(define eval-tool
  (tool 'eval
        "Evaluate a Racket expression inside Vortigaunt's own process."
        (hasheq 'type "object"
                'properties (hasheq 'expr (hasheq 'type "string"
                                                  'description "the Racket expression to evaluate"))
                'required (list "expr"))
        (λ (args) not-yet)))

(define save-tool
  (tool 'save
        "Persist the current session (chat history + evaluated forms) to disk."
        (hasheq 'type "object"
                'properties (hasheq)
                'required (list))
        (λ (args) not-yet)))

(register-tool! webfetch-tool)
(register-tool! websearch-tool)
(register-tool! eval-tool)
(register-tool! save-tool)

(module+ test
  (require rackunit)

  ;; registry
  (check-equal? (map tool-name (all-tools)) '(eval save webfetch websearch))
  (check-equal? (tool-name (tool-by-name 'webfetch)) 'webfetch)
  (check-false (tool-by-name 'nonexistent))

  ;; wire format: ASCII names, well-formed function spec
  (define wj (tool->jsexpr (tool-by-name 'webfetch)))
  (check-equal? (hash-ref wj 'type) "function")
  (define fn (hash-ref wj 'function))
  (check-equal? (hash-ref fn 'name) "webfetch")
  (check-true (regexp-match? #rx"^[a-zA-Z0-9_-]+$" (hash-ref fn 'name)))

  ;; stubs are honest
  (check-true (string-contains? (run-tool 'webfetch "{\"url\":\"https://x\"}") "not implemented"))
  (check-true (string-contains? (run-tool 'eval "{\"expr\":\"(+ 1 2)\"}") "not implemented"))
  (check-true (string-contains? (run-tool 'save "{}") "not implemented"))

  ;; execution helpers
  (check-true (string-contains? (run-tool 'no-such "{}") "no such tool"))
  (check-true (string-contains? (run-tool 'eval "not json") "error:"))

  (define calls (list (hasheq 'id "c1" 'function (hasheq 'name "webfetch" 'arguments "{\"url\":\"u\"}"))))
  (define msgs (execute-tool-calls calls))
  (check-equal? (length msgs) 1)
  (check-equal? (hash-ref (first msgs) 'role) "tool")
  (check-equal? (hash-ref (first msgs) 'tool_call_id) "c1")
  (check-true (string-contains? (hash-ref (first msgs) 'content) "not implemented"))

  ;; registering a tool makes it reachable
  (register-tool! (tool 'echo "echoes its input" (hasheq) (λ (args) (format "echo:~a" (hash-ref args 'text "?")))))
  (check-equal? (run-tool 'echo "{\"text\":\"hi\"}") "echo:hi")
  (check-equal? (tool-name (tool-by-name 'echo)) 'echo))
