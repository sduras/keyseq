
let seed = 1
let default_width = 80

let english =
  String.concat " "
    [
      "I don't think I talk differently than anyone else does.";
      "Maybe sometimes I don't not say things that other people don't not \
       say, but most other people don't not say the same things I don't.";
      "You know what I'm saying?";
    ]

let config = { Keyseq.default_config with typo_rate = 0.06 }

let terminal_width () : int =
  match Unix.open_process_in "tput cols" with
  | exception Unix.Unix_error _ -> default_width
  | ic -> (
      match input_line ic with
      | exception End_of_file ->
          ignore (Unix.close_process_in ic);
          default_width
      | line -> (
          match Unix.close_process_in ic with
          | Unix.WEXITED 0 -> (
              match int_of_string_opt (String.trim line) with
              | Some cols when cols > 0 -> cols
              | _ -> default_width)
          | _ -> default_width))

let type_out (state : Random.State.t) (text : string) : unit =
  let wrapped = Keyseq_terminal.wrap ~width:(terminal_width ()) text in
  match Keyseq.plan config state wrapped with
  | Ok events -> Keyseq_terminal.run events
  | Error (Keyseq.Invalid_utf8 offset) ->
      Printf.eprintf "keyseq: invalid UTF-8 at byte %d\n" offset;
      exit 1

let () =
  let state = Random.State.make [| seed |] in
    print_newline ();
  type_out state english;
  print_newline ();
  print_newline ()
