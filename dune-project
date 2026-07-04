(lang dune 3.0)
(name keyseq)
(generate_opam_files true)
(package
 (name keyseq)
 (tags ("typing-simulation" "human-typing" "keystroke" "deterministic"))
 (synopsis "Deterministic planner for human-like typing")
 (description
  "keyseq turns a string into a deterministic sequence of typing events \
   — insert, delete, delay, idle — for a renderer to play back. All \
   randomness is explicit: the same config, random state, and input \
   always produce the same output.")
 (license "ISC")
(homepage "https://codeberg.org/duras/keyseq")
(bug_reports "https://codeberg.org/duras/keyseq/issues")
(source (uri "git+https://github.com/sduras/keyseq.git"))
(authors "Sergiy Duras <sergiy@duras.org>")
(maintainers "Sergiy Duras <sergiy@duras.org>")
 (depends
  (ocaml
   (>= 4.14))))
