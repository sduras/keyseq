
let is_ascii_letter (u : Uchar.t) : bool =
  let i = Uchar.to_int u in
  (i >= 0x41 && i <= 0x5a) || (i >= 0x61 && i <= 0x7a)

let is_cyrillic (u : Uchar.t) : bool =
  let i = Uchar.to_int u in
  i >= 0x0400 && i <= 0x04ff

let is_eligible (u : Uchar.t) : bool = is_ascii_letter u || is_cyrillic u

let ascii_neighbors (c : char) : char list =
  match Char.lowercase_ascii c with
  | 'q' -> [ 'w' ]
  | 'w' -> [ 'q'; 'e' ]
  | 'e' -> [ 'w'; 'r' ]
  | 'r' -> [ 'e'; 't' ]
  | 't' -> [ 'r'; 'y' ]
  | 'y' -> [ 't'; 'u' ]
  | 'u' -> [ 'y'; 'i' ]
  | 'i' -> [ 'u'; 'o' ]
  | 'o' -> [ 'i'; 'p' ]
  | 'p' -> [ 'o' ]
  | 'a' -> [ 's' ]
  | 's' -> [ 'a'; 'd' ]
  | 'd' -> [ 's'; 'f' ]
  | 'f' -> [ 'd'; 'g' ]
  | 'g' -> [ 'f'; 'h' ]
  | 'h' -> [ 'g'; 'j' ]
  | 'j' -> [ 'h'; 'k' ]
  | 'k' -> [ 'j'; 'l' ]
  | 'l' -> [ 'k' ]
  | 'z' -> [ 'x' ]
  | 'x' -> [ 'z'; 'c' ]
  | 'c' -> [ 'x'; 'v' ]
  | 'v' -> [ 'c'; 'b' ]
  | 'b' -> [ 'v'; 'n' ]
  | 'n' -> [ 'b'; 'm' ]
  | 'm' -> [ 'n' ]
  | _ -> []

let case_like (source : char) (candidate : char) : char =
  if Char.equal source (Char.lowercase_ascii source) then candidate
  else Char.uppercase_ascii candidate

type sound = Keypress | Delete_sound

type event =
  | Insert of Uchar.t
  | Delete
  | Sleep of float
  | Idle of float
  | Sound of sound

type config = {
  min_delay : float;
  max_delay : float;
  punct_pause : float;
  thinking_pause_min : float;
  thinking_pause_max : float;
  typo_rate : float;
}

let default_config =
  {
    min_delay = 0.020;
    max_delay = 0.120;
    punct_pause = 0.300;
    thinking_pause_min = 0.5;
    thinking_pause_max = 2.0;
    typo_rate = 0.0;
  }

type error = Invalid_utf8 of int

let validate_config (c : config) : unit =
  if c.min_delay < 0.0 then invalid_arg "Keyseq.plan: min_delay must be >= 0.0";
  if c.max_delay < c.min_delay then
    invalid_arg "Keyseq.plan: max_delay must be >= min_delay";
  if c.punct_pause < 0.0 then
    invalid_arg "Keyseq.plan: punct_pause must be >= 0.0";
  if c.thinking_pause_min < 0.0 then
    invalid_arg "Keyseq.plan: thinking_pause_min must be >= 0.0";
  if c.thinking_pause_max < c.thinking_pause_min then
    invalid_arg "Keyseq.plan: thinking_pause_max must be >= thinking_pause_min";
  if c.typo_rate < 0.0 || c.typo_rate > 1.0 then
    invalid_arg "Keyseq.plan: typo_rate must be within [0.0, 1.0]"

let decode_utf8 (s : string) : (Uchar.t array, error) result =
  let len = String.length s in
  let rec loop i acc =
    if i >= len then Ok (Array.of_list (List.rev acc))
    else
      let d = String.get_utf_8_uchar s i in
      if not (Uchar.utf_decode_is_valid d) then Error (Invalid_utf8 i)
      else loop (i + Uchar.utf_decode_length d) (Uchar.utf_decode_uchar d :: acc)
  in
  loop 0 []

let mid_clause_pause_codepoint (i : int) : bool =
  i = Char.code ',' || i = Char.code ';' || i = Char.code ':' || i = 0x2014

let sentence_end_codepoint (i : int) : bool =
  i = Char.code '.' || i = Char.code '!' || i = Char.code '?'

let classify (u : Uchar.t) : [ `Mid | `End | `None ] =
  let i = Uchar.to_int u in
  if mid_clause_pause_codepoint i then `Mid
  else if sentence_end_codepoint i then `End
  else `None

let cyrillic_pool (chars : Uchar.t array) : (int, unit) Hashtbl.t =
  let tbl = Hashtbl.create 16 in
  Array.iter
    (fun u -> if is_cyrillic u then Hashtbl.replace tbl (Uchar.to_int u) ())
    chars;
  tbl

let plan (config : config) (state : Random.State.t) (text : string) :
    (event list, error) result =
  validate_config config;
  match decode_utf8 text with
  | Error e -> Error e
  | Ok chars ->
      let pool = cyrillic_pool chars in
      let uniform lo hi =
        if hi <= lo then lo else lo +. Random.State.float state (hi -. lo)
      in
      let inter_delay () = uniform config.min_delay config.max_delay in
      let think_pause () =
        uniform config.thinking_pause_min config.thinking_pause_max
      in

      let pick_typo (c : Uchar.t) : Uchar.t option =
        if is_ascii_letter c then
          match ascii_neighbors (Uchar.to_char c) with
          | [] -> None
          | neighbors ->
              let idx = Random.State.int state (List.length neighbors) in
              Some (Uchar.of_char (case_like (Uchar.to_char c) (List.nth neighbors idx)))
        else if is_cyrillic c then
          let self = Uchar.to_int c in
          let candidates =
            Hashtbl.fold (fun k () acc -> if k <> self then k :: acc else acc) pool []
          in
          match candidates with
          | [] -> None
          | _ ->
              let idx = Random.State.int state (List.length candidates) in
              Some (Uchar.of_int (List.nth candidates idx))
        else None
      in
      let events = ref [] in
      let emit e = events := e :: !events in
      Array.iter
        (fun c ->
          let typo_applied =
            is_eligible c
            && Random.State.float state 1.0 < config.typo_rate
            &&
            match pick_typo c with
            | None -> false
            | Some wrong ->
                emit (Sound Keypress);
                emit (Insert wrong);
                emit (Sleep (inter_delay ()));
                emit (Sound Delete_sound);
                emit Delete;
                emit (Sound Keypress);
                emit (Insert c);
                emit (Sleep (inter_delay ()));
                true
          in
          if not typo_applied then (
            emit (Sound Keypress);
            emit (Insert c);
            match classify c with
            | `Mid -> emit (Sleep config.punct_pause)
            | `End ->
                emit (Sleep config.punct_pause);
                emit (Idle (think_pause ()))
            | `None -> emit (Sleep (inter_delay ()))))
        chars;
      Ok (List.rev !events)
