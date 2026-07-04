(** Deterministic planner for human-like typing.

    [Keyseq] turns a UTF-8 string into a deterministic sequence of typing
    events: character insertions, deletions, delays, cognitive pauses, and
    sound cues. It performs no IO and has no notion of a terminal, a
    screen, or an animation frame — that is the concern of a renderer such
    as {!Keyseq_terminal}.

    All randomness is explicit: callers supply a [Random.State.t], and
    [Keyseq] never calls [Random.self_init]. Given the same {!config}, the
    same unconsumed state, and the same input string, {!plan} always
    produces the same output. *)

(** {1 Events} *)

(** A sound cue attached to a keystroke. [Keyseq] never plays sound
    itself — a renderer decides what, if anything, to do with these. *)
type sound =
  | Keypress
  | Delete_sound

(** One step of a typing sequence.

    {2 Invariants of a sequence produced by {!plan}}

    These hold for every [event list] returned by [plan]. They are
    guaranteed by construction, not enforced by this type — [plan] is
    currently the sole producer of [event list] values, and nothing else
    in this library inspects or accepts a partially-built or
    externally-constructed sequence, so an invariant carried in the type
    itself (e.g. an indexed type tracking buffer depth) would eliminate
    no error beyond what a property test already catches, at real cost to
    the size and readability of this signature. Revisit if a second
    producer of [event list] is ever added.

    - {b Balanced Insert/Delete}: at any prefix of the sequence, the
      number of [Delete] events so far never exceeds the number of
      [Insert] events so far. In particular, no [Delete] event refers to
      an empty buffer.
    - {b Non-negative durations}: no [Sleep] or [Idle] carries a negative
      value.
    - {b Text preservation}: replaying every [Insert] and [Delete] in
      order onto an empty buffer — appending the codepoint on [Insert],
      removing the last codepoint on [Delete] — reproduces the original
      input string exactly.
    - {b Sound pairing}: every [Insert] and every [Delete] is immediately
      preceded by exactly one [Sound] event: [Sound Keypress] before an
      [Insert] (including a typo's incorrect character), [Sound
      Delete_sound] before a [Delete]. [Sleep] and [Idle] are never
      preceded by a [Sound] event. *)
type event =
  | Insert of Uchar.t
      (** Enter one Unicode codepoint. *)
  | Delete
      (** Remove the most recently inserted, not-yet-removed codepoint.
          One backspace. *)
  | Sleep of float
      (** Pause of the given duration, in seconds. The typist is actively
          typing; a renderer should simply wait — no cursor animation is
          implied. *)
  | Idle of float
      (** Cognitive pause of the given duration, in seconds. The typist
          has stopped; a renderer {e may} animate the cursor (e.g. blink
          it) during this time, or may simply wait, entirely at its own
          discretion — [Keyseq] specifies no blink frequency, initial
          visibility, or end-of-pause cursor state. That is rendering
          policy, defined by each renderer's own interface. *)
  | Sound of sound
      (** A sound cue, always immediately followed by the [Insert] or
          [Delete] it announces. See the sound-pairing invariant above. *)

(** {1 Configuration} *)

type config = {
  min_delay : float;
      (** Minimum inter-character delay, in seconds. Must be [>= 0.0]. *)
  max_delay : float;
      (** Maximum inter-character delay, in seconds. Must be
          [>= min_delay]. Each ordinary [Sleep] between characters is
          drawn uniformly from [[min_delay, max_delay]]; so is the pause
          between typing a typo's wrong character and deleting it. *)
  punct_pause : float;
      (** Extra pause, in seconds, inserted immediately {e after} one of
          [, ; : —] or [. ! ?] is typed. Must be [>= 0.0]. *)
  thinking_pause_min : float;
      (** Minimum duration, in seconds, of the [Idle] that follows
          [punct_pause] after a sentence-ending character ([. ! ?]).
          Must be [>= 0.0]. Not applied after [, ; : —]. *)
  thinking_pause_max : float;
      (** Maximum duration of that [Idle]. Must be
          [>= thinking_pause_min]. *)
  typo_rate : float;
      (** Probability, in [[0.0, 1.0]], that an eligible character is
          typed incorrectly and then corrected. A character is eligible
          only if it is an ASCII letter ([a]-[z], [A]-[Z]) or falls in
          the Cyrillic block ([U+0400]-[U+04FF]); no other character is
          ever mistyped, regardless of this rate. For an ASCII letter,
          the wrong character is an adjacent key on a QWERTY layout. For
          a Cyrillic-block letter, the wrong character is chosen
          uniformly from the other distinct Cyrillic-block codepoints
          already present elsewhere in the input, excluding the source
          character itself; if no such candidate exists (the source
          character is the only distinct Cyrillic letter in the whole
          input), no typo is generated for that occurrence. *)
}

val default_config : config
(** [min_delay = 0.020], [max_delay = 0.120], [punct_pause = 0.300],
    [thinking_pause_min = 0.5], [thinking_pause_max = 2.0],
    [typo_rate = 0.0] (typos disabled). *)

(** {1 Errors} *)

type error =
  | Invalid_utf8 of int
      (** The input is not valid UTF-8. The payload is the {b byte}
          offset — not a codepoint or character index — of the first
          invalid byte sequence. *)

(** {1 Planning} *)

val plan : config -> Random.State.t -> string -> (event list, error) result
(** [plan config state text] decodes [text] as UTF-8 and produces the
    event sequence described above.

    {b Preconditions.} [config]'s fields must satisfy:
    [min_delay >= 0.0 && max_delay >= min_delay && punct_pause >= 0.0
    && thinking_pause_min >= 0.0 && thinking_pause_max >=
    thinking_pause_min && typo_rate >= 0.0 && typo_rate <= 1.0].
    [config] is caller-authored data, not untrusted input; a violation is
    a programmer error, not an expected failure — [plan] raises
    [Invalid_argument], naming the offending field, rather than returning
    an [Error].

    {b [text] is untrusted.} If [text] is not valid UTF-8, [plan] returns
    [Error (Invalid_utf8 offset)] rather than repairing, replacing, or
    skipping the malformed bytes.

    {b Randomness.} [plan] draws all delays and typo decisions from
    [state], mutating it in place, as [Stdlib.Random] does. Passing the
    same [config] and an identically-seeded, otherwise-unused
    [Random.State.t] together with the same [text] always yields a
    structurally equal result; reusing a [state] already advanced by a
    prior call will not reproduce that prior call's output. *)
