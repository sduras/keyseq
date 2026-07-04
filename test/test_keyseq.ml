
let failures = ref 0

let check (name : string) (cond : bool) : unit =
  if not cond then begin
    Printf.printf "FAIL: %s\n" name;
    incr failures
  end

let no_typo = { Keyseq.default_config with typo_rate = 0.0 }
let always_typo = { Keyseq.default_config with typo_rate = 1.0 }

let plan_ok config seed text =
  match Keyseq.plan config (Random.State.make [| seed |]) text with
  | Ok events -> events
  | Error (Keyseq.Invalid_utf8 offset) ->
      failwith (Printf.sprintf "unexpected Invalid_utf8 at byte %d" offset)

let replay (events : Keyseq.event list) : string =
  let stack = ref [] in
  List.iter
    (fun e ->
      match e with
      | Keyseq.Insert u ->
          let b = Buffer.create 4 in
          Buffer.add_utf_8_uchar b u;
          stack := Buffer.contents b :: !stack
      | Keyseq.Delete -> (
          match !stack with
          | _ :: rest -> stack := rest
          | [] -> failwith "replay: Delete with nothing to delete")
      | _ -> ())
    events;
  String.concat "" (List.rev !stack)

let sound_equal (a : Keyseq.sound) (b : Keyseq.sound) : bool =
  match (a, b) with
  | Keyseq.Keypress, Keyseq.Keypress -> true
  | Keyseq.Delete_sound, Keyseq.Delete_sound -> true
  | _ -> false

let event_equal (a : Keyseq.event) (b : Keyseq.event) : bool =
  match (a, b) with
  | Keyseq.Insert u1, Keyseq.Insert u2 -> Uchar.equal u1 u2
  | Keyseq.Delete, Keyseq.Delete -> true
  | Keyseq.Sleep d1, Keyseq.Sleep d2 -> Float.equal d1 d2
  | Keyseq.Idle d1, Keyseq.Idle d2 -> Float.equal d1 d2
  | Keyseq.Sound s1, Keyseq.Sound s2 -> sound_equal s1 s2
  | _ -> false

let events_equal (a : Keyseq.event list) (b : Keyseq.event list) : bool =
  try List.for_all2 event_equal a b with Invalid_argument _ -> false

let check_basic_invariants (label : string) (events : Keyseq.event list) : unit
    =
  let insert_count = ref 0 in
  let delete_count = ref 0 in
  List.iter
    (fun e ->
      match e with
      | Keyseq.Insert _ -> incr insert_count
      | Keyseq.Delete ->
          incr delete_count;
          check
            (label ^ ": Delete count never exceeds Insert count")
            (!delete_count <= !insert_count)
      | Keyseq.Sleep d -> check (label ^ ": Sleep is non-negative") (d >= 0.0)
      | Keyseq.Idle d -> check (label ^ ": Idle is non-negative") (d >= 0.0)
      | Keyseq.Sound _ -> ())
    events

let check_sound_pairing (label : string) (events : Keyseq.event list) : unit =
  let arr = Array.of_list events in
  Array.iteri
    (fun i e ->
      match e with
      | Keyseq.Insert _ ->
          check
            (label ^ ": Insert immediately preceded by Sound Keypress")
            (i > 0
            &&
            match arr.(i - 1) with
            | Keyseq.Sound Keyseq.Keypress -> true
            | _ -> false)
      | Keyseq.Delete ->
          check
            (label ^ ": Delete immediately preceded by Sound Delete_sound")
            (i > 0
            &&
            match arr.(i - 1) with
            | Keyseq.Sound Keyseq.Delete_sound -> true
            | _ -> false)
      | _ -> ())
    arr

let is_mid_clause_char (u : Uchar.t) : bool =
  let i = Uchar.to_int u in
  i = Char.code ',' || i = Char.code ';' || i = Char.code ':' || i = 0x2014

let is_sentence_end_char (u : Uchar.t) : bool =
  let i = Uchar.to_int u in
  i = Char.code '.' || i = Char.code '!' || i = Char.code '?'

let check_punctuation_ordering (label : string) (config : Keyseq.config)
    (events : Keyseq.event list) : unit =
  let arr = Array.of_list events in
  let n = Array.length arr in
  Array.iteri
    (fun i e ->
      match e with
      | Keyseq.Insert u when is_mid_clause_char u ->
          check
            (label ^ ": mid-clause punctuation followed by Sleep punct_pause")
            (i + 1 < n
            &&
            match arr.(i + 1) with
            | Keyseq.Sleep d -> Float.equal d config.punct_pause
            | _ -> false);
          check
            (label ^ ": mid-clause punctuation never followed by Idle")
            (not
               (i + 2 < n
               &&
               match arr.(i + 2) with
               | Keyseq.Idle _ -> true
               | _ -> false))
      | Keyseq.Insert u when is_sentence_end_char u ->
          check
            (label
           ^ ": sentence-ending punctuation followed by Sleep punct_pause \
              then Idle in range")
            (i + 2 < n
            &&
            match arr.(i + 1) with
            | Keyseq.Sleep d ->
                Float.equal d config.punct_pause
                && (match arr.(i + 2) with
                   | Keyseq.Idle d2 ->
                       d2 >= config.thinking_pause_min
                       && d2 <= config.thinking_pause_max
                   | _ -> false)
            | _ -> false)
      | _ -> ())
    arr

let test_round_trip () =
  let samples =
    [
      "Hello, world.";
      "";
      "Kyiv";
      "\xd0\x9f\xd1\x80\xd0\xb8\xd0\xb2\xd1\x96\xd1\x82";
    ]
  in
  List.iter
    (fun s ->
      let events = plan_ok no_typo 1 s in
      check
        (Printf.sprintf "round-trip reproduces %S" s)
        (String.equal (replay events) s))
    samples

let test_invariants_no_typo () =
  let events = plan_ok no_typo 2 "Hello, world. How are you? Fine!" in
  check_basic_invariants "no-typo text" events;
  check_sound_pairing "no-typo text" events

let test_invariants_always_typo () =
  let events = plan_ok always_typo 3 "the quick brown fox \xd0\xb0\xd0\xb1\xd0\xb2" in
  check_basic_invariants "always-typo text" events;
  check_sound_pairing "always-typo text" events;
  check
    "always-typo text still round-trips to the original"
    (String.equal
       (replay events)
       "the quick brown fox \xd0\xb0\xd0\xb1\xd0\xb2")

let test_determinism () =
  let text = "Determinism matters, especially here." in
  let a = plan_ok always_typo 42 text in
  let b = plan_ok always_typo 42 text in
  check "same seed, same config, same text => identical event lists"
    (events_equal a b)

let test_invalid_utf8 () =
  let bad = "abc\xffdef" in
  match Keyseq.plan Keyseq.default_config (Random.State.make [| 0 |]) bad with
  | Error (Keyseq.Invalid_utf8 offset) ->
      check "invalid UTF-8 reports the correct byte offset" (offset = 3)
  | Ok _ -> check "invalid UTF-8 is rejected, not silently accepted" false

let raises_invalid_argument (f : unit -> unit) : bool =
  try
    f ();
    false
  with Invalid_argument _ -> true

let test_invalid_config () =
  let state () = Random.State.make [| 0 |] in
  let attempt config =
    raises_invalid_argument (fun () ->
        ignore (Keyseq.plan config (state ()) "x"))
  in
  check "negative min_delay raises Invalid_argument"
    (attempt { Keyseq.default_config with min_delay = -0.01 });
  check "max_delay below min_delay raises Invalid_argument"
    (attempt
       { Keyseq.default_config with min_delay = 0.1; max_delay = 0.05 });
  check "negative punct_pause raises Invalid_argument"
    (attempt { Keyseq.default_config with punct_pause = -0.01 });
  check "negative thinking_pause_min raises Invalid_argument"
    (attempt { Keyseq.default_config with thinking_pause_min = -0.01 });
  check "thinking_pause_max below thinking_pause_min raises Invalid_argument"
    (attempt
       {
         Keyseq.default_config with
         thinking_pause_min = 1.0;
         thinking_pause_max = 0.5;
       });
  check "typo_rate above 1.0 raises Invalid_argument"
    (attempt { Keyseq.default_config with typo_rate = 1.5 });
  check "typo_rate below 0.0 raises Invalid_argument"
    (attempt { Keyseq.default_config with typo_rate = -0.1 })

let test_punctuation_ordering () =
  let text = "Hi, there; well: fine\xe2\x80\x94done. Sure! Right?" in
  let events = plan_ok no_typo 4 text in
  check_punctuation_ordering "mixed punctuation" no_typo events

let test_typo_degeneration () =
  let text = "\xd0\x90\xd0\x90\xd0\x90\xd0\x90\xd0\x90" in
  let events = plan_ok always_typo 5 text in
  let delete_count =
    List.fold_left
      (fun acc e -> match e with Keyseq.Delete -> acc + 1 | _ -> acc)
      0 events
  in
  check "no typo generated when no distinct fallback candidate exists"
    (delete_count = 0);
  check "text is still reproduced exactly" (String.equal (replay events) text)

let words_of (s : string) : string list =
  String.split_on_char '\n' s
  |> List.map (String.split_on_char ' ')
  |> List.concat
  |> List.filter (fun w -> String.length w > 0)

let test_wrap_word_boundaries () =
  let text = "the quick brown fox jumps over the lazy dog" in
  let wrapped = Keyseq_terminal.wrap ~width:12 text in
  check "wrap preserves the exact word sequence (no split, no merge)"
    (words_of text = words_of wrapped);
  List.iter
    (fun line ->
      check
        (Printf.sprintf "each line fits within width (line = %S)" line)
        (String.length line <= 12))
    (String.split_on_char '\n' wrapped)

let test_wrap_overflow_word () =
  let long_word = "supercalifragilisticexpialidocious" in
  let text = Printf.sprintf "short %s short" long_word in
  let wrapped = Keyseq_terminal.wrap ~width:10 text in
  check "a word longer than width appears on its own line, unsplit"
    (List.mem long_word (String.split_on_char '\n' wrapped));
  check "words are preserved even when one overflows the width"
    (words_of text = words_of wrapped)

let test_wrap_invalid_width () =
  check "wrap raises Invalid_argument for width = 0"
    (raises_invalid_argument (fun () ->
         ignore (Keyseq_terminal.wrap ~width:0 "x")));
  check "wrap raises Invalid_argument for negative width"
    (raises_invalid_argument (fun () ->
         ignore (Keyseq_terminal.wrap ~width:(-5) "x")))

let () =
  test_round_trip ();
  test_invariants_no_typo ();
  test_invariants_always_typo ();
  test_determinism ();
  test_invalid_utf8 ();
  test_invalid_config ();
  test_punctuation_ordering ();
  test_typo_degeneration ();
  test_wrap_word_boundaries ();
  test_wrap_overflow_word ();
  test_wrap_invalid_width ();
  if !failures > 0 then begin
    Printf.printf "%d test(s) failed\n" !failures;
    exit 1
  end
  else print_endline "All tests passed"
